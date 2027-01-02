----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- MEGA65 main file that contains the whole machine
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.globals.all;
use work.types_pkg.all;
use work.video_modes_pkg.all;
use work.qnice_tools.all;

library xpm;
use xpm.vcomponents.all;

entity MEGA65_Core is
generic (
   G_BOARD : string                                         -- Which platform are we running on.
);
port (
   --------------------------------------------------------------------------------------------------------
   -- QNICE Clock Domain
   --------------------------------------------------------------------------------------------------------

   -- Get QNICE clock from the framework: for the vdrives as well as for RAMs and ROMs
   qnice_clk_i             : in  std_logic;
   qnice_rst_i             : in  std_logic;

   -- Video and audio mode control
   qnice_dvi_o             : out std_logic;              -- 0=HDMI (with sound), 1=DVI (no sound)
   qnice_video_mode_o      : out video_mode_type;        -- Defined in video_modes_pkg.vhd
   qnice_osm_cfg_scaling_o : out std_logic_vector(8 downto 0);
   qnice_scandoubler_o     : out std_logic;              -- 0 = no scandoubler, 1 = scandoubler
   qnice_audio_mute_o      : out std_logic;
   qnice_audio_filter_o    : out std_logic;
   qnice_zoom_crop_o       : out std_logic;
   qnice_hdmi_view_size_o  : out std_logic_vector(1 downto 0) := (others => '0');
   qnice_ascal_mode_o      : out std_logic_vector(1 downto 0);
   qnice_ascal_polyphase_o : out std_logic;
   qnice_ascal_triplebuf_o : out std_logic;
   qnice_retro15kHz_o      : out std_logic;              -- 0 = normal frequency, 1 = retro 15 kHz frequency
   qnice_csync_o           : out std_logic;              -- 0 = normal HS/VS, 1 = Composite Sync  
   qnice_zoom_window_o     : out std_logic := '0';       -- selects one of the two HDMI_ZOOM_WINDOWS in globals.vhd
   qnice_vga_adjust_o      : out vga_adjust_t;           -- Position and overscan of the analog picture, see video_modes_pkg.vhd

   -- Flip joystick ports
   qnice_flip_joyports_o   : out std_logic;

   -- Paddles per connector of the MEGA65, independent of "flip joystick ports": bit 0 = port 1,
   -- bit 1 = port 2. '0' = Commodore paddles (470 kOhm) or a 1351 mouse, '1' = Atari CX30 paddles (1 MOhm)
   qnice_paddle_atari_o    : out std_logic_vector(1 downto 0);

   -- On-Screen-Menu selections
   qnice_osm_control_i     : in  std_logic_vector(511 downto 0);

   -- QNICE general purpose register
   qnice_gp_reg_i          : in  std_logic_vector(255 downto 0);

   -- Core-specific devices
   qnice_dev_id_i          : in  std_logic_vector(15 downto 0);
   qnice_dev_addr_i        : in  std_logic_vector(27 downto 0);
   qnice_dev_data_i        : in  std_logic_vector(15 downto 0);
   qnice_dev_data_o        : out std_logic_vector(15 downto 0);
   qnice_dev_ce_i          : in  std_logic;
   qnice_dev_we_i          : in  std_logic;
   qnice_dev_wait_o        : out std_logic;

   --------------------------------------------------------------------------------------------------------
   -- HyperRAM Clock Domain
   --------------------------------------------------------------------------------------------------------

   hr_clk_i                : in  std_logic;
   hr_rst_i                : in  std_logic;
   hr_core_write_o         : out std_logic;
   hr_core_read_o          : out std_logic;
   hr_core_address_o       : out std_logic_vector(31 downto 0);
   hr_core_writedata_o     : out std_logic_vector(15 downto 0);
   hr_core_byteenable_o    : out std_logic_vector( 1 downto 0);
   hr_core_burstcount_o    : out std_logic_vector( 7 downto 0);
   hr_core_readdata_i      : in  std_logic_vector(15 downto 0);
   hr_core_readdatavalid_i : in  std_logic;
   hr_core_waitrequest_i   : in  std_logic;
   hr_high_i               : in  std_logic;  -- Core is too fast
   hr_low_i                : in  std_logic;  -- Core is too slow

   --------------------------------------------------------------------------------------------------------
   -- Video Clock Domain
   --------------------------------------------------------------------------------------------------------

   video_clk_o             : out std_logic;
   video_rst_o             : out std_logic;
   video_ce_o              : out std_logic;
   video_ce_ovl_o          : out std_logic;
   video_red_o             : out std_logic_vector(7 downto 0);
   video_green_o           : out std_logic_vector(7 downto 0);
   video_blue_o            : out std_logic_vector(7 downto 0);
   video_vs_o              : out std_logic;
   video_hs_o              : out std_logic;
   video_hblank_o          : out std_logic;
   video_vblank_o          : out std_logic;
   video_fl_o              : out std_logic := '0';       -- only for an interlaced picture: '0' while the core sends the
                                                         -- lines 0, 2, 4, ... and '1' while it sends 1, 3, 5, ...

   --------------------------------------------------------------------------------------------------------
   -- Core Clock Domain
   --------------------------------------------------------------------------------------------------------

   clk_i                   : in  std_logic;              -- 100 MHz clock

   -- Share clock and reset with the framework
   main_clk_o              : out std_logic;              -- CORE's 54 MHz clock
   main_rst_o              : out std_logic;              -- CORE's reset, synchronized

   -- There are 2 resets:
   --    m2m:   Hard reset, the framework resets as well: after power-on until the clocks are stable, and when
   --           the reset button is held for 1.5 seconds
   --    core:  Soft reset of the core only: any press of the reset button, and the bit M2M$CSR_RESET of the
   --           firmware. The bit is set after power-on, and the Shell clears it when it is ready.
   main_reset_m2m_i        : in  std_logic;
   main_reset_core_i       : in  std_logic;

   -- '1' while a virtual drive holds unsaved data: a short press of the reset button is ignored. A core with
   -- write access to disk images connects this to cache_dirty_o of vdrives.vhd, otherwise it is '0'.
   main_prevent_reset_o    : out std_logic;

   main_pause_core_i       : in  std_logic;

   -- On-Screen-Menu selections
   main_osm_control_i      : in  std_logic_vector(511 downto 0);

   -- QNICE general purpose register converted to main clock domain
   main_qnice_gp_reg_i     : in  std_logic_vector(255 downto 0);

   -- Audio output (Signed PCM)
   main_audio_left_o       : out signed(15 downto 0);
   main_audio_right_o      : out signed(15 downto 0);

   -- M2M Keyboard interface
   main_kb_key_num_i       : in  integer range 0 to 79;  -- cycles through all MEGA65 keys
   main_kb_key_pressed_n_i : in  std_logic;              -- low active: debounced feedback: is kb_key_num_i pressed right now?
   main_kb_capslock_n_i    : in  std_logic;              -- low active: Caps Lock is engaged (LED on), also while the menu is open

   -- The key that opens and closes the menu. The numbers are those of keyboard.vhd, for example 67 = Help,
   -- 69 = F11, 70 = F13. With osm_combo_o = '0' it is osm_key_a_o alone. With osm_combo_o = '1' it is a pair:
   -- the user holds osm_key_a_o and presses osm_key_b_o, for example MEGA (61) and Run/Stop (63).
   -- A core can use constants, or decode menu items, so that the user chooses. Things to know:
   --  * The core still sees these keys while the menu is closed. So choose a key that the core does not need.
   --    The function keys are often wanted twice, for example F9 to F13 for keyboard shortcuts.
   --  * The Shell itself uses the cursor keys, Return, Space, Run/Stop, F1 and F3. They only work as
   --    osm_key_b_o of a pair.
   --  * The debug mode of the Shell (hold Run/Stop and Cursor Up, then press the menu key) cannot be reached
   --    while a pair with Run/Stop is selected.
   osm_key_a_o             : out integer range 0 to 79;
   osm_key_b_o             : out integer range 0 to 79;  -- only used if osm_combo_o = '1'
   osm_combo_o             : out std_logic;

   -- Power led and drive led
   main_power_led_o        : out std_logic;
   main_power_led_col_o    : out std_logic_vector(23 downto 0);
   main_drive_led_o        : out std_logic;
   main_drive_led_col_o    : out std_logic_vector(23 downto 0);

   -- Joysticks and paddles. Each line is '0' while the switch is closed (_i). A core can also pull a line
   -- low (_o = '0') to talk to a device in the port: on R4, R5 and R6, not on R3. The core does not read
   -- its own pull-down back. JOY_FILTER in globals.vhd switches the 1 ms filter of the inputs.
   main_joy_1_up_n_i       : in  std_logic;
   main_joy_1_down_n_i     : in  std_logic;
   main_joy_1_left_n_i     : in  std_logic;
   main_joy_1_right_n_i    : in  std_logic;
   main_joy_1_fire_n_i     : in  std_logic;
   main_joy_1_up_n_o       : out std_logic;
   main_joy_1_down_n_o     : out std_logic;
   main_joy_1_left_n_o     : out std_logic;
   main_joy_1_right_n_o    : out std_logic;
   main_joy_1_fire_n_o     : out std_logic;
   main_joy_2_up_n_i       : in  std_logic;
   main_joy_2_down_n_i     : in  std_logic;
   main_joy_2_left_n_i     : in  std_logic;
   main_joy_2_right_n_i    : in  std_logic;
   main_joy_2_fire_n_i     : in  std_logic;
   main_joy_2_up_n_o       : out std_logic;
   main_joy_2_down_n_o     : out std_logic;
   main_joy_2_left_n_o     : out std_logic;
   main_joy_2_right_n_o    : out std_logic;
   main_joy_2_fire_n_o     : out std_logic;

   -- Paddle values: 0 to 255, inverted (255 minus the measured value), also for the position of a 1351 mouse
   main_pot1_x_i           : in  std_logic_vector(7 downto 0);
   main_pot1_y_i           : in  std_logic_vector(7 downto 0);
   main_pot2_x_i           : in  std_logic_vector(7 downto 0);
   main_pot2_y_i           : in  std_logic_vector(7 downto 0);

   -- Amiga mouse per connector of the MEGA65, independent of "flip joystick ports": bit 0 = port 1,
   -- bit 1 = port 2. With main_mouse_amiga_o = '1' the mouse no longer looks like held joystick
   -- directions, and its movement arrives on the paddle inputs as that of a Commodore 1351 mouse. The left
   -- button is "fire", the right one "up", the middle one "down". With main_mouse_rclick_o = '1' the MEGA
   -- key together with the left button is a right click.
   main_mouse_amiga_o      : out std_logic_vector(1 downto 0);
   main_mouse_rclick_o     : out std_logic_vector(1 downto 0);

   -- Date and time in the format of MiSTer, see M2M/vhdl/i2c/rtc_controller.vhd. All bits change
   -- together, so the others can be taken in the same clock in which bit 64 flips.
   main_rtc_i              : in  std_logic_vector(64 downto 0);

   -- CBM-488/IEC serial port
   iec_reset_n_o           : out std_logic;
   iec_atn_n_o             : out std_logic;
   iec_clk_en_o            : out std_logic;
   iec_clk_n_i             : in  std_logic;
   iec_clk_n_o             : out std_logic;
   iec_data_en_o           : out std_logic;
   iec_data_n_i            : in  std_logic;
   iec_data_n_o            : out std_logic;
   iec_srq_en_o            : out std_logic;
   iec_srq_n_i             : in  std_logic;
   iec_srq_n_o             : out std_logic;

   -- Internal floppy drive (drive A of the 34-pin connector). All signals are low active. They are
   -- connected to the pins directly, so the inputs are asynchronous and need a synchronizer.
   f_rdata_i               : in  std_logic;  -- read data pulses
   f_index_i               : in  std_logic;
   f_track0_i              : in  std_logic;
   f_writeprotect_i        : in  std_logic;
   f_diskchanged_i         : in  std_logic;
   f_motora_o              : out std_logic;
   f_selecta_o             : out std_logic;
   f_side1_o               : out std_logic;
   f_stepdir_o             : out std_logic;
   f_step_o                : out std_logic;
   f_density_o             : out std_logic;
   f_wdata_o               : out std_logic;  -- write data pulses
   f_wgate_o               : out std_logic;  -- write gate: while it is low, the drive writes

   -- C64 Expansion Port (aka Cartridge Port)
   cart_en_o               : out std_logic;  -- Enable port, active high
   cart_phi2_o             : out std_logic;
   cart_dotclock_o         : out std_logic;
   cart_dma_i              : in  std_logic;
   cart_reset_oe_o         : out std_logic;
   cart_reset_i            : in  std_logic;
   cart_reset_o            : out std_logic;
   cart_game_oe_o          : out std_logic;
   cart_game_i             : in  std_logic;
   cart_game_o             : out std_logic;
   cart_exrom_oe_o         : out std_logic;
   cart_exrom_i            : in  std_logic;
   cart_exrom_o            : out std_logic;
   cart_nmi_oe_o           : out std_logic;
   cart_nmi_i              : in  std_logic;
   cart_nmi_o              : out std_logic;
   cart_irq_oe_o           : out std_logic;
   cart_irq_i              : in  std_logic;
   cart_irq_o              : out std_logic;
   cart_roml_oe_o          : out std_logic;
   cart_roml_i             : in  std_logic;
   cart_roml_o             : out std_logic;
   cart_romh_oe_o          : out std_logic;
   cart_romh_i             : in  std_logic;
   cart_romh_o             : out std_logic;
   cart_ctrl_oe_o          : out std_logic; -- 0 : tristate (i.e. input), 1 : output
   cart_ba_i               : in  std_logic;
   cart_rw_i               : in  std_logic;
   cart_io1_i              : in  std_logic;
   cart_io2_i              : in  std_logic;
   cart_ba_o               : out std_logic;
   cart_rw_o               : out std_logic;
   cart_io1_o              : out std_logic;
   cart_io2_o              : out std_logic;
   cart_addr_oe_o          : out std_logic; -- 0 : tristate (i.e. input), 1 : output
   cart_a_i                : in  unsigned(15 downto 0);
   cart_a_o                : out unsigned(15 downto 0);
   cart_data_oe_o          : out std_logic; -- 0 : tristate (i.e. input), 1 : output
   cart_d_i                : in  unsigned( 7 downto 0);
   cart_d_o                : out unsigned( 7 downto 0)
);
end entity MEGA65_Core;

