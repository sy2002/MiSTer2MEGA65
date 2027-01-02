----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: flicker-free with the clock generator and the process of the core
--
-- The real mega65.vhd and clk.vhd get the two signals of the real hdmi_flicker_free.vhd
-- and select their clock with them. The clock generators are the models in clk_models.vhd,
-- which calculate the frequencies from the generics of clk.vhd. One clock of the model
-- stands for G_SLOWDOWN clocks of the core, otherwise ten seconds would take hours.
-- The scaler is the model scaler_accesses.vhd with the raster of the demo core.
--
-- For another core change C_RASTER, C_PIXEL_CLKS and C_LINE_TIME here, and the numbers
-- at the top of test_core_flicker_free.py.
--
-- G_LINE_1 to G_LINE_3 are the menu lines that are on. The bench stops with an error if
-- the reset of the core does not wait for each of the two clock generators. It prints
--
--    CORE found=<HDMI frames until the distance is right, 0: it did not wait>
--         frames=<HDMI frames> torn=<frames with a tear line> switches=<changes of the clock>
--         rate=<pictures of the core in 1,000,000 seconds> hdmi=<those of HDMI>
--         reset=<reset of the core at the end>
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

entity tb_core_flicker_free is
   generic (
      G_LINE_1    : natural;               -- menu lines that are on
      G_LINE_2    : natural;
      G_LINE_3    : natural;
      G_SLOWDOWN  : positive := 432;       -- a line of the core has 3456 clocks: 8 of the model
      G_WAIT      : boolean  := true;      -- wait until the distance is right
      G_FRAMES    : positive := 600
   );
end entity tb_core_flicker_free;

architecture simulation of tb_core_flicker_free is

   constant C_RASTER  : raster_t := C_RASTER_PAL_288P;
   constant C_PIXEL_CLKS : positive := 4;       -- clocks of the core per pixel
   constant C_LINE_TIME  : time := 63 us;       -- how long a line lasts, a little less than with the faster clock
   constant C_CLOCKS  : positive := C_PIXEL_CLKS * (C_RASTER.H_PIXELS + C_RASTER.H_FP + C_RASTER.H_PULSE + C_RASTER.H_BP) / G_SLOWDOWN;
   constant C_LINES   : positive := C_RASTER.V_PIXELS + C_RASTER.V_FP + C_RASTER.V_PULSE + C_RASTER.V_BP;

   signal qnice_clk   : std_logic := '0';
   signal control     : std_logic_vector(511 downto 0) := (others => '0');
   signal mode        : natural   := 0;

   signal core_line   : std_logic := '0';
   signal hdmi_line   : std_logic := '0';
   signal hdmi_lines  : positive  := 1000;
   signal hdmi_vmin   : natural   := 0;
   signal hdmi_vmax   : natural   := 1;

   signal hr_clk, hr_write, hr_read, high, low : std_logic;
   signal hr_address  : std_logic_vector(31 downto 0);
   signal running     : std_logic := '0';       -- the reset of the core has ended

   signal pictures, frame, torn : natural;
   signal distance    : integer;

