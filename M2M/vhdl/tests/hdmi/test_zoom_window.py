#!/usr/bin/env python3
"""The window of "Zoom-in": the numbers in globals.vhd have to be the part of the picture that is left.

    test_zoom_window.py

Runs tb_zoom_window.vhd with the windows of CORE/vhdl/globals.vhd as they are, and with two
different windows: the one of the Game Boy Color core and a second one, so that the selector
qnice_zoom_window_o has something to select.

Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import shutil
import sys
import tempfile

import stage

SETTING = r"(?m)^constant HDMI_ZOOM_WINDOWS\s*:\s*zoom_windows_t\s*:=[^;]*;"
TWO = ((48, 41, 160, 144), (30, 22, 100, 90))    # LEFT, TOP, WIDTH and HEIGHT of both


def run(name, windows, clocks, folder, errors):
    """Run the bench with these windows, or with the ones of the core if there are none."""
    bench = stage.Stage(folder)
    if windows:
        bench.change("globals.vhd", SETTING, "constant HDMI_ZOOM_WINDOWS : zoom_windows_t := (%s);" % ", ".join(
            "%d => (LEFT => %d, TOP => %d, WIDTH => %d, HEIGHT => %d)" % ((i,) + window)
            for i, window in enumerate(windows)))
    bench.compile_framework(["framework", "av_pipeline", "digital_pipeline", "crop"])
    bench.compile("tb_zoom_window.vhd")
    output = bench.run("tb_zoom_window", "G_CE=%d" % clocks)
    sizes = [int(size) for size in re.search(r"^SIZES (.*)", output, re.M).group(1).split()]
    found_windows, (width, height) = (tuple(sizes[0:4]), tuple(sizes[4:8])), sizes[8:]
    if windows and windows != found_windows:
        raise stage.Failure("%s: the bench runs with %s" % (name, found_windows))
    windows = found_windows
    lines = re.findall(r"^WINDOW order=(\d) view=(\d) (.*)", output, re.M)
    print("%s: %s, picture %dx%d" % (name, windows, width, height))
    if len(lines) != 6:
        errors.append("%s: %d lines, not 6" % (name, len(lines)))
    for order, view, found in lines:
        if view == "0":
            first_x, first_y, wide, high = 0, 0, width, height
        else:
            first_x, first_y, wide, high = windows[int(view) - 1]
            # A core that ends the vertical blanking before the horizontal one has one hidden line
            # less: see TOP in globals.vhd
            first_y -= int(order)
        wanted = "x=%d-%d y=%d-%d pixels=%d" % (
            first_x, first_x + wide - 1, first_y, first_y + high - 1, wide * high)
        if found != wanted:
            errors.append("%s, order %s, view %s: %s, wanted %s" % (name, order, view, found, wanted))


def main():
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-zoom-window.")
    try:
        run("globals.vhd", None, 1, os.path.join(build, "core"), errors)
        run("two windows", TWO, 2, os.path.join(build, "two"), errors)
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
