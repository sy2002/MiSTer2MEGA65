----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Full-system simulation of the Shell: the testbench
--
-- sim.py builds and runs it; README.md in the folder above explains how.
--
-- The real parts: M2M/vhdl/qnice_wrapper.vhd (the QNICE CPU with the firmware
-- ROM, the string ROM and config.vhd of the core) and M2M/vhdl/vdrives.vhd.
--
-- The models around them take the place of framework.vhd and of the core:
--
-- * 50 MHz clock and reset
-- * the video RAM of the on-screen menu, wired as in av_pipeline.vhd
-- * the keyboard register (what m2m_keyb.vhd delivers, low active)
-- * constant measurements of the video signal, silent I2C bus and RTC
-- * a HyperRAM behind the Avalon master of the wrapper
-- * a memory behind every device of the core (device IDs from 0x0100 on), for
--   example for the RAM that holds a disk image. A device that loads a file
--   always reports that the file is fine.
-- * the side of the core of the virtual drives: it reads and writes blocks like
--   a drive of MiSTer
-- * the SD card controller with a card (sdcard_model_arch.vhd)
-- * both directions of the serial line
--
-- The file stim.txt in the working directory is the script. One command per
-- line; empty lines and lines that start with '#' are ignored. sim.py translates
-- names of keys into numbers before it writes the file.
--
--    reset                         reset everything, as a long press of the reset button does
--    reset_core                    reset the core with its virtual drives, but not QNICE (a short press)
--    press <keys>                  press and release keys (hexadecimal mask of
--                                  M2M$KEY_*), then wait until the firmware has
--                                  done its work and waits for the next key
--    goto <key> <text>             press a key until the highlighted line of the
--                                  menu or of the file browser contains <text>
--    ready <ms>                    wait until the firmware waits for a key
--    screen <name>                 write the video RAM to screen_<name>.txt
--    keys <keys>                   hold keys down from now on (0000: release)
--    patience <ms>                 how long the commands that have no <ms> wait for
--                                  the firmware from now on; 300 at the start
--    wait_ms <n>                   wait n milliseconds
--    wait_osm <0|1> <ms>           wait until the menu is switched on or off
--    wait_uart <ms> <text>         wait for a text on the serial line; only text
--                                  that arrives after the command counts
--    send <text>                   send text to the serial line; \r \n \\ \xHH
--    sd <int|ext> <0|1>            insert or remove the SD card of a slot
--    drive_read <drive> <lba> <blocks>
--    drive_write <drive> <lba> <blocks> <seed>
--                                  the core reads or writes blocks of a virtual
--                                  drive. Byte i of the data that it writes is
--                                  (seed + i + 3 * (i / 256)) modulo 256
--    wait_saved <ms>               wait until no drive has unsaved data
--    mark <text>                   write a line into events.log
--    end                           end of the simulation
--
-- <ms> is the longest time to wait, in milliseconds. A command that did not see
-- what it waited for leaves a line with TIMEOUT in events.log, a wrong command a
-- line with ERROR.
--
-- What comes out (all time stamps are in microseconds):
--
--    events.log         what the script did
--    screen_<name>.txt  the registers of the menu window, then the video RAM row
--                       by row: attribute in the high byte, character in the low
--                       byte of each word
--    uart.log           one line per byte: <time> <hex>
--    regs.log           changes of the registers that leave QNICE: control and
--                       status, menu bits (control_m), general purpose (control_d)
--    drives.log         what the core saw of its virtual drives: mounts, blocks
--                       with their data, unsaved data
--    sd.log             commands of the SD card controller
--    sdwrites.log       the blocks that were written: <block> <data>
--    sdwrites_back.log  the same for the card in the back slot, if it is a card of its own
--    spy.log            per screen, for the time since the screen before: lowest
--                       stack pointers and highest register bank of the CPU. And
--                       how often the file browser was called since the start
--    spy_peaks.log      each new record of these numbers, with the stack
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.textio.all;
use std.env.all;

library work;
use work.globals.all;
use work.vdrives_pkg.all;

entity qsys_tb is
generic (
   G_BOARD     : string  := "MEGA65_R6";
   G_BIT_TIME  : natural := 432;             -- length of a bit on the serial line in clock cycles
   G_BSTACK_LO : natural := 16#FADE#;        -- the word below the stack of the file browser; sim.py knows it
   G_BROWSER   : natural := 0                -- address of SELECT_FILE, which switches to this stack
);
end entity qsys_tb;

