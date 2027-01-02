----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: from the raster of a core to the pins of the VGA connector
--
-- Plays a raster of check_analog_pins.py into the real analog_pipeline.vhd, with
-- a white picture and without a menu. Each line of the file "raster.txt" begins with
-- two numbers, what to do and how long:
--
--    0 n hs vs hblank vblank field           these signals for n clocks
--    1 0 left right top bottom pos_x pos_y   new settings
--    2 n                                     n clocks of reset
--
-- The file "pins.txt" gets a line for each change at the pins: the clock, HSYNC and
-- VSYNC as high-active pulses, and whether the color is not black. mixer_file.vhd
-- tells why this bench runs twice.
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

entity tb_analog_pins is
   generic (
      G_HSYNC   : natural := 0;       -- pulse widths of the sync reshaper, 0 = no reshaper
      G_VSYNC   : natural := 0;
      G_PIXEL_1 : natural := 4;       -- clocks per pixel of the core: the pixels have these two
      G_PIXEL_2 : natural := 4;       -- lengths in turn
      G_PAUSE   : boolean := false;   -- true = no pixel enable during the vertical blanking of the core
      G_DOUBLED : boolean := true;    -- true = VGA Standard, false = 15 kHz
      G_FONT    : string  := "Anikki-8x8-m2m.rom"
   );
end entity tb_analog_pins;

architecture simulation of tb_analog_pins is

   pure function sync_config return vga_sync_reshaper_cfg_t is
   begin
      if G_HSYNC = 0 then
         return C_VGA_SYNC_RESHAPER_OFF;
      end if;
      return (ENABLED => true, HSYNC_WIDTH_CLKS => G_HSYNC, VSYNC_WIDTH_LINES => G_VSYNC,
              HSYNC_POLARITY => '0', VSYNC_POLARITY => '0');
   end function sync_config;

   signal clk      : std_logic := '0';
   signal rst      : std_logic := '0';
   signal hs       : std_logic := '0';
   signal vs       : std_logic := '0';
   signal hblank   : std_logic := '1';
   signal vblank   : std_logic := '1';
   signal field    : std_logic := '0';
   signal ce       : std_logic := '0';
   signal adjust   : vga_adjust_t := C_VGA_ADJUST_OFF;

   signal pin_red  : std_logic_vector(7 downto 0);
   signal pin_hs   : std_logic;
   signal pin_vs   : std_logic;
   signal idle     : std_logic;
   signal doubled  : std_logic;

begin

   clk <= not clk after 5 ns;

   p_ce : process (clk)
      variable count : natural := 0;
   begin
      if rising_edge(clk) then
         count := (count + 1) mod (G_PIXEL_1 + G_PIXEL_2);
         ce    <= '0';
         if (count = 0 or count = G_PIXEL_1) and not (G_PAUSE and vblank = '1') then
            ce <= '1';
         end if;
      end if;
   end process p_ce;

   doubled <= '1' when G_DOUBLED else '0';

   i_analog_pipeline : entity work.analog_pipeline
      generic map (
         G_VGA_DX          => 256,
         G_VGA_DY          => 32,
         G_FONT_FILE       => G_FONT,
         G_FONT_DX         => 16,
         G_FONT_DY         => 16,
         G_VGA_STD_SYNC    => sync_config,
         G_VGA_LINEDOUBLER => true,
         G_VGA_ADJUST      => true
      )
      port map (
         video_clk_i             => clk,
         video_rst_i             => rst,
         video_ce_i              => ce,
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
         video_scandoubler_i     => doubled,
         video_csync_i           => '0',
         video_retro15kHz_i      => not doubled,
         video_pos_x_i           => to_signed(adjust.POS_X, 12),
         video_pos_y_i           => to_signed(adjust.POS_Y, 12),
         video_edge_left_i       => to_signed(adjust.EDGE_LEFT, 12),
         video_edge_right_i      => to_signed(adjust.EDGE_RIGHT, 12),
         video_edge_top_i        => to_signed(adjust.EDGE_TOP, 12),
         video_edge_bottom_i     => to_signed(adjust.EDGE_BOTTOM, 12),
         video_fl_i              => field,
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

   idle <= '1' when G_HSYNC /= 0 else '0';

   p_play : process
      file     f_in     : text open read_mode is "raster.txt";
      file     f_out    : text open write_mode is "pins.txt";
      variable l_in     : line;
      variable l_out    : line;
      variable what     : integer;
      variable n        : integer;
      variable values   : integer_vector(1 to 6);
      variable clock    : natural := 0;
      variable now_out  : bit_vector(1 to 3);
      variable last     : bit_vector(1 to 3) := "000";

      procedure read_values(count : natural) is
      begin
         for i in 1 to count loop
            read(l_in, values(i));
         end loop;
      end procedure read_values;

      pure function bit_of(value : integer) return std_logic is
      begin
         if value = 1 then
            return '1';
         end if;
         return '0';
      end function bit_of;

   begin
      while not endfile(f_in) loop
         readline(f_in, l_in);
         read(l_in, what);
         read(l_in, n);
         case what is
            when 0 =>
               read_values(5);
               hs     <= bit_of(values(1));
               vs     <= bit_of(values(2));
               hblank <= bit_of(values(3));
               vblank <= bit_of(values(4));
               field  <= bit_of(values(5));
            when 1 =>
               read_values(6);
               adjust <= (EDGE_LEFT => values(1), EDGE_RIGHT => values(2), EDGE_TOP => values(3),
                          EDGE_BOTTOM => values(4), POS_X => values(5), POS_Y => values(6));
            when others =>
               rst <= '1';
         end case;
         for i in 1 to n loop
            wait until rising_edge(clk);
            now_out := to_bitvector((pin_hs xor idle) & (pin_vs xor idle) & (pin_red(7) or pin_red(0)));
            if now_out /= last then
               write(l_out, integer'image(clock) & " " & to_string(now_out));
               writeline(f_out, l_out);
               last := now_out;
            end if;
            clock := clock + 1;
         end loop;
         if what = 2 then
            rst <= '0';
         end if;
      end loop;
      write(l_out, integer'image(clock) & " " & to_string(last));
      writeline(f_out, l_out);
      report "RASTER PLAYED";
      finish;
   end process p_play;

end architecture simulation;
