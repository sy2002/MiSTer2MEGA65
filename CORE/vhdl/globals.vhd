----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Global constants
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.qnice_tools.all;
use work.video_modes_pkg.all;

package globals is

----------------------------------------------------------------------------------------------------------
-- QNICE Firmware
----------------------------------------------------------------------------------------------------------

-- QNICE Firmware: Use the regular QNICE "operating system" called "Monitor" while developing and
-- debugging the firmware/ROM itself. If you are using the M2M ROM (the "Shell") as provided by the
-- framework, then always use the release version of the M2M firmware: QNICE_FIRMWARE_M2M
--
-- Hint: You need to run CORE/make_qasm.sh to obtain "monitor.rom" and
-- you need to run CORE/m2m-rom/make_rom.sh to obtain the .rom file
constant QNICE_FIRMWARE_MONITOR   : string  := "../../../M2M/QNICE/monitor/monitor.rom";    -- debug/development
constant QNICE_FIRMWARE_M2M       : string  := "../../../CORE/m2m-rom/m2m-rom.rom";         -- release

-- Select firmware here
constant QNICE_FIRMWARE           : string  := QNICE_FIRMWARE_M2M;

----------------------------------------------------------------------------------------------------------
-- Clock Speed(s)
--
-- Important: Make sure that you use very exact numbers - down to the actual Hertz - because some cores
-- rely on these exact numbers. By default M2M supports one core clock speed. In case you need more,
-- then add all the clocks speeds here by adding more constants.
----------------------------------------------------------------------------------------------------------

-- With "flicker-free" the core has a second clock (clk.vhd). The original one counts here.
-- @PORT-TODO: Write the clock of your core here, in Hz: the frequency that the factors of i_clk_main in clk.vhd really make.
constant CORE_CLK_SPEED       : natural := 54_000_000;   -- the demo core expects 54 MHz

-- System clock speed (crystal that is driving the FPGA) and QNICE clock speed
-- !!! Do not touch !!!
constant BOARD_CLK_SPEED      : natural := 100_000_000;
constant QNICE_CLK_SPEED      : natural := 50_000_000;   -- a change here has dependencies in qnice_globals.vhd

----------------------------------------------------------------------------------------------------------
-- Video Mode
----------------------------------------------------------------------------------------------------------

-- Rendering constants (in pixels)
--    VGA_*   size of the core's target output post scandoubler. If the core switches between
--            several sizes, take the largest one: on a smaller picture, and on HDMI with
--            480 lines, the On-Screen-Menu gets smaller by itself so that it stays visible.
--    If in doubt, use twice the values found in this link:
--    https://mister-devel.github.io/MkDocs_MiSTer/advanced/nativeres/#arcade-core-default-native-resolutions
-- @PORT-TODO: Replace the two numbers by the ones of your core. The demo core has 720 x 288 pixels, and VGA gets each line twice.
constant VGA_DX               : natural := 720;
constant VGA_DY               : natural := 576;

-- Optional analog VGA Standard-mode sync reshaping.
-- Keep this OFF unless the core's scandoubled timing needs different sync
-- pulse widths or polarities for reliable PC-VGA monitor classification.
-- Example using the canonical 640x480@60 pulse profile when video_clk equals
-- CORE_CLK_SPEED:
-- constant VGA_STD_SYNC : vga_sync_reshaper_cfg_t :=
--    make_vga_sync_reshaper_cfg(C_VGA_SYNC_DMT_640X480_60, CORE_CLK_SPEED);
constant VGA_STD_SYNC         : vga_sync_reshaper_cfg_t := C_VGA_SYNC_RESHAPER_OFF;

