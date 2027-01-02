#!/usr/bin/env python3
"""What the HDMI path makes of every video mode of C_VIDEO_MODES.

    test_modes.py

Runs tb_hdmi_modes.vhd twice: with the default view (4:3, and zoom-in fills the frame)
and with a view that asks for real shapes and sizes. Then it checks the output in two
ways:

1. Every number against the lists modes_default.txt and modes_aspect.txt. A change
   of the video path that moves a number has to be on purpose.
2. Against rules that do not come from the VHDL code: the frame rate follows from the
   clock that video_out_clock.vhd really makes, the audio clock too, and the picture has
   the wanted shape on the screen of the display that the mode is made for. In a raw mode
   HDMI has to follow the core, so the rule is that the genlock can stretch an HDMI frame
   to the length of a frame of the core. And each raw mode has to be the one that
   video_mode_raw finds for the modes with the same picture.

When you add a mode, add its display and its frame rate to MODES below. For a raw mode
this is the frame rate of the core. The test then checks the new mode by the rules and
prints the two lines that belong into the lists.

Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import shutil
import sys
import tempfile
from fractions import Fraction

import stage

sys.path.insert(0, os.path.join(stage.ROOT, "M2M", "tools"))
import mmcm_tables  # noqa: E402

# mode: (shape of the display, frames per second). 59.9401 is 27 MHz / (858 * 525), the frame rate
# of the picture of the demo core, if it had 480 lines.
MODES = {
    "c_video_hdmi_16_9_50":   ((16, 9), 50),
    "c_video_hdmi_16_9_60":   ((16, 9), 60),
    "c_video_hdmi_4_3_50":    ((4, 3), 50),
    "c_video_hdmi_5_4_50":    ((5, 4), 50),
    "c_video_hdmi_640_60":    ((4, 3), 60),
    "c_video_hdmi_720_5994":  ((4, 3), 59.94),
    "c_video_svga_800_60":    ((4, 3), 60.32),
    "c_video_hdmi_16_9_5994": ((16, 9), 59.94),
    "c_video_hdmi_5_4_5994":  ((5, 4), 59.94),
    "c_video_hdmi_16_9_50_raw":   ((16, 9), 50),
    "c_video_hdmi_4_3_50_raw":    ((4, 3), 50),
    "c_video_hdmi_5_4_50_raw":    ((5, 4), 50),
    "c_video_hdmi_16_9_5994_raw": ((16, 9), Fraction(27000000, 858 * 525)),
    "c_video_hdmi_720_5994_raw":  ((4, 3), Fraction(27000000, 858 * 525)),
    "c_video_hdmi_5_4_5994_raw":  ((5, 4), Fraction(27000000, 858 * 525)),
}

GENLOCK_STRETCH = 3000      # pixel clocks per frame: 4080 is the most, but then it never finds its place

# name of the list: (HDMI_VIEW, wanted shape of the normal view, of the zoomed-in view, its sizes)
FULL = None
VIEWS = {
    "default": ("C_HDMI_VIEW_LEGACY", (4, 3), FULL, [(1, 1)] * 4),
    "aspect": ("""make_hdmi_view_cfg(C_HDMI_FIT_4_3, C_HDMI_FIT_10_9,
        (0 => C_HDMI_SCALE_FULL, 1 => make_hdmi_scale(2, 3), 2 => make_hdmi_scale(1, 2), 3 => make_hdmi_scale(4, 5)))""",
               (4, 3), (10, 9), [(1, 1), (2, 3), (1, 2), (4, 5)]),
}


def clocks():
    """Return {selector: pixel clock in Hz}, read back from the registers of video_out_clock.vhd."""
    result = {}
    path = os.path.join(stage.ROOT, "M2M", "vhdl", "controllers", "HDMI", "video_out_clock.vhd")
    # sel 0000 to 0111 are in the first function, 1000 and up in the second one. The other codes load
    # the table of 0010.
    first = {"cfg_tbl": 0, "cfg_tbl_raw": 8}
    for table in mmcm_tables.parse_vhdl(path):
        mult, divclk, _, divide = mmcm_tables.decode(table["rows"])
        result[first[table["function"]] + (table["base"] >> 5)] = Fraction(100000000) * mult / divclk / divide
    return {sel: result.get(sel, result[2]) for sel in range(16)}


def rectangle(text):
    """Return ((left, right), (top, bottom)), all inclusive."""
    return tuple(tuple(int(value) for value in part.split("-")) for part in text.split(","))


def near(value, wanted, tolerance):
    return abs(value - wanted) <= tolerance


def check_rectangle(what, rect, frame, display, shape, size, errors):
    """The picture is centered, has the wanted shape on the display and is as large as possible."""
    pixels = []
    for (first, last), total in zip(rect, frame):
        pixels.append(last - first + 1)
        if first < 0 or last >= total or not 0 <= (total - 1 - last) - first <= 1:
            errors.append("%s: %s is not centered in %dx%d" % (what, rect, frame[0], frame[1]))
    largest = [Fraction(frame[0]), Fraction(frame[1])]
    if shape is not FULL:
        # The display shows the frame on its whole screen: width and height of the picture in
        # units of the height of the screen
        ratio = Fraction(shape[0] * display[1], shape[1] * display[0])
        largest = [frame[0] * min(ratio, 1), frame[1] * min(1 / ratio, 1)]
    for value, wanted in zip(pixels, largest):
        # rounded twice: the full size, then the fraction of it
        if not near(value, wanted * Fraction(*size), 1 if size != (1, 1) else Fraction(1, 2)):
            errors.append("%s: %dx%d, wanted %.1fx%.1f" % (
                what, pixels[0], pixels[1], largest[0] * Fraction(*size), largest[1] * Fraction(*size)))
            break


def check(line, view, pixel_clocks, errors):
    fields = dict(field.split("=", 1) for field in line.split()[2:])
    mode = line.split()[1]
    if mode not in MODES:
        errors.append("%s: add its display and its frame rate to MODES in test_modes.py" % mode)
        return
    display, rate = MODES[mode]
    h = [int(value) for value in fields["h"].split(",")]
    v = [int(value) for value in fields["v"].split(",")]
    clock = pixel_clocks[int(fields["sel"], 2)]
    raw = fields["genlock"] == "true"
    if raw != mode.endswith("_raw"):
        errors.append("%s: the name does not fit to GENLOCK => %s" % (mode, fields["genlock"]))
    if raw:
        missing = clock / rate - h[3] * v[3]
        if not 0 <= missing <= GENLOCK_STRETCH:
            errors.append("%s: the genlock would have to add %.1f pixel clocks to each frame" % (mode, missing))
        if v[3] - v[2] < 20:
            errors.append("%s: the vertical back porch has less than 20 lines" % mode)
    elif not near(clock / (h[3] * v[3]), rate, 0.02):
        errors.append("%s: %.3f frames per second, wanted %s" % (mode, clock / (h[3] * v[3]), rate))
    # The display calculates the audio clock from CTS: 128 * 48000 Hz = pixel clock * N / CTS. The
    # audio clock stands still in this bench, so this is CTS without the fraction, see
    # test_audio_clock.py.
    rest = clock * int(fields["n"]) / (128 * 48000) - int(fields["cts"])
    if not 0 <= rest < 1:
        errors.append("%s: CTS is %s, wanted %.3f, rounded down" % (mode, fields["cts"], rest + int(fields["cts"])))
    if not (h[0] < h[1] < h[2] < h[3] and v[0] < v[1] < v[2] < v[3]):
        errors.append("%s: the sync pulse is not in the blanking" % mode)
    _, normal, zoomed, sizes = VIEWS[view]
    frame = (h[0], v[0])
    check_rectangle(mode + " view", rectangle(fields["view"]), frame, display, normal, (1, 1), errors)
    for i, size in enumerate(sizes):
        check_rectangle("%s zoom%d" % (mode, i), rectangle(fields["zoom%d" % i]), frame, display, zoomed, size, errors)


def check_twins(lines, errors):
    """video_mode_raw leads from a mode to the raw mode with the same picture for the same display."""
    modes = {line.split()[1]: dict(field.split("=", 1) for field in line.split()[2:]) for line in lines}
    twins = set()
    for mode, fields in modes.items():
        twin = fields["raw"]
        if twin == mode:
            continue
        twins.add(twin)
        both = (fields, modes[twin])
        if both[1]["genlock"] != "true" or both[0]["genlock"] == "true":
            errors.append("%s: %s is not its raw mode" % (mode, twin))
        if len({(f["view"], f["zoom0"], f["h"].split(",")[0], f["v"].split(",")[0], f["vic"]) for f in both}) != 1 \
                or MODES[mode][0] != MODES[twin][0]:
            errors.append("%s: its raw mode %s shows another picture" % (mode, twin))
        # "Raw" must not change the sync polarity: a display that takes one mode has to take the other
        if twin == mode + "_raw" and both[0]["pol"] != both[1]["pol"]:
            errors.append("%s: pol is %s, in its raw mode %s" % (mode, both[0]["pol"], both[1]["pol"]))
    for mode, fields in modes.items():
        if fields["genlock"] == "true" and mode not in twins:
            errors.append("%s: video_mode_raw does not find this mode" % mode)


def run(view, folder):
    """Run the bench and return its lines, one for each mode."""
    bench = stage.Stage(folder)
    bench.change("globals.vhd", r"(?m)^constant HDMI_VIEW\s*:\s*hdmi_view_cfg_t\s*:=[^;]*;",
                 "constant HDMI_VIEW : hdmi_view_cfg_t := %s;" % VIEWS[view][0])
    # The lists are made for this size of the menu, whatever the core has
    bench.change("globals.vhd", r"(?m)^constant VGA_DX\s*:\s*natural\s*:=[^;]*;", "constant VGA_DX : natural := 720;")
    bench.change("globals.vhd", r"(?m)^constant VGA_DY\s*:\s*natural\s*:=[^;]*;", "constant VGA_DY : natural := 576;")
    bench.compile_framework(["framework", "av_pipeline", "digital_pipeline", "hdmi_genlock"])
    bench.compile("tb_hdmi_modes.vhd")
    return re.findall(r"^MODE .*", bench.run("tb_hdmi_modes"), re.M)


def main():
    pixel_clocks = clocks()
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-hdmi-modes.")
    try:
        for view in VIEWS:
            lines = run(view, os.path.join(build, view))
            wanted = open(os.path.join(stage.HERE, "modes_%s.txt" % view), encoding="utf-8").read().split("\n")
            wanted = {line.split()[1]: line for line in wanted if line.startswith("MODE ")}
            print("%s: %d modes" % (view, len(lines)))
            found = [line.split()[1] for line in lines]
            check_twins(lines, errors)
            for line in lines:
                check(line, view, pixel_clocks, errors)
                mode = line.split()[1]
                if wanted.get(mode) != line:
                    errors.append("%s in modes_%s.txt:\n   there: %s\n   now:   %s" % (
                        mode, view, wanted.get(mode, "nothing"), line))
            for mode in list(MODES) + list(wanted):
                if mode not in found:
                    errors.append("%s: the mode %s is missing" % (view, mode))
    except stage.Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(build)
    for error in errors:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
