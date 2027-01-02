library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.video_modes_pkg.all;

entity democore_video is
   generic (
      G_RASTER      : raster_t;    -- the picture
      G_PIXEL_CLKS  : positive;    -- clock cycles per pixel
      G_LINE_HEIGHT : positive     -- positions of the game that a line shows, see democore.vhd
   );
   port (
      clk_main_i     : in  std_logic;

      -- Ball's RGB color value
      ball_col_rgb_i : in  std_logic_vector(23 downto 0);

      -- A picture for the ball: the address changes with the pixel, and the data comes one clock cycle later.
      -- See CORE/vhdl/demo_rom.vhd for the format. While ball_rom_on_i is '0' the ball has one color.
      ball_rom_on_i   : in  std_logic;
      ball_rom_addr_o : out std_logic_vector(7 downto 0);
      ball_rom_data_i : in  std_logic_vector(7 downto 0);

      -- The same for the paddle: one color for each of its columns
      paddle_rom_on_i   : in  std_logic;
      paddle_rom_addr_o : out std_logic_vector(6 downto 0);
      paddle_rom_data_i : in  std_logic_vector(7 downto 0);

      -- Game input
      ball_pos_x_i   : in  std_logic_vector(15 downto 0);
      ball_pos_y_i   : in  std_logic_vector(15 downto 0);
      paddle_pos_x_i : in  std_logic_vector(15 downto 0);
      paddle_pos_y_i : in  std_logic_vector(15 downto 0);
      score_i        : in  std_logic_vector(15 downto 0);
      lives_i        : in  std_logic_vector(3 downto 0);

      update_o       : out std_logic;

      -- Video output
      vga_ce_o       : out std_logic;
      vga_red_o      : out std_logic_vector(7 downto 0);
      vga_green_o    : out std_logic_vector(7 downto 0);
      vga_blue_o     : out std_logic_vector(7 downto 0);
      vga_vs_o       : out std_logic;
      vga_hs_o       : out std_logic;
      vga_hblank_o   : out std_logic;
      vga_vblank_o   : out std_logic
   );
end entity democore_video;

architecture synthesis of democore_video is

   -- All sizes and places are positions of the game
   constant C_DX             : natural := G_RASTER.H_PIXELS;
   constant C_DY             : natural := G_RASTER.V_PIXELS * G_LINE_HEIGHT;
   constant C_BORDER         : integer :=   4;
   constant C_SIZE_BALL      : integer :=  20;
   constant C_SIZE_PADDLE    : integer := 100;
   constant C_COL_LIGHT      : std_logic_vector(23 downto 0) := X"88CCAA";
   constant C_COL_DARK       : std_logic_vector(23 downto 0) := X"557766";
   constant C_COL_BORDER     : std_logic_vector(23 downto 0) := X"FFFFFF";
   constant C_COL_PADDLE     : std_logic_vector(23 downto 0) := X"40EE20";
   constant C_COL_LIVES      : std_logic_vector(23 downto 0) := X"EE40C0";
   constant C_COL_BLANK      : std_logic_vector(23 downto 0) := X"000000";
   constant C_POS_LIVES_X    : natural := 100;
   constant C_POS_LIVES_Y    : natural := 160;     -- below the lines that "Zoom-in" cuts off, see globals.vhd
   constant C_SIZE_LIVES_X   : natural := 4 * 16;  -- four hearts of 8 x 8 dots, each dot is 2 x 2 positions
   constant C_SIZE_LIVES_Y   : natural := 16;

   -- A byte of a ROM has 3 bits red, 3 bits green and 2 bits blue. The brightest value of each has to become 255.
   pure function to_rgb(color : std_logic_vector(7 downto 0)) return std_logic_vector is
      alias red   : std_logic_vector(2 downto 0) is color(7 downto 5);
      alias green : std_logic_vector(2 downto 0) is color(4 downto 2);
      alias blue  : std_logic_vector(1 downto 0) is color(1 downto 0);
   begin
      return red & red & red(2 downto 1) & green & green & green(2 downto 1) & blue & blue & blue & blue;
   end function to_rgb;

   type bitmap_vector_t is array (natural range <>) of std_logic_vector(63 downto 0);

   constant bitmaps : bitmap_vector_t := (
      -- Space
      "00000000" &
      "00000000" &
      "00000000" &
      "00000000" &
      "00000000" &
      "00000000" &
      "00000000" &
      "00000000",

      -- Heart
      "01101100" &
      "11101110" &
      "11111110" &
      "01111100" &
      "00111000" &
      "00111000" &
      "00010000" &
      "00000000",

      -- Digit 0
      "01111100" &
      "11000110" &
      "11001110" &
      "11011110" &
      "11110110" &
      "11100110" &
      "01111100" &
      "00000000",

      -- Digit 1
      "00110000" &
      "01110000" &
      "00110000" &
      "00110000" &
      "00110000" &
      "00110000" &
      "11111100" &
      "00000000");

   signal offset         : integer range 0 to 63 := 0;  -- Checkerboard horizontal offset

   signal lives_here     : boolean;
   signal lives_offset_x : integer range 0 to C_SIZE_LIVES_X - 1;
   signal lives_offset_y : integer range 0 to C_SIZE_LIVES_Y - 1;
   signal lives_bitmap   : std_logic_vector(63 downto 0);
   signal lives_index    : integer range 0 to 63;
   signal lives_pix      : std_logic;

   signal ce_count       : integer range 0 to G_PIXEL_CLKS - 1 := 0;
   signal video_ce       : std_logic := '0';

   signal ball_here      : boolean;
   signal ball_offset_x  : integer range 0 to C_SIZE_BALL - 1;
   signal ball_offset_y  : integer range 0 to C_SIZE_BALL - 1;
   signal paddle_here    : boolean;
   signal paddle_column  : integer range 0 to C_SIZE_PADDLE - 1;
   signal video_hs       : std_logic;
   signal video_vs       : std_logic;
   signal video_hblank   : std_logic;
   signal video_vblank   : std_logic;
   signal video_pixel_x  : integer range 0 to 2047;
   signal video_row      : integer range 0 to 2047;
   signal video_pixel_y  : integer range 0 to 2047 * G_LINE_HEIGHT;
   signal video_rgb      : std_logic_vector(23 downto 0);

