#!/usr/bin/env python3
# --------------------------------------------------------------------------------------------------
# MiSTer2MEGA65 Framework
#
# Bench: the scandoubler of the analog output, with the plain line doubler and with MiSTer's Hq2x
#
#    ./run.py [quick|full] [--keep]
#
# Icarus Verilog runs the real video_mixer.sv, scandoubler.v, hq2x.sv, video_freezer.sv and
# gamma_corr.sv with the rasters of tb_scandoubler.v. check_scandoubler.py judges the traces, its
# head defines every check:
#
#    lines  Every input line is shown on two output lines, complete, each pixel once and with the
#           right length.
#    same   Two traces are equal clock for clock, one of them shifted by a number of clocks.
#    red    MiSTer's Hq2x with two clocks per pixel has to fail, and only by losing every second
#           pixel. This proves that the checker sees lost pixels.
#
# quick: small frames, for the gate. full: many more rasters at the full height of a PAL frame.
#
# Ends with "RESULT: PASS" (exit status 0) or "RESULT: FAIL ..." (exit status 1).
# Needs Icarus Verilog (iverilog and vvp).
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
# --------------------------------------------------------------------------------------------------

import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
MIXER = os.path.join(HERE, "..", "..", "controllers", "MiSTer")
SOURCES = [os.path.join(HERE, "tb_scandoubler.v")] + \
          [os.path.join(MIXER, name) for name in ("video_mixer.sv", "scandoubler.v", "hq2x.sv",
                                                  "video_freezer.sv", "gamma_corr.sv")]

SMALL = "VLINES=48 VBEND=10 LOGFROM=1 STOPLINE=15 "   # 48 lines, lines 0 to 10 are blank
PAL = "LOGFROM=1 STOPLINE=30 "                        # 313 lines, lines 0 to 25 are blank


# Each entry: name, parameters of the bench without LD, checks.
#    "lines ..."  with the plain line doubler
#    "red ..."    with Hq2x
#    "same N"     both, the plain line doubler is N clocks earlier

def cells(frame, prefix, lines):
    two = "FRAMES=2 " + frame
    three = "FRAMES=3 " + frame
    hs = " --hs-period 908 --min-lines %d" % lines
    any_hs = " --min-lines %d" % lines
    return [
        # Two clocks per pixel: too fast for Hq2x
        (prefix + "2 clocks per pixel", two + "P0=2 P1=2", ["lines" + hs, "red" + any_hs]),
        (prefix + "4 clocks per pixel", two + "P0=4 P1=4", ["lines" + hs, "same 908"]),
        (prefix + "2 clocks, interlaced", three + "P0=2 P1=2 LACE=1",
         ["lines --hs-period 908 --min-lines %d" % (2 * lines)]),
        (prefix + "switch from 4 to 2 clocks", two + "P0=4 P1=2 SW=1", ["lines" + any_hs]),
        # Other rasters of 454 pixels
        (prefix + "3 clocks per pixel", two + "GEN=1 P0=3 P1=3",
         ["lines --hs-period 681" + any_hs]),
        # The edges of the blanking move, as with an analog overscan in front of the scandoubler
        (prefix + "hblank 1 clock late", two + "P0=2 P1=2 HBDLY=1", ["lines" + hs]),
        (prefix + "hblank moves from line to line", two + "P0=2 P1=2 HBJIT=1 SEED=6",
         ["lines --moving-window" + any_hs]),
        (prefix + "vblank 1 clock after hblank", two + "P0=2 P1=2 VBDLY=1",
         ["lines --vertical" + hs]),
        (prefix + "vblank with hsync", two + "P0=4 P1=4 VBHS=1", ["lines" + hs, "same 908"]),
        # A core with 54 MHz and the pixel rate of PAL video, 13.5 MHz: 864 pixels, 720 visible
        (prefix + "720 pixels, 4 clocks", two + "GEN=1 PIXELS=864 HBOFF=169 P0=4 P1=4",
         ["lines --hs-period 1728" + any_hs, "same 1728"]),
        # More visible pixels than Hq2x can store: 883
        (prefix + "883 visible pixels", two + "GEN=1 PIXELS=960 P0=4 P1=4",
         ["lines --hs-period 1920" + any_hs]),
        # The pixel rate of the Game Boy
        (prefix + "10 clocks per pixel", two + "GEN=1 P0=10 P1=10",
         ["lines --hs-period 2270" + any_hs, "same 2270"]),
        # Without the scandoubler (15 kHz) the choice must not matter
        (prefix + "scandoubler off", two + "SD=0 P0=4 P1=4", ["same 0"]),
    ]


