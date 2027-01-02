----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench of the genlock: the timings that it is tested with
--
-- Every entry is the timing record of a raw mode together with a core: core_n / core_d is the exact
-- length of a frame of the core in pixel clocks. The first four are the raw modes of C_VIDEO_MODES with
-- a core that sends 576 or 480 lines in each picture (27 MHz, 864 x 625 or 858 x 525). The other two show
-- what a core with another frame rate meets: a PAL C64 with a timing record of its own, whose surplus is
-- not a whole number, and an Amiga with 313 lines of 64 us, whose surplus is large.
--
-- The simulated pixel clock period is a multiple of core_d femtoseconds, so a frame of the core is a
-- whole number of femtoseconds and the ratio of the two clocks does not drift. The period is at most
-- 14 ppm off, which only changes the time scale.
--
-- bound_s is the time that the genlock may need to find its place. The longest search starts at
-- d0 = target_i + band_i, the first distance that is too large: the genlock can only make frames longer,
-- so the distance has to grow to the end of the frame and then from 0 to the lock window, 4080 below the
-- target. It grows by 4080 - surplus in each frame, and 8 more frames count as the lock:
--
--    frames = (core frame - band_i - 4080) / (4080 - surplus) + 8
--
-- The comment of each entry has this number, and bound_s is a little more. worst_search calculates it, and
-- the bench stops at once if bound_s is too short.
--
-- The model of the scaler's output timing is tb_ascal_timing_pkg.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.math_real.ceil;

use work.tb_ascal_timing_pkg.all;

package tb_hdmi_genlock_pkg is

   type mode_t is record
      name      : string(1 to 10);
      htotal    : natural;           -- H_PIXELS + H_FP + H_PULSE + H_BP
      hsstart   : natural;           -- H_PIXELS + H_FP
      hsend     : natural;           -- hsstart + H_PULSE
      hdisp     : natural;           -- H_PIXELS
      vtotal    : natural;
      vsstart   : natural;
      vsend     : natural;
      vdisp     : natural;
      clk_khz   : natural;           -- CLK_KHZ of the record: target_i is 2.0 ms, band_i 2.5 ms
      core_n    : natural;           -- a core frame is core_n / core_d pixel clocks
      core_d    : positive;
      period    : time;              -- simulated pixel clock period, a multiple of core_d fs
      rate      : real;              -- core frame rate in Hz (for the reports)
      bound_s   : natural;           -- the pull-in has to be done within bound_s seconds
   end record mode_t;

   type modes_t is array (0 to 5) of mode_t;

   constant C_MODES : modes_t := (
      -- C_HDMI_720p_50, 74.25 MHz, surplus 0, longest search 326 frames (6.5 s)
      0 => (name => "720p50    ", htotal => 1980, hsstart => 1720, hsend => 1760, hdisp => 1280,
            vtotal => 750, vsstart => 725, vsend => 730, vdisp => 720, clk_khz => 74250,
            core_n => 1485000, core_d => 1, period => 13468013 fs, rate => 50.000000, bound_s => 7),
      -- C_HDMI_576p_50, 27 MHz, surplus 0, longest search 123 frames (2.5 s)
      1 => (name => "576p50    ", htotal => 864, hsstart => 732, hsend => 796, hdisp => 720,
            vtotal => 625, vsstart => 581, vsend => 586, vdisp => 576, clk_khz => 27000,
            core_n => 540000, core_d => 1, period => 37037037 fs, rate => 50.000000, bound_s => 3),
      -- C_HDMI_720p_5994_RAW, 74.25 MHz, surplus 1237.5, longest search 378 frames (6.3 s)
      2 => (name => "720p5994  ", htotal => 1650, hsstart => 1390, hsend => 1430, hdisp => 1280,
            vtotal => 750, vsstart => 725, vsend => 730, vdisp => 720, clk_khz => 74250,
            core_n => 2477475, core_d => 2, period => 13468014 fs, rate => 59.940060, bound_s => 7),
      -- C_HDMI_720x480p_5994, 27 MHz, surplus 0, longest search 101 frames (1.7 s)
      3 => (name => "480p5994  ", htotal => 858, hsstart => 736, hsend => 798, hdisp => 720,
            vtotal => 525, vsstart => 489, vsend => 495, vdisp => 480, clk_khz => 27000,
            core_n => 450450, core_d => 1, period => 37037037 fs, rate => 59.940060, bound_s => 2),
      -- 1980 x 750 at 74.444444 MHz, surplus 196.97, longest search 342 frames (6.8 s)
      4 => (name => "720p50.12 ", htotal => 1980, hsstart => 1720, hsend => 1760, hdisp => 1280,
            vtotal => 750, vsstart => 725, vsend => 730, vdisp => 720, clk_khz => 74444,
            core_n => 337139712, core_d => 227, period => 13432725 fs, rate => 50.124291, bound_s => 8),
      -- C_HDMI_720p_50, 74.25 MHz, surplus 2376, longest search 770 frames (15.4 s)
      5 => (name => "720p49.92 ", htotal => 1980, hsstart => 1720, hsend => 1760, hdisp => 1280,
            vtotal => 750, vsstart => 725, vsend => 730, vdisp => 720, clk_khz => 74250,
            core_n => 1487376, core_d => 1, period => 13468013 fs, rate => 49.920128, bound_s => 16)
   );

   -- frames of the longest search, see above
   function worst_search (m : mode_t) return natural;

   -- the timing inputs of the scaler for a mode (except htotal)
   function timing_of (m : mode_t) return scaler_timing_t;

   -- true if the next edge of the scaler model takes into stage 0 of its delay lines what is
   -- there now (the conditions of o_dev(0), o_hsv(0) and o_vsv(0) for the counters and the
   -- registered inputs as they are)
   function scaler_conds_same (sc : scaler_t) return boolean;

