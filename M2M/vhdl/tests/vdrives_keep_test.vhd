----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Test of "Unmount on reset" (unmount_on_reset_i and reset_hard_core_i of vdrives.vhd)
--
-- Two drives write a block each, and the firmware copies the blocks into the disk images in the RAM
-- and saves the images to the SD card, as M2M/rom/shell.asm does. In the middle of this comes a reset.
-- The bench does the same again and again, with the reset at other moments, soft and hard ones, short
-- and long ones, and with every combination of the two drives. If both drives keep their images, a second
-- reset sometimes comes while the drives read the blocks that they have asked for after the first one.
--
-- A drive that keeps its image must not notice that anything has happened: the image stays mounted,
-- a block is in the image completely or not at all, what is in the image arrives on the SD card, and
-- the drive gets the blocks that it asks for after the reset. A drive that is unmounted hears about it
-- once, and its unsaved data is gone.
--
-- This framework is based on the MiSTer project
-- Powered by MiSTer2MEGA65
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

package vdrives_keep_pkg is
   -- Bytes that several processes use: the buffers of the drives, the disk images in the RAM, the files
   type t_memory is protected
      procedure put(drive, address, value : in natural);
      impure function get(drive, address : natural) return natural;
   end protected t_memory;
end package vdrives_keep_pkg;

package body vdrives_keep_pkg is
   type t_memory is protected body
      type t_bytes is array (natural range <>) of natural range 0 to 255;
      variable bytes : t_bytes(0 to 2 * 1024 - 1) := (others => 0);

      procedure put(drive, address, value : in natural) is
      begin
         bytes(drive * 1024 + address) := value;
      end procedure put;

      impure function get(drive, address : natural) return natural is
      begin
         return bytes(drive * 1024 + address);
      end function get;
   end protected body t_memory;
end package body vdrives_keep_pkg;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

library std;
use std.env.all;
use std.textio.all;

use work.vdrives_pkg.all;
use work.vdrives_keep_pkg.all;

entity vdrives_keep_test is
   generic (
      G_RUNS : natural := 1500
   );
end entity vdrives_keep_test;

architecture test of vdrives_keep_test is
   constant C_VDNUM      : natural := 2;
   constant C_BLOCK      : natural := 128;
   constant C_IMAGE      : natural := 512;      -- four blocks
   constant C_WRITTEN    : natural := 1;        -- the drive writes this block..
   constant C_WANTED     : natural := 3;        -- ..and reads this one or the one before after a reset

   -- Registers of a drive
   constant C_BYTES_L    : natural := 3;
   constant C_RD         : natural := 8;
   constant C_WR         : natural := 9;
   constant C_ACK        : natural := 10;
   constant C_B_DIN      : natural := 11;
   constant C_DIRTY      : natural := 12;
   constant C_FLUSHING   : natural := 13;
   constant C_FL_START   : natural := 14;
   constant C_FL_DELAY   : natural := 15;

   subtype t_drives is std_logic_vector(C_VDNUM - 1 downto 0);
   type t_naturals is array (0 to C_VDNUM - 1) of natural;

   signal clk_qnice      : std_logic := '0';
   signal clk_core       : std_logic := '0';
   signal reset_core     : std_logic := '1';
   signal reset_hard     : std_logic := '1';
   signal unmount        : t_drives  := "00";

   signal img_mounted    : t_drives;
   signal img_size       : std_logic_vector(31 downto 0);
   signal drive_mounted  : t_drives;
   signal cache_dirty    : t_drives;
   signal cache_flushing : t_drives;
   signal toggle         : t_drives;

   signal sd_lba         : vd_vec_array(C_VDNUM - 1 downto 0)(31 downto 0) := (others => (others => '0'));
   signal sd_blk_cnt     : vd_vec_array(C_VDNUM - 1 downto 0)(5 downto 0)  := (others => (others => '0'));
   signal sd_rd          : vd_std_array(C_VDNUM - 1 downto 0)              := (others => '0');
   signal sd_wr          : vd_std_array(C_VDNUM - 1 downto 0)              := (others => '0');
   signal sd_ack         : vd_std_array(C_VDNUM - 1 downto 0);
   signal sd_buff_addr   : std_logic_vector(AW downto 0);
   signal sd_buff_dout   : std_logic_vector(DW downto 0);
   signal sd_buff_din    : vd_vec_array(C_VDNUM - 1 downto 0)(DW downto 0) := (others => (others => '0'));
   signal sd_buff_wr     : std_logic;

   signal qnice_addr     : std_logic_vector(27 downto 0) := (others => '0');
   signal qnice_din      : std_logic_vector(15 downto 0) := (others => '0');
   signal qnice_dout     : std_logic_vector(15 downto 0);
   signal qnice_we       : std_logic := '0';

   -- The next reset: "cycles" of clk_qnice after "arm" has changed, "length" cycles of clk_core long
   signal arm            : std_logic := '0';
   signal reset_cycles   : natural := 0;
   signal reset_length   : positive := 1;
   signal reset_is_hard  : std_logic := '0';
   signal reset_done     : std_logic := '0';    -- has the value of arm when the reset is over

   -- What the drives do and see
   signal start_wr       : std_logic := '0';
   signal seed           : natural := 0;        -- of the block that the drives write
   signal forget         : std_logic := '0';    -- a new run begins
   signal written        : t_drives := "00";    -- the block was acknowledged
   signal blocks_read    : t_naturals := (others => 0);
   signal strobes        : t_naturals := (others => 0);
   signal unmounts       : t_naturals := (others => 0);   -- cycles of a strobe with size 0
   signal toggles        : t_naturals := (others => 0);
   signal was_unmounted  : t_drives := "00";
   signal disk_size      : t_naturals := (others => 0);

   shared variable buffers : t_memory;
   shared variable ram     : t_memory;
   shared variable sd_card : t_memory;