def more_cells():
    two = "FRAMES=2 " + PAL
    result = []
    for n in (1, 2, 3):
        result.append(("PAL, 4 clocks, hblank %d late" % n, two + "P0=4 P1=4 HBDLY=%d" % n,
                       ["lines --hs-period 908", "same 908"]))
    for n in (2, 3):
        result.append(("PAL, 2 clocks, hblank %d late" % n, two + "P0=2 P1=2 HBDLY=%d" % n,
                       ["lines --hs-period 908"]))
    for clocks in (2, 4):
        p = "P0=%d P1=%d " % (clocks, clocks)
        wide = ["lines --hs-period 908"] + (["same 908"] if clocks == 4 else [])
        result.append(("PAL, %d clocks, wide window" % clocks, two + p + "HBON=36 HBOFF=71", wide))
        for n in (1, 3):
            result.append(("PAL, %d clocks, vblank %d after hblank" % (clocks, n),
                           two + p + "VBDLY=%d" % n, ["lines --vertical --hs-period 908"]))
        result.append(("PAL, %d clocks, hblank jumps by 7" % clocks,
                       two + p + "STEPD=7 STEPF=2", ["lines --moving-window"]))
    result += [
        ("PAL, 4 clocks, interlaced", "FRAMES=3 " + PAL + "P0=4 P1=4 LACE=1",
         ["lines --hs-period 908", "same 908"]),
        ("PAL, switch from 2 to 4 clocks", two + "P0=2 P1=4 SW=1", ["lines"]),
        ("PAL, 4 clocks, hblank moves", two + "P0=4 P1=4 HBJIT=1 SEED=6",
         ["lines --moving-window"]),
        ("PAL, 2 clocks, hblank 2 late, vblank 1 later", two + "P0=2 P1=2 VBDLY=1 HBDLY=2",
         ["lines --vertical --hs-period 908"]),
        ("PAL, 5 clocks", two + "GEN=1 P0=5 P1=5", ["lines --hs-period 1135", "same 1135"]),
        ("PAL, 8 clocks", two + "GEN=1 P0=8 P1=8", ["lines --hs-period 1816", "same 1816"]),
    ]
    return result


class Failure(Exception):
    pass


def run(command, cwd):
    result = subprocess.run(command, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            universal_newlines=True)
    return result.returncode, result.stdout


def simulate(folder, parameters, doubler):
    """Returns the trace file"""
    folder = os.path.join(folder, "doubler" if doubler else "hq2x")
    os.mkdir(folder)
    command = ["iverilog", "-g2012", "-o", "sim.vvp", "-s", "tb_scandoubler"]
    for parameter in ["LD=%d" % doubler] + parameters.split():
        command += ["-P", "tb_scandoubler." + parameter]
    for step in (command + SOURCES, ["vvp", "-n", "sim.vvp"]):
        status, output = run(step, folder)
        if status != 0:
            print("\n".join(output.splitlines()[-10:]))
            raise Failure("%s ended with status %d" % (step[0], status))
    return os.path.join(folder, "trace.txt")


def check(arguments, traces, kind):
    checker = [sys.executable, "-I", os.path.join(HERE, "check_scandoubler.py")]
    if kind == "same":
        # The control of the checker compares with one more clock of shift
        command = checker + ["same", traces[1], traces[0], "--shift", arguments[0]]
        status, output = run(command, None)
        good = status == 0
        note = re.search(r"\): (\d+ clocks)", output)
        note = "equal on %s" % note.group(1) if good and note else ""
    else:
        doubler = 0 if kind == "red" else 1
        status, output = run(checker + ["lines", traces[doubler]] + arguments, None)
        signature = re.search(r"^SIGNATURE (.*)$", output, flags=re.M)
        signature = signature.group(1) if signature else "none printed"
        if kind == "red":
            good = status == 1 and signature == "decimated"
            note = "loses every second pixel, as expected" if good else "signature: " + signature
        else:
            good = status == 0
            note = "; ".join(re.findall(r"^CLASS P\d+ (lines=\d+ ok=\d+)", output, flags=re.M))
    if not good:
        print("\n".join(output.splitlines()[-15:]))
    return good, note


def main():
    arguments = sys.argv[1:]
    keep = "--keep" in arguments
    mode = [a for a in arguments if a != "--keep"] or ["quick"]
    if mode not in (["quick"], ["full"]):
        sys.exit("usage: %s [quick|full] [--keep]" % sys.argv[0])
    todo = cells(SMALL, "", 70)
    if mode == ["full"]:
        todo += cells(PAL, "PAL, ", 500) + more_cells()

    build = tempfile.mkdtemp(prefix="m2m-scandoubler.")
    failed = total = 0
    try:
        if not shutil.which("iverilog") or not shutil.which("vvp"):
            raise Failure("iverilog or vvp not found")
        for number, (name, parameters, checks) in enumerate(todo):
            folder = os.path.join(build, str(number))
            os.mkdir(folder)
            kinds = [c.split()[0] for c in checks]
            traces = {}
            if "lines" in kinds or "same" in kinds:
                traces[1] = simulate(folder, parameters, 1)
            if "red" in kinds or "same" in kinds:
                traces[0] = simulate(folder, parameters, 0)
            for one in checks:
                kind, rest = one.split()[0], one.split()[1:]
                good, note = check(rest, traces, kind)
                total += 1
                failed += not good
                print("%s  %-5s  %s%s" % ("ok  " if good else "FAIL", kind, name,
                                          "  (%s)" % note if note else ""), flush=True)
            if not keep:
                shutil.rmtree(folder)      # the traces are large
        if failed:
            raise Failure("%d of %d checks" % (failed, total))
        print("RESULT: PASS")
        return 0
    except (Failure, OSError) as problem:
        print("RESULT: FAIL %s" % problem)
        return 1
    finally:
        if keep:
            print("build folder: %s" % build, file=sys.stderr)
        else:
            shutil.rmtree(build, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
