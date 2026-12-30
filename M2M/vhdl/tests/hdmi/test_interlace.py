#!/usr/bin/env python3
"""The scaler weaves the two fields of an interlaced picture into one steady picture.

    test_interlace.py [-v]

Runs tb_interlace.vhd with the real scaler twice:

1. As the design is. A progressive picture of 24 lines has to fill the 48 rows of the
   output, two rows for each line. The two fields of an interlaced picture have to give the
   rows 0, 1, 2 ... 47 in every HDMI frame.
2. With INTER => false, the setting for cores without interlace. Now each field fills the
   output by itself, so the rows have to jump from frame to frame: this proves that the
   bench sees the flicker. And the progressive pictures have to give exactly the same
   pixels and the same writes into the frame buffer as in the first run: a core without
   interlace gets what it always got.

-v prints the rows of every frame. Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last
line. Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import shutil
import sys
import tempfile

import stage

PROGRESSIVE = [row // 2 for row in range(48)]
WOVEN = list(range(48))

# A small HDMI mode instead of the first one of C_VIDEO_MODES, so that a frame takes
# 16,000 clocks and not 1.5 million. The raw mode with the same timing needs the back porch of 20 lines.
SMALL = {"H_PIXELS": 160, "H_FP": 16, "H_PULSE": 16, "H_BP": 16, "V_PIXELS": 48, "V_FP": 4, "V_PULSE": 3, "V_BP": 20}


def small_mode():
    path = os.path.join(stage.ROOT, "M2M", "vhdl", "av_pipeline", "video_modes_pkg.vhd")
    text = open(path, encoding="utf-8").read()
    record = re.search(r"constant C_HDMI_720p_50 : video_modes_t := \(.*?\n   \);", text, re.S).group(0)
    changed = record
    for field, value in SMALL.items():
        changed = re.sub(r"(\b%s\s*=> )\d+" % field, r"\g<1>%d" % value, changed)
    return re.escape(record), changed


def run(folder, interlace, phases):
    """Return ([(phase, rows)], checksum line)."""
    bench = stage.Stage(folder)
    bench.change("video_modes_pkg.vhd", *small_mode())
    bench.change("globals.vhd", r"(?m)^constant HDMI_VIEW\s*:\s*hdmi_view_cfg_t\s*:=[^;]*;",
                 "constant HDMI_VIEW : hdmi_view_cfg_t := make_hdmi_view_cfg(C_HDMI_FIT_FULL_FRAME, C_HDMI_FIT_FULL_FRAME);")
    # Two expressions of the scaler are negative for a moment after the start. The hardware wraps,
    # a simulator stops. They get the wrap in writing.
    bench.change("ascal.vhd", re.escape("o_pshift<=o_off(0) -1;"), "o_pshift<=(o_off(0) + 15) MOD 16;")
    bench.change("ascal.vhd", re.escape("o_ihsizem<=o_ihsize + o_off(0) - 2;"),
                 "o_ihsizem<=(o_ihsize + o_off(0) + 4094) MOD 4096;")
    if not interlace:
        bench.change("digital_pipeline.vhd", r"INTER\s*=> true,", "INTER => false,")
    bench.compile_framework(["framework", "av_pipeline", "crop", "digital_pipeline", "ascal", "avm_decrease"])
    bench.compile("tb_interlace.vhd")
    output = bench.run("tb_interlace", "G_PHASES=%d" % phases)
    frames = [(int(phase), [int(row) for row in rows.split(",") if row])
              for phase, rows in re.findall(r"^FRAME phase=(\d) rows=(.*)", output, re.M)]
    return frames, re.search(r"^SUM .*", output, re.M).group(0)


def steady(frames, phase):
    """The frames of a phase without the first ones: the scaler needs a few fields to notice a change."""
    return [rows for number, rows in frames if number == phase][4:]


def main():
    verbose = "-v" in sys.argv[1:]
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-interlace.")
    try:
        frames, checksum = run(os.path.join(build, "design"), True, 3)
        plain_frames, plain_checksum = run(os.path.join(build, "progressive"), False, 2)
        if verbose:
            for name, some in (("design", frames), ("INTER => false", plain_frames)):
                for phase, rows in some:
                    print("%s, phase %d: %s" % (name, phase, " ".join(map(str, rows))))
        for phase, wanted in ((0, PROGRESSIVE), (1, WOVEN), (2, PROGRESSIVE)):
            found = steady(frames, phase)
            wrong = [rows for rows in found if rows != wanted]
            print("phase %d: %d frames, %d wrong" % (phase, len(found), len(wrong)))
            if wrong or len(found) != 3:
                errors.append("phase %d: %s" % (phase, wrong[:1] or "frames are missing"))
        jumping = len({tuple(rows) for rows in steady(plain_frames, 1)})
        print("INTER => false: %d different pictures in phase 1" % jumping)
        if jumping < 2:
            errors.append("without interlace in the scaler nothing flickers: the bench proves nothing")
        print("progressive: " + checksum)
        if checksum != plain_checksum:
            errors.append("a progressive picture is not the same with INTER => false: " + plain_checksum)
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
