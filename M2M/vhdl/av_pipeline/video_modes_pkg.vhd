library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package video_modes_pkg is

   type video_modes_t is record
      CLK_KHZ     : integer;                       -- Pixel clock frequency in kHz, rounded down: the actual
                                                   -- clock, not the nominal one. The display needs it for
                                                   -- the audio clock (CTS in digital_pipeline.vhd)
      CLK_SEL     : std_logic_vector(3 downto 0);  -- Pixel clock selection
                                                   -- 0000 =  25.200 MHz
                                                   -- 0001 =  27.000 MHz
                                                   -- 0010 =  74.250 MHz
                                                   -- 0011 = 148.500 MHz
                                                   -- 0100 =  25.175 MHz nominal, 25.1786 MHz actual
                                                   -- 0101 =  27.027 MHz nominal, 27.0313 MHz actual
                                                   -- 0110 =  74.176 MHz nominal, 74.1667 MHz actual
                                                   -- 0111 =  40.000 MHz
                                                   -- 1000 =  74.4444 MHz
                                                   -- 1001 =  27.0238 MHz
                                                   -- 1010 =  74.0625 MHz
                                                   -- 1011 to 1111 = 74.250 MHz (the table of 0010)
      CTS_FRAC_N  : integer;                       -- The rest of the pixel clock, which is exactly
      CTS_FRAC_D  : integer;                       -- CLK_KHZ + CTS_FRAC_N / CTS_FRAC_D kHz
                                                   -- (0 <= CTS_FRAC_N < CTS_FRAC_D <= 256)
      CEA_CTA_VIC : integer;                       -- CEA/CTA VIC
      ASPECT      : std_logic_vector(1 downto 0);  -- aspect ratio: 01=4:3, 10=16:9
      PIXEL_REP   : std_logic;                     -- 0=no pixel repetition; 1=pixel repetition
      H_PIXELS    : integer;                       -- horizontal display width in pixels
      V_PIXELS    : integer;                       -- vertical display width in rows
      H_PULSE     : integer;                       -- horizontal sync pulse width in pixels
      H_BP        : integer;                       -- horizontal back porch width in pixels
      H_FP        : integer;                       -- horizontal front porch width in pixels
      V_PULSE     : integer;                       -- vertical sync pulse width in rows
      V_BP        : integer;                       -- vertical back porch width in rows
      V_FP        : integer;                       -- vertical front porch width in rows
      H_POL       : std_logic;                     -- horizontal sync pulse polarity (1 = positive, 0 = negative)
      V_POL       : std_logic;                     -- vertical sync pulse polarity (1 = positive, 0 = negative)
   end record video_modes_t;

   --------------------------------------------------------
   -- The raster of a machine
   --------------------------------------------------------

   -- The numbers of the picture that a core sends, in pixels and lines. Most cores do not need this,
   -- because the video chip of their machine makes the raster. The demo core feeds them into a
   -- generic video controller, and so can a core whose machine has no fixed raster.
   type raster_t is record
      H_PIXELS    : positive;                      -- visible pixels of a line
      H_FP        : natural;                       -- front porch: pixels before the horizontal sync pulse
      H_PULSE     : positive;                      -- width of the horizontal sync pulse
      H_BP        : natural;                       -- back porch: pixels behind the horizontal sync pulse
      V_PIXELS    : positive;                      -- visible lines
      V_FP        : natural;                       -- front porch: lines before the vertical sync pulse
      V_PULSE     : positive;                      -- width of the vertical sync pulse
      V_BP        : natural;                       -- back porch: lines behind the vertical sync pulse
   end record raster_t;

   -- 720x288 in 864 x 313, progressive: the picture of a home computer or a console for PAL televisions.
   -- With 13.5 MHz per pixel this makes 15,625 lines and 49.920 pictures per second. Half a frame of PAL
   -- has 312.5 lines. A machine without interlace has to take 312 (50.080 Hz) or 313, so nearly every
   -- one is a little off the 50.000 Hz of HDMI.
   -- The numbers are those of CEA-861-D for 720(1440)x288p at 50 Hz (VIC 23), with 313 lines.
   constant C_RASTER_PAL_288P : raster_t := (
      H_PIXELS    => 720,
      H_FP        => 12,
      H_PULSE     => 63,
      H_BP        => 69,
      V_PIXELS    => 288,
      V_FP        => 3,
      V_PULSE     => 3,
      V_BP        => 19
   );

   --------------------------------------------------------
   -- The HDMI modes
   --------------------------------------------------------

   -- In the following, the supported video modes
   -- are sorted according to the CEA-861-D document

   --------------------------------------------------------
   -- 50 Hz modes
   --------------------------------------------------------

   -- HDMI 576p @ 50 Hz (720x576)
   -- Taken from section 4.9 in the document CEA-861-D
   constant C_HDMI_576p_50 : video_modes_t := (
      CLK_KHZ     => 27000,      -- 27.000 MHz
      CLK_SEL     => "0001",
      CTS_FRAC_N  => 0,          -- the pixel clock is a whole number of kHz
      CTS_FRAC_D  => 1,
      CEA_CTA_VIC => 17,         -- CEA/CTA VIC: 720x576p, 50 Hz, 4:3
      ASPECT      => "01",       -- apsect ratio: 01=4:3, 10=16:9
      PIXEL_REP   => '0',        -- no pixel repetition
      H_PIXELS    => 720,        -- horizontal display width in pixels
      V_PIXELS    => 576,        -- vertical display width in rows
      H_FP        => 12,         -- horizontal front porch width in pixels
      H_PULSE     => 64,         -- horizontal sync pulse width in pixels
      H_BP        => 68,         -- horizontal back porch width in pixels
      V_FP        => 5,          -- vertical front porch width in rows
      V_PULSE     => 5,          -- vertical sync pulse width in rows
      V_BP        => 39,         -- vertical back porch width in rows
      H_POL       => '1',        -- horizontal sync pulse polarity (1 = positive, 0 = negative)
      V_POL       => '1'         -- vertical sync pulse polarity (1 = positive, 0 = negative)
   );

   -- HDMI 720p @ 50 Hz (1280x720)
   -- Taken from section 4.7 in the document CEA-861-D
   constant C_HDMI_720p_50 : video_modes_t := (
      CLK_KHZ     => 74250,      -- 74.250 MHz
      CLK_SEL     => "0010",
      CTS_FRAC_N  => 0,          -- the pixel clock is a whole number of kHz
      CTS_FRAC_D  => 1,
      CEA_CTA_VIC => 19,         -- CEA/CTA VIC: 1280x720p, 50 Hz, 16:9
      ASPECT      => "10",       -- apsect ratio: 01=4:3, 10=16:9
      PIXEL_REP   => '0',        -- no pixel repetition
      H_PIXELS    => 1280,       -- horizontal display width in pixels
      V_PIXELS    => 720,        -- vertical display width in rows
      H_FP        => 440,        -- horizontal front porch width in pixels
      H_PULSE     => 40,         -- horizontal sync pulse width in pixels
      H_BP        => 220,        -- horizontal back porch width in pixels
      V_FP        => 5,          -- vertical front porch width in rows
      V_PULSE     => 5,          -- vertical sync pulse width in rows
      V_BP        => 20,         -- vertical back porch width in rows
      H_POL       => '1',        -- horizontal sync pulse polarity (1 = positive, 0 = negative)
      V_POL       => '1'         -- vertical sync pulse polarity (1 = positive, 0 = negative)
   );


   --------------------------------------------------------
   -- 59.94 Hz modes
   --------------------------------------------------------

   -- HDMI 480p @ 59.94 Hz (720x480)
   constant C_HDMI_720x480p_5994 : video_modes_t := (
      CLK_KHZ     => 27000,      -- 27.000 MHz
      CLK_SEL     => "0001",
      CTS_FRAC_N  => 0,          -- the pixel clock is a whole number of kHz
      CTS_FRAC_D  => 1,
      CEA_CTA_VIC => 2,
      ASPECT      => "01",       -- apsect ratio: 01=4:3, 10=16:9
      PIXEL_REP   => '0',        -- no pixel repetition
      H_PIXELS    => 720,        -- horizontal display width in pixels
      V_PIXELS    => 480,        -- vertical display width in rows
      H_FP        => 16,         -- horizontal front porch width in pixels
      H_PULSE     => 62,         -- horizontal sync pulse width in pixels
      H_BP        => 60,         -- horizontal back porch width in pixels
      V_FP        => 9,          -- vertical front porch width in rows
      V_PULSE     => 6,          -- vertical sync pulse width in rows
      V_BP        => 30,         -- vertical back porch width in rows
      H_POL       => '0',        -- horizontal sync pulse polarity (1 = positive, 0 = negative)
      V_POL       => '0'         -- vertical sync pulse polarity (1 = positive, 0 = negative)
   );

   -- HDMI 720p @ 59.94 Hz (1280x720)
   -- Same timing as C_HDMI_720p_60 (section 4.3 in the document CEA-861-D) with the 59.94 Hz pixel
   -- clock. The clock is 74.1667 instead of 74.176 MHz, so the frame rate is 59.933 Hz.
   -- The sync polarity is the one of C_HDMI_720p_50. The C64 core uses this mode on real displays.
   constant C_HDMI_720p_5994 : video_modes_t := (
      CLK_KHZ     => 74166,      -- 74.1667 MHz
      CLK_SEL     => "0110",
      CTS_FRAC_N  => 2,          -- 74.1667 MHz = 74166 + 2/3 kHz
      CTS_FRAC_D  => 3,
      CEA_CTA_VIC => 4,          -- CEA/CTA VIC: 1280x720p, 59.94/60 Hz, 16:9
      ASPECT      => "10",       -- aspect ratio: 01=4:3, 10=16:9
      PIXEL_REP   => '0',        -- no pixel repetition
      H_PIXELS    => 1280,       -- horizontal display width in pixels
      V_PIXELS    => 720,        -- vertical display width in rows
      H_FP        => 110,        -- horizontal front porch width in pixels
      H_PULSE     => 40,         -- horizontal sync pulse width in pixels
      H_BP        => 220,        -- horizontal back porch width in pixels
      V_FP        => 5,          -- vertical front porch width in rows
      V_PULSE     => 5,          -- vertical sync pulse width in rows
      V_BP        => 20,         -- vertical back porch width in rows
      H_POL       => '1',        -- horizontal sync pulse polarity (1 = positive, 0 = negative)
      V_POL       => '1'         -- vertical sync pulse polarity (1 = positive, 0 = negative)
   );


   --------------------------------------------------------
   -- 60.00 Hz modes
   --------------------------------------------------------

   -- HDMI 480p @ 60 Hz (640x480)
   constant C_HDMI_640x480p_60 : video_modes_t := (
      CLK_KHZ     => 25200,      -- 25.200 MHz
      CLK_SEL     => "0000",
      CTS_FRAC_N  => 0,          -- the pixel clock is a whole number of kHz
      CTS_FRAC_D  => 1,
      CEA_CTA_VIC => 1,
      ASPECT      => "01",       -- apsect ratio: 01=4:3, 10=16:9
      PIXEL_REP   => '0',        -- no pixel repetition
      H_PIXELS    => 640,        -- horizontal display width in pixels
      V_PIXELS    => 480,        -- vertical display width in rows
      H_FP        => 16,         -- horizontal front porch width in pixels
      H_PULSE     => 96,         -- horizontal sync pulse width in pixels
      H_BP        => 48,         -- horizontal back porch width in pixels
      V_FP        => 10,         -- vertical front porch width in rows
      V_PULSE     => 2,          -- vertical sync pulse width in rows
      V_BP        => 33,         -- vertical back porch width in rows
      H_POL       => '0',        -- horizontal sync pulse polarity (1 = positive, 0 = negative)
      V_POL       => '0'         -- vertical sync pulse polarity (1 = positive, 0 = negative)
   );

   -- HDMI 720p @ 60 Hz (1280x720)
   -- Taken from section 4.3 in the document CEA-861-D
   constant C_HDMI_720p_60 : video_modes_t := (
      CLK_KHZ     => 74250,      -- 74.250 MHz
      CLK_SEL     => "0010",
      CTS_FRAC_N  => 0,          -- the pixel clock is a whole number of kHz
      CTS_FRAC_D  => 1,
      CEA_CTA_VIC => 4,          -- CEA/CTA VIC: 1280x720p, 60 Hz, 16:9
      ASPECT      => "10",       -- apsect ratio: 01=4:3, 10=16:9
      PIXEL_REP   => '0',        -- no pixel repetition
      H_PIXELS    => 1280,       -- horizontal display width in pixels
      V_PIXELS    => 720,        -- vertical display width in rows
      H_FP        => 110,        -- horizontal front porch width in pixels
      H_PULSE     => 40,         -- horizontal sync pulse width in pixels
      H_BP        => 220,        -- horizontal back porch width in pixels
      V_FP        => 5,          -- vertical front porch width in rows
      V_PULSE     => 5,          -- vertical sync pulse width in rows
      V_BP        => 20,         -- vertical back porch width in rows
      H_POL       => '0',        -- horizontal sync pulse polarity (1 = positive, 0 = negative)
      V_POL       => '0'         -- vertical sync pulse polarity (1 = positive, 0 = negative)
   );

   -- HDMI 720p for the raw mode of a core with 59.94 Hz (1280x720)
   -- The timing and the clock of C_HDMI_720p_60, so that a frame of the core is longer than this one.
   -- The sync polarity is the one of C_HDMI_720p_5994, which this mode replaces.
   constant C_HDMI_720p_5994_RAW : video_modes_t := (
      CLK_KHZ     => 74250,      -- 74.250 MHz
      CLK_SEL     => "0010",
      CTS_FRAC_N  => 0,          -- the pixel clock is a whole number of kHz
      CTS_FRAC_D  => 1,
      CEA_CTA_VIC => 4,          -- CEA/CTA VIC: 1280x720p, 59.94/60 Hz, 16:9
      ASPECT      => "10",       -- aspect ratio: 01=4:3, 10=16:9
      PIXEL_REP   => '0',        -- no pixel repetition
      H_PIXELS    => 1280,       -- horizontal display width in pixels
      V_PIXELS    => 720,        -- vertical display width in rows
      H_FP        => 110,        -- horizontal front porch width in pixels
      H_PULSE     => 40,         -- horizontal sync pulse width in pixels
      H_BP        => 220,        -- horizontal back porch width in pixels
      V_FP        => 5,          -- vertical front porch width in rows
      V_PULSE     => 5,          -- vertical sync pulse width in rows
      V_BP        => 20,         -- vertical back porch width in rows
      H_POL       => '1',        -- horizontal sync pulse polarity (1 = positive, 0 = negative)
      V_POL       => '1'         -- vertical sync pulse polarity (1 = positive, 0 = negative)
   );

   -- SVGA 800x600 @ 60 Hz
   -- Taken from this link: http://tinyvga.com/vga-timing/800x600@60Hz
   -- CAUTION: CTA/CTV VIC does not officially support SVGA 800x600; there are some monitors, where it works, though
   constant C_SVGA_800_600_60 : video_modes_t := (
      CLK_KHZ     => 40000,      -- 40.000 MHz
      CLK_SEL     => "0111",
      CTS_FRAC_N  => 0,          -- the pixel clock is a whole number of kHz
      CTS_FRAC_D  => 1,
      CEA_CTA_VIC => 65,         -- SVGA is not an official mode; "65" taken from here: https://www.raspberrypi.org/documentation/configuration/config-txt/video.md
      ASPECT      => "01",       -- aspect ratio: 01=4:3, 10=16:9: "01" for SVGA
      PIXEL_REP   => '0',        -- no pixel repetition
      H_PIXELS    => 800,        -- horizontal display width in pixels
      V_PIXELS    => 600,        -- vertical display width in rows
      H_PULSE     => 128,        -- horizontal sync pulse width in pixels
      H_BP        => 88,         -- horizontal back porch width in pixels
      H_FP        => 40,         -- horizontal front porch width in pixels
      V_PULSE     => 4,          -- vertical sync pulse width in rows
      V_BP        => 23,         -- vertical back porch width in rows
      V_FP        => 1,          -- vertical front porch width in rows
      H_POL       => '1',        -- horizontal sync pulse polarity (1 = positive, 0 = negative)
      V_POL       => '1'         -- vertical sync pulse polarity (1 = positive, 0 = negative)
   );

   --------------------------------------------------------
   -- The table of the HDMI modes
   --------------------------------------------------------

   -- This table is the only place that knows the HDMI modes. To add a mode, add a name
   -- to video_mode_type and a row to C_VIDEO_MODES. Everything else is derived from the
   -- row: the pixel clock, the timing, the audio clock, the position of the menu and
   -- the rectangle of the picture. The rows have the order of the names. A missing row
   -- does not compile, and the suite hdmi-modes finds a wrong order.
   --
   -- The bench M2M/vhdl/tests/hdmi prints what comes out for every mode.

   -- Ratios should be reduced to small integers. The bound also keeps every
   -- product for the supported HDMI modes inside VHDL's integer range.
   subtype hdmi_aspect_value_t is positive range 1 to 255;

   -- The shape of the display that a mode is made for. It is not always the shape that
   -- the signal announces (ASPECT in video_modes_t): HDMI has no code for 5:4. A 5:4
   -- monitor gets a signal that says 4:3 and shows it on its whole screen, so the
   -- picture has to be drawn a bit flatter to look right.
   type display_shape_t is record
      WIDTH  : hdmi_aspect_value_t;
      HEIGHT : hdmi_aspect_value_t;
   end record display_shape_t;

   constant C_DISPLAY_16_9 : display_shape_t := (WIDTH => 16, HEIGHT => 9);
   constant C_DISPLAY_4_3  : display_shape_t := (WIDTH =>  4, HEIGHT => 3);
   constant C_DISPLAY_5_4  : display_shape_t := (WIDTH =>  5, HEIGHT => 4);

   -- The first mode is also the one that you get for an unused code (slv_to_video_mode)
   type video_mode_type is (
      C_VIDEO_HDMI_16_9_50  ,  -- HDMI 1280x720    @ 50 Hz
      C_VIDEO_HDMI_16_9_60  ,  -- HDMI 1280x720    @ 60 Hz
      C_VIDEO_HDMI_4_3_50   ,  -- PAL  576p in 4:3 @ 50 Hz
      C_VIDEO_HDMI_5_4_50   ,  -- PAL  576p in 5:4 @ 50 Hz
      C_VIDEO_HDMI_640_60   ,  -- HDMI 640x480     @ 60 Hz
      C_VIDEO_HDMI_720_5994 ,  -- NTSC 480p in 4:3 @ 59.94 Hz (720x480)
      C_VIDEO_SVGA_800_60   ,  -- SVGA 800x600     @ 60 Hz
      C_VIDEO_HDMI_16_9_5994,  -- NTSC 720p        @ 59.94 Hz (1280x720)
      C_VIDEO_HDMI_5_4_5994 ,  -- NTSC 480p in 5:4 @ 59.94 Hz (720x480)
      -- The raw modes: the mode of the same name, but at the frame rate of the core
      C_VIDEO_HDMI_16_9_50_RAW  ,  -- 1280x720
      C_VIDEO_HDMI_4_3_50_RAW   ,  --  720x576
      C_VIDEO_HDMI_5_4_50_RAW   ,  --  720x576
      C_VIDEO_HDMI_16_9_5994_RAW,  -- 1280x720
      C_VIDEO_HDMI_720_5994_RAW ,  --  720x480
      C_VIDEO_HDMI_5_4_5994_RAW    --  720x480
   );

   -- GENLOCK makes a mode a raw mode: HDMI follows the frame rate of the core, and the core keeps
   -- its exact speed. The genlock (hdmi_genlock.vhd) can only make HDMI frames longer. So with the
   -- timing of a raw mode, an HDMI frame has to be as long as a frame of the core or a little shorter:
   -- up to about 3000 pixel clocks. (The genlock can add 4080 per frame. What a core leaves over is the
   -- speed at which the picture finds its place after a change of the mode.)
   --
   --    Timing                 Pixel clocks per frame   For cores with
   --    C_HDMI_720p_50         1980 x 750               49.90 to 50.00 frames per second
   --    C_HDMI_576p_50          864 x 625               49.73 to 50.00
   --    C_HDMI_720p_5994_RAW   1650 x 750               59.86 to 60.00
   --    C_HDMI_720x480p_5994    858 x 525               59.55 to 59.94
   --
   -- A core outside of these ranges needs a timing record of its own, and maybe a pixel clock of its
   -- own (M2M/tools/mmcm_tables.py). The nearer the two frame lengths are, the less does the genlock
   -- have to stretch, and the more displays will accept the signal. The vertical back porch needs at
   -- least 20 lines, because the genlock stretches 16 of them.
   type video_mode_row_t is record
      MODE    : video_mode_type;
      TIMING  : video_modes_t;
      DISPLAY : display_shape_t;
      GENLOCK : boolean;
   end record video_mode_row_t;

   type video_mode_table_t is array(natural range <>) of video_mode_row_t;

   constant C_VIDEO_MODES : video_mode_table_t(0 to video_mode_type'pos(video_mode_type'high)) := (
      (MODE => C_VIDEO_HDMI_16_9_50,       TIMING => C_HDMI_720p_50,       DISPLAY => C_DISPLAY_16_9, GENLOCK => false),
      (MODE => C_VIDEO_HDMI_16_9_60,       TIMING => C_HDMI_720p_60,       DISPLAY => C_DISPLAY_16_9, GENLOCK => false),
      (MODE => C_VIDEO_HDMI_4_3_50,        TIMING => C_HDMI_576p_50,       DISPLAY => C_DISPLAY_4_3,  GENLOCK => false),
      (MODE => C_VIDEO_HDMI_5_4_50,        TIMING => C_HDMI_576p_50,       DISPLAY => C_DISPLAY_5_4,  GENLOCK => false),
      (MODE => C_VIDEO_HDMI_640_60,        TIMING => C_HDMI_640x480p_60,   DISPLAY => C_DISPLAY_4_3,  GENLOCK => false),
      (MODE => C_VIDEO_HDMI_720_5994,      TIMING => C_HDMI_720x480p_5994, DISPLAY => C_DISPLAY_4_3,  GENLOCK => false),
      (MODE => C_VIDEO_SVGA_800_60,        TIMING => C_SVGA_800_600_60,    DISPLAY => C_DISPLAY_4_3,  GENLOCK => false),
      (MODE => C_VIDEO_HDMI_16_9_5994,     TIMING => C_HDMI_720p_5994,     DISPLAY => C_DISPLAY_16_9, GENLOCK => false),
      (MODE => C_VIDEO_HDMI_5_4_5994,      TIMING => C_HDMI_720x480p_5994, DISPLAY => C_DISPLAY_5_4,  GENLOCK => false),
      (MODE => C_VIDEO_HDMI_16_9_50_RAW,   TIMING => C_HDMI_720p_50,       DISPLAY => C_DISPLAY_16_9, GENLOCK => true),
      (MODE => C_VIDEO_HDMI_4_3_50_RAW,    TIMING => C_HDMI_576p_50,       DISPLAY => C_DISPLAY_4_3,  GENLOCK => true),
      (MODE => C_VIDEO_HDMI_5_4_50_RAW,    TIMING => C_HDMI_576p_50,       DISPLAY => C_DISPLAY_5_4,  GENLOCK => true),
      (MODE => C_VIDEO_HDMI_16_9_5994_RAW, TIMING => C_HDMI_720p_5994_RAW, DISPLAY => C_DISPLAY_16_9, GENLOCK => true),
      (MODE => C_VIDEO_HDMI_720_5994_RAW,  TIMING => C_HDMI_720x480p_5994, DISPLAY => C_DISPLAY_4_3,  GENLOCK => true),
      (MODE => C_VIDEO_HDMI_5_4_5994_RAW,  TIMING => C_HDMI_720x480p_5994, DISPLAY => C_DISPLAY_5_4,  GENLOCK => true)
   );

   -- The row of a mode in C_VIDEO_MODES
   pure function video_mode_to_index(video_mode : video_mode_type) return natural;

   -- The code of a mode, for the way through a clock domain crossing
   subtype video_mode_code_t is std_logic_vector(3 downto 0);

   pure function video_mode_to_slv(video_mode : video_mode_type) return video_mode_code_t;

   pure function slv_to_video_mode(video_mode_slv : video_mode_code_t) return video_mode_type;

   -- The raw mode for the same display, for a menu with an item "Raw". A mode that has none comes
   -- back as it is. The frame rate of the core has to fit the raw mode, see C_VIDEO_MODES: a core
   -- with 50 Hz must not take the raw mode of a mode with 60 Hz.
   pure function video_mode_raw(video_mode : video_mode_type) return video_mode_type;

   --------------------------------------------------------
   -- Analog VGA sync reshaper
   --------------------------------------------------------

   -- The source syncs at the M2M core-video boundary are active-high.  When
   -- enabled, the reshaper preserves their leading edges and the complete
   -- raster period, but replaces the pulse widths and output polarities.
   type vga_sync_reshaper_cfg_t is record
      ENABLED           : boolean;
      HSYNC_WIDTH_CLKS  : natural;
      VSYNC_WIDTH_LINES : natural;
      HSYNC_POLARITY    : std_logic;
      VSYNC_POLARITY    : std_logic;
   end record vga_sync_reshaper_cfg_t;

   -- Default: no logic and an exact sync wire-through.
   constant C_VGA_SYNC_RESHAPER_OFF : vga_sync_reshaper_cfg_t := (
      ENABLED           => false,
      HSYNC_WIDTH_CLKS  => 0,
      VSYNC_WIDTH_LINES => 0,
      HSYNC_POLARITY    => '1',
      VSYNC_POLARITY    => '1'
   );

   -- A pulse-only preset describes the physical HS duration through a
   -- reference pixel clock and width. It does not describe or alter the
   -- active geometry, line period or frame period of the core's raster.
   type vga_sync_preset_t is record
      PIXEL_CLOCK_KHZ    : positive;
      HSYNC_WIDTH_PIXELS : positive;
      VSYNC_WIDTH_LINES : positive;
      HSYNC_POLARITY    : std_logic;
      VSYNC_POLARITY    : std_logic;
   end record vga_sync_preset_t;

   -- Common VESA DMT pulse profiles. make_vga_sync_reshaper_cfg converts the
   -- reference HS duration to the number of clocks in the core's video_clk.
   constant C_VGA_SYNC_DMT_640X480_60 : vga_sync_preset_t := (
      PIXEL_CLOCK_KHZ    => 25_175,
      HSYNC_WIDTH_PIXELS => 96,
      VSYNC_WIDTH_LINES  => 2,
      HSYNC_POLARITY     => '0',
      VSYNC_POLARITY     => '0'
   );

   constant C_VGA_SYNC_DMT_800X600_60 : vga_sync_preset_t := (
      PIXEL_CLOCK_KHZ    => 40_000,
      HSYNC_WIDTH_PIXELS => 128,
      VSYNC_WIDTH_LINES  => 4,
      HSYNC_POLARITY     => '1',
      VSYNC_POLARITY     => '1'
   );

   constant C_VGA_SYNC_DMT_1024X768_60 : vga_sync_preset_t := (
      PIXEL_CLOCK_KHZ    => 65_000,
      HSYNC_WIDTH_PIXELS => 136,
      VSYNC_WIDTH_LINES  => 6,
      HSYNC_POLARITY     => '0',
      VSYNC_POLARITY     => '0'
   );

   pure function make_vga_sync_reshaper_cfg (
      preset       : vga_sync_preset_t;
      video_clk_hz : positive
   ) return vga_sync_reshaper_cfg_t;

   --------------------------------------------------------
   -- Position and overscan of the analog VGA picture
   --------------------------------------------------------

   subtype vga_adjust_value_t is integer range -2048 to 2047;

   -- All zero: the picture as the core delivers it. HDMI is never affected.
   type vga_adjust_t is record
      -- Move the picture together with the menu, positive = to the right and down.
      -- One step of POS_X are two clocks of the core's video_clk, one step of
      -- POS_Y is one line of the core. See analog_positioner.vhd for the limits.
      POS_X       : vga_adjust_value_t;
      POS_Y       : vga_adjust_value_t;
      -- Move one edge of the visible window, positive = to the right and down.
      -- More or less of the picture is shown. The picture stays where it is, or
      -- moves by one pixel if EDGE_LEFT is not a whole number of pixels. The unit
      -- is one clock of video_clk or one line. See analog_overscan.vhd.
      EDGE_LEFT   : vga_adjust_value_t;
      EDGE_RIGHT  : vga_adjust_value_t;
      EDGE_TOP    : vga_adjust_value_t;
      EDGE_BOTTOM : vga_adjust_value_t;
   end record vga_adjust_t;

   constant C_VGA_ADJUST_OFF : vga_adjust_t := (
      POS_X       => 0,
      POS_Y       => 0,
      EDGE_LEFT   => 0,
      EDGE_RIGHT  => 0,
      EDGE_TOP    => 0,
      EDGE_BOTTOM => 0
   );

   --------------------------------------------------------
   -- Digital HDMI output fitting
   --------------------------------------------------------

   -- HDMI fitting changes only the rectangle into which ascal draws the
   -- core image. The aspect ratio is the intended physical display aspect,
   -- not necessarily the ratio of encoded pixels (e.g. 720x480 is 4:3).
   type hdmi_fit_mode_t is (
      HDMI_FIT_MODE_FULL_FRAME,  -- Fill the complete HDMI active area
      HDMI_FIT_MODE_ASPECT       -- Fit a physical aspect ratio inside the frame
   );

   -- Runtime-selectable cropped-view sizes are rational fractions of the
   -- maximum rectangle produced by the selected HDMI fit. Fractions greater
   -- than one are rejected by make_hdmi_output_rect.
   subtype hdmi_scale_value_t is positive range 1 to 255;

   type hdmi_scale_t is record
      NUMERATOR   : hdmi_scale_value_t;
      DENOMINATOR : hdmi_scale_value_t;
   end record hdmi_scale_t;

   type hdmi_view_sizes_t is array(0 to 3) of hdmi_scale_t;

   constant C_HDMI_SCALE_FULL : hdmi_scale_t := (
      NUMERATOR   => 1,
      DENOMINATOR => 1
   );

   constant C_HDMI_VIEW_SIZES_FULL : hdmi_view_sizes_t :=
      (others => C_HDMI_SCALE_FULL);

   pure function make_hdmi_scale (
      numerator   : hdmi_scale_value_t;
      denominator : hdmi_scale_value_t
   ) return hdmi_scale_t;

   type hdmi_fit_t is record
      MODE          : hdmi_fit_mode_t;
      ASPECT_WIDTH  : hdmi_aspect_value_t;
      ASPECT_HEIGHT : hdmi_aspect_value_t;
   end record hdmi_fit_t;

   type hdmi_view_cfg_t is record
      UNCROPPED     : hdmi_fit_t;
      CROPPED       : hdmi_fit_t;
      CROPPED_SIZES : hdmi_view_sizes_t;
   end record hdmi_view_cfg_t;

   type hdmi_output_rect_t is record
      H_MIN : natural;
      H_MAX : natural;
      V_MIN : natural;
      V_MAX : natural;
   end record hdmi_output_rect_t;

   -- The default of M2M: a 4:3 picture on the display that the mode is made for
   constant C_HDMI_FIT_LEGACY : hdmi_fit_t := (
      MODE          => HDMI_FIT_MODE_ASPECT,
      ASPECT_WIDTH  => 4,
      ASPECT_HEIGHT => 3
   );

   constant C_HDMI_FIT_FULL_FRAME : hdmi_fit_t := (
      MODE          => HDMI_FIT_MODE_FULL_FRAME,
      ASPECT_WIDTH  => 1,
      ASPECT_HEIGHT => 1
   );

   pure function make_hdmi_fit (
      aspect_width  : hdmi_aspect_value_t;
      aspect_height : hdmi_aspect_value_t
   ) return hdmi_fit_t;

   -- Common physical display-aspect presets for core porters.
   constant C_HDMI_FIT_1_1 : hdmi_fit_t := (
      MODE => HDMI_FIT_MODE_ASPECT, ASPECT_WIDTH => 1, ASPECT_HEIGHT => 1
   );
   constant C_HDMI_FIT_4_3 : hdmi_fit_t := (
      MODE => HDMI_FIT_MODE_ASPECT, ASPECT_WIDTH => 4, ASPECT_HEIGHT => 3
   );
   constant C_HDMI_FIT_5_4 : hdmi_fit_t := (
      MODE => HDMI_FIT_MODE_ASPECT, ASPECT_WIDTH => 5, ASPECT_HEIGHT => 4
   );
   constant C_HDMI_FIT_8_7 : hdmi_fit_t := (
      MODE => HDMI_FIT_MODE_ASPECT, ASPECT_WIDTH => 8, ASPECT_HEIGHT => 7
   );
   constant C_HDMI_FIT_10_9 : hdmi_fit_t := (
      MODE => HDMI_FIT_MODE_ASPECT, ASPECT_WIDTH => 10, ASPECT_HEIGHT => 9
   );
   constant C_HDMI_FIT_16_9 : hdmi_fit_t := (
      MODE => HDMI_FIT_MODE_ASPECT, ASPECT_WIDTH => 16, ASPECT_HEIGHT => 9
   );

   pure function make_hdmi_view_cfg (
      uncropped     : hdmi_fit_t;
      cropped       : hdmi_fit_t;
      cropped_sizes : hdmi_view_sizes_t := C_HDMI_VIEW_SIZES_FULL
   ) return hdmi_view_cfg_t;

   -- The default: a 4:3 picture in the normal view, and crop/zoom fills the
   -- complete frame.
   constant C_HDMI_VIEW_LEGACY : hdmi_view_cfg_t := (
      UNCROPPED     => C_HDMI_FIT_LEGACY,
      CROPPED       => C_HDMI_FIT_FULL_FRAME,
      CROPPED_SIZES => C_HDMI_VIEW_SIZES_FULL
   );

   --------------------------------------------------------
   -- The window of the zoomed-in view
   --------------------------------------------------------

   -- The part of the core's picture that is left while qnice_zoom_crop_o is high.
   -- CORE/vhdl/globals.vhd explains how to find the numbers.
   type zoom_window_t is record
      LEFT   : natural;    -- pixels that are cut off at the left
      TOP    : natural;    -- lines that are cut off at the top
      WIDTH  : positive;   -- pixels that are left
      HEIGHT : positive;   -- lines that are left
   end record zoom_window_t;

   type zoom_windows_t is array(0 to 1) of zoom_window_t;

   -- Intended for elaboration-time use. The returned coordinates are
   -- inclusive as required by ascal's hmin/hmax/vmin/vmax inputs.
   pure function make_hdmi_output_rect (
      video_mode : video_mode_type;
      fit        : hdmi_fit_t;
      scale      : hdmi_scale_t := C_HDMI_SCALE_FULL
   ) return hdmi_output_rect_t;

