----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: which part of the core's picture reaches the scaler
--
-- Sends a picture into the video ports of framework.vhd whose colors are the
-- coordinates of the pixels, and looks at the input of the scaler. The real
-- crop.vhd is on the way, with the windows of globals.vhd. Prints the windows and the
-- size of the picture, and then one line for each combination of the two orders in
-- which a core can end its blanking, the normal and the zoomed-in view and the two
-- windows. test_zoom_window.py checks the lines.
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

entity tb_zoom_window is
   generic (
      G_CE : positive                -- clocks for each pixel
   );
end entity tb_zoom_window;

architecture simulation of tb_zoom_window is

   -- a picture that is a bit larger than both windows
   constant C_WIDTH   : positive := maximum(HDMI_ZOOM_WINDOWS(0).LEFT + HDMI_ZOOM_WINDOWS(0).WIDTH,
                                            HDMI_ZOOM_WINDOWS(1).LEFT + HDMI_ZOOM_WINDOWS(1).WIDTH) + 5;
   constant C_HEIGHT  : positive := maximum(HDMI_ZOOM_WINDOWS(0).TOP + HDMI_ZOOM_WINDOWS(0).HEIGHT,
                                            HDMI_ZOOM_WINDOWS(1).TOP + HDMI_ZOOM_WINDOWS(1).HEIGHT) + 3;

   constant C_H_BLANK : natural := 20;
   constant C_V_BLANK : natural := 6;

   signal clk           : std_logic := '0';
   signal ce            : std_logic := '0';
   signal hblank        : std_logic := '1';
   signal vblank        : std_logic := '1';
   signal vs            : std_logic := '0';
   signal rgb           : std_logic_vector(23 downto 0) := (others => '0');

   signal vblank_first  : boolean := false;   -- the vertical blanking ends before the horizontal one

begin

   i_box : entity work.framework_box;

   clk <= not clk after 5 ns;

   p_video : process
   begin
      for y in 0 to C_HEIGHT + C_V_BLANK - 1 loop
         for x in 0 to C_WIDTH + C_H_BLANK - 1 loop
            for i in 1 to G_CE loop
               wait until falling_edge(clk);
               ce     <= '1' when i = G_CE else '0';
               hblank <= '1' when x >= C_WIDTH else '0';
               -- the visible picture comes first in the frame, so the blanking ends at x = 0, y = 0 or
               -- in the middle of the horizontal blanking before
               vblank <= '1' when y >= C_HEIGHT else '0';
               if vblank_first and y = C_HEIGHT + C_V_BLANK - 1 and x >= C_WIDTH + C_H_BLANK / 2 then
                  vblank <= '0';
               end if;
               vs     <= '1' when y = C_HEIGHT + 2 or y = C_HEIGHT + 3 else '0';
               rgb    <= std_logic_vector(to_unsigned(x, 12) & to_unsigned(y, 12));
            end loop;
         end loop;
      end loop;
   end process p_video;

   p_drive : process (all)
   begin
      <<signal .tb_zoom_window.i_box.video_clk_i    : std_logic>> <= force clk;
      <<signal .tb_zoom_window.i_box.video_ce_i     : std_logic>> <= force ce;
      <<signal .tb_zoom_window.i_box.video_hblank_i : std_logic>> <= force hblank;
      <<signal .tb_zoom_window.i_box.video_vblank_i : std_logic>> <= force vblank;
      <<signal .tb_zoom_window.i_box.video_vs_i     : std_logic>> <= force vs;
      <<signal .tb_zoom_window.i_box.video_red_i    : std_logic_vector(7 downto 0)>> <= force rgb(23 downto 16);
      <<signal .tb_zoom_window.i_box.video_green_i  : std_logic_vector(7 downto 0)>> <= force rgb(15 downto  8);
      <<signal .tb_zoom_window.i_box.video_blue_i   : std_logic_vector(7 downto 0)>> <= force rgb( 7 downto  0);
      <<signal .tb_zoom_window.i_box.i_framework.qnice_clk : std_logic>> <= force clk;
   end process p_drive;

   p_test : process
      alias zoom    is <<signal .tb_zoom_window.i_box.qnice_zoom_crop_i   : std_logic>>;
      alias window  is <<signal .tb_zoom_window.i_box.qnice_zoom_window_i : std_logic>>;
      alias i_ce    is <<signal .tb_zoom_window.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.i_ce : std_logic>>;
      alias i_de    is <<signal .tb_zoom_window.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.i_de : std_logic>>;
      alias i_vs    is <<signal .tb_zoom_window.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.i_vs : std_logic>>;
      alias i_r     is <<signal .tb_zoom_window.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.i_r  : unsigned(7 downto 0)>>;
      alias i_g     is <<signal .tb_zoom_window.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.i_g  : unsigned(7 downto 0)>>;
      alias i_b     is <<signal .tb_zoom_window.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.i_b  : unsigned(7 downto 0)>>;
      variable l    : line;
      variable x, y : natural;
      variable x_first, x_last, y_first, y_last, count : natural;
   begin
      write(l, string'("SIZES"));
      for i in HDMI_ZOOM_WINDOWS'range loop
         write(l, " " & integer'image(HDMI_ZOOM_WINDOWS(i).LEFT)  & " " & integer'image(HDMI_ZOOM_WINDOWS(i).TOP) &
                  " " & integer'image(HDMI_ZOOM_WINDOWS(i).WIDTH) & " " & integer'image(HDMI_ZOOM_WINDOWS(i).HEIGHT));
      end loop;
      write(l, " " & integer'image(C_WIDTH) & " " & integer'image(C_HEIGHT));
      writeline(output, l);

      for order in 0 to 1 loop
         vblank_first <= order = 1;
         for view in 0 to 2 loop
            zoom   <= force '0' when view = 0 else '1';
            window <= force '1' when view = 2 else '0';
            wait until rising_edge(i_vs);
            wait until rising_edge(i_vs);

            x_first := natural'high; y_first := natural'high;
            x_last  := 0;            y_last  := 0;
            count   := 0;
            loop
               wait until rising_edge(clk);
               exit when i_vs = '0';
            end loop;
            loop
               wait until rising_edge(clk);
               exit when i_vs = '1';
               if i_ce = '1' and i_de = '1' then
                  x       := to_integer(i_r & i_g(7 downto 4));
                  y       := to_integer(i_g(3 downto 0) & i_b);
                  x_first := minimum(x_first, x);
                  x_last  := maximum(x_last, x);
                  y_first := minimum(y_first, y);
                  y_last  := maximum(y_last, y);
                  count   := count + 1;
               end if;
            end loop;
            write(l, "WINDOW order=" & integer'image(order) & " view=" & integer'image(view) &
                     " x=" & integer'image(x_first) & "-" & integer'image(x_last) &
                     " y=" & integer'image(y_first) & "-" & integer'image(y_last) &
                     " pixels=" & integer'image(count));
            writeline(output, l);
         end loop;
      end loop;
      finish;
   end process p_test;

end architecture simulation;