end package tb_hdmi_genlock_pkg;

package body tb_hdmi_genlock_pkg is

   function worst_search (m : mode_t) return natural is
      constant core_frame : real := real(m.core_n) / real(m.core_d);
      constant surplus    : real := core_frame - real(m.htotal * m.vtotal);
      constant band       : real := 2.5 * real(m.clk_khz);
   begin
      return integer(ceil((core_frame - band - 4080.0) / (4080.0 - surplus))) + 8;
   end function worst_search;

   function timing_of (m : mode_t) return scaler_timing_t is
   begin
      return (hsstart => m.hsstart, hsend => m.hsend, hdisp => m.hdisp,
              vtotal => m.vtotal, vsstart => m.vsstart, vsend => m.vsend, vdisp => m.vdisp);
   end function timing_of;

   function scaler_conds_same (sc : scaler_t) return boolean is
      variable hsv0, vsv0, dev0 : natural range 0 to 1;
   begin
      if sc.o_hcpt < sc.o_hdisp and sc.o_vcpt < sc.o_vdisp then dev0 := 1; else dev0 := 0; end if;
      if sc.o_hcpt >= sc.o_hsstart and sc.o_hcpt < sc.o_hsend then hsv0 := 1; else hsv0 := 0; end if;
      if (sc.o_vcpt = sc.o_vsstart and sc.o_hcpt >= sc.o_hsstart) or
         (sc.o_vcpt > sc.o_vsstart and sc.o_vcpt < sc.o_vsend) or
         (sc.o_vcpt = sc.o_vsend and sc.o_hcpt < sc.o_hsstart) then
         vsv0 := 1;
      else
         vsv0 := 0;
      end if;
      return dev0 = sc.dev mod 2 and hsv0 = sc.hsv mod 2 and vsv0 = sc.vsv mod 2;
   end function scaler_conds_same;

end package body tb_hdmi_genlock_pkg;
