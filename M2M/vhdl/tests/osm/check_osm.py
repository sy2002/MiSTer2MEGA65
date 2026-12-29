#!/usr/bin/env python3
# --------------------------------------------------------------------------------------------------
# MiSTer2MEGA65 Framework
#
# Bench: what the menu looks like in each of its nine sizes
#
#    ./check_osm.py [quick|full] [--keep]
#
# Runs tb_video_overlay.vhd, which draws a picture with a menu on top through the real
# video_overlay.vhd, and compares every pixel with a picture that this script computes.
#
#    100%             Each pixel comes from the 16x16 source font Anikki-16x16-m2m.h. The renderer
#                     uses the 8x8 font, so this also proves that both are the same letters.
#    94% to 50%       The position in the menu, the sharpened bilinear filter and the mix of the
#                     two colors are computed here from their formulas. The renderer takes them
#                     from tables.
#    15 kHz           The picture has half of the lines, and the filter works across two of them.
#    outside          Outside the menu window the picture of the core has to arrive unchanged and
#                     at its place.
#
# quick: a part of the pictures, for the gate. full: all of them.
#
# It also builds the font generator and compares its output with the ROM file in the repository.
#
# Ends with "RESULT: PASS" (exit status 0) or "RESULT: FAIL ..." (exit status 1).
# Needs nvc ($NVC) and a C compiler.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
# --------------------------------------------------------------------------------------------------

import os
import random
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
VHDL = os.path.join(REPO, "M2M", "vhdl")
FONT = os.path.join(REPO, "M2M", "font")
NVC = os.environ.get("NVC", "nvc")

SOURCES = [os.path.join(VHDL, "tdp_ram.vhd"),
           os.path.join(VHDL, "2port2clk_ram.vhd"),
           os.path.join(VHDL, "av_pipeline", "vga_osm.vhd"),
           os.path.join(VHDL, "av_pipeline", "vga_recover_counters.vhd"),
           os.path.join(VHDL, "av_pipeline", "video_overlay.vhd"),
           os.path.join(HERE, "tb_video_overlay.vhd")]


class Failure(Exception):
    pass


def run(command, cwd):
    result = subprocess.run(command, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            universal_newlines=True)
    if result.returncode != 0:
        print("\n".join(result.stdout.splitlines()[-20:]))
        raise Failure("%s ended with status %d" % (os.path.basename(command[0]), result.returncode))
    return result.stdout


# --------------------------------------------------------------------------------------------------
# The font
# --------------------------------------------------------------------------------------------------

def read_source_font():
    """The 16x16 font: font[character][row] is a number of 16 bits, bit 15 is the left pixel"""
    text = open(os.path.join(FONT, "Anikki-16x16-m2m.h"), encoding="utf-8").read()
    body = re.sub(r"/\*.*?\*/", "", text[text.index("FONT["):], flags=re.S)
    data = [int(v, 0) for v in re.findall(r"\b(?:0x[0-9a-fA-F]+|\d+)\b", body[body.index("{"):])]
    if len(data) != 256 * 32:
        raise Failure("Anikki-16x16-m2m.h has %d bytes, not %d" % (len(data), 256 * 32))
    return [[data[c * 32 + 2 * y] << 8 | data[c * 32 + 2 * y + 1] for y in range(16)]
            for c in range(256)]


def check_generator(build):
    """The ROM file in the repository is what the generator writes"""
    folder = os.path.join(build, "font")
    os.mkdir(folder)
    for name in ("Anikki-8x8-m2m.c", "Anikki-16x16-m2m.h"):
        shutil.copy(os.path.join(FONT, name), folder)
    run([os.environ.get("CC", "cc"), "-std=c99", "-Wall", "-Wextra", "-Werror",
         "-o", "generate", "Anikki-8x8-m2m.c"], folder)
    run([os.path.join(folder, "generate")], folder)
    with open(os.path.join(folder, "Anikki-8x8-m2m.rom"), "rb") as made, \
            open(os.path.join(FONT, "Anikki-8x8-m2m.rom"), "rb") as stored:
        if made.read() != stored.read():
            raise Failure("Anikki-8x8-m2m.rom is not what its generator writes")
    print("ok    the font ROM is what its generator writes")