begin

   p_ce : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         if ce_count = G_PIXEL_CLKS - 1 then
            ce_count <= 0;
            video_ce <= '1';
         else
            ce_count <= ce_count + 1;
            video_ce <= '0';
         end if;
      end if;
   end process p_ce;

   i_vga_controller : entity work.vga_controller
      port map (
         h_pulse   => G_RASTER.H_PULSE,
         h_bp      => G_RASTER.H_BP,
         h_pixels  => G_RASTER.H_PIXELS,
         h_fp      => G_RASTER.H_FP,
         h_pol     => '1',
         v_pulse   => G_RASTER.V_PULSE,
         v_bp      => G_RASTER.V_BP,
         v_pixels  => G_RASTER.V_PIXELS,
         v_fp      => G_RASTER.V_FP,
         v_pol     => '1',
         clk_i     => clk_main_i,
         ce_i      => video_ce,
         reset_n   => '1',
         h_sync    => video_hs,
         v_sync    => video_vs,
         h_blank   => video_hblank,
         v_blank   => video_vblank,
         column    => video_pixel_x,
         row       => video_row,
         n_blank   => open,
         n_sync    => open
      ); -- i_vga_controller

   video_pixel_y <= video_row * G_LINE_HEIGHT;

   -- Which pixel of the ball is this?
   p_ball : process (all)
      variable x, y : natural;
   begin
      x             := to_integer(unsigned(ball_pos_x_i));
      y             := to_integer(unsigned(ball_pos_y_i));
      ball_here     <= false;
      ball_offset_x <= 0;
      ball_offset_y <= 0;
      if video_pixel_x >= x and video_pixel_x < x + C_SIZE_BALL and
         video_pixel_y >= y and video_pixel_y < y + C_SIZE_BALL then
         ball_here     <= true;
         ball_offset_x <= video_pixel_x - x;
         ball_offset_y <= video_pixel_y - y;
      end if;
   end process p_ball;

   -- The picture begins behind the four letters at the start of the file. A line of it has as many pixels as the ball.
   ball_rom_addr_o <= std_logic_vector(to_unsigned(4 + (ball_offset_y / G_LINE_HEIGHT) * C_SIZE_BALL + ball_offset_x, 8));

   -- Which column of the paddle is this?
   p_paddle : process (all)
      variable x, y : natural;
   begin
      x             := to_integer(unsigned(paddle_pos_x_i));
      y             := to_integer(unsigned(paddle_pos_y_i));
      paddle_here   <= false;
      paddle_column <= 0;
      if video_pixel_x >= x and video_pixel_x < x + C_SIZE_PADDLE and
         video_pixel_y >= y and video_pixel_y < y + C_SIZE_BALL then
         paddle_here   <= true;
         paddle_column <= video_pixel_x - x;
      end if;
   end process p_paddle;

   paddle_rom_addr_o <= std_logic_vector(to_unsigned(paddle_column, 7));

   -- The offsets only count inside of the display. Outside they would leave their range, which is harmless in
   -- hardware, but a simulator stops there.
   p_lives : process (all)
   begin
      lives_here     <= false;
      lives_offset_x <= 0;
      lives_offset_y <= 0;
      if video_pixel_x >= C_POS_LIVES_X and video_pixel_x < C_POS_LIVES_X + C_SIZE_LIVES_X and
         video_pixel_y >= C_POS_LIVES_Y and video_pixel_y < C_POS_LIVES_Y + C_SIZE_LIVES_Y then
         lives_here     <= true;
         lives_offset_x <= video_pixel_x - C_POS_LIVES_X;
         lives_offset_y <= video_pixel_y - C_POS_LIVES_Y;
      end if;
   end process p_lives;

   lives_bitmap <= bitmaps(1) when lives_i(3-lives_offset_x/16) = '1' else bitmaps(0);
   lives_index  <= (7-lives_offset_y/2)*8 + 7-(lives_offset_x/2 mod 8);
   lives_pix    <= lives_bitmap(lives_index);

   p_rgb : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         if update_o = '1' then
            if offset = 0 then
               offset <= 63;
            else
               offset <= offset - 1;
            end if;
         end if;

         -- Render moving checkerboard background
         if (((video_pixel_x+offset)/32) mod 2) = ((video_pixel_y/32) mod 2) then
            video_rgb <= C_COL_LIGHT;
         else
            video_rgb <= C_COL_DARK;
         end if;

         -- Render white border
         if video_pixel_x < C_BORDER or video_pixel_x + C_BORDER >= C_DX or
            video_pixel_y < C_BORDER or video_pixel_y + C_BORDER >= C_DY then
               video_rgb <= C_COL_BORDER;
         end if;

         -- Render the ball: a red-ish square, or the picture that the user has loaded. There, 0 is transparent.
         if ball_here then
            if ball_rom_on_i = '0' then
               video_rgb <= ball_col_rgb_i;
            elsif ball_rom_data_i /= x"00" then
               video_rgb <= to_rgb(ball_rom_data_i);
            end if;
         end if;

         -- Render the paddle: green-ish, or the colors that the user has loaded
         if paddle_here then
            if paddle_rom_on_i = '0' then
               video_rgb <= C_COL_PADDLE;
            elsif paddle_rom_data_i /= x"00" then
               video_rgb <= to_rgb(paddle_rom_data_i);
            end if;
         end if;

         -- Render lives purple-ish
         if lives_here and lives_pix = '1' then
               video_rgb <= C_COL_LIVES;
         end if;

         -- Screen blanking outside visible area
         if video_hblank = '1' or video_vblank = '1' then
            video_rgb <= C_COL_BLANK;
         end if;

         vga_hs_o <= video_hs;
         vga_hblank_o <= video_hblank;
         vga_vblank_o <= video_vblank;

         -- The vertical sync pulse starts and ends together with a horizontal one, as in a real machine. Otherwise
         -- the composite sync of the VGA output would have pulses with a wrong length.
         if video_hs = '1' and vga_hs_o = '0' then
            vga_vs_o <= video_vs;
         end if;
      end if;
   end process p_rgb;

   vga_ce_o    <= video_ce;
   vga_red_o   <= video_rgb(23 downto 16);
   vga_green_o <= video_rgb(15 downto  8);
   vga_blue_o  <= video_rgb( 7 downto  0);

   update_o <= video_ce when video_pixel_x = 0 and video_pixel_y = 0 else '0';

end architecture synthesis;

