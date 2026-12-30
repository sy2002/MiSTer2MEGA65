----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Test of the reset button while a drive holds data that is not saved yet
--
-- The way of a short press is the real one: vdrives.vhd reports the unsaved data, CORE/vhdl/mega65.vhd
-- makes main_prevent_reset_o of it, framework.vhd takes it into the clock domain of the board, and
-- reset_manager.vhd decides about the press. The clock of the reset manager is told to be slow, so that
-- 20 milliseconds take 20 microseconds.
--
-- A block is unsaved from the moment in which the drive hands it in, and not only when the firmware has
-- taken it: the firmware may be busy for a long time, for example while it loads a file.
--
-- This framework is based on the MiSTer project
-- Powered by MiSTer2MEGA65
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;

library xpm;
use xpm.vcomponents.all;

use work.vdrives_pkg.all;

entity vdrives_reset_test is
end entity vdrives_reset_test;

architecture test of vdrives_reset_test is
   constant C_VDNUM      : natural := 2;
   constant C_SPEED      : natural := 100_000;              -- cycles per "second" of the reset manager
   constant C_MS         : time    := (C_SPEED / 1000) * 10 ns;

   -- Registers of a drive
   constant C_WR         : natural := 9;
   constant C_ACK        : natural := 10;
   constant C_DIRTY      : natural := 12;

   signal clk_sys        : std_logic := '0';                -- the board
   signal clk_qnice      : std_logic := '0';
   signal clk_core       : std_logic := '0';

   signal power_on       : std_logic := '1';                -- the clock of the core is not stable yet
   signal button_n       : std_logic := '1';
   signal reset_m2m_n    : std_logic;
   signal reset_core_n   : std_logic;
   signal prevent        : std_logic;                       -- main_prevent_reset_o
   signal sys_prevent    : std_logic;
   signal reset_core     : std_logic;                       -- the reset in the clock domain of the core
   signal reset_core_in  : std_logic;

   signal drive_mounted  : std_logic_vector(C_VDNUM - 1 downto 0);
   signal cache_dirty    : std_logic_vector(C_VDNUM - 1 downto 0);
   signal sd_wr          : vd_std_array(C_VDNUM - 1 downto 0) := (others => '0');
   signal sd_rd          : vd_std_array(C_VDNUM - 1 downto 0) := (others => '0');
   signal sd_ack         : vd_std_array(C_VDNUM - 1 downto 0);

   signal qnice_addr     : std_logic_vector(27 downto 0) := (others => '0');
   signal qnice_din      : std_logic_vector(15 downto 0) := (others => '0');
   signal qnice_dout     : std_logic_vector(15 downto 0);
   signal qnice_we       : std_logic := '0';

   signal start_wr       : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
   signal stop_wr        : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');

   -- Counts how often the core was reset, and how often "unsaved data" ended
   signal resets         : natural := 0;
   signal ends           : natural := 0;
