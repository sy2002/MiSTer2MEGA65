#!/usr/bin/env python3
"""Does the build stop when the frame buffer of the HDMI scaler grows into the memory of the core?

The check itself is in CORE/vhdl/mega65.vhd: two assertions. This test elaborates MEGA65_Core for a
board with the frame buffer in the HyperRAM (R3) and for one with the frame buffer in the SDRAM (R6).
First it takes globals.vhd as it is, and the build has to go on. Then it changes the picture and the
memory map, and compares what the assertions say with what is right. It also compares the size in the
assertions with the one in digital_pipeline.vhd.

Needs nvc ($NVC or nvc on the path). The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", "..", "..", ".."))
sys.path.insert(0, os.path.join(REPO, "M2M", "tools"))
sys.dont_write_bytecode = True
import check_vhdl  # noqa: E402
import cut_entity  # noqa: E402

GLOBALS = "CORE/vhdl/globals.vhd"
MEGA65 = "CORE/vhdl/mega65.vhd"
MESSAGE = "frame buffer of the HDMI scaler"

# The first region of the core in globals.vhd, as the assertion in mega65.vhd names it. Change both when
# your core has another name for it.
REGION = "C_HMAP_DEMO"

# VGA_DX, VGA_DY, first window of the core (8 kB each), and whether the build may go on on R3 and R6
CASES = [
    None,                                   # globals.vhd as it is
    (720,  576,  0x0200, True,  True),      # 1.2 MB, so 2 MB, and the core starts at 4 MB
    (720,  576,  0x0100, True,  True),      # 2 MB up to the first byte of the core
    (720,  576,  0x00FF, False, True),      # one window too many
    (720,  576,  0x0000, False, True),      # a core for R6 only: the whole HyperRAM is its own
    (1024, 768,  0x0200, True,  True),      # 2.4 MB, so 4 MB
    (1024, 768,  0x01FF, False, True),
    (1400, 1050, 0x0200, False, True),      # 4.4 MB, so 8 MB
    (1400, 1050, 0x0400, True,  True),
    (1920, 1600, 0x0400, False, False),     # 9.2 MB, more than the scaler can address
]


class Failed(Exception):
    pass


def read(path):
    with open(os.path.join(REPO, path), encoding="latin-1") as f:
        return f.read()


def nvc(folder, *arguments):
    command = [os.environ.get("NVC", "nvc"), "--std=2008", "-L", "."] + list(arguments)
    result = subprocess.run(command, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            universal_newlines=True, errors="replace")
    return result.returncode, result.stdout


def analyze(folder, *files):
    status, output = nvc(folder, "-a", "--relaxed", *files)
    if status != 0:
        print("\n".join(output.splitlines()[:20]))
        raise Failed("the sources do not analyze")


def set_constant(text, name, value):
    text, count = re.subn(r"(?m)^(\s*constant\s+%s\s*:[^;]*:=\s*)[^;]+;" % name, lambda m: m.group(1) + value + ";", text)
    if count != 1:
        raise Failed("%s: %d times %s" % (GLOBALS, count, name))
    return text


def test(folder):
    problems = []

    # The size of the frame buffer is written down twice
    expression = r"2\s*\*\*\s*f_log2\s*\(\s*%sVGA_DX\s*\*\s*%sVGA_DY\s*\*\s*3\s*\)"
    scaler = read("M2M/vhdl/av_pipeline/digital_pipeline.vhd")
    if not re.search(r"RAMSIZE\s*=>\s*to_unsigned\(" + expression % ("G_", "G_") + r"\s*,", scaler):
        problems.append("RAMSIZE in digital_pipeline.vhd has another formula than mega65.vhd")
    if not re.search(expression % ("", ""), read(MEGA65)):
        problems.append("mega65.vhd has another formula than RAMSIZE in digital_pipeline.vhd")
    bits = [int(re.search(r"constant\s+C_AVM_%s_SIZE\s*:\s*integer\s*:=\s*(\d+)" % name, scaler).group(1))
            for name in ("ADDRESS", "DATA")]
    if 2 ** bits[0] * bits[1] // 8 != 8 * 1024 * 1024:
        problems.append("the scaler no longer addresses 8 MB, correct the limit in mega65.vhd")

    files, _ = check_vhdl.read_list(os.path.join(HERE, "..", "static", "files.txt"))
    stubs = os.path.join(REPO, "M2M/vhdl/tests/stubs")
    for library in ("unisim", "xpm"):
        nvc(folder, "--work=" + library, "-a", os.path.join(stubs, library + "_vcomponents.vhd"))

    # mega65.vhd and all files with a package are real, the other entities get an empty body: only
    # the assertions have to run
    sources = {}
    for number, file in enumerate(files):
        sources[file] = os.path.join(REPO, file)
        text = read(file)
        code = cut_entity.blank_comments(text)
        if file != MEGA65 and not re.search(r"^\s*package\s+\w+\s+is\b", code, re.I | re.M):
            sources[file] = os.path.join(folder, "empty%d.vhd" % number)
            with open(sources[file], "w", encoding="latin-1") as f:
                f.write(cut_entity.cut(text, "all"))
    for case in CASES:
        text = read(GLOBALS)
        name, on_r3, on_r6 = "globals.vhd as it is", True, True
        if case:
            dx, dy, first, on_r3, on_r6 = case
            name = "%d x %d, core from window %04X" % (dx, dy, first)
            for constant, value in (("VGA_DX", str(dx)), ("VGA_DY", str(dy)), (REGION, 'x"%04X"' % first)):
                text = set_constant(text, constant, value)
        sources[GLOBALS] = os.path.join(folder, "globals.vhd")
        with open(sources[GLOBALS], "w", encoding="latin-1") as f:
            f.write(text)
        analyze(folder, *[sources[file] for file in files])
        for board, may_build in (("R3", on_r3), ("R6", on_r6)):
            status, output = nvc(folder, "--ieee-warnings=off", "-e", "--no-save", "-gG_BOARD=MEGA65_" + board,
                                 "MEGA65_Core", "-r", "--stop-time=0ns")
            stopped = MESSAGE in output
            if status != 0 and not stopped:
                print("\n".join(output.splitlines()[:20]))
                raise Failed("MEGA65_Core does not elaborate")
            right = stopped != may_build
            what = "%s, %s: %s" % (name, board, "stops" if stopped else "builds")
            print("   " + what + ("" if right else ", and that is wrong"))
            if not right:
                problems.append(what)
    return problems


def main():
    if not shutil.which(os.environ.get("NVC", "nvc")):
        print("RESULT: FAIL nvc not found")
        return 1
    folder = tempfile.mkdtemp(prefix="m2m-budget.")
    try:
        problems = test(folder)
    except Failed as reason:
        problems = [str(reason)]
    finally:
        shutil.rmtree(folder)
    print("RESULT: FAIL " + "; ".join(problems) if problems else "RESULT: PASS")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
