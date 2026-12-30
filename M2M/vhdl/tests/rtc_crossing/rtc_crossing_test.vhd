----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: the way of the date and time (main_rtc_i of the core) from the clock
-- domain of QNICE through the real framework.vhd into the clock domain of the core
--
-- run.py gives each bit its own delay on the way between the two clocks, as in an
-- FPGA: from 0 to almost 8 ns, the limit in M2M/common.xdc. The clock of the core
-- has no relation to the one of QNICE.
--
-- The vector changes as rtc_controller.vhd changes it: a new time together with
-- a flip of bit 64, and some clocks later the next second without a flip. The time
-- itself is random, so that many bits change at once.
--
-- In each clock the core has to see a time that the vector really had, and never
-- one from before the last. A core that loads the vector in the clock in which bit
-- 64 flips, as the C64 and the Amiga core do, then always gets a complete time.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.math_real.all;
use work.rtc_crossing_pkg.all;
use work.video_modes_pkg.all;                               -- for the ports that run.py adds

entity rtc_crossing_test is
   generic (
      G_CORE_CLK_PS : positive                              -- period of the clock of the core
   );
end entity rtc_crossing_test;

architecture simulation of rtc_crossing_test is

   constant C_READS   : natural := 2_000;                   -- reads of the clock chip

   subtype vector_t is std_logic_vector(64 downto 0);
   type vectors_t is array (natural range <>) of vector_t;

   signal sent        : vectors_t(0 to 2 * C_READS) := (others => (others => '0'));
   signal last_sent   : natural := 0;

   signal qnice_clk   : std_logic;
   signal main_clk    : std_logic := '0';
   signal main_rtc    : vector_t;

   signal old_flag    : std_logic;                          -- unknown until the first time arrives
   signal loaded      : vector_t  := (others => '0');       -- the clock inside of a core
   signal loads       : natural   := 0;

begin

   main_clk <= not main_clk after G_CORE_CLK_PS * 1 ps / 2;

   i_framework : entity work.framework
      generic map (
         G_BOARD => "MEGA65_R6"
      )
      port map (
         qnice_clk_o => qnice_clk,
         main_clk_i  => main_clk,
         main_rtc_o  => main_rtc,
         @OTHER_PORTS@
      ); -- i_framework

   core_proc : process (main_clk)
   begin
      if rising_edge(main_clk) then
         old_flag <= main_rtc(64);
         if (main_rtc(64) xor old_flag) = '1' then
            loaded <= main_rtc;
            loads  <= loads + 1;
         end if;
      end if;
   end process core_proc;

   check_proc : process
      variable seen : natural := 0;                         -- the number of the time that the core sees
   begin
      wait until main_rtc = sent(0) and last_sent > 0;
      loop
         wait until falling_edge(main_clk);
         while main_rtc /= sent(seen) loop
            assert seen < last_sent
               report "the core sees " & to_hstring(main_rtc) & ", a time that the vector never had. Bit 64 is " &
                      to_string(main_rtc(64)) & ", the last two times were " & to_hstring(sent(last_sent - 1)) &
                      " and " & to_hstring(sent(last_sent))
               severity failure;
            seen := seen + 1;
         end loop;
      end loop;
   end process check_proc;

   test_proc : process
      variable seed1, seed2 : positive := 1;
      variable x            : real;
      variable next_time    : vector_t := qnice_rtc;
      variable number       : natural := 0;

      impure function random(low, high : natural) return natural is
      begin
         uniform(seed1, seed2, x);
         return low + natural(floor(x * real(high - low + 1)));
      end function random;

      -- The clocks are the ones that pass until the next time
      procedure send(flip : boolean; clocks : natural) is
      begin
         for i in 0 to 55 loop
            next_time(i) := '1' when random(0, 1) = 1 else '0';
         end loop;
         if flip then
            next_time(64) := not next_time(64);
         end if;
         number       := number + 1;
         sent(number) <= next_time;
         last_sent    <= number;
         qnice_rtc    <= next_time;
         for i in 1 to clocks loop
            wait until rising_edge(qnice_clk);
         end loop;
      end procedure send;

   begin
      sent(0) <= next_time;
      for i in 1 to 50 loop
         wait until rising_edge(qnice_clk);
      end loop;

      for i in 1 to C_READS loop
         send(true, random(1, 20));                         -- the clock chip was read
         send(false, random(20, 40));                       -- the next second
         assert main_rtc = next_time
            report "the time " & to_hstring(next_time) & " does not arrive"
            severity failure;
         assert loads = i and loaded(64) = next_time(64) and
                (loaded = sent(number - 1) or loaded = sent(number))
            report "after " & integer'image(i) & " flips of bit 64 the core has loaded " & integer'image(loads) &
                   " times, the last time was " & to_hstring(loaded)
            severity failure;
      end loop;

      report "rtc_crossing_test: " & integer'image(number) & " times, all complete, and " &
             integer'image(loads) & " flips of bit 64";
      std.env.finish;
   end process test_proc;

end architecture simulation;
