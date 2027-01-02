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
--         filter=<bit> dvi=<bit> zoom=<bit> size=<bits> overlay=<clock cycles between two pulses of video_ce_ovl_o>
--         flicker=<bit> volume=<0 to 20> stereo=<0 to 3> ball=<color> games=<how often "New game" has started one>
--         ended=<true: the game waits for the button> paddle=<bit> unmount=<one bit per drive>
--
-- The last eight are no ports: they are signals inside of MEGA65_Core. The clock that belongs to "flicker" is the
-- subject of CORE/vhdl/tests/flicker_free, and M2M/vhdl/tests/audio_volume listens to the volume.
--
-- @PORT-TODO: Some of them belong to the demo core: ball, games, ended and paddle, and unmount to its drives
-- (i_vdrives). Take out what your core does not have, in p_watch, in p_games, in p_firmware (the part "Unmount on
-- reset" with reset_drive) and in test_menu_wiring.py: the bench does not start when it names a signal that does not
-- exist.
--
-- At the start it prints the size of the picture in each mode of HDMI, without "Zoom-in" and with each size that
-- HDMI_VIEW in globals.vhd has for "Zoom-in":
--
--    PICTURE <mode> <zoom: 0 or 1> <number of the size> <width> <height>
--
-- Step 0 is the time after power-on: the firmware has not written anything yet, and all bits are 0.
--
-- At the end it resets the core with each combination of the lines "Unmount on reset", with and without a hard reset,
-- and stops with an error if vdrives.vhd does not unmount the right drives. "unmount.txt" has the numbers of these
-- lines, the one of drive X first.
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
use work.globals.all;
use work.video_modes_pkg.all;

entity tb_menu_wiring is
end entity tb_menu_wiring;

architecture simulation of tb_menu_wiring is

   signal qnice_clk : std_logic := '0';
   signal control   : std_logic_vector(511 downto 0) := (others => '0');
   signal main_control : std_logic_vector(511 downto 0) := (others => '0');
   signal step      : natural := 0;
   signal overlay   : natural := 0;
   signal games     : natural := 0;
   signal reset_core : std_logic := '0';
   signal reset_hard : std_logic := '0';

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
      <<signal .tb_menu_wiring.i_box.main_reset_core_i : std_logic>> <= force reset_core;
      <<signal .tb_menu_wiring.i_box.main_reset_m2m_i : std_logic>> <= force reset_hard;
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

   p_games : process
      alias clk      is <<signal .tb_menu_wiring.i_box.main_clk_o : std_logic>>;
      alias new_game is <<signal .tb_menu_wiring.i_box.i_core.i_main.i_democore.new_game_i : std_logic>>;
   begin
      wait until rising_edge(clk);
      if new_game = '1' then
         games <= games + 1;
      end if;
   end process p_games;

   p_firmware : process
      alias    rst         is <<signal .tb_menu_wiring.i_box.main_rst_o : std_logic>>;
      alias    reset_drive is <<signal .tb_menu_wiring.i_box.i_core.i_vdrives.reset_drive : std_logic_vector(2 downto 0)>>;
      file     f_menu      : text open read_mode is "menu.txt";
      file     f_unmount   : text open read_mode is "unmount.txt";
      variable l           : line;
      variable number      : natural;
      variable value       : bit;
      type     lines_t is array (0 to 2) of natural;
      variable unmount     : lines_t;
      variable combination : std_logic_vector(3 downto 0);              -- hard reset, drive Z, Y, X

      procedure print(name : string; rect : hdmi_output_rect_t) is
         variable l : line;
      begin
         write(l, name & " " & integer'image(rect.H_MAX - rect.H_MIN + 1) & " " & integer'image(rect.V_MAX - rect.V_MIN + 1));
         writeline(output, l);
      end procedure print;
   begin
      for mode in video_mode_type loop
         for i in HDMI_VIEW.CROPPED_SIZES'range loop
            print("PICTURE " & video_mode_type'image(mode) & " 0 " & integer'image(i),
                  make_hdmi_output_rect(mode, HDMI_VIEW.UNCROPPED));
            print("PICTURE " & video_mode_type'image(mode) & " 1 " & integer'image(i),
                  make_hdmi_output_rect(mode, HDMI_VIEW.CROPPED, HDMI_VIEW.CROPPED_SIZES(i)));
         end loop;
      end loop;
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

      -- "Unmount on reset"
      step <= step + 1;
      readline(f_unmount, l);
      for drive in lines_t'range loop
         read(l, unmount(drive));
      end loop;
      for i in 0 to 15 loop
         combination := std_logic_vector(to_unsigned(i, 4));
         for drive in lines_t'range loop
            control(unmount(drive)) <= combination(drive);
         end loop;
         reset_hard <= combination(3);
         wait for 400 ns;
         reset_core <= '1';
         wait for 400 ns;
         assert reset_drive = (combination(2 downto 0) or (2 downto 0 => combination(3)))
            report "a reset of the core unmounts the wrong drives: " & to_string(reset_drive) & " with the lines " &
                   to_string(combination(2 downto 0)) & " and hard reset " & to_string(combination(3)) severity failure;
         reset_core <= '0';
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
      alias dvi         is <<signal .tb_menu_wiring.i_box.qnice_dvi_o : std_logic>>;
      alias size        is <<signal .tb_menu_wiring.i_box.qnice_hdmi_view_size_o : std_logic_vector(1 downto 0)>>;
      alias flicker     is <<signal .tb_menu_wiring.i_box.i_core.qnice_flicker_free : std_logic>>;
      alias volume      is <<signal .tb_menu_wiring.i_box.i_core.i_audio_volume.volume : natural range 0 to 20>>;
      alias stereo      is <<signal .tb_menu_wiring.i_box.i_core.i_audio_volume.stereo : natural range 0 to 3>>;
      alias ball        is <<signal .tb_menu_wiring.i_box.i_core.i_main.ball_color : std_logic_vector(23 downto 0)>>;
      variable l        : line;
      alias paddle      is <<signal .tb_menu_wiring.i_box.i_core.i_main.paddle_rom_on_i : std_logic>>;
      alias unmount     is <<signal .tb_menu_wiring.i_box.i_core.i_vdrives.unmount_on_reset_i : std_logic_vector(2 downto 0)>>;
      alias ended       is <<signal .tb_menu_wiring.i_box.i_core.i_main.i_democore.i_democore_game.ended : boolean>>;
   begin
      wait on step, mode, scandoubler, retro, csync, scaling, filter, dvi, zoom, size, overlay,
              flicker, volume, stereo, ball, games, ended, paddle, unmount;
      wait for 1 ns;
      write(l, "STEP " & integer'image(step) & " mode=" & video_mode_type'image(mode) &
               " scandoubler=" & to_string(scandoubler) & " retro=" & to_string(retro) & " csync=" & to_string(csync) &
               " scaling=" & to_string(scaling) & " filter=" & to_string(filter) & " dvi=" & to_string(dvi) &
               " zoom=" & to_string(zoom) & " size=" & to_string(size) & " overlay=" & integer'image(overlay) &
               " flicker=" & to_string(flicker) & " volume=" & integer'image(volume) & " stereo=" & integer'image(stereo) &
               " ball=" & to_hstring(ball) & " games=" & integer'image(games) & " ended=" & boolean'image(ended) &
               " paddle=" & to_string(paddle) & " unmount=" & to_string(unmount));
      writeline(output, l);
   end process p_watch;

end architecture simulation;
