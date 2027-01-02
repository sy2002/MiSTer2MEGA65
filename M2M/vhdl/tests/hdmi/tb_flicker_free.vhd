----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: flicker-free as a closed loop
--
-- A core with two clocks follows the two signals of the real hdmi_flicker_free.vhd,
-- as CORE/vhdl/mega65.vhd does it. The scaler is the model scaler_accesses.vhd.
-- The bench runs until the loop has found its place and then for G_FRAMES. It
-- prints what it saw in this time:
--
--    LOOP found=<HDMI frames until then> frames=<HDMI frames> torn=<frames with a tear line> first=<line of the first
--         tear> rate=<pictures of the core per 1,000,000 HDMI frames> switches=<n>
--         distance=<smallest and largest> top=<smallest and largest>
--
-- distance is the smallest distance between writer and reader in a frame, top the
-- one at the first line, both in lines of the core with one digit behind the point.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.video_modes_pkg.all;

library std;
use std.env.all;
use std.textio.all;

entity tb_flicker_free is
   generic (
      G_MODE       : natural;             -- position in video_mode_type
      G_NUMERATOR  : natural := 1;        -- size of the picture in the frame: see make_hdmi_scale
      G_DENOMINATOR: natural := 1;
      -- The core
      G_DY         : positive;            -- visible lines that the scaler gets
      G_LINES      : positive;            -- all lines
      G_BURSTS     : positive;            -- blocks of 128 bytes per line
      G_INTERLACED : boolean := false;
      G_SLOW_PS    : positive;            -- time of a line with the slower clock
      G_FAST_PS    : positive;            -- time of a line with the faster clock
      G_START      : natural := 0;        -- the core starts so many lines after HDMI
      G_FRAMES     : positive := 500;     -- HDMI frames
      G_WAIT_FRAMES: natural  := 0        -- 0: wait until the distance is right, otherwise so many HDMI frames
   );
end entity tb_flicker_free;

architecture simulation of tb_flicker_free is

   constant C_ROW     : video_mode_row_t   := C_VIDEO_MODES(G_MODE);
   constant C_TIMING  : video_modes_t      := C_ROW.TIMING;
   constant C_RECT    : hdmi_output_rect_t := make_hdmi_output_rect(C_ROW.MODE, C_HDMI_FIT_LEGACY,
                                                                    make_hdmi_scale(G_NUMERATOR, G_DENOMINATOR));
   constant C_HTOTAL  : positive := C_TIMING.H_PIXELS + C_TIMING.H_FP + C_TIMING.H_PULSE + C_TIMING.H_BP;
   constant C_VTOTAL  : positive := C_TIMING.V_PIXELS + C_TIMING.V_FP + C_TIMING.V_PULSE + C_TIMING.V_BP;
   -- CLK_KHZ + CTS_FRAC_N / CTS_FRAC_D is the exact pixel clock
   constant C_HDMI_LINE : time := (1 ms / (C_TIMING.CLK_KHZ * C_TIMING.CTS_FRAC_D + C_TIMING.CTS_FRAC_N)) *
                                  (C_HTOTAL * C_TIMING.CTS_FRAC_D);

   signal core_line  : std_logic := '0';
   signal core_time  : time      := G_SLOW_PS * 1 ps;
   signal hdmi_line  : std_logic := '0';
   signal fast       : std_logic := '0';

   signal hr_clk, hr_write, hr_read, high, low : std_logic;
   signal hr_address : std_logic_vector(31 downto 0);

   signal pictures, frame, torn : natural;
   signal distance, top         : integer;