-- How the scandoubler makes 31 kHz lines out of the core's 15 kHz lines (only used while
-- qnice_scandoubler_o is high):
--    true  = plain line doubler: shows every line twice. It needs a video clock of at least two
--            times the pixel rate of video_ce_o, a regular video_ce_o (also during the vertical
--            blanking), and at most 1023 visible pixels per line.
--    false = MiSTer's Hq2x: needs a video clock of at least four times the pixel rate, otherwise
--            pixels get lost, at most 768 visible pixels per line, and five to eight block RAMs.
--            The picture is the same as long as nobody switches on its smoothing filter (port hq2x
--            in analog_pipeline.vhd).
constant VGA_LINEDOUBLER      : boolean := true;

-- true adds the logic that moves the analog VGA picture and its edges. A core whose picture is not
-- centered on a CRT needs it, or one that lets the user adjust the screen: the values come from
-- qnice_vga_adjust_o in mega65.vhd. false saves this logic, and the values have no effect.
constant VGA_ADJUST           : boolean := false;

-- Optional digital HDMI output fitting. UNCROPPED is selected while the
-- core's qnice_zoom_crop_o signal is low; CROPPED is selected while it is
-- high. The aspect presets describe the intended physical picture shape, so
-- M2M also handles HDMI modes with non-square encoded pixels correctly.
-- qnice_hdmi_view_size_o optionally selects one of four rational size
-- fractions for the cropped fit; its binary value indexes slots 0 through 3.
-- Every slot defaults to full size. Example:
-- constant HDMI_VIEW : hdmi_view_cfg_t :=
--    make_hdmi_view_cfg(
--       C_HDMI_FIT_LEGACY,
--       C_HDMI_FIT_10_9,
--       (0 => C_HDMI_SCALE_FULL,
--        1 => make_hdmi_scale(4, 5),
--        2 => make_hdmi_scale(9, 14),
--        3 => C_HDMI_SCALE_FULL));
--
-- @PORT-TODO: Choose the two shapes and the sizes for the picture of your core.
-- The demo core: the whole picture has the shape 4:3, and the window of "Zoom-in" (see below) has 16:9. The three sizes
-- belong to the lines "Size: 100%", "90%" and "80%" of the menu (C_ZOOM_LINES in mega65.vhd). A core without such lines
-- leaves the sizes out, and one that needs nothing of this writes C_HDMI_VIEW_LEGACY.
-- In an HDMI mode in which a size has fewer pixels than the window of "Zoom-in", HDMI would not show the whole window.
-- So mega65.vhd selects the full size there: see C_ZOOM_FITS.
constant HDMI_VIEW            : hdmi_view_cfg_t :=
   make_hdmi_view_cfg(
      C_HDMI_FIT_4_3,
      C_HDMI_FIT_16_9,
      (0 => C_HDMI_SCALE_FULL,
       1 => make_hdmi_scale(9, 10),
       2 => make_hdmi_scale(4, 5),
       3 => C_HDMI_SCALE_FULL));

-- The window of "Zoom-in": the part of the core's picture that HDMI shows while qnice_zoom_crop_o is
-- high. It cuts off borders that waste space on a wide display. The numbers count the pixels and lines
-- of the picture that the core sends to M2M (video_ce_o), not the ones of the scandoubled picture.
--    LEFT    pixels that are cut off at the left
--    TOP     lines that are cut off at the top. Add 1 if your core ends the vertical blanking earlier
--            than the horizontal blanking of the first visible line.
--    WIDTH   pixels that are left
--    HEIGHT  lines that are left
-- @PORT-TODO: Replace the numbers by the ones of your core.
--
-- The demo core has a picture of 720 x 288 pixels for a display of 4:3. A window of 720 x 216 fills a display
-- of 16:9 without changing the shape of anything, because 288 * (4/3) / (16/9) = 216. The 72 lines that are
-- cut off are all at the top, because the paddle is at the bottom.
--
-- qnice_zoom_window_o selects one of the two windows, for example for a machine that has one position of
-- the picture in PAL and another one in NTSC. A core with one window writes the same numbers twice.
constant HDMI_ZOOM_WINDOWS    : zoom_windows_t := (
   0 => (LEFT => 0, TOP => 72, WIDTH => 720, HEIGHT => 216),
   1 => (LEFT => 0, TOP => 72, WIDTH => 720, HEIGHT => 216));

