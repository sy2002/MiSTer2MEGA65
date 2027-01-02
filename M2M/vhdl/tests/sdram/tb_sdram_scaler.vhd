----------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: the HDMI scaler with its frame buffer in the SDRAM, as on the boards R4, R5 and R6
--
--    picture -> ascal -> avm_decrease -> sdram -> model of the chip, and back -> picture
--
-- The core sends a picture in which each pixel tells its column and its line. The bench checks each
-- pixel at the HDMI side of the scaler. Two sizes:
--
--    G_MODE = 0       128 x 24 pixels, shown as they are. The bench presses reset G_RESETS times,
--                     each time at another moment of a write request of the scaler, and the picture
--                     has to come back.
--    G_MODE = 1 to 7  a picture of 720 pixels per line in one of the HDMI modes. A line that comes too
--                     late from the memory shows wrong pixels, and the bench counts them in G_PICTURES
--                     pictures. G_31KHZ = false is the picture of the demo core: 288 lines with 15 kHz.
--                     G_31KHZ = true is one of 576 lines, all of them 50 times per second.
--
-- It also checks that the scaler stays within the limits of sdram.vhd: a write burst has no gaps, no
-- burst leaves its page of 1024 words, and no burst has more than 252 words.
--
-- The last line of the output holds all counters. run.py judges them.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_sdram_scaler is
   generic (
      G_MODE       : natural range 0 to 7 := 0;       -- 1 = 720p50, 2 = 720p60, 3 = 576p50, 4 = 800x600p60, 5 = 720p59.94,
                                                      -- 6 = 480p59.94, 7 = 576p50 for displays with 5:4
      G_31KHZ      : boolean  := false;
      G_PICTURES   : positive := 3;
      G_RESETS     : natural  := 32;
      G_STEP       : positive := 5;                   -- clocks between the moments of the resets
      G_DPL_NS     : natural  := 12                   -- see sdram_model.vhd
   );
end entity tb_sdram_scaler;

