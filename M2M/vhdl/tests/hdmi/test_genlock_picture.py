#!/usr/bin/env python3
"""A raw mode shows every picture of the core once, in one piece.

    test_genlock_picture.py [-v]              the design in a small HDMI mode
    test_genlock_picture.py [-v] defects      copies with a defect, each has to fail
    test_genlock_picture.py [-v] real [n]     the real timings, or only phase n of them

In a raw mode the HDMI side follows the frame rate of the core. The scaler has one frame
buffer, so the HDMI side has to read each row a little after the core has written it.
Where it comes too early, it shows a row of the picture before: a tear line.

Runs tb_genlock_picture.vhd with the real wiring from the ports of framework.vhd to the
scaler and with the real genlock. The small set has five phases:

0. A mode that is not raw keeps the line length and the frame length of its record.
1. Raw: each HDMI frame shows one picture of the core, the next frame the next picture,
   and the HDMI frames are as long as the ones of the core.
2. Raw and interlaced: each HDMI frame weaves the two latest fields, and all HDMI frames
   have the same length although the fields have 75 and 76 lines.
3. Raw with zoom-in that cuts off many lines at the top.
4. Raw with a small picture in the middle of the frame, which is read much faster than the
   core writes it.

The real set repeats 1 to 4 with 480p and 1 with 720p. It also checks how long after the
core the scaler reads a line, and how long before the core overwrites it. It takes half
an hour.

-v prints every frame. Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs
nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import shutil
import sys
import tempfile

import stage

# A small HDMI mode instead of the first one of C_VIDEO_MODES, which its raw mode shares. The genlock
# counts in milliseconds, and CLK_KHZ says how many pixel clocks these are: with 2160, a frame has 8 ms.
SMALL = {"CLK_KHZ": 2160, "H_PIXELS": 80, "H_FP": 16, "H_PULSE": 16, "H_BP": 32,
         "V_PIXELS": 96, "V_FP": 4, "V_PULSE": 5, "V_BP": 20}
LINE, FRAME = 144, 144 * 125

# The windows of zoom-in (LEFT, TOP, WIDTH, HEIGHT) of the small and of the real set
SMALL_WINDOWS = ((5, 30, 50, 30), (10, 1, 32, 44))
REAL_WINDOWS = ((10, 60, 300, 150), (0, 1, 320, 238))
VIEW = """make_hdmi_view_cfg(%s, C_HDMI_FIT_FULL_FRAME,
   (0 => C_HDMI_SCALE_FULL, 1 => make_hdmi_scale(1, 2), 2 => C_HDMI_SCALE_FULL, 3 => C_HDMI_SCALE_FULL))"""

# phase: (rows of the frame, the ones that show the picture, first and last line, length of a picture of the
#         core in pixel clocks)
PHASES = {
    0: None,
    1: (96, range(0, 96), 0, 63, 76 * 119 * 2),
    2: (96, range(0, 96), 0, 95, 75.5 * 120 * 2),
    3: (96, range(0, 96), 30, 59, 76 * 119 * 2),
    4: (96, range(24, 72), 1, 44, 55 * 164 * 2),
    5: (480, range(15, 465), 0, 239, 263 * 1716),
    6: (480, range(0, 480), 0, 479, 262.5 * 1716),
    7: (480, range(0, 480), 60, 209, 263 * 1716),
    8: (480, range(120, 360), 1, 238, 263 * 1716),
    9: (720, range(0, 720), 0, 239, 262 * 394 * 12),
}
INTERLACED = (2, 6)
CHECKED = 3             # the last frames of each phase
TOLERANCE = 3           # pixel clocks, for the way through the clock domain crossing

# The real set. phase: (period of the pixel clock in ps, pixel clocks per pixel of the core, distance of the
# HDMI picture to the picture of the core at the start in pixel clocks). The scaler needs three HDMI lines to
# start, so the genlock measures 2600 (480p) or 5000 (720p) more than this at first. This has to be near the
# wanted distance: the number of frames of each phase in tb_genlock_picture.vhd is made for these starts.
P480, P720 = (37037, 4, 27000), (13468, 12, 74250)
REAL = {5: P480 + (52000,), 6: P480 + (52000,), 7: P480 + (52000,), 8: P480 + (115000,), 9: P720 + (146000,)}
FRAMES = {P480: 858 * 525, P720: 1650 * 750}
MARGIN = 500000         # ns: the shortest time between writing and reading a line, and from there to the next writing

# name: (file, text, replacement, the phase that finds it)
DEFECTS = {
    "both fields are followed": (
        "hdmi_genlock_ref.vhd", "interlaced := field_i xor field_last;", "interlaced := '0';", 2),
    "one field is followed, with the whole correction in each frame": (
        "digital_pipeline.vhd", "half_i    => hdmi_ref_half,", "half_i    => '0',", 2),
    "the reference ignores the zoom-in": (
        "digital_pipeline.vhd", "elsif video_hblank_i = '0' and video_vblank_i = '0' then",
        "elsif <<signal .tb_genlock_picture.i_box.i_framework.i_av_pipeline.video_hblank_i : std_logic>> = '0' and "
        "<<signal .tb_genlock_picture.i_box.i_framework.i_av_pipeline.video_vblank_i : std_logic>> = '0' then", 3),
    "always 2.0 ms": (
        "hdmi_genlock_ref.vhd", "if need > 2 * clk_khz_i then", "if false then", 4),
}


def small_mode():
    path = os.path.join(stage.ROOT, "M2M", "vhdl", "av_pipeline", "video_modes_pkg.vhd")
    text = open(path, encoding="utf-8").read()
    record = re.search(r"constant C_HDMI_720p_50 : video_modes_t := \(.*?\n   \);", text, re.S).group(0)
    changed = record
    for field, value in SMALL.items():
        changed = re.sub(r"(\b%s\s*=> )\d+" % field, r"\g<1>%d" % value, changed)
    return re.escape(record), changed


def run(folder, first, last, defect=None):
    """Return {phase: [frame]}. A frame has the rows (line, picture) and the numbers that the bench prints."""
    real = first in REAL
    bench = stage.Stage(folder)
    if not real:
        bench.change("video_modes_pkg.vhd", *small_mode())
    windows = ", ".join("%d => (LEFT => %d, TOP => %d, WIDTH => %d, HEIGHT => %d)" % ((i,) + window)
                        for i, window in enumerate(REAL_WINDOWS if real else SMALL_WINDOWS))
    bench.change("globals.vhd", r"(?m)^constant HDMI_VIEW\s*:\s*hdmi_view_cfg_t\s*:=[^;]*;",
                 "constant HDMI_VIEW : hdmi_view_cfg_t := %s;" % (
                     VIEW % ("C_HDMI_FIT_4_3" if real else "C_HDMI_FIT_FULL_FRAME")))
    bench.change("globals.vhd", r"(?m)^constant HDMI_ZOOM_WINDOWS\s*:\s*zoom_windows_t\s*:=[^;]*;",
                 "constant HDMI_ZOOM_WINDOWS : zoom_windows_t := (%s);" % windows)
    # Two expressions of the scaler are negative for a moment after the start. The hardware wraps,
    # a simulator stops. They get the wrap in writing.
    bench.change("ascal.vhd", re.escape("o_pshift<=o_off(0) -1;"), "o_pshift<=(o_off(0) + 15) MOD 16;")
    bench.change("ascal.vhd", re.escape("o_ihsizem<=o_ihsize + o_off(0) - 2;"),
                 "o_ihsizem<=(o_ihsize + o_off(0) + 4094) MOD 4096;")
    if defect:
        bench.change(defect[0], re.escape(defect[1]), defect[2])
    bench.compile_framework(["framework", "av_pipeline", "crop", "digital_pipeline", "hdmi_genlock_ref",
                             "hdmi_genlock", "ascal", "avm_decrease"])
    bench.compile("tb_genlock_picture.vhd")
    generics = ["G_FIRST=%d" % first, "G_LAST=%d" % last]
    if real:
        period, pixel, khz, distance = REAL[first]
        # The first visible line of the picture that the scaler gets starts so long before the second HDMI frame
        line = PHASES[first][4] / (262.5 if first in INTERLACED else 262 if first == 9 else 263)
        start = FRAMES[(period, pixel, khz)] - distance - PHASES[first][2] * line
        generics += ["G_HDMI_PS=%d" % period, "G_VIDEO_CLOCKS=%d" % pixel, "G_HR_PS=10000", "G_LATENCY=40",
                     "G_START=%d" % start]
    output = bench.run("tb_genlock_picture", *generics)
    frames = {}
    for phase, rows, numbers in re.findall(r"^FRAME phase=(\d) rows=(\S*) (.*)", output, re.M):
        frame = {name: int(value) for name, value in (word.split("=") for word in numbers.split())}
        frame["rows"] = [tuple(int(value) for value in row.split(":")) for row in rows.split(",") if row]
        frames.setdefault(int(phase), []).append(frame)
    return frames


def check(frames, first, last):
    """Return what is wrong."""
    errors = []
    for phase in range(first, last + 1):
        found = frames.get(phase, [])[-CHECKED:]
        if len(found) != CHECKED:
            errors.append("phase %d: frames are missing" % phase)
            continue
        lengths = [frame["clocks"] for frame in found]
        if PHASES[phase] is None:
            longest = [frame["longest"] for frame in found]
            if set(lengths) != {FRAME} or set(longest) != {LINE}:
                errors.append("phase %d: the frames have %s pixel clocks, the longest lines %s" % (
                    phase, lengths, longest))
            continue
        height, rows, top, bottom, length = PHASES[phase]
        if any(abs(clocks - length) > TOLERANCE for clocks in lengths):
            errors.append("phase %d: the frames have %s pixel clocks, wanted %d" % (phase, lengths, length))
        before = None
        for number, frame in enumerate(found):
            what = "phase %d, frame %d" % (phase, number)
            shown = check_picture(what, frame["rows"], height, rows, top, bottom, phase in INTERLACED, errors)
            if shown is None:
                continue
            if before is not None and (shown - before) % 256 != 1:
                errors.append("%s: shows picture %d after %d" % (what, shown, before))
            before = shown
            if phase in REAL and min(frame["behind"], frame["before"]) < MARGIN:
                errors.append("%s: the scaler reads a line %.2f ms after the core has written it and %.2f ms "
                              "before it writes the next one" % (what, frame["behind"] / 1e6, frame["before"] / 1e6))
    return errors


def check_picture(what, all_rows, height, rows, top, bottom, interlaced, errors):
    """Check the rows of an HDMI frame. Return the number of the newest picture in it."""
    if len(all_rows) != height or any(all_rows[row][0] for row in range(height) if row not in rows):
        errors.append("%s: the picture is not in its rows" % what)
        return None
    picture = [all_rows[row] for row in rows]
    lines = [line for line, _ in picture]
    if lines[0] != top % 256 or lines[-1] != bottom % 256 or any(
            (b - a) % 256 > 1 for a, b in zip(lines, lines[1:])) or (
            sum((b - a) % 256 for a, b in zip(lines, lines[1:])) != bottom - top):
        errors.append("%s: the lines are %s" % (what, lines))
    # Interlaced, the even and the odd rows are two fields
    groups = [picture[0::2], picture[1::2]] if interlaced else [picture]
    shown = []
    for group in groups:
        numbers = [number for _, number in group]
        if len(set(numbers)) != 1:
            tear = next(i for i in range(len(numbers)) if numbers[i] != numbers[0])
            errors.append("%s: a tear line: row %d shows picture %d and the first one picture %d" % (
                what, rows[tear * len(groups)], numbers[tear], numbers[0]))
        shown.append(numbers[0])
    if len(shown) == 2 and (shown[0] - shown[1]) % 256 not in (1, 255):
        errors.append("%s: the fields %s do not belong together" % (what, shown))
    return max(shown, key=lambda number: (number - shown[0] + 128) % 256)


def show(frames, verbose):
    for phase, some in sorted(frames.items()):
        if verbose:
            for frame in some:
                # neighboring rows of the same picture together: number of rows x picture
                groups = []
                for _, number in frame["rows"]:
                    if groups and groups[-1][1] == number:
                        groups[-1][0] += 1
                    else:
                        groups.append([1, number])
                print("phase %d: %d clocks, longest line %d, read %.3f ms after and %.3f ms before the writer: %s" % (
                    phase, frame["clocks"], frame["longest"], frame["behind"] / 1e6, frame["before"] / 1e6,
                    " ".join("%dx%d" % tuple(group) for group in groups[:8]) + (" ..." if len(groups) > 8 else "")))
        last = some[-CHECKED:]
        print("phase %d: %d frames, the last ones have %s pixel clocks%s" % (
            phase, len(some), ", ".join(str(frame["clocks"]) for frame in last),
            ", read %.2f ms after and %.2f ms before the writer" % (
                min(frame["behind"] for frame in last) / 1e6, min(frame["before"] for frame in last) / 1e6)
            if phase in REAL else ""))


def main():
    arguments = [argument for argument in sys.argv[1:] if argument != "-v"]
    verbose = len(arguments) < len(sys.argv) - 1
    what = arguments[0] if arguments else "small"
    if what not in ("small", "defects", "real") or len(arguments) > (2 if what == "real" else 1):
        print(__doc__)
        return 2
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-genlock-picture.")
    try:
        if what == "defects":
            for number, (name, defect) in enumerate(DEFECTS.items()):
                phase = defect[3]
                frames = run(os.path.join(build, str(number)), phase, phase, defect)
                show(frames, verbose)
                found = check(frames, phase, phase)
                print("%s: %s" % (name, found[0] if found else "not found"))
                if not found:
                    errors.append("the bench does not find the defect: %s" % name)
        else:
            sets = [(0, 4)] if what == "small" else [(phase, phase) for phase in REAL]
            for first, last in sets if len(arguments) < 2 else [(int(arguments[1]),) * 2]:
                frames = run(os.path.join(build, str(first)), first, last)
                show(frames, verbose)
                errors += check(frames, first, last)
    except stage.Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(build)
    for error in errors[:10]:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
