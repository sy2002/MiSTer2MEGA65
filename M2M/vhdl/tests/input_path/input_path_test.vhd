----------------------------------------------------------------------------------------------------
-- Test of the way of the inputs through framework.vhd to the core
--
-- The real framework.vhd runs with the real entities of the input path. The other entities are empty
-- or have a small body from input_path_stubs.vhd. The clock of the core has no relation to that of
-- QNICE.
--
--  * registers: every bit that crosses in i_qnice2main arrives at the right port of the core
--  * paddles: the four values change with the clock of QNICE, and each bit has its own delay, as on
--    the way through an FPGA. The core must see every value, in the right order and never a mix of two.
--
-- run.py completes the port map of framework: inputs that are not named here get '0'.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.input_path_pkg.all;
use work.video_modes_pkg.all;                               -- for the ports that run.py adds

entity input_path_test is
   generic (
      G_OSM_BITS : natural                  -- width of the menu in framework.vhd
   );
end entity input_path_test;

architecture sim of input_path_test is

   constant C_MAIN_HALF : time    := 9.259 ns;                          -- 54 MHz
   constant C_CHANGES   : natural := 5_000;

   signal running       : boolean   := true;
   signal main_clk      : std_logic := '0';
   signal qnice_clk     : std_logic;

   signal main_reset    : std_logic;
   signal main_pause    : std_logic;
   signal main_osm      : std_logic_vector(G_OSM_BITS - 1 downto 0);
   signal main_gp_reg   : std_logic_vector(255 downto 0);
   signal main_rtc      : std_logic_vector(64 downto 0);
   signal main_paddles  : std_logic_vector(31 downto 0);

   signal paddles       : std_logic_vector(31 downto 0) := (others => '0');
   signal paddles_check : boolean := false;

begin

   main_clk <= not main_clk after C_MAIN_HALF when running;

   i_framework : entity work.framework
      generic map (
         G_BOARD => "MEGA65_R6"
      )
      port map (
         qnice_clk_o          => qnice_clk,
         main_clk_i           => main_clk,
         main_qnice_reset_o   => main_reset,
         main_qnice_pause_o   => main_pause,
         main_osm_control_m_o => main_osm,
         main_qnice_gp_reg_o  => main_gp_reg,
         main_rtc_o           => main_rtc,
         main_pot1_x_o        => main_paddles( 7 downto  0),
         main_pot1_y_o        => main_paddles(15 downto  8),
         main_pot2_x_o        => main_paddles(23 downto 16),
         main_pot2_y_o        => main_paddles(31 downto 24),
         @OTHER_PORTS@
      ); -- i_framework

   skew : for i in paddles'range generate
      qnice_paddles(i) <= transport paddles(i) after ((i * 37 + 11) mod 31) * 100 ps;     -- 0 to 3 ns
   end generate skew;

   -- The core sees the current value or the next one
   check_paddles : process (main_clk)
      variable current : std_logic_vector(31 downto 0) := (others => '0');
   begin
      if falling_edge(main_clk) and paddles_check then
         assert main_paddles = current or main_paddles = paddles
            report "paddles: the core sees " & to_hstring(main_paddles) & ", but the value changes from " &
                   to_hstring(current) & " to " & to_hstring(paddles) severity failure;
         current := main_paddles;
      end if;
   end process check_paddles;

   test : process
      variable seed1, seed2 : positive := 1;
      variable x            : real;

      procedure random(signal s : out std_logic_vector) is
      begin
         for i in s'range loop
            uniform(seed1, seed2, x);
            s(i) <= '1' when x < 0.5 else '0';
         end loop;
      end procedure random;

   begin
      report "registers";
      for i in 1 to 20 loop
         random(qnice_csr);
         random(qnice_osm);
         random(qnice_gp_reg);
         random(qnice_rtc);
         wait for 1 us;
         assert main_reset = qnice_csr(0)  report "reset"  severity failure;
         assert main_pause = qnice_csr(1)  report "pause"  severity failure;
         assert main_osm = qnice_osm(main_osm'range) report "menu bits" severity failure;
         assert main_gp_reg = qnice_gp_reg report "general purpose register" severity failure;
         assert main_rtc = qnice_rtc       report "clock"  severity failure;
      end loop;

      report "paddles";
      assert main_paddles = x"00000000" report "paddles: not 0 at the start" severity failure;
      paddles_check <= true;
      for i in 1 to C_CHANGES loop
         uniform(seed1, seed2, x);
         wait for 200 ns + x * 300 ns;
         assert main_paddles = paddles report "paddles: a value does not arrive" severity failure;
         wait until rising_edge(qnice_clk);
         random(paddles);
      end loop;

      report "input_path_test: done";
      running <= false;
      std.env.finish;
   end process test;

end architecture sim;
