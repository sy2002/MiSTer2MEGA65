#!/usr/bin/env python3
"""Flicker-free leaves no tear line in any HDMI mode.

    test_flicker_free.py [-v]              the closed loop with a model of the scaler
    test_flicker_free.py [-v] full         the same from more starting points and for a longer time
    test_flicker_free.py [-v] picture [n]  pictures through framework.vhd and the real scaler

A core with two clocks, one a little too slow for HDMI and one a little too fast, follows the
two signals of hdmi_flicker_free.vhd. The scaler has one frame buffer, so the reader (HDMI) must
stay behind the writer (the core) in every line.

The first run closes this loop with tb_flicker_free.vhd: a PAL and an NTSC raster in each HDMI mode of
their frame rate, a small picture in the middle of the frame, and an interlaced picture. When the loop
has found its place, the core has to have exactly the frame rate of HDMI, and no frame may have a tear
line. Then it repeats a mode for 5:4 displays with two broken measurements. One only looks at the first
line. The other one starts a new frame in each clock in which the first read of a frame waits for the
memory, and this overwrites the result of the frame before. With both the tear line has to appear,
otherwise the bench is blind. "full" lets each core start at three more places, up to a whole turn away
from the right one.

"picture" checks the model, and it checks which HDMI modes are complete. It sends the raster of
the demo core (720 x 288 pixels, 49.92 Hz) into the video ports of framework.vhd, with the real
scaler and the real timing of each HDMI mode. In the modes with 50 Hz the core starts where the
loop holds it, and every HDMI frame has to show one picture of the core. On the way down the
distance has to change as much as in the model. The two signals of hdmi_flicker_free.vhd have to fit
to the distance of the frame before. In all modes the lines and the columns of the core
have to be there, except in 640x480: the scaler cannot make a picture smaller. It ends at column 625
of 720, leaves out 14 columns on the way and shows 29 twice. That is why the menu of the demo core
does not have this mode. Then it switches "Zoom-in" on, with the smallest size that the menu of the
demo core allows in each mode: the window has to be complete, too. "picture" takes about two hours,
and "picture 0" to "picture 16" run one line of the two lists PICTURES and ZOOMED only.

-v prints the numbers of each run. Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line.
Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import itertools
import os
import re
import shutil
import sys
import tempfile

import stage

# The rasters: visible lines, all lines, blocks of 128 bytes per line, and the time of a line in ps with
# the slower and with the faster clock
PAL = {"DY": 288, "LINES": 313, "BURSTS": 17, "SLOW_PS": 64000000, "FAST_PS": 63852194}      # 49.920 and 50.036 Hz
NTSC = {"DY": 240, "LINES": 262, "BURSTS": 8, "SLOW_PS": 63785000, "FAST_PS": 63636000}      # 59.838 and 59.978 Hz
WOVEN = dict(PAL, INTERLACED="true", SLOW_PS=64051200, FAST_PS=63903400)                     # 49.960 and 50.076 Hz

# name, raster, position of the mode in video_mode_type, size of the picture in the frame, and a starting point
# of the core (lines after HDMI) from which the loop needs less than a second to find its place
LOOPS = [
    ("PAL, 720p 50 Hz", PAL, 0, (1, 1), 270),
    ("PAL, 576p 50 Hz for 4:3", PAL, 2, (1, 1), 270),
    ("PAL, 576p 50 Hz for 5:4", PAL, 3, (1, 1), 260),
    ("PAL, small picture in 720p 50 Hz", PAL, 0, (1, 2), 212),
    ("interlaced, 720p 50 Hz", WOVEN, 0, (1, 1), 275),
    ("interlaced, 576p 50 Hz for 5:4", WOVEN, 3, (1, 1), 265),
    ("NTSC, 720p 59.94 Hz", NTSC, 7, (1, 1), 215),
    ("NTSC, 480p 59.94 Hz for 4:3", NTSC, 5, (1, 1), 212),
    ("NTSC, 480p 59.94 Hz for 5:4", NTSC, 8, (1, 1), 206),
]
MORE_STARTS = (0, 100, 200)

# Two broken measurements, and what the output says about them
BROKEN = (
    # every other distance of a frame does not count
    ("measured at the first line only", "diff_valid     <= running or new_frame;", "diff_valid     <= new_frame;"),
    # an access lasts more than one clock, so the second clock throws the result of the last frame away
    ("each clock of the first read counts", "if address = 0 and second_half = '1' then", "if address = 0 then"),
)
TORN = ("PAL, 576p 50 Hz for 5:4", "PAL, small picture in 720p 50 Hz", "NTSC, 480p 59.94 Hz for 5:4")


def thresholds():
    """The two thresholds in words. They have to be the same in av_pipeline.vhd and in the bench."""
    found = []
    for path in (os.path.join(stage.ROOT, "M2M", "vhdl", "av_pipeline", "av_pipeline.vhd"),
                 os.path.join(stage.HERE, "tb_flicker_free.vhd")):
        found.append(re.findall(r"G_THRESHOLD_(\w+)\s*=>\s*(\S+?),?\n", open(path, encoding="utf-8").read()))
    if len(found[0]) != 2 or found[0] != found[1]:
        raise stage.Failure("the thresholds of av_pipeline.vhd and of the bench differ: %s" % found)
    values = {name: int(re.sub(r'X"([0-9A-Fa-f_]+)"', r"\1", value).replace("_", ""), 16) for name, value in found[0]}
    return values["LOW"], values["HIGH"]


def loop_bench(folder, change=None):
    bench = stage.Stage(folder)
    if change:
        bench.change("hdmi_flicker_free.vhd", re.escape(change[0]), change[1])
    bench.compile_packages()
    bench.compile_entity("hdmi_flicker_free", ["hdmi_flicker_free"], set())
    bench.compile("scaler_accesses.vhd")
    bench.compile("tb_flicker_free.vhd")
    return bench


def run_loop(bench, raster, mode, size, start, *more):
    generics = ["G_%s=%s" % item for item in raster.items()]
    output = bench.run("tb_flicker_free", "G_MODE=%d" % mode, "G_NUMERATOR=%d" % size[0],
                       "G_DENOMINATOR=%d" % size[1], "G_START=%d" % start, *(generics + list(more)))
    found = re.search(r"^LOOP (.*)", output, re.M)
    if not found:
        raise stage.Failure("tb_flicker_free did not finish\n" + output[-1000:])
    return dict(word.split("=") for word in found.group(1).split())


def loops(folder, full, verbose, errors):
    thresholds()
    bench = loop_bench(os.path.join(folder, "loop"))
    frames = "G_FRAMES=%d" % (500 if full else 250)
    for name, raster, mode, size, near in LOOPS:
        for start in (near,) + MORE_STARTS if full else (near,):
            result = run_loop(bench, raster, mode, size, start, frames)
            what = "%s, start %d" % (name, start)
            if verbose:
                print("%s: %s" % (what, result))
            if result["torn"] != "0":
                errors.append("%s: %s of %s frames have a tear line, the first one in line %s" % (
                    what, result["torn"], result["frames"], result["first"]))
            # In this time the core can gain or lose the range of the distance, and not more
            least, most = [float(lines) for lines in result["distance"].split(",")]
            if abs(int(result["rate"]) - 1000000) > 1e6 * (most - least + 1) / raster["LINES"] / int(result["frames"]):
                errors.append("%s: %s pictures in 1,000,000 HDMI frames" % (what, result["rate"]))
            if int(result["switches"]) < 2:
                errors.append("%s: the clock does not change" % what)
        print("%-36s %s, the core is %s lines ahead at the first line, at least %s everywhere" % (
            name, "no tear line" if result["torn"] == "0" else "TEAR LINE", result["top"].replace(",", " to "),
            result["distance"].split(",")[0]), flush=True)
    for number, (what, old, new) in enumerate(BROKEN):
        bench = loop_bench(os.path.join(folder, "broken%d" % number), (old, new))
        for name, raster, mode, size, near in LOOPS:
            if name in TORN if full else name == TORN[0]:
                # Long enough for the loop to reach its wrong place
                result = run_loop(bench, raster, mode, size, *((0, frames, "G_WAIT_FRAMES=700") if full else
                                                               (near, "G_FRAMES=100", "G_WAIT_FRAMES=150")))
                print("%-36s %s: %s of %s frames have a tear line, in line %s" % (
                    name, what, result["torn"], result["frames"], result["first"]), flush=True)
                if int(result["torn"]) < int(result["frames"]) / 2:
                    errors.append("%s, %s: the bench does not see the tear line" % (name, what))


# The runs with the real scaler: name, position of the mode, distance at the first line in lines of the
# core at the start or None, and the number of columns that are missing: at the right edge, between others
PICTURES = [
    ("720p 50 Hz", 0, 5.5, (0, 0)),
    ("576p 50 Hz for 4:3", 2, 5.5, (0, 0)),
    ("576p 50 Hz for 5:4, near the lower threshold", 3, 22.0, (0, 0)),
    ("576p 50 Hz for 5:4, near the upper threshold", 3, 25.0, (0, 0)),
    ("720p 60 Hz", 1, None, (0, 0)),
    ("480p 59.94 Hz for 4:3", 5, None, (0, 0)),
    ("480p 59.94 Hz for 5:4", 8, None, (0, 0)),
    ("800x600 60 Hz", 6, None, (0, 0)),
    ("640x480 60 Hz", 4, None, (95, 14)),
]
# The HDMI modes of the menu of the demo core with "Zoom-in": name, position of the mode, number of the size in HDMI_VIEW
ZOOMED = [
    ("720p 50 Hz, Zoom-in, 80%", 0, 2),
    ("576p 50 Hz for 4:3, Zoom-in", 2, 0),
    ("576p 50 Hz for 5:4, Zoom-in", 3, 0),
    ("720p 60 Hz, Zoom-in, 80%", 1, 2),
    ("720p 59.94 Hz, Zoom-in, 80%", 7, 2),
    ("480p 59.94 Hz for 4:3, Zoom-in", 5, 0),
    ("480p 59.94 Hz for 5:4, Zoom-in", 8, 0),
    ("800x600 60 Hz, Zoom-in, 90%", 6, 1),
]
STRIDE = 17 * 64                # words per line in the frame buffer
CHECKED = 2                     # frames at the end. Before them, the scaler needs 7 pictures of the core to find its size
NEAR = 128                      # words: so near to a threshold the bench and the module may see it differently


def picture(bench, model, name, mode, ahead, missing, verbose, errors, zoom=None):
    # The clock of the core does not change here, so the core loses half a line per frame: start further ahead
    count = 10 if ahead is None else 9                  # with 60 Hz the same time has more frames
    output = bench.run("tb_flicker_free_picture", "G_MODE=%d" % mode, "G_AHEAD=%d" % (10 * ((ahead or 0) + 3)),
                       "G_FRAMES=%d" % count, *(["G_ZOOM=1", "G_SIZE=%d" % zoom] if zoom is not None else []))
    frames = re.findall(r"^FRAME rows=(\S*) columns=(\d+),(\d+) missing=(\d+) high=(\S+) low=(\S+) top=(-?\d+) "
                        r"distance=(-?\d+)", output, re.M)
    if len(frames) != count:
        raise stage.Failure("%s: %d frames, not %d\n%s" % (name, len(frames), count, output[-1000:]))
    if verbose:
        for rows, *rest in frames:                     # number of rows x picture, 0 = black
            same = itertools.groupby(row.split(":")[1] for row in rows.split(",") if row)
            print("   %s  %s" % (" ".join("%dx%s" % (len(list(group)), number) for number, group in same), " ".join(rest)))
    threshold_low, threshold_high = thresholds()
    before = [int(frame[-1]) for frame in frames[-CHECKED - 1:]]
    for (rows, _, last, lost, high, low, top, distance), words in zip(frames[-CHECKED:], before):
        for signal, value, wanted, threshold in (("low", low, words < threshold_low, threshold_low),
                                                 ("high", high, words > threshold_high, threshold_high)):
            if abs(words - threshold) > NEAR and value != "'%d'" % wanted:
                errors.append("%s: %s_o is %s after a frame with a distance of %.1f lines, the threshold is %.1f" % (
                    name, signal, value, words / STRIDE, threshold / STRIDE))
        shown = [tuple(int(value) for value in row.split(":")) for row in rows.split(",") if row]
        lines = [line for line, _ in shown if line]
        pictures = [number for line, number in shown if line]
        top, distance = int(top) / STRIDE, int(distance) / STRIDE
        print("%-46s %d rows, lines %d to %d, columns to %s, pictures %s, %.1f lines ahead at the top, at least %.1f" % (
            name, len(lines), lines[0], lines[-1], last, sorted(set(pictures)), top, distance), flush=True)
        steps = {b - a for a, b in zip(lines, lines[1:])}
        if lines[0] != (1 if zoom is None else 73) or lines[-1] != 288 or not steps <= {0, 1}:
            errors.append("%s: the lines are not complete" % name)
        if (720 - int(last), int(lost)) != missing:
            errors.append("%s: %d columns are missing at the right and %s between, expected %d and %d" % (
                (name, 720 - int(last), lost) + missing))
        if ahead is not None:
            if len(set(pictures)) != 1:
                errors.append("%s: a tear line, the frame shows the pictures %s" % (name, sorted(set(pictures))))
            if abs(top - ahead) > 2:
                errors.append("%s: the core is %.1f lines ahead at the top, the bench wanted %.1f" % (name, top, ahead))
            result = model[mode]
            gain = float(result["top"].split(",")[0]) - float(result["distance"].split(",")[0])
            if abs(top - distance - gain) > 1.5:
                errors.append("%s: HDMI gains %.1f lines on the way down, %.1f in the model" % (name, top - distance, gain))


def pictures(folder, only, verbose, errors):
    loop = loop_bench(os.path.join(folder, "loop"))
    model = {mode: run_loop(loop, PAL, mode, (1, 1), 0) for mode in (0, 2, 3)}
    bench = stage.Stage(os.path.join(folder, "picture"))
    # Two expressions of the scaler are negative for a moment after the start. The hardware wraps,
    # a simulator stops. They get the wrap in writing.
    bench.change("ascal.vhd", re.escape("o_pshift<=o_off(0) -1;"), "o_pshift<=(o_off(0) + 15) MOD 16;")
    bench.change("ascal.vhd", re.escape("o_ihsizem<=o_ihsize + o_off(0) - 2;"),
                 "o_ihsizem<=(o_ihsize + o_off(0) + 4094) MOD 4096;")
    # The scaler takes three pictures as interlaced after i_fl has changed. The register that remembers i_fl
    # starts with '0' in the FPGA, but with 'U' in a simulator, and this would count as a change. Then a picture
    # gets twice the lines in the frame buffer, and the bench expects the end of the next one at a wrong address.
    bench.change("ascal.vhd", re.escape("SIGNAL i_de_pre,i_vs_pre,i_fl_pre : std_logic;"),
                 "SIGNAL i_de_pre,i_vs_pre : std_logic; SIGNAL i_fl_pre : std_logic := '0';")
    bench.compile_framework(["framework", "av_pipeline", "crop", "digital_pipeline", "ascal", "avm_decrease",
                             "hdmi_flicker_free"])
    bench.compile("tb_flicker_free_picture.vhd")
    for number, (name, mode, ahead, missing) in enumerate(PICTURES):
        if only is None or only == number:
            picture(bench, model, name, mode, ahead, missing, verbose, errors)
    for number, (name, mode, size) in enumerate(ZOOMED, len(PICTURES)):
        if only is None or only == number:
            picture(bench, model, name, mode, None, (0, 0), verbose, errors, size)


def main():
    arguments = [argument for argument in sys.argv[1:] if argument != "-v"]
    verbose = len(arguments) < len(sys.argv) - 1
    if arguments and (arguments[0] not in ("full", "picture") or len(arguments) > (2 if arguments[0] == "picture" else 1)):
        print(__doc__)
        return 2
    errors = []
    folder = tempfile.mkdtemp(prefix="m2m-flicker-free.")
    try:
        if "picture" in arguments:
            pictures(folder, int(arguments[1]) if len(arguments) == 2 else None, verbose, errors)
        else:
            loops(folder, "full" in arguments, verbose, errors)
    except stage.Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(folder)
    for error in errors[:10]:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
