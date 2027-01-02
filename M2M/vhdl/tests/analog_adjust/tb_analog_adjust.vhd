----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: position, overscan and sync reshaper together in the analog pipeline
--
-- The bench looks at the pins of the VGA connector, behind the real
-- analog_pipeline.vhd. The core shows a white picture, so the first and the last
-- pixel that is not black are the edges of the picture. Measured in clocks and
-- lines against the leading edges of the syncs:
--
-- * the picture moves by exactly the requested steps,
-- * an extreme position stops where 8 clocks of black are left between the final
--   sync pulse and the picture, also if the reshaper makes the pulse longer,
-- * the edges stop before the final pulses, too,
-- * the pulses have the width and the polarity of the reshaper in each position,
-- * without the generic G_VGA_ADJUST nothing moves,
-- * with composite sync the reshaper is off and the position still works.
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

entity tb_analog_adjust is
   generic (
      G_ADJUST  : boolean := true;
      G_RESHAPE : boolean := true;
      G_FONT    : string  := "Anikki-8x8-m2m.rom"
   );
end entity tb_analog_adjust;

architecture simulation of tb_analog_adjust is

   -- One line: HSYNC from 0 to 23, picture from 116 to 435. One picture: VSYNC in the lines 0 to 2,
   -- picture in the lines 10 to 24. VSYNC changes with the end of HSYNC, like behind the scandoubler.
   constant C_H_TOTAL   : natural := 480;
   constant C_HS        : natural := 24;
   constant C_H_FIRST   : natural := 116;
   constant C_H_END     : natural := 436;
   constant C_V_TOTAL   : natural := 30;
   constant C_VS        : natural := 3;
   constant C_V_FIRST   : natural := 10;
   constant C_V_END     : natural := 25;
   constant C_V_LINES   : natural := C_V_END - C_V_FIRST;

   constant C_GUARD     : natural := 8;

   pure function sync_config return vga_sync_reshaper_cfg_t is
      variable result : vga_sync_reshaper_cfg_t := C_VGA_SYNC_RESHAPER_OFF;
   begin
      if G_RESHAPE then
         result := (ENABLED => true, HSYNC_WIDTH_CLKS => 48, VSYNC_WIDTH_LINES => 2,
                    HSYNC_POLARITY => '0', VSYNC_POLARITY => '0');
      end if;
      return result;
   end function sync_config;

   constant C_SYNC : vga_sync_reshaper_cfg_t := sync_config;

   signal clk      : std_logic := '0';
   signal rst      : std_logic := '1';
   signal h        : natural := 0;
   signal v        : natural := 0;
   signal hs       : std_logic := '0';
   signal vs       : std_logic := '0';
   signal hblank   : std_logic := '1';
   signal vblank   : std_logic := '1';

   signal adjust   : vga_adjust_t := C_VGA_ADJUST_OFF;
   signal csync    : std_logic := '0';

   signal pin_red  : std_logic_vector(7 downto 0);
   signal pin_hs   : std_logic;
   signal pin_vs   : std_logic;

   -- Measured in the last picture, from the leading edge of a sync on
   signal picture  : natural := 0;
   signal hs_width, first_col, last_col, vs_width, first_line, last_line : integer := -1;
   signal uneven   : boolean := false;

   signal hs_active : std_logic;     -- pins as high-active pulses
   signal vs_active : std_logic;

