----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Draws the On-Screen-Menu on top of a picture
--
-- The firmware places the menu on a canvas of G_VGA_DX x G_VGA_DY pixels. The
-- picture can be smaller: HDMI with 480 lines, a core that switches to 60 Hz and
-- shows fewer lines, or an analog picture with cropped edges. Therefore this file
-- measures the visible picture and makes the menu fit, see "Fit the menu into the
-- picture" below. The core and the firmware do not have to know about it.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.numeric_std_unsigned.all;

entity video_overlay is
   generic  (
      G_VGA_DX          : natural;
      G_VGA_DY          : natural;
      G_FONT_FILE       : string;
      G_FONT_DX         : natural;
      G_FONT_DY         : natural
   );
   port (
      vga_clk_i         : in  std_logic;

      -- VGA input
      vga_ce_i          : in  std_logic;
      vga_red_i         : in  std_logic_vector(7 downto 0);
      vga_green_i       : in  std_logic_vector(7 downto 0);
      vga_blue_i        : in  std_logic_vector(7 downto 0);
      vga_hs_i          : in  std_logic;
      vga_vs_i          : in  std_logic;
      vga_de_i          : in  std_logic;

      -- QNICE
      vga_cfg_scaling_i : in  natural range 0 to 8;
      vga_cfg_shift_i   : in  natural;
      vga_cfg_enable_i  : in  std_logic;
      vga_cfg_r15kHz_i  : in  std_logic;
      vga_cfg_xy_i      : in  std_logic_vector(15 downto 0);
      vga_cfg_dxdy_i    : in  std_logic_vector(15 downto 0);
      vga_vram_addr_o   : out std_logic_vector(15 downto 0);
      vga_vram_data_i   : in  std_logic_vector(15 downto 0);

      -- VGA output
      vga_ce_o          : out std_logic;
      vga_red_o         : out std_logic_vector(7 downto 0);
      vga_green_o       : out std_logic_vector(7 downto 0);
      vga_blue_o        : out std_logic_vector(7 downto 0);
      vga_hs_o          : out std_logic;
      vga_vs_o          : out std_logic;
      vga_de_o          : out std_logic
   );
end entity video_overlay;

architecture synthesis of video_overlay is

   type stage_t is record
      vga_ce      : std_logic;
      vga_pix_x   : std_logic_vector(10 downto 0);
      vga_pix_y   : std_logic_vector(10 downto 0);
      vga_red     : std_logic_vector( 7 downto 0);
      vga_green   : std_logic_vector( 7 downto 0);
      vga_blue    : std_logic_vector( 7 downto 0);
      vga_hs      : std_logic;
      vga_vs      : std_logic;
      vga_de      : std_logic;
      vga_col     : integer range 0 to 2047;
      vga_row     : integer range 0 to 2047;
   end record stage_t;

   signal stage1 : stage_t;
   signal stage2 : stage_t;
   signal stage3 : stage_t;
   signal stage4 : stage_t;
   signal stage5 : stage_t;
   signal stage6 : stage_t;
   signal stage7 : stage_t;
   signal stage8 : stage_t;
   signal stage9 : stage_t;
   signal stage10 : stage_t;
   signal stage11 : stage_t;

   ---------------------------------------
   -- Fit the menu into the picture
   ---------------------------------------

   -- Size of the menu: s draws a character of the canvas with 16-s instead of 16 pixels
   subtype size_t is natural range 0 to 8;

   -- A picture may have this many pixels fewer than the menu needs, at the right and at the bottom.
   -- At 100% a window at the lower edge loses only the empty part of its character cells there, and
   -- one at the right edge two pixels of its frame. In a smaller size the frame can lose more of its
   -- width, but only in a picture that is 1 to 4 pixels too small for exactly this size.
   constant C_TOLERANCE : natural := 4;

   -- The largest size at which a canvas of this many pixels fits into the picture
   pure function fitting_size(canvas : natural; visible : natural) return size_t is
   begin
      for s in 0 to 7 loop
         if visible >= (canvas * (16 - s) + 15) / 16 - C_TOLERANCE then
            return s;
         end if;
      end loop;
      return 8;
   end function fitting_size;

   signal fit_de_d   : std_logic := '0';
   signal fit_vs_d   : std_logic := '0';
   signal count_dx   : natural range 0 to 2047 := 0;  -- longest line of this picture so far
   signal count_dy   : natural range 0 to 2047 := 0;  -- lines of this picture so far
   signal visible_dx : natural range 0 to 2047 := G_VGA_DX;
   signal visible_dy : natural range 0 to 4095 := G_VGA_DY;
   signal new_values : std_logic := '0';
   signal last_x     : size_t := 0;
   signal last_y     : size_t := 0;
   signal fit_x      : size_t := 0;
   signal fit_y      : size_t := 0;
   signal scaling    : size_t := 0;
   signal shift_x    : unsigned(10 downto 0) := (others => '0');
   signal shift_y    : unsigned(10 downto 0) := (others => '0');

   signal stage10_vga_osm_on  : std_logic;
   signal stage10_vga_osm_rgb : std_logic_vector(23 downto 0);  -- 23..0 = RGB, 8 bits each

