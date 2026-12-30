#!/usr/bin/env python3
"""The whole analog path in VGA Standard, from the raster of a core to the VGA connector.

    check_analog_pins.py [quick|full] [--keep]

Runs the real analog_pipeline.vhd with the overscan, the positioner and the sync
reshaper, and the real scandoubler between them (see mixer_file.vhd). The rasters and
the model of the window come from check_overscan.py. What has to come out at the pins:

* Every line of the window appears on two lines, each of them half as long as in the core. The
  scandoubler works in whole pixels, so an edge can be one pixel off.
* The distance between two HSYNC pulses is always the same, also during VSYNC. Only when the
  left edge or the position changes some of them may differ, once and beside VSYNC.
* The color is black in every clock of both sync pulses, and around them: at least four
  clocks (eight of the core) beside HSYNC, two lines (one of the core) before VSYNC and four
  behind it. This also holds for offsets that are too large, and for the longer pulses of
  the sync reshaper.
* The position moves the picture by its value, also together with the edges.

quick: two rasters. full: two more, one with the position, and one with MiSTer's Hq2x.

Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc and Icarus Verilog.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import argparse
import bisect
import os
import random
import shutil
import subprocess
import sys
import tempfile

from check_overscan import Failure, Field, HERE, NVC, Raster, Run

VHDL = os.path.join(HERE, "..", "..")
AV = os.path.join(VHDL, "av_pipeline")
MISTER = os.path.join(VHDL, "controllers", "MiSTer")
SOURCES = [os.path.join(AV, "video_modes_pkg.vhd"), os.path.join(VHDL, "tdp_ram.vhd"),
           os.path.join(VHDL, "2port2clk_ram.vhd")] + \
          [os.path.join(AV, name + ".vhd") for name in (
              "vga_osm", "vga_recover_counters", "video_overlay", "vga_sync_reshaper",
              "analog_positioner", "analog_overscan")] + \
          [os.path.join(HERE, "models.vhd"), os.path.join(HERE, "mixer_file.vhd"),
           os.path.join(AV, "analog_pipeline.vhd"), os.path.join(HERE, "tb_analog_pins.vhd")]
MIXER = [os.path.join(HERE, "tb_mixer_file.v")] + [os.path.join(MISTER, name) for name in (
    "video_mixer.sv", "scandoubler.v", "hq2x.sv", "video_freezer.sv", "gamma_corr.sv")]
FONT = os.path.join(VHDL, "..", "font", "Anikki-8x8-m2m.rom")


def call(command, cwd):
    done = subprocess.run(command, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          universal_newlines=True)
    if done.returncode != 0:
        raise Failure("%s\n%s" % (" ".join(command), done.stdout[-2000:]))
    return done.stdout


def simulate(run, pixel, reshaper, doubler, folder):
    """Returns the changes at the pins: (clock, HSYNC, VSYNC, color)"""
    with open(os.path.join(folder, "raster.txt"), "w") as output:
        output.write("\n".join(run.input()) + "\n")
    for name in ("mixer_in.txt", "mixer_out.txt"):
        if os.path.exists(os.path.join(folder, name)):
            os.remove(os.path.join(folder, name))
    bench = [NVC, "--std=2008", "-e", "-gG_HSYNC=%d" % reshaper[0], "-gG_VSYNC=%d" % reshaper[1],
             "-gG_PIXEL=%d" % pixel, "-gG_FONT=" + FONT, "tb_analog_pins",
             "-r", "--ieee-warnings=off", "tb_analog_pins"]
    call(bench, folder)
    call(["iverilog", "-g2012", "-o", "mixer.vvp", "-s", "tb_mixer_file", "-P", "tb_mixer_file.CE=%d" % pixel,
          "-P", "tb_mixer_file.LD=%d" % doubler] + MIXER, folder)
    call(["vvp", "-n", "mixer.vvp"], folder)
    call(bench, folder)
    with open(os.path.join(folder, "pins.txt")) as text:
        lines = [line.split() for line in text]
    return [(int(clock), values[0], values[1], values[2]) for clock, values in lines]


def intervals(changes, index):
    result = []
    for change in changes:
        if change[index] == "1" and (not result or result[-1][1] is not None):
            result.append([change[0], None])
        elif change[index] == "0" and result and result[-1][1] is None:
            result[-1][1] = change[0]
    return [tuple(i) for i in result if i[1] is not None]


def check(run, pixel, changes):
    r = run.raster
    errors = []
    half = r.total // 2
    hsync, vsync, color = (intervals(changes, i) for i in (1, 2, 3))
    used = run.used_offsets()
    begin, end = run.starts[3], run.starts[-1]        # the picture is steady from here on

    # HSYNC. A new left edge moves the lines once, in the VSYNC in which it is taken over. The
    # positioner needs up to nine pictures until a new value counts.
    edge = [used[k][0] for k in range(1, len(used)) if used[k][1][0] != used[k - 1][1][0]]
    moved = [k for k in range(1, len(used)) if used[k][1][4:] != used[k - 1][1][4:]]
    odd = [(a, b - a) for (a, _), (b, _) in zip(hsync, hsync[1:]) if begin < a < end and b - a != half]
    strange = [o for o in odd
               if not any(abs(o[0] - load) <= 4 * half for load in edge) and
               (not any(used[k][0] - half <= o[0] < run.starts[min(k + 10, len(used))] for k in moved) or
                not any(start - 4 * half <= o[0] <= stop + 8 * half for start, stop in vsync))]
    if strange:
        errors.append("HSYNC: %d distances are not %d clocks, for example %s" % (
            len(strange), half, ", ".join("%d in %s" % (o[1], run.where((o[0], o[0]))[0]) for o in strange[:4])))
    # The color around the pulses: clocks beside HSYNC, output lines beside VSYNC
    inside = [c for c in color if begin < c[0] < end]
    beside, lines, k = [half, half], {}, 0
    for c in inside:
        while hsync[k + 1][0] <= c[0]:
            k += 1
        beside[0] = min(beside[0], c[0] - hsync[k][1])
        beside[1] = min(beside[1], hsync[k + 1][0] - c[1])
        lines[k] = (c[0] - hsync[k][0], c[1] - c[0])
    starts = [h[0] for h in hsync]
    around = [99, 99]
    pictures = []        # for each VSYNC: the lines with color up to the next one
    for (start, stop), (following, _) in zip(vsync, vsync[1:]):
        if not begin < start < end - 2 * r.total:
            continue
        first, last = bisect.bisect_right(starts, stop) - 1, bisect.bisect_right(starts, following) - 1
        shown = [i for i in range(first, last + 1) if i in lines]
        pictures.append((start, shown, [lines[i] for i in shown]))
        if shown:
            around = [min(around[0], shown[0] - first), min(around[1], last - shown[-1])]
        if [i for i in lines if starts[i] < stop and lines[i][0] + starts[i] >= start]:
            errors.append("color during VSYNC in " + run.where((start, start))[0])
    print("      black beside HSYNC: %d and %d clocks, beside VSYNC: %d and %d lines" % (beside[1], beside[0], around[1], around[0]))
    if beside[0] < 4 or beside[1] < 4:
        errors.append("HSYNC: only %d black clocks before it and %d behind it" % (beside[1], beside[0]))
    if around[0] < 4 or around[1] < 2:
        errors.append("VSYNC: only %d black lines before it and %d behind it" % (around[1], around[0]))

    # The window of each picture. The picture k of the core comes behind the VSYNC number k.
    base = None
    for start, shown, sizes in pictures:
        k = min(range(len(run.fields)), key=lambda i: abs(run.place(i, run.fields[i].vs_rise) + r.total - start))
        offsets = used[k][1]
        first, stop = run.rows(k, offsets)
        a, b = run.columns(offsets)
        left = {size[0] for size in sizes}
        wide = {size[1] for size in sizes}
        steady = all(u[1] == offsets for u in used[max(k - 9, 0):k + 1])
        same = k > 0 and used[k - 1][1] == offsets
        what = "%s: %d lines, columns %s wide %s, offsets %s" % (
            run.where((run.starts[k], 0))[0], len(shown), sorted(left), sorted(wide), offsets)
        if len(shown) != 2 * (stop - first) or shown != list(range(shown[0], shown[-1] + 1)) or \
           any(abs(w - (b - a) / 2) > pixel / 2 for w in wide) or same and len(wide) != 1:
            errors.append("%s, wanted %d lines, %.1f wide" % (what, 2 * (stop - first), (b - a) / 2))
        if steady and not errors:
            # Where the picture is, against HSYNC and VSYNC. The first ones have no offset.
            place = (min(left) - (a - r.back) / 2,
                     shown[0] - bisect.bisect_right(starts, start) - 2 * (first - run.fields[k].gap))
            base = base or place
            wanted = [offsets[4], 2 * offsets[5]] if len(left) == 1 else [None, None]
            found = [place[0] - base[0], place[1] - base[1]]
            if abs(offsets[4]) < 100 and (abs(found[0] - wanted[0]) > 1 or found[1] != wanted[1]):
                errors.append("%s: moved by %s, wanted %s" % (what, found, wanted))
    return errors


def rasters(full):
    """(raster, clocks per pixel, pulses of the reshaper, line doubler, settings)"""
    edges = [((-20, 0, 0, 0, 0, 0), 3), ((24, -12, 3, -2, 0, 0), 3), ((0, 0, -2048, 2047, 0, 0), 3),
             ((0,) * 6, 3), ((-2048, 2047, -2048, 2047, 0, 0), 4)]
    position = [((0, 0, 0, 0, 6, -2), 13), ((-20, 12, -1, 0, -6, 1), 13), ((-2048, 0, 0, 0, -2048, 0), 13),
                ((0, 2047, 0, 0, 2047, 0), 13), ((0,) * 6, 8)]
    result = [
        (Raster("4 clocks per pixel, sync reshaper", 20, 32, 72, 276, 80, [Field(12, 16, (3, 20), (4, 20))],
                2 * 31, 3, 21), 4, (30, 6), 1, edges),
        (Raster("2 clocks per pixel, interlaced", 24, 64, 64, 248, 152,
                [Field(12, 16, (4, 24), (6, 224), 0, (-1, 390)), Field(12, 15, (3, 224), (6, 24), 1, (-1, 390))],
                0, 0, 15), 2, (0, 0), 1, edges)]
    if full:
        pal = [Field(14, 24, (3, 40), (4, 40))]
        result += [
            (Raster("10 clocks per pixel", 80, 60, 100, 760, 160, pal, 0, 0, 39), 10, (0, 0), 1, edges),
            (Raster("3 clocks per pixel", 42, 60, 102, 600, 0, pal, 0, 0, 18), 3, (0, 0), 1, edges),
            (Raster("4 clocks per pixel, Hq2x", 40, 64, 96, 600, 160, pal, 0, 0, 21), 4, (0, 0), 0, edges),
            (Raster("4 clocks per pixel, sync reshaper, position", 40, 64, 136, 560, 160, pal, 2 * 61, 3, 21),
             4, (60, 6), 1, position)]
    return result


def main():
    parser = argparse.ArgumentParser(description="The analog path from the core to the VGA connector")
    parser.add_argument("mode", nargs="?", choices=("quick", "full"), default="quick")
    parser.add_argument("--keep", action="store_true")
    arguments = parser.parse_args()
    build = tempfile.mkdtemp(prefix="m2m-analog-pins.")
    bad = 0
    try:
        for program in ("iverilog", "vvp"):
            if not shutil.which(program):
                raise Failure("%s not found" % program)
        models = open(SOURCES[-4], encoding="utf-8").read()
        with open(os.path.join(build, "csync.vhd"), "w") as output:      # models.vhd without its video_mixer
            output.write(models[models.index("library ieee;", models.index("end architecture model;")):])
        call([NVC, "--std=2008", "-a"] + [s for s in SOURCES if not s.endswith("models.vhd")][:-2] +
             ["csync.vhd"] + SOURCES[-2:], build)
        generator = random.Random(1)
        for raster, pixel, reshaper, doubler, settings in rasters(arguments.mode == "full"):
            run = Run(raster, settings, generator)
            errors = check(run, pixel, simulate(run, pixel, reshaper, doubler, build))
            print("%s  %s" % ("FAIL" if errors else "ok  ", raster.name), flush=True)
            for error in errors[:8]:
                print("      " + error)
            bad += bool(errors)
        print("RESULT: FAIL %d rasters" % bad if bad else "RESULT: PASS")
        return 1 if bad else 0
    except (Failure, OSError) as problem:
        print("RESULT: FAIL %s" % problem)
        return 1
    finally:
        if arguments.keep:
            print("build folder: %s" % build, file=sys.stderr)
        else:
            shutil.rmtree(build, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
