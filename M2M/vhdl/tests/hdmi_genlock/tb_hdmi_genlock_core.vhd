----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench of the genlock: cores that are interlaced or that fill only a part of the HDMI frame
--
-- The real hdmi_genlock_ref.vhd and hdmi_genlock.vhd in a closed loop: a model of the output timing of
-- the scaler (tb_ascal_timing_pkg) on the HDMI side, and a core that sends its pictures line by line.
-- The bench runs through the list C_PHASES. In each phase the genlock has to lock, and then it has to be
-- right for G_FRAMES frames:
--
--    1. All HDMI frames of the phase have the same length, except for the uncertainty of the clock
--       domain crossing. This is what a display wants, and it is the mean length of the fields of the core.
--       A genlock that follows both fields of an interlaced picture fails here.
--    2. The reader stays behind the writer: the HDMI side starts to show the picture of the core at least
--       1.9 ms after the core has started to write it, and is finished with its last row at least 0.7 ms
--       after the core.
--    3. The writer does not catch up with the reader from behind: the HDMI side starts the picture at least
--       1 ms before the core starts to write the next one, and finishes it at least 1 ms before the core has
--       written the last line of the next one.
--
-- Prints one line per phase and "TB: RESULT PASS" at the end.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use std.env.all;

use work.tb_ascal_timing_pkg.all;
use work.tb_hdmi_genlock_pkg.all;

entity tb_hdmi_genlock_core is
   generic (
      G_MODE   : natural  := 3;       -- index into C_MODES: 3 is 480p, 0 is 720p at 50 Hz, 2 is 720p at 59.94 Hz
      G_FIRST  : natural  := 0;       -- the phases that run
      G_LAST   : natural  := 99;
      G_FRAMES : positive := 20       -- frames that are checked in every phase
   );
end entity tb_hdmi_genlock_core;

architecture sim of tb_hdmi_genlock_core is

   constant M   : mode_t          := C_MODES(G_MODE);
   constant MT  : scaler_timing_t := timing_of(M);
   constant P   : time            := M.period;
   constant MS  : natural         := M.clk_khz;      -- pixel clocks of a millisecond
   constant TH  : natural         := M.htotal * M.vtotal;

   -- A phase: what the core sends, and the rows of the HDMI frame that show it
   type phase_t is record
      name       : string(1 to 34);
      lines0     : natural;       -- lines of a picture, or of the fields with video_fl_i = '0'
      lines1     : natural;       -- lines of the fields with video_fl_i = '1', 0: not interlaced
      field      : std_logic;     -- video_fl_i, if not interlaced
      first_line : natural;       -- first visible line after the vsync
      lines      : natural;       -- visible lines
      first_row  : natural;       -- rows of the HDMI frame, from ...
      last_row   : natural;       -- ... to
      seconds    : real;          -- the genlock has to be locked after this time
   end record phase_t;

   type phases_t is array(natural range <>) of phase_t;

   pure function sel(condition : boolean; a, b : natural) return natural is
   begin
      if condition then
         return a;
      end if;
      return b;
   end function sel;

   -- 15 kHz video with lines of 63.56 or 64 us. In 480p and in 720p at 50 Hz, the mean length of the fields
   -- is exactly the one of an HDMI frame, and a picture that is not interlaced is 0.2 or 0.16 percent
   -- longer. In 720p at 59.94 Hz every HDMI frame has to be stretched, and the fields differ by more than
   -- the genlock can add to a frame.
   pure function make_phases return phases_t is
   begin
      if M.vdisp = 480 then
         return (
            ("whole frame                       ", 263,   0, '0', 20, 240,   0, 479, 1.0),
            ("interlaced                        ", 262, 263, '0', 20, 240,   0, 479, 1.0),
            ("not interlaced, field flag stays 1", 263,   0, '1', 20, 240,   0, 479, 1.0),
            ("half of the rows                  ", 263,   0, '0', 20, 240, 120, 359, 2.5),
            ("half of the rows, interlaced      ", 262, 263, '0', 20, 240, 120, 359, 1.0),
            ("quarter of the rows               ", 263,   0, '0', 20, 240, 180, 299, 2.5),
            -- the distance is far beyond the band now: the picture has to fall back around the whole frame
            ("whole frame, interlaced           ", 262, 263, '0', 20, 240,   0, 479, 3.0),
            ("cropped to 100 lines              ", 263,   0, '0', 90, 100,   0, 479, 1.0),
            ("rows for a 5:4 display            ", 263,   0, '0', 20, 240,  15, 464, 3.0));
      end if;
      if M.htotal = 1650 then
         return (
            ("interlaced                        ", 262, 263, '0', 20, 240,   0, 719, 1.0),
            ("half of the rows, interlaced      ", 262, 263, '0', 20, 240, 180, 539, 3.0));
      end if;
      return (
         ("whole frame                       ", 313,   0, '0', 24, 288,   0, 719,  1.0),
         ("interlaced                        ", 312, 313, '0', 24, 288,   0, 719,  1.0),
         ("half of the rows                  ", 313,   0, '0', 24, 288, 180, 539,  5.0),
         ("half of the rows, interlaced      ", 312, 313, '0', 24, 288, 180, 539,  1.0),
         ("cropped to 200 lines              ", 313,   0, '0', 60, 200,   0, 719,  2.0));
   end function make_phases;

   constant C_PHASES : phases_t := make_phases;
   constant C_LINE   : natural  := sel(M.vdisp = 480, 1716, sel(M.htotal = 1650, 4719, 4752));   -- in pixel clocks

   signal clk     : std_logic := '0';
   signal rst     : std_logic := '1';
   signal phase   : natural range 0 to C_PHASES'high := G_FIRST;
   signal running : boolean := true;

   -- from the core, and after two flip-flops
   signal picture, de, field : std_logic := '0';
   signal from_core, from_core_d, from_core_s : std_logic_vector(2 downto 0) := "000";
   signal core_start  : time := 0 fs;
   signal core_length : time := 0 fs;     -- first to last visible pixel
   signal core_frame  : time := 0 fs;     -- length of the last picture or field with its blanking

   signal hdmi_hs, hdmi_vs, hdmi_de : std_logic := '0';
   signal last    : natural range 0 to 2**23 - 1 := 0;
   signal ref     : std_logic;
   signal half    : std_logic;
   signal target  : natural range 0 to 2**21 - 1;
   signal band    : natural range 0 to 2**20 - 1;
   signal htotal  : natural range 0 to 4095;
   signal locked  : std_logic;

