----------------------------------------------------------------------------------------------------
-- A menu line that starts an action (OPTM_G_ACTION): the pulse of its bit in the clock of a slow core
--
-- The bit is 1 for G_PULSE clocks of QNICE (50 MHz). It crosses into a clock of 10 kHz, once with
-- xpm_cdc_array_single, as all bits of the menu do on their way to the core (framework.vhd), and once
-- with cdc_stable, which only passes on a value that it has seen twice. The pulse is sent 100 times,
-- each time at another position within the period of the slow clock. Both have to show it exactly once.
--
-- menu_action_test.py starts this bench.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

library xpm;
use xpm.vcomponents.all;

entity menu_action_tb is
   generic (
      G_PULSE : positive
   );
end entity menu_action_tb;

architecture sim of menu_action_tb is

   constant C_CORE_PERIOD : time    := 100 us;           -- 10 kHz
   constant C_TRIALS      : natural := 100;

   signal running   : boolean                      := true;
   signal qnice_bit : std_logic_vector(0 downto 0) := "0";
   signal core_clk  : std_logic                    := '0';
   signal array_bit : std_logic_vector(0 downto 0);
   signal stable    : std_logic_vector(0 downto 0);
   signal array_d   : std_logic                    := '0';
   signal stable_d  : std_logic                    := '0';
   signal arrays    : natural                      := 0;  -- rising edges
   signal stables   : natural                      := 0;

begin

   core_clk <= not core_clk after C_CORE_PERIOD / 2 when running;

   i_array : component xpm_cdc_array_single
      generic map (
         WIDTH => 1
      )
      port map (
         src_clk  => '0',
         src_in   => qnice_bit,
         dest_clk => core_clk,
         dest_out => array_bit
      ); -- i_array

   i_stable : entity work.cdc_stable
      generic map (
         G_DATA_SIZE => 1
      )
      port map (
         src_data_i => qnice_bit,
         dst_clk_i  => core_clk,
         dst_data_o => stable
      ); -- i_stable

   edges : process (core_clk)
   begin
      if rising_edge(core_clk) then
         array_d  <= array_bit(0);
         stable_d <= stable(0);
         if array_bit(0) = '1' and array_d = '0' then
            arrays <= arrays + 1;
         end if;
         if stable(0) = '1' and stable_d = '0' then
            stables <= stables + 1;
         end if;
      end if;
   end process edges;

   source : process
   begin
      wait for 10 * C_CORE_PERIOD;
      for i in 1 to C_TRIALS loop
         qnice_bit <= "1";
         wait for G_PULSE * 20 ns;
         qnice_bit <= "0";
         wait for 10 * C_CORE_PERIOD + C_CORE_PERIOD / C_TRIALS;
         assert arrays = i and stables = i
            report "pulse " & integer'image(i) & " is lost: xpm_cdc_array_single has shown " & integer'image(arrays) &
                   ", cdc_stable " & integer'image(stables) severity failure;
      end loop;
      running <= false;
      report "menu_action_tb: done";
      wait;
   end process source;

end architecture sim;