architecture synthesis of MEGA65_Core is

---------------------------------------------------------------------------------------------
-- Clocks and active high reset signals for each clock domain
---------------------------------------------------------------------------------------------

signal main_clk               : std_logic;               -- Core main clock
signal main_rst               : std_logic;

-- Sound of the core, in front of the volume control
signal main_core_audio_left   : signed(15 downto 0);
signal main_core_audio_right  : signed(15 downto 0);

---------------------------------------------------------------------------------------------
-- The lines of the menu
---------------------------------------------------------------------------------------------

-- @PORT-TODO: Replace these numbers when you write your own menu. Each one is the position of a line in OPTM_ITEMS
-- of config.vhd, counted from 0, and it is also the number of the bit in qnice_osm_control_i and main_osm_control_i.
-- The firmware gets them as OSM_* (see CORE/m2m-rom/make_rom.sh). "(firmware)" marks those that only the firmware uses.
--
-- A new line in the menu moves all lines behind it. The text behind each constant is the text of its line:
-- M2M/tools/check_menu.py compares the two and finds a constant that is wrong. CORE/vhdl/tests/menu_wiring selects each
-- line and looks what it does.
constant C_MENU_CLOCK             : natural :=   0;   -- menu: "Demo Core      00:00:00"  (firmware)
constant C_MENU_REMEMBER_X        : natural :=   5;   -- menu: "Remember Drive X"  (firmware)
constant C_MENU_ROM               : natural :=  10;   -- menu: "ROM: %s"  (firmware)
constant C_MENU_PADDLE            : natural :=  11;   -- menu: "Paddle: %s"
constant C_MENU_WHITE_BALL        : natural :=  12;   -- menu: "White ball"
constant C_MENU_NEW_GAME          : natural :=  13;   -- menu: "New game"

