----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Configuration data for the Shell
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2023 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity config is
port (
   clk_i       : in std_logic;

   -- bits 27 .. 12:    select configuration data block; called "Selector" hereafter
   -- bits 11 downto 0: address the up to 4k the configuration data
   address_i   : in std_logic_vector(27 downto 0);

   -- config data
   data_o      : out std_logic_vector(15 downto 0)
);
end entity config;

architecture beh of config is

--------------------------------------------------------------------------------------------------------------------
-- String and character constants (specific for the Anikki-16x16 font)
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!!
constant CHR_LINE_1  : character := character'val(196);
constant CHR_LINE_5  : string := CHR_LINE_1 & CHR_LINE_1 & CHR_LINE_1 & CHR_LINE_1 & CHR_LINE_1;
constant CHR_LINE_10 : string := CHR_LINE_5 & CHR_LINE_5;
constant CHR_LINE_50 : string := CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10;

--------------------------------------------------------------------------------------------------------------------
-- Version of the core
--------------------------------------------------------------------------------------------------------------------

-- START YOUR CONFIGURATION BELOW THIS LINE

-- @PORT-TODO: Write the version of your core here, its name into CFG_FILE and CORENAME below, and its folder on the SD card
-- into DIR_START and CFG_FILE.
--
-- This is the only place that has the version: the texts for the user, the name of the config file (CFG_FILE) and the
-- name on the serial console (CORENAME) are built from it. make_release.py compares it with the version of the release.
-- It needs this constant on one line and with a plain text, not with an expression.
constant CORE_VERSION : string := "V1.0";

--------------------------------------------------------------------------------------------------------------------
-- Welcome and Help Screens (Selectors 0x1000 .. 0x1FFF)
--------------------------------------------------------------------------------------------------------------------

-- define the amount of WHS array elements: between 1 and 16
constant WHS_RECORDS   : natural := 2;

-- define the maximum amount of pages per WHS array element: between 1 and 256
-- (this is necessary because Vivado does not support unconstrained arrays in a record)
constant WHS_MAX_PAGES : natural := 3;

 -- !!! DO NOT TOUCH !!!
constant SEL_WHS           : std_logic_vector(15 downto 0) := x"1000";
type WHS_INDEX_TYPE is array (0 to WHS_MAX_PAGES - 1) of natural;
type WHS_RECORD_TYPE is record
   page_count  : natural;
   page_start  : WHS_INDEX_TYPE;
   page_length : WHS_INDEX_TYPE;
end record;
type WHS_RECORD_ARRAY_TYPE is array (0 to WHS_RECORDS - 1) of WHS_RECORD_TYPE;

-- START YOUR CONFIGURATION BELOW THIS LINE

-- Define all your screens as string constants. They will be synthesized as ROMs.
-- You can name these string constants as you want to, as long as you make them part of the WHS array (see below).
--
-- WHS array position 0 is defined as the "Welcome Screen" as controled by WELCOME_ACTIVE and WELCOME_AT_RESET.
-- If you are not using a Welcome Screen but only Help menu items, then you need to leave WHS array pos. 0 empty.
--
-- WHS array position 1 and onwards is for all the Option Menu items tagged as "Help": The first one in the
-- Options menu is WHS array pos. 1, the second one in the menu is WHS array pos. 2 and so on.
--
-- Maximum 16 WHS array positions: The selector's bits 11 downto 8 select the WHS array position; 0=Welcome Screen
-- That means a maximum of 15 menu items in the Options menu can be tagged as "Help"
-- The selector's bits 7 downto 0 are selecting the page within the WHS array, so maximum 256 pages per Welcome Screen or Help menu item
--
-- The first line of a page that contains "==" is its title. The Shell shows it in the color of the headlines.
--
-- Within a selector's address range, address 0 is the beginning of the string itself, while address 0xFFF of the 4k
-- window contains the amount of pages, so each zero-terminated string can be up to 4095 bytes = 4094 characters long.

-- @PORT-TODO: Write the welcome screen of your core, with its name and the credits. Keep the line "Press Space to continue.",
-- because the suite sim-boot looks for it.
constant SCR_WELCOME : string :=

   "Name of the Demo Core " & CORE_VERSION & "\n" &
   "MiSTer port done by Demo Author in 2022\n\n" &

   -- We are not insisting. But it would be nice if you gave us credit for MiSTer2MEGA65 by leaving these lines in
   "Powered by MiSTer2MEGA65 Version [WIP],\n" &
   "done by sy2002 and MJoergen in 2022\n" &

   "\n\nEdit config.vhd to modify welcome screen.\n\n" &
   "You can for example show the keyboard map.\n" &
   "Look at this example for the Demo core:\n\n\n" &

   "    Key                Demo core\n" &
   "    " & CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_1 & CHR_LINE_1 & "\n" &
   "    Left Cursor        Paddle left\n" &
   "    Right Cursor       Paddle right\n" &
   "    Space              Start game\n" &
   "    Help               Options menu\n\n\n" &

   "\n\n    Press Space to continue.\n\n\n";

-- @PORT-TODO: Write the help pages for the users of your core. HELP_2 and HELP_3 explain the settings for HDMI and VGA: keep
-- them, and correct what belongs to the demo core: the titles, the ball, the numbers (50 pictures per second, 0.2% and
-- 12 seconds) and what "Zoom-in" cuts off.
constant HELP_1 : string :=

   "\n Demo Core for MEGA65 ============= 1 of 3\n\n" &

   " Version " & CORE_VERSION & "\n" &
   " MiSTer port 2022 by YOU\n" &
   " Powered by MiSTer2MEGA65\n\n" &

   " Keep the ball in the air.\n\n" &

   " Cursor left, right    Move the paddle\n" &
   " Joystick in port 1    Move the paddle\n" &
   " Space or fire         Start the game\n\n" &

   " Help         Open and close the menu\n" &
   " F9           Mount an image in drive X\n" &
   " F10          Next image of the folder\n" &
   " F11          Zoom-in on or off\n" &
   " F13          Volume down\n" &
   " Shift + F13  Volume up\n\n" &

   " ROM loads a picture for the ball, Paddle\n" &
   " its colors. Space unloads them. White\n" &
   " ball only works without a picture.\n\n" &

   " Remember Drive X mounts the same image\n" &
   " again when the core starts. A reset of\n" &
   " the core empties the drives. Switch off\n" &
   " Unmount on reset to keep an image.\n\n" &

   " Cursor right: Next\n" &
   " Press Space to close the help screen.";