begin

   hdmi_line <= not hdmi_line after C_HDMI_LINE;

   p_core : process
   begin
      if now = 0 fs then
         wait for G_START * (G_SLOW_PS * 1 ps);
      end if;
      core_line <= not core_line;
      core_time <= G_FAST_PS * 1 ps when fast = '1' else G_SLOW_PS * 1 ps;
      wait for 0 fs;
      wait for core_time;
   end process p_core;

   i_scaler_accesses : entity work.scaler_accesses
      generic map (
         G_DY           => G_DY,
         G_LINES        => G_LINES,
         G_BURSTS       => G_BURSTS,
         G_INTERLACED   => G_INTERLACED
      )
      port map (
         core_line_i    => core_line,
         core_time_i    => core_time,
         hdmi_line_i    => hdmi_line,
         hdmi_lines_i   => C_VTOTAL,
         hdmi_vmin_i    => C_RECT.V_MIN,
         hdmi_vmax_i    => C_RECT.V_MAX,
         hr_clk_o       => hr_clk,
         hr_write_o     => hr_write,
         hr_read_o      => hr_read,
         hr_address_o   => hr_address,
         core_picture_o => pictures,
         frame_o        => frame,
         torn_o         => torn,
         distance_o     => distance,
         top_o          => top
      ); -- i_scaler_accesses

   -- The thresholds of av_pipeline.vhd: test_flicker_free.py compares them
   i_hdmi_flicker_free : entity work.hdmi_flicker_free
      generic map (
         G_THRESHOLD_LOW  => X"0000_1000",
         G_THRESHOLD_HIGH => X"0000_2000"
      )
      port map (
         hr_clk_i     => hr_clk,
         hr_write_i   => hr_write,
         hr_read_i    => hr_read,
         hr_address_i => hr_address,
         high_o       => high,
         low_o        => low
      ); -- i_hdmi_flicker_free

   p_speed : process (hr_clk)
   begin
      if rising_edge(hr_clk) then
         if low = '1' then
            fast <= '1';
         end if;
         if high = '1' then
            fast <= '0';
         end if;
      end if;
   end process p_speed;

   p_check : process
      variable l              : line;
      variable torn_frames    : natural := 0;
      variable first          : natural := 0;
      variable switches       : natural := 0;
      variable fast_d         : std_logic;
      variable min_d, min_t   : integer := integer'high;
      variable max_d, max_t   : integer := integer'low;
      variable core_from      : time;
      variable from_picture   : natural;

      impure function lines_of(words : integer) return string is
         constant C_TENTH : integer := (words * 10) / (G_BURSTS * 64);
      begin
         return to_string(real(C_TENTH) / 10.0, 1);
      end function lines_of;
      variable found          : natural := 0;
      variable rate           : natural;
   begin
      -- The two clocks differ by a fifth of a percent, so a whole turn takes about 600 frames
      loop
         wait on frame;
         found := found + 1;
         exit when G_WAIT_FRAMES = 0 and found > 5 and distance >= 16#1000# and distance <= 16#2000#;
         exit when found = G_WAIT_FRAMES;
         assert found < 1500 report "The loop does not find its place" severity failure;
      end loop;
      fast_d       := fast;
      wait on pictures;
      core_from    := now;
      from_picture := pictures;
      for i in 1 to G_FRAMES loop
         wait on frame;
         if torn /= 0 then
            torn_frames := torn_frames + 1;
            if first = 0 then
               first := torn;
            end if;
         end if;
         min_d := minimum(min_d, distance);
         max_d := maximum(max_d, distance);
         min_t := minimum(min_t, top);
         max_t := maximum(max_t, top);
         if fast /= fast_d then
            switches := switches + 1;
            fast_d   := fast;
         end if;
      end loop;
      wait on pictures;
      rate := integer(1.0e6 * real(pictures - from_picture) * real(C_VTOTAL * C_HDMI_LINE / 1 ns) / 1000.0 /
                      real((now - core_from) / 1 us));
      write(l, "LOOP found=" & integer'image(found) & " frames=" & integer'image(G_FRAMES) & " torn=" & integer'image(torn_frames) &
               " first=" & integer'image(first) & " switches=" & integer'image(switches) &
               " rate=" & integer'image(rate) &
               " distance=" & lines_of(min_d) & "," & lines_of(max_d) &
               " top=" & lines_of(min_t) & "," & lines_of(max_t));
      writeline(output, l);
      finish;
   end process p_check;

end architecture simulation;