begin

   -----------------------------------------------
   -- Stage 1 : Recover pixel counters
   -----------------------------------------------

   i_vga_recover_counters : entity work.vga_recover_counters
      port map (
         vga_clk_i   => vga_clk_i,
         vga_ce_i    => vga_ce_i,
         vga_red_i   => vga_red_i,
         vga_green_i => vga_green_i,
         vga_blue_i  => vga_blue_i,
         vga_hs_i    => vga_hs_i,
         vga_vs_i    => vga_vs_i,
         vga_de_i    => vga_de_i,
         vga_ce_o    => stage1.vga_ce,
         vga_pix_x_o => stage1.vga_pix_x,
         vga_pix_y_o => stage1.vga_pix_y,
         vga_red_o   => stage1.vga_red,
         vga_green_o => stage1.vga_green,
         vga_blue_o  => stage1.vga_blue,
         vga_hs_o    => stage1.vga_hs,
         vga_vs_o    => stage1.vga_vs,
         vga_de_o    => stage1.vga_de
      ); -- i_vga_recover_counters

   -- Position on the canvas. The subtraction wraps around at 2048: a pixel left of the canvas gets a
   -- column far right of it.
   stage1.vga_col <= to_integer(unsigned(stage1.vga_pix_x) - shift_x);
   stage1.vga_row <= to_integer(unsigned(stage1.vga_pix_y) + shift_y) when vga_cfg_r15kHz_i = '0' else
                     to_integer(unsigned(std_logic_vector'(stage1.vga_pix_y(9 downto 0) & '0')) + shift_y);


   -----------------------------------------------
   -- Fit the menu into the picture
   --
   -- If the picture has fewer lines or columns than the canvas, the menu gets a smaller size: the
   -- largest one at which the whole canvas fits. The user can still select a smaller one.
   --
   -- That alone is not enough. vga_osm shrinks a window towards the canvas position (dx*8, dy*8),
   -- which is half a window away from the upper left corner of the canvas. So in size s a window at
   -- the top starts dy*8 * s/16 lines lower than in size 0, and a picture that is too small has no
   -- room for this. Therefore the canvas moves up by that distance for s = fit_y, and to the left
   -- by the same distance for the columns. Then every window that lies on the canvas is visible, at
   -- each position and in each size from the fitting one on.
   -----------------------------------------------

   p_measure : process (vga_clk_i)
   begin
      if rising_edge(vga_clk_i) then
         new_values <= '0';

         if stage1.vga_ce = '1' then
            fit_de_d <= stage1.vga_de;
            fit_vs_d <= stage1.vga_vs;

            if stage1.vga_de = '1' then
               if to_integer(stage1.vga_pix_x) >= count_dx then
                  count_dx <= (to_integer(stage1.vga_pix_x) + 1) mod 2048;
               end if;
               if fit_de_d = '0' then
                  count_dy <= (count_dy + 1) mod 2048;
               end if;
            end if;

            if fit_vs_d = '0' and stage1.vga_vs = '1' then
               count_dx <= 0;
               count_dy <= 0;
               -- A picture without a visible line tells nothing, the old values stay
               if count_dy /= 0 then
                  visible_dx <= count_dx;
                  visible_dy <= count_dy;
                  if vga_cfg_r15kHz_i = '1' then
                     visible_dy <= count_dy * 2;    -- each line shows two lines of the canvas
                  end if;
                  new_values <= '1';
               end if;
            end if;
         end if;
      end if;
   end process p_measure;

   p_fit : process (vga_clk_i)
      variable new_x : size_t;
      variable new_y : size_t;
      variable size  : size_t;
      variable shift : signed(11 downto 0);
   begin
      if rising_edge(vga_clk_i) then
         -- Two pictures in a row have to agree: during a change of the video mode or a reset of the
         -- core a picture can be cut off
         if new_values = '1' then
            new_x  := fitting_size(G_VGA_DX, visible_dx);
            new_y  := fitting_size(G_VGA_DY, visible_dy);
            last_x <= new_x;
            last_y <= new_y;
            if new_x = last_x then
               fit_x <= new_x;
            end if;
            if new_y = last_y then
               fit_y <= new_y;
            end if;
         end if;

         size := vga_cfg_scaling_i;
         if size < fit_x then
            size := fit_x;
         end if;
         if size < fit_y then
            size := fit_y;
         end if;
         scaling <= size;

         shift   := to_signed(vga_cfg_shift_i, 12) - to_signed(to_integer(vga_cfg_dxdy_i(14 downto 8)) * fit_x / 2, 12);
         shift_x <= unsigned(shift(10 downto 0));
         shift_y <= to_unsigned(to_integer(vga_cfg_dxdy_i(6 downto 0)) * fit_y / 2, 11);
      end if;
   end process p_fit;


   -----------------------------------------------
   -- Instantiate On-Screen-Menu generator
   -----------------------------------------------

   i_vga_osm : entity work.vga_osm
      generic map (
         G_VGA_DX              => G_VGA_DX,
         G_VGA_DY              => G_VGA_DY,
         G_FONT_FILE           => G_FONT_FILE,
         G_FONT_DX             => G_FONT_DX,
         G_FONT_DY             => G_FONT_DY
      )
      port map (
         clk_i                 => vga_clk_i,
         vga_col_i             => stage1.vga_col,
         vga_row_i             => stage1.vga_row,
         vga_osm_cfg_scaling_i => scaling,
         vga_osm_cfg_r15kHz_i  => vga_cfg_r15kHz_i,
         vga_osm_cfg_xy_i      => vga_cfg_xy_i,
         vga_osm_cfg_dxdy_i    => vga_cfg_dxdy_i,
         vga_osm_cfg_enable_i  => vga_cfg_enable_i,
         vga_osm_vram_addr_o   => vga_vram_addr_o,              -- Stage 5
         vga_osm_vram_data_i   => vga_vram_data_i( 7 downto 0), -- Stage 6
         vga_osm_vram_attr_i   => vga_vram_data_i(15 downto 8), -- Stage 6
         vga_osm_on_o          => stage10_vga_osm_on,
         vga_osm_rgb_o         => stage10_vga_osm_rgb
      ); -- i_vga_osm


   -- Clear video output outside visible screen.
   p_stage2 : process (vga_clk_i)
   begin
      if rising_edge(vga_clk_i) then
         stage2 <= stage1;
         if not stage1.vga_de then
            stage2.vga_red   <= (others => '0');
            stage2.vga_blue  <= (others => '0');
            stage2.vga_green <= (others => '0');
         end if;
      end if;
   end process p_stage2;

   -- Delay the video stream to bring it in sync with the OSM overlay.
   p_stage345678910 : process (vga_clk_i)
   begin
      if rising_edge(vga_clk_i) then
         stage3 <= stage2;
         stage4 <= stage3;
         stage5 <= stage4;
         stage6 <= stage5;
         stage7 <= stage6;
         stage8 <= stage7;
         stage9 <= stage8;
         stage10 <= stage9;
      end if;
   end process p_stage345678910;

   p_stage11 : process (vga_clk_i)
   begin
      if rising_edge(vga_clk_i) then
         stage11 <= stage10;

         -- On-Screen Menu overlay. The column counter stands still during the blanking, right behind
         -- the picture. If this column belongs to the menu, its color would go to the VGA connector
         -- during HSYNC, where a monitor takes its black level.
         if stage10_vga_osm_on = '1' and stage10.vga_de = '1' then
            stage11.vga_red   <= stage10_vga_osm_rgb(23 downto 16);
            stage11.vga_green <= stage10_vga_osm_rgb(15 downto  8);
            stage11.vga_blue  <= stage10_vga_osm_rgb( 7 downto  0);
         end if;

      end if;
   end process p_stage11;

   vga_hs_o    <= stage11.vga_hs;
   vga_vs_o    <= stage11.vga_vs;
   vga_de_o    <= stage11.vga_de;
   vga_ce_o    <= stage11.vga_ce;
   vga_red_o   <= stage11.vga_red;
   vga_green_o <= stage11.vga_green;
   vga_blue_o  <= stage11.vga_blue;

end architecture synthesis;