constant HELP_2 : string :=

   "\n Demo Core for MEGA65 ============= 2 of 3\n\n" &

   " HDMI: Which setting fits your display?\n\n" &

   " 50 Hz or 60 Hz\n" &
   "    The core makes 50 pictures per second.\n" &
   "    With 60 Hz the ball does not move\n" &
   "    smoothly, but most displays can do it.\n\n" &

   " Sync: Flicker-free\n" &
   "    The core runs 0.2% faster and fits to\n" &
   "    HDMI: a smooth picture.\n\n" &

   " Sync: Off\n" &
   "    The original speed. A line runs through\n" &
   "    the picture every 12 seconds.\n\n" &

   " Sync: Raw\n" &
   "    The original speed, and HDMI follows\n" &
   "    it. Not every display can do this.\n\n" &

   " Zoom-in\n" &
   "    Cuts off the upper part and fills a\n" &
   "    display of 16:9. On 4:3 it only cuts.\n" &
   "    Size makes it smaller, only with 720p.\n\n" &

   " DVI (no sound)\n" &
   "    For a display that needs DVI.\n\n" &

   " Cursor left: Back   Cursor right: Next\n" &
   " Press Space to close the help screen.";

constant HELP_3 : string :=

   "\n Demo Core for MEGA65 ============= 3 of 3\n\n" &

   " VGA: Which mode fits your display?\n\n" &

   " Standard\n" &
   "    31 kHz, for a PC monitor.\n\n" &

   " 15 kHz with HS/VS\n" &
   "    The original picture with two sync\n" &
   "    signals, for some old RGB monitors.\n\n" &

   " 15 kHz with CSYNC\n" &
   "    The same with one sync signal, for\n" &
   "    RGB monitors and TV sets with SCART.\n\n" &

   " WARNING: Never connect a tube display\n" &
   " for 15 kHz while the mode is Standard.\n" &
   " 31 kHz can damage it. First select the\n" &
   " mode on HDMI, then plug in the cable.\n" &
   " After each power-on VGA sends 31 kHz for\n" &
   " at least 2 seconds, whatever you saved,\n" &
   " until the settings are read from the SD\n" &
   " card. So switch on the tube display last\n" &
   " and never without the SD card.\n\n" &

   " If the VGA picture flickers, select\n" &
   " Sync: Off in the menu of HDMI.\n" &
   " With 15 kHz the letters of the menu are\n" &
   " complete at 100, 88, 75, 63 and 50%.\n\n" &

   " Cursor left: Back\n" &
   " Press Space to close the help screen.";

-- Concatenate all your Welcome and Help screens into one large string, so that during synthesis one large string ROM can be build.
constant WHS_DATA : string := SCR_WELCOME & HELP_1 & HELP_2 & HELP_3;

-- The WHS array needs the start address of each page. As a best practice: Just define some constants, that you can name for example
-- just like you named the string constants and then add _START. Use the 'length attribute of VHDL to add up all previous strings
-- so that the Synthesis tool can calculate the start addresses: Your first string starts at zero, your next one at the address which
-- is equal to the length of the first one, your next one at the address which is equal to the sum of the previous ones, and so on.
constant SCR_WELCOME_START : natural := 0;
constant HELP_1_START      : natural := SCR_WELCOME'length;
constant HELP_2_START      : natural := HELP_1_START + HELP_1'length;
constant HELP_3_START      : natural := HELP_2_START + HELP_2'length;