architecture simulation of tb_sdram_scaler is

   -- The HDMI modes as in video_modes_pkg.vhd, and the window with a picture of 4:3
   type mode_t is record
      period                     : time;
      h_pixels, h_fp, h_pulse, h_bp : natural;
      v_pixels, v_fp, v_pulse, v_bp : natural;
      dx, dy                     : natural;
   end record mode_t;
   type modes_t is array (0 to 7) of mode_t;
   constant C_MODES : modes_t := (
      0 => (37000 ps,  160,   8,  16,  16,   30, 2, 3,  5,  128,  24),
      1 => (13468 ps, 1280, 440,  40, 220,  720, 5, 5, 20,  960, 720),
      2 => (13468 ps, 1280, 110,  40, 220,  720, 5, 5, 20,  960, 720),
      3 => (37037 ps,  720,  12,  64,  68,  576, 5, 5, 39,  720, 576),
      4 => (25000 ps,  800,  40, 128,  88,  600, 1, 4, 23,  800, 600),
      5 => (13483 ps, 1280, 110,  40, 220,  720, 5, 5, 20,  960, 720),
      6 => (37037 ps,  720,  16,  62,  60,  480, 9, 6, 30,  720, 480),
      7 => (37037 ps,  720,  12,  64,  68,  576, 5, 5, 39,  720, 540));
   constant C_MODE         : mode_t := C_MODES(G_MODE);

   function pick(full, small : natural) return natural is
   begin
      if G_MODE = 0 then
         return small;
      end if;
      return full;
   end function pick;

   function pick_source(fast, demo : natural) return natural is
   begin
      if G_31KHZ then
         return fast;
      end if;
      return demo;
   end function pick_source;

   constant C_HR_PERIOD    : time := 10 ns;           -- clock of the scaler's memory side and the SDRAM
   constant C_VIDEO_PERIOD : time := 37037 ps;       -- two of them are a pixel of the demo core
   constant C_OUT_DELAY    : time := 4 ns;            -- the way to the chip and back, as in tb_sdram.vhd
   constant C_IN_DELAY     : time := 2 ns;

   -- The picture of the core
   constant C_DX           : natural := pick(720, 128);
   constant C_DY           : natural := pick(pick_source(576, 288), 24);
   constant C_HTOTAL       : natural := pick(864, 160);
   constant C_VTOTAL       : natural := pick(pick_source(625, 313), 32);
   constant C_CE           : natural := pick(pick_source(1, 2), 1);       -- clocks per pixel

   -- The place of the window at the HDMI side
   constant C_OUT_HMIN     : natural := (C_MODE.h_pixels - C_MODE.dx) / 2;
   constant C_OUT_VMIN     : natural := (C_MODE.v_pixels - C_MODE.dy) / 2;

   signal running       : boolean   := true;
   signal hr_clk        : std_logic := '0';
   signal hr_rst        : std_logic := '1';
   signal reset_na      : std_logic;
   signal video_clk     : std_logic := '1';
   signal hdmi_clk      : std_logic := '1';

   signal video_r, video_g, video_b    : unsigned(7 downto 0) := (others => '0');
   signal video_hs, video_vs, video_de : std_logic := '0';
   signal video_ce      : std_logic := '1';
   signal hdmi_r, hdmi_g, hdmi_b       : unsigned(7 downto 0);
   signal hdmi_vs, hdmi_de             : std_logic;

   signal wide_write, wide_read, wide_readdatavalid, wide_waitrequest : std_logic;
   signal wide_address                  : std_logic_vector(18 downto 0);
   signal wide_writedata, wide_readdata : std_logic_vector(127 downto 0);
   signal wide_byteenable               : std_logic_vector(15 downto 0);
   signal wide_burstcount               : std_logic_vector(7 downto 0);

   signal hr_write, hr_read, hr_readdatavalid, hr_waitrequest : std_logic;
   signal hr_address    : std_logic_vector(31 downto 0) := (others => '0');
   signal hr_writedata, hr_readdata     : std_logic_vector(15 downto 0);
   signal hr_byteenable : std_logic_vector(1 downto 0);
   signal hr_burstcount : std_logic_vector(7 downto 0);

   -- The scaler writes before it has seen a picture. Its address and data have no value then, where
   -- the registers of the FPGA start at 0.
   signal hr_address_01   : std_logic_vector(31 downto 0);
   signal hr_writedata_01 : std_logic_vector(15 downto 0);

   -- At the FPGA, and the same lines at the chip
   signal f_clk, f_cke, f_cs_n, f_ras_n, f_cas_n, f_we_n, f_dqmh, f_dqml : std_logic;
   signal f_a           : std_logic_vector(12 downto 0);
   signal f_ba          : std_logic_vector(1 downto 0);
   signal f_dq_out, f_dq_oe_n, f_dq, f_dq_in : std_logic_vector(15 downto 0);
   signal c_clk, c_cke, c_cs_n, c_ras_n, c_cas_n, c_we_n : std_logic := '0';
   signal c_a           : std_logic_vector(12 downto 0);
   signal c_ba          : std_logic_vector(1 downto 0);
   signal c_dqm         : std_logic_vector(1 downto 0);
   signal c_dq          : std_logic_vector(15 downto 0);

   signal violations, refreshes, writes, reads : natural;

   signal frames        : natural := 0;               -- pictures at the HDMI side
   signal pictures      : natural := 0;               -- those without a wrong pixel
   signal wrong         : natural := 0;               -- wrong pixels in the last picture
   signal limits        : natural := 0;               -- requests beyond the limits of sdram.vhd
   signal clocks, busy  : natural := 0;               -- clocks of the memory, and those with work

   function to_sl(b : boolean) return std_logic is
   begin
      if b then
         return '1';
      end if;
      return '0';
   end function to_sl;