architecture sim of qsys_tb is

   constant C_CLK_PERIOD   : time    := 20 ns;                  -- 50 MHz
   constant C_BIT_TIME     : time    := G_BIT_TIME * C_CLK_PERIOD;
   constant C_VRAM_WORDS   : natural := 2 ** VRAM_ADDR_WIDTH;

   -- The firmware "waits for a key" when it has read the keyboard register this often in a row without drawing
   -- anything. One pass of the main loop reads it up to four times, and only one of them looks for new keys.
   constant C_KEY_READS    : natural := 8;
   constant C_QUIET        : time    := 300 us;
   constant C_MAX_STEPS    : natural := 250;                    -- key presses of one "goto"

   signal clk              : std_logic := '0';
   signal rst              : std_logic := '1';
   signal rst_core         : std_logic := '0';                  -- reset of the core alone
   signal running          : boolean   := true;

   signal uart_rxd         : std_logic := '1';
   signal uart_txd         : std_logic;

   signal sd_cd_ext_n      : std_logic := '1';                  -- low active: SD card in the back slot
   signal sd_cd_int_n      : std_logic := '1';                  -- low active: SD card in the bottom tray
   signal sd_card_ext      : std_logic;                         -- tells the model of the SD card about the card in the back slot

   signal osm_enable       : std_logic;
   signal osm_xy           : std_logic_vector(15 downto 0);
   signal osm_dxdy         : std_logic_vector(15 downto 0);
   signal control_m        : std_logic_vector(511 downto 0);
   signal control_d        : std_logic_vector(255 downto 0);
   signal csr_reset        : std_logic;
   signal csr_pause        : std_logic;
   signal csr_keyboard_on  : std_logic;
   signal csr_joy1_on      : std_logic;
   signal csr_joy2_on      : std_logic;
   signal ascal_mode       : std_logic_vector(4 downto 0);

   signal vram_data        : std_logic_vector(15 downto 0);
   signal vram_we          : std_logic;
   signal vram_attr_we     : std_logic;
   signal vram_wren        : std_logic;
   signal vram_byteenable  : std_logic_vector(1 downto 0);
   signal vram_data_in     : std_logic_vector(15 downto 0);
   signal peek_addr        : std_logic_vector(VRAM_ADDR_WIDTH - 1 downto 0) := (others => '0');
   signal peek_data        : std_logic_vector(15 downto 0);

   signal keys_n           : std_logic_vector(15 downto 0) := (others => '1');

   signal avm_write        : std_logic;
   signal avm_read         : std_logic;
   signal avm_address      : std_logic_vector(31 downto 0);
   signal avm_writedata    : std_logic_vector(15 downto 0);
   signal avm_byteenable   : std_logic_vector(1 downto 0);
   signal avm_burstcount   : std_logic_vector(7 downto 0);
   signal avm_readdata     : std_logic_vector(15 downto 0) := (others => '0');
   signal avm_readdatavalid: std_logic := '0';

   signal pps              : std_logic := '0';

   signal dev              : std_logic_vector(15 downto 0);
   signal dev_addr         : std_logic_vector(27 downto 0);
   signal dev_wdata        : std_logic_vector(15 downto 0);
   signal dev_rdata        : std_logic_vector(15 downto 0);
   signal dev_ce           : std_logic;
   signal dev_we           : std_logic;
   signal mem_rdata        : std_logic_vector(15 downto 0) := (others => '0');
   signal vd_rdata         : std_logic_vector(15 downto 0) := (others => '0');
   signal vd_ce            : std_logic;
   signal vd_we            : std_logic;
   signal vd_addr          : std_logic_vector(27 downto 0);

   -- One request of the core to a virtual drive
   type request_t is record
      drive  : natural;
      lba    : natural;
      blocks : natural;
      seed   : natural;
      wr     : boolean;
   end record;
   signal request          : request_t := (0, 0, 1, 0, false);
   signal request_count    : natural := 0;
   signal request_done     : natural := 0;
   signal unsaved          : std_logic_vector(15 downto 0) := (others => '0');   -- drives with unsaved data

   -- What the firmware does, for the commands that wait for it
   signal uart_count       : natural := 0;                      -- bytes received so far
   signal uart_last        : character := ' ';                  -- the byte received last
   signal uart_active      : time := 0 ns;
   signal vram_active      : time := 0 ns;
   signal key_reads        : natural := 0;                      -- reads of the keyboard register
   signal prompts          : natural := 0;                      -- how often the QNICE Monitor asked for a command

   -- The script tells the spy about each screen
   signal screen_count     : natural := 0;
   signal screen_name      : string(1 to 24) := (others => ' ');

   file   events_f         : text;

   function hex(v : std_logic_vector) return string is
   begin
      return to_hstring(to_bitvector(v));
   end function;

   -- time stamp in microseconds with three decimals
   impure function ts return string is
      constant t_us : natural := now / 1 us;
      constant t_ns : natural := (now - t_us * 1 us) / 1 ns;
      constant s    : string  := integer'image(1000 + t_ns);
   begin
      return integer'image(t_us) & "." & s(s'right - 2 to s'right);
   end function;

   function to_int(s : string) return integer is
      variable v : integer := 0;
   begin
      for i in s'range loop
         v := v * 10 + character'pos(s(i)) - character'pos('0');
      end loop;
      return v;
   end function;