begin

   clk <= not clk after 5 ns;

   p_raster : process (clk)
   begin
      if rising_edge(clk) then
         if h = C_H_TOTAL - 1 then
            h <= 0;
            v <= (v + 1) mod C_V_TOTAL;
         else
            h <= h + 1;
         end if;
         hs     <= '1' when h < C_HS else '0';
         hblank <= '0' when h >= C_H_FIRST and h < C_H_END else '1';
         vblank <= '0' when v >= C_V_FIRST and v < C_V_END else '1';
         if h = C_HS then
            vs <= '1' when v < C_VS else '0';
         end if;
      end if;
   end process p_raster;

   i_analog_pipeline : entity work.analog_pipeline
      generic map (
         G_VGA_DX          => 256,
         G_VGA_DY          => 32,
         G_FONT_FILE       => G_FONT,
         G_FONT_DX         => 16,
         G_FONT_DY         => 16,
         G_VGA_STD_SYNC    => C_SYNC,
         G_VGA_LINEDOUBLER => true,
         G_VGA_ADJUST      => G_ADJUST
      )
      port map (
         video_clk_i             => clk,
         video_rst_i             => rst,
         video_ce_i              => '1',
         video_ce_ovl_i          => '1',
         video_red_i             => x"FF",
         video_green_i           => x"FF",
         video_blue_i            => x"FF",
         video_hs_i              => hs,
         video_vs_i              => vs,
         video_hblank_i          => hblank,
         video_vblank_i          => vblank,
         audio_clk_i             => '0',
         audio_rst_i             => '0',
         audio_left_i            => (others => '0'),
         audio_right_i           => (others => '0'),
         video_scandoubler_i     => not csync,
         video_csync_i           => csync,
         video_retro15kHz_i      => csync,
         video_pos_x_i           => to_signed(adjust.POS_X, 12),
         video_pos_y_i           => to_signed(adjust.POS_Y, 12),
         video_edge_left_i       => to_signed(adjust.EDGE_LEFT, 12),
         video_edge_right_i      => to_signed(adjust.EDGE_RIGHT, 12),
         video_edge_top_i        => to_signed(adjust.EDGE_TOP, 12),
         video_edge_bottom_i     => to_signed(adjust.EDGE_BOTTOM, 12),
         video_fl_i              => '0',
         vga_red_o               => pin_red,
         vga_green_o             => open,
         vga_blue_o              => open,
         vga_hs_o                => pin_hs,
         vga_vs_o                => pin_vs,
         vdac_clk_o              => open,
         vdac_syncn_o            => open,
         vdac_blankn_o           => open,
         video_osm_cfg_scaling_i => 0,
         video_osm_cfg_enable_i  => '0',
         video_osm_cfg_xy_i      => (others => '0'),
         video_osm_cfg_dxdy_i    => (others => '0'),
         video_osm_vram_addr_o   => open,
         video_osm_vram_data_i   => (others => '0')
      ); -- i_analog_pipeline

   -- With composite sync HSYNC is low-active on its pin, and the pin of VSYNC stays high. The bench
   -- then checks only the columns.
   hs_active <= not pin_hs when csync = '1' or (G_RESHAPE and C_SYNC.HSYNC_POLARITY = '0') else pin_hs;
   vs_active <= pin_vs     when csync = '1' or not (G_RESHAPE and C_SYNC.VSYNC_POLARITY = '0') else not pin_vs;

   p_measure : process (clk)
      variable hs_d, vs_d, on_d  : std_logic := '0';
      variable t, y              : natural := 0;
      variable pulse             : integer := -1;
      variable w, x0, x1, y0, y1 : integer := -1;
      variable vw                : integer := -1;
      variable bad               : boolean := false;
      variable on_i              : std_logic;
   begin
      if rising_edge(clk) then
         on_i := '1' when pin_red /= x"00" else '0';
         t := t + 1;
         if hs_active = '1' and hs_d = '0' then
            t := 0;
            y := y + 1;
         end if;
         if hs_active = '0' and hs_d = '1' then
            pulse := t;
         end if;
         if on_i = '1' and on_d = '0' then
            bad := bad or (x0 >= 0 and (x0 /= t or w /= pulse));
            x0  := t;
            w   := pulse;
            if y0 < 0 then
               y0 := y;
            end if;
            y1 := y;
         end if;
         if on_i = '0' and on_d = '1' then
            bad := bad or (x1 >= 0 and x1 /= t - 1);
            x1  := t - 1;
         end if;
         if vs_active = '0' and vs_d = '1' then
            vw := y;
         end if;

         -- One picture is over in the first line of the vertical blanking of the core
         if h = 0 and v = C_V_END + 1 then
            hs_width   <= w;
            first_col  <= x0;
            last_col   <= x1;
            vs_width   <= vw;
            first_line <= y0;
            last_line  <= y1;
            uneven     <= bad;
            picture    <= picture + 1;
            w := -1; x0 := -1; x1 := -1; y0 := -1; y1 := -1; vw := -1;
            bad := false;
         end if;
         if vs_active = '1' and vs_d = '0' then
            y := 0;
         end if;
         hs_d := hs_active;
         vs_d := vs_active;
         on_d := on_i;
      end if;
   end process p_measure;

   p_test : process
      variable bad : natural := 0;
      variable l0  : integer;

      procedure pictures(n : natural) is
      begin
         for i in 1 to n loop
            wait on picture;
         end loop;
      end procedure pictures;

      -- x0, x1: columns of the first and the last pixel after the leading edge of HSYNC
      -- y0, y1: lines after VSYNC, relative to the picture without adjustments
      procedure check(name : string; x0, x1, y0, y1 : integer) is
         variable w  : natural := C_HS;
         variable vw : natural := C_VS;
      begin
         if G_ADJUST then
            pictures(9);      -- the positioner waits until the syncs are steady
         else
            pictures(2);
         end if;
         if G_RESHAPE and csync = '0' then
            w  := C_SYNC.HSYNC_WIDTH_CLKS;
            vw := C_SYNC.VSYNC_WIDTH_LINES;
         end if;
         report name & ": HSYNC " & integer'image(hs_width) & " clocks, columns " & integer'image(first_col) &
                " to " & integer'image(last_col) & ", VSYNC " & integer'image(vs_width) & " lines, lines " &
                integer'image(first_line) & " to " & integer'image(last_line);
         if hs_width /= w or first_col /= x0 or last_col /= x1 or uneven or
            (csync = '0' and (vs_width /= vw or first_line /= l0 + y0 or last_line /= l0 + C_V_LINES - 1 + y1))
         then
            report "FAIL " & name & ": expected HSYNC " & integer'image(w) & ", columns " & integer'image(x0) &
                   " to " & integer'image(x1) & ", VSYNC " & integer'image(vw) & ", lines " &
                   integer'image(l0 + y0) & " to " & integer'image(l0 + C_V_LINES - 1 + y1) &
                   ", uneven=" & boolean'image(uneven) severity warning;
            bad := bad + 1;
         end if;
      end procedure check;

      -- Without the generic every setting shows the picture of the core
      procedure check_adjust(name : string; x0, x1, y0, y1 : integer) is
         variable late : natural;
      begin
         -- The reshaper has a register: its pulse comes one clock later
         late := 0;
         if G_RESHAPE and csync = '0' then
            late := 1;
         end if;
         if G_ADJUST then
            check(name, C_H_FIRST + x0 - late, C_H_END - 1 + x1 - late, y0, y1);
         else
            check(name & " (switched off)", C_H_FIRST - late, C_H_END - 1 - late, 0, 0);
         end if;
      end procedure check_adjust;

      variable most_left  : integer;
      variable room_left  : integer;
      variable most_right : integer;

   begin
      wait for 100 ns;
      wait until rising_edge(clk);
      rst <= '0';
      pictures(6);
      l0 := first_line;

      -- The room between the picture and the final pulse, and the general limit of an eighth line
      most_right := minimum(C_H_TOTAL - C_H_END - C_GUARD, C_H_TOTAL / 8);
      most_left  := C_H_FIRST - C_HS - C_GUARD;
      if G_RESHAPE then
         most_left := C_H_FIRST - (C_SYNC.HSYNC_WIDTH_CLKS + 1) - C_GUARD;
      end if;
      most_left  := minimum(most_left, C_H_TOTAL / 8);

      check_adjust("no adjustment", 0, 0, 0, 0);
      adjust.POS_X <= 5;
      check_adjust("5 to the right", 5, 5, 0, 0);
      adjust.POS_X <= -5;
      check_adjust("5 to the left", -5, -5, 0, 0);
      -- One step is one line of the core, which is two lines behind the scandoubler
      adjust <= (POS_Y => 2, others => 0);
      check_adjust("2 lines down", 0, 0, 4, 4);
      adjust <= (POS_Y => -2, others => 0);
      check_adjust("2 lines up", 0, 0, -4, -4);

      adjust <= (POS_X => 2047, others => 0);
      check_adjust("far to the right", most_right, most_right, 0, 0);
      adjust <= (POS_X => -2048, others => 0);
      check_adjust("far to the left", -most_left, -most_left, 0, 0);

      -- The edges move, the picture between them stays
      adjust <= (EDGE_LEFT => 20, EDGE_RIGHT => -30, EDGE_TOP => 3, EDGE_BOTTOM => -4, others => 0);
      check_adjust("edges inwards", 20, -30, 3, -4);
      adjust <= (EDGE_LEFT => -10, EDGE_RIGHT => 12, EDGE_TOP => -2, EDGE_BOTTOM => 0, others => 0);
      check_adjust("edges outwards", -10, 12, -2, 0);
      -- An edge stops before the pulse at the pin. The overscan works in front of the scandoubler,
      -- where 48 clocks of the reshaper and the one of its register are twice as many.
      room_left := C_H_FIRST - C_HS - C_GUARD;
      if G_RESHAPE then
         room_left := C_H_FIRST - 2 * (C_SYNC.HSYNC_WIDTH_CLKS + 1) - C_GUARD;
      end if;
      adjust <= (EDGE_LEFT => -2048, EDGE_TOP => -2048, others => 0);
      check_adjust("left and upper edge far outwards", -room_left, 0, C_VS + 3 - C_V_FIRST, 0);
      -- More picture, less room to move it
      adjust <= (EDGE_RIGHT => 12, POS_X => 2047, others => 0);
      check_adjust("right edge outwards, far to the right", most_right - 12, most_right, 0, 0);

      adjust <= C_VGA_ADJUST_OFF;
      check_adjust("back to no adjustment", 0, 0, 0, 0);

      -- Composite sync at 15 kHz: the pulses of the core, one step of POS_X is two clocks
      csync        <= '1';
      adjust.POS_X <= 5;
      wait until rising_edge(clk);
      check_adjust("composite sync, 5 steps to the right", 10, 10, 0, 0);

      if bad = 0 then
         report "TB PASSED";
      else
         report "TB FAILED " & integer'image(bad) & " checks";
      end if;
      finish;
   end process p_test;

end architecture simulation;