--    FONT_*  size of one OSM character on the canvas of VGA_DX x VGA_DY pixels.
--    The font file holds letters of 8x8 pixels, the menu renderer draws them in
--    the size that qnice_osm_cfg_scaling_o selects (see mega65.vhd). FONT_DX and
--    FONT_DY have to stay 16.
constant FONT_FILE            : string  := "../font/Anikki-8x8-m2m.rom";
constant FONT_DX              : natural := 16;
constant FONT_DY              : natural := 16;

-- Constants for the OSM screen memory
constant CHARS_DX             : natural := VGA_DX / FONT_DX;
constant CHARS_DY             : natural := VGA_DY / FONT_DY;
constant CHAR_MEM_SIZE        : natural := CHARS_DX * CHARS_DY;
constant VRAM_ADDR_WIDTH      : natural := f_log2(CHAR_MEM_SIZE);

----------------------------------------------------------------------------------------------------------
-- Joystick ports
----------------------------------------------------------------------------------------------------------

-- true:  A line has to be stable for 1 ms before the core sees the change. This removes the bouncing of old
--        joysticks.
-- false: The core sees the lines at once, as the original machine does. Choose this if a mouse in the port
--        needs the fast changes, or if your core pulls lines low (main_joy_1_up_n_o and so on in mega65.vhd)
--        and expects an answer from the device.
constant JOY_FILTER           : boolean := true;

----------------------------------------------------------------------------------------------------------
-- HyperRAM memory map (in units of 4kW)
--
-- On R3 the HDMI scaler has its frame buffer at the start of the HyperRAM. mega65.vhd stops the build if
-- it grows beyond the start address of the core. On R4, R5 and R6 the frame buffer is in the SDRAM.
----------------------------------------------------------------------------------------------------------

constant C_HMAP_M2M           : std_logic_vector(15 downto 0) := x"0000";     -- Reserved for the M2M framework
constant C_HMAP_DEMO          : std_logic_vector(15 downto 0) := x"0200";     -- Start address reserved for core

----------------------------------------------------------------------------------------------------------
-- Virtual Drive Management System
----------------------------------------------------------------------------------------------------------

-- @PORT-TODO: Replace the three drives of the demo core by the ones of your core: C_DEV_DEMO_VD, C_DEV_DEMO_BUFFER_*, C_VDNUM,
-- C_VD_DEVICE and C_VD_BUFFER. The comment above C_VDNUM says what a core without drives writes.
--
-- example virtual drive handler, which is connected to nothing and only here to demo
-- the file- and directory browsing capabilities of the firmware
constant C_DEV_DEMO_VD        : std_logic_vector(15 downto 0) := x"0101";

-- The buffers of the three drives. Each drive needs a buffer of its own, which is as large as its largest disk image:
-- with the same number for two drives, the second disk overwrites the first one, and the firmware saves this mixture
-- to the SD card. The demo core has no RAM behind these numbers, so its disks are never read.
constant C_DEV_DEMO_BUFFER_X  : std_logic_vector(15 downto 0) := x"0110";
constant C_DEV_DEMO_BUFFER_Y  : std_logic_vector(15 downto 0) := x"0111";
constant C_DEV_DEMO_BUFFER_Z  : std_logic_vector(15 downto 0) := x"0112";

-- Virtual drive management system (handled by vdrives.vhd and the firmware)
-- If you are not using virtual drives, make sure that:
--    C_VDNUM        is 0
--    C_VD_DEVICE    is x"EEEE"
--    C_VD_BUFFER    is (x"EEEE", x"EEEE")
-- Otherwise make sure that you wire C_VD_DEVICE in the process core_specific_devices of mega65.vhd and
-- that you have as many appropriately sized RAM buffers for disk images as you have drives
type vd_buf_array is array(natural range <>) of std_logic_vector;
constant C_VDNUM              : natural := 3;                                          -- amount of virtual drives; maximum is 15
constant C_VD_DEVICE          : std_logic_vector(15 downto 0) := C_DEV_DEMO_VD;        -- device number of vdrives.vhd device
constant C_VD_BUFFER          : vd_buf_array := (  C_DEV_DEMO_BUFFER_X,
                                                   C_DEV_DEMO_BUFFER_Y,
                                                   C_DEV_DEMO_BUFFER_Z,
                                                   x"EEEE");                           -- Always finish the array using x"EEEE"

