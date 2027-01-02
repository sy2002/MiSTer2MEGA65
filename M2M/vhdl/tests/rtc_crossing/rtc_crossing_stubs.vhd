----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench rtc_crossing: stand-ins for the two entities inside of framework.vhd that
-- it needs. The one for the clock chip delivers what the test puts into qnice_rtc.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

package rtc_crossing_pkg is

   signal qnice_rtc : std_logic_vector(64 downto 0) := "0" & X"4000000101000000";

end package rtc_crossing_pkg;

architecture bench of clk_m2m is
   signal qnice_clk : std_logic := '0';
begin
   qnice_clk         <= not qnice_clk after 10 ns;          -- 50 MHz
   qnice_clk_o       <= qnice_clk;
   qnice_rst_o       <= '0';
   hr_clk_o          <= '0';
   hr_clk_del_o      <= '0';
   hr_delay_refclk_o <= '0';
   hr_rst_o          <= '0';
   audio_clk_o       <= '0';
   audio_rst_o       <= '0';
   sys_pps_o         <= '0';
end architecture bench;

architecture bench of rtc_wrapper is
begin
   rtc_o <= work.rtc_crossing_pkg.qnice_rtc;
end architecture bench;
