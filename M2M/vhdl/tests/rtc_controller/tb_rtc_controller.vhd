----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: the running clock of rtc_controller.vhd and the flag that announces a
-- new time (bit 64 of rtc_o)
--
-- The internal timer gets a tick in every clock here, not every 10 ms. The bench
-- compares it with a model that counts days and calculates the date from them:
--
--    * G_HOURS hours without a stop, over midnight at the end of a year
--    * midnight of every day of G_YEARS years, from January 1st, 2000 on. With 100
--      years the last midnight is the one from 2099 back to 2000.
--    * midnight of dates that do not exist, such as February 30th
--
-- The bench also plays the I2C controller with the clock chip behind it, and checks
-- that bit 64 flips once for each time that was read from the chip, in the same
-- clock as the new time, and never for another reason. Cores load the time into a
-- clock of their own at each flip, also over a time that the software of the machine
-- has set there. A flip at each second would take that time away.
-- The chip gets a new time only by a command, never by a reset, and it gets the time
-- that was set. The time arrives at every hour of the day, also from the chip of R3
-- when it counts the hours from 1 to 12.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_rtc_controller is
   generic (
      G_BOARD : string  := "MEGA65_R6";
      G_HOURS : natural := 2;
      G_YEARS : natural := 100
   );
end entity tb_rtc_controller;

architecture simulation of tb_rtc_controller is

   -- The registers 0 to 7: hundredths, seconds, minutes, hours, day, month, year, day of the week
   type regs_t is array (0 to 7) of std_logic_vector(7 downto 0);

   constant C_DAY     : natural := 24 * 60 * 60 * 100;      -- hundredths of a second
   constant C_CENTURY : natural := 36525;                   -- days from 2000 to 2099

   constant C_STOP    : std_logic_vector(7 downto 0) := X"00";
   constant C_READ    : std_logic_vector(7 downto 0) := X"02";
   constant C_WRITE   : std_logic_vector(7 downto 0) := X"04";
   constant C_START   : std_logic_vector(7 downto 0) := X"08";

   pure function bcd(value : natural) return std_logic_vector is
   begin
      return std_logic_vector(to_unsigned(value / 10, 4)) & std_logic_vector(to_unsigned(value mod 10, 4));
   end function bcd;

   -- The model: date and time from the number of the day (0 = January 1st, 2000, a Saturday) and
   -- the hundredths since midnight. The year of this calculation begins in March, so that the day
   -- that only leap years have is the last one of the year. After 2099 the years start again with 00,
   -- the days of the week go on.
   pure function to_regs(day_number : natural; hundredths : natural) return regs_t is
      variable days  : natural;
      variable year  : natural;
      variable month : natural;                             -- 0 = March
      variable res   : regs_t;
   begin
      days   := day_number mod C_CENTURY + 1401;            -- days since March 1st, 1996
      year   := (4 * days + 3) / 1461;                      -- years since then
      days   := days - (1461 * year) / 4;                   -- days since March 1st of this year
      month  := (5 * days + 2) / 153;
      res(0) := bcd(hundredths mod 100);
      res(1) := bcd(hundredths / 100 mod 60);
      res(2) := bcd(hundredths / 6000 mod 60);
      res(3) := bcd(hundredths / 360000);
      res(4) := bcd(days - (153 * month + 2) / 5 + 1);
      if month < 10 then
         res(5) := bcd(month + 3);
         res(6) := bcd((year + 96) mod 100);
      else
         res(5) := bcd(month - 9);
         res(6) := bcd((year + 97) mod 100);
      end if;
      res(7) := bcd((day_number + 5) mod 7);                -- 0 = Monday
      return res;
   end function to_regs;

   -- The hours in the chip of R3. Bit 7: it counts from 0 to 23. Without this bit it counts 12, 1, 2
   -- .. 11 for each half of the day, and bit 5 is set in the second half.
   pure function hours_r3(hours : std_logic_vector(7 downto 0); twelve : boolean) return std_logic_vector is
      variable number : natural;
   begin
      if not twelve then
         return hours or X"80";
      end if;
      number := to_integer(unsigned(hours(7 downto 4))) * 10 + to_integer(unsigned(hours(3 downto 0)));
      if number < 12 then
         return bcd((number + 11) mod 12 + 1);
      else
         return bcd((number + 11) mod 12 + 1) or X"20";
      end if;
   end function hours_r3;

   pure function to_text(regs : regs_t) return string is
   begin
      return "20" & to_hstring(regs(6)) & "-" & to_hstring(regs(5)) & "-" & to_hstring(regs(4)) & " " &
             to_hstring(regs(3)) & ":" & to_hstring(regs(2)) & ":" & to_hstring(regs(1)) & "." &
             to_hstring(regs(0)) & " day of the week " & to_hstring(regs(7));
   end function to_text;

   signal clk         : std_logic := '0';
   signal rst         : std_logic := '1';
   signal running     : std_logic := '1';

   signal rtc         : std_logic_vector(64 downto 0);
   signal cpu_ce      : std_logic := '0';
   signal cpu_we      : std_logic := '0';
   signal cpu_addr    : std_logic_vector( 7 downto 0) := X"00";
   signal cpu_wr_data : std_logic_vector(15 downto 0) := X"0000";
   signal cpu_rd_data : std_logic_vector(15 downto 0);

   signal i2c_ce      : std_logic;
   signal i2c_we      : std_logic;
   signal i2c_addr    : std_logic_vector( 7 downto 0);
   signal i2c_wr_data : std_logic_vector(15 downto 0);
   signal i2c_rd_data : std_logic_vector(15 downto 0);
   signal i2c_busy    : natural range 0 to 20 := 0;

   type words_t is array (natural range <>) of std_logic_vector(15 downto 0);
   signal chip        : regs_t := to_regs(0, 0);
   signal chip_words  : words_t(0 to 3);
   signal chip_twelve : boolean := false;                   -- R3: the chip counts from 1 to 12

   signal flips       : natural := 0;
   signal wrong_flips : natural := 0;
   signal chip_writes : natural := 0;
   signal chip_set    : regs_t;                             -- the time of the last write