constant C_MENU_HDMI_SUBMENU      : natural :=  15;   -- menu: "HDMI: %s"  (firmware)
constant C_MENU_HDMI_60HZ         : natural :=  19;   -- menu: "60 Hz"
constant C_MENU_HDMI_16_9_50      : natural :=  21;   -- menu: "720p 50 Hz 16:9"
constant C_MENU_HDMI_4_3_50       : natural :=  22;   -- menu: "576p 50 Hz 4:3"
constant C_MENU_HDMI_5_4_50       : natural :=  23;   -- menu: "576p 50 Hz 5:4"
constant C_MENU_HDMI_16_9_60      : natural :=  24;   -- menu: "720p 60 Hz 16:9"
constant C_MENU_HDMI_16_9_5994    : natural :=  25;   -- menu: "720p 59.94 Hz 16:9"
constant C_MENU_HDMI_4_3_5994     : natural :=  26;   -- menu: "480p 59.94 Hz 4:3"
constant C_MENU_HDMI_5_4_5994     : natural :=  27;   -- menu: "480p 59.94 Hz 5:4"
constant C_MENU_SVGA_800_60       : natural :=  28;   -- menu: "800x600 60 Hz 4:3"
constant C_MENU_SYNC_FLICKER_FREE : natural :=  31;   -- menu: "Sync: Flicker-free"
constant C_MENU_SYNC_RAW          : natural :=  32;   -- menu: "Sync: Raw"

constant C_MENU_FLT_NONE          : natural :=  37;   -- menu: "No Filter"  (firmware)
constant C_MENU_FLT_SHARP         : natural :=  38;   -- menu: "Sharp Bilinear"  (firmware)
constant C_MENU_FLT_BICUBIC       : natural :=  39;   -- menu: "Bicubic"  (firmware)
constant C_MENU_FLT_SMOOTH        : natural :=  40;   -- menu: "Smooth"  (firmware)
constant C_MENU_FLT_LANCZOS       : natural :=  41;   -- menu: "Lanczos"  (firmware)
constant C_MENU_FLT_SCANLINES     : natural :=  42;   -- menu: "Scanlines"  (firmware)
constant C_MENU_FLT_SVIDEO        : natural :=  43;   -- menu: "CRT (S-Video)"  (firmware)
constant C_MENU_FLT_COMPOSITE     : natural :=  44;   -- menu: "CRT (Composite)"  (firmware)

constant C_MENU_HDMI_ZOOM         : natural :=  47;   -- menu: "Zoom-in"
constant C_MENU_ZOOM_100          : natural :=  48;   -- menu: "Size: 100%"
constant C_MENU_ZOOM_90           : natural :=  49;   -- menu: "Size: 90%"
constant C_MENU_ZOOM_80           : natural :=  50;   -- menu: "Size: 80%"

constant C_MENU_VGA_STD           : natural :=  56;   -- menu: "Standard"
constant C_MENU_VGA_15KHZHSVS     : natural :=  60;   -- menu: "15 kHz with HS/VS"
constant C_MENU_VGA_15KHZCS       : natural :=  61;   -- menu: "15 kHz with CSYNC"

constant C_MENU_VOLUME_SUBMENU    : natural :=  64;   -- menu: "Volume: %s"  (firmware)
constant C_MENU_VOLUME_100        : natural :=  67;   -- menu: "Volume: %s" > "100%"  (firmware)
constant C_MENU_VOLUME_0          : natural :=  87;   -- menu: "Volume: %s" > "0%"  (firmware)

constant C_MENU_IMPROVE_AUDIO     : natural :=  95;   -- menu: "Audio improvements"
constant C_MENU_DVI               : natural :=  96;   -- menu: "DVI (no sound)"

-- Lines that go to the hardware as they are, one bit per line. The first line is the lowest bit of the port, so these
-- ranges count down.
subtype  C_MENU_UNMOUNT           is natural range   8 downto 6;      -- menu: "Unmount Z on reset" .. "Unmount X on reset"
subtype  C_MENU_VOLUME            is natural range  87 downto 67;     -- menu: "Volume: %s" > "0%" .. "100%"
subtype  C_MENU_STEREO            is natural range  92 downto 89;     -- menu: "Mono" .. "Full Stereo"
subtype  C_MENU_OSM_SCALING       is natural range 108 downto 100;    -- menu: "OSM: %s" > "50%" .. "100%"

-- Which line of a group is selected?
--
-- The firmware writes the bits of the menu one after the other. When the user goes from one line to another, there
-- are some microseconds in which no line or two lines are selected. A decoder like "x when bit 1, else y when bit 2,
-- else z" shows a third value in this time, and some settings do not forgive that: with a wrong video mode the clock
-- generator of HDMI is programmed twice, and a wrong volume is a loud click. So every choice of the menu has a
-- register that keeps its value until exactly one line is selected. This function calculates the next value: the
-- position of the selected line in the list, starting with 0.
type menu_lines_t is array (natural range <>) of natural;