begin

   clk <= not clk after P / 2 when running;
   rst <= '0' after 1 us;

   -- The core. The last fifth of a line is blanking.
   p_core : process
      variable f       : std_logic := '0';
      variable n       : natural;
      constant line    : time := C_LINE * P;
      variable ph      : phase_t;
      variable start   : time;
   begin
      -- the first picture starts 2.0 ms before the second HDMI frame
      wait for (TH - 2 * MS - C_PHASES(G_FIRST).first_line * C_LINE) * P + 0.3 * P;
      while running loop
         ph := C_PHASES(phase);
         n  := ph.lines0;
         if ph.lines1 = 0 then
            f := ph.field;
         else
            f := not f;
            if f = '1' then
               n := ph.lines1;
            end if;
         end if;
         -- vsync, the first event of a picture
         picture <= '0';
         start   := now;
         field   <= f after 2 * line;
         for l in 0 to n - 1 loop
            if l >= ph.first_line and l < ph.first_line + ph.lines then
               de <= '1', '0' after 0.8 * line;
               if l = ph.first_line then
                  picture    <= '1';
                  core_start <= now;
               end if;
               if l = ph.first_line + ph.lines - 1 then
                  core_length <= now + 0.8 * line - (start + ph.first_line * line);
               end if;
            end if;
            wait for line;
         end loop;
         core_frame <= now - start;
      end loop;
      wait;
   end process p_core;

   -- The scaler, the synchronizers and the registers of digital_pipeline.vhd
   p_hdmi : process (clk)
      variable sc : scaler_t := C_SCALER_INIT;
      constant C  : std_logic_vector(0 to 1) := "01";
   begin
      if rising_edge(clk) then
         scaler_step(sc, MT, htotal);
         hdmi_hs     <= C(sc.hs);
         hdmi_vs     <= C(sc.vs);
         hdmi_de     <= C(sc.de);
         from_core_d <= field & de & picture;
         from_core_s <= from_core_d;
         last        <= (C_PHASES(phase).last_row + 1) * M.htotal;
      end if;
   end process p_hdmi;

   i_ref : entity work.hdmi_genlock_ref
      port map (
         clk_i     => clk,
         clk_khz_i => M.clk_khz,
         last_i    => last,
         picture_i => from_core_s(0),
         de_i      => from_core_s(1),
         field_i   => from_core_s(2),
         ref_o     => ref,
         half_o    => half,
         target_o  => target,
         band_o    => band
      );

   i_genlock : entity work.hdmi_genlock
      port map (
         clk_i     => clk,
         rst_i     => rst,
         enable_i  => '1',
         htotal_i  => M.htotal,
         target_i  => target,
         band_i    => band,
         hs_i      => hdmi_hs,
         vs_i      => hdmi_vs,
         de_i      => hdmi_de,
         ref_i     => ref,
         half_i    => half,
         htotal_o  => htotal,
         locked_o  => locked,
         stretch_o => open
      );

   p_check : process
      variable errors    : natural := 0;
      variable ph        : phase_t;
      variable start     : time;
      variable frames    : natural;             -- frames until the lock
      variable t_last    : time;
      variable clocks    : natural;             -- length of an HDMI frame
      variable shortest, longest : natural;
      variable fields    : real;                -- mean length of a field in pixel clocks
      variable d         : natural;             -- all of these in pixel clocks
      variable top, bottom, next_top, next_bottom : integer;
      variable min_top, min_bottom, min_next_top, min_next_bottom : integer;

      procedure frame is
      begin
         wait until falling_edge(hdmi_vs);
         wait until rising_edge(hdmi_de);
         clocks := (now - t_last + P / 2) / P;
         t_last := now;
      end procedure frame;

      procedure check(good : boolean; message : string) is
      begin
         if not good then
            errors := errors + 1;
            report "TB_ERROR " & M.name & " " & ph.name & ": " & message severity error;
         end if;
      end procedure check;

      function img(x : integer) return string is       -- pixel clocks as ms with two digits
         constant v : integer := x * 100 / MS;
         constant s : string  := integer'image(100 + abs(v) mod 100);
      begin
         if v < 0 then
            return "-" & integer'image(abs(v) / 100) & "." & s(s'low + 1 to s'low + 2);
         end if;
         return integer'image(v / 100) & "." & s(s'low + 1 to s'low + 2);
      end function img;
   begin
      wait until rst = '0';
      t_last := now;
      for i in G_FIRST to minimum(G_LAST, C_PHASES'high) loop
         ph     := C_PHASES(i);
         phase  <= i;
         start  := now;
         frames := 0;
         -- a new phase starts with the next picture of the core, and its length is known after it
         for j in 1 to 5 loop
            frame;
         end loop;
         while locked /= '1' and real((now - start) / 1 us) < ph.seconds * 1.0e6 loop
            frame;
         end loop;
         frames := (now - start) / (TH * P);
         check(locked = '1', "no lock after " & integer'image(frames) & " frames");
         fields := real(ph.lines0);
         if ph.lines1 /= 0 then
            fields := 0.5 * real(ph.lines0 + ph.lines1);
         end if;
         fields := fields * real(C_LINE);
         -- inside the band the picture glides to its place, and then the frames get their final length
         while abs(real(clocks) - fields) > 3.0 and real((now - start) / 1 us) < ph.seconds * 1.0e6 loop
            frame;
         end loop;
         for j in 1 to 4 loop
            frame;
         end loop;

         shortest := natural'high; longest := 0;
         min_top := integer'high; min_bottom := integer'high; min_next_top := integer'high; min_next_bottom := integer'high;
         for j in 1 to G_FRAMES loop
            frame;
            check(locked = '1', "lock lost");
            if clocks < shortest then shortest := clocks; end if;
            if clocks > longest  then longest  := clocks; end if;
            d           := (now - core_start) / P;
            top         := d + ph.first_row * M.htotal;
            bottom      := d + (ph.last_row + 1) * M.htotal - core_length / P;
            next_top    := core_frame / P - top;
            next_bottom := core_frame / P - bottom;
            if top         < min_top         then min_top         := top;         end if;
            if bottom      < min_bottom      then min_bottom      := bottom;      end if;
            if next_top    < min_next_top    then min_next_top    := next_top;    end if;
            if next_bottom < min_next_bottom then min_next_bottom := next_bottom; end if;
         end loop;
         report "TB: " & M.name & " " & ph.name & " locked after " & integer'image(frames) & " frames, target "
                & img(target) & " ms, HDMI frame " & integer'image(shortest) & " to " & integer'image(longest)
                & " clocks (core " & integer'image(integer(fields)) & "), reader behind writer " & img(min_top) & " ms at the top, "
                & img(min_bottom) & " at the bottom, before the next picture " & img(min_next_top) & " and " & img(min_next_bottom);
         check(real(shortest) >= fields - 3.0 and real(longest) <= fields + 3.0, "the HDMI frames are not equally long");
         check(min_top         >= MS * 19 / 10, "the reader starts too early");
         check(min_bottom      >= MS * 7 / 10,  "the reader overtakes the writer");
         check(min_next_top    >= MS,           "the writer of the next picture catches up at the top");
         check(min_next_bottom >= MS,           "the writer of the next picture catches up at the bottom");
      end loop;
      if errors = 0 then
         report "TB: RESULT PASS";
      else
         report "TB: RESULT FAIL (" & integer'image(errors) & " errors)";
      end if;
      running <= false;
      finish;
   end process p_check;

end architecture sim;