-- Fill the WHS array with page start addresses and the length of each page.
-- Make sure that array element 0 is always your Welcome page. If you don't use a welcome page, fill everything with zeros.
constant WHS : WHS_RECORD_ARRAY_TYPE := (
   --- Welcome Screen
   (page_count    => 1,
    page_start    => (SCR_WELCOME_START,  0, 0),
    page_length   => (SCR_WELCOME'length, 0, 0)),

   --- Help pages
   (page_count    => 3,
    page_start    => (HELP_1_START,  HELP_2_START,  HELP_3_START),
    page_length   => (HELP_1'length, HELP_2'length, HELP_3'length))
);

--------------------------------------------------------------------------------------------------------------------
-- Set start folder for file browser and specify config file for menu persistence (Selectors 0x0100 and 0x0101)
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!!
constant SEL_DIR_START     : std_logic_vector(15 downto 0) := x"0100";
constant SEL_CFG_FILE      : std_logic_vector(15 downto 0) := x"0101";

-- START YOUR CONFIGURATION BELOW THIS LINE

-- The name of the config file contains the version, because each byte of the file belongs to the line of the menu with the
-- same number: a core with a new menu must not read the file of an old one. shell_config.filename in CORE/release.toml has
-- the same name without the folder. make_release.py stops if the two differ.
constant DIR_START         : string := "/m2m";
constant CFG_FILE          : string := "/m2m/m2m-demo-" & CORE_VERSION & ".cfg";

--------------------------------------------------------------------------------------------------------------------
-- General configuration settings: Reset, Pause, OSD behavior, Ascal, etc. (Selector 0x0110)
--------------------------------------------------------------------------------------------------------------------

constant SEL_GENERAL       : std_logic_vector(15 downto 0) := x"0110";  -- !!! DO NOT TOUCH !!!

-- START YOUR CONFIGURATION BELOW THIS LINE

-- at a minimum, keep the reset line active for this amount of "QNICE loops" (see gencfg.asm).
-- "0" means: deactivate this feature
constant RESET_COUNTER     : natural := 100;

-- When does the core start after power-on and after a long press of the reset button?
-- true:  It stays in reset until the welcome screen is closed and the callback PREP_START (m2m-rom.asm) has returned.
-- false: It starts after RESET_COUNTER loops, so it already runs behind the welcome screen and during PREP_START.
constant RESET_KEEP        : boolean := true;

-- put the core in PAUSE state if any OSD opens
constant OPTM_PAUSE        : boolean := false;

-- show the welcome screen in general
constant WELCOME_ACTIVE    : boolean := true;

-- shall the welcome screen also be shown after the core is reset?
-- (only relevant if WELCOME_ACTIVE is true)
constant WELCOME_AT_RESET  : boolean := true;

-- keyboard and joystick connection during reset and OSD
-- What *_AT_RESET does depends on RESET_KEEP:
-- RESET_KEEP is false: The core already runs while the welcome screen is open and while PREP_START is at work.
--                      true: it sees the device from its start on; false: it does not see the device before all this is done.
-- RESET_KEEP is true:  *_AT_RESET has no effect. The device is always connected, so the core knows which keys and buttons
--                      the user holds when it leaves the reset.
constant KEYBOARD_AT_RESET : boolean := false;
constant JOY_1_AT_RESET    : boolean := false;
constant JOY_2_AT_RESET    : boolean := false;

constant KEYBOARD_AT_OSD   : boolean := false;
constant JOY_1_AT_OSD      : boolean := false;
constant JOY_2_AT_OSD      : boolean := false;

-- Avalon Scaler settings (see ascal.vhd, used for HDMI output only)
-- 0=set ascal mode (via QNICE's ascal_mode_o) to the value of the config.vhd constant ASCAL_MODE
-- 1=do nothing, leave ascal mode alone, custom QNICE assembly code can still change it via M2M$ASCAL_MODE
--               and QNICE's CSR will be set to not automatically sync ascal_mode_i
-- 2=keep ascal mode in sync with the QNICE input register ascal_mode_i:
--   use this if you want to control the ascal mode for example via the Options menu
--   where you would wire the output of certain options menu bits with ascal_mode_i
-- The menu of the HDMI filters (M2M/rom/filters.asm) needs the 1.
constant ASCAL_USAGE       : natural := 1;
constant ASCAL_MODE        : natural := 0;   -- see ascal.vhd for the meaning of this value

-- Save on-screen-display settings if the file specified by CFG_FILE exists and if it has
-- the length of OPTM_SIZE + OPTM_FLAGS + RMB_FILES x RMB_PATH_SIZE bytes. If the first byte of the
-- file has the value 0xFF then it is considered as "default", i.e. the menu items specified by
-- OPTM_G_STDSEL are selected.
-- If the file does not exists, then settings are not saved and OPTM_G_STDSEL always denotes the standard settings.
constant SAVE_SETTINGS     : boolean := true;

-- Delay in ms between the last write request to a virtual drive from the core and the start of the
-- cache flushing (i.e. writing to the SD card). Since every new write from the core invalidates the cache,
-- and therefore leads to a completely new writing of the cache (flushing), this constant prevents thrashing.
-- The default is 2 seconds (2000 ms). Should be reasonable for many systems, but if you have a very fast
-- or very slow system, you might need to change this constant.
--
-- Constraint: We have only one constant for all virtual drives, i.e. the delay is
-- the same for all virtual drives. This might be absolutely OK; future will tell. If we need to have
-- more flexibility: vdrives.vhd already supports one delay per virtual drive. All what would need
-- to be done in such a case is: Enhance config.vhd to have more constants plus enhance the initialization
-- routine VD_INIT in vdrives.asm to store different values in the appropriate registers.
constant VD_ANTI_THRASHING_DELAY : natural := 2000;

-- Amount of bytes saved in one iteration of the background saving (buffer flushing) process
-- Constraint: Similar constraint as in VD_ANTI_THRASHING_DELAY: Only one value for all drives.
-- shell.asm and shell_vars.asm already supports distinct values per drive; config.vhd and VD_INIT would
-- needs to be updated in case we would need this feature in future
constant VD_ITERATION_SIZE       : natural := 100;

--------------------------------------------------------------------------------------------------------------------
-- Name and version of the core  (Selector 0x0200)
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!!
constant SEL_CORENAME      : std_logic_vector(15 downto 0) := x"0200";

-- START YOUR CONFIGURATION BELOW THIS LINE

-- Currently this is only used in the debug console. Use the welcome screen and the
-- help system to display the name and version of your core to the end user
constant CORENAME          : string := "M2M DEMO CORE " & CORE_VERSION;

--------------------------------------------------------------------------------------------------------------------
-- "Help" menu / Options menu  (Selectors 0x0300 .. 0x0312): DO NOT TOUCH
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!! Selectors for accessing the menu configuration data
constant SEL_OPTM_ITEMS       : std_logic_vector(15 downto 0) := x"0300";
constant SEL_OPTM_GROUPS      : std_logic_vector(15 downto 0) := x"0301";
constant SEL_OPTM_STDSEL      : std_logic_vector(15 downto 0) := x"0302";
constant SEL_OPTM_LINES       : std_logic_vector(15 downto 0) := x"0303";
constant SEL_OPTM_START       : std_logic_vector(15 downto 0) := x"0304";
constant SEL_OPTM_ICOUNT      : std_logic_vector(15 downto 0) := x"0305";
constant SEL_OPTM_MOUNT_DRV   : std_logic_vector(15 downto 0) := x"0306";
constant SEL_OPTM_SINGLESEL   : std_logic_vector(15 downto 0) := x"0307";
constant SEL_OPTM_MOUNT_STR   : std_logic_vector(15 downto 0) := x"0308";
constant SEL_OPTM_DIMENSIONS  : std_logic_vector(15 downto 0) := x"0309";
constant SEL_OPTM_SAVING_STR  : std_logic_vector(15 downto 0) := x"030A";
constant SEL_OPTM_HELP        : std_logic_vector(15 downto 0) := x"0310";
constant SEL_OPTM_CRTROM      : std_logic_vector(15 downto 0) := x"0311";
constant SEL_OPTM_CRTROM_STR  : std_logic_vector(15 downto 0) := x"0312";
constant SEL_OPTM_DEPS        : std_logic_vector(15 downto 0) := x"0313";

-- !!! DO NOT TOUCH !!! Configuration constants for OPTM_GROUPS (shell.asm and menu.asm expect them to be like this)
constant OPTM_G_TEXT       : integer := 16#00000#;         -- text that cannot be selected
constant OPTM_G_CLOSE      : integer := 16#000FF#;        -- menu items that closes menu
constant OPTM_G_STDSEL     : integer := 16#00100#;        -- item within a group that is selected by default
constant OPTM_G_LINE       : integer := 16#00200#;        -- draw a line at this position
constant OPTM_G_START      : integer := 16#00400#;        -- selector / cursor position after startup (only use once!)
                                                          -- 16#00800# is used in OPTM_G_MOUNT_DRV (OPTM_G_SINGLESEL)
constant OPTM_G_HEADLINE   : integer := 16#01000#;        -- like OPTM_G_TEXT but will be shown in a brigher color
                                                          -- 16#02000# is used in OPTM_G_HELP (plus OPTM_G_SINGLESEL)
                                                          -- 16#04000# is used in OPTM_G_SUBMENU
constant OPTM_G_SINGLESEL  : integer := 16#08000#;        -- single select item
constant OPTM_G_MOUNT_DRV  : integer := 16#08800#;        -- line item means: mount drive; first occurance = drive 0, second = drive 1, ...
constant OPTM_G_HELP       : integer := 16#0A000#;        -- line item means: help screen; first occurance = WHS(1), second = WHS(2), ...
constant OPTM_G_SUBMENU    : integer := 16#0C000#;        -- starts/ends a section that is treated as submenu: the line that starts
                                                          -- it is its label in the parent menu, the line that ends it needs
                                                          -- OPTM_G_SUBMENU + OPTM_G_CLOSE. A submenu can contain other submenus.
constant OPTM_G_LOAD_ROM   : integer := 16#18000#;        -- line item means: load ROM; first occurance = rom 0, second = rom 1, ...

constant OPTM_G_DEPENDENT  : integer := 16#20000000#;     -- line that is not always visible: do not use this constant directly but
                                                          -- the functions OPTM_DEP and OPTM_DEP2 (see below), which also fill the
                                                          -- bits 28 to 17: item mask and group of the mother

constant OPTM_G_ACTION     : integer := 16#40000000#;     -- single select item that starts something instead of holding a setting:
                                                          -- use it together with OPTM_G_SINGLESEL (see below)

constant OPTM_GTC          : natural := 31;                -- Amount of significant bits in OPTM_G_* constants; 31 is the maximum,
                                                           -- because an entry of OPTM_GROUPS is an integer

-- The lines with OPTM_G_MOUNT_DRV, OPTM_G_LOAD_ROM and OPTM_G_ACTION hold no setting: the config file always has a 0 for
-- them. If you add another flag of this kind, then extend ROSM_NO_SETTING in options.asm. OPTM_G_SUBMENU has no "selected"
-- state, so the file has a 0 for it, too.

--------------------------------------------------------------------------------------------------------------------
-- "Help" menu / Options menu: START YOUR CONFIGURATION BELOW THIS LINE
--
-- After each change of the menu run  python3 M2M/tools/check_menu.py  in the root of the repository. It finds parts of the
-- menu that do not fit together, also the constants C_MENU_* in mega65.vhd, which each new line moves. And it prints the
-- sizes that you need: the settings file, the highest view (OPTM_DY) and the memory of the menu.
--------------------------------------------------------------------------------------------------------------------

-- Strings with which %s will be replaced in case the menu item is of type OPTM_G_MOUNT_DRV
constant OPTM_S_MOUNT      : string := "<Mount Drive>";     -- no disk image mounted, yet
constant OPTM_S_CRTROM     : string := "<Load>";            -- no ROM loaded, yet
constant OPTM_S_SAVING     : string := "<Saving>";          -- the internal write cache is dirty and not yet written back to the SD card

-- Size of menu and menu items
-- CAUTION: 1. End each line (also the last one) with a \n and make sure empty lines / separator lines are only consisting of a "\n"
--             Do use a lower case \n. If you forget one of them or if you use upper case, you will run into undefined behavior.
--          2. Start each line that contains an actual menu item (multi- or single-select) with a Space character,
--             otherwise you will experience visual glitches.
constant OPTM_SIZE         : natural := 114; -- amount of items including empty lines:
                                             -- needs to be equal to the number of lines in OPTM_ITEMS and amount of items in OPTM_GROUPS
                                             -- IMPORTANT: If SAVE_SETTINGS is true and OPTM_SIZE changes: Make sure to re-generate and
                                             -- and re-distribute the config file. You can make a new one using M2M/tools/make_config.sh
                                             -- Valid range: 1 to 512 - OPTM_FLAGS (the menu state is the 512-bit osm_control vector)

-- Net size of the Options menu on the screen in characters (excluding the frame, which is hardcoded to two characters)
-- Without submenus: Use OPTM_SIZE as height, otherwise the height of the largest view, which is the main menu or one
-- of the submenus: Count its lines including one line per submenu label, but not the contents of the submenus inside.
-- If there are dependent lines (OPTM_DEP), then count the maximum amount of lines that are visible at the same time.
-- CAUTION: The menu window including the frame needs to fit on the screen, which is VGA_DX/16 x VGA_DY/16 characters
-- large (see globals.vhd), so make sure that OPTM_DX + 2 <= VGA_DX/16 and OPTM_DY + 2 <= VGA_DY/16 and that no menu
-- level (main menu or submenu) contains more visible lines than OPTM_DY. The firmware checks both and shows a fatal
-- error if the menu does not fit.
constant OPTM_DX           : natural := 25;
constant OPTM_DY           : natural := 30;

-- @PORT-TODO: Write the menu of your core. The lines from "Drive X" to the separator behind "New game" belong to the demo
-- and go away with it. "Drive X" has OPTM_G_START, so give this flag to another line of the main menu, for example to
-- "HDMI: %s": without it the core stops with an error when it starts. All other lines are the settings for picture and
-- sound that the users of the MEGA65 know from other cores: keep them, with the display modes that fit to your machine.
-- doc/upgrading/feature-standard-menu.md says which wire belongs to which of them.
--
-- The menu has an example of everything that a line can do, except for OPTM_DEP2 (see below).
constant OPTM_ITEMS        : string :=

   " Demo Core      00:00:00\n" &    -- the time: the firmware writes over the zeros (CLOCK_SHOW in m2m-rom.asm)
   "\n"                         &
   " Drive X:%s\n"              &    -- %s is OPTM_S_MOUNT, or the name of the file
   " Drive Y:%s\n"              &
   " Drive Z:%s\n"              &
   " Remember Drive X\n"        &    -- mount the disk image of drive X again when the core starts, see RMB_FILES
   " Unmount X on reset\n"      &    -- off: the drive keeps its disk image when the core is reset
   " Unmount Y on reset\n"      &
   " Unmount Z on reset\n"      &
   "\n"                         &
   " ROM: %s\n"                 &    -- picture for the ball: Space unloads it
   " Paddle: %s\n"              &    -- colors of the paddle: a ROM that is only a RAM, see C_CRTROMTYPE_PLAIN
   " White ball\n"              &    -- refused while the ball has its picture from the ROM (warning_windows.asm)
   " New game\n"                &    -- starts something, see OPTM_G_ACTION
   "\n"                         &

   " HDMI: %s\n"                &    -- HDMI submenu: SUBMENU_SUMMARY (m2m-rom.asm) shows the display mode
   " HDMI Settings\n"           &
   "\n"                         &
   " 50 Hz\n"                   &    -- mother of the two lists of display modes
   " 60 Hz\n"                   &
   "\n"                         &
   " 720p 50 Hz 16:9\n"         &    -- visible with 50 Hz
   " 576p 50 Hz 4:3\n"          &
   " 576p 50 Hz 5:4\n"          &
   " 720p 60 Hz 16:9\n"         &    -- visible with 60 Hz
   " 720p 59.94 Hz 16:9\n"      &
   " 480p 59.94 Hz 4:3\n"       &
   " 480p 59.94 Hz 5:4\n"       &
   " 800x600 60 Hz 4:3\n"       &
   "\n"                         &
   " Sync: Off\n"               &    -- visible with 50 Hz, because the core makes 50 pictures per second
   " Sync: Flicker-free\n"      &
   " Sync: Raw\n"               &    -- a window asks before it is selected (warning_windows.asm)
   "\n"                         &

   " Filter: %s\n"              &    -- Filter submenu, inside of the HDMI submenu
   " HDMI Filter\n"             &
   "\n"                         &
   " No Filter\n"               &
   " Sharp Bilinear\n"          &
   " Bicubic\n"                 &
   " Smooth\n"                  &
   " Lanczos\n"                 &
   " Scanlines\n"               &
   " CRT (S-Video)\n"           &
   " CRT (Composite)\n"         &
   "\n"                         &
   " Back to HDMI Settings\n"   &

   " Zoom-in\n"                 &
   " Size: 100%\n"              &    -- visible while "Zoom-in" is on
   " Size: 90%\n"               &
   " Size: 80%\n"               &
   "\n"                         &
   " Back to main menu\n"       &

   " VGA: %s\n"                 &    -- VGA submenu
   " VGA Display Mode\n"        &
   "\n"                         &
   " Standard\n"                &
   "\n"                         &
   " Retro 15 kHz mode\n"       &
   "\n"                         &
   " 15 kHz with HS/VS\n"       &
   " 15 kHz with CSYNC\n"       &
   "\n"                         &
   " Back to main menu\n"       &

   " Volume: %s\n"              &    -- Volume submenu: SUBMENU_SUMMARY (m2m-rom.asm) shows "Mute" for 0%
   " Volume Control\n"          &
   "\n"                         &
   " 100%\n"                    &
   " 95%\n"                     &
   " 90%\n"                     &
   " 85%\n"                     &
   " 80%\n"                     &
   " 75%\n"                     &
   " 70%\n"                     &
   " 65%\n"                     &
   " 60%\n"                     &
   " 55%\n"                     &
   " 50%\n"                     &
   " 45%\n"                     &
   " 40%\n"                     &
   " 35%\n"                     &
   " 30%\n"                     &
   " 25%\n"                     &
   " 20%\n"                     &
   " 15%\n"                     &
   " 10%\n"                     &
   " 5%\n"                      &
   " 0%\n"                      &
   "\n"                         &
   " Full Stereo\n"             &
   " Wide Stereo\n"             &
   " Narrow Stereo\n"           &
   " Mono\n"                    &
   "\n"                         &
   " Back to main menu\n"       &

   " Audio improvements\n"      &
   " DVI (no sound)\n"          &

   " OSM: %s\n"                 &    -- submenu for the size of this menu
   " OSM Scaling\n"             &
   "\n"                         &
   " 100%\n"                    &
   " 94%\n"                     &
   " 88%\n"                     &
   " 81%\n"                     &
   " 75%\n"                     &
   " 69%\n"                     &
   " 63%\n"                     &
   " 56%\n"                     &
   " 50%\n"                     &
   "\n"                         &
   " Back to main menu\n"       &

   " About & Help\n"            &
   "\n"                         &
   " Close Menu\n";

-- define your own constants here and choose meaningful names
-- make sure that your first group uses the value 1 (0 means "no menu item", such as text and line),
-- and be aware that you can only have a maximum of 254 groups (255 means "Close Menu");
-- also make sure that your group numbers are monotonic increasing (e.g. 1, 2, 3, 4, ...)
--
-- Each list of items from which the user selects one needs a number of its own. So does each line that mounts a drive,
-- loads a ROM, opens a help page or starts an action, because the Shell takes the first line with this number.
-- Several single-select items (switches) can share a number, for example a block of switches that belong together. Each
-- keeps its own state, its own bit in the OSM control register and its own byte in the config file. Use one constant for all
-- of them: M2M/tools/check_menu.py takes two constants with the same number for a mistake. The rules for them:
--
-- 1. OSM_SEL_PRE and OSM_SEL_POST (m2m-rom.asm) only get the number and on or off. To find out which of the switches the
--    user has changed, read their bits with M2M$GET_SETTING. SC$PRESS always selects the first of them, and nothing if
--    this line is hidden or in a submenu.
-- 2. No other line can depend on such a number (OPTM_DEP, see below), because only the first switch would count.
-- 3. If one of them is a dependent line, then all of them have to depend on the same group.
constant OPTM_G_Drive_X    : integer := 1;
constant OPTM_G_Drive_Y    : integer := 2;
constant OPTM_G_Drive_Z    : integer := 3;
constant OPTM_G_Remember_X : integer := 4;
constant OPTM_G_Unmount    : integer := 5;      -- three switches share it: "Unmount X on reset" to "Unmount Z on reset"
constant OPTM_G_ROM        : integer := 6;
constant OPTM_G_Paddle     : integer := 7;
constant OPTM_G_White_Ball : integer := 8;
constant OPTM_G_New_Game   : integer := 9;
constant OPTM_G_HDMI_Rate  : integer := 10;
constant OPTM_G_HDMI_50    : integer := 11;
constant OPTM_G_HDMI_60    : integer := 12;
constant OPTM_G_Sync       : integer := 13;
constant OPTM_G_Filter     : integer := 14;
constant OPTM_G_Zoom       : integer := 15;
constant OPTM_G_Zoom_Size  : integer := 16;
constant OPTM_G_VGA        : integer := 17;
constant OPTM_G_Volume     : integer := 18;
constant OPTM_G_Stereo     : integer := 19;
constant OPTM_G_Sound      : integer := 20;     -- two switches share it: "Audio improvements" and "DVI (no sound)"
constant OPTM_G_OSM        : integer := 21;
constant OPTM_G_About      : integer := 22;

-- Dependent lines: a line can be visible only while a certain item of another group is selected. This other group is the
-- "mother" of the line. Example: the menu item that selects PAL or NTSC is the mother of two lists of HDMI modes, and the
-- user only sees the list that fits. Add one of these functions to the entry of the line in OPTM_GROUPS:
--
--    OPTM_DEP(mother, item)       the line is visible while this item of the mother is selected
--    OPTM_DEP2(mother, a, b)      the line is visible while item a or item b of the mother is selected
--
-- The items of the mother are counted from 0, and only the items 0 to 3 can be used here, even if the mother has more.
-- If the mother is a single-select item, then item 0 means "off" and item 1 means "on".
--
-- 1. This is only about what the user sees. A hidden line keeps its bit in the OSM control register, its selection and its
--    byte in the config file. So your core needs to look at the mother, too, to find out which of the two lists is valid.
-- 2. All items of a group need to have the same mother (or none of them has one). They can use different items of it: Then
--    the mother replaces some items of the group by others. The firmware does not change the selection when it hides the
--    selected item, so select a visible one: use M2M$FORCE_MENU in OSM_SEL_POST when the mother changes.
-- 3. A mother can have a mother on its own, but no line can depend on its own group. Two mothers must not depend on each
--    other, also not via a third one: then the user might never see them.
-- 4. The first and the last line of a submenu, the lines that close the menu and help lines cannot be dependent. Mount lines,
--    lines that load a ROM and the start line can.
--
-- The firmware checks the rules 2 to 4 at startup and shows a fatal error with the index of the wrong line. It does not
-- check the selected item of rule 2 and the circle of mothers of rule 3: M2M/tools/check_menu.py does. The functions do
-- not accept an item above 3, because it would change the meaning of the line: item 4 is the bit of OPTM_G_ACTION.

-- !!! DO NOT TOUCH !!!
function OPTM_DEP(mother : natural; item : natural range 0 to 3) return natural is
begin
   return OPTM_G_DEPENDENT + ((2 ** item) * 16#02000000#) + (mother * 16#00020000#);
end function OPTM_DEP;

function OPTM_DEP2(mother : natural; item_a : natural range 0 to 3; item_b : natural range 0 to 3) return natural is
begin
   if item_a = item_b then
      return OPTM_DEP(mother, item_a);
   end if;
   return OPTM_G_DEPENDENT + ((2 ** item_a + 2 ** item_b) * 16#02000000#) + (mother * 16#00020000#);
end function OPTM_DEP2;

-- Lines that start an action: OPTM_G_ACTION is for a line that does something once, like "Format disk". A normal
-- single-select item is wrong for it: its bit would stay 1, the config file would remember it, and the core would do the
-- same again at its next start. Example of an entry in OPTM_GROUPS:
--
--    OPTM_G_Format + OPTM_G_SINGLESEL + OPTM_G_ACTION
--
-- 1. The firmware can do the work in OSM_SEL_POST (m2m-rom.asm), which gets the group of the line and always "on" (1).
-- 2. Or your core does it: The bit of the line in the OSM control register becomes 1 before OSM_SEL_POST is called, and the
--    Shell clears it at least 1.3 ms after OSM_SEL_POST has returned. This is long enough for each clock above 10 kHz, so
--    look for the rising edge of the bit in the clock domain of your core. With OPTM_PAUSE the whole pulse comes while the
--    core is paused, so the logic that sees the edge must not stop then.
-- 3. The config file always has a 0 for the line. A 1 in an old file does not start the action.
-- 4. Give the line a group of its own. It cannot be selected by default (OPTM_G_STDSEL) and it cannot be the mother of
--    another line, but it can be a dependent line.
-- 5. To start the action from a keyboard shortcut, use SC$PRESS with the group (shortcut_keys.asm). For this the line has to
--    be in the main menu and visible. Do not set the bit with M2M$SET_SETTING or M2M$FORCE_MENU: the Shell only clears a
--    bit that the user has set in the menu or with SC$PRESS.

-- !!! DO NOT TOUCH !!!
type OPTM_GTYPE is array (0 to OPTM_SIZE - 1) of natural;

-- define your menu groups: which menu items are belonging together to form a group?
-- where are separator lines? which items should be selected by default?
-- make sure that you have exactly the same amount of entries here than in OPTM_ITEMS and defined by OPTM_SIZE
constant OPTM_GROUPS       : OPTM_GTYPE := ( OPTM_G_TEXT + OPTM_G_HEADLINE,                                    -- Headline "Demo Core" with the time
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_Drive_X + OPTM_G_MOUNT_DRV + OPTM_G_START,                 -- Drive X, cursor start position
                                             OPTM_G_Drive_Y + OPTM_G_MOUNT_DRV,                                -- Drive Y
                                             OPTM_G_Drive_Z + OPTM_G_MOUNT_DRV,                                -- Drive Z
                                             OPTM_G_Remember_X + OPTM_G_SINGLESEL,                             -- On/Off toggle
                                             OPTM_G_Unmount + OPTM_G_SINGLESEL + OPTM_G_STDSEL,                -- On/Off toggle: drive X, on by default
                                             OPTM_G_Unmount + OPTM_G_SINGLESEL + OPTM_G_STDSEL,                -- On/Off toggle: drive Y, on by default
                                             OPTM_G_Unmount + OPTM_G_SINGLESEL + OPTM_G_STDSEL,                -- On/Off toggle: drive Z, on by default
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_ROM + OPTM_G_LOAD_ROM,                                     -- ROM: the picture of the ball
                                             OPTM_G_Paddle + OPTM_G_LOAD_ROM,                                  -- Paddle: its colors
                                             OPTM_G_White_Ball + OPTM_G_SINGLESEL,                             -- On/Off toggle
                                             OPTM_G_New_Game + OPTM_G_SINGLESEL + OPTM_G_ACTION,               -- starts a new game
                                             OPTM_G_LINE,                                                      -- Line

                                             OPTM_G_SUBMENU,                                                   -- HDMI submenu block: START: "HDMI: %s"
                                             OPTM_G_TEXT + OPTM_G_HEADLINE,                                    -- Headline "HDMI Settings"
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_HDMI_Rate + OPTM_G_STDSEL,                                 -- 50 Hz, selected by default
                                             OPTM_G_HDMI_Rate,                                                 -- 60 Hz
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_HDMI_50 + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_HDMI_Rate, 0),   -- 720p 50 Hz 16:9, selected by default
                                             OPTM_G_HDMI_50 + OPTM_DEP(OPTM_G_HDMI_Rate, 0),                   -- 576p 50 Hz 4:3
                                             OPTM_G_HDMI_50 + OPTM_DEP(OPTM_G_HDMI_Rate, 0),                   -- 576p 50 Hz 5:4
                                             OPTM_G_HDMI_60 + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_HDMI_Rate, 1),   -- 720p 60 Hz 16:9, selected by default
                                             OPTM_G_HDMI_60 + OPTM_DEP(OPTM_G_HDMI_Rate, 1),                   -- 720p 59.94 Hz 16:9
                                             OPTM_G_HDMI_60 + OPTM_DEP(OPTM_G_HDMI_Rate, 1),                   -- 480p 59.94 Hz 4:3
                                             OPTM_G_HDMI_60 + OPTM_DEP(OPTM_G_HDMI_Rate, 1),                   -- 480p 59.94 Hz 5:4
                                             OPTM_G_HDMI_60 + OPTM_DEP(OPTM_G_HDMI_Rate, 1),                   -- 800x600 60 Hz 4:3
                                             OPTM_G_LINE + OPTM_DEP(OPTM_G_HDMI_Rate, 0),                      -- Line
                                             OPTM_G_Sync + OPTM_DEP(OPTM_G_HDMI_Rate, 0),                      -- Sync: Off
                                             OPTM_G_Sync + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_HDMI_Rate, 0),      -- Sync: Flicker-free, selected by default
                                             OPTM_G_Sync + OPTM_DEP(OPTM_G_HDMI_Rate, 0),                      -- Sync: Raw
                                             OPTM_G_LINE,                                                      -- Line

                                             OPTM_G_SUBMENU,                                                   -- Filter submenu block: START: "Filter: %s"
                                             OPTM_G_TEXT + OPTM_G_HEADLINE,                                    -- Headline "HDMI Filter"
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_Filter,                                                    -- No Filter
                                             OPTM_G_Filter,                                                    -- Sharp Bilinear
                                             OPTM_G_Filter,                                                    -- Bicubic
                                             OPTM_G_Filter,                                                    -- Smooth
                                             OPTM_G_Filter + OPTM_G_STDSEL,                                    -- Lanczos, selected by default
                                             OPTM_G_Filter,                                                    -- Scanlines
                                             OPTM_G_Filter,                                                    -- CRT (S-Video)
                                             OPTM_G_Filter,                                                    -- CRT (Composite)
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_CLOSE + OPTM_G_SUBMENU,                                    -- Close submenu / back to the HDMI submenu
                                                                                                               -- Filter submenu block: END

                                             OPTM_G_Zoom + OPTM_G_SINGLESEL,                                   -- On/Off toggle: mother of the three sizes
                                             OPTM_G_Zoom_Size + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_Zoom, 1),      -- Size: 100%, selected by default
                                             OPTM_G_Zoom_Size + OPTM_DEP(OPTM_G_Zoom, 1),                      -- Size: 90%
                                             OPTM_G_Zoom_Size + OPTM_DEP(OPTM_G_Zoom, 1),                      -- Size: 80%
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_CLOSE + OPTM_G_SUBMENU,                                    -- Close submenu / back to main menu
                                                                                                               -- HDMI submenu block: END

                                             OPTM_G_SUBMENU,                                                   -- VGA submenu block: START: "VGA: %s"
                                             OPTM_G_TEXT + OPTM_G_HEADLINE,                                    -- Headline "VGA Display Mode"
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_VGA + OPTM_G_STDSEL,                                       -- Standard, selected by default
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_TEXT,                                                      -- Text "Retro 15 kHz mode"
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_VGA,                                                       -- 15 kHz with HS/VS
                                             OPTM_G_VGA,                                                       -- 15 kHz with CSYNC
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_CLOSE + OPTM_G_SUBMENU,                                    -- Close submenu / back to main menu
                                                                                                               -- VGA submenu block: END

                                             OPTM_G_SUBMENU,                                                   -- Volume submenu block: START: "Volume: %s"
                                             OPTM_G_TEXT + OPTM_G_HEADLINE,                                    -- Headline "Volume Control"
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_Volume + OPTM_G_STDSEL,                                    -- 100%, selected by default
                                             OPTM_G_Volume,                                                    -- 95%
                                             OPTM_G_Volume,                                                    -- 90%
                                             OPTM_G_Volume,                                                    -- 85%
                                             OPTM_G_Volume,                                                    -- 80%
                                             OPTM_G_Volume,                                                    -- 75%
                                             OPTM_G_Volume,                                                    -- 70%
                                             OPTM_G_Volume,                                                    -- 65%
                                             OPTM_G_Volume,                                                    -- 60%
                                             OPTM_G_Volume,                                                    -- 55%
                                             OPTM_G_Volume,                                                    -- 50%
                                             OPTM_G_Volume,                                                    -- 45%
                                             OPTM_G_Volume,                                                    -- 40%
                                             OPTM_G_Volume,                                                    -- 35%
                                             OPTM_G_Volume,                                                    -- 30%
                                             OPTM_G_Volume,                                                    -- 25%
                                             OPTM_G_Volume,                                                    -- 20%
                                             OPTM_G_Volume,                                                    -- 15%
                                             OPTM_G_Volume,                                                    -- 10%
                                             OPTM_G_Volume,                                                    -- 5%
                                             OPTM_G_Volume,                                                    -- 0%
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_Stereo + OPTM_G_STDSEL,                                    -- Full Stereo, selected by default
                                             OPTM_G_Stereo,                                                    -- Wide Stereo
                                             OPTM_G_Stereo,                                                    -- Narrow Stereo
                                             OPTM_G_Stereo,                                                    -- Mono
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_CLOSE + OPTM_G_SUBMENU,                                    -- Close submenu / back to main menu
                                                                                                               -- Volume submenu block: END

                                             OPTM_G_Sound + OPTM_G_SINGLESEL,                                  -- On/Off toggle: Audio improvements
                                             OPTM_G_Sound + OPTM_G_SINGLESEL,                                  -- On/Off toggle: DVI (no sound)

                                             OPTM_G_SUBMENU,                                                   -- OSM submenu block: START: "OSM: %s"
                                             OPTM_G_TEXT + OPTM_G_HEADLINE,                                    -- Headline "OSM Scaling"
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_OSM + OPTM_G_STDSEL,                                       -- 100%, selected by default
                                             OPTM_G_OSM,                                                       -- 94%
                                             OPTM_G_OSM,                                                       -- 88%
                                             OPTM_G_OSM,                                                       -- 81%
                                             OPTM_G_OSM,                                                       -- 75%
                                             OPTM_G_OSM,                                                       -- 69%
                                             OPTM_G_OSM,                                                       -- 63%
                                             OPTM_G_OSM,                                                       -- 56%
                                             OPTM_G_OSM,                                                       -- 50%
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_CLOSE + OPTM_G_SUBMENU,                                    -- Close submenu / back to main menu
                                                                                                               -- OSM submenu block: END

                                             OPTM_G_About + OPTM_G_HELP,                                       -- Help screen: WHS(1)
                                             OPTM_G_LINE,                                                      -- Line
                                             OPTM_G_CLOSE                                                      -- Close Menu
                                           );

--------------------------------------------------------------------------------------------------------------------
-- Settings without a menu line ("flags")
--
-- A flag is a setting that is saved together with the menu, but the user does not see it there. Example: "do not show
-- this warning again". 0 means off, which is the factory default, and 1 means on.
--
-- The flags follow the menu lines: Flag n is bit OPTM_SIZE + n of the OSM control register and byte OPTM_SIZE + n of the
-- config file. The remembered files (see below) come behind them. The firmware reads and writes a flag like a menu line,
-- with M2M$GET_SETTING and M2M$SET_SETTING. make_rom.sh passes OPTM_FLAGS and all constants OPTM_FLAG_* on to the
-- firmware. Give each flag a constant and number them from 0 on.
--
-- OPTM_SIZE + OPTM_FLAGS can be 512 at most. If the number changes, then make a new config file (M2M/tools/make_config.sh).
--------------------------------------------------------------------------------------------------------------------

constant OPTM_FLAGS        : natural := 1;   -- amount of flags; 0 if there are none, but do not delete the line
constant OPTM_FLAG_WARN_RAW : natural := 0;  -- "do not show again" of the warning window of "Sync: Raw" (warning_windows.asm)

--------------------------------------------------------------------------------------------------------------------
-- Remembered files
--
-- The core can remember disk images, cartridges and ROMs that the user has mounted or loaded, and bring them back when it
-- starts. Behind the flags, the config file has one record of RMB_PATH_SIZE bytes per file: the path of the file on the
-- SD card, for example /m2m/games/disk1.d64, and then zero bytes. An empty record starts with a zero byte.
--
-- CORE/m2m-rom/remembered_files.asm says which file belongs to which drive or menu line, and which menu line switches it
-- on. RMB_FILES = 0: the core remembers nothing. Then the firmware does not contain this feature, but do not delete the
-- two constants. If one of them changes, then make a new config file (M2M/tools/make_config.sh).
--
-- Each file costs 257 words of RAM, and almost nothing is free. So for each file more, lower the second HEAP_SIZE in
-- CORE/m2m-rom/m2m-rom.asm by 257 (a very large folder then shows a few files less), correct the calculation in the
-- comment behind it, and add the file to RMB_SLOT. make_rom.sh stops with an error if the RAM is too small, and prints the
-- new line for HEAP_SIZE.
--------------------------------------------------------------------------------------------------------------------

constant RMB_FILES         : natural := 1;   -- amount of files that can be remembered; the demo core: drive X
constant RMB_PATH_SIZE     : natural := 256; -- characters per path plus one zero byte: do not change it

--------------------------------------------------------------------------------------------------------------------
-- !!! CAUTION: M2M FRAMEWORK CODE !!! DO NOT TOUCH ANYTHING BELOW THIS LINE !!!
--------------------------------------------------------------------------------------------------------------------

--------------------------------------------------------------------------------------------------------------------
-- Address Decoding
--------------------------------------------------------------------------------------------------------------------

begin

addr_decode : process(clk_i)
   -- return ASCII value of given string at the position defined by index (zero-based)
   pure function str2data(str : string; index : integer) return std_logic_vector is
   variable strpos : integer;
   begin
      strpos := index + 1;
      if strpos <= str'length then
         return std_logic_vector(to_unsigned(character'pos(str(strpos)), 16));
      else
         return X"0000"; -- zero terminated strings
      end if;
   end function str2data;

   -- return the dimensions of the Options menu
   pure function getDXDY(dx, dy, index: natural) return std_logic_vector is
   begin
      case index is
         when 0 => return std_logic_vector(to_unsigned(dx + 2, 16));
         when 1 => return std_logic_vector(to_unsigned(dy + 2, 16));
         when others => return X"0000";
      end case;
   end function getDXDY;

   -- convert bool to std_logic_vector
   pure function bool2slv(b: boolean) return std_logic_vector is
   begin
      if b then
         return x"0001";
      else
         return x"0000";
      end if;
   end function bool2slv;

   -- return the General Configuration settings
   function getGenConf(index: natural) return std_logic_vector is
   begin
      case index is
         when 1      => return std_logic_vector(to_unsigned(RESET_COUNTER, 16));
         when 2      => return bool2slv(OPTM_PAUSE);
         when 3      => return bool2slv(WELCOME_ACTIVE);
         when 4      => return bool2slv(WELCOME_AT_RESET);
         when 5      => return bool2slv(KEYBOARD_AT_RESET);
         when 6      => return bool2slv(JOY_1_AT_RESET);
         when 7      => return bool2slv(JOY_2_AT_RESET);
         when 8      => return bool2slv(KEYBOARD_AT_OSD);
         when 9      => return bool2slv(JOY_1_AT_OSD);
         when 10     => return bool2slv(JOY_2_AT_OSD);
         when 11     => return std_logic_vector(to_unsigned(ASCAL_USAGE, 16));
         when 12     => return std_logic_vector(to_unsigned(ASCAL_MODE, 16));
         when 13     => return std_logic_vector(to_unsigned(VD_ANTI_THRASHING_DELAY, 16));
         when 14     => return std_logic_vector(to_unsigned(VD_ITERATION_SIZE, 16));
         when 15     => return bool2slv(SAVE_SETTINGS);
         when 16     => return bool2slv(not RESET_KEEP);    -- inverted: "when others" has the same meaning as true
         when others => return x"0000";
      end case;
   end function getGenConf;

   variable index           : integer;
   variable whs_page_index  : integer;
   variable whs_array_index : integer;

begin

   if falling_edge(clk_i) then

      index := to_integer(unsigned(address_i(11 downto 0)));
      whs_page_index  := to_integer(unsigned(address_i(19 downto 12)));
      whs_array_index := to_integer(unsigned(address_i(23 downto 20)));

      data_o <= x"EEEE";

      -----------------------------------------------------------------------------------
      -- Welcome & Help System: upper 4 bits of address equal SEL_WHS' upper 4 bits
      -----------------------------------------------------------------------------------

      if address_i(27 downto 24) = SEL_WHS(15 downto 12) then

         if  whs_array_index < WHS_RECORDS then
            if index = 4095 then
               data_o <= std_logic_vector(to_unsigned(WHS(whs_array_index).page_count, 16));
            else
               if index < WHS(whs_array_index).page_length(whs_page_index) then
                  data_o <= str2data(WHS_DATA, WHS(whs_array_index).page_start(whs_page_index) + index);
               else
                  data_o <= (others => '0'); -- zero-terminated strings
               end if;
            end if;
         end if;

      -----------------------------------------------------------------------------------
      -- All other selectors, which are 16-bit values
      -----------------------------------------------------------------------------------

      else

         case address_i(27 downto 12) is
            when SEL_GENERAL           => data_o <= getGenConf(index);
            when SEL_DIR_START         => data_o <= str2data(DIR_START, index);
            when SEL_CFG_FILE          => data_o <= str2data(CFG_FILE, index);
            when SEL_CORENAME          => data_o <= str2data(CORENAME, index);
            when SEL_OPTM_ITEMS        => data_o <= str2data(OPTM_ITEMS, index);
            when SEL_OPTM_MOUNT_STR    => data_o <= str2data(OPTM_S_MOUNT, index);
            when SEL_OPTM_CRTROM_STR   => data_o <= str2data(OPTM_S_CRTROM, index);
            when SEL_OPTM_SAVING_STR   => data_o <= str2data(OPTM_S_SAVING, index);
            when SEL_OPTM_GROUPS       => data_o <= std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(15)) &
                                                    std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(14)) & "0" &
                                                    std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(12)) &
                                                    std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(30)) & "000" &     -- OPTM_G_ACTION
                                                    std_logic_vector(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(7 downto 0));
            when SEL_OPTM_STDSEL       => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(8));
            when SEL_OPTM_LINES        => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(9));
            when SEL_OPTM_START        => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(10));
            when SEL_OPTM_MOUNT_DRV    => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(11));
            when SEL_OPTM_HELP         => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(13));
            when SEL_OPTM_SINGLESEL    => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(15));
            when SEL_OPTM_CRTROM       => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(16));
            when SEL_OPTM_ICOUNT       => data_o <= std_logic_vector(to_unsigned(OPTM_SIZE, 16));   -- Shell accepts 1 .. 512 - OPTM_FLAGS (osm_control is 512 bits)
            when SEL_OPTM_DIMENSIONS   => data_o <= getDXDY(OPTM_DX, OPTM_DY, index);

            -- Dependent lines: The firmware reads index 4095 to find out, if and in which format we support them: 2DEF means
            -- one word per line with flag (bit 12), item mask (bits 11 to 8) and group of the mother (bits 7 to 0)
            when SEL_OPTM_DEPS         => if index = 4095 then
                                             data_o <= x"2DEF";
                                          else
                                             data_o <= "000" &
                                                       std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(29)) &
                                                       std_logic_vector(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(28 downto 25)) &
                                                       std_logic_vector(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(24 downto 17));
                                          end if;

            when others                => null;
         end case;
      end if;
   end if;
end process;

end architecture beh;

