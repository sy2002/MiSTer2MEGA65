----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: a raw mode from the video ports of framework.vhd to the picture on HDMI
--
-- The real framework.vhd, av_pipeline.vhd, crop.vhd, digital_pipeline.vhd, genlock and scaler, with a
-- model of the frame buffer. There are two sets of phases:
--
--    * the small set, for which test_genlock_picture.py makes the HDMI mode small and scales the times
--      with it. A millisecond of the genlock is only 2160 pixel clocks there, and an HDMI frame has 18000.
--    * the real set, with the real timing of the HDMI modes, a core with lines of about 64 us and a frame
--      buffer that is as slow as the HyperRAM. A frame takes a minute.
--
-- The red channel of a pixel holds the number of its line, the green one the number of the picture (or of
-- the field), both modulo 256. The bench runs through the phases G_FIRST to G_LAST and prints a line for
-- each HDMI frame:
--
--    FRAME phase=<n> rows=<red>:<green>,... clocks=<length in pixel clocks> longest=<longest line>
--          behind=<ns> before=<ns>
--
-- behind: the shortest time from the moment in which the core has written a part of the frame buffer to the
-- moment in which the scaler reads it. before: the shortest time from there to the next write.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;
use std.textio.all;

library work;
use work.video_modes_pkg.all;

entity tb_genlock_picture is
   generic (
      G_FIRST        : natural  := 0;       -- the phases that run
      G_LAST         : natural  := 4;
      G_HDMI_PS      : positive := 30000;   -- period of the pixel clock in ps
      G_VIDEO_CLOCKS : positive := 2;       -- a pixel of the core in pixel clocks of HDMI
      G_HR_PS        : positive := 15000;   -- period of the memory clock in ps
      G_LATENCY      : natural  := 10;      -- clocks before the memory answers a read
      G_START        : natural  := 0        -- the core starts so many pixel clocks after HDMI
   );
end entity tb_genlock_picture;

architecture simulation of tb_genlock_picture is

   type phase_t is record
      mode   : video_mode_type;
      htotal : natural;                       -- pixels of a line
      dx     : natural;                       -- visible pixels
      lines0 : natural;                       -- lines of a picture, or of the fields with video_fl_i = '0'
      lines1 : natural;                       -- lines of the fields with '1', 0: not interlaced
      dy     : natural;                       -- visible lines
      zoom   : std_logic;
      window : std_logic;
      size   : std_logic_vector(1 downto 0);
      frames : natural;                       -- HDMI frames
   end record phase_t;

   type phases_t is array(natural range <>) of phase_t;

   constant C_PHASES : phases_t := (
      -- 0: not a raw mode
      (C_VIDEO_HDMI_16_9_50,      119,  64, 76,  0, 64, '0', '0', "00",  6),
      -- 1: raw mode, the picture fills the frame
      (C_VIDEO_HDMI_16_9_50_RAW,  119,  64, 76,  0, 64, '0', '0', "00",  8),
      -- 2: interlaced. Both fields together have 96 lines, as many as the frame has rows.
      (C_VIDEO_HDMI_16_9_50_RAW,  120,  64, 75, 76, 48, '0', '0', "00", 10),
      -- 3: zoom-in that cuts off many lines at the top (window 0)
      (C_VIDEO_HDMI_16_9_50_RAW,  119,  64, 76,  0, 64, '1', '0', "00", 12),
      -- 4: a small picture in the middle of the frame (window 1, size 1): the HDMI side reads it much
      --    faster than the core writes it
      (C_VIDEO_HDMI_16_9_50_RAW,  164,  64, 55,  0, 46, '1', '1', "01", 13),
      -- The real set. A phase has the frames that the genlock needs from its start, the 3 that the test checks
      -- and 2 to spare, together 10 in 480p and 11 in 720p. The genlock needs:
      --    3 frames until it has measured the distance for the first time and can change the next frame,
      --    1 frame in 480p, 2 in 720p: the first distance (REAL in test_genlock_picture.py) is up to 2500 pixel
      --      clocks above the target. This is inside of the band, where the genlock adds nothing. So the
      --      distance shrinks by what a frame of the core is longer: 858 pixel clocks in 480p, 1236 in 720p,
      --    1 frame that it makes longer by a part of this difference. All frames after it have the final length.
      -- 5: the picture for a 5:4 display, which leaves some rows free
      (C_VIDEO_HDMI_5_4_5994_RAW, 429, 320, 263, 0, 240, '0', '0', "00", 10),
      -- 6: interlaced, 480 lines on 480 rows
      (C_VIDEO_HDMI_720_5994_RAW, 429, 320, 262, 263, 240, '0', '0', "00", 10),
      -- 7: zoom-in that cuts off many lines at the top
      (C_VIDEO_HDMI_720_5994_RAW, 429, 320, 263, 0, 240, '1', '0', "00", 10),
      -- 8: a small picture in the middle of the frame
      (C_VIDEO_HDMI_720_5994_RAW, 429, 320, 263, 0, 240, '1', '1', "01", 10),
      -- 9: 720p
      (C_VIDEO_HDMI_16_9_5994_RAW, 394, 320, 262, 0, 240, '0', '0', "00", 11));

   signal video_clk  : std_logic := '0';
   signal hdmi_clk   : std_logic := '0';
   signal hr_clk     : std_logic := '0';
   signal rst        : std_logic := '1';

   signal phase      : natural range C_PHASES'range := G_FIRST;
   signal field      : std_logic := '0';

   signal ce         : std_logic := '0';       -- '1' as soon as the core sends pictures
   signal hblank     : std_logic := '1';
   signal vblank     : std_logic := '1';
   signal hs         : std_logic := '0';
   signal vs         : std_logic := '0';
   signal red        : std_logic_vector(7 downto 0) := (others => '0');
   signal green      : std_logic_vector(7 downto 0) := (others => '0');

   signal readdata      : std_logic_vector(15 downto 0) := (others => '0');
   signal readdatavalid : std_logic := '0';
   signal waitrequest   : std_logic := '0';

   signal behind        : time := 1 sec;
   signal before        : time := 1 sec;
   signal frame_done    : boolean := false;     -- toggles after each HDMI frame