----------------------------------------------------------------------------------------------------------
-- System for handling simulated cartridges and ROM loaders
----------------------------------------------------------------------------------------------------------

-- @PORT-TODO: Replace the two files of the demo core by the ones that the user of your core loads: C_DEV_DEMO_ROM,
-- C_DEV_DEMO_PADDLE, C_CRTROMS_MAN_NUM and C_CRTROMS_MAN. The comment above C_CRTROMS_MAN_NUM says what a core without such
-- files writes.
--
-- The demo core loads a picture for the ball of its game: see demo_rom.vhd
constant C_DEV_DEMO_ROM       : std_logic_vector(15 downto 0) := x"0102";

-- And colors for the paddle: a plain RAM in mega65.vhd, without any logic for the load
constant C_DEV_DEMO_PADDLE    : std_logic_vector(15 downto 0) := x"0103";

type crtrom_buf_array is array(natural range<>) of std_logic_vector;
constant ENDSTR : character := character'val(0);

-- Cartridges and ROMs can be loaded into these memories:
--    DEVICE    a QNICE device that has a control and status register (CSR) in its 4k window 0xFFFF, for example
--              with qnice_csr.vhd. When the user loads a file from the menu, the Shell tells the device the size,
--              and waits until the device has checked the file: it can refuse a bad file with a message.
--    PLAIN     a QNICE device without this register, for example a dualport_2clk_ram. The Shell only copies the
--              file. A PLAIN device cannot refuse a file, also not one that is larger than its memory: then the
--              end of the file overwrites the beginning. So let PREP_LOAD_IMAGE (m2m-rom.asm) check the size.
--    HYPERRAM  the HyperRAM, starting at a 4k window. The Shell only copies the file, as for PLAIN. Check the size
--              here as well: a large file overwrites what your core has behind the ROM.
-- C_CRTROMTYPE_SDRAM stops the core with a fatal error. The boards R4, R5 and R6 have an SDRAM, but the HDMI scaler
-- uses it for its frame buffer, and QNICE has no way to it.
constant C_CRTROMTYPE_DEVICE     : std_logic_vector(15 downto 0) := x"0000";
constant C_CRTROMTYPE_HYPERRAM   : std_logic_vector(15 downto 0) := x"0001";
constant C_CRTROMTYPE_SDRAM      : std_logic_vector(15 downto 0) := x"0002";
constant C_CRTROMTYPE_PLAIN      : std_logic_vector(15 downto 0) := x"0005";

-- Types of automatically loaded ROMs:
-- If a mandatory file is missing, then the core outputs the missing file and goes fatal
constant C_CRTROMTYPE_MANDATORY  : std_logic_vector(15 downto 0) := x"0003";
constant C_CRTROMTYPE_OPTIONAL   : std_logic_vector(15 downto 0) := x"0004";


-- Manually loadable ROMs and cartridges as defined in config.vhd
-- If you are not using this, then make sure that:
--    C_CRTROMS_MAN_NUM   is 0
--    C_CRTROMS_MAN       is (x"EEEE", x"EEEE", x"EEEE")
-- Each entry of the array consists of two constants:
--    1) Type of CRT or ROM: C_CRTROMTYPE_DEVICE, C_CRTROMTYPE_PLAIN or C_CRTROMTYPE_HYPERRAM (see above)
--    2) If (1) is a QNICE device, then this is the device ID, else it is the first 4k window in the HyperRAM
-- The registers in the 4k window 0xFFFF of a C_CRTROMTYPE_DEVICE are described in doc/developers/drives.md.
-- demo_rom.vhd is an example: it tells the firmware whether the file is right.
-- doc/developers/drives.md explains it ("The handshake after the copy").
constant C_CRTROMS_MAN_NUM       : natural := 2;                                       -- amount of manually loadable ROMs and carts; maximum is 16
constant C_CRTROMS_MAN           : crtrom_buf_array := ( C_CRTROMTYPE_DEVICE, C_DEV_DEMO_ROM,
                                                             C_CRTROMTYPE_PLAIN,  C_DEV_DEMO_PADDLE,
                                                         x"EEEE");                     -- Always finish the array using x"EEEE"