pure function selected_line(
   control : std_logic_vector;      -- the bits of the menu, one per line
   lines   : menu_lines_t;          -- the lines of the group
   current : natural                -- the value of the register
) return natural is
   variable result : natural range 0 to lines'length := 0;
   variable count  : natural range 0 to lines'length := 0;
begin
   for i in lines'range loop
      if control(lines(i)) = '1' then
         result := i;
         count  := count + 1;
      end if;
   end loop;
   if count = 1 then
      return result;
   end if;
   return current;
end function selected_line;

-- The lines of the menu that select an HDMI mode, and the mode of each of them (video_modes_pkg.vhd). There are two lists,
-- and the user sees the one that fits to "50 Hz" or "60 Hz". Each list remembers its own choice: the lines of the other
-- list are hidden, but one of them is still selected. So the core has to look at "60 Hz", too.
-- HDMI 640x480 is not in the menu: the scaler only makes pictures larger, so of the 720 pixels per line of the demo
-- core the last 95 would be missing. The test M2M/vhdl/tests/hdmi/test_flicker_free.py checks which modes are complete.
--
-- @PORT-TODO: Choose the HDMI modes of your core. The first one of each list has to be the default of config.vhd. In
-- p_menu_qnice, "Sync" works only with the list for 50 Hz, because the demo core makes 50 pictures per second: a machine
-- with 60 needs the list for 60 Hz there.
type hdmi_modes_t is array (natural range <>) of video_mode_type;
constant C_HDMI_50_LINES : menu_lines_t := (C_MENU_HDMI_16_9_50, C_MENU_HDMI_4_3_50, C_MENU_HDMI_5_4_50);
constant C_HDMI_50_MODES : hdmi_modes_t(C_HDMI_50_LINES'range) := (
   C_VIDEO_HDMI_16_9_50, C_VIDEO_HDMI_4_3_50, C_VIDEO_HDMI_5_4_50);
constant C_HDMI_60_LINES : menu_lines_t := (
   C_MENU_HDMI_16_9_60, C_MENU_HDMI_16_9_5994, C_MENU_HDMI_4_3_5994, C_MENU_HDMI_5_4_5994, C_MENU_SVGA_800_60);
constant C_HDMI_60_MODES : hdmi_modes_t(C_HDMI_60_LINES'range) := (
   C_VIDEO_HDMI_16_9_60, C_VIDEO_HDMI_16_9_5994, C_VIDEO_HDMI_720_5994, C_VIDEO_HDMI_5_4_5994, C_VIDEO_SVGA_800_60);

-- The size of the picture while "Zoom-in" is on: the position in this list is the number of a size in HDMI_VIEW (globals.vhd)
constant C_ZOOM_LINES   : menu_lines_t := (C_MENU_ZOOM_100, C_MENU_ZOOM_90, C_MENU_ZOOM_80);

-- Which of these sizes has enough pixels in which HDMI mode? The scaler only makes pictures larger. If the picture on HDMI
-- has fewer columns or rows than the window of "Zoom-in" (HDMI_ZOOM_WINDOWS in globals.vhd), HDMI shows the left part of the
-- window and drops the rest. The window of the demo core has 720 columns, and so have all pictures in 576p and 480p: there,
-- only 100% is possible. The table is calculated from the numbers in globals.vhd, so it follows them. It looks at the first
-- window of HDMI_ZOOM_WINDOWS, because qnice_zoom_window_o below never selects the second one.
type zoom_fits_t is array (C_VIDEO_MODES'range) of std_logic_vector(C_ZOOM_LINES'range);

pure function make_zoom_fits return zoom_fits_t is
   variable rect   : hdmi_output_rect_t;
   variable result : zoom_fits_t := (others => (others => '0'));
begin
   for mode in C_VIDEO_MODES'range loop
      for size in C_ZOOM_LINES'range loop
         rect := make_hdmi_output_rect(C_VIDEO_MODES(mode).MODE, HDMI_VIEW.CROPPED, HDMI_VIEW.CROPPED_SIZES(size));
         if rect.H_MAX - rect.H_MIN + 1 >= HDMI_ZOOM_WINDOWS(0).WIDTH and
            rect.V_MAX - rect.V_MIN + 1 >= HDMI_ZOOM_WINDOWS(0).HEIGHT then
            result(mode)(size) := '1';
         end if;
      end loop;
   end loop;
   return result;
end function make_zoom_fits;

constant C_ZOOM_FITS : zoom_fits_t := make_zoom_fits;

-- The lines of the menu that select the mode of the VGA output:
--    "Standard"            31 kHz for a PC monitor: the scandoubler sends each line of the core twice in half of the time
--    "15 kHz with HS/VS"   the lines as the core makes them, HSync on pin 13 and VSync on pin 14 of the VGA connector
--    "15 kHz with CSYNC"   the same with a composite sync on pin 13 and a high level on pin 14, for a cable to SCART
-- main.vhd needs to know about the 15 kHz as well: they change the distance between two pulses of video_ce_ovl_o.
constant C_VGA_LINES : menu_lines_t := (C_MENU_VGA_STD, C_MENU_VGA_15KHZHSVS, C_MENU_VGA_15KHZCS);
type vga_mode_t is record
   SCANDOUBLER : std_logic;
   RETRO15KHZ  : std_logic;
   CSYNC       : std_logic;
end record vga_mode_t;
type vga_modes_t is array (natural range <>) of vga_mode_t;
constant C_VGA_MODES : vga_modes_t(C_VGA_LINES'range) := (
   (SCANDOUBLER => '1', RETRO15KHZ => '0', CSYNC => '0'),
   (SCANDOUBLER => '0', RETRO15KHZ => '1', CSYNC => '0'),
   (SCANDOUBLER => '0', RETRO15KHZ => '1', CSYNC => '1'));

---------------------------------------------------------------------------------------------
-- qnice_clk
---------------------------------------------------------------------------------------------

-- The selected lines, as positions in the lists above. They start with the lines that config.vhd selects by default.
signal qnice_hdmi_50_line     : natural range C_HDMI_50_LINES'range := 0;
signal qnice_hdmi_60_line     : natural range C_HDMI_60_LINES'range := 0;
signal qnice_zoom_line        : natural range C_ZOOM_LINES'range := 0;
signal qnice_vga_line         : natural range C_VGA_LINES'range  := 0;

signal qnice_video_mode       : video_mode_type := C_HDMI_50_MODES(0);
signal qnice_flicker_free     : std_logic := '0';
signal qnice_view_size        : natural range C_ZOOM_LINES'range := 0;    -- number of a size in HDMI_VIEW