begin

   i_box : entity work.framework_box;

   video_clk <= not video_clk after G_VIDEO_CLOCKS * (G_HDMI_PS * 1 ps) / 2;
   hdmi_clk  <= not hdmi_clk  after (G_HDMI_PS * 1 ps) / 2;
   hr_clk    <= not hr_clk    after (G_HR_PS * 1 ps) / 2;
   rst       <= '0' after 500 ns;

   -- What the core sends. A field with the flag '0' holds the lines 0, 2, 4 and so on, one with '1' the
   -- lines 1, 3, 5. The vsync comes four lines after the picture, and the flag changes with it.
   p_video : process
      variable ph       : phase_t;
      variable lines    : natural;
      variable step     : natural;
      variable pictures : natural := 0;
   begin
      if now = 0 ns then
         wait for G_START * (G_HDMI_PS * 1 ps);
         ce <= '1';
      end if;
      ph    := C_PHASES(phase);
      lines := ph.lines0;
      step  := 1;
      if ph.lines1 /= 0 then
         step := 2;
         if field = '1' then
            lines := ph.lines1;
         end if;
      end if;
      for y in 0 to lines - 1 loop
         for x in 0 to ph.htotal - 1 loop
            wait until falling_edge(video_clk);
            hblank <= '1' when x >= ph.dx else '0';
            vblank <= '1' when y >= ph.dy else '0';
            hs     <= '1' when x >= ph.dx + 8 and x < ph.dx + 16 else '0';
            vs     <= '1' when y >= ph.dy + 4 and y < ph.dy + 6 else '0';
            red    <= std_logic_vector(to_unsigned(step * y mod 256, 8));
            if step = 2 and field = '1' then
               red <= std_logic_vector(to_unsigned((2 * y + 1) mod 256, 8));
            end if;
            green  <= std_logic_vector(to_unsigned(pictures mod 256, 8));
            if y = ph.dy + 4 and x = 0 then
               field <= not field when C_PHASES(phase).lines1 /= 0 else '0';
            end if;
         end loop;
      end loop;
      pictures := pictures + 1;
   end process p_video;

   p_drive : process (all)
   begin
      <<signal .tb_genlock_picture.i_box.video_clk_i    : std_logic>> <= force video_clk;
      <<signal .tb_genlock_picture.i_box.video_rst_i    : std_logic>> <= force rst;
      <<signal .tb_genlock_picture.i_box.video_ce_i     : std_logic>> <= force ce;
      <<signal .tb_genlock_picture.i_box.video_hblank_i : std_logic>> <= force hblank;
      <<signal .tb_genlock_picture.i_box.video_vblank_i : std_logic>> <= force vblank;
      <<signal .tb_genlock_picture.i_box.video_hs_i     : std_logic>> <= force hs;
      <<signal .tb_genlock_picture.i_box.video_vs_i     : std_logic>> <= force vs;
      <<signal .tb_genlock_picture.i_box.video_fl_i     : std_logic>> <= force field;
      <<signal .tb_genlock_picture.i_box.video_red_i    : std_logic_vector(7 downto 0)>> <= force red;
      <<signal .tb_genlock_picture.i_box.video_green_i  : std_logic_vector(7 downto 0)>> <= force green;

      <<signal .tb_genlock_picture.i_box.qnice_video_mode_i     : video_mode_type>> <= force C_PHASES(phase).mode;
      <<signal .tb_genlock_picture.i_box.qnice_zoom_crop_i      : std_logic>> <= force C_PHASES(phase).zoom;
      <<signal .tb_genlock_picture.i_box.qnice_zoom_window_i    : std_logic>> <= force C_PHASES(phase).window;
      <<signal .tb_genlock_picture.i_box.qnice_hdmi_view_size_i : std_logic_vector(1 downto 0)>> <= force C_PHASES(phase).size;

      -- instead of the clock generators, the arbiter and QNICE, which are empty here
      <<signal .tb_genlock_picture.i_box.i_framework.hdmi_clk             : std_logic>> <= force hdmi_clk;
      <<signal .tb_genlock_picture.i_box.i_framework.hdmi_rst             : std_logic>> <= force rst;
      <<signal .tb_genlock_picture.i_box.i_framework.qnice_clk            : std_logic>> <= force video_clk;
      <<signal .tb_genlock_picture.i_box.i_framework.hr_clk               : std_logic>> <= force hr_clk;
      <<signal .tb_genlock_picture.i_box.i_framework.hr_rst               : std_logic>> <= force rst;
      <<signal .tb_genlock_picture.i_box.i_framework.hr_dig_readdata      : std_logic_vector(15 downto 0)>> <= force readdata;
      <<signal .tb_genlock_picture.i_box.i_framework.hr_dig_readdatavalid : std_logic>> <= force readdatavalid;
      <<signal .tb_genlock_picture.i_box.i_framework.hr_dig_waitrequest   : std_logic>> <= force waitrequest;
      -- the scaler takes the nearest pixel, without a filter
      <<signal .tb_genlock_picture.i_box.i_framework.qnice_ascal_mode     : std_logic_vector(4 downto 0)>> <= force "00000";
   end process p_drive;

   -- The frame buffer: 16 bits per clock, like the HyperRAM. It answers a read after G_LATENCY clocks, and
   -- it takes a write after half of that. The bursts of the scaler have 64 words.
   p_memory : process (hr_clk)
      alias write      is <<signal .tb_genlock_picture.i_box.i_framework.hr_dig_write      : std_logic>>;
      alias read       is <<signal .tb_genlock_picture.i_box.i_framework.hr_dig_read       : std_logic>>;
      alias address    is <<signal .tb_genlock_picture.i_box.i_framework.hr_dig_address    : std_logic_vector(31 downto 0)>>;
      alias writedata  is <<signal .tb_genlock_picture.i_box.i_framework.hr_dig_writedata  : std_logic_vector(15 downto 0)>>;
      alias burstcount is <<signal .tb_genlock_picture.i_box.i_framework.hr_dig_burstcount : std_logic_vector(7 downto 0)>>;
      constant C_WORDS : natural := 2**20;
      type memory_t is array(0 to C_WORDS - 1) of natural range 0 to 2**16 - 1;
      type times_t is array(0 to C_WORDS / 64 - 1) of time;
      variable memory  : memory_t := (others => 0);
      variable written : times_t  := (others => 0 ns);
      variable fetched : times_t  := (others => 0 ns);
      variable w_addr  : natural := 0;
      variable w_left  : natural := 0;
      variable r_addr  : natural := 0;
      variable r_left  : natural := 0;
      variable delay   : natural := 0;
      variable frame   : boolean := false;
   begin
      if rising_edge(hr_clk) then
         if frame /= frame_done then
            frame  := frame_done;
            behind <= 1 sec;
            before <= 1 sec;
         end if;
         readdatavalid <= '0' after 1 ns;
         if delay > 0 then
            delay := delay - 1;
            if delay = 0 and r_left = 0 then
               waitrequest <= '0' after 1 ns;
            end if;
         elsif r_left > 0 then
            readdata      <= std_logic_vector(to_unsigned(memory(r_addr), 16)) after 1 ns;
            readdatavalid <= '1' after 1 ns;
            r_addr        := (r_addr + 1) mod C_WORDS;
            r_left        := r_left - 1;
            if r_left = 0 then
               waitrequest <= '0' after 1 ns;
            end if;
         elsif waitrequest = '0' and rst = '0' then
            if write = '1' then
               if w_left = 0 then
                  w_addr := to_integer(unsigned(address(19 downto 0)));
                  w_left := to_integer(unsigned(burstcount));
                  before <= minimum(before, now - fetched(w_addr / 64));
               end if;
               memory(w_addr)       := to_integer(unsigned(writedata));
               written(w_addr / 64) := now;
               w_addr := (w_addr + 1) mod C_WORDS;
               w_left := w_left - 1;
               if w_left = 0 and G_LATENCY > 1 then
                  delay       := G_LATENCY / 2;
                  waitrequest <= '1' after 1 ns;
               end if;
            elsif read = '1' then
               r_addr      := to_integer(unsigned(address(19 downto 0)));
               r_left      := to_integer(unsigned(burstcount));
               delay       := G_LATENCY;
               waitrequest <= '1' after 1 ns;
               behind      <= minimum(behind, now - written(r_addr / 64));
               fetched(r_addr / 64) := now;
            end if;
         end if;
      end if;
   end process p_memory;

   p_check : process
      alias o_r  is <<signal .tb_genlock_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_red_i   : std_logic_vector(7 downto 0)>>;
      alias o_g  is <<signal .tb_genlock_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_green_i : std_logic_vector(7 downto 0)>>;
      alias o_de is <<signal .tb_genlock_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_de_i    : std_logic>>;
      alias o_vs is <<signal .tb_genlock_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_vs_i    : std_logic>>;
      alias o_hs is <<signal .tb_genlock_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_hs_i    : std_logic>>;
      variable l       : line;
      variable x       : natural;
      variable clocks  : natural;
      variable line    : natural := 0;
      variable longest : natural;
      variable vs_d    : std_logic := '0';
      variable hs_d    : std_logic := '0';
   begin
      wait until rst = '0';
      for number in G_FIRST to G_LAST loop
         phase <= number;
         for i in 1 to C_PHASES(number).frames loop
            write(l, "FRAME phase=" & integer'image(number) & " rows=");
            clocks  := 0;
            longest := 0;
            x       := 0;
            loop
               wait until rising_edge(hdmi_clk);
               clocks := clocks + 1;
               line   := line + 1;
               if o_hs = '1' and hs_d = '0' then
                  longest := maximum(longest, line);
                  line    := 0;
               end if;
               hs_d := o_hs;
               if o_de = '1' then
                  x := x + 1;
                  if x = C_VIDEO_MODES(video_mode_to_index(C_PHASES(number).mode)).TIMING.H_PIXELS / 2 then
                     write(l, integer'image(to_integer(unsigned(o_r))) & ":" &
                              integer'image(to_integer(unsigned(o_g))) & ",");
                  end if;
               else
                  x := 0;
               end if;
               exit when o_vs = '1' and vs_d = '0';
               vs_d := o_vs;
            end loop;
            vs_d := '1';
            write(l, " clocks=" & integer'image(clocks) & " longest=" & integer'image(longest) &
                     " behind=" & integer'image(behind / 1 ns) & " before=" & integer'image(before / 1 ns));
            writeline(output, l);
            frame_done <= not frame_done;
         end loop;
      end loop;
      finish;
   end process p_check;

end architecture simulation;