begin
   clk_qnice <= not clk_qnice after 10 ns;
   clk_core  <= not clk_core after 15.873 ns;

   i_dut : entity work.vdrives
      generic map (
         VDNUM => C_VDNUM,
         BLKSZ => 0
      )
      port map (
         clk_qnice_i          => clk_qnice,
         clk_core_i           => clk_core,
         reset_core_i         => reset_core,
         img_mounted_o        => img_mounted,
         img_readonly_o       => open,
         img_size_o           => img_size,
         img_type_o           => open,
         drive_mounted_o      => drive_mounted,
         cache_dirty_o        => cache_dirty,
         cache_flushing_o     => cache_flushing,
         sd_lba_i             => sd_lba,
         sd_blk_cnt_i         => sd_blk_cnt,
         sd_rd_i              => sd_rd,
         sd_wr_i              => sd_wr,
         sd_ack_o             => sd_ack,
         sd_buff_addr_o       => sd_buff_addr,
         sd_buff_dout_o       => sd_buff_dout,
         sd_buff_din_i        => sd_buff_din,
         sd_buff_wr_o         => sd_buff_wr,
         qnice_addr_i         => qnice_addr,
         qnice_data_i         => qnice_din,
         qnice_data_o         => qnice_dout,
         qnice_ce_i           => qnice_we,
         qnice_we_i           => qnice_we,
         img_mounted_toggle_o => toggle,
         unmount_on_reset_i   => unmount,
         reset_hard_core_i    => reset_hard
      );

   -- The reset takes both signals at the same time, as the reset button does. A hard reset begins as a
   -- soft one, because the reset manager waits whether the user goes on pressing.
   resets : process
      variable armed : std_logic := '0';
   begin
      wait until arm /= armed;
      armed := arm;
      for i in 1 to reset_cycles loop
         wait until rising_edge(clk_qnice);
      end loop;
      wait until rising_edge(clk_core);
      reset_core <= '1';
      if reset_is_hard = '1' and reset_length > 20 then
         for i in 1 to 10 loop
            wait until rising_edge(clk_core);
         end loop;
      end if;
      reset_hard <= reset_is_hard;
      for i in 1 to reset_length loop
         wait until rising_edge(clk_core);
      end loop;
      reset_core <= '0';
      reset_hard <= '0';
      reset_done <= armed;
   end process resets;

   -- The side of the core that watches the mounts, as a drive of MiSTer does: also during a reset
   watch : process (clk_core)
      variable mounted_d, toggle_d : t_drives := "00";
   begin
      if rising_edge(clk_core) then
         for i in 0 to C_VDNUM - 1 loop
            if img_mounted(i) = '1' and mounted_d(i) = '0' then
               strobes(i)   <= strobes(i) + 1;
               disk_size(i) <= to_integer(unsigned(img_size));
            end if;
            if img_mounted(i) = '1' and unsigned(img_size) = 0 then
               unmounts(i) <= unmounts(i) + 1;
            end if;
            if toggle(i) /= toggle_d(i) then
               toggles(i) <= toggles(i) + 1;
            end if;
            if drive_mounted(i) = '0' then
               was_unmounted(i) <= '1';
            end if;
         end loop;
         if forget = '1' then
            strobes       <= (others => 0);
            unmounts      <= (others => 0);
            toggles       <= (others => 0);
            was_unmounted <= "00";
         end if;
         mounted_d := img_mounted;
         toggle_d  := toggle;
      end if;
   end process watch;

   -- The side of the drive that moves the blocks. It is in the clock domain of QNICE and gets the reset
   -- through a synchronizer. A reset ends its request, and then it asks for the block below its head, each
   -- time for another one. When the acknowledge ends, the drive looks at the block a few cycles later: if
   -- the reset has ended the acknowledge, then it also resets the drive in this time.
   g_drives : for i in 0 to C_VDNUM - 1 generate
      drive : process (clk_qnice)
         variable reset_s  : std_logic_vector(1 downto 0) := "00";
         variable pause    : natural range 0 to 15 := 0;
         variable ack_d    : std_logic := '0';
         variable start_d  : std_logic := '0';
         variable reading  : boolean := false;
         variable writing  : boolean := false;
         variable verdict  : natural range 0 to 8 := 0;
         variable wanted   : natural := C_WANTED;
      begin
         if rising_edge(clk_qnice) then
            if sd_ack(i) = '1' and sd_buff_wr = '1' then
               buffers.put(i, to_integer(unsigned(sd_buff_addr)), to_integer(unsigned(sd_buff_dout)));
            end if;
            sd_buff_din(i) <= std_logic_vector(to_unsigned(buffers.get(i, to_integer(unsigned(sd_buff_addr))), 8));

            if sd_ack(i) = '1' then
               sd_rd(i) <= '0';
               sd_wr(i) <= '0';
            elsif ack_d = '1' and reading then
               verdict := 8;
            elsif ack_d = '1' and writing then
               writing    := false;
               written(i) <= '1';
            end if;

            if verdict /= 0 and reset_s = "00" then
               verdict := verdict - 1;
               if verdict = 0 then
                  reading := false;
                  for k in 0 to C_BLOCK - 1 loop
                     assert buffers.get(i, k) = ram.get(i, wanted * C_BLOCK + k)
                        report "vdrives_keep_test: drive " & integer'image(i) & " got the wrong block, byte " & integer'image(k)
                        severity failure;
                  end loop;
                  blocks_read(i) <= blocks_read(i) + 1;
               end if;
            end if;

            if pause /= 0 then
               pause := pause - 1;
               if pause = 0 and drive_mounted(i) = '1' then
                  wanted    := C_WANTED - 1 when wanted = C_WANTED else C_WANTED;
                  sd_lba(i) <= std_logic_vector(to_unsigned(wanted, 32));
                  sd_rd(i)  <= '1';
                  reading   := true;
               end if;
            end if;
            if start_wr /= start_d and drive_mounted(i) = '1' then
               for k in 0 to C_BLOCK - 1 loop
                  buffers.put(i, k, (k * 3 + i * 91 + seed) mod 256);
               end loop;
               sd_lba(i) <= std_logic_vector(to_unsigned(C_WRITTEN, 32));
               sd_wr(i)  <= '1';
               writing   := true;
            end if;
            start_d := start_wr;

            if reset_s(1) = '1' then
               sd_rd(i)  <= '0';
               sd_wr(i)  <= '0';
               sd_lba(i) <= (others => '0');            -- the firmware must not take this for the address of the block
               reading  := false;
               writing  := false;
               verdict  := 0;
               pause    := 12;
            end if;
            if forget = '1' then
               written(i)     <= '0';
               blocks_read(i) <= 0;
            end if;
            reset_s := reset_s(0) & reset_core;
            ack_d   := sd_ack(i);
         end if;
      end process drive;
   end generate g_drives;

   firmware : process
      variable seed1    : positive := 11;
      variable seed2    : positive := 22;
      variable position : t_naturals := (others => 0);         -- of the write-back
      variable second   : boolean := false;                    -- this run has a second reset
      variable name     : line;

      procedure check(constant condition : in boolean; constant text : in string) is
      begin
         assert condition report "vdrives_keep_test: " & name.all & ": " & text severity failure;
      end procedure check;

      procedure wait_cycles(constant cycles : in positive) is
      begin
         for i in 1 to cycles loop
            wait until falling_edge(clk_qnice);
         end loop;
         wait for 1 ns;
      end procedure wait_cycles;

      procedure qnice_write(constant window, register_no, data : in natural) is
      begin
         qnice_addr <= std_logic_vector(to_unsigned(window * 4096 + register_no, 28));
         qnice_din  <= std_logic_vector(to_unsigned(data, 16));
         qnice_we   <= '1';
         wait_cycles(1);
         qnice_we   <= '0';
      end procedure qnice_write;

      procedure qnice_read(constant window, register_no : in natural; variable data : out natural) is
      begin
         qnice_addr <= std_logic_vector(to_unsigned(window * 4096 + register_no, 28));
         wait_cycles(1);
         data := to_integer(unsigned(qnice_dout));
      end procedure qnice_read;

      -- VD_STROBE_IM
      procedure strobe(constant drive, size : in natural) is
         variable mask : natural;
      begin
         qnice_write(0, 2, size mod 65536);
         qnice_write(0, 3, size / 65536);
         qnice_write(0, 1, 0);
         qnice_write(0, 4, 0);
         wait_cycles(6);
         qnice_read(0, 0, mask);
         qnice_write(0, 0, mask + 2 ** drive);
         wait_cycles(12);
         qnice_write(0, 0, mask);
      end procedure strobe;

      -- HANDLE_IO: one round
      procedure handle_io is
         variable request, address, value : natural;
         variable flushing                : integer := -1;
      begin
         for drive in 0 to C_VDNUM - 1 loop                    -- HANDLE_DRV_RD
            qnice_read(drive + 1, C_RD, request);
            if request = 1 then
               qnice_read(drive + 1, C_BYTES_L, address);
               qnice_write(drive + 1, C_ACK, 1);
               for i in 0 to C_BLOCK - 1 loop
                  qnice_write(0, 5, i);
                  qnice_write(0, 6, ram.get(drive, address + i));
                  qnice_write(0, 7, 1);
                  qnice_write(0, 7, 0);
               end loop;
               qnice_write(drive + 1, C_ACK, 0);
            end if;
         end loop;
         for drive in 0 to C_VDNUM - 1 loop                    -- HANDLE_DRV_WR
            qnice_read(drive + 1, C_WR, request);
            if request = 1 then
               wait_cycles(20);                                -- the firmware needs some instructions for its questions
               qnice_read(drive + 1, C_BYTES_L, address);
               qnice_read(drive + 1, C_WR, request);           -- a reset may have ended the request
            end if;
            if request = 1 then
               for i in 0 to C_BLOCK - 1 loop
                  qnice_write(0, 5, i);
                  qnice_read(drive + 1, C_B_DIN, value);
                  ram.put(drive, address + i, value);
               end loop;
               qnice_write(drive + 1, C_ACK, 3);
               qnice_write(drive + 1, C_ACK, 0);
            end if;
         end loop;

         for drive in C_VDNUM - 1 downto 0 loop                -- FLUSH_CACHE
            qnice_read(drive + 1, C_FLUSHING, value);
            if value = 1 then
               flushing := drive;
            end if;
         end loop;
         if flushing >= 0 then
            for i in 1 to 32 loop
               sd_card.put(flushing, position(flushing), ram.get(flushing, position(flushing)));
               position(flushing) := position(flushing) + 1;
            end loop;
            wait_cycles(32);
            if position(flushing) = C_IMAGE then
               qnice_write(flushing + 1, C_DIRTY, 0);
            end if;
         else
            for drive in 0 to C_VDNUM - 1 loop
               qnice_read(drive + 1, C_FL_START, value);
               if value = 1 then
                  position(drive) := 0;
                  qnice_write(drive + 1, C_FLUSHING, 1);
                  exit;
               end if;
            end loop;
         end if;
      end procedure handle_io;

      procedure start_reset(constant cycles : in natural; constant length : in positive; constant hard : in std_logic) is
      begin
         reset_cycles  <= cycles;
         reset_length  <= length;
         reset_is_hard <= hard;
         arm           <= not arm;
      end procedure start_reset;

      -- Everything is as after a mount of two images
      procedure prepare(constant number : in natural) is
      begin
         start_reset(0, 5, '1');
         wait until reset_done = arm;
         wait for 2 us;
         for drive in 0 to C_VDNUM - 1 loop
            for i in 0 to C_IMAGE - 1 loop
               ram.put(drive, i, (i * 7 + i / C_BLOCK * 31 + drive * 101 + number) mod 256);
               sd_card.put(drive, i, ram.get(drive, i));
            end loop;
            strobe(drive, C_IMAGE);
         end loop;
         position := (others => 0);
         wait for 1 us;
         check(drive_mounted = "11", "no mount after a hard reset");
         forget <= '1';
         wait_cycles(4);
         forget <= '0';
         wait_cycles(4);
      end procedure prepare;

      procedure check_drive(constant drive, number, seed_no, strobes_before : in natural; constant unmounted : in boolean) is
         constant C_NAME : string := "drive " & integer'image(drive);
         variable old_block, new_block : boolean := true;
         variable value, before, block_byte : natural;
      begin
         check(cache_dirty(drive) = '0' and cache_flushing(drive) = '0', C_NAME & " never gets clean");
         if unmounted then
            check(drive_mounted(drive) = '0', C_NAME & " is still mounted");
            check(strobes(drive) = strobes_before + 1 and unmounts(drive) = 8 and toggles(drive) = strobes_before + 1,
                  C_NAME & " does not hear about the unmount once");
         else
            check(was_unmounted(drive) = '0', C_NAME & " was unmounted");
            check(strobes(drive) = strobes_before and toggles(drive) = strobes_before, C_NAME & " hears about the reset");
            check(blocks_read(drive) = 1 or (blocks_read(drive) = 2 and second), C_NAME & " did not get its block after the reset");
            for i in 0 to C_IMAGE - 1 loop
               value  := ram.get(drive, i);
               before := (i * 7 + i / C_BLOCK * 31 + drive * 101 + number) mod 256;
               if i / C_BLOCK = C_WRITTEN then
                  block_byte := ((i mod C_BLOCK) * 3 + drive * 91 + seed_no) mod 256;
                  new_block  := new_block and value = block_byte;
                  old_block  := old_block and value = before;
               else
                  check(value = before, C_NAME & ": another block has changed, byte " & integer'image(i));
               end if;
               check(sd_card.get(drive, i) = value, C_NAME & ": the image did not arrive on the SD card, byte " & integer'image(i));
            end loop;
            check(new_block or (old_block and written(drive) = '0'), C_NAME & ": the block is damaged or lost");
         end if;
      end procedure check_drive;

      variable real_1, real_2 : real;
      variable cycles, length, combination : natural;
      variable hard     : std_logic;
      variable start    : time;
      variable value    : natural;
      type t_lengths is array (natural range <>) of positive;
      constant C_LENGTHS : t_lengths := (1, 2, 5, 40, 200, 2000);
   begin
      -- Power-on with the switch "Unmount on reset" off: everything has to have a value
      name := new string'("power-on");
      wait for 1 us;
      wait_cycles(1);
      qnice_write(1, C_FL_DELAY, 0);                           -- the write-back begins at once
      qnice_write(2, C_FL_DELAY, 0);
      start_reset(0, 5, '1');
      wait until reset_done = arm;
      wait for 2 us;
      check(drive_mounted = "00" and img_mounted = "00" and cache_dirty = "00" and cache_flushing = "00", "wrong state");

      for run in 0 to G_RUNS - 1 loop
         uniform(seed1, seed2, real_1);
         uniform(seed1, seed2, real_2);
         combination := run mod 8;
         hard        := std_logic(to_unsigned(combination / 4, 1)(0));
         length      := C_LENGTHS((run / 8) mod C_LENGTHS'length);
         cycles      := integer(floor(real_1 * 2300.0));
         deallocate(name);
         name := new string'("run " & integer'image(run) & ", reset after " & integer'image(cycles) & " cycles, " &
                             integer'image(length) & " cycles long, hard " & std_logic'image(hard) & ", unmount " &
                             integer'image(combination mod 4));
         prepare(run);
         unmount  <= std_logic_vector(to_unsigned(combination mod 4, 2));
         seed     <= run mod 200 + 1;
         wait_cycles(4);
         start_wr <= not start_wr;
         start_reset(cycles, length, hard);
         start  := now;
         second := false;
         while reset_done /= arm or now - start < 60 us loop
            handle_io;
            if run mod 16 = 8 and reset_done = arm and not second then
               second := true;
               start  := now;
               start_reset(integer(floor(real_2 * 1300.0)), length, '0');
               wait_cycles(1);
            end if;
         end loop;
         for i in 1 to 120 loop
            handle_io;
         end loop;
         for drive in 0 to C_VDNUM - 1 loop
            check_drive(drive, run, run mod 200 + 1, 0, hard = '1' or unmount(drive) = '1');
         end loop;
      end loop;

      -- The user replaces the image of drive 1 while a reset comes. A drive that keeps its image has to
      -- get the new one, because the firmware has overwritten the old one already.
      for run in 0 to 239 loop
         combination := run mod 4;
         length      := C_LENGTHS((run / 4) mod C_LENGTHS'length);
         cycles      := run / 24 * 3 + run / 24 mod 2;
         deallocate(name);
         name := new string'("mount " & integer'image(run) & ", reset after " & integer'image(cycles) & " cycles, " &
                             integer'image(length) & " cycles long, unmount " & integer'image(combination));
         prepare(run);
         unmount <= std_logic_vector(to_unsigned(combination, 2));
         wait_cycles(4);
         start_reset(cycles, length, '0');
         strobe(1, 65536 + 512);
         wait until reset_done = arm for 100 us;
         wait for 5 us;
         check(disk_size(0) = 0 xor drive_mounted(0) = '1', "drive 0 believes something else than vdrives.vhd");
         if unmount(1) = '0' then
            check(drive_mounted(1) = '1' and disk_size(1) = 65536 + 512, "drive 1 did not get the new image");
            check(strobes(1) = 1 and toggles(1) = 1, "wrong number of events for drive 1");
         elsif length >= 40 then
            check(disk_size(1) = 0 xor drive_mounted(1) = '1', "drive 1 believes something else than vdrives.vhd");
         end if;
         for i in 1 to 40 loop
            handle_io;
         end loop;
      end loop;

      -- The delay of the write-back counts from the last write, not from the reset
      qnice_write(1, C_FL_DELAY, 1);
      qnice_write(2, C_FL_DELAY, 1);
      deallocate(name);
      name := new string'("delay");
      prepare(1);
      unmount  <= "10";
      wait_cycles(4);
      start_wr <= not start_wr;
      start_reset(25000, 5000, '0');
      wait_cycles(4);
      handle_io;
      start := now;
      qnice_read(1, C_DIRTY, value);
      check(value = 1, "the drive has written");
      qnice_addr <= std_logic_vector(to_unsigned(4096 + C_FL_START, 28));
      wait until qnice_dout(0) = '1' for 2 ms;
      check(now - start > 990 us and now - start < 1010 us, "the write-back starts after " & time'image(now - start));
      check(cache_dirty = "01" and drive_mounted = "01", "drive 1 is still there");

      report "vdrives_keep_test: PASS" severity note;
      finish;
   end process firmware;
end architecture test;
