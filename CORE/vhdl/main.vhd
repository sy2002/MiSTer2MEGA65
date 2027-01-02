----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Wrapper for the MiSTer core that runs exclusively in the core's clock domanin
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.video_modes_pkg.all;

entity main is
   generic (
      G_VDNUM                 : natural                     -- amount of virtual drives
   );
   port (
      clk_main_i              : in  std_logic;
      reset_soft_i            : in  std_logic;
      reset_hard_i            : in  std_logic;
      pause_i                 : in  std_logic;

      -- MiSTer core main clock speed:
      -- Make sure you pass very exact numbers here, because they are used for avoiding clock drift at derived clocks
      clk_main_speed_i        : in  natural;

      -- '1' = VGA gets the picture with its original 15 kHz, '0' = with 31 kHz from the scandoubler
      video_retro15khz_i      : in  std_logic;

      -- "New game" in the menu: '1' for one clock cycle
      new_game_i              : in  std_logic;

      -- The ball: white instead of orange, or the picture in the ROM that the user has loaded, see demo_rom.vhd
      ball_white_i            : in  std_logic;
      ball_rom_on_i           : in  std_logic;
      ball_rom_addr_o         : out std_logic_vector(7 downto 0);
      ball_rom_data_i         : in  std_logic_vector(7 downto 0);

      -- The paddle: green, or the colors that the user has loaded, one for each column
      paddle_rom_on_i         : in  std_logic;
      paddle_rom_addr_o       : out std_logic_vector(6 downto 0);
      paddle_rom_data_i       : in  std_logic_vector(7 downto 0);

      -- Video output
      video_ce_o              : out std_logic;
      video_ce_ovl_o          : out std_logic;
      video_red_o             : out std_logic_vector(7 downto 0);
      video_green_o           : out std_logic_vector(7 downto 0);
      video_blue_o            : out std_logic_vector(7 downto 0);
      video_vs_o              : out std_logic;
      video_hs_o              : out std_logic;
      video_hblank_o          : out std_logic;
      video_vblank_o          : out std_logic;

      -- Audio output (Signed PCM)
      audio_left_o            : out signed(15 downto 0);
      audio_right_o           : out signed(15 downto 0);

      -- M2M Keyboard interface
      kb_key_num_i            : in  integer range 0 to 79;    -- cycles through all MEGA65 keys
      kb_key_pressed_n_i      : in  std_logic;                -- low active: debounced feedback: is kb_key_num_i pressed right now?

      -- MEGA65 joysticks and paddles/mouse/potentiometers
      joy_1_up_n_i            : in  std_logic;
      joy_1_down_n_i          : in  std_logic;
      joy_1_left_n_i          : in  std_logic;
      joy_1_right_n_i         : in  std_logic;
      joy_1_fire_n_i          : in  std_logic;

      joy_2_up_n_i            : in  std_logic;
      joy_2_down_n_i          : in  std_logic;
      joy_2_left_n_i          : in  std_logic;
      joy_2_right_n_i         : in  std_logic;
      joy_2_fire_n_i          : in  std_logic;

      pot1_x_i                : in  std_logic_vector(7 downto 0);
      pot1_y_i                : in  std_logic_vector(7 downto 0);
      pot2_x_i                : in  std_logic_vector(7 downto 0);
      pot2_y_i                : in  std_logic_vector(7 downto 0)
   );
end entity main;

architecture synthesis of main is

-- These two signals belong to the demo core
signal keyboard_n          : std_logic_vector(79 downto 0);

signal ball_color          : std_logic_vector(23 downto 0);        -- RGB

-- Clock enables of the picture
signal video_ce            : std_logic;
signal video_ce_d          : std_logic_vector(1 downto 0) := "00";