---------------------------------------------------------------------------------------------
-- main_clk (MiSTer core's clock)
---------------------------------------------------------------------------------------------

signal main_vga_line          : natural range C_VGA_LINES'range  := 0;
signal main_new_game_d        : std_logic := '0';
signal main_new_game          : std_logic := '0';        -- one clock cycle for each "New game"

---------------------------------------------------------------------------------------------
-- hr_clk (HyperRAM)
---------------------------------------------------------------------------------------------

signal hr_flicker_free        : std_logic;
signal hr_core_speed          : std_logic := '0';        -- 0 = original clock, 1 = the faster one, see clk.vhd

---------------------------------------------------------------------------------------------
-- Demo core: the signals of i_demo_rom, i_demo_paddle and i_vdrives, which go away with these instances
---------------------------------------------------------------------------------------------

-- QNICE clock domain
signal qnice_demo_vd_data_o   : std_logic_vector(15 downto 0);
signal qnice_demo_vd_ce       : std_logic;
signal qnice_demo_vd_we       : std_logic;
signal qnice_demo_rom_data_o  : std_logic_vector(15 downto 0);
signal qnice_demo_rom_ce      : std_logic;
signal qnice_demo_rom_we      : std_logic;
signal qnice_demo_rom_wait_o  : std_logic;
signal qnice_demo_rom_loaded  : std_logic;
signal qnice_demo_paddle_we   : std_logic;
signal qnice_demo_paddle_data : std_logic_vector(7 downto 0);

-- Core clock domain
signal main_demo_rom_loaded   : std_logic;
signal main_demo_rom_addr     : std_logic_vector(7 downto 0);
signal main_demo_rom_data     : std_logic_vector(7 downto 0);
signal main_demo_paddle_addr  : std_logic_vector(6 downto 0);
signal main_demo_paddle_data  : std_logic_vector(7 downto 0);
-- One bit per virtual drive, '1' while it holds unsaved data
signal main_demo_cache_dirty  : std_logic_vector(C_VDNUM - 1 downto 0);

begin

   hr_core_write_o      <= '0';
   hr_core_read_o       <= '0';
   hr_core_address_o    <= (others => '0');
   hr_core_writedata_o  <= (others => '0');
   hr_core_byteenable_o <= (others => '0');
   hr_core_burstcount_o <= (others => '0');

   -- The HDMI scaler keeps the picture of the core in a frame buffer of VGA_DX * VGA_DY * 3 bytes, rounded
   -- up to a power of two (RAMSIZE in digital_pipeline.vhd). So a slightly bigger picture can double it.
   -- On R3 it is at the start of the HyperRAM, and beyond C_HMAP_DEMO the scaler would overwrite the data
   -- of the core. Name the first region of your core here if you rename it. On the other boards the scaler
   -- has the SDRAM for itself. Its addresses reach 8 MB.
   assert G_BOARD /= "MEGA65_R3" or 2 ** f_log2(VGA_DX * VGA_DY * 3) <= to_integer(unsigned(C_HMAP_DEMO)) * 8192
      report "The frame buffer of the HDMI scaler reaches into the HyperRAM of the core: raise C_HMAP_DEMO in globals.vhd"
      severity failure;
   assert 2 ** f_log2(VGA_DX * VGA_DY * 3) <= 8 * 1024 * 1024
      report "The frame buffer of the HDMI scaler is bigger than 8 MB: VGA_DX and VGA_DY in globals.vhd are too big"
      severity failure;

   -- Tristate all expansion port drivers that we can directly control
   -- A core that uses the port drives these three signals itself, for example for a module that takes over the bus
   cart_ctrl_oe_o       <= '0';
   cart_addr_oe_o       <= '0';
   cart_data_oe_o       <= '0';

   -- Due to a bug in the R5/R6 boards, the cartridge port needs to be enabled for joystick port 2 to work 
   cart_en_o            <= '1';

   cart_reset_oe_o      <= '0';
   cart_game_oe_o       <= '0';
   cart_exrom_oe_o      <= '0';
   cart_nmi_oe_o        <= '0';
   cart_irq_oe_o        <= '0';
   cart_roml_oe_o       <= '0';
   cart_romh_oe_o       <= '0';

   -- Default values for all signals
   cart_phi2_o          <= '0';
   cart_reset_o         <= '1';
   cart_dotclock_o      <= '0';
   cart_game_o          <= '1';
   cart_exrom_o         <= '1';
   cart_nmi_o           <= '1';
   cart_irq_o           <= '1';
   cart_roml_o          <= '0';
   cart_romh_o          <= '0';
   cart_ba_o            <= '0';
   cart_rw_o            <= '0';
   cart_io1_o           <= '0';
   cart_io2_o           <= '0';
   cart_a_o             <= (others => '0');
   cart_d_o             <= (others => '0');

   -- The CBM-488/IEC serial port is not used. An output without a driver may become '0' in synthesis,
   -- and then the reset line would hold all drives at the port in reset.
   iec_reset_n_o        <= '1';
   iec_atn_n_o          <= '1';
   iec_clk_en_o         <= '0';
   iec_clk_n_o          <= '1';
   iec_data_en_o        <= '0';
   iec_data_n_o         <= '1';
   iec_srq_en_o         <= '0';
   iec_srq_n_o          <= '1';

   -- The demo core does not use the internal floppy drive. Never delete these lines without a
   -- replacement: the signals are low active, and synthesis may tie an output without a driver to '0'.
   -- Then the drive is selected with motor and write gate on, and it can erase the disk inside of it.
   f_motora_o           <= '1';
   f_selecta_o          <= '1';
   f_side1_o            <= '1';
   f_stepdir_o          <= '1';
   f_step_o             <= '1';
   f_density_o          <= '1';
   f_wdata_o            <= '1';
   f_wgate_o            <= '1';

   -- The demo core does not pull the lines of the joystick ports low
   main_joy_1_up_n_o    <= '1';
   main_joy_1_down_n_o  <= '1';
   main_joy_1_left_n_o  <= '1';
   main_joy_1_right_n_o <= '1';
   main_joy_1_fire_n_o  <= '1';
   main_joy_2_up_n_o    <= '1';
   main_joy_2_down_n_o  <= '1';
   main_joy_2_left_n_o  <= '1';
   main_joy_2_right_n_o <= '1';
   main_joy_2_fire_n_o  <= '1';

   -- No Amiga mouse in the joystick ports
   main_mouse_amiga_o   <= "00";
   main_mouse_rclick_o  <= "00";


   -- MMCME2_ADV clock generators:
   --   demo core:            54 MHz, and the faster twin for "flicker-free"
   clk_gen : entity work.clk
      port map (
         sys_clk_i         => clk_i,           -- expects 100 MHz
         core_speed_i      => hr_core_speed,
         main_clk_o        => main_clk,        -- CORE's 54 MHz clock
         main_rst_o        => main_rst         -- CORE's reset, synchronized
      ); -- clk_gen

   main_clk_o  <= main_clk;
   main_rst_o  <= main_rst;
   video_clk_o <= main_clk;
   video_rst_o <= main_rst;
   video_fl_o  <= '0';              -- the demo core sends a progressive picture

   ---------------------------------------------------------------------------------------------
   -- main_clk (MiSTer core's clock)
   ---------------------------------------------------------------------------------------------

   -- MEGA65's power led: By default, it is on and glows green when the MEGA65 is powered on.
   -- We switch it to blue when a long reset is detected and as long as the user keeps pressing the preset button
   main_power_led_o     <= '1';
   main_power_led_col_o <= x"0000FF" when main_reset_m2m_i else x"00FF00";

   -- The Help key opens and closes the menu
   osm_key_a_o          <= 67;
   osm_key_b_o          <= 67;
   osm_combo_o          <= '0';

   p_menu_main : process (main_clk)
   begin
      if rising_edge(main_clk) then
         main_vga_line <= selected_line(main_osm_control_i, C_VGA_LINES, main_vga_line);

         -- A line that starts something (OPTM_G_ACTION) is '1' for about a millisecond: the rising edge counts
         main_new_game_d <= main_osm_control_i(C_MENU_NEW_GAME);
         main_new_game   <= main_osm_control_i(C_MENU_NEW_GAME) and not main_new_game_d;
      end if;
   end process p_menu_main;

   -- main.vhd contains the actual MiSTer core
   i_main : entity work.main
      generic map (
         G_VDNUM              => C_VDNUM
      )
      port map (
         clk_main_i           => main_clk,
         reset_soft_i         => main_reset_core_i,
         reset_hard_i         => main_reset_m2m_i,
         pause_i              => main_pause_core_i,

         clk_main_speed_i     => CORE_CLK_SPEED,

         video_retro15khz_i   => C_VGA_MODES(main_vga_line).RETRO15KHZ,

         new_game_i           => main_new_game,
         ball_white_i         => main_osm_control_i(C_MENU_WHITE_BALL),
         ball_rom_on_i        => main_demo_rom_loaded,
         ball_rom_addr_o      => main_demo_rom_addr,
         ball_rom_data_i      => main_demo_rom_data,
         paddle_rom_on_i      => main_osm_control_i(C_MENU_PADDLE),        -- the bit of a load line is '1' while it has a file
         paddle_rom_addr_o    => main_demo_paddle_addr,
         paddle_rom_data_i    => main_demo_paddle_data,

         -- Video output: 720 x 288 pixels, 49.92 pictures per second. The pixel clock is 13.5 MHz, but everything
         -- is synchronous to main_clk (54 MHz), and video_ce_o marks the pixels.
         video_ce_o           => video_ce_o,
         video_ce_ovl_o       => video_ce_ovl_o,
         video_red_o          => video_red_o,
         video_green_o        => video_green_o,
         video_blue_o         => video_blue_o,
         video_vs_o           => video_vs_o,
         video_hs_o           => video_hs_o,
         video_hblank_o       => video_hblank_o,
         video_vblank_o       => video_vblank_o,

         -- audio output (pcm format, signed values)
         audio_left_o         => main_core_audio_left,
         audio_right_o        => main_core_audio_right,

         -- M2M Keyboard interface
         kb_key_num_i         => main_kb_key_num_i,
         kb_key_pressed_n_i   => main_kb_key_pressed_n_i,

         -- MEGA65 joysticks and paddles/mouse/potentiometers
         joy_1_up_n_i         => main_joy_1_up_n_i ,
         joy_1_down_n_i       => main_joy_1_down_n_i,
         joy_1_left_n_i       => main_joy_1_left_n_i,
         joy_1_right_n_i      => main_joy_1_right_n_i,
         joy_1_fire_n_i       => main_joy_1_fire_n_i,

         joy_2_up_n_i         => main_joy_2_up_n_i,
         joy_2_down_n_i       => main_joy_2_down_n_i,
         joy_2_left_n_i       => main_joy_2_left_n_i,
         joy_2_right_n_i      => main_joy_2_right_n_i,
         joy_2_fire_n_i       => main_joy_2_fire_n_i,

         pot1_x_i             => main_pot1_x_i,
         pot1_y_i             => main_pot1_y_i,
         pot2_x_i             => main_pot2_x_i,
         pot2_y_i             => main_pot2_y_i
      ); -- i_main

   -- Volume and Stereo Mix. The entity has the register for the time between two lines, see selected_line.
   i_audio_volume : entity work.audio_volume
      port map (
         clk_i                => main_clk,
         volume_menu_i        => main_osm_control_i(C_MENU_VOLUME),
         stereo_menu_i        => main_osm_control_i(C_MENU_STEREO),
         audio_left_i         => main_core_audio_left,
         audio_right_i        => main_core_audio_right,
         audio_left_o         => main_audio_left_o,
         audio_right_o        => main_audio_right_o
      ); -- i_audio_volume

   ---------------------------------------------------------------------------------------------
   -- Audio and video settings (QNICE clock domain)
   ---------------------------------------------------------------------------------------------

   p_menu_qnice : process (qnice_clk_i)
   begin
      if rising_edge(qnice_clk_i) then
         qnice_hdmi_50_line <= selected_line(qnice_osm_control_i, C_HDMI_50_LINES, qnice_hdmi_50_line);
         qnice_hdmi_60_line <= selected_line(qnice_osm_control_i, C_HDMI_60_LINES, qnice_hdmi_60_line);
         qnice_zoom_line    <= selected_line(qnice_osm_control_i, C_ZOOM_LINES,    qnice_zoom_line);
         qnice_vga_line     <= selected_line(qnice_osm_control_i, C_VGA_LINES,     qnice_vga_line);

         -- How the core and HDMI get the same number of pictures per second:
         --    "Sync: Off"            not at all: a tear line runs through the picture
         --    "Sync: Flicker-free"   the core gets a bit faster, see p_core_speed
         --    "Sync: Raw"            HDMI gets the frame rate of the core, see M2M/vhdl/av_pipeline/hdmi_genlock.vhd
         --
         -- The last two need an HDMI mode with 50 pictures per second. The two clocks of the core are made for this
         -- number: in a mode with 60 Hz the measurement of the framework jumps between too fast and too slow. And a raw
         -- mode with 60 Hz cannot follow a core with 50 Hz: a display may lose the signal. The menu hides the lines while
         -- "60 Hz" is selected, but they keep their bits. So "60 Hz" comes first here.
         --
         -- These lines need no register: each one is asked alone, so a change in the menu never shows a third value. At
         -- the start there can be one: the saved settings come bit by bit, from the first line to the last. With 480p,
         -- "60 Hz" comes before the line of the mode, and for a moment the mode is 720p with 60 Hz. This does no harm: the
         -- clock generator looks at the mode again after each programming.
         if qnice_osm_control_i(C_MENU_HDMI_60HZ) = '1' then
            qnice_video_mode   <= C_HDMI_60_MODES(qnice_hdmi_60_line);
            qnice_flicker_free <= '0';
         elsif qnice_osm_control_i(C_MENU_SYNC_RAW) = '1' then
            qnice_video_mode   <= video_mode_raw(C_HDMI_50_MODES(qnice_hdmi_50_line));
            qnice_flicker_free <= '0';
         else
            qnice_video_mode   <= C_HDMI_50_MODES(qnice_hdmi_50_line);
            qnice_flicker_free <= qnice_osm_control_i(C_MENU_SYNC_FLICKER_FREE);
         end if;

         -- A size that would cut off a part of the picture in this mode has no effect
         if C_ZOOM_FITS(video_mode_to_index(qnice_video_mode))(qnice_zoom_line) = '1' then
            qnice_view_size <= qnice_zoom_line;
         else
            qnice_view_size <= 0;
         end if;
      end if;
   end process p_menu_qnice;

   -- "4:3" and "5:4" in the name of an HDMI mode are the shape of the display that it is made for, see display_shape_t
   -- in video_modes_pkg.vhd.
   qnice_video_mode_o         <= qnice_video_mode;

   qnice_scandoubler_o        <= C_VGA_MODES(qnice_vga_line).SCANDOUBLER;
   qnice_retro15kHz_o         <= C_VGA_MODES(qnice_vga_line).RETRO15KHZ;
   qnice_csync_o              <= C_VGA_MODES(qnice_vga_line).CSYNC;

   -- Use On-Screen-Menu selections to configure several audio and video settings
   -- Video and audio mode control
   qnice_dvi_o                <= qnice_osm_control_i(C_MENU_DVI);             -- 0=HDMI (with sound), 1=DVI (no sound)
   qnice_audio_mute_o         <= '0';                                         -- audio is not muted
   qnice_audio_filter_o       <= qnice_osm_control_i(C_MENU_IMPROVE_AUDIO);   -- 0 = raw audio, 1 = use filters from globals.vhd
   qnice_zoom_crop_o          <= qnice_osm_control_i(C_MENU_HDMI_ZOOM);       -- 0 = no zoom/crop
   qnice_hdmi_view_size_o     <= std_logic_vector(to_unsigned(qnice_view_size, 2));    -- size of the picture with zoom, see HDMI_VIEW
   qnice_zoom_window_o        <= '0';                                         -- use the first window of HDMI_ZOOM_WINDOWS

   -- Size of the On-Screen-Menu: the lowest bit that is '1' selects it, from bit 0 = 100% in steps of one pixel per
   -- character (94%, 88%, 81%, 75%, 69%, 63%, 56%) to bit 8 = 50%. This choice needs no register: while no bit is
   -- '1' the framework keeps the last size, and while two bits are '1' it shows the old or the new size.
   qnice_osm_cfg_scaling_o    <= qnice_osm_control_i(C_MENU_OSM_SCALING);

   -- Position and overscan of the analog VGA picture: works only if VGA_ADJUST in globals.vhd is true.
   -- For example qnice_vga_adjust_o.POS_X <= 8 moves the picture 16 clocks of video_clk_o to the right.
   qnice_vga_adjust_o         <= C_VGA_ADJUST_OFF;

   -- The filter of the HDMI scaler. The firmware selects it, because it also has to load the tables of the filter
   -- (HDMI_FILTERS in m2m-rom.asm). For this ASCAL_USAGE in config.vhd is 1, and these two outputs have no effect.
   qnice_ascal_mode_o         <= "00";
   qnice_ascal_polyphase_o    <= '0';

   -- ascal triple-buffering
   -- M2M only supports OFF, so do not touch it
   -- (The scaler would need three frame buffers. The check at the beginning of the architecture counts one.)
   qnice_ascal_triplebuf_o    <= '0';

   -- Flip joystick ports (i.e. the joystick in port 2 is used as joystick 1 and vice versa)
   qnice_flip_joyports_o      <= '0';

   -- Commodore paddles in both ports
   qnice_paddle_atari_o       <= "00";

   ---------------------------------------------------------------------------------------------
   -- Flicker-free (HyperRAM clock domain)
   ---------------------------------------------------------------------------------------------

   -- HDMI shows exactly 50 pictures per second and the demo core 49.92, so they drift apart, and every 12 seconds
   -- there is a tear line. The framework measures how far the core is in front of HDMI. When the distance gets too
   -- small, the core gets its faster clock, until the distance is too large: on average it runs as fast as HDMI. The
   -- whole machine becomes 0.16 percent faster.
   --
   -- @PORT-TODO: Here the faster clock is the second one. In a core whose original clock is too fast for HDMI,
   -- "too slow" (hr_low_i) selects the original clock and "too fast" (hr_high_i) the other one.
   --
   -- The timing analysis has to know the register hr_core_speed: see CORE.xdc. If you rename it, rename it there, too.
   p_core_speed : process (hr_clk_i)
   begin
      if rising_edge(hr_clk_i) then
         if hr_low_i = '1' then
            hr_core_speed <= '1';
         end if;
         if hr_high_i = '1' then
            hr_core_speed <= '0';
         end if;
         if hr_flicker_free = '0' then
            hr_core_speed <= '0';
         end if;
      end if;
   end process p_core_speed;

   i_cdc_flicker_free : entity work.cdc_stable
      generic map (
         G_DATA_SIZE   => 1
      )
      port map (
         src_clk_i     => qnice_clk_i,
         src_data_i(0) => qnice_flicker_free,
         dst_clk_i     => hr_clk_i,
         dst_data_o(0) => hr_flicker_free
      ); -- i_cdc_flicker_free

   ---------------------------------------------------------------------------------------------
   -- Core specific device handling (QNICE clock domain)
   ---------------------------------------------------------------------------------------------

   core_specific_devices : process(all)
   begin
      -- make sure that this is x"EEEE" by default and avoid a register here by having this default value
      qnice_dev_data_o     <= x"EEEE";
      qnice_dev_wait_o     <= '0';

      -- Demo core: these five lines go away with i_vdrives, i_demo_rom and i_demo_paddle
      qnice_demo_vd_ce     <= '0';
      qnice_demo_vd_we     <= '0';
      qnice_demo_rom_ce    <= '0';
      qnice_demo_rom_we    <= '0';
      qnice_demo_paddle_we <= '0';

      case qnice_dev_id_i is

         -- Demo core: these three devices go away with i_vdrives, i_demo_rom and i_demo_paddle
         when C_DEV_DEMO_VD =>
            qnice_demo_vd_ce     <= qnice_dev_ce_i;
            qnice_demo_vd_we     <= qnice_dev_we_i;
            qnice_dev_data_o     <= qnice_demo_vd_data_o;

         when C_DEV_DEMO_ROM =>
            qnice_demo_rom_ce    <= qnice_dev_ce_i;
            qnice_demo_rom_we    <= qnice_dev_we_i;
            qnice_dev_data_o     <= qnice_demo_rom_data_o;
            qnice_dev_wait_o     <= qnice_demo_rom_wait_o;

         when C_DEV_DEMO_PADDLE =>
            qnice_demo_paddle_we <= qnice_dev_ce_i and qnice_dev_we_i;
            qnice_dev_data_o     <= x"00" & qnice_demo_paddle_data;

         -- The RAMs, ROMs (e.g. for cartridges) and other devices of your core go here
         -- Device numbers need to be >= 0x0100

         when others => null;
      end case;
   end process core_specific_devices;

   ---------------------------------------------------------------------------------------------
   -- Dual Clocks
   ---------------------------------------------------------------------------------------------

   -- Put your dual-clock devices such as RAMs and ROMs here
   --
   -- Use the M2M framework's official RAM/ROM: dualport_2clk_ram
   -- and make sure that the you configure the port that works with QNICE as a falling edge
   -- by setting FALLING_A or FALLING_B (depending on which port you use) to true.

   -- @PORT-TODO: Put the memories of your core in the place of the two of the demo core: i_demo_rom with
   -- i_cdc_demo_rom_loaded, and i_demo_paddle. The signals with demo_rom and demo_paddle in their names and the devices
   -- C_DEV_DEMO_ROM and C_DEV_DEMO_PADDLE in core_specific_devices go away with them.
   --
   -- Demo core: the picture of the ball. The RAM is inside of it.
   i_demo_rom : entity work.demo_rom
      port map (
         qnice_clk_i       => qnice_clk_i,
         qnice_rst_i       => qnice_rst_i,
         qnice_addr_i      => qnice_dev_addr_i,
         qnice_data_i      => qnice_dev_data_i,
         qnice_ce_i        => qnice_demo_rom_ce,
         qnice_we_i        => qnice_demo_rom_we,
         qnice_data_o      => qnice_demo_rom_data_o,
         qnice_wait_o      => qnice_demo_rom_wait_o,
         qnice_loaded_o    => qnice_demo_rom_loaded,

         main_clk_i        => main_clk,
         main_addr_i       => main_demo_rom_addr,
         main_data_o       => main_demo_rom_data
      ); -- i_demo_rom

   i_cdc_demo_rom_loaded : entity work.cdc_stable
      generic map (
         G_DATA_SIZE    => 1,
         G_REGISTER_SRC => true            -- the signal comes out of logic, and a crossing needs a register
      )
      port map (
         src_clk_i      => qnice_clk_i,
         src_data_i(0)  => qnice_demo_rom_loaded,
         dst_clk_i      => main_clk,
         dst_data_o(0)  => main_demo_rom_loaded
      ); -- i_cdc_demo_rom_loaded

   -- Demo core: the colors of the paddle. This is all that a ROM of the type C_CRTROMTYPE_PLAIN needs: the Shell copies
   -- the file into the RAM. The RAM cannot refuse a file, so PREP_LOAD_IMAGE (m2m-rom.asm) looks at its size before.
   -- When the user loads a second file, the bit of the menu line stays '1' while it is copied, and the core reads a mixture
   -- of both files. In the colors of a paddle nobody sees it. A machine that runs a program out of such a RAM has to be in
   -- reset during the copy: step 8 of doc/upgrading/feature-rom-without-csr.md.
   -- For FALLING_A and "block" see demo_rom.vhd.
   i_demo_paddle : entity work.dualport_2clk_ram
      generic map (
         ADDR_WIDTH        => 7,
         DATA_WIDTH        => 8,
         RAM_STYLE_SELECT  => "block",
         FALLING_A         => true
      )
      port map (
         clock_a           => qnice_clk_i,
         address_a         => qnice_dev_addr_i(6 downto 0),
         data_a            => qnice_dev_data_i(7 downto 0),
         wren_a            => qnice_demo_paddle_we,
         q_a               => qnice_demo_paddle_data,

         clock_b           => main_clk,
         address_b         => main_demo_paddle_addr,
         q_b               => main_demo_paddle_data
      ); -- i_demo_paddle

   ---------------------------------------------------------------------------------------
   -- Virtual drive handler
   --
   -- Only added for demo-purposes at this place, so that we can demonstrate the
   -- firmware's ability to browse files and folders. It is very likely, that the
   -- virtual drive handler needs to be placed somewhere else, for example inside
   -- main.vhd.
   --
   -- @PORT-TODO: Delete i_vdrives, its signals and the device C_DEV_DEMO_VD in core_specific_devices, and
   -- write '0' to main_prevent_reset_o. A core with drives adds them again later, at the right place.
   ---------------------------------------------------------------------------------------

   -- If your core has virtual drives:
   -- a) In case that this is handled in main.vhd, you need to add the appropriate ports to i_main
   -- b) You might want to change the drive led's color (just like the C64 core does) as long as
   --    the cache is dirty (i.e. as long as the write process is not finished, yet)
   main_drive_led_o     <= '0';
   main_drive_led_col_o <= x"00FF00";  -- 24-bit RGB value for the led

   -- No reset by the reset button while any drive holds unsaved data
   main_prevent_reset_o <= '0' when main_demo_cache_dirty = (main_demo_cache_dirty'range => '0') else '1';

   i_vdrives : entity work.vdrives
      generic map (
         VDNUM       => C_VDNUM
      )
      port map
      (
         clk_qnice_i       => qnice_clk_i,
         clk_core_i        => main_clk,
         reset_core_i      => main_reset_core_i,

         -- Core clock domain
         img_mounted_o     => open,
         img_readonly_o    => open,
         img_size_o        => open,
         img_type_o        => open,
         drive_mounted_o   => open,

         -- Optional persistent image-event token; each selected drive bit toggles
         -- once per mount, replacement, or unmount event.
         img_mounted_toggle_o => open,

         -- "Unmount X on reset": '0' = this drive keeps its image and its unsaved data during a soft reset. A hard
         -- reset always unmounts. A core that does not let the user decide writes (others => '1') here.
         unmount_on_reset_i   => main_osm_control_i(C_MENU_UNMOUNT),
         reset_hard_core_i    => main_reset_m2m_i,

         -- Cache output signals: The dirty flags can be used to enforce data consistency
         -- (main_prevent_reset_o does it for the reset button; a core may also ignore or delay other resets,
         -- and delay a drive unmount/mount, etc.)
         -- The flushing flags can be used to signal the fact that the caches are currently
         -- flushing to the user, for example using a special color/signal for example
         -- at the drive led
         cache_dirty_o     => main_demo_cache_dirty,
         cache_flushing_o  => open,

         -- QNICE clock domain
         sd_lba_i          => (others => (others => '0')),
         sd_blk_cnt_i      => (others => (others => '0')),
         sd_rd_i           => (others => '0'),
         sd_wr_i           => (others => '0'),
         sd_ack_o          => open,

         sd_buff_addr_o    => open,
         sd_buff_dout_o    => open,
         sd_buff_din_i     => (others => (others => '0')),
         sd_buff_wr_o      => open,

         -- QNICE interface (MMIO, 4k-segmented)
         -- qnice_addr is 28-bit because we have a 16-bit window selector and a 4k window: 65536*4096 = 268.435.456 = 2^28
         qnice_addr_i      => qnice_dev_addr_i,
         qnice_data_i      => qnice_dev_data_i,
         qnice_data_o      => qnice_demo_vd_data_o,
         qnice_ce_i        => qnice_demo_vd_ce,
         qnice_we_i        => qnice_demo_vd_we
      ); -- i_vdrives

end architecture synthesis;