# --------------------------------------------------------------------------------------------------
# The expected picture
# --------------------------------------------------------------------------------------------------

def sharp(phase):
    """Weight of the right or lower neighbor in 1/16, for a position in 1/16 of a font pixel"""
    t = phase / 16.0
    w = 4 * t ** 3 if t < 0.5 else 1 - 4 * (1 - t) ** 3
    return int(w * 16 + 0.5)


SHARP = [sharp(p) for p in range(16)]


def weight_15khz(size, phase):
    """At 15 kHz the filter turns step by step into the mean of two rows"""
    return ((8 - size) * SHARP[phase] + size * 8 + 4) // 8


def axis(position, chars, size, limit):
    """Position in the menu in 1/16 pixel, None outside of the canvas.

    The menu shrinks towards the point that is half a window away from the upper left corner."""
    pivot = chars * 8
    distance = abs(position - pivot) * 256 // (16 - size)
    q4 = pivot * 16 + (distance if position >= pivot else -distance)
    return q4 if 0 <= q4 < limit * 16 else None


class Menu:
    def __init__(self, font, vram, case):
        self.font = font
        self.vram = vram
        self.case = case

    def native(self, char, x, y):
        """One pixel of the 8x8 font. The filter does not look into the next character."""
        return self.font[char][min(y, 7) * 2] >> (15 - min(x, 7) * 2) & 1

    def color(self, q4_x, q4_y):
        """Color of the menu at this position or None if the menu window is not there"""
        c = self.case
        if q4_x is None or q4_y is None:
            return None
        char_x, char_y = q4_x // 256, q4_y // 256
        if not (c["x"] <= char_x < c["x"] + c["dx"] and c["y"] <= char_y < c["y"] + c["dy"]):
            return None
        cell = self.vram[char_y * (c["canvas_dx"] // 16) + char_x]
        char, attr = cell & 255, cell >> 8
        inverse = attr >> 7 & 1
        level = 127 if attr >> 6 & 1 else 255
        local_x, local_y = q4_x % 256, q4_y % 256
        if c["size"] == 0:
            ink = 16 * ((self.font[char][local_y // 16] >> (15 - local_x // 16) & 1) ^ inverse)
        else:
            x, fx = local_x // 32, local_x % 32 // 2
            y, fy = local_y // 32, local_y % 32 // 2
            wx = SHARP[fx]
            wy = weight_15khz(c["size"], fy) if c["r15khz"] else SHARP[fy]
            p = [[self.native(char, x + i, y + j) ^ inverse for i in (0, 1)] for j in (0, 1)]
            rows = [row[0] * (16 - wx) + row[1] * wx for row in p]
            ink = (rows[0] * (16 - wy) + rows[1] * wy + 8) // 16
        color = 0
        for bit in (2, 1, 0):
            foreground, background = attr >> bit & 1, attr >> (bit + 3) & 1
            part = (16 if foreground and background else
                    ink if foreground else 16 - ink if background else 0)
            color = color << 8 | (level * part * 2 + 16) // 32
        return color


def expected_line(menu, y):
    c = menu.case
    q4_y = axis(y * 2 if c["r15khz"] else y, c["dy"], c["size"], c["canvas_dy"])
    line = []
    for x in range(c["vis_dx"]):
        color = menu.color(menu.columns[x], q4_y)
        if color is None:
            color = (x & 255) << 16 | (y & 255) << 8 | x >> 8 << 5 | y >> 8 << 3 | 5
        line.append(color)
    return line


# --------------------------------------------------------------------------------------------------
# One case: simulate and compare
# --------------------------------------------------------------------------------------------------

DEFAULTS = dict(canvas_dx=320, canvas_dy=256, vis_dx=320, vis_dy=256, shift=0,
                size=0, r15khz=0, ce_div=1, x=0, y=0, dx=20, dy=16)


def simulate(case, font, vram, build):
    case = dict(DEFAULTS, **case)
    generics = ["-gG_%s=%s" % (name.upper(), case[key]) for name, key in
                (("canvas_dx", "canvas_dx"), ("canvas_dy", "canvas_dy"),
                 ("vis_dx", "vis_dx"), ("vis_dy", "vis_dy"), ("shift", "shift"),
                 ("scaling", "size"), ("r15khz", "r15khz"), ("ce_div", "ce_div"),
                 ("x", "x"), ("y", "y"), ("dx", "dx"), ("dy", "dy"))]
    generics.append("-gG_FONT=" + os.path.join(FONT, "Anikki-8x8-m2m.rom"))
    nvc = [NVC, "--std=2008"]
    run(nvc + ["-e"] + generics + ["tb_video_overlay"], build)
    log = run(nvc + ["-r", "--ieee-warnings=off", "--exit-severity=error", "--stop-time=1sec",
                     "tb_video_overlay"], build)
    if "PICTURE WRITTEN" not in log:
        raise Failure("the simulation wrote no picture")
    with open(os.path.join(build, "picture.txt")) as f:
        lines = f.read().split()

    menu = Menu(font, vram, case)
    menu.columns = [axis(x - case["shift"], case["dx"], case["size"], case["canvas_dx"])
                    for x in range(case["vis_dx"])]
    if len(lines) != case["vis_dy"] or len(lines[0]) != case["vis_dx"] * 6:
        raise Failure("the picture has %d lines of %d pixels" % (len(lines), len(lines[0]) // 6))
    wrong = 0
    first = ""
    for y, text in enumerate(lines):
        line = expected_line(menu, y)
        if text == "".join("%06X" % v for v in line):
            continue
        for x, value in enumerate(line):
            if text[6 * x:6 * x + 6] != "%06X" % value:
                wrong += 1
                first = first or "pixel (%d,%d) is %s, not %06X" % (x, y, text[6 * x:6 * x + 6], value)
    return wrong, first


def main():
    arguments = sys.argv[1:]
    keep = "--keep" in arguments
    mode = [a for a in arguments if a != "--keep"] or ["quick"]
    if mode not in (["quick"], ["full"]):
        sys.exit("usage: %s [quick|full] [--keep]" % sys.argv[0])
    full = mode == ["full"]
    build = tempfile.mkdtemp(prefix="m2m-osm.")
    try:
        check_generator(build)
        font = read_source_font()

        # Every character and random attributes: each color pair, inverse, dark
        generator = random.Random(1)
        cells = DEFAULTS["canvas_dx"] // 16 * (DEFAULTS["canvas_dy"] // 16)
        vram = [(i * 77 & 255) | generator.getrandbits(8) << 8 for i in range(cells)]
        with open(os.path.join(build, "vram.txt"), "w") as f:
            f.writelines("%04X\n" % v for v in vram)

        run([NVC, "--std=2008", "-a"] + SOURCES, build)

        percent = (100, 94, 88, 81, 75, 69, 63, 56, 50)
        cases = [("%d%%" % percent[size], dict(size=size)) for size in (range(9) if full else (0, 5))]
        cases += [("%d%%, 15 kHz" % percent[size], dict(size=size, r15khz=1, vis_dy=128, ce_div=2))
                  for size in (range(9) if full else (3, 8))]
        # Like the Options menu: a window in the upper right corner
        cases += [("%d%%, window 9x7 at (11,2)" % percent[size],
                   dict(size=size, x=11, y=2, dx=9, dy=7)) for size in ((0, 2, 5) if full else (2,))]
        bad = []
        for name, case in cases:
            wrong, first = simulate(case, font, vram, build)
            print("%s  %s%s" % ("FAIL" if wrong else "ok  ", name,
                                ": %d wrong pixels, %s" % (wrong, first) if wrong else ""), flush=True)
            if wrong:
                bad.append(name)
        if bad:
            raise Failure("%d of %d pictures" % (len(bad), len(cases)))
        print("RESULT: PASS")
        return 0
    except (Failure, OSError, ValueError) as problem:
        print("RESULT: FAIL %s" % problem)
        return 1
    finally:
        if keep:
            print("build folder: %s" % build, file=sys.stderr)
        else:
            shutil.rmtree(build, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