begin

   ball_color <= x"FFFFFF" when ball_white_i = '1' else x"EE4020";

   -- @PORT-TODO: Put the MiSTer core here, in the place of i_democore. The ports for the ball, the paddle and "New game",
   -- their lines at i_main and in p_menu_main in mega65.vhd, and the folder M2M/vhdl/democore go away with the demo core.
   --
   -- The demo core's purpose is to show a test image and to make sure, that the MiSTer2MEGA65 framework
   -- can be synthesized and run stand-alone without an actual MiSTer core being there, yet
   i_democore : entity work.democore
      port map (
         clk_main_i           => clk_main_i,

         reset_i              => reset_soft_i or reset_hard_i,       -- long and short press of reset button mean the same
         pause_i              => pause_i,

         new_game_i           => new_game_i,

         ball_col_rgb_i       => ball_color,
         ball_rom_on_i        => ball_rom_on_i,                      -- the picture from the ROM instead of the color
         ball_rom_addr_o      => ball_rom_addr_o,
         ball_rom_data_i      => ball_rom_data_i,
         paddle_rom_on_i      => paddle_rom_on_i,
         paddle_rom_addr_o    => paddle_rom_addr_o,
         paddle_rom_data_i    => paddle_rom_data_i,
         paddle_speed_i       => x"1",                               -- paddle speed is about 50 pixels / sec (due to 50 Hz)

         keyboard_n_i         => keyboard_n,                         -- move the paddle with the cursor left/right keys...
         joy_up_n_i           => joy_1_up_n_i,                       -- ... or move the paddle with a joystick in port #1
         joy_down_n_i         => joy_1_down_n_i,
         joy_left_n_i         => joy_1_left_n_i,
         joy_right_n_i        => joy_1_right_n_i,
         joy_fire_n_i         => joy_1_fire_n_i,

         vga_ce_o             => video_ce,
         vga_red_o            => video_red_o,
         vga_green_o          => video_green_o,
         vga_blue_o           => video_blue_o,
         vga_vs_o             => video_vs_o,
         vga_hs_o             => video_hs_o,
         vga_hblank_o         => video_hblank_o,
         vga_vblank_o         => video_vblank_o,

         audio_left_o         => audio_left_o,
         audio_right_o        => audio_right_o
      ); -- i_democore

   -- @PORT-TODO: video_ce_o and video_ce_ovl_o tell M2M when to look at the picture. Calculate them for your core.
   --
   -- video_ce_o     is '1' for one clock cycle per pixel, as the core sends them: in front of the scandoubler.
   --
   -- video_ce_ovl_o is the same for the VGA output, behind the scandoubler. It also draws the menu, one pixel of it
   --                per pulse. So a visible line has to contain at least VGA_DX pulses (globals.vhd), otherwise the
   --                menu gets smaller. The distance of the pulses has to divide the line that VGA gets, and each
   --                pixel needs at least one of them.
   --
   -- The demo core has 54 MHz and shows 720 pixels, each of them for 4 clock cycles. A line has 864 * 4 = 3456 clock
   -- cycles, and 2880 of them are visible. VGA_DX is 720.
   --    15 kHz:   2880 visible clock cycles / 720 = a pulse in every 4th clock cycle
   --    Standard: the scandoubler sends each line twice in half of the time: 1440 / 720 = every 2nd clock cycle
   video_ce_o <= video_ce;

   ce_ovl_proc : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         video_ce_d <= video_ce_d(0) & video_ce;
      end if;
   end process ce_ovl_proc;

   video_ce_ovl_o <= video_ce when video_retro15khz_i = '1' else video_ce or video_ce_d(1);

   -- Keyboard mapping and keyboard behavior
   -- Each core is treating the keyboard in a different way: Some need low-active "matrices", some
   -- might need small high-active keyboard memories, etc. This is why the MiSTer2MEGA65 framework
   -- lets you define literally everything and only provides a minimal abstraction layer to the keyboard.
   -- You need to adjust keyboard.vhd to your needs
   i_keyboard : entity work.keyboard
      port map (
         clk_main_i           => clk_main_i,

         -- Interface to the MEGA65 keyboard
         key_num_i            => kb_key_num_i,
         key_pressed_n_i      => kb_key_pressed_n_i,

         -- The output of keyboard.vhd: it changes together with that file
         -- "example_n_o" is a low active register and used by the demo core: one bit per key, and
         -- the number of the bit is the number of the key (constants m65_* in keyboard.vhd)
         example_n_o          => keyboard_n
      ); -- i_keyboard

end architecture synthesis;