begin

   clk <= not clk after 10 ns when running = '1';

   dut : entity work.rtc_controller
      generic map (
         G_CLK_SPEED_HZ  => 100,
         G_BOARD         => G_BOARD
      )
      port map (
         clk_i           => clk,
         rst_i           => rst,
         rtc_o           => rtc,
         cpu_s_wait_o    => open,
         cpu_s_ce_i      => cpu_ce,
         cpu_s_we_i      => cpu_we,
         cpu_s_addr_i    => cpu_addr,
         cpu_s_wr_data_i => cpu_wr_data,
         cpu_s_rd_data_o => cpu_rd_data,
         cpu_m_wait_i    => '0',
         cpu_m_ce_o      => i2c_ce,
         cpu_m_we_o      => i2c_we,
         cpu_m_addr_o    => i2c_addr,
         cpu_m_wr_data_o => i2c_wr_data,
         cpu_m_rd_data_i => i2c_rd_data
      );

   ----------------------------------------------------------------------------------
   -- The I2C controller and the clock chip: rtc_master.vhd describes the order of
   -- the bytes. The byte that comes first is in the upper half of a word.
   ----------------------------------------------------------------------------------

   chip_r3 : if G_BOARD = "MEGA65_R3" generate
      chip_words <= (chip(1) & chip(2), hours_r3(chip(3), chip_twelve) & chip(4), chip(5) & chip(6), chip(7) & X"00");
   else generate
      chip_words <= (chip(0) & chip(1), chip(2) & chip(3), chip(7) & chip(4), chip(5) & chip(6));
   end generate chip_r3;

   i2c_rd_data <= chip_words(to_integer(unsigned(i2c_addr(1 downto 0)))) when i2c_addr < X"80" else
                  X"0001" when i2c_busy = 0 else
                  X"0000";

   i2c_proc : process (clk)
      variable words : words_t(0 to 4);

      -- Byte 0 of a write is the address in the chip, byte 1 goes to this address
      impure function sent(number : natural) return std_logic_vector is
      begin
         if number mod 2 = 0 then
            return words(number / 2)(15 downto 8);
         else
            return words(number / 2)(7 downto 0);
         end if;
      end function sent;
   begin
      if rising_edge(clk) then
         if i2c_ce = '1' and i2c_we = '1' and i2c_addr <= X"04" then
            words(to_integer(unsigned(i2c_addr(2 downto 0)))) := i2c_wr_data;
         end if;
         if i2c_ce = '1' and i2c_we = '1' and i2c_addr = X"F0" then
            i2c_busy <= 20;
            -- Bit 0 is 0 for a write, bits 8 to 11 are the number of bytes. Shorter writes only
            -- set the address or switch the chip to its write mode.
            if i2c_wr_data(0) = '0' and i2c_wr_data(11 downto 8) >= X"8" then
               chip_writes <= chip_writes + 1;
               assert sent(0) = X"00"
                  report "tb_rtc_controller: the write does not begin at address 0 of the chip"
                  severity failure;
               if G_BOARD = "MEGA65_R3" then
                  -- This chip has no hundredths. Bit 7 of the hours: it counts from 0 to 23.
                  chip_set <= (chip_set(0), sent(1), sent(2), sent(3) xor X"80", sent(4), sent(5), sent(6), sent(7));
               else
                  chip_set <= (sent(1), sent(2), sent(3), sent(4), sent(6), sent(7), sent(8), sent(5));
               end if;
            end if;
         elsif i2c_busy > 0 then
            i2c_busy <= i2c_busy - 1;
         end if;
      end if;
   end process i2c_proc;

   ----------------------------------------------------------------------------------
   -- Count the flips of bit 64. Each has to come with the time of the chip.
   ----------------------------------------------------------------------------------

   flip_proc : process
      variable last : std_logic;
   begin
      wait until falling_edge(clk) and rst = '0';
      last := rtc(64);
      loop
         wait until falling_edge(clk);
         if rst = '0' and rtc(64) /= last then
            flips <= flips + 1;
            if rtc(55 downto 0) /= chip(7) & chip(6) & chip(5) & chip(4) & chip(3) & chip(2) & chip(1) then
               wrong_flips <= wrong_flips + 1;
            end if;
         end if;
         last := rtc(64);
      end loop;
   end process flip_proc;

   ----------------------------------------------------------------------------------
   -- The test. Everything happens at the falling edge.
   ----------------------------------------------------------------------------------

   test_proc : process
      variable errors : natural := 0;

      procedure error(message : string) is
      begin
         report message severity warning;
         errors := errors + 1;
         assert errors < 10
            report "tb_rtc_controller: too many errors"
            severity failure;
      end procedure error;

      -- Compare all registers and the vector for the core. Register 0 is on the CPU bus.
      procedure check(expected : regs_t; message : string) is
         variable got : regs_t;
      begin
         for i in 1 to 7 loop
            got(i) := rtc(8 * i - 1 downto 8 * i - 8);
         end loop;
         got(0) := cpu_rd_data(7 downto 0);
         if got /= expected then
            error(message & ": got " & to_text(got) & ", expected " & to_text(expected));
         end if;
         if rtc(63 downto 56) /= X"40" then
            error(message & ": bits 63 to 56 are " & to_hstring(rtc(63 downto 56)));
         end if;
      end procedure check;

      procedure check_flips(expected : natural; message : string) is
      begin
         wait until falling_edge(clk);
         if flips /= expected then
            error(message & ": bit 64 flipped " & integer'image(flips) & " times, expected " &
                  integer'image(expected));
         end if;
         if wrong_flips /= 0 then
            error(message & ": bit 64 flipped without the time of the chip");
         end if;
      end procedure check_flips;

      procedure write_reg(addr : natural; data : std_logic_vector(7 downto 0)) is
      begin
         cpu_addr    <= std_logic_vector(to_unsigned(addr, 8));
         cpu_wr_data <= X"00" & data;
         cpu_ce      <= '1';
         cpu_we      <= '1';
         wait until falling_edge(clk);
         cpu_ce      <= '0';
         cpu_we      <= '0';
         cpu_addr    <= X"00";
      end procedure write_reg;

      -- Wait until the command register shows that the transfer is over
      procedure wait_for_chip is
      begin
         cpu_addr <= X"08";
         wait until falling_edge(clk);
         for i in 0 to 2000 loop
            exit when cpu_rd_data(2 downto 0) = "000";
            wait until falling_edge(clk);
         end loop;
         if cpu_rd_data(2 downto 0) /= "000" then
            error("the transfer does not end");
         end if;
         wait until falling_edge(clk);
         cpu_addr <= X"00";
         wait for 1 ns;
      end procedure wait_for_chip;

      -- Stop the timer, set it and start it. The next clock brings the first tick.
      procedure set_time(regs : regs_t) is
      begin
         write_reg(8, C_STOP);
         for i in regs'range loop
            write_reg(i, regs(i));
         end loop;
         write_reg(8, C_START);
         wait for 1 ns;
      end procedure set_time;

      -- Let a date that does not exist run over midnight
      procedure check_odd_date(year, month, day, next_month, next_day : natural) is
         variable regs : regs_t;
      begin
         regs := (X"99", X"59", X"59", X"23", bcd(day), bcd(month), bcd(year), X"02");
         set_time(regs);
         check(regs, "odd date");
         wait until falling_edge(clk);
         check((X"00", X"00", X"00", X"00", bcd(next_day), bcd(next_month), bcd(year), X"03"),
               "midnight after " & to_text(regs));
      end procedure check_odd_date;

      constant C_RESET_VALUE   : std_logic_vector(64 downto 0) := "0" & X"40_00_00_01_01_00_00_00";
      constant C_SET_TIME      : regs_t := (X"44", X"45", X"46", X"17", X"15", X"08", X"31", X"04");
      constant C_LEAP_DAY      : natural := 8825;           -- February 29th, 2024
      constant C_NEW_YEARS_EVE : natural := 8765;           -- December 31st, 2023
      variable first           : natural;
      variable day             : natural;
      variable now             : natural;
      variable expected        : natural;
   begin
      -- The model itself
      assert to_text(to_regs(0, 0))                       = "2000-01-01 00:00:00.00 day of the week 05" and
             to_text(to_regs(59, 0))                      = "2000-02-29 00:00:00.00 day of the week 01" and
             to_text(to_regs(C_NEW_YEARS_EVE, C_DAY - 1)) = "2023-12-31 23:59:59.99 day of the week 06" and
             to_text(to_regs(C_LEAP_DAY, 4_530_678))      = "2024-02-29 12:35:06.78 day of the week 03" and
             to_text(to_regs(C_CENTURY - 1, 0))           = "2099-12-31 00:00:00.00 day of the week 03"
         report "tb_rtc_controller: the model is wrong"
         severity failure;

      -- After a reset the controller reads the chip on its own
      chip <= to_regs(C_LEAP_DAY, 4_530_600);
      wait until falling_edge(clk);
      wait until falling_edge(clk);
      if rtc /= C_RESET_VALUE then
         error("wrong value during the reset");
      end if;
      rst <= '0';
      wait_for_chip;
      expected := 1;
      check_flips(expected, "first read of the chip");
      if rtc(55 downto 24) /= X"03_24_02_29" then
         error("the date of the chip did not arrive");
      end if;

      -- Some hours without a stop, half of them before midnight
      if G_HOURS > 0 then
         first := C_DAY - G_HOURS * C_DAY / 48;
         set_time(to_regs(C_NEW_YEARS_EVE, first));
         for tick in 0 to G_HOURS * C_DAY / 24 loop
            now := first + tick;
            check(to_regs(C_NEW_YEARS_EVE + now / C_DAY, now mod C_DAY), "hours without a stop");
            wait until falling_edge(clk);
         end loop;
         check_flips(expected, "hours without a stop");
      end if;

      -- Midnight of every day
      day := 0;
      while day < C_CENTURY and day < G_YEARS * 366 loop
         set_time(to_regs(day, C_DAY - 2));
         for tick in 0 to 3 loop
            now := C_DAY - 2 + tick;
            check(to_regs(day + now / C_DAY, now mod C_DAY), "midnight");
            wait until falling_edge(clk);
         end loop;
         day := day + 1;
      end loop;

      -- Dates that a wrongly set chip can deliver
      check_odd_date(23,  2, 29,  3, 1);
      check_odd_date(24,  2, 30,  3, 1);
      check_odd_date(23,  2, 31,  3, 1);
      check_odd_date(23,  4, 31,  5, 1);
      check_odd_date(23,  6,  0,  6, 1);
      check_flips(expected, "the running timer and writes of the CPU");

      -- Reads of the chip, always with the same time
      for i in 1 to 3 loop
         chip <= to_regs(C_NEW_YEARS_EVE, 4_530_600);
         write_reg(8, C_STOP);
         write_reg(8, C_READ);
         wait_for_chip;
         check(to_regs(C_NEW_YEARS_EVE, 4_530_600), "read of the chip");
         expected := expected + 1;
         check_flips(expected, "read of the chip");
      end loop;

      -- Every hour of the day
      for twelve in false to true loop
         exit when twelve and G_BOARD /= "MEGA65_R3";
         chip_twelve <= twelve;
         for hour in 0 to 23 loop
            chip <= to_regs(C_NEW_YEARS_EVE, hour * 360_000 + 209_600);
            write_reg(8, C_STOP);
            write_reg(8, C_READ);
            wait_for_chip;
            check(to_regs(C_NEW_YEARS_EVE, hour * 360_000 + 209_600), "read of the chip with hours register " &
                  to_hstring(chip_words(1)(15 downto 8)));
            expected := expected + 1;
         end loop;
         check_flips(expected, "reads of the chip at every hour");
      end loop;
      chip_twelve <= false;

      -- A read that starts the timer again: the timer goes on from the time of the chip
      chip <= to_regs(C_LEAP_DAY, C_DAY - 100);
      write_reg(8, C_READ or C_START);
      wait_for_chip;
      expected := expected + 1;
      check_flips(expected, "read of the chip with a start");
      for tick in 1 to 200 loop
         wait until falling_edge(clk);
      end loop;
      if rtc(55 downto 8) /= X"04_24_03_01_00_00" then
         error("the timer does not go on after a read of the chip");
      end if;

      -- A reset while the flag is set. Afterwards the controller reads the chip again.
      if rtc(64) /= '1' then
         error("the flag is not set before the second reset");
      end if;
      rst <= '1';
      wait until falling_edge(clk);
      if rtc /= C_RESET_VALUE then
         error("wrong value during the second reset");
      end if;
      rst <= '0';
      wait_for_chip;
      expected := expected + 1;
      check_flips(expected, "read of the chip after the second reset");

      -- A write to the chip
      write_reg(8, C_STOP);
      for i in C_SET_TIME'range loop
         write_reg(i, C_SET_TIME(i));
      end loop;
      write_reg(8, C_WRITE);
      wait_for_chip;
      check_flips(expected, "write to the chip");
      if chip_writes /= 1 then
         error("write to the chip: the chip was written " & integer'image(chip_writes) & " times");
      end if;
      if chip_set(1 to 7) /= C_SET_TIME(1 to 7) or
         (chip_set(0) /= C_SET_TIME(0) and G_BOARD /= "MEGA65_R3") then
         error("write to the chip: got " & to_text(chip_set) & ", expected " & to_text(C_SET_TIME));
      end if;

      -- A reset after the write: the controller reads the chip again and does not repeat the write
      rst <= '1';
      wait until falling_edge(clk);
      rst <= '0';
      wait_for_chip;
      expected := expected + 1;
      check_flips(expected, "read of the chip after a write and a reset");
      if chip_writes /= 1 then
         error("the reset wrote to the chip");
      end if;

      report "tb_rtc_controller: " & integer'image(day) & " midnights, bit 64 flipped " &
             integer'image(flips) & " times for " & integer'image(expected) & " reads of the chip";
      assert errors = 0
         report "tb_rtc_controller: " & integer'image(errors) & " errors"
         severity failure;
      report "tb_rtc_controller: done";
      running <= '0';
      wait;
   end process test_proc;

end architecture simulation;