begin

   hr_clk    <= not hr_clk    after C_HR_PERIOD/2    when running;
   video_clk <= not video_clk after C_VIDEO_PERIOD/2 when running;
   hdmi_clk  <= not hdmi_clk  after C_MODE.period/2  when running;

   reset_na  <= not hr_rst;

   -------------------------------------------------------------------------------------------------
   -- Picture of the core: red and the upper half of blue hold the column, green and the lower half
   -- of blue hold the line. Both count from 1, because the border is black.
   -------------------------------------------------------------------------------------------------

   video_proc : process (video_clk)
      variable x : natural range 0 to C_HTOTAL-1 := 0;
      variable y : natural range 0 to C_VTOTAL-1 := C_DY;
      variable c : natural range 0 to C_CE-1 := 0;
   begin
      if rising_edge(video_clk) then
         c        := (c + 1) mod C_CE;
         video_ce <= to_sl(c = 0);
      end if;
      if rising_edge(video_clk) and video_ce = '1' then
         if x < C_HTOTAL-1 then
            x := x + 1;
         else
            x := 0;
            y := (y + 1) mod C_VTOTAL;
         end if;
         video_r  <= to_unsigned((x + 1) mod 256, 8);
         video_g  <= to_unsigned((y + 1) mod 256, 8);
         video_b  <= to_unsigned((x + 1) / 256, 4) & to_unsigned((y + 1) / 256, 4);
         video_de <= to_sl(x < C_DX and y < C_DY);
         video_hs <= to_sl(x >= C_DX+8 and x < C_DX+20);
         video_vs <= to_sl(y >= C_DY+3 and y < C_DY+5);
      end if;
   end process video_proc;

   -------------------------------------------------------------------------------------------------
   -- The scaler, configured as in digital_pipeline.vhd
   -------------------------------------------------------------------------------------------------

   ascal_inst : entity work.ascal
      generic map (
         MASK         => x"ff",
         RAMBASE      => (others => '0'),
         RAMSIZE      => to_unsigned(pick(2**21, 2**14), 32),
         INTER        => true,
         HEADER       => false,
         DOWNSCALE    => false,
         DOWNSCALE_NN => true,
         BYTESWAP     => true,
         ADAPTIVE     => true,
         PALETTE      => false,
         PALETTE2     => false,
         FRAC         => 6,
         OHRES        => 2048,
         IHRES        => 1024,
         N_DW         => 128,
         N_AW         => 19,
         N_BURST      => 128
      )
      port map (
         i_r               => video_r,
         i_g               => video_g,
         i_b               => video_b,
         i_hs              => video_hs,
         i_vs              => video_vs,
         i_fl              => '0',                    -- a progressive picture
         i_de              => video_de,
         i_ce              => video_ce,
         i_clk             => video_clk,
         o_r               => hdmi_r,
         o_g               => hdmi_g,
         o_b               => hdmi_b,
         o_hs              => open,
         o_vs              => hdmi_vs,
         o_de              => hdmi_de,
         o_vbl             => open,
         o_brd             => open,
         o_ce              => '1',
         o_clk             => hdmi_clk,
         o_lltune          => open,
         i_hdmax           => open,
         i_vdmax           => open,
         mode              => "00000",                -- nearest pixel, one frame buffer
         htotal            => C_MODE.h_pixels + C_MODE.h_fp + C_MODE.h_pulse + C_MODE.h_bp,
         hsstart           => C_MODE.h_pixels + C_MODE.h_fp,
         hsend             => C_MODE.h_pixels + C_MODE.h_fp + C_MODE.h_pulse,
         hdisp             => C_MODE.h_pixels,
         hmin              => C_OUT_HMIN,
         hmax              => C_OUT_HMIN + C_MODE.dx - 1,
         vtotal            => C_MODE.v_pixels + C_MODE.v_fp + C_MODE.v_pulse + C_MODE.v_bp,
         vsstart           => C_MODE.v_pixels + C_MODE.v_fp,
         vsend             => C_MODE.v_pixels + C_MODE.v_fp + C_MODE.v_pulse,
         vdisp             => C_MODE.v_pixels,
         vmin              => C_OUT_VMIN,
         vmax              => C_OUT_VMIN + C_MODE.dy - 1,
         format            => "01",
         poly_clk          => '0',
         poly_dw           => (others => '0'),
         poly_a            => (others => '0'),
         poly_wr           => '0',
         avl_clk           => hr_clk,
         avl_waitrequest   => wide_waitrequest,
         avl_readdata      => wide_readdata,
         avl_readdatavalid => wide_readdatavalid,
         avl_burstcount    => wide_burstcount,
         avl_writedata     => wide_writedata,
         avl_address       => wide_address,
         avl_write         => wide_write,
         avl_read          => wide_read,
         avl_byteenable    => wide_byteenable,
         reset_na          => reset_na
      ); -- ascal_inst

   avm_decrease_inst : entity work.avm_decrease
      generic map (
         G_SLAVE_ADDRESS_SIZE  => 19,
         G_SLAVE_DATA_SIZE     => 128,
         G_MASTER_ADDRESS_SIZE => 22,
         G_MASTER_DATA_SIZE    => 16
      )
      port map (
         clk_i                 => hr_clk,
         rst_i                 => hr_rst,
         s_avm_write_i         => wide_write,
         s_avm_read_i          => wide_read,
         s_avm_address_i       => wide_address,
         s_avm_writedata_i     => wide_writedata,
         s_avm_byteenable_i    => wide_byteenable,
         s_avm_burstcount_i    => wide_burstcount,
         s_avm_readdata_o      => wide_readdata,
         s_avm_readdatavalid_o => wide_readdatavalid,
         s_avm_waitrequest_o   => wide_waitrequest,
         m_avm_write_o         => hr_write,
         m_avm_read_o          => hr_read,
         m_avm_address_o       => hr_address(21 downto 0),
         m_avm_writedata_o     => hr_writedata,
         m_avm_byteenable_o    => hr_byteenable,
         m_avm_burstcount_o    => hr_burstcount,
         m_avm_readdata_i      => hr_readdata,
         m_avm_readdatavalid_i => hr_readdatavalid,
         m_avm_waitrequest_i   => hr_waitrequest
      ); -- avm_decrease_inst

   -------------------------------------------------------------------------------------------------
   -- The SDRAM: controller, wires, chip
   -------------------------------------------------------------------------------------------------

   hr_address_01   <= to_01(hr_address);
   hr_writedata_01 <= to_01(hr_writedata);

   sdram_inst : entity work.sdram
      generic map (
         G_CLOCK_SPEED_MHZ => 100
      )
      port map (
         clk_i               => hr_clk,
         rst_i               => hr_rst,
         avm_waitrequest_o   => hr_waitrequest,
         avm_write_i         => hr_write,
         avm_read_i          => hr_read,
         avm_address_i       => hr_address_01,
         avm_writedata_i     => hr_writedata_01,
         avm_byteenable_i    => hr_byteenable,
         avm_burstcount_i    => hr_burstcount,
         avm_readdata_o      => hr_readdata,
         avm_readdatavalid_o => hr_readdatavalid,
         sdram_a_o           => f_a,
         sdram_ba_o          => f_ba,
         sdram_cas_n_o       => f_cas_n,
         sdram_cke_o         => f_cke,
         sdram_clk_o         => f_clk,
         sdram_cs_n_o        => f_cs_n,
         sdram_dq_in_i       => f_dq_in,
         sdram_dqmh_o        => f_dqmh,
         sdram_dqml_o        => f_dqml,
         sdram_dq_oe_n_o     => f_dq_oe_n,
         sdram_dq_out_o      => f_dq_out,
         sdram_ras_n_o       => f_ras_n,
         sdram_we_n_o        => f_we_n
      ); -- sdram_inst

   c_clk   <= transport f_clk   after C_OUT_DELAY;
   c_cke   <= transport f_cke   after C_OUT_DELAY;
   c_cs_n  <= transport f_cs_n  after C_OUT_DELAY;
   c_ras_n <= transport f_ras_n after C_OUT_DELAY;
   c_cas_n <= transport f_cas_n after C_OUT_DELAY;
   c_we_n  <= transport f_we_n  after C_OUT_DELAY;
   c_a     <= transport f_a     after C_OUT_DELAY;
   c_ba    <= transport f_ba    after C_OUT_DELAY;
   c_dqm   <= transport f_dqmh & f_dqml after C_OUT_DELAY;

   dq_gen : for i in 0 to 15 generate
      f_dq(i) <= f_dq_out(i) when f_dq_oe_n(i) = '0' else 'Z';
   end generate dq_gen;
   c_dq    <= transport f_dq    after C_OUT_DELAY;
   f_dq_in <= transport c_dq    after C_IN_DELAY;

   sdram_model_inst : entity work.sdram_model
      generic map (
         G_SLOTS      => pick(1024, 8),               -- all of the frame buffer
         G_T_DPL      => G_DPL_NS * 1 ns
      )
      port map (
         clk_i        => c_clk,
         cke_i        => c_cke,
         cs_n_i       => c_cs_n,
         ras_n_i      => c_ras_n,
         cas_n_i      => c_cas_n,
         we_n_i       => c_we_n,
         ba_i         => c_ba,
         a_i          => c_a,
         dqm_i        => c_dqm,
         dq_io        => c_dq,
         violations_o => violations,
         refreshes_o  => refreshes,
         writes_o     => writes,
         reads_o      => reads
      ); -- sdram_model_inst

   -------------------------------------------------------------------------------------------------
   -- Checker: the limits of sdram.vhd
   -------------------------------------------------------------------------------------------------

   limits_proc : process (hr_clk)
      variable left   : natural := 0;                 -- words of a write burst that are still to come
      variable length : natural;
   begin
      if rising_edge(hr_clk) then
         clocks <= clocks + 1;
         if hr_waitrequest /= '0' or hr_write = '1' or hr_read = '1' then
            busy <= busy + 1;
         end if;
         if hr_rst = '1' then
            left := 0;
         elsif left > 0 then
            if hr_write /= '1' or hr_waitrequest /= '0' then
               limits <= limits + 1;
               report "A write burst has a gap";
            end if;
            left := left - 1;
         elsif (hr_write = '1' or hr_read = '1') and hr_waitrequest = '0' then
            length := to_integer(unsigned(hr_burstcount));
            if to_integer(unsigned(hr_address_01(9 downto 0))) + length > 1024 then
               limits <= limits + 1;
               report "A burst leaves its page";
            end if;
            if length = 0 or length > 252 then
               limits <= limits + 1;
               report "A burst of " & integer'image(length) & " words";
            end if;
            if hr_write = '1' then
               left := length - 1;
            end if;
         end if;
      end if;
   end process limits_proc;

   -------------------------------------------------------------------------------------------------
   -- Checker: the HDMI picture, pixel by pixel
   -------------------------------------------------------------------------------------------------

   picture_proc : process (hdmi_clk)
      variable x, y             : natural := 0;
      variable errors           : natural := 1;       -- the first picture is not complete
      variable last_vs, last_de : std_logic := '0';
      variable column, line     : natural;

      -- A scaled picture may show the neighbor
      function near(value, position, size, out_size : natural) return boolean is
         constant C_EXPECTED : integer := position * size / out_size + 1;
      begin
         if size = out_size then
            return value = C_EXPECTED;
         end if;
         return abs(value - C_EXPECTED) <= 1;
      end function near;
   begin
      if rising_edge(hdmi_clk) then
         if hdmi_de = '1' then
            column := to_integer(hdmi_b(7 downto 4) & hdmi_r);
            line   := to_integer(hdmi_b(3 downto 0) & hdmi_g);
            if x >= C_OUT_HMIN and x < C_OUT_HMIN + C_MODE.dx and y >= C_OUT_VMIN and y < C_OUT_VMIN + C_MODE.dy then
               if is_x(hdmi_r) or is_x(hdmi_g) or is_x(hdmi_b)
                  or not near(column, x - C_OUT_HMIN, C_DX, C_MODE.dx)
                  or not near(line,   y - C_OUT_VMIN, C_DY, C_MODE.dy) then
                  errors := errors + 1;
               end if;
            elsif column /= 0 or line /= 0 then
               errors := errors + 1;
            end if;
            x := x + 1;
         elsif last_de = '1' then
            if x /= C_MODE.h_pixels then
               errors := errors + 1;
            end if;
            x := 0;
            y := y + 1;
         end if;
         if hdmi_vs = '1' and last_vs = '0' then
            if errors = 0 and y = C_MODE.v_pixels then
               pictures <= pictures + 1;
            end if;
            wrong  <= errors;
            frames <= frames + 1;
            y      := 0;
            errors := 0;
         end if;
         last_vs := hdmi_vs;
         last_de := hdmi_de;
      end if;
   end process picture_proc;

   -------------------------------------------------------------------------------------------------
   -- The start, and the reset button
   -------------------------------------------------------------------------------------------------

   main_proc : process
      variable hits, dark, late : natural := 0;
      variable seen             : natural;
      variable steady_load, steady_refresh : natural;
      variable first_clock, first_busy, first_refresh : natural;
   begin
      wait for 20*C_VIDEO_PERIOD;
      wait until rising_edge(hr_clk);
      hr_rst <= '0';

      -- The scaler has to see two pictures of the core before its own are complete
      wait until frames = pick(3, 8);
      first_clock   := clocks;
      first_busy    := busy;
      first_refresh := refreshes;
      for i in 1 to G_PICTURES loop
         wait until frames'event;
         late := late + wrong;
      end loop;
      steady_load    := (busy - first_busy) / ((clocks - first_clock) / 100);
      steady_refresh := (clocks - first_clock) / (refreshes - first_refresh);

      for i in 0 to G_RESETS-1 loop
         if wide_write = '1' then
            wait until wide_write = '0' for 100 us;
         end if;
         wait until wide_write = '1' for 400 us;
         assert wide_write = '1' report "The scaler does not write any more" severity failure;
         for c in 1 to i * G_STEP loop
            wait until rising_edge(hr_clk);
         end loop;
         if wide_write = '1' then
            hits := hits + 1;
         end if;

         -- As in the framework: the reset of the scaler and of the memory begins at any time and
         -- ends with a clock edge. The button gives at least 50 ms.
         wait for 3 ns;
         hr_rst <= '1';
         for c in 1 to 300 loop
            wait until rising_edge(hr_clk);
         end loop;
         hr_rst <= '0';

         -- Two pictures: the first one may have begun before the reset
         seen := pictures;
         wait until pictures >= seen + 2 for 2 ms;
         if pictures < seen + 2 then
            dark := dark + 1;
            report "The picture does not come back after reset " & integer'image(i);
         end if;
      end loop;

      report "COUNTERS violations=" & integer'image(violations) &
         " limits="         & integer'image(limits)         &
         " wrong="          & integer'image((late + G_PICTURES - 1) / G_PICTURES) &
         " dark="           & integer'image(dark)           &
         " hits="           & integer'image(hits)           &
         " pictures="       & integer'image(pictures)       &
         " writes="         & integer'image(writes)         &
         " reads="          & integer'image(reads)          &
         " load_percent="   & integer'image(steady_load)    &
         " refresh_clocks=" & integer'image(steady_refresh);
      running <= false;
      wait;
   end process main_proc;

end architecture simulation;
