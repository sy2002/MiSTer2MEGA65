----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Complete pipeline processing of digital audio and video output
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.types_pkg.all;
use work.video_modes_pkg.all;
use work.qnice_tools.all;

library xpm;
use xpm.vcomponents.all;

entity digital_pipeline is
   generic (
      G_AUDIO_CLOCK_RATE     : natural;
      G_VGA_DX               : natural;              -- Actual format of video from Core (in pixels).
      G_VGA_DY               : natural;
      G_FONT_FILE            : string;
      G_FONT_DX              : natural;
      G_FONT_DY              : natural;
      G_HDMI_VIEW            : hdmi_view_cfg_t := C_HDMI_VIEW_LEGACY
   );
   port (
      -- Input from Core (video and audio)
      video_clk_i              : in  std_logic;
      video_rst_i              : in  std_logic;
      video_ce_i               : in  std_logic;
      video_red_i              : in  std_logic_vector(7 downto 0);
      video_green_i            : in  std_logic_vector(7 downto 0);
      video_blue_i             : in  std_logic_vector(7 downto 0);
      video_hs_i               : in  std_logic;
      video_vs_i               : in  std_logic;
      video_hblank_i           : in  std_logic;
      video_vblank_i           : in  std_logic;
      video_fl_i               : in  std_logic := '0';  -- field of an interlaced picture
      audio_clk_i              : in  std_logic;  -- 12.288 MHz
      audio_rst_i              : in  std_logic;
      audio_left_i             : in  signed(15 downto 0); -- Signed PCM format
      audio_right_i            : in  signed(15 downto 0); -- Signed PCM format

      -- Digital output (HDMI)
      hdmi_clk_i               : in  std_logic;
      hdmi_rst_i               : in  std_logic;
      tmds_clk_i               : in  std_logic;
      tmds_data_p_o            : out std_logic_vector(2 downto 0);
      tmds_data_n_o            : out std_logic_vector(2 downto 0);
      tmds_clk_p_o             : out std_logic;
      tmds_clk_n_o             : out std_logic;

      -- Connect to QNICE and Video RAM
      hdmi_dvi_i               : in  std_logic;
      hdmi_video_mode_i        : in  video_mode_type;
      hdmi_crop_mode_i         : in  std_logic;
      hdmi_view_size_i         : in  std_logic_vector(1 downto 0) := (others => '0');
      hdmi_osm_cfg_scaling_i   : in  natural range 0 to 8;
      hdmi_osm_cfg_enable_i    : in  std_logic;
      hdmi_osm_cfg_xy_i        : in  std_logic_vector(15 downto 0);
      hdmi_osm_cfg_dxdy_i      : in  std_logic_vector(15 downto 0);
      hdmi_osm_vram_addr_o     : out std_logic_vector(15 downto 0);
      hdmi_osm_vram_data_i     : in  std_logic_vector(15 downto 0);
      sys_info_hdmi_o          : out std_logic_vector(47 downto 0);
      video_hdmax_o            : out natural range 0 to 4095;
      video_vdmax_o            : out natural range 0 to 4095;

      -- QNICE connection to ascal's mode register
      qnice_ascal_mode_i       : in  unsigned(4 downto 0);

      -- QNICE device for interacting with the Polyphase filter coefficients
      qnice_poly_clk_i         : in  std_logic;
      qnice_poly_dw_i          : in  unsigned(9 downto 0);
      qnice_poly_a_i           : in  unsigned(6+3 downto 0);    -- FRAC+3 downto 0, if we change FRAC below, we need to change quite some code, also in the M2M Firmware
      qnice_poly_wr_i          : in  std_logic;

      -- Connect to the frame buffer (HyperRAM on R3, SDRAM on R4, R5 and R6)
      hr_clk_i                 : in  std_logic;
      hr_rst_i                 : in  std_logic;
      hr_write_o               : out std_logic;
      hr_read_o                : out std_logic;
      hr_address_o             : out std_logic_vector(31 downto 0);
      hr_writedata_o           : out std_logic_vector(15 downto 0);
      hr_byteenable_o          : out std_logic_vector( 1 downto 0);
      hr_burstcount_o          : out std_logic_vector( 7 downto 0);
      hr_readdata_i            : in  std_logic_vector(15 downto 0);
      hr_readdatavalid_i       : in  std_logic;
      hr_waitrequest_i         : in  std_logic
   );
end entity digital_pipeline;