begin
   clk_sys   <= not clk_sys   after 5 ns;
   clk_qnice <= not clk_qnice after 10 ns;
   clk_core  <= not clk_core  after 9.259 ns;

   i_dut : entity work.vdrives
      generic map (
         VDNUM => C_VDNUM
      )
      port map (
         clk_qnice_i       => clk_qnice,
         clk_core_i        => clk_core,
         reset_core_i      => reset_core,
         img_mounted_o     => open,
         img_readonly_o    => open,
         img_size_o        => open,
         img_type_o        => open,
         drive_mounted_o   => drive_mounted,
         cache_dirty_o     => cache_dirty,
         cache_flushing_o  => open,
         sd_lba_i          => (others => (others => '0')),
         sd_blk_cnt_i      => (others => (others => '0')),
         sd_rd_i           => sd_rd,
         sd_wr_i           => sd_wr,
         sd_ack_o          => sd_ack,
         sd_buff_addr_o    => open,
         sd_buff_dout_o    => open,
         sd_buff_din_i     => (others => (others => '0')),
         sd_buff_wr_o      => open,
         qnice_addr_i      => qnice_addr,
         qnice_data_i      => qnice_din,
         qnice_data_o      => qnice_dout,
         qnice_ce_i        => qnice_we,
         qnice_we_i        => qnice_we
      );

   -- As in CORE/vhdl/mega65.vhd
   prevent <= '0' when cache_dirty = (cache_dirty'range => '0') else '1';

   -- As in M2M/vhdl/framework.vhd
   i_main2sys : xpm_cdc_single
      generic map (
         SRC_INPUT_REG => 1
      )
      port map (
         src_clk  => clk_core,
         src_in   => prevent,
         dest_clk => clk_sys,
         dest_out => sys_prevent
      );

   i_reset_manager : entity work.reset_manager
      generic map (
         BOARD_CLK_SPEED => C_SPEED
      )
      port map (
         CLK               => clk_sys,
         RESET_N           => button_n,
         hold_core_reset_i => sys_prevent,
         reset_m2m_n_o     => reset_m2m_n,
         reset_core_n_o    => reset_core_n
      );

   -- As in the board tops
   reset_core_in <= not (reset_core_n and reset_m2m_n) or power_on;

   i_sys2main : xpm_cdc_single
      generic map (
         SRC_INPUT_REG => 0
      )
      port map (
         src_clk  => clk_sys,
         src_in   => reset_core_in,
         dest_clk => clk_core,
         dest_out => reset_core
      );

   count : process (clk_core)
      variable reset_d   : std_logic := '1';
      variable prevent_d : std_logic := '0';
   begin
      if rising_edge(clk_core) then
         if reset_core = '1' and reset_d = '0' then
            resets <= resets + 1;
         end if;
         if prevent = '0' and prevent_d = '1' then
            ends <= ends + 1;
         end if;
         reset_d   := reset_core;
         prevent_d := prevent;
      end if;
   end process count;

   -- A reset forgets everything that is not saved, also if a drive goes on waiting. Otherwise the drive
   -- would stop a reset that has already begun.
   check_reset : process
   begin
      wait until reset_core = '1' and power_on = '0';
      wait for 1 us;
      assert cache_dirty = "00" report "vdrives_reset_test: during a reset cache_dirty_o is " & to_string(cache_dirty)
         severity failure;
   end process check_reset;

   -- The write request of a drive of MiSTer: it ends with the acknowledge, or when the drive is reset.
   -- The reset of the core resets drive 0. Drive 1 has a reset of its own.
   drives : process (clk_qnice)
   begin
      if rising_edge(clk_qnice) then
         for i in 0 to C_VDNUM - 1 loop
            if sd_ack(i) = '1' or stop_wr(i) = '1' or (reset_core = '1' and i = 0) then
               sd_wr(i) <= '0';
            elsif start_wr(i) = '1' then
               sd_wr(i) <= '1';
            end if;
         end loop;
      end if;
   end process drives;

   stimulus : process
      procedure check(constant condition : in boolean; constant text : in string) is
      begin
         assert condition report "vdrives_reset_test: " & text severity failure;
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

      procedure check_register(constant drive, register_no, value : in natural; constant text : in string) is
      begin
         qnice_addr <= std_logic_vector(to_unsigned((drive + 1) * 4096 + register_no, 28));
         wait_cycles(1);
         check(to_integer(unsigned(qnice_dout)) = value, text & ": register " & integer'image(register_no) &
               " of drive " & integer'image(drive) & " is " & integer'image(to_integer(unsigned(qnice_dout))));
      end procedure check_register;

      -- The firmware mounts an image in each drive
      procedure mount is
      begin
         qnice_write(0, 2, 16#AB00#);
         qnice_write(0, 3, 2);
         wait_cycles(20);
         qnice_write(0, 0, 3);
         wait_cycles(20);
         qnice_write(0, 0, 0);
         wait_cycles(20);
         check(drive_mounted = "11", "the images are not mounted");
      end procedure mount;

      procedure hand_in(constant drive : in natural) is
      begin
         start_wr(drive) <= '1';
         wait_cycles(1);
         start_wr(drive) <= '0';
         wait_cycles(20);                       -- into the clock domain of the core
      end procedure hand_in;

      -- The drive is reset
      procedure take_back(constant drive : in natural) is
      begin
         stop_wr(drive) <= '1';
         wait_cycles(1);
         stop_wr(drive) <= '0';
         wait_cycles(20);
      end procedure take_back;

      -- The firmware has copied the block
      procedure acknowledge(constant drive : in natural) is
      begin
         qnice_write(drive + 1, C_ACK, 1);
         wait_cycles(20);
         qnice_write(drive + 1, C_ACK, 0);
         wait_cycles(20);
         check(sd_wr(drive) = '0', "the drive still waits");
      end procedure acknowledge;

      -- Press the button, and say how often this resets the core
      procedure press(constant duration : in time; constant expected : in natural; constant text : in string) is
         variable before : natural;
      begin
         before   := resets;
         button_n <= '0';
         wait for duration;
         button_n <= '1';
         wait for 20 * C_MS + 60 * C_MS;        -- the contacts, and the duration of the reset
         wait_cycles(20);
         if expected = 0 then
            check(resets = before, text & ": the reset button takes away unsaved data");
            check(drive_mounted = "11", text & ": the images are gone");
         else
            check(resets = before + 1, text & ": the reset button does nothing");
            check(drive_mounted = "00", text & ": the images are still mounted");
         end if;
      end procedure press;

      variable before : natural;
   begin
      wait for 100 * C_MS;
      power_on <= '0';
      wait_cycles(20);
      check(reset_core = '0', "the reset after power-on does not end");
      check(cache_dirty = "00", "unsaved data after power-on");
      mount;
      press(30 * C_MS, 1, "nothing unsaved");

      for drive in 0 to C_VDNUM - 1 loop
         -- The firmware has not taken the block yet
         mount;
         before := ends;
         hand_in(drive);
         check_register(drive, C_WR, 1, "a block waits");
         press(30 * C_MS, 0, "a block waits");
         check(sd_wr(drive) = '1', "the block is gone");
         check(cache_dirty = std_logic_vector(to_unsigned(2 ** drive, C_VDNUM)), "a block waits: cache_dirty_o is " &
               to_string(cache_dirty));

         -- For the firmware this register means its own cache: nothing to write to the SD card yet
         check_register(drive, C_DIRTY, 0, "a block waits");
         check_register(1 - drive, C_DIRTY, 0, "a block waits");

         -- The firmware takes the block. Now it is in the cache.
         acknowledge(drive);
         check_register(drive, C_DIRTY, 1, "the block is in the cache");
         press(30 * C_MS, 0, "the block is in the cache");

         -- The next block comes before the first one is on the SD card. The firmware says "clean" for the
         -- first one, and the other one still waits.
         hand_in(drive);
         qnice_write(drive + 1, C_DIRTY, 0);
         wait_cycles(20);
         check_register(drive, C_DIRTY, 0, "the second block waits");
         check(ends = before, "between the two blocks the data counts as saved");
         press(30 * C_MS, 0, "the second block waits");

         -- Everything is on the SD card
         acknowledge(drive);
         qnice_write(drive + 1, C_DIRTY, 0);
         wait_cycles(20);
         check(ends = before + 1 and cache_dirty = "00", "everything is saved, and cache_dirty_o is " & to_string(cache_dirty));
         press(30 * C_MS, 1, "everything is saved");

         -- A drive that takes back its request, because it was reset, has nothing to save
         mount;
         hand_in(drive);
         take_back(drive);
         check(cache_dirty = "00", "a request that was taken back: cache_dirty_o is " & to_string(cache_dirty));
         press(30 * C_MS, 1, "a request that was taken back");

         -- A drive that waits for data to read has nothing to save either
         mount;
         sd_rd(drive) <= '1';
         wait_cycles(20);
         check(cache_dirty = "00", "a drive reads: cache_dirty_o is " & to_string(cache_dirty));
         press(30 * C_MS, 1, "a drive reads");
         sd_rd(drive) <= '0';
         wait_cycles(20);

         -- A long press always resets
         mount;
         hand_in(drive);
         press(1600 * C_MS, 1, "long press while a block waits");
         take_back(drive);
         check(cache_dirty = "00", "after the long press cache_dirty_o is " & to_string(cache_dirty));
         mount;
         press(30 * C_MS, 1, "after the long press");
      end loop;

      report "vdrives_reset_test: PASS" severity note;
      finish;
   end process stimulus;
end architecture test;