-- Automatically loaded ROMs: These ROMs are loaded before the core starts
--
-- Works similar to manually loadable ROMs and cartridges and each line item has two additional parameters:
--    1) and 2) see above. Nobody checks these files, so C_CRTROMTYPE_DEVICE and C_CRTROMTYPE_PLAIN are the same here
--    3) Mandatory or optional ROM
--    4) Start address of ROM file name within C_CRTROMS_AUTO_NAMES
-- If you are not using this, then make sure that:
--    C_CRTROMS_AUTO_NUM  is 0
--    C_CRTROMS_AUTO      is (x"EEEE", x"EEEE", x"EEEE", x"EEEE", x"EEEE")
-- How to pass the filenames of the ROMs to the framework:
--    C_CRTROMS_AUTO_NAMES is a concatenation of all filenames (see config.vhd's WHS_DATA for an example of how to concatenate)
--    The start addresses of the filename can be determined similarly to how it is done in config.vhd's HELP_x_START
--    using a concatenated addition and VHDL's string length operator.
--    IMPORTANT: a) The framework is not doing any consistency or error check when it comes to C_CRTROMS_AUTO_NAMES, so you
--                  need to be extra careful that the string itself plus the start position of the namex are correct.
--               b) Don't forget to zero-terminate each of your substrings of C_CRTROMS_AUTO_NAMES by adding "& ENDSTR;"
--               c) Don't forget to finish the C_CRTROMS_AUTO array with x"EEEE"

-- M2M framework constants
constant C_CRTROMS_AUTO_NUM      : natural := 0;                                       -- Amount of automatically loadable ROMs and carts, maximum is 16
constant C_CRTROMS_AUTO_NAMES    : string  := "" & ENDSTR;
constant C_CRTROMS_AUTO          : crtrom_buf_array := ( x"EEEE", x"EEEE", x"EEEE", x"EEEE",
                                                         x"EEEE");                     -- Always finish the array using x"EEEE"

----------------------------------------------------------------------------------------------------------
-- Audio filters
--
-- If you use audio filters, then you need to copy the correct values from the MiSTer core
-- that you are porting: sys/sys_top.v
----------------------------------------------------------------------------------------------------------

-- @PORT-TODO: The defaults of MiSTer's sys_top.v. Compare them with the ones in sys_top.v of your core
constant audio_flt_rate : std_logic_vector(31 downto 0) := std_logic_vector(to_signed(7056000, 32));
constant audio_cx       : std_logic_vector(39 downto 0) := std_logic_vector(to_signed(4258969, 40));
constant audio_cx0      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(3, 8));
constant audio_cx1      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(3, 8));
constant audio_cx2      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(1, 8));
constant audio_cy0      : std_logic_vector(23 downto 0) := std_logic_vector(to_signed(-6216759, 24));
constant audio_cy1      : std_logic_vector(23 downto 0) := std_logic_vector(to_signed( 6143386, 24));
constant audio_cy2      : std_logic_vector(23 downto 0) := std_logic_vector(to_signed(-2023767, 24));
constant audio_att      : std_logic_vector( 4 downto 0) := "00000";
constant audio_mix      : std_logic_vector( 1 downto 0) := "00"; -- 0 - no mix, 1 - 25%, 2 - 50%, 3 - 100% (mono)

end package globals;