architecture synthesis of digital_pipeline is

   type hdmi_output_rect_table_t is array(natural range <>) of hdmi_output_rect_t;

   pure function make_hdmi_output_rect_table (
      fit   : hdmi_fit_t;
      scale : hdmi_scale_t := C_HDMI_SCALE_FULL
   ) return hdmi_output_rect_table_t is
      variable result : hdmi_output_rect_table_t(C_VIDEO_MODES'range);
   begin
      for i in C_VIDEO_MODES'range loop
         assert video_mode_to_index(C_VIDEO_MODES(i).MODE) = i
            report "digital_pipeline: the rows of C_VIDEO_MODES do not have the order of video_mode_type"
            severity failure;

         result(i) := make_hdmi_output_rect(C_VIDEO_MODES(i).MODE, fit, scale);
      end loop;

      return result;
   end function make_hdmi_output_rect_table;

   constant C_HDMI_UNCROPPED_RECTS : hdmi_output_rect_table_t(C_VIDEO_MODES'range) :=
      make_hdmi_output_rect_table(G_HDMI_VIEW.UNCROPPED);
   constant C_HDMI_CROPPED_RECTS_0 : hdmi_output_rect_table_t(C_VIDEO_MODES'range) :=
      make_hdmi_output_rect_table(G_HDMI_VIEW.CROPPED, G_HDMI_VIEW.CROPPED_SIZES(0));
   constant C_HDMI_CROPPED_RECTS_1 : hdmi_output_rect_table_t(C_VIDEO_MODES'range) :=
      make_hdmi_output_rect_table(G_HDMI_VIEW.CROPPED, G_HDMI_VIEW.CROPPED_SIZES(1));
   constant C_HDMI_CROPPED_RECTS_2 : hdmi_output_rect_table_t(C_VIDEO_MODES'range) :=
      make_hdmi_output_rect_table(G_HDMI_VIEW.CROPPED, G_HDMI_VIEW.CROPPED_SIZES(2));
   constant C_HDMI_CROPPED_RECTS_3 : hdmi_output_rect_table_t(C_VIDEO_MODES'range) :=
      make_hdmi_output_rect_table(G_HDMI_VIEW.CROPPED, G_HDMI_VIEW.CROPPED_SIZES(3));

   -- HDMI PCM sampling rate hardcoded to 48 kHz (should be the most compatible mode)
   -- If this should ever be switchable, don't forget that the signal "select_44100" in
   -- i_vga_to_hdmi would need to be adjusted, too
   constant HDMI_PCM_SAMPLING    : natural := 48_000;

   constant AUDIO_PCM_ACR_CNT_RANGE : integer := HDMI_PCM_SAMPLING / 1000;

   signal audio_pcm_clken           : std_logic;                     -- 48 kHz (via clock divider)
   signal audio_pcm_acr             : std_logic;                     -- HDMI ACR packet strobe (frequency = 128fs/N e.g. 1kHz)
   signal audio_pcm_n               : std_logic_vector(19 downto 0); -- HDMI ACR N value
   signal audio_pcm_cts             : std_logic_vector(19 downto 0); -- HDMI ACR CTS value
   signal audio_pcm_audio_counter   : integer := 0;
   signal audio_pcm_acr_counter     : integer range 0 to AUDIO_PCM_ACR_CNT_RANGE := 0;
   signal audio_cts_acc             : natural range 0 to 255 := 0;   -- CTS accumulator in units of 1/CTS_FRAC_D kHz
   signal audio_cts_inc             : natural range 0 to 1 := 0;     -- 1: this packet carries CLK_KHZ + 1

   signal vs_hsync               : std_logic;
   signal vs_vsync               : std_logic;
   signal vs_hblank              : std_logic;
   signal vs_vblank              : std_logic;

   signal reset_na               : std_logic;            -- Asynchronous reset, active low

   signal hdmi_tmds              : slv_9_0_t(0 to 2);    -- parallel TMDS symbol stream x 3 channels
   -- Only a simulator needs the initial value: without it, everything that is calculated from the
   -- mode is out of range before the first event.
   signal hdmi_video_mode        : video_modes_t := C_VIDEO_MODES(0).TIMING;

   constant C_AVM_ADDRESS_SIZE   : integer := 19;
   constant C_AVM_DATA_SIZE      : integer := 128;
   signal hdmi_htotal            : natural range 0 to 4095;  -- line length of the mode
   signal hdmi_hsstart           : integer;
   signal hdmi_hsend             : integer;
   signal hdmi_hdisp             : integer;
   signal hdmi_vtotal            : integer;
   signal hdmi_vsstart           : integer;
   signal hdmi_vsend             : integer;
   signal hdmi_vdisp             : integer;
   signal hdmi_shift             : integer;

   signal hdmi_cropped_rect      : hdmi_output_rect_t;
   signal hdmi_output_rect       : hdmi_output_rect_t;
   signal hdmi_hmin              : integer;
   signal hdmi_hmax              : integer;
   signal hdmi_vmin              : integer;
   signal hdmi_vmax              : integer;

   -- Genlock of the raw modes: HDMI follows the frame rate of the core
   signal video_vs_d             : std_logic := '0';
   signal video_from_core        : std_logic_vector(2 downto 0) := (others => '0');
   signal hdmi_from_core         : std_logic_vector(2 downto 0);
   signal hdmi_raw               : std_logic;                -- '1' in the raw modes
   signal hdmi_rows              : natural range 0 to 4095 := 0;
   signal hdmi_row_length        : natural range 0 to 4095 := 0;
   signal hdmi_last              : natural range 0 to 2**23 - 1 := 0;
   signal hdmi_ref               : std_logic;
   signal hdmi_ref_half          : std_logic;
   signal hdmi_genlock_target    : natural range 0 to 2**21 - 1;
   signal hdmi_genlock_band      : natural range 0 to 2**20 - 1;
   signal hdmi_genlock_htotal    : natural range 0 to 4095;
   signal hdmi_ascal_htotal      : natural range 0 to 4095;  -- line length for the scaler

   -- Bits of video_from_core and hdmi_from_core
   constant C_PICTURE            : natural := 0;
   constant C_DE                 : natural := 1;
   constant C_FIELD              : natural := 2;

   -- After video_rescaler
   signal hdmi_red               : unsigned(7 downto 0);
   signal hdmi_green             : unsigned(7 downto 0);
   signal hdmi_blue              : unsigned(7 downto 0);
   signal hdmi_hs                : std_logic;
   signal hdmi_vs                : std_logic;
   signal hdmi_de                : std_logic;

   -- After OSM
   signal hdmi_osm_red           : std_logic_vector(7 downto 0);
   signal hdmi_osm_green         : std_logic_vector(7 downto 0);
   signal hdmi_osm_blue          : std_logic_vector(7 downto 0);
   signal hdmi_osm_hs            : std_logic;
   signal hdmi_osm_vs            : std_logic;
   signal hdmi_osm_de            : std_logic;

   signal hr_wide_write          : std_logic;
   signal hr_wide_read           : std_logic;
   signal hr_wide_address        : std_logic_vector(C_AVM_ADDRESS_SIZE-1 downto 0);
   signal hr_wide_writedata      : std_logic_vector(C_AVM_DATA_SIZE-1 downto 0);
   signal hr_wide_byteenable     : std_logic_vector(C_AVM_DATA_SIZE/8-1 downto 0);
   signal hr_wide_burstcount     : std_logic_vector(7 downto 0);
   signal hr_wide_readdata       : std_logic_vector(C_AVM_DATA_SIZE-1 downto 0);
   signal hr_wide_readdatavalid  : std_logic;
   signal hr_wide_waitrequest    : std_logic;

begin

   -- SYS_DXDY
   sys_info_hdmi_o(15 downto 0) <=
      std_logic_vector(to_unsigned((G_VGA_DX/G_FONT_DX) * 256 + (G_VGA_DY/G_FONT_DY), 16));

   -- SHELL_M_XY
   sys_info_hdmi_o(31 downto  16) <=
      X"0000";

   -- SHELL_M_DXDY
   sys_info_hdmi_o(47 downto 32) <=
      std_logic_vector(to_unsigned((G_VGA_DX/G_FONT_DX) * 256 + (G_VGA_DY/G_FONT_DY), 16));

   hdmi_video_mode <= C_VIDEO_MODES(video_mode_to_index(hdmi_video_mode_i)).TIMING;

   hdmi_htotal     <= hdmi_video_mode.H_PIXELS + hdmi_video_mode.H_FP + hdmi_video_mode.H_PULSE + hdmi_video_mode.H_BP;
   hdmi_hsstart    <= hdmi_video_mode.H_PIXELS + hdmi_video_mode.H_FP;
   hdmi_hsend      <= hdmi_video_mode.H_PIXELS + hdmi_video_mode.H_FP + hdmi_video_mode.H_PULSE;
   hdmi_hdisp      <= hdmi_video_mode.H_PIXELS;
   hdmi_vtotal     <= hdmi_video_mode.V_PIXELS + hdmi_video_mode.V_FP + hdmi_video_mode.V_PULSE + hdmi_video_mode.V_BP;
   hdmi_vsstart    <= hdmi_video_mode.V_PIXELS + hdmi_video_mode.V_FP;
   hdmi_vsend      <= hdmi_video_mode.V_PIXELS + hdmi_video_mode.V_FP + hdmi_video_mode.V_PULSE;
   hdmi_vdisp      <= hdmi_video_mode.V_PIXELS;

   -- All rectangle tables are constants calculated at elaboration time. The
   -- runtime hardware is only a mux for video mode, crop bit and cropped size.
   gen_hdmi_view_size : if G_HDMI_VIEW.CROPPED_SIZES /= C_HDMI_VIEW_SIZES_FULL generate
      with hdmi_view_size_i select hdmi_cropped_rect <=
         C_HDMI_CROPPED_RECTS_0(video_mode_to_index(hdmi_video_mode_i)) when "00",
         C_HDMI_CROPPED_RECTS_1(video_mode_to_index(hdmi_video_mode_i)) when "01",
         C_HDMI_CROPPED_RECTS_2(video_mode_to_index(hdmi_video_mode_i)) when "10",
         C_HDMI_CROPPED_RECTS_3(video_mode_to_index(hdmi_video_mode_i)) when others;
   end generate gen_hdmi_view_size;

   gen_legacy_view_size : if G_HDMI_VIEW.CROPPED_SIZES = C_HDMI_VIEW_SIZES_FULL generate
      hdmi_cropped_rect <= C_HDMI_CROPPED_RECTS_0(video_mode_to_index(hdmi_video_mode_i));
   end generate gen_legacy_view_size;

   hdmi_output_rect <= hdmi_cropped_rect
                       when hdmi_crop_mode_i = '1' else
                       C_HDMI_UNCROPPED_RECTS(video_mode_to_index(hdmi_video_mode_i));

   hdmi_hmin <= integer(hdmi_output_rect.H_MIN);
   hdmi_hmax <= integer(hdmi_output_rect.H_MAX);
   hdmi_vmin <= integer(hdmi_output_rect.V_MIN);
   hdmi_vmax <= integer(hdmi_output_rect.V_MAX);

   -- Deprecated. Will be removed in future release
   -- The purpose is to right-shift the position of the OSM
   -- on the HDMI output. This will be removed when the
   -- M2M framework supports two different OSM VRAMs.
   -- If the output has fewer columns than the canvas of the OSM, video_overlay.vhd
   -- makes the OSM fit by itself.
   hdmi_shift <= hdmi_video_mode.H_PIXELS - integer(G_VGA_DX) when hdmi_video_mode.H_PIXELS > integer(G_VGA_DX) else 0;

   ---------------------------------------------------------------------------------------------
   -- Digital output (HDMI) - Audio part
   ---------------------------------------------------------------------------------------------

   -- Generate PCM sample rate (48 kHz)
   i_clk_synthetic_enable : entity work.clk_synthetic_enable
      port map (
         clk_i       => audio_clk_i,
         src_speed_i => G_AUDIO_CLOCK_RATE,
         dst_speed_i => HDMI_PCM_SAMPLING,
         enable_o    => audio_pcm_clken
      ); -- i_clk_synthetic_enable

   -- N and CTS values for HDMI Audio Clock Regeneration.
   -- depends on pixel clock and audio sample rate
   -- With N = 6144 at 48 kHz, CTS is the pixel clock in kHz: CLK_KHZ, plus 1 in the fraction
   -- CTS_FRAC_N / CTS_FRAC_D of the packets (see p_pcm_acr).
   audio_pcm_n   <= std_logic_vector(to_unsigned((HDMI_PCM_SAMPLING * 128) / 1000, audio_pcm_n'length)); -- 6144 is correct according to HDMI spec.
   audio_pcm_cts <= std_logic_vector(to_unsigned(hdmi_video_mode.CLK_KHZ + audio_cts_inc, audio_pcm_cts'length));

   -- The CTS accumulator of p_pcm_acr holds values below CTS_FRAC_D
   gen_assert_cts_frac : for i in 0 to C_VIDEO_MODES'high generate
      assert C_VIDEO_MODES(i).TIMING.CTS_FRAC_N >= 0 and
             C_VIDEO_MODES(i).TIMING.CTS_FRAC_N < C_VIDEO_MODES(i).TIMING.CTS_FRAC_D and
             C_VIDEO_MODES(i).TIMING.CTS_FRAC_D <= 256
         report "digital_pipeline: CTS_FRAC_N and CTS_FRAC_D of a video mode are out of range"
         severity failure;
   end generate gen_assert_cts_frac;

   -- The genlock stretches the 16 lines that begin with the line in which the vsync ends. They have to
   -- be over before the scaler fetches the first lines of the next picture, three lines before it.
   gen_assert_genlock : for m in 0 to C_VIDEO_MODES'high generate
      assert not C_VIDEO_MODES(m).GENLOCK or C_VIDEO_MODES(m).TIMING.V_BP >= 20
         report "digital_pipeline: a raw mode needs a vertical back porch of at least 20 lines"
         severity failure;
   end generate gen_assert_genlock;

   -- ACR packet rate should be 128fs/N = 1kHz
   -- A pixel clock is not always a whole number of kHz. The display makes its audio clock from CTS, and
   -- with a rounded CTS it plays a little too fast or too slow, and every few seconds a sample is lost or
   -- heard twice. So the accumulator audio_cts_acc lets CTS_FRAC_N of every CTS_FRAC_D packets carry
   -- CLK_KHZ + 1, which is exact on average. It steps half a packet period before the strobe, so CTS is
   -- stable when vga_to_hdmi takes it. CTS_FRAC_N and CTS_FRAC_D come from the HDMI clock domain, but they
   -- change only with the mode, and a value that is out of range after such a change is cleared.
   p_pcm_acr : process (audio_clk_i)
   begin
      if rising_edge(audio_clk_i) then
         if audio_pcm_clken = '1' then
            -- Generate 1KHz ACR pulse train from 48 kHz
            if audio_pcm_acr_counter /= (AUDIO_PCM_ACR_CNT_RANGE - 1) then
               audio_pcm_acr_counter <= audio_pcm_acr_counter + 1;
               audio_pcm_acr <= '0';
            else
               audio_pcm_acr <= '1';
               audio_pcm_acr_counter <= 0;
            end if;

            -- CTS of the next packet
            if audio_pcm_acr_counter = AUDIO_PCM_ACR_CNT_RANGE / 2 - 1 then
               if audio_cts_acc + hdmi_video_mode.CTS_FRAC_N >= hdmi_video_mode.CTS_FRAC_D then
                  audio_cts_acc <= audio_cts_acc + hdmi_video_mode.CTS_FRAC_N - hdmi_video_mode.CTS_FRAC_D;
                  audio_cts_inc <= 1;
               else
                  audio_cts_acc <= audio_cts_acc + hdmi_video_mode.CTS_FRAC_N;
                  audio_cts_inc <= 0;
               end if;
            end if;
         end if;

         if hdmi_video_mode.CTS_FRAC_N = 0 or audio_cts_acc >= hdmi_video_mode.CTS_FRAC_D then
            audio_cts_acc <= 0;
            audio_cts_inc <= 0;
         end if;
      end if;
   end process p_pcm_acr;

   ---------------------------------------------------------------------------------------------
   -- Digital output (HDMI) - Video part
   ---------------------------------------------------------------------------------------------

   reset_na <= not (video_rst_i or hr_rst_i);

   -- What the genlock has to know about the picture of the core. It is the picture that the scaler gets:
   -- if your core crops it on the way into the scaler, crop it here, too.
   --    C_PICTURE  '1' from the first visible pixel to the next vsync. This is the moment in which the
   --               scaler starts to write a new picture. The end of video_vblank_i alone would be wrong:
   --               with zoom-in, crop.vhd blanks the left and right border with it, in every line.
   --    C_DE       '1' while a visible pixel is sent
   --    C_FIELD    video_fl_i of this picture
   -- There is no reset, because the next vsync puts everything in order.
   p_video_from_core : process (video_clk_i)
   begin
      if rising_edge(video_clk_i) then
         video_vs_d <= video_vs_i;
         video_from_core(C_DE) <= not (video_hblank_i or video_vblank_i);
         if video_vs_i = '1' and video_vs_d = '0' then
            video_from_core(C_PICTURE) <= '0';
         elsif video_hblank_i = '0' and video_vblank_i = '0' then
            video_from_core(C_PICTURE) <= '1';
            if video_from_core(C_PICTURE) = '0' then
               video_from_core(C_FIELD) <= video_fl_i;
            end if;
         end if;
      end if;
   end process p_video_from_core;

   -- Clock domain crossing: VIDEO to HDMI. The bits are independent, and the source is a register already.
   i_video2hdmi_genlock : xpm_cdc_array_single
      generic map (
         DEST_SYNC_FF   => 2,
         INIT_SYNC_FF   => 0,
         SIM_ASSERT_CHK => 0,
         SRC_INPUT_REG  => 0,
         WIDTH          => 3
      )
      port map (
         src_clk  => video_clk_i,
         src_in   => video_from_core,
         dest_clk => hdmi_clk_i,
         dest_out => hdmi_from_core
      ); -- i_video2hdmi_genlock

   -- Pixel clocks from the start of an HDMI frame to the end of the last row of the core's picture. The
   -- numbers change only with the mode and the view.
   p_hdmi_last : process (hdmi_clk_i)
   begin
      if rising_edge(hdmi_clk_i) then
         hdmi_rows       <= hdmi_vmax + 1;
         hdmi_row_length <= hdmi_htotal;
         hdmi_last       <= hdmi_rows * hdmi_row_length;
      end if;
   end process p_hdmi_last;

   -- The mode comes into the HDMI clock domain bit by bit (av_pipeline.vhd), so during a change between two
   -- other modes a raw mode can show up for a clock cycle. No harm: in this cycle the genlock passes the
   -- line length of the mode through, and in the next one it clears all its state.
   hdmi_raw <= '1' when C_VIDEO_MODES(video_mode_to_index(hdmi_video_mode_i)).GENLOCK else '0';

   i_hdmi_genlock_ref : entity work.hdmi_genlock_ref
      port map (
         clk_i     => hdmi_clk_i,
         clk_khz_i => hdmi_video_mode.CLK_KHZ,
         last_i    => hdmi_last,
         picture_i => hdmi_from_core(C_PICTURE),
         de_i      => hdmi_from_core(C_DE),
         field_i   => hdmi_from_core(C_FIELD),
         ref_o     => hdmi_ref,
         half_o    => hdmi_ref_half,
         target_o  => hdmi_genlock_target,
         band_o    => hdmi_genlock_band
      ); -- i_hdmi_genlock_ref

   i_hdmi_genlock : entity work.hdmi_genlock
      port map (
         clk_i     => hdmi_clk_i,
         rst_i     => hdmi_rst_i,
         enable_i  => hdmi_raw,
         htotal_i  => hdmi_htotal,
         target_i  => hdmi_genlock_target,
         band_i    => hdmi_genlock_band,
         hs_i      => hdmi_hs,
         vs_i      => hdmi_vs,
         de_i      => hdmi_de,
         ref_i     => hdmi_ref,
         half_i    => hdmi_ref_half,
         htotal_o  => hdmi_genlock_htotal,
         locked_o  => open,
         stretch_o => open
      ); -- i_hdmi_genlock

   -- Whatever the genlock does, the other modes keep their line length
   hdmi_ascal_htotal <= hdmi_genlock_htotal when hdmi_raw = '1' else hdmi_htotal;

   i_ascal : entity work.ascal
      generic map (
         MASK      => x"ff",
         RAMBASE   => (others => '0'),

         -- ascal needs an input buffer according to this formula: dx * dy * 3 bytes (RGB) per pixel and then rounded up
         -- to the next power of two
         RAMSIZE   => to_unsigned(2**f_log2(G_VGA_DX * G_VGA_DY * 3), 32),

         -- The scaler takes the input for interlaced as soon as i_fl changes, and for progressive again three
         -- fields after the last change. A core that leaves i_fl alone gets the same as with "false".
         INTER     => true,
         HEADER    => false,        -- Not needed: Used on MiSTer to read the sampled image back from the ARM side to do screenshots. The header provides informations such as image size.
         DOWNSCALE => false,        -- Not needed: We use ascal only to upscale
         DOWNSCALE_NN => true,      -- Not needed: true = remove logic
         BYTESWAP  => true,
         ADAPTIVE  => true,         -- Needed for advanced scanlines emulation in polyphase mode
         PALETTE   => false,        -- Not needed: Only useful for the framebuffer mode, where the scaler is used to upscale a framebuffer in RAM, without using the scaler input.
         PALETTE2  => false,        -- Not needed: Same, for framebuffer 256 colours mode.
         FRAC      => 6,            -- 2^value subpixels; MiSTer starts to settle on FRAC => 8, but this older version of ascal does not seem to support 8 (at C64 still at 6)
         OHRES     => 2048,         -- Maximum horizontal output resolution. (There is no parameter for vertical resolution.)
         IHRES     => 1024,         -- Size of a line buffer that only DOWNSCALE => true has: no limit for the input picture
         N_DW      => C_AVM_DATA_SIZE,
         N_AW      => C_AVM_ADDRESS_SIZE,
         N_BURST   => 128           -- 128 bytes per burst
      )
      port map (
         -- Input video
         i_r               => unsigned(video_red_i),        -- input
         i_g               => unsigned(video_green_i),      -- input
         i_b               => unsigned(video_blue_i),       -- input
         i_hs              => video_hs_i,                   -- input
         i_vs              => video_vs_i,                   -- input
         i_fl              => video_fl_i,                   -- input
         i_de              => not (video_hblank_i or video_vblank_i), -- input
         i_ce              => video_ce_i,                   -- input
         i_clk             => video_clk_i,                  -- input

         -- Output video
         o_r               => hdmi_red,                     -- output
         o_g               => hdmi_green,                   -- output
         o_b               => hdmi_blue,                    -- output
         o_hs              => hdmi_hs,                      -- output
         o_vs              => hdmi_vs,                      -- output
         o_de              => hdmi_de,                      -- output
         o_vbl             => open,                         -- output
         o_ce              => '1',                          -- input
         o_clk             => hdmi_clk_i,                   -- input

         -- Border colour R G B
         o_border          => X"000000",                    -- input

         -- Framebuffer mode
         o_fb_ena          => '0',                          -- input: do not use framebuffer mode
         o_fb_hsize        => 0,                            -- input
         o_fb_vsize        => 0,                            -- input
         o_fb_format       => "000101",                     -- input: 101=24bpp: 8-bit for R, G and B
         o_fb_base         => x"0000_0000",                 -- input
         o_fb_stride       => (others => '0'),              -- input

         -- Framebuffer palette in 8bpp mode
         pal1_clk          => '0',                          -- input
         pal1_dw           => x"000000000000",              -- input
         pal1_dr           => open,                         -- output
         pal1_a            => "0000000",                    -- input
         pal1_wr           => '0',                          -- input
         pal_n             => '0',                          -- input

         pal2_clk          => '0',                          -- input
         pal2_dw           => x"000000",                    -- input
         pal2_dr           => open,                         -- output
         pal2_a            => "00000000",                   -- input
         pal2_wr           => '0',                          -- input

         -- Low lag PLL tuning
         o_lltune          => open,                         -- output

         -- Input video parameters
         iauto             => '1',                          -- input
         himin             => 0,                            -- input
         himax             => 0,                            -- input
         vimin             => 0,                            -- input
         vimax             => 0,                            -- input

         -- Detected input image size
         i_hdmax           => video_hdmax_o,                -- output
         i_vdmax           => video_vdmax_o,                -- output

         -- Output video parameters
         run               => '1',                          -- input
         freeze            => '0',                          -- input
         mode              => qnice_ascal_mode_i,           -- input

         -- SYNC  |_________________________/"""""""""\_______|
         -- DE    |""""""""""""""""""\________________________|
         -- RGB   |    <#IMAGE#>      ^HDISP                  |
         --            ^HMIN   ^HMAX        ^HSSTART  ^HSEND  ^HTOTAL
         htotal            => hdmi_ascal_htotal,            -- input
         hsstart           => hdmi_hsstart,                 -- input
         hsend             => hdmi_hsend,                   -- input
         hdisp             => hdmi_hdisp,                   -- input
         vtotal            => hdmi_vtotal,                  -- input
         vsstart           => hdmi_vsstart,                 -- input
         vsend             => hdmi_vsend,                   -- input
         vdisp             => hdmi_vdisp,                   -- input
         hmin              => hdmi_hmin,                    -- input
         hmax              => hdmi_hmax,                    -- input
         vmin              => hdmi_vmin,                    -- input
         vmax              => hdmi_vmax,                    -- input

         -- Scaler format. 00=16bpp 565, 01=24bpp 10=32bpp
         format            => "01",                         -- input: 24bpp

         -- Polyphase filter coefficients: the firmware writes them (M2M/rom/filters.asm)
         poly_clk          => qnice_poly_clk_i,             -- input
         poly_dw           => qnice_poly_dw_i,              -- input
         poly_a            => qnice_poly_a_i,               -- input
         poly_wr           => qnice_poly_wr_i,              -- input

         -- Avalon Memory interface
         avl_clk           => hr_clk_i,                     -- input
         avl_waitrequest   => hr_wide_waitrequest,          -- input
         avl_readdata      => hr_wide_readdata,             -- input
         avl_readdatavalid => hr_wide_readdatavalid,        -- input
         avl_burstcount    => hr_wide_burstcount,           -- output
         avl_writedata     => hr_wide_writedata,            -- output
         avl_address       => hr_wide_address,              -- output
         avl_write         => hr_wide_write,                -- output
         avl_read          => hr_wide_read,                 -- output
         avl_byteenable    => hr_wide_byteenable,           -- output

         -- Asynchronous reset, active low
         reset_na          => reset_na                      -- input
      ); -- i_ascal

   i_avm_decrease : entity work.avm_decrease
      generic map (
         G_SLAVE_ADDRESS_SIZE  => C_AVM_ADDRESS_SIZE,
         G_SLAVE_DATA_SIZE     => C_AVM_DATA_SIZE,
         G_MASTER_ADDRESS_SIZE => 22,  -- 4 MWords = 8 MBytes: the size of the HyperRAM (R3). The SDRAM (R4, R5, R6) is bigger.
         G_MASTER_DATA_SIZE    => 16
      )
      port map (
         clk_i                 => hr_clk_i,
         rst_i                 => hr_rst_i,
         s_avm_write_i         => hr_wide_write,
         s_avm_read_i          => hr_wide_read,
         s_avm_address_i       => hr_wide_address,
         s_avm_writedata_i     => hr_wide_writedata,
         s_avm_byteenable_i    => hr_wide_byteenable,
         s_avm_burstcount_i    => hr_wide_burstcount,
         s_avm_readdata_o      => hr_wide_readdata,
         s_avm_readdatavalid_o => hr_wide_readdatavalid,
         s_avm_waitrequest_o   => hr_wide_waitrequest,
         m_avm_write_o         => hr_write_o,
         m_avm_read_o          => hr_read_o,
         m_avm_address_o       => hr_address_o(21 downto 0), -- MSB defaults to zero
         m_avm_writedata_o     => hr_writedata_o,
         m_avm_byteenable_o    => hr_byteenable_o,
         m_avm_burstcount_o    => hr_burstcount_o,
         m_avm_readdata_i      => hr_readdata_i,
         m_avm_readdatavalid_i => hr_readdatavalid_i,
         m_avm_waitrequest_i   => hr_waitrequest_i
      ); -- i_avm_decrease

   i_video_overlay : entity work.video_overlay
      generic  map (
         G_VGA_DX          => G_VGA_DX,  -- TBD
         G_VGA_DY          => G_VGA_DY,  -- TBD
         G_FONT_FILE       => G_FONT_FILE,
         G_FONT_DX         => G_FONT_DX,
         G_FONT_DY         => G_FONT_DY
      )
      port map (
         vga_clk_i         => hdmi_clk_i,
         vga_ce_i          => '1',
         vga_red_i         => std_logic_vector(hdmi_red),
         vga_green_i       => std_logic_vector(hdmi_green),
         vga_blue_i        => std_logic_vector(hdmi_blue),
         vga_hs_i          => hdmi_hs,
         vga_vs_i          => hdmi_vs,
         vga_de_i          => hdmi_de,
         vga_cfg_scaling_i => hdmi_osm_cfg_scaling_i,
         vga_cfg_shift_i   => hdmi_shift,
         vga_cfg_enable_i  => hdmi_osm_cfg_enable_i,
         vga_cfg_r15kHz_i  => '0',
         vga_cfg_xy_i      => hdmi_osm_cfg_xy_i,
         vga_cfg_dxdy_i    => hdmi_osm_cfg_dxdy_i,
         vga_vram_addr_o   => hdmi_osm_vram_addr_o,
         vga_vram_data_i   => hdmi_osm_vram_data_i,
         vga_ce_o          => open,
         vga_red_o         => hdmi_osm_red,
         vga_green_o       => hdmi_osm_green,
         vga_blue_o        => hdmi_osm_blue,
         vga_hs_o          => hdmi_osm_hs,
         vga_vs_o          => hdmi_osm_vs,
         vga_de_o          => hdmi_osm_de
      ); -- i_video_overlay

   i_vga_to_hdmi : entity work.vga_to_hdmi
      port map (
         select_44100 => '0',
         dvi          => hdmi_dvi_i,
         vic          => std_logic_vector(to_unsigned(hdmi_video_mode.CEA_CTA_VIC, 8)),
         aspect       => hdmi_video_mode.ASPECT,
         pix_rep      => hdmi_video_mode.PIXEL_REP,
         vs_pol       => hdmi_video_mode.V_POL,
         hs_pol       => hdmi_video_mode.H_POL,

         vga_rst      => hdmi_rst_i,
         vga_clk      => hdmi_clk_i,
         vga_vs       => hdmi_osm_vs,
         vga_hs       => hdmi_osm_hs,
         vga_de       => hdmi_osm_de,
         vga_r        => hdmi_osm_red,
         vga_g        => hdmi_osm_green,
         vga_b        => hdmi_osm_blue,

         -- PCM audio
         pcm_clk      => audio_clk_i,
         pcm_rst      => audio_rst_i,
         pcm_clken    => audio_pcm_clken,                           -- 1/256 = 48 kHz
         pcm_l        => std_logic_vector(audio_left_i),
         pcm_r        => std_logic_vector(audio_right_i),
         pcm_acr      => audio_pcm_acr,
         pcm_n        => audio_pcm_n,
         pcm_cts      => audio_pcm_cts,

         -- TMDS output (parallel)
         tmds         => hdmi_tmds
      ); -- i_vga_to_hdmi


   ---------------------------------------------------------------------------------------------
   -- tmds_clk (HDMI)
   ---------------------------------------------------------------------------------------------

   -- serialiser: in this design we use TMDS SelectIO outputs
   GEN_HDMI_DATA: for i in 0 to 2 generate
   begin
      I_HDMI_DATA: entity work.serialiser_10to1_selectio
      port map (
         rst     => hdmi_rst_i,
         clk     => hdmi_clk_i,
         clk_x5  => tmds_clk_i,
         d       => hdmi_tmds(i),
         out_p   => tmds_data_p_o(i),
         out_n   => tmds_data_n_o(i)
      ); -- I_HDMI_DATA: entity work.serialiser_10to1_selectio
   end generate GEN_HDMI_DATA;

   GEN_HDMI_CLK: entity work.serialiser_10to1_selectio
   port map (
         rst     => hdmi_rst_i,
         clk     => hdmi_clk_i,
         clk_x5  => tmds_clk_i,
         d       => "0000011111",
         out_p   => tmds_clk_p_o,
         out_n   => tmds_clk_n_o
      ); -- GEN_HDMI_CLK

end architecture synthesis;
