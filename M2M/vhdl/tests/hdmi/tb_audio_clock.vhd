----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: the CTS numbers from which the display makes its audio clock
--
-- Selects one video mode after the other at the port of framework.vhd, lets the
-- audio clock run and prints the CTS value of every packet that the HDMI encoder is
-- asked to send. At the end it prints the shortest time between a change of the
-- value and a request, because the value crosses into another clock domain.
-- test_audio_clock.py checks the numbers.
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

entity tb_audio_clock is
end entity tb_audio_clock;

architecture simulation of tb_audio_clock is
begin

   i_box : entity work.framework_box;

   p_clk : process
      alias qnice_clk is <<signal .tb_audio_clock.i_box.i_framework.qnice_clk : std_logic>>;
      alias hdmi_clk  is <<signal .tb_audio_clock.i_box.i_framework.hdmi_clk  : std_logic>>;
   begin
      -- slow clocks are enough for the way of the video mode, and they save time
      qnice_clk <= force '0';
      hdmi_clk  <= force '0';
      wait for 5 us;
      qnice_clk <= force '1';
      hdmi_clk  <= force '1';
      wait for 5 us;
   end process p_clk;

   p_audio_clk : process
      alias audio_clk is <<signal .tb_audio_clock.i_box.i_framework.audio_clk : std_logic>>;
   begin
      audio_clk <= force '0';
      wait for 40.69 ns;             -- 12.288 MHz
      audio_clk <= force '1';
      wait for 40.69 ns;
   end process p_audio_clk;

   p_test : process
      alias mode is <<signal .tb_audio_clock.i_box.qnice_video_mode_i : video_mode_type>>;
      alias acr  is <<signal .tb_audio_clock.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.pcm_acr : std_logic>>;
      alias cts  is <<signal .tb_audio_clock.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.pcm_cts : std_logic_vector(19 downto 0)>>;
      alias n    is <<signal .tb_audio_clock.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_vga_to_hdmi.pcm_n   : std_logic_vector(19 downto 0)>>;
      alias sel  is <<signal .tb_audio_clock.i_box.i_framework.i_video_out_clock.sel : std_logic_vector>>;
      variable l       : line;
      variable first   : time;
      variable strobe  : time := 0 ns;
      variable nearest : time := 1 sec;
      variable packets : natural;
   begin
      -- Every mode comes twice: first after the mode before it, then after the mode behind it. So the
      -- accumulator has to get along with every change.
      for i in 0 to 2 * video_mode_type'pos(video_mode_type'high) loop
         if i <= video_mode_type'pos(video_mode_type'high) then
            mode <= force video_mode_type'val(i);
         else
            mode <= force video_mode_type'val(2 * video_mode_type'pos(video_mode_type'high) - i);
         end if;
         wait until rising_edge(acr);
         first   := now;
         packets := 0;
         write(l, "CTS " & video_mode_type'image(mode) & " sel=" & to_string(sel) &
                  " d=" & integer'image(C_VIDEO_MODES(video_mode_to_index(mode)).TIMING.CTS_FRAC_D) &
                  " n=" & integer'image(to_integer(unsigned(n))) & " values=");
         -- With this number the accumulator is never at 0 when a mode with a fraction ends
         while packets < 3 * C_VIDEO_MODES(video_mode_to_index(mode)).TIMING.CTS_FRAC_D loop
            strobe := now;
            write(l, integer'image(to_integer(unsigned(cts))) & ",");
            nearest := minimum(nearest, cts'last_event) when cts'last_event < now - first;
            wait until rising_edge(acr) or cts'event;
            if cts'event then
               nearest := minimum(nearest, now - strobe);
               wait until rising_edge(acr);
            end if;
            packets := packets + 1;
         end loop;
         write(l, " period=" & integer'image((now - first) / packets / 1 ns));
         writeline(output, l);
      end loop;
      write(l, "NEAREST " & integer'image(nearest / 1 us));
      writeline(output, l);
      finish;
   end process p_test;

end architecture simulation;