begin

   i_box : entity work.core_box;

   -- QNICE only selects the lines of the menu
   p_qnice : process
   begin
      control(G_LINE_1) <= '1';
      control(G_LINE_2) <= '1';
      control(G_LINE_3) <= '1';
      for i in 1 to 100 loop
         qnice_clk <= not qnice_clk;
         wait for 10 ns;
      end loop;
      mode <= video_mode_to_index(<<signal .tb_core_flicker_free.i_box.qnice_video_mode_o : video_mode_type>>);
      wait;
   end process p_qnice;

   p_drive : process (all)
   begin
      <<signal .tb_core_flicker_free.i_box.qnice_clk_i : std_logic>> <= force qnice_clk;
      <<signal .tb_core_flicker_free.i_box.qnice_osm_control_i : std_logic_vector(511 downto 0)>> <= force control;
      <<signal .tb_core_flicker_free.i_box.main_osm_control_i : std_logic_vector(511 downto 0)>> <= force control;
      <<signal .tb_core_flicker_free.i_box.hr_clk_i : std_logic>> <= force hr_clk;
      <<signal .tb_core_flicker_free.i_box.hr_high_i : std_logic>> <= force high;
      <<signal .tb_core_flicker_free.i_box.hr_low_i : std_logic>> <= force low and running;
   end process p_drive;

   -- On the MEGA65 the firmware switches flicker-free on when it has read the menu, long after the clocks have
   -- started. So nothing selects the second clock before the reset has ended. If the reset does not wait for this
   -- clock, only the check here notices it. It holds one LOCKED back after the other, because the numbers in clk.vhd
   -- decide which of the clocks is the last one.
   p_reset : process
      alias rst         is <<signal .tb_core_flicker_free.i_box.main_rst_o : std_logic>>;
      alias main_locked is <<signal .tb_core_flicker_free.i_box.i_core.clk_gen.main_locked : std_logic>>;
      alias fast_locked is <<signal .tb_core_flicker_free.i_box.i_core.clk_gen.fast_locked : std_logic>>;
      alias clk         is <<signal .tb_core_flicker_free.i_box.main_clk_o : std_logic>>;

      procedure check_waits(constant text : in string) is
      begin
         for i in 1 to 20 loop                  -- longer than the synchronizer of the reset
            wait until rising_edge(clk);
         end loop;
         assert rst = '1' report "The reset of the core does not wait for the " & text & " clock" severity failure;
      end procedure check_waits;
   begin
      wait until main_locked = '1' and fast_locked = '1';
      fast_locked <= force '0';
      check_waits("second");
      main_locked <= force '0';
      fast_locked <= release;
      check_waits("original");
      main_locked <= release;
      wait until rst = '0';
      running <= '1';
      wait;
   end process p_reset;

   p_core : process
      alias clk is <<signal .tb_core_flicker_free.i_box.main_clk_o : std_logic>>;
   begin
      for i in 1 to C_CLOCKS loop
         wait until rising_edge(clk);
      end loop;
      core_line <= not core_line;
   end process p_core;

   p_hdmi : process
      variable timing : video_modes_t;
      variable rect   : hdmi_output_rect_t;
      variable period : time;
   begin
      wait for 2 us;
      timing     := C_VIDEO_MODES(mode).TIMING;
      rect       := make_hdmi_output_rect(C_VIDEO_MODES(mode).MODE, C_HDMI_FIT_LEGACY);
      hdmi_lines <= timing.V_PIXELS + timing.V_FP + timing.V_PULSE + timing.V_BP;
      hdmi_vmin  <= rect.V_MIN;
      hdmi_vmax  <= rect.V_MAX;
      period     := (1 ms / (timing.CLK_KHZ * timing.CTS_FRAC_D + timing.CTS_FRAC_N)) *
                    ((timing.H_PIXELS + timing.H_FP + timing.H_PULSE + timing.H_BP) * timing.CTS_FRAC_D);
      loop
         wait for period;
         hdmi_line <= not hdmi_line;
      end loop;
   end process p_hdmi;

   i_scaler_accesses : entity work.scaler_accesses
      generic map (
         G_DY           => C_RASTER.V_PIXELS,
         G_LINES        => C_LINES,
         G_BURSTS       => (C_RASTER.H_PIXELS * 3 + 127) / 128
      )
      port map (
         core_line_i    => core_line,
         core_time_i    => C_LINE_TIME,
         hdmi_line_i    => hdmi_line,
         hdmi_lines_i   => hdmi_lines,
         hdmi_vmin_i    => hdmi_vmin,
         hdmi_vmax_i    => hdmi_vmax,
         hr_clk_o       => hr_clk,
         hr_write_o     => hr_write,
         hr_read_o      => hr_read,
         hr_address_o   => hr_address,
         core_picture_o => pictures,
         frame_o        => frame,
         torn_o         => torn,
         distance_o     => distance,
         top_o          => open
      ); -- i_scaler_accesses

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

   p_check : process
      alias speed is <<signal .tb_core_flicker_free.i_box.i_core.hr_core_speed : std_logic>>;
      alias rst   is <<signal .tb_core_flicker_free.i_box.main_rst_o : std_logic>>;
      variable l            : line;
      variable found        : natural := 0;
      variable torn_frames  : natural := 0;
      variable switches     : natural := 0;
      variable speed_d      : std_logic;
      variable first        : natural;
      variable core_from    : time;
      variable hdmi_from    : time;
      variable hdmi_rate    : real;

      impure function rate(count : natural; since : time) return natural is
      begin
         return integer(real(count) * 1.0e12 / real((now - since) / 1 us));
      end function rate;
   begin
      if G_WAIT then
         loop
            wait on frame;
            found := found + 1;
            exit when found > 5 and distance >= 16#1000# and distance <= 16#2000#;
            assert found < 1500 report "The loop does not find its place" severity failure;
         end loop;
      else
         wait on frame;
      end if;
      wait on pictures;
      first     := pictures;
      core_from := now;
      wait on frame;
      hdmi_from := now;
      speed_d   := speed;
      for i in 1 to G_FRAMES loop
         wait on frame;
         if torn /= 0 then
            torn_frames := torn_frames + 1;
         end if;
         if speed /= speed_d then
            switches := switches + 1;
            speed_d  := speed;
         end if;
      end loop;
      hdmi_rate := real(rate(G_FRAMES, hdmi_from));
      wait on pictures;
      write(l, "CORE found=" & integer'image(found) & " frames=" & integer'image(G_FRAMES) &
               " torn=" & integer'image(torn_frames) & " switches=" & integer'image(switches) &
               " rate=" & integer'image(rate(pictures - first, core_from)) &
               " hdmi=" & integer'image(integer(hdmi_rate)) & " reset=" & to_string(rst));
      writeline(output, l);
      finish;
   end process p_check;

end architecture simulation;
