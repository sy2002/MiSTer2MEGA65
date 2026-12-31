----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: what do the lines of the menu change at the ports of MEGA65_Core?
--
-- Reads "menu.txt". Each line has the number of a menu line and its new value, 0 or
-- 1. The bench changes the bits one after the other, as the firmware does it. It
-- prints a line for each change at one of the ports that it watches:
--
--    STEP <number of the line in menu.txt> mode=<name> scandoubler=<bit> retro=<bit> csync=<bit> scaling=<bits>
--         filter=<bit> zoom=<bit> polyphase=<bit> overlay=<clock cycles between two pulses of video_ce_ovl_o>
--
-- Step 0 is the time after power-on: the firmware has not written anything yet, and all bits are 0.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;
use std.textio.all;

library work;
use work.video_modes_pkg.all;

entity tb_menu_wiring is
end entity tb_menu_wiring;

architecture simulation of tb_menu_wiring is

   signal qnice_clk : std_logic := '0';
   signal control   : std_logic_vector(511 downto 0) := (others => '0');
   signal main_control : std_logic_vector(511 downto 0) := (others => '0');
   signal step      : natural := 0;
   signal overlay   : natural := 0;

begin

   i_box : entity work.core_box;

   qnice_clk <= not qnice_clk after 10 ns;

   -- The framework takes the menu into the clock domain of the core, which takes a moment
   main_control <= transport control after 50 ns;

   p_drive : process (all)
   begin
      <<signal .tb_menu_wiring.i_box.qnice_clk_i : std_logic>> <= force qnice_clk;
      <<signal .tb_menu_wiring.i_box.qnice_osm_control_i : std_logic_vector(511 downto 0)>> <= force control;
      <<signal .tb_menu_wiring.i_box.main_osm_control_i : std_logic_vector(511 downto 0)>> <= force main_control;
   end process p_drive;

   p_overlay : process
      alias clk is <<signal .tb_menu_wiring.i_box.main_clk_o : std_logic>>;
      alias ce  is <<signal .tb_menu_wiring.i_box.video_ce_ovl_o : std_logic>>;
      variable count : natural := 0;
   begin
      wait until rising_edge(clk);
      count := count + 1;
      if ce = '1' then
         overlay <= count;
         count   := 0;
      end if;
   end process p_overlay;

   p_firmware : process
      alias    rst    is <<signal .tb_menu_wiring.i_box.main_rst_o : std_logic>>;
      file     f_menu : text open read_mode is "menu.txt";
      variable l      : line;
      variable number : natural;
      variable value  : bit;
   begin
      wait until rst = '0';                        -- the clock of the core runs
      wait for 2 us;
      while not endfile(f_menu) loop
         readline(f_menu, l);
         read(l, number);
         read(l, value);
         wait until falling_edge(qnice_clk);       -- QNICE writes at the falling edge
         step            <= step + 1;
         control(number) <= to_stdulogic(value);
         wait for 400 ns;
      end loop;
      finish;
   end process p_firmware;

   p_watch : process
      alias mode        is <<signal .tb_menu_wiring.i_box.qnice_video_mode_o : video_mode_type>>;
      alias scandoubler is <<signal .tb_menu_wiring.i_box.qnice_scandoubler_o : std_logic>>;
      alias retro       is <<signal .tb_menu_wiring.i_box.qnice_retro15kHz_o : std_logic>>;
      alias csync       is <<signal .tb_menu_wiring.i_box.qnice_csync_o : std_logic>>;
      alias scaling     is <<signal .tb_menu_wiring.i_box.qnice_osm_cfg_scaling_o : std_logic_vector(8 downto 0)>>;
      alias filter      is <<signal .tb_menu_wiring.i_box.qnice_audio_filter_o : std_logic>>;
      alias zoom        is <<signal .tb_menu_wiring.i_box.qnice_zoom_crop_o : std_logic>>;
      alias polyphase   is <<signal .tb_menu_wiring.i_box.qnice_ascal_polyphase_o : std_logic>>;
      variable l        : line;
   begin
      wait on step, mode, scandoubler, retro, csync, scaling, filter, zoom, polyphase, overlay;
      wait for 1 ns;
      write(l, "STEP " & integer'image(step) & " mode=" & video_mode_type'image(mode) &
               " scandoubler=" & to_string(scandoubler) & " retro=" & to_string(retro) & " csync=" & to_string(csync) &
               " scaling=" & to_string(scaling) & " filter=" & to_string(filter) & " zoom=" & to_string(zoom) &
               " polyphase=" & to_string(polyphase) & " overlay=" & integer'image(overlay));
      writeline(output, l);
   end process p_watch;

end architecture simulation;
