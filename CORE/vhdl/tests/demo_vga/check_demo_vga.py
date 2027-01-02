#!/usr/bin/env python3
"""The picture of the demo core, from main.vhd to the VGA connector.

    check_demo_vga.py [core|quick|full|ghdl] [--keep]

Runs tb_demo_vga.vhd: the real main.vhd with the demo core, the real analog_pipeline.vhd and the
real scandoubler (see mixer_play.vhd). A user plays the game and changes the VGA mode while the
picture runs.

The demo core has to send 720 x 288 pixels in 864 x 313, which is 49.920 pictures per second with
54 MHz, and the game has to move. In each mode, the pins of the connector have to show

* the picture of the core, pixel by pixel: each line once with 15 kHz, and twice, in half of the
  time, in the mode Standard,
* the pulses of the table in doc/developers/video.md on the pins 13 and 14,
* and a menu of 45 x 36 characters that covers the whole picture. This needs the right distance
  between two pulses of video_ce_ovl_o.

core: only what the demo core sends, in four pictures, without the way to the connector. quick: each
mode once, and the menu in Standard. full: the menu in each mode, and each change from one mode to
another. ghdl: the demo core makes the same two pictures in GHDL as in nvc.

Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc, and for the pins of the
connector (quick and full) Icarus Verilog, and GHDL for the last run.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

# @PORT-TODO: This folder only tests the demo core: delete it together with the demo core.

import argparse
import bisect
import itertools
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", "..", ".."))
VHDL = os.path.join(ROOT, "M2M", "vhdl")
AV = os.path.join(VHDL, "av_pipeline")
MISTER = os.path.join(VHDL, "controllers", "MiSTer")
CSYNC = os.path.join(VHDL, "tests", "analog_adjust", "models.vhd")
FONT = os.path.join(ROOT, "M2M", "font", "Anikki-8x8-m2m.rom")
NVC = os.environ.get("NVC") or "nvc"
GHDL = os.environ.get("GHDL") or "ghdl"

SOURCES = [os.path.join(ROOT, "M2M", "QNICE", "vhdl", "tools.vhd"), os.path.join(AV, "video_modes_pkg.vhd"),
           os.path.join(ROOT, "CORE", "vhdl", "globals.vhd")] + \
          [os.path.join(VHDL, "democore", name + ".vhd") for name in (
              "vga_controller", "democore_audio", "democore_game", "democore_video", "democore")] + \
          [os.path.join(ROOT, "CORE", "vhdl", name + ".vhd") for name in ("keyboard", "main")] + \
          [os.path.join(VHDL, "tdp_ram.vhd"), os.path.join(VHDL, "2port2clk_ram.vhd")] + \
          [os.path.join(AV, name + ".vhd") for name in (
              "vga_osm", "vga_recover_counters", "video_overlay", "vga_sync_reshaper", "analog_positioner",
              "analog_overscan")] + \
          ["csync.vhd", os.path.join(HERE, "mixer_play.vhd"), os.path.join(AV, "analog_pipeline.vhd"),
           os.path.join(HERE, "tb_demo_vga.vhd")]
MIXER = [os.path.join(HERE, "tb_mixer_play.v")] + [os.path.join(MISTER, name) for name in (
    "video_mixer.sv", "scandoubler.v", "hq2x.sv", "video_freezer.sv", "gamma_corr.sv")]

# The raster of the demo core. All horizontal numbers here are clock cycles, 4 per pixel.
PIXEL, DX, DY = 4, 720, 288
LINE, LINES = 864 * PIXEL, 313
HS_START, HS_WIDTH = (720 + 12) * PIXEL, 63 * PIXEL
VS_START, VS_LINES = 288 + 3, 3
CLOCK_HZ = 54000000
CHECKED = 298               # lines of a picture at the pins: behind them the bench changes the mode

BALL, PADDLE, HEART = "EE4020", "40EE20", "EE40C0"
LIGHT, DARK, BORDER = "88CCAA", "557766", "FFFFFF"      # the checkerboard, and the frame of 4 pixels around it
MENU = ("0000FF", "FFFF00")      # the two backgrounds of the menu in tb_demo_vga.vhd
COLUMNS, FONT_DX, FONT_DY = 45, 16, 16

# One character per picture, see tb_demo_vga.vhd. The core sends another distance between two pulses of
# video_ce_ovl_o in Standard than with 15 kHz, and the paddle moves from the third picture on.
CORE = "SSHC."
QUICK = "SSsHC."
FULL = "SSsSHHhHCCcCHSCS."
PROGRAMS = {"core": (NVC,), "quick": (NVC, "iverilog", "vvp"), "full": (NVC, "iverilog", "vvp"), "ghdl": (NVC, GHDL)}


class Failure(Exception):
    pass


def call(command, folder):
    done = subprocess.run(command, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          universal_newlines=True)
    if done.returncode != 0:
        raise Failure("%s\n%s" % (" ".join(os.path.basename(word) for word in command[:6]), done.stdout[-3000:]))
    return done.stdout


def stand_in(folder):
    """The entity csync out of the models of another test, in the place of csync.sv"""
    text = open(CSYNC, encoding="utf-8").read()
    with open(os.path.join(folder, "csync.vhd"), "w") as output:
        output.write(text[text.index("library ieee;", text.index("end architecture model;")):])


def simulate(modes, folder, to_the_pins):
    stand_in(folder)
    call([NVC, "--std=2008", "-a", "--relaxed"] + SOURCES, folder)

    def bench(play):
        call([NVC, "--std=2008", "-e", "-gG_FONT=" + FONT, "-gG_MODES=" + modes, "-gG_PLAY=" + play, "tb_demo_vga",
              "-r", "--ieee-warnings=off", "tb_demo_vga"], folder)

    bench("false")
    if to_the_pins:
        call(["iverilog", "-g2012", "-o", "mixer.vvp", "-s", "tb_mixer_play"] + MIXER, folder)
        call(["vvp", "-n", "mixer.vvp"], folder)
        bench("true")


def compare_simulators(folder, errors):
    """The demo core has to run in both simulators: neither may find a value outside of its range."""
    stand_in(folder)
    generics = ["-gG_FONT=" + FONT, "-gG_MODES=SS.", "-gG_PLAY=false"]
    call([NVC, "--std=2008", "-a", "--relaxed"] + SOURCES, folder)
    call([NVC, "--std=2008", "-e"] + generics + ["tb_demo_vga", "-r", "--ieee-warnings=off", "tb_demo_vga"], folder)
    os.rename(os.path.join(folder, "mixer_in.txt"), os.path.join(folder, "nvc.txt"))
    call([GHDL, "-a", "--std=08", "-frelaxed"] + SOURCES, folder)
    call([GHDL, "-e", "--std=08", "-frelaxed", "tb_demo_vga"], folder)
    call([GHDL, "-r", "--std=08", "-frelaxed", "tb_demo_vga", "--ieee-asserts=disable"] + generics, folder)
    pictures = [open(os.path.join(folder, name)).read() for name in ("nvc.txt", "mixer_in.txt")]
    print("two pictures: %d changes in nvc, %d in GHDL" % tuple(text.count("\n") for text in pictures))
    if pictures[0] != pictures[1] or pictures[0].count("\n") < 1000:
        errors.append("the pictures of nvc and GHDL differ")


def read(folder, name):
    with open(os.path.join(folder, name)) as text:
        return [line.split() for line in text]


class Signal:
    """A list of changes: (clock, value), and the value at any clock."""

    def __init__(self, changes):
        self.clocks = [clock for clock, _ in changes]
        self.values = [value for _, value in changes]

    def at(self, clock):
        return self.values[bisect.bisect_right(self.clocks, clock) - 1]

    def edges(self, start, end, picture):
        """(clock, new value) of the changes of picture(value) from start to end"""
        result = []
        index = max(bisect.bisect_right(self.clocks, start) - 1, 0)
        last = picture(self.values[index])
        for clock, value in zip(self.clocks[index + 1:], self.values[index + 1:]):
            if clock >= end:
                break
            if picture(value) != last:
                last = picture(value)
                result.append((clock, last))
        return result

    def runs(self, start, end):
        """(value, number of clocks) of all values from start to end"""
        result = []
        index = max(bisect.bisect_right(self.clocks, start) - 1, 0)
        clock = start
        while clock < end:
            following = self.clocks[index + 1] if index + 1 < len(self.clocks) else end
            following = min(following, end)
            if result and result[-1][0] == self.values[index]:
                result[-1][1] += following - clock
            else:
                result.append([self.values[index], following - clock])
            clock = following
            index += 1
        return [tuple(run) for run in result]


def pulses(edges):
    """(start, width) of the '1' pulses"""
    return [(a[0], b[0] - a[0]) for a, b in zip(edges, edges[1:]) if a[1] == "1" and b[1] == "0"]


def check_core(core, starts, errors):
    """The raster of the core, and the game. Returns the lines of each picture as runs of colors."""
    pictures = []
    for number, start in enumerate(starts[:-1]):
        what = "core, picture %d" % (number + 1)
        if starts[number + 1] - start != LINE * LINES:
            errors.append("%s: %d clocks, wanted %d" % (what, starts[number + 1] - start, LINE * LINES))
        for name, bit, rise, width, period, count in (
                ("HSYNC", 1, HS_START, HS_WIDTH, LINE, LINES), ("VSYNC", 2, VS_START * LINE + HS_START, VS_LINES * LINE, 0, 1)):
            found = pulses(core.edges(start, start + LINE * LINES, lambda value: value[0][bit]))
            if found != [(start + rise + i * period, width) for i in range(count)]:
                errors.append("%s: %d pulses of %s, the first ones are %s" % (what, len(found), name, found[:2]))
        lines = []
        for y in range(LINES):
            shown = core.runs(start + y * LINE, start + (y + 1) * LINE)
            visible = [(value[1], clocks) for value, clocks in shown if value[0][3:] == "00"]
            hidden = sum(clocks for value, clocks in shown if value[0][3:] != "00")
            if hidden != (LINE - DX * PIXEL if y < DY else LINE) or any(clocks % PIXEL for _, clocks in visible):
                errors.append("%s, line %d: %d hidden clocks" % (what, y, hidden))
                break
            merged = []
            for color, clocks in visible:
                if merged and merged[-1][0] == color:
                    merged[-1] = (color, merged[-1][1] + clocks // PIXEL)
                else:
                    merged.append((color, clocks // PIXEL))
            lines.append(merged)
        pictures.append(lines[:DY])
    return pictures


def place(lines, color):
    """The box that a color covers: x, y, width, height"""
    left, right, rows = DX, 0, []
    for y, line in enumerate(lines):
        x = 0
        for value, width in line:
            if value == color:
                left, right = min(left, x), max(right, x + width)
                rows.append(y)
            x += width
    return (left, rows[0], right - left, rows[-1] - rows[0] + 1) if rows else None


def background(y, offset):
    """A line that shows only the checkerboard. A square has 32 x 16 pixels."""
    colors = [BORDER if x < 4 or x >= DX - 4 else LIGHT if (x + offset) // 32 % 2 == y // 16 % 2 else DARK for x in range(DX)]
    return [(color, len(list(run))) for color, run in itertools.groupby(colors)]


def check_game(pictures, errors):
    """Space starts the game with the second picture, the cursor key moves the paddle from the third one on."""
    balls = [place(lines, BALL) for lines in pictures]
    paddles = [place(lines, PADDLE) for lines in pictures]
    print("   ball:   " + " ".join(str(box) for box in balls))
    print("   paddle: " + " ".join(str(box) for box in paddles))
    if place(pictures[0], HEART) != (100, 80, 62, 7):
        errors.append("the four hearts are at %s" % (place(pictures[0], HEART),))
    # The checkerboard moves one pixel per picture. Two rows of squares, above the hearts
    offset = next((offset for offset in range(64) if pictures[0][40] == background(40, offset)), 0)
    for number, lines in enumerate(pictures):
        for y in (40, 56):
            if lines[y] != background(y, (offset - number) % 64):
                errors.append("picture %d, line %d: the background is %s" % (number + 1, y, lines[y][:4]))
    for number, (ball, paddle) in enumerate(zip(balls, paddles), 1):
        # One position to the right and one down per picture. A line shows two positions.
        step = number - 1
        y = 288 + step
        if ball != (360 + step, (y + 1) // 2, 20, 10):
            errors.append("picture %d: the ball is at %s" % (number, ball))
        if paddle != (360 + max(number - 2, 0), 276, 100, 10):
            errors.append("picture %d: the paddle is at %s" % (number, paddle))


def check_pins(pins, mode, start, lines, what, errors):
    """One picture at the connector. It begins less than two lines of the core later."""
    doubled = mode in "Ss"
    factor = 2 if doubled else 1
    line, visible, width = LINE // factor, DX * PIXEL // factor, HS_WIDTH // factor
    end = start + CHECKED * LINE

    # The pulses
    if mode in "Cc":
        if any(value[0][1] != "1" for value, _ in pins.runs(start, end)):
            errors.append("%s: pin 14 is not always high" % what)
        found = [(a, b - a) for (a, low), (b, _) in
                 zip(*[pins.edges(start, end, lambda value: value[0][0])[i:] for i in (0, 1)]) if low == "0"]
        # low-active, and inverted while VSYNC is active. The last inverted pulse goes on until the next
        # HSYNC is over.
        wrong = [f for f in found if f[1] not in (width, line - width, line)]
        longer = len([f for f in found if f[1] >= line - width])
        if wrong or longer != VS_LINES or not CHECKED - 3 <= len(found) <= CHECKED + 1:
            errors.append("%s: %d composite pulses, %d of them long, wrong %s" % (what, len(found), longer, wrong[:3]))
    else:
        hsync = pulses(pins.edges(start, end, lambda value: value[0][0]))
        vsync = pulses(pins.edges(start, end, lambda value: value[0][1]))
        apart = {b[0] - a[0] for a, b in zip(hsync, hsync[1:])}
        if {pulse[1] for pulse in hsync} != {width} or apart != {line} or \
                not CHECKED * factor - 1 <= len(hsync) <= CHECKED * factor:
            errors.append("%s: %d pulses at pin 13, widths %s, distances %s" % (
                what, len(hsync), {pulse[1] for pulse in hsync}, apart))
        if [pulse[1] for pulse in vsync] != [VS_LINES * LINE]:
            errors.append("%s: pulses at pin 14: %s" % (what, vsync))

    # The picture. The core has no black pixel, and the menu neither.
    first = next((clock for clock, lit in pins.edges(start - 1, end, lambda value: value[1] != "000000") if lit), None)
    if first is None or first - start > 2 * LINE:
        errors.append("%s: the picture starts at %s" % (what, first))
        return
    pixel = PIXEL // factor
    for row in range(DY * factor):
        found = []
        for value, clocks in pins.runs(first + row * line, first + (row + 1) * line):
            if value[1] != "000000":
                found.append((value[1], clocks))
        if mode in "HCS":
            wanted = [(color, count * pixel) for color, count in lines[row // factor]]
        else:
            # With 15 kHz a line shows every second line of the canvas
            menu_row = (row if doubled else 2 * row) // FONT_DY
            wanted = [(MENU[(column + menu_row) % 2], FONT_DX * pixel) for column in range(COLUMNS)]
        if found != wanted:
            errors.append("%s, line %d of the output: %s, wanted %s" % (what, row, found[:4], wanted[:4]))
            return
    after = pins.edges(first + DY * factor * line - 1, end, lambda value: value[1] != "000000")
    if after:
        errors.append("%s: more than %d lines" % (what, DY * factor))


def check_modes(modes, folder, errors, to_the_pins=True):
    simulate(modes, folder, to_the_pins)
    starts = [int(clock) for clock, _ in read(folder, "core.txt")]
    starts[0] = starts[1] - LINE * LINES       # the video controller begins with the second pixel
    core = Signal([(int(clock), (bits, color)) for clock, bits, color in read(folder, "mixer_in.txt")[1:]])
    pictures = check_core(core, starts, errors)
    if not errors:
        print("core: %d x %d of %d x %d, %.3f pictures per second" % (
            DX, DY, LINE // PIXEL, LINES, CLOCK_HZ / (LINE * LINES)))
        check_game(pictures, errors)
    if not errors and to_the_pins:
        pins = Signal([(int(clock), (bits, color)) for clock, bits, color in read(folder, "pins.txt")])
        # The scandoubler needs the first picture to find the length of a line
        for number, mode in list(enumerate(modes[:-1]))[1:]:
            before = len(errors)
            check_pins(pins, mode, starts[number], pictures[number], "picture %d (%s)" % (number + 1, mode), errors)
            print("%s  picture %d, mode %s" % ("FAIL" if len(errors) > before else "ok  ", number + 1, mode))


def main():
    parser = argparse.ArgumentParser(description="The demo core on VGA")
    parser.add_argument("mode", nargs="?", choices=tuple(PROGRAMS), default="quick")
    parser.add_argument("--keep", action="store_true")
    arguments = parser.parse_args()
    folder = tempfile.mkdtemp(prefix="m2m-demo-vga.")
    errors = []
    try:
        for program in PROGRAMS[arguments.mode]:
            if not shutil.which(program):
                raise Failure("%s not found" % program)
        if arguments.mode == "ghdl":
            compare_simulators(folder, errors)
        elif arguments.mode == "core":
            check_modes(CORE, folder, errors, to_the_pins=False)
        else:
            check_modes(FULL if arguments.mode == "full" else QUICK, folder, errors)
    except (Failure, OSError) as problem:
        errors.append(str(problem))
    finally:
        if arguments.keep:
            print("build folder: %s" % folder, file=sys.stderr)
        else:
            shutil.rmtree(folder, ignore_errors=True)
    for error in errors[:12]:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