end package video_modes_pkg;

package body video_modes_pkg is

   pure function divide_rounded (
      numerator   : natural;
      denominator : positive
   ) return natural is
   begin
      return (numerator + denominator / 2) / denominator;
   end function divide_rounded;

   pure function make_vga_sync_reshaper_cfg (
      preset       : vga_sync_preset_t;
      video_clk_hz : positive
   ) return vga_sync_reshaper_cfg_t is
      variable hsync_width_clks : natural;
   begin
      -- Dividing Hz to kHz first keeps the multiplication in a synthesis-safe
      -- integer range. The sub-kHz truncation is far below one output clock.
      hsync_width_clks := (((video_clk_hz / 1_000) * preset.HSYNC_WIDTH_PIXELS) +
                            (preset.PIXEL_CLOCK_KHZ / 2)) /
                           preset.PIXEL_CLOCK_KHZ;

      assert hsync_width_clks > 0
         report "make_vga_sync_reshaper_cfg: video clock is too slow for preset"
         severity failure;

      return (
         ENABLED           => true,
         HSYNC_WIDTH_CLKS  => hsync_width_clks,
         VSYNC_WIDTH_LINES => preset.VSYNC_WIDTH_LINES,
         HSYNC_POLARITY    => preset.HSYNC_POLARITY,
         VSYNC_POLARITY    => preset.VSYNC_POLARITY
      );
   end function make_vga_sync_reshaper_cfg;

   pure function make_hdmi_fit (
      aspect_width  : hdmi_aspect_value_t;
      aspect_height : hdmi_aspect_value_t
   ) return hdmi_fit_t is
   begin
      return (
         MODE          => HDMI_FIT_MODE_ASPECT,
         ASPECT_WIDTH  => aspect_width,
         ASPECT_HEIGHT => aspect_height
      );
   end function make_hdmi_fit;

   pure function make_hdmi_scale (
      numerator   : hdmi_scale_value_t;
      denominator : hdmi_scale_value_t
   ) return hdmi_scale_t is
   begin
      assert numerator <= denominator
         report "make_hdmi_scale: numerator must not exceed denominator"
         severity failure;

      return (
         NUMERATOR   => numerator,
         DENOMINATOR => denominator
      );
   end function make_hdmi_scale;

   pure function make_hdmi_view_cfg (
      uncropped     : hdmi_fit_t;
      cropped       : hdmi_fit_t;
      cropped_sizes : hdmi_view_sizes_t := C_HDMI_VIEW_SIZES_FULL
   ) return hdmi_view_cfg_t is
   begin
      return (
         UNCROPPED     => uncropped,
         CROPPED       => cropped,
         CROPPED_SIZES => cropped_sizes
      );
   end function make_hdmi_view_cfg;

   pure function make_hdmi_output_rect (
      video_mode : video_mode_type;
      fit        : hdmi_fit_t;
      scale      : hdmi_scale_t := C_HDMI_SCALE_FULL
   ) return hdmi_output_rect_t is
      constant row           : video_mode_row_t := C_VIDEO_MODES(video_mode_to_index(video_mode));
      constant h_pixels      : positive         := row.TIMING.H_PIXELS;
      constant v_pixels      : positive         := row.TIMING.V_PIXELS;
      constant display       : display_shape_t  := row.DISPLAY;
      variable result        : hdmi_output_rect_t;
      variable target_width  : natural;
      variable target_height : natural;
   begin
      target_width  := h_pixels;
      target_height := v_pixels;

      if fit.MODE = HDMI_FIT_MODE_ASPECT then
         -- The display stretches the frame over its whole screen. So the shape of
         -- the display decides how wide a pixel looks, which also handles modes such
         -- as 720x480 and 720x576 with non-square encoded pixels.
         if fit.ASPECT_WIDTH * display.HEIGHT <= fit.ASPECT_HEIGHT * display.WIDTH then
            target_width := divide_rounded(
               h_pixels * fit.ASPECT_WIDTH * display.HEIGHT,
               fit.ASPECT_HEIGHT * display.WIDTH
            );
         else
            target_height := divide_rounded(
               v_pixels * display.WIDTH * fit.ASPECT_HEIGHT,
               display.HEIGHT * fit.ASPECT_WIDTH
            );
         end if;

         -- Protect ascal from an empty rectangle if a porter supplies an
         -- extreme custom ratio, and from rounding one pixel past a frame.
         if target_width = 0 then
            target_width := 1;
         elsif target_width > h_pixels then
            target_width := h_pixels;
         end if;

         if target_height = 0 then
            target_height := 1;
         elsif target_height > v_pixels then
            target_height := v_pixels;
         end if;
      end if;

      result.H_MIN := (h_pixels - target_width) / 2;
      result.H_MAX := result.H_MIN + target_width - 1;
      result.V_MIN := (v_pixels - target_height) / 2;
      result.V_MAX := result.V_MIN + target_height - 1;

      -- A 1/1 scale is a deliberate short path: it keeps every coordinate
      -- exactly instead of recalculating an equivalent rectangle.
      if scale.NUMERATOR > scale.DENOMINATOR then
         assert false
            report "make_hdmi_output_rect: scale numerator must not exceed denominator"
            severity failure;
         return result;
      elsif scale.NUMERATOR < scale.DENOMINATOR then
         target_width := divide_rounded(
            (result.H_MAX - result.H_MIN + 1) * scale.NUMERATOR,
            scale.DENOMINATOR
         );
         target_height := divide_rounded(
            (result.V_MAX - result.V_MIN + 1) * scale.NUMERATOR,
            scale.DENOMINATOR
         );

         -- A legal positive fraction can still round a very small rectangle
         -- to zero, which ascal cannot accept.
         if target_width = 0 then
            target_width := 1;
         end if;
         if target_height = 0 then
            target_height := 1;
         end if;

         result.H_MIN := (h_pixels - target_width) / 2;
         result.H_MAX := result.H_MIN + target_width - 1;
         result.V_MIN := (v_pixels - target_height) / 2;
         result.V_MAX := result.V_MIN + target_height - 1;
      end if;

      return result;
   end function make_hdmi_output_rect;

   pure function video_mode_to_index(video_mode : video_mode_type) return natural is
   begin
      return video_mode_type'pos(video_mode);
   end function video_mode_to_index;

   pure function video_mode_to_slv(video_mode : video_mode_type) return video_mode_code_t is
   begin
      assert video_mode_type'pos(video_mode_type'high) < 2**video_mode_code_t'length
         report "video_modes_pkg: too many video modes for video_mode_code_t"
         severity failure;

      return std_logic_vector(to_unsigned(video_mode_type'pos(video_mode), video_mode_code_t'length));
   end function video_mode_to_slv;

   pure function slv_to_video_mode(video_mode_slv : video_mode_code_t) return video_mode_type is
   begin
      for i in 0 to video_mode_type'pos(video_mode_type'high) loop
         if video_mode_slv = std_logic_vector(to_unsigned(i, video_mode_code_t'length)) then
            return video_mode_type'val(i);
         end if;
      end loop;
      return video_mode_type'low;
   end function slv_to_video_mode;

   pure function video_mode_raw(video_mode : video_mode_type) return video_mode_type is
   begin
      case video_mode is
         when C_VIDEO_HDMI_16_9_50   => return C_VIDEO_HDMI_16_9_50_RAW;
         when C_VIDEO_HDMI_16_9_60   => return C_VIDEO_HDMI_16_9_5994_RAW;
         when C_VIDEO_HDMI_4_3_50    => return C_VIDEO_HDMI_4_3_50_RAW;
         when C_VIDEO_HDMI_5_4_50    => return C_VIDEO_HDMI_5_4_50_RAW;
         when C_VIDEO_HDMI_720_5994  => return C_VIDEO_HDMI_720_5994_RAW;
         when C_VIDEO_HDMI_16_9_5994 => return C_VIDEO_HDMI_16_9_5994_RAW;
         when C_VIDEO_HDMI_5_4_5994  => return C_VIDEO_HDMI_5_4_5994_RAW;
         when others                 => return video_mode;
      end case;
   end function video_mode_raw;

end package body video_modes_pkg;
