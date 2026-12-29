----------------------------------------------------------------------------------------------------
-- Signals between the test and the stand-ins for the entities inside of framework.vhd
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

package input_path_pkg is

   -- registers of the Shell: reset, pause, keyboard on, joystick port 1 on, port 2 on
   signal qnice_csr      : std_logic_vector(4 downto 0) := "11100";

   -- menu bits, general purpose register and clock. Framework.vhd decides about the width of the menu.
   signal qnice_osm      : std_logic_vector(1023 downto 0) := (others => '0');
   signal qnice_gp_reg   : std_logic_vector(255 downto 0) := (others => '0');
   signal qnice_rtc      : std_logic_vector(64 downto 0) := (others => '0');

   -- what mouse_input measures at the connectors: port 2 Y, port 2 X, port 1 Y, port 1 X
   signal paddle_pins    : std_logic_vector(31 downto 0) := (others => '0');

   -- the setting that arrives at mouse_input: Atari paddles at port 2 and port 1
   signal paddle_type    : std_logic_vector(1 downto 0);

   -- the MEGA key, low active, as m2m_keyb reports it
   signal mega_key_n     : std_logic := '1';

end package input_path_pkg;