begin

   clk <= not clk after C_CLK_PERIOD / 2 when running else '0';

   pps_gen : process
   begin
      wait for 1 sec - C_CLK_PERIOD + 3 ns;
      loop
         pps <= '1';
         wait for C_CLK_PERIOD;
         pps <= '0';
         wait for 1 sec - C_CLK_PERIOD;
      end loop;
   end process pps_gen;

   ---------------------------------------------------------------------------------------------
   -- Device under test
   ---------------------------------------------------------------------------------------------

   -- See sdcard_model_arch.vhd: 'L' is the card in the back slot, '0' the one in the bottom tray, '1' no card
   sd_card_ext <= 'L' when sd_cd_ext_n = '0' else '1';

   dut : entity work.qnice_wrapper
      generic map (
         G_BOARD                   => G_BOARD
      )
      port map (
         clk_i                     => clk,
         rst_i                     => rst,
         uart_rxd_i                => uart_rxd,
         uart_txd_o                => uart_txd,
         sd_reset_o                => open,
         sd_clk_o                  => open,
         sd_mosi_o                 => open,
         sd_miso_i                 => sd_card_ext,              -- the model of the SD card sees the card here
         sd_cd_i                   => sd_cd_ext_n,
         sd2_reset_o               => open,
         sd2_clk_o                 => open,
         sd2_mosi_o                => open,
         sd2_miso_i                => sd_cd_int_n,
         sd2_cd_i                  => sd_cd_int_n,
         paddle_i                  => "0000",
         paddle_drain_o            => open,
         qnice_osm_cfg_enable_o    => osm_enable,
         qnice_osm_cfg_xy_o        => osm_xy,
         qnice_osm_cfg_dxdy_o      => osm_dxdy,
         qnice_hdmax_i             => std_logic_vector(to_unsigned(VGA_DX, 12)),
         qnice_vdmax_i             => std_logic_vector(to_unsigned(VGA_DY, 12)),
         qnice_h_pixels_i          => std_logic_vector(to_unsigned(VGA_DX, 12)),
         qnice_v_pixels_i          => std_logic_vector(to_unsigned(VGA_DY, 12)),
         qnice_h_pulse_i           => std_logic_vector(to_unsigned(64, 12)),
         qnice_h_bp_i              => std_logic_vector(to_unsigned(63, 12)),
         qnice_h_fp_i              => std_logic_vector(to_unsigned(17, 12)),
         qnice_v_pulse_i           => std_logic_vector(to_unsigned(5, 12)),
         qnice_v_bp_i              => std_logic_vector(to_unsigned(39, 12)),
         qnice_v_fp_i              => std_logic_vector(to_unsigned(5, 12)),
         qnice_h_freq_i            => std_logic_vector(to_unsigned(31250, 16)),
         qnice_ascal_mode_i        => "00",
         qnice_ascal_polyphase_i   => '0',
         qnice_ascal_triplebuf_i   => '0',
         qnice_flip_joyports_i     => '0',
         qnice_paddle_atari_i      => "00",
         qnice_osm_control_m_o     => control_m,
         qnice_gp_reg_o            => control_d,
         qnice_csr_reset_o         => csr_reset,
         qnice_csr_pause_o         => csr_pause,
         qnice_csr_keyboard_on_o   => csr_keyboard_on,
         qnice_csr_joy1_on_o       => csr_joy1_on,
         qnice_csr_joy2_on_o       => csr_joy2_on,
         qnice_ascal_mode_o        => ascal_mode,
         qnice_poly_wr_o           => open,
         qnice_vram_data_i         => vram_data,
         qnice_vram_we_o           => vram_we,
         qnice_vram_attr_we_o      => vram_attr_we,
         qnice_qnice_keys_n_i      => keys_n,
         qnice_pot1_x_n_o          => open,
         qnice_pot1_y_n_o          => open,
         qnice_pot2_x_n_o          => open,
         qnice_pot2_y_n_o          => open,
         qnice_avm_write_o         => avm_write,
         qnice_avm_read_o          => avm_read,
         qnice_avm_address_o       => avm_address,
         qnice_avm_writedata_o     => avm_writedata,
         qnice_avm_byteenable_o    => avm_byteenable,
         qnice_avm_burstcount_o    => avm_burstcount,
         qnice_avm_readdata_i      => avm_readdata,
         qnice_avm_readdatavalid_i => avm_readdatavalid,
         qnice_avm_waitrequest_i   => '0',
         qnice_hr_rst_i            => rst,
         qnice_pps_i               => pps,
         qnice_hdmi_clk_freq_i     => std_logic_vector(to_unsigned(74_250_000, 28)),
         qnice_hr_count_long_i     => (others => '0'),
         qnice_hr_count_short_i    => (others => '0'),
         qnice_i2c_wait_i          => '0',
         qnice_i2c_ce_o            => open,
         qnice_i2c_we_o            => open,
         qnice_i2c_rd_data_i       => x"0000",
         qnice_rtc_wait_i          => '0',
         qnice_rtc_ce_o            => open,
         qnice_rtc_we_o            => open,
         qnice_rtc_rd_data_i       => x"0000",
         qnice_ramrom_dev_o        => dev,
         qnice_ramrom_addr_o       => dev_addr,
         qnice_ramrom_data_out_o   => dev_wdata,
         qnice_ramrom_data_in_i    => dev_rdata,
         qnice_ramrom_ce_o         => dev_ce,
         qnice_ramrom_we_o         => dev_we,
         qnice_ramrom_wait_i       => '0'
      ); -- dut

   ---------------------------------------------------------------------------------------------
   -- Video RAM of the on-screen menu: the same instance and wiring as in av_pipeline.vhd. Port B
   -- is the video side in the design; here the script reads the screen through it.
   ---------------------------------------------------------------------------------------------

   vram_data_in    <= dev_wdata(7 downto 0) & dev_wdata(7 downto 0);
   vram_wren       <= vram_attr_we or vram_we;
   vram_byteenable <= vram_attr_we & vram_we;

   i_osm_vram : entity work.dualport_2clk_ram_byteenable
      generic map (
         G_ADDR_WIDTH   => VRAM_ADDR_WIDTH,
         G_DATA_WIDTH   => 16,
         G_FALLING_A    => true   -- QNICE reads and writes at the falling clock edge
      )
      port map (
         a_clk_i        => clk,
         a_address_i    => dev_addr(VRAM_ADDR_WIDTH - 1 downto 0),
         a_data_i       => vram_data_in,
         a_wren_i       => vram_wren,
         a_byteenable_i => vram_byteenable,
         a_q_o          => vram_data,

         b_clk_i        => clk,
         b_address_i    => peek_addr,
         b_q_o          => peek_data
      ); -- i_osm_vram

   ---------------------------------------------------------------------------------------------
   -- HyperRAM: 8 MB, never busy
   ---------------------------------------------------------------------------------------------

   hyperram_model : process (clk)
      type     mem_t   is array (0 to 2 ** 22 - 1) of integer range 0 to 65535;
      type     mem_ptr is access mem_t;
      variable mem     : mem_ptr;
      variable a       : natural;
      variable w       : std_logic_vector(15 downto 0);
   begin
      if rising_edge(clk) then
         avm_readdatavalid <= '0';
         if avm_write = '1' or avm_read = '1' then
            if mem = null then
               mem := new mem_t;                         -- all elements are 0
            end if;
            a := to_integer(unsigned(avm_address(21 downto 0)));
            w := std_logic_vector(to_unsigned(mem(a), 16));
            if avm_write = '1' then
               for i in 0 to 1 loop
                  if avm_byteenable(i) = '1' then
                     w(8 * i + 7 downto 8 * i) := avm_writedata(8 * i + 7 downto 8 * i);
                  end if;
               end loop;
               mem(a) := to_integer(unsigned(w));
            else
               avm_readdata      <= w;
               avm_readdatavalid <= '1';
            end if;
         end if;
      end if;
   end process hyperram_model;

   ---------------------------------------------------------------------------------------------
   -- The devices of the core (device IDs from 0x0100 on): each 4k window of a device is a memory of
   -- its own that keeps what the firmware writes and that is zero before.
   --
   -- The firmware loads cartridges and ROMs into such devices and then asks in window 0xFFFF
   -- whether the content is good (CRTROM_CSR_* in M2M/rom/sysdef.asm): it is always good. A device
   -- that is told to be idle answers that it is idle.
   ---------------------------------------------------------------------------------------------

   dev_rdata <= vd_rdata when vd_ce = '1' else mem_rdata;

   core_devices : process (clk)
      constant C_MAX_PAGES : natural := 4096;
      type     page_t      is array (0 to 4095) of integer range 0 to 65535;
      type     page_ptr    is access page_t;
      type     key_arr_t   is array (0 to C_MAX_PAGES - 1) of std_logic_vector(31 downto 0);
      type     ptr_arr_t   is array (0 to C_MAX_PAGES - 1) of page_ptr;
      variable keys        : key_arr_t := (others => (others => '0'));
      variable ptrs        : ptr_arr_t;
      variable n_pages     : natural := 0;
      variable page        : natural := 0;
      variable key         : std_logic_vector(31 downto 0);
      variable offs        : natural;
      variable d           : natural;
   begin
      if falling_edge(clk) then
         if dev_ce = '1' and unsigned(dev) >= x"0100" and vd_ce = '0' then
            key  := dev & dev_addr(27 downto 12);
            offs := to_integer(unsigned(dev_addr(11 downto 0)));
            if page >= n_pages or keys(page) /= key then         -- not the page of the access before
               page := 0;
               while page < n_pages loop
                  exit when keys(page) = key;
                  page := page + 1;
               end loop;
            end if;
            if dev_we = '1' then
               if page = n_pages then
                  assert n_pages < C_MAX_PAGES report "the devices of the core need more memory" severity failure;
                  keys(page) := key;
                  ptrs(page) := new page_t;
                  n_pages    := n_pages + 1;
               end if;
               ptrs(page)(offs) := to_integer(unsigned(dev_wdata));
            end if;
            d := 0;
            if page < n_pages then
               d := ptrs(page)(offs);
               if dev_addr = x"FFFF010" then
                  d := ptrs(page)(0);                            -- CRTROM_CSR_STATUS
               end if;
            end if;
            if dev_addr = x"FFFF010" and dev_we = '0' then
               if d = 3 then                                     -- CRTROM_CSR_ST_OK: a file is there
                  d := 2;                                        -- CRTROM_CSR_PT_OK
               else
                  d := 0;                                        -- CRTROM_CSR_PT_IDLE
               end if;
            end if;
            mem_rdata <= std_logic_vector(to_unsigned(d, 16));
         end if;
      end if;
   end process core_devices;

   ---------------------------------------------------------------------------------------------
   -- Virtual drives: the real vdrives.vhd and a model of the drives that a core of MiSTer connects
   -- to it. In the design they run on two clocks, here on one.
   ---------------------------------------------------------------------------------------------

   vd_ce <= dev_ce when C_VDNUM > 0 and dev = C_VD_DEVICE else '0';
   vd_we <= dev_we when vd_ce = '1' else '0';
   vd_addr <= dev_addr when vd_ce = '1' else (others => '0');    -- saves simulation time

   gen_no_drives : if C_VDNUM = 0 generate
      request_done <= request_count;
   end generate gen_no_drives;

   gen_drives : if C_VDNUM > 0 generate
      signal reset_core    : std_logic;
      signal img_mounted   : std_logic_vector(C_VDNUM - 1 downto 0);
      signal img_readonly  : std_logic;
      signal img_size      : std_logic_vector(31 downto 0);
      signal img_type      : std_logic_vector(1 downto 0);
      signal cache_dirty   : std_logic_vector(C_VDNUM - 1 downto 0);
      signal sd_lba        : vd_vec_array(C_VDNUM - 1 downto 0)(31 downto 0) := (others => (others => '0'));
      signal sd_blk_cnt    : vd_vec_array(C_VDNUM - 1 downto 0)(5 downto 0)  := (others => (others => '0'));
      signal sd_rd         : vd_std_array(C_VDNUM - 1 downto 0) := (others => '0');
      signal sd_wr         : vd_std_array(C_VDNUM - 1 downto 0) := (others => '0');
      signal sd_ack        : vd_std_array(C_VDNUM - 1 downto 0);
      signal sd_buff_addr  : std_logic_vector(AW downto 0);
      signal sd_buff_dout  : std_logic_vector(DW downto 0);
      signal sd_buff_din   : vd_vec_array(C_VDNUM - 1 downto 0)(DW downto 0) := (others => (others => '0'));
      signal sd_buff_wr    : std_logic;
   begin
      reset_core <= rst or csr_reset or rst_core;              -- the tops of the boards do the same

      i_vdrives : entity work.vdrives
         generic map (
            VDNUM             => C_VDNUM
         )
         port map (
            clk_qnice_i       => clk,
            clk_core_i        => clk,
            reset_core_i      => reset_core,
            img_mounted_o     => img_mounted,
            img_readonly_o    => img_readonly,
            img_size_o        => img_size,
            img_type_o        => img_type,
            drive_mounted_o   => open,
            cache_dirty_o     => cache_dirty,
            cache_flushing_o  => open,
            sd_lba_i          => sd_lba,
            sd_blk_cnt_i      => sd_blk_cnt,
            sd_rd_i           => sd_rd,
            sd_wr_i           => sd_wr,
            sd_ack_o          => sd_ack,
            sd_buff_addr_o    => sd_buff_addr,
            sd_buff_dout_o    => sd_buff_dout,
            sd_buff_din_i     => sd_buff_din,
            sd_buff_wr_o      => sd_buff_wr,
            qnice_addr_i      => vd_addr,
            qnice_data_i      => dev_wdata,
            qnice_data_o      => vd_rdata,
            qnice_ce_i        => vd_ce,
            qnice_we_i        => vd_we,
            img_mounted_toggle_o => open
         ); -- i_vdrives

      -- The drive asks with sd_rd or sd_wr until sd_ack rises, the data moves through its buffer, and the request
      -- is over when sd_ack falls. Only the drive with sd_ack takes the bytes.
      drive_model : process
         type     buffer_t  is array (0 to 2 ** (AW + 1) - 1) of std_logic_vector(DW downto 0);
         file     f         : text open write_mode is "drives.log";
         variable l         : line;
         variable data      : buffer_t := (others => (others => '0'));
         variable mounted_d : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
         variable dirty_d   : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
         variable busy      : boolean := false;
         variable ack_d     : boolean := false;
         variable d         : natural := 0;

         impure function drive(i : natural) return string is
         begin
            return ts & " drive " & integer'image(i);
         end function;
      begin
         -- mounts and unsaved data
         for i in 0 to C_VDNUM - 1 loop
            if img_mounted(i) = '1' and mounted_d(i) = '0' then
               if unsigned(img_size) = 0 then
                  write(l, drive(i) & " unmounted");
               else
                  write(l, drive(i) & " mounted size=" & integer'image(to_integer(unsigned(img_size(30 downto 0)))) &
                           " type=" & integer'image(to_integer(unsigned(img_type))) &
                           " readonly=" & std_logic'image(img_readonly)(2));
               end if;
               writeline(f, l);
               flush(f);
            end if;
            if (cache_dirty(i) = '1') /= (dirty_d(i) = '1') then
               write(l, drive(i));
               if cache_dirty(i) = '1' then
                  write(l, string'(" unsaved data"));
               else
                  write(l, string'(" all data saved"));
               end if;
               writeline(f, l);
               flush(f);
            end if;
         end loop;
         mounted_d := img_mounted;
         dirty_d   := cache_dirty;
         unsaved(C_VDNUM - 1 downto 0) <= cache_dirty;

         -- a new request
         if not busy and request_count /= request_done then
            busy := true;
            d    := request.drive;
            sd_lba(d)     <= std_logic_vector(to_unsigned(request.lba, 32));
            sd_blk_cnt(d) <= std_logic_vector(to_unsigned(request.blocks - 1, 6));
            for i in data'range loop
               data(i) := (others => '0');
               if request.wr then
                  data(i) := std_logic_vector(to_unsigned((request.seed + i + 3 * (i / 256)) mod 256, DW + 1));
               end if;
            end loop;
            if request.wr then
               sd_wr(d) <= '1';
            else
               sd_rd(d) <= '1';
            end if;
         end if;

         if busy and sd_ack(d) = '1' then
            ack_d := true;
            sd_wr(d) <= '0';
            sd_rd(d) <= '0';
            if sd_buff_wr = '1' and not request.wr then
               data(to_integer(unsigned(sd_buff_addr))) := sd_buff_dout;
            end if;
         end if;
         if busy and ack_d and sd_ack(d) = '0' then
            busy  := false;
            ack_d := false;
            request_done <= request_count;
            write(l, drive(d));
            if request.wr then
               write(l, string'(" wrote"));
            else
               write(l, string'(" read"));
            end if;
            write(l, " lba=" & integer'image(request.lba) & " blocks=" & integer'image(request.blocks) & " data=");
            for i in 0 to request.blocks * 512 - 1 loop
               write(l, to_hstring(data(i)));
            end loop;
            writeline(f, l);
            flush(f);
         end if;
         if busy then
            sd_buff_din(d) <= data(to_integer(unsigned(sd_buff_addr))) after C_CLK_PERIOD;
         end if;

         wait on img_mounted, cache_dirty, sd_ack, sd_buff_wr, sd_buff_addr, request_count, request_done;
      end process drive_model;
   end generate gen_drives;

   ---------------------------------------------------------------------------------------------
   -- Serial line: what the firmware prints
   ---------------------------------------------------------------------------------------------

   uart_receiver : process
      constant C_PROMPT : string := "QMON>";                    -- prompt of the QNICE Monitor
      file     f        : text;
      variable l        : line;
      variable b        : std_logic_vector(7 downto 0);
      variable seen     : natural := 0;
   begin
      file_open(f, "uart.log", write_mode);
      wait until rst = '0';
      loop
         if uart_txd /= '0' then
            wait until uart_txd = '0' or rst = '1';             -- start bit
         end if;
         if rst = '1' then                                      -- the reset cuts a character off
            seen := 0;
            wait until rst = '0';
            wait for C_BIT_TIME;
            next;
         end if;
         uart_active <= now;
         wait for C_BIT_TIME + C_BIT_TIME / 2;
         for i in 0 to 7 loop
            b(i) := uart_txd;
            wait for C_BIT_TIME;
         end loop;
         write(l, ts & " " & hex(b));
         writeline(f, l);
         flush(f);
         uart_last   <= character'val(to_integer(unsigned(b)));
         uart_count  <= uart_count + 1;
         uart_active <= now;
         if character'val(to_integer(unsigned(b))) = C_PROMPT(seen + 1) then
            seen := seen + 1;
            if seen = C_PROMPT'length then
               prompts <= prompts + 1;
               seen    := 0;
            end if;
         else
            seen := 0;
         end if;
         if uart_txd /= '1' then
            wait until uart_txd = '1' or rst = '1';
         end if;
      end loop;
   end process uart_receiver;

   ---------------------------------------------------------------------------------------------
   -- Monitors
   ---------------------------------------------------------------------------------------------

   registers : process
      file     f : text;
      variable l : line;
   begin
      file_open(f, "regs.log", write_mode);
      wait until rst = '0';
      wait for 1 us;
      loop
         write(l, ts & " csr reset=" & std_logic'image(csr_reset)(2) & " pause=" & std_logic'image(csr_pause)(2) &
                  " osm=" & std_logic'image(osm_enable)(2) & " keyboard=" & std_logic'image(csr_keyboard_on)(2) &
                  " joy1=" & std_logic'image(csr_joy1_on)(2) & " joy2=" & std_logic'image(csr_joy2_on)(2) &
                  " xy=" & hex(osm_xy) & " dxdy=" & hex(osm_dxdy) & " ascal=" & hex("000" & ascal_mode));
         writeline(f, l);
         write(l, ts & " control_m=" & hex(control_m));
         writeline(f, l);
         write(l, ts & " control_d=" & hex(control_d));
         writeline(f, l);
         flush(f);
         wait on csr_reset, csr_pause, osm_enable, csr_keyboard_on, csr_joy1_on, csr_joy2_on,
                 osm_xy, osm_dxdy, ascal_mode, control_m, control_d;
         wait for 1 ns;
      end loop;
   end process registers;

   -- Inside of the CPU and of the RAM
   inside : block
      alias    keys_en  is <<signal .qsys_tb.dut.QNICE_SOC.keys_en : std_logic>>;
      alias    cpu_sp   is <<signal .qsys_tb.dut.QNICE_SOC.cpu.SP : std_logic_vector(15 downto 0)>>;
      alias    cpu_sr   is <<signal .qsys_tb.dut.QNICE_SOC.cpu.SR : std_logic_vector(15 downto 0)>>;
      alias    cpu_pc   is <<signal .qsys_tb.dut.QNICE_SOC.cpu.PC : std_logic_vector(15 downto 0)>>;
      alias    ram_ce   is <<signal .qsys_tb.dut.QNICE_SOC.ram.ce : std_logic>>;
      alias    ram_we   is <<signal .qsys_tb.dut.QNICE_SOC.ram.we : std_logic>>;
      alias    ram_adr  is <<signal .qsys_tb.dut.QNICE_SOC.ram.address : std_logic_vector(14 downto 0)>>;
      alias    ram_din  is <<signal .qsys_tb.dut.QNICE_SOC.ram.data_i : std_logic_vector(15 downto 0)>>;

      -- a copy of the RAM, to show the stack
      type     ram_t   is array (0 to 32767) of natural range 0 to 65535;
      type     ram_p   is access ram_t;
      shared variable ram : ram_p := new ram_t;

      signal   browser_calls : natural := 0;                   -- how often the firmware has entered SELECT_FILE
   begin

      activity : process (clk)
         variable keys_en_d : std_logic := '0';
         variable in_head   : boolean   := false;
      begin
         if falling_edge(clk) then
            -- The address of SELECT_FILE itself is not enough: the program counter also shows it for a moment when the
            -- routine in front of it returns
            if unsigned(cpu_pc) = G_BROWSER + 1 then
               if not in_head then
                  browser_calls <= browser_calls + 1;
               end if;
               in_head := true;
            else
               in_head := false;
            end if;
            if keys_en = '1' and keys_en_d = '0' then
               key_reads <= key_reads + 1;
            end if;
            keys_en_d := keys_en;
            if vram_wren = '1' then
               vram_active <= now;
            end if;
            if ram_we = '1' and ram_ce = '1' then
               ram(to_integer(unsigned(ram_adr))) := to_integer(unsigned(ram_din));
            end if;
         end if;
      end process activity;

      -- The stack pointers and the register bank. The file browser has a stack of its own above G_BSTACK_LO: it
      -- runs there from the moment the first instructions of SELECT_FILE move the stack pointer up into it until
      -- the stack pointer is back where it was.
      spy : process (cpu_sp, cpu_sr, screen_count)
         constant C_BSTACK_LO : natural := G_BSTACK_LO + 2;    -- the empty main stack ends at G_BSTACK_LO
         file     f       : text open write_mode is "spy.log";
         file     g       : text open write_mode is "spy_peaks.log";
         variable l       : line;
         variable seen    : natural := 0;
         variable sp, pc  : natural := 0;
         variable bank    : natural := 0;
         variable sp_ram  : boolean := false;                  -- the firmware has set the stack pointer
         variable sp_d    : natural := 65535;
         variable main_sp : natural := 0;                      -- last stack pointer of the main stack
         variable browser : boolean := false;
         variable b_saved : natural := 0;
         -- since the last screen, with the program counter
         variable sp_min, bsp_min            : natural := 65535;
         variable bank_max                   : natural := 0;
         variable pc_sp, pc_bsp, pc_bank     : natural := 0;
         -- since the start
         variable all_bank, all_top          : natural := 0;
         variable all_sp, all_bsp            : natural := 65535;

         procedure words(a_from, a_to : integer) is
         begin
            for a in a_from to a_to loop
               exit when a > 65535 or a < 32768;
               write(l, " " & to_hstring(to_unsigned(ram(a - 32768), 16)));
            end loop;
         end procedure;

         procedure record_line(what : string) is
         begin
            write(l, ts & " " & what & " bank=" & integer'image(bank) & " sp=" & to_hstring(to_unsigned(sp, 16)) &
                     " pc=" & to_hstring(to_unsigned(pc, 16)) & " stack");
            if sp < C_BSTACK_LO then
               words(sp, C_BSTACK_LO - 1);
            else                                                  -- the browser runs: the main stack comes next
               words(sp, all_top);
               if main_sp >= 32768 then
                  words(main_sp, C_BSTACK_LO - 1);
               end if;
            end if;
            writeline(g, l);
            flush(g);
         end procedure;
      begin
         if screen_count /= seen then
            seen := screen_count;
            write(l, ts & " " & screen_name &
                     " bank_max=" & integer'image(bank_max) & " pc_bank=" & to_hstring(to_unsigned(pc_bank, 16)) &
                     " sp_min=" & to_hstring(to_unsigned(sp_min, 16)) & " pc_sp=" & to_hstring(to_unsigned(pc_sp, 16)) &
                     " bsp_min=" & to_hstring(to_unsigned(bsp_min, 16)) & " pc_bsp=" & to_hstring(to_unsigned(pc_bsp, 16)) &
                     " browser_calls=" & integer'image(browser_calls));
            writeline(f, l);
            flush(f);
            sp_min := 65535;  bsp_min := 65535;  bank_max := 0;
         end if;

         if rst = '1' then
            sp_ram := false;
         end if;
         pc   := to_integer(unsigned(cpu_pc));
         sp   := to_integer(unsigned(cpu_sp));
         bank := to_integer(unsigned(cpu_sr(15 downto 8)));

         if bank > bank_max then
            bank_max := bank;
            pc_bank  := pc;
            if bank > all_bank then
               all_bank := bank;
               record_line("bank");
            end if;
         end if;

         if sp /= sp_d then
            sp_ram := sp_ram or sp >= 32768;
            if not browser and sp_d < C_BSTACK_LO and sp >= C_BSTACK_LO and pc > G_BROWSER and pc < G_BROWSER + 32 then
               browser := true;
               b_saved := sp_d;
            elsif browser and sp = b_saved then
               browser := false;
            end if;
            if sp >= 32768 and sp < C_BSTACK_LO then
               main_sp := sp;
            end if;
            if sp > all_top and sp < 65520 then
               all_top := sp;
            end if;
            if browser then
               if sp < bsp_min then
                  bsp_min := sp;
                  pc_bsp  := pc;
               end if;
               if sp + 4 <= all_bsp then                      -- a line every few words keeps the file small
                  all_bsp := sp;
                  record_line("browser_sp");
               end if;
            elsif sp_ram then                                 -- a stack that leaves the RAM counts as well
               if sp < sp_min then
                  sp_min := sp;
                  pc_sp  := pc;
               end if;
               if sp + 4 <= all_sp then
                  all_sp := sp;
                  record_line("sp");
               end if;
            end if;
            sp_d := sp;
         end if;
      end process spy;
   end block inside;

   ---------------------------------------------------------------------------------------------
   -- Script interpreter
   ---------------------------------------------------------------------------------------------

   stimulus : process
      file     stim_f   : text;
      variable sl       : line;
      variable cmd      : line;
      variable arg      : line;
      variable rest     : line;
      variable t0       : time;
      variable limit    : time;
      variable matched  : natural;
      variable ok       : boolean;
      variable patience : time := 300 ms;
      variable known    : natural := 0;                         -- prompts of the Monitor that the script answered

      -- The Shell has stopped, and the QNICE Monitor runs
      impure function stopped return boolean is
      begin
         return prompts > known;
      end function;

      procedure log_event(s : string) is
         variable el : line;
      begin
         write(el, ts & " " & s);
         writeline(events_f, el);
         flush(events_f);
      end procedure;

      -- The next word of the line; an empty string if there is none
      procedure get_word(w : inout line) is
         variable c    : character;
         variable good : boolean := true;
      begin
         deallocate(w);
         w := new string'("");
         while sl'length > 0 loop
            read(sl, c, good);
            if c = ' ' then
               exit when w'length > 0;
            else
               write(w, c);
            end if;
         end loop;
      end procedure;

      -- The rest of the line, with \r \n \\ and \xHH resolved
      procedure get_text(w : inout line) is
         variable c    : character;
         variable h    : string(1 to 2);
         variable good : boolean;
         variable b    : std_logic_vector(7 downto 0);
         variable hl   : line;
      begin
         deallocate(w);
         w := new string'("");
         while sl'length > 0 loop
            read(sl, c, good);
            if c = '\' and sl'length > 0 then
               read(sl, c, good);
               case c is
                  when 'r'    => c := CR;
                  when 'n'    => c := LF;
                  when 'x'    =>
                     read(sl, h, good);
                     hl := new string'(h);
                     hread(hl, b, good);
                     deallocate(hl);
                     c := character'val(to_integer(unsigned(b)));
                  when others => null;
               end case;
            end if;
            write(w, c);
         end loop;
      end procedure;

      impure function mask(s : string) return std_logic_vector is
         variable hl   : line := new string'(s);
         variable good : boolean;
         variable v    : std_logic_vector(15 downto 0);
      begin
         hread(hl, v, good);
         deallocate(hl);
         if not good then
            log_event("ERROR not a hexadecimal number: " & s);
            v := (others => '0');
         end if;
         return v;
      end function;

      -- All inputs change 3 ns after a falling clock edge
      procedure align is
      begin
         wait for 3 ns - (now mod C_CLK_PERIOD) + C_CLK_PERIOD;
      end procedure;

      -- Wait until the firmware has read the keyboard often enough
      procedure wait_reads(limit : time; ok : out boolean) is
         constant base : natural := key_reads;
         constant t0   : time := now;
      begin
         ok := false;
         loop
            if key_reads >= base + C_KEY_READS then
               ok := true;
               exit;
            end if;
            exit when stopped or now - t0 >= limit;
            wait on key_reads, prompts for limit - (now - t0);
         end loop;
         align;
      end procedure;

      -- Wait until it reads the keyboard and draws and prints nothing
      procedure wait_ready(limit : time; what : string; ok : out boolean) is
         constant t0   : time := now;
         variable good : boolean := false;
      begin
         ok := false;
         while now - t0 < limit loop
            wait_reads(limit - (now - t0), good);
            exit when not good;
            if now - vram_active >= C_QUIET and now - uart_active >= C_QUIET and uart_txd = '1' then
               ok := true;
               return;
            end if;
            wait for 20 us;
         end loop;
         if stopped then
            log_event("ERROR " & what & ": the Shell has stopped, the QNICE Monitor runs");
         else
            log_event("TIMEOUT " & what & ": the firmware does not wait for a key");
         end if;
      end procedure;

      procedure press(keymask : std_logic_vector(15 downto 0); ok : out boolean) is
         variable good : boolean;
         constant t0   : time := now;
      begin
         ok := false;
         keys_n <= not keymask;
         wait_reads(patience, good);
         keys_n <= (others => '1');
         if good or stopped then
            wait_ready(patience, "press " & hex(keymask), good);
            ok := good;
         else
            log_event("TIMEOUT press " & hex(keymask) & ": the firmware does not read the keyboard");
         end if;
         log_event("press " & hex(keymask) & " took " & integer'image((now - t0) / 1 us) & " us");
      end procedure;

      procedure peek(row, col : natural; w : out std_logic_vector(15 downto 0)) is
      begin
         peek_addr <= std_logic_vector(to_unsigned((row * CHARS_DX + col) mod C_VRAM_WORDS, VRAM_ADDR_WIDTH));
         wait for C_CLK_PERIOD;
         w := peek_data;
      end procedure;

      -- The text of the first highlighted (inverse) line of the window that the firmware shows. The columns next to
      -- the frame do not count.
      procedure highlighted(text_o : inout line) is
         variable x, y, dx, dy : natural;
         variable w            : std_logic_vector(15 downto 0);
         variable c            : natural;
      begin
         deallocate(text_o);
         text_o := new string'("");
         x  := to_integer(unsigned(osm_xy(15 downto 8)));
         y  := to_integer(unsigned(osm_xy(7 downto 0)));
         dx := to_integer(unsigned(osm_dxdy(15 downto 8)));
         dy := to_integer(unsigned(osm_dxdy(7 downto 0)));
         for row in y to y + dy - 1 loop
            peek(row, x + 2, w);
            if w(15) = '1' then
               for col in x + 1 to x + dx - 2 loop
                  peek(row, col, w);
                  c := to_integer(unsigned(w(7 downto 0)));
                  case c is
                     when 17        => write(text_o, character'('<'));            -- M2M$DIR_L
                     when 16        => write(text_o, character'('>'));            -- M2M$DIR_R
                     when 32 to 126 => write(text_o, character'val(c));
                     when others    => write(text_o, ' ');
                  end case;
               end loop;
               exit;
            end if;
         end loop;
         align;
      end procedure;

      function contains(s, part : string) return boolean is
      begin
         for i in s'low to s'high - part'length + 1 loop
            if s(i to i + part'length - 1) = part then
               return true;
            end if;
         end loop;
         return false;
      end function;

      procedure go_to(keymask : std_logic_vector(15 downto 0); part : string) is
         variable now_on : line;
         variable good   : boolean := true;
      begin
         for step in 0 to C_MAX_STEPS loop
            highlighted(now_on);
            if contains(now_on.all, part) then
               log_event("goto: after " & integer'image(step) & " steps on '" & now_on.all & "'");
               return;
            end if;
            exit when step = C_MAX_STEPS or not good;
            press(keymask, good);
         end loop;
         log_event("TIMEOUT goto: no highlighted line with '" & part & "', the last one was '" & now_on.all & "'");
      end procedure;

      procedure send_byte(b : std_logic_vector(7 downto 0)) is
      begin
         uart_rxd <= '0';
         wait for C_BIT_TIME;
         for i in 0 to 7 loop
            uart_rxd <= b(i);
            wait for C_BIT_TIME;
         end loop;
         uart_rxd <= '1';
         wait for 2 * C_BIT_TIME;
      end procedure;

      procedure screen(name : string) is
         file     f  : text;
         variable dl : line;
         variable w  : std_logic_vector(15 downto 0);
      begin
         screen_name <= (others => ' ');
         for i in 1 to minimum(name'length, screen_name'length) loop
            screen_name(i) <= name(name'low + i - 1);
         end loop;
         screen_count <= screen_count + 1;
         log_event("screen " & name);
         file_open(f, "screen_" & name & ".txt", write_mode);
         write(dl, "time=" & ts & " osm=" & std_logic'image(osm_enable)(2) & " xy=" & hex(osm_xy) & " dxdy=" & hex(osm_dxdy) &
                   " columns=" & integer'image(CHARS_DX));
         writeline(f, dl);
         for row in 0 to CHARS_DY - 1 loop
            for col in 0 to CHARS_DX - 1 loop
               peek(row, col, w);
               write(dl, hex(w) & " ");
            end loop;
            writeline(f, dl);
         end loop;
         file_close(f);
         align;
      end procedure;

      procedure drive_request(wr : boolean) is
         variable r : request_t := (0, 0, 1, 0, wr);
      begin
         get_word(arg);
         r.drive := to_int(arg.all);
         get_word(arg);
         r.lba := to_int(arg.all);
         get_word(arg);
         r.blocks := to_int(arg.all);
         if wr then
            get_word(arg);
            r.seed := to_int(arg.all);
         end if;
         if r.drive >= C_VDNUM then
            log_event("ERROR " & cmd.all & ": the core has " & integer'image(C_VDNUM) & " virtual drives");
            return;
         end if;
         t0 := now;
         request       <= r;
         request_count <= request_count + 1;
         wait for C_CLK_PERIOD;
         if request_done /= request_count then
            wait until request_done = request_count for patience;
         end if;
         if request_done = request_count then
            log_event(cmd.all & " of drive " & integer'image(r.drive) & " took " & integer'image((now - t0) / 1 us) & " us");
         else
            log_event("TIMEOUT " & cmd.all & ": the firmware does not serve drive " & integer'image(r.drive));
         end if;
         align;
      end procedure;
   begin
      file_open(events_f, "events.log", write_mode);
      file_open(stim_f, "stim.txt", read_mode);
      rst <= '1';
      wait for 3 ns;

      while not endfile(stim_f) loop
         readline(stim_f, sl);
         next when sl'length = 0;
         next when sl(sl'left) = '#';
         get_word(cmd);
         next when cmd'length = 0;

         if cmd.all = "reset" then
            rst <= '1';
            wait for 10 * C_CLK_PERIOD;
            rst <= '0';
            known := prompts;
            log_event("reset released");

         elsif cmd.all = "reset_core" then
            rst_core <= '1';
            wait for 10 us;
            rst_core <= '0';
            log_event("reset_core released");

         elsif cmd.all = "press" then
            get_word(arg);
            press(mask(arg.all), ok);

         elsif cmd.all = "goto" then
            get_word(arg);
            get_text(rest);
            go_to(mask(arg.all), rest.all);

         elsif cmd.all = "ready" then
            get_word(arg);
            t0 := now;
            wait_ready(to_int(arg.all) * 1 ms, "ready", ok);
            if ok then
               log_event("ready after " & integer'image((now - t0) / 1 us) & " us");
            end if;

         elsif cmd.all = "screen" then
            get_word(arg);
            screen(arg.all);

         elsif cmd.all = "keys" then
            get_word(arg);
            keys_n <= not mask(arg.all);
            log_event("keys " & arg.all);

         elsif cmd.all = "patience" then
            get_word(arg);
            patience := to_int(arg.all) * 1 ms;

         elsif cmd.all = "wait_ms" then
            get_word(arg);
            wait for to_int(arg.all) * 1 ms;

         elsif cmd.all = "wait_osm" then
            get_word(arg);
            ok := arg.all = "1";
            get_word(arg);
            t0 := now;
            if (osm_enable = '1') /= ok then
               wait until (osm_enable = '1') = ok for to_int(arg.all) * 1 ms;
            end if;
            if (osm_enable = '1') = ok then
               log_event("osm=" & std_logic'image(osm_enable)(2) & " after " & integer'image((now - t0) / 1 us) & " us");
            else
               log_event("TIMEOUT wait_osm: osm=" & std_logic'image(osm_enable)(2));
            end if;
            align;

         elsif cmd.all = "wait_uart" then
            get_word(arg);
            limit := to_int(arg.all) * 1 ms;
            get_text(rest);
            t0 := now;
            matched := 0;
            ok := false;
            while now - t0 < limit loop
               wait on uart_count for limit - (now - t0);
               exit when not uart_count'event;
               if uart_last = rest(rest'low + matched) then
                  matched := matched + 1;
               elsif uart_last = rest(rest'low) then
                  matched := 1;
               else
                  matched := 0;
               end if;
               if matched = rest'length then
                  ok := true;
                  exit;
               end if;
            end loop;
            if ok then
               log_event("the serial line said after " & integer'image((now - t0) / 1 us) & " us: " & rest.all);
            else
               log_event("TIMEOUT wait_uart: " & rest.all);
            end if;
            align;

         elsif cmd.all = "send" then
            get_text(rest);
            known := prompts;
            log_event("send " & integer'image(rest'length) & " characters");
            -- A slow typist: characters that arrive while the QNICE Monitor prints can get lost. No pause after the
            -- last one, so that a wait_uart that follows sees the complete answer.
            for i in rest'range loop
               send_byte(std_logic_vector(to_unsigned(character'pos(rest(i)), 8)));
               if i /= rest'right then
                  wait for 400 us;
               end if;
            end loop;

         elsif cmd.all = "sd" then
            get_word(arg);
            get_word(rest);
            if arg.all = "int" then
               sd_cd_int_n <= '0' when rest.all = "1" else '1';
            else
               sd_cd_ext_n <= '0' when rest.all = "1" else '1';
            end if;
            log_event("sd " & arg.all & " " & rest.all);

         elsif cmd.all = "drive_read" then
            drive_request(false);

         elsif cmd.all = "drive_write" then
            drive_request(true);

         elsif cmd.all = "wait_saved" then
            get_word(arg);
            t0 := now;
            wait for C_CLK_PERIOD;
            if unsigned(unsaved) /= 0 then
               wait until unsigned(unsaved) = 0 for to_int(arg.all) * 1 ms;
            end if;
            if unsigned(unsaved) = 0 then
               log_event("saved after " & integer'image((now - t0) / 1 us) & " us");
            else
               log_event("TIMEOUT wait_saved: drives with unsaved data: " & hex(unsaved));
            end if;
            align;

         elsif cmd.all = "mark" then
            get_text(rest);
            log_event("mark " & rest.all);

         elsif cmd.all = "end" then
            exit;

         else
            log_event("ERROR unknown command: " & cmd.all);
         end if;
      end loop;

      screen("end");
      log_event("end of script");
      running <= false;
      wait for 100 ns;
      finish;
   end process stimulus;

end architecture sim;
