#!/usr/bin/env python3
"""The demo core with flicker-free makes exactly 50 pictures per second.

    test_core_flicker_free.py [quick|long]

Runs tb_core_flicker_free.vhd: the real mega65.vhd and clk.vhd, with a clock generator that has
the frequencies of the generics in clk.vhd, and a model of the scaler.

* Flicker-free on, HDMI with 50 Hz: the core gets as many pictures per second as HDMI, it changes
  between its two clocks, and no HDMI frame has a tear line.
* "Sync: Off" and "Sync: Raw": the original clock, 49.920 pictures per second, and no change of the clock.
* HDMI with 60 Hz: the same, because the two clocks cannot help there. The user does not see "Sync" then, but its
  line is still selected.
* The reset of the core ends, but not before both clocks run, and clk.vhd stays within the limits of
  the clock generator (see clk_models.vhd).
* CORE_CLK_SPEED is the original clock. The second one is 0.1 to 0.6 percent away from it, and the frame
  rate of HDMI is between the two.

quick: one mode with 6 seconds of machine time. long: all modes with 50 Hz, 20 seconds each.

For another core change the numbers at the top of this script, and those at the top of the bench.

Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
from core_box import CORE, ROOT, CoreBox, Failure, menu_lines, read  # noqa: E402

HDMI_TESTS = os.path.join(ROOT, "M2M", "vhdl", "tests", "hdmi")

# The numbers of the core
# @PORT-TODO: Replace them by the numbers of your core, and the ones at the top of tb_core_flicker_free.vhd as well.
ORIGINAL, SECOND = "i_clk_main", "i_clk_fast"       # clk.vhd: the generators of the original clock and of the other one
LINES = 313                                         # lines per picture of the core
PICTURE = 4 * 864 * LINES                           # clock cycles per picture
SLOWDOWN = 432                                      # clock cycles for one of the bench: a line has 8 of them
RATE = 50                                           # pictures per second of the HDMI modes for flicker-free
MODES = [" 720p 50 Hz 16:9", " 576p 50 Hz 4:3", " 576p 50 Hz 5:4"]       # their lines in the menu
OTHER_RATE = " 60 Hz"                               # modes with another rate: the clock must not change
FLICKER_FREE, OFF, RAW = " Sync: Flicker-free", " Sync: Off", " Sync: Raw"
NOTHING = " Standard"                               # a line that has nothing to do with HDMI


def clocks():
    """The two frequencies of clk.vhd in Hz"""
    code = re.sub(r"--.*", "", read(os.path.join(CORE, "clk.vhd")))
    result = []
    for name in (ORIGINAL, SECOND):
        generics = re.search(r"\b%s\s*:\s*MMCME2_ADV\s+generic map\s*\((.*?)\)\s*port map" % name, code, re.S).group(1)
        multiply, divide, first = [float(re.search(r"%s\s*=>\s*([\d.]+)" % g, generics).group(1))
                                   for g in ("CLKFBOUT_MULT_F", "CLKOUT0_DIVIDE_F", "DIVCLK_DIVIDE")]
        result.append(100e6 * multiply / divide / first)
    return result


def fit(original, second):
    """Is HDMI between the two clocks, and are they near to each other? The second one can be the slower one."""
    slow, fast = sorted((original, second))
    return 1.001 <= fast / slow <= 1.006 and slow / PICTURE < RATE < fast / PICTURE


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "quick"
    if mode not in ("quick", "long"):
        print(__doc__)
        return 2
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-core-flicker-free.")
    try:
        original, second = clocks()
        speed = int(re.search(r"constant\s+CORE_CLK_SPEED\s*:\s*natural\s*:=\s*([\d_]+)",
                              read(os.path.join(CORE, "globals.vhd"))).group(1).replace("_", ""))
        print("clocks: %.6f and %.6f MHz, that is %.3f and %.3f pictures per second" % (
            original / 1e6, second / 1e6, original / PICTURE, second / PICTURE))
        if abs(original - speed) > 1:
            errors.append("clk.vhd makes %.0f Hz, CORE_CLK_SPEED says %d" % (original, speed))
        if not fit(original, second):
            errors.append("the two clocks do not fit to %s pictures per second" % RATE)

        line = {text: number for number, (text, _) in enumerate(menu_lines())}
        box = CoreBox(os.path.join(build, "core"), empty=("main", "audio_volume"), slowdown=SLOWDOWN)
        box.compile(os.path.join(ROOT, "M2M", "vhdl", "hdmi_flicker_free.vhd"))
        box.compile(os.path.join(HDMI_TESTS, "scaler_accesses.vhd"))
        box.compile(os.path.join(HERE, "tb_core_flicker_free.vhd"))

        def run(sync, hdmi, frames, rate=NOTHING):
            what = "%s, %s" % (sync.strip(), (hdmi if rate == NOTHING else rate).strip())
            on = sync == FLICKER_FREE and rate == NOTHING
            output = box.run("tb_core_flicker_free", "G_LINE_1=%d" % line[hdmi], "G_LINE_2=%d" % line[sync],
                             "G_LINE_3=%d" % line[rate], "G_SLOWDOWN=%d" % SLOWDOWN,
                             "G_WAIT=%s" % str(on).lower(), "G_FRAMES=%d" % frames)
            found = re.search(r"^CORE (.*)", output, re.M)
            if not found:
                raise Failure("%s: the bench did not finish\n%s" % (what, output[-1500:]))
            result = {name: value for name, value in (word.split("=") for word in found.group(1).split())}
            print("%-38s %s" % (what, found.group(1)))
            if result["reset"] != "0":
                errors.append("%s: the core is still in reset" % what)
            if on:
                # The distance can change by a few lines in this time
                if abs(int(result["rate"]) - int(result["hdmi"])) > 1000000 * RATE * 5 / LINES / frames or \
                        int(result["torn"]) != 0 or int(result["switches"]) < 2:
                    errors.append("%s: %s" % (what, found.group(1)))
            else:
                if int(result["switches"]) != 0 or abs(int(result["rate"]) - 1000000 * original / PICTURE) > 2000:
                    errors.append("%s: the clock is not the original one: %s" % (what, found.group(1)))

        for hdmi in MODES if mode == "long" else MODES[-1:]:
            run(FLICKER_FREE, hdmi, 1000 if mode == "long" else 300)
        run(OFF, MODES[0], 100)
        run(RAW, MODES[0], 100)
        run(FLICKER_FREE, MODES[0], 100, rate=OTHER_RATE)
    except Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(build)
    for error in errors[:10]:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
