----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: what the HDMI path makes of every video mode
--
-- Selects one video mode after the other at the port of framework.vhd, first the
-- normal view and then the four sizes of the zoomed-in view, and prints what
-- arrives at the end of the chain: the clock selection, the timing and the
-- rectangle of the picture at the scaler, the position of the menu and the values
-- for the HDMI encoder. test_modes.py knows what has to be printed.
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

entity tb_hdmi_modes is
end entity tb_hdmi_modes;

architecture simulation of tb_hdmi_modes is

   signal clk : std_logic := '0';

begin

   i_box : entity work.framework_box;

   -- The clock generators of the framework are empty in this bench. The synchronizers on the way
   -- to the HDMI clock domain need clocks, and any clock will do.
   p_clk : process
      alias qnice_clk is <<signal .tb_hdmi_modes.i_box.i_framework.qnice_clk : std_logic>>;
      alias hdmi_clk  is <<signal .tb_hdmi_modes.i_box.i_framework.hdmi_clk  : std_logic>>;
   begin
      qnice_clk <= force '0';
      hdmi_clk  <= force '0';
      wait for 5 ns;
      qnice_clk <= force '1';
      hdmi_clk  <= force '1';
      wait for 5 ns;
   end process p_clk;

   p_test : process
      alias mode is <<signal .tb_hdmi_modes.i_box.qnice_video_mode_i     : video_mode_type>>;
      alias crop is <<signal .tb_hdmi_modes.i_box.qnice_zoom_crop_i      : std_logic>>;
      alias size is <<signal .tb_hdmi_modes.i_box.qnice_hdmi_view_size_i : std_logic_vector(1 downto 0)>>;

      -- the generator of the pixel clock
      alias sel is <<signal .tb_hdmi_modes.i_box.i_framework.i_video_out_clock.sel : std_logic_vector>>;

      -- the scaler
      alias htotal  is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.htotal  : integer>>;
      alias hsstart is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.hsstart : integer>>;
      alias hsend   is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.hsend   : integer>>;
      alias hdisp   is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.hdisp   : integer>>;
      alias vtotal  is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.vtotal  : integer>>;
      alias vsstart is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.vsstart : integer>>;
      alias vsend   is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.vsend   : integer>>;
      alias vdisp   is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.vdisp   : integer>>;
      alias hmin    is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.hmin    : integer>>;
      alias hmax    is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.hmax    : integer>>;
      alias vmin    is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.vmin    : integer>>;
      alias vmax    is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_ascal.vmax    : integer>>;

      -- the menu
      alias shift is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_cfg_shift_i : integer>>;

      -- the HDMI encoder
      alias vic     is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.vic     : std_logic_vector(7 downto 0)>>;
      alias aspect  is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.aspect  : std_logic_vector(1 downto 0)>>;
      alias pix_rep is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.pix_rep : std_logic>>;
      alias hs_pol  is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.hs_pol  : std_logic>>;
      alias vs_pol  is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.vs_pol  : std_logic>>;
      alias pcm_n   is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.pcm_n   : std_logic_vector(19 downto 0)>>;
      alias pcm_cts is <<signal .tb_hdmi_modes.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.pcm_cts : std_logic_vector(19 downto 0)>>;

      variable l : line;

      impure function rectangle return string is
      begin
         return integer'image(hmin) & "-" & integer'image(hmax) & "," &
                integer'image(vmin) & "-" & integer'image(vmax);
      end function rectangle;
   begin
      for m in video_mode_type loop
         mode <= force m;
         crop <= force '0';
         size <= force "00";
         wait for 200 ns;

         write(l, "MODE " & video_mode_type'image(m) &
                  " sel=" & to_string(sel) &
                  " h=" & integer'image(hdisp) & "," & integer'image(hsstart) & "," &
                          integer'image(hsend) & "," & integer'image(htotal) &
                  " v=" & integer'image(vdisp) & "," & integer'image(vsstart) & "," &
                          integer'image(vsend) & "," & integer'image(vtotal) &
                  " vic=" & integer'image(to_integer(unsigned(vic))) &
                  " aspect=" & to_string(aspect) &
                  " rep=" & to_string(pix_rep) &
                  " pol=" & to_string(hs_pol) & to_string(vs_pol) &
                  " n=" & integer'image(to_integer(unsigned(pcm_n))) &
                  " cts=" & integer'image(to_integer(unsigned(pcm_cts))) &
                  " menu=" & integer'image(shift) &
                  " view=" & rectangle);
         crop <= force '1';
         for s in 0 to 3 loop
            size <= force std_logic_vector(to_unsigned(s, 2));
            wait for 200 ns;
            write(l, " zoom" & integer'image(s) & "=" & rectangle);
         end loop;
         write(l, " genlock=" & boolean'image(C_VIDEO_MODES(video_mode_to_index(m)).GENLOCK) &
                  " raw=" & video_mode_type'image(video_mode_raw(m)));
         writeline(output, l);
      end loop;
      finish;
   end process p_test;

end architecture simulation;
