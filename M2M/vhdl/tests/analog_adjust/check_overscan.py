#!/usr/bin/env python3
"""The overscan of the analog picture on many rasters, compared with a model.

    check_overscan.py [quick|full] [--seed N] [--keep]

Makes rasters as cores have them, plays them into the real analog_overscan.vhd and
compares every clock of its output with the window that follows from the numbers of the
raster. First come some named rasters, for example the one of an interlaced Amiga, then
random ones: progressive and interlaced, VSYNC and VBLANK at any place, a field flag that
changes anywhere between the last line of a picture and the first line of the next one.
The offsets change in the middle of a picture. quick: 24 random rasters, full: 600.

What has to come out:

* Until the offsets are not zero, and before four pictures are measured, the blanking of
  the core.
* A new set of offsets counts from the first HSYNC after the start of VSYNC. So each
  picture has one window, without a gap and without a line of another length.
* Each edge moves by its offset. Outwards it stops 8 clocks beside HSYNC, one line before
  the line in which VSYNC starts and two lines after the one in which it ends. Longer
  pulses of the sync reshaper make this room smaller.
* Offsets that would hide more than half of the columns or lines do not count.
* The horizontal blanking is the same in every line, also during VSYNC: the scandoubler
  needs it. The vertical one changes only behind the start of HSYNC.
* For a core without a horizontal blanking between two pictures the offsets have no effect.
* No pixel is visible during a sync pulse. Some of the rasters follow the one before
  without a reset, as when a machine changes its video mode, and this rule holds there, too.

Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc.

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

HERE = os.path.dirname(os.path.abspath(__file__))
DUT = os.path.join(HERE, "..", "..", "av_pipeline", "analog_overscan.vhd")
NVC = os.environ.get("NVC") or "nvc"

GUARD = 8                 # clocks beside HSYNC
RESET = 4                 # clocks of reset in front of each raster
VBLANK_DELAY = 5          # clocks from the start of HSYNC to a change of the new VBLANK
OFF = (0, 0, 0, 0)


class Field:
    """One field: first the vertical blanking, "gap" lines, then "lines" visible lines.

    Lines count from the start of the blanking on, a line begins with its horizontal blanking.
    vs_rise, vs_fall and flip are places (line, clock). At the place "flip" the field flag gets the
    value of this field. The line -1 is the last visible line of the field before."""

    def __init__(self, gap, lines, vs_rise, vs_fall, flag=0, flip=(0, 0)):
        self.gap, self.lines, self.vs_rise, self.vs_fall = gap, lines, vs_rise, vs_fall
        self.flag, self.flip = flag, flip


class Raster:
    def __init__(self, name, front, pulse, back, visible, vblank_at, fields, hs_width=0, vs_lines=0, delay=0, hblank_in_gap=True):
        """Clocks of the four parts of a line, the clock at which VBLANK changes, the fields, and what
        the blocks behind the overscan do: the length of the pulses and the delay of the picture"""
        self.name = name
        self.front, self.pulse, self.back, self.visible = front, pulse, back, visible
        self.total = front + pulse + back + visible
        self.vblank_at = vblank_at
        self.fields = fields
        self.behind = (hs_width, vs_lines, delay)
        self.hblank_in_gap = hblank_in_gap       # False: HBLANK stays high between two pictures

    def describe(self):
        return "%s: line %d+%d+%d+%d, VBLANK at %d, behind it %s, fields %s" % (
            self.name, self.front, self.pulse, self.back, self.visible, self.vblank_at,
            self.behind,
            ["gap %d lines %d VSYNC %s-%s flag %d at %s" % (
                f.gap, f.lines, f.vs_rise, f.vs_fall, f.flag, f.flip) for f in self.fields])


# --------------------------------------------------------------------------------------------------
# The input of the bench, and what has to come out
# --------------------------------------------------------------------------------------------------

class Run:
    """A raster with a list of (offsets, number of pictures).

    check_analog_pins.py gives six offsets: behind the four edges come the two of the position."""

    def __init__(self, raster, settings, generator, reset=True):
        self.raster = raster
        self.reset = reset
        self.off = (0,) * len(settings[0][0])
        self.settings = settings
        count = (5 if reset else 8) + sum(n for _, n in settings)
        self.starts = [RESET]
        self.fields = [raster.fields[i % len(raster.fields)] for i in range(count)]
        for field in self.fields:
            self.starts.append(self.starts[-1] + (field.gap + field.lines) * raster.total)
        # three lines more, so that everything ends in the blanking
        self.end = self.starts[-1] + 3 * raster.total
        # Without a reset the offsets of the raster before stay until picture 1
        self.requests = [(0 if reset else generator.randrange(self.starts[1], self.starts[2]), self.off)]
        picture = 3 if reset else 6
        for offsets, pictures in settings:
            # somewhere in a picture or in its blanking
            at = generator.randrange(self.starts[picture], self.starts[picture + 1])
            self.requests.append((at, offsets))
            picture += pictures

    def place(self, picture, where):
        return self.starts[picture] + where[0] * self.raster.total + where[1]

    def input(self):
        """The lines for the bench"""
        r = self.raster
        events = []       # (clock, order, text or (signal, value))
        for k in range(len(self.starts)):
            field = self.fields[k] if k < len(self.fields) else r.fields[k % len(r.fields)]
            lines = field.gap + field.lines if k < len(self.fields) else 3
            events.append((self.starts[k] + r.vblank_at, (3, 1)))
            if k < len(self.fields):
                events.append((self.place(k, (field.gap, r.vblank_at)), (3, 0)))
                events.append((self.place(k, field.vs_rise), (1, 1)))
                events.append((self.place(k, field.vs_fall), (1, 0)))
                events.append((max(self.place(k, field.flip), RESET), (4, field.flag)))
            for line in range(lines):
                start = self.starts[k] + line * r.total
                events += [(start, (2, 1)), (start + r.front, (0, 1)), (start + r.front + r.pulse, (0, 0))]
                if r.hblank_in_gap or line >= field.gap:
                    events.append((start + r.total - r.visible, (2, 0)))
        events = sorted(e for e in events if e[0] < self.end)
        requests = self.requests[1:] if self.reset else list(self.requests)
        extra = r.behind if len(self.off) == 4 else ()
        setting = " ".join(["1 0"] + ["%d"] * (len(self.off) + len(extra)))
        signals = [0, 0, 1, 1, self.fields[0].flag]     # HSYNC, VSYNC, HBLANK, VBLANK, field
        text = ["0 1 %d %d %d %d %d" % tuple(signals)]
        if self.reset:
            text += [setting % (self.off + extra), "2 %d" % (RESET - 1)]
        else:
            text.append("0 %d %d %d %d %d %d" % ((RESET - 1,) + tuple(signals)))
        clock = RESET
        i = 0
        while clock < self.end:
            while requests and requests[0][0] <= clock:
                text.append(setting % (requests.pop(0)[1] + extra))
            while i < len(events) and events[i][0] <= clock:
                signals[events[i][1][0]] = events[i][1][1]
                i += 1
            following = min([self.end] + [e[0] for e in events[i:i + 1]] + [q[0] for q in requests[:1]])
            text.append("0 %d %d %d %d %d %d" % ((following - clock,) + tuple(signals)))
            clock = following
        return text

    def used_offsets(self):
        """For each picture the clock from which on its offsets count, and the offsets"""
        r = self.raster
        # end of the first line behind the fourth picture
        measured = self.starts[4] + r.total if self.reset else 0
        result = []
        for k, field in enumerate(self.fields):
            line, clock = divmod(self.place(k, field.vs_rise) - r.front - self.starts[k], r.total)
            load = self.starts[k] + (line + 1) * r.total + r.front       # the first HSYNC behind it
            offsets = ([self.off] + [o for at, o in self.requests if at <= load])[-1]
            result.append((load, offsets if load > measured and r.hblank_in_gap else self.off))
        return result

    def columns(self, offsets):
        """First and last + 1 visible clock, counted from the end of HSYNC on"""
        r = self.raster
        left, right = offsets[0], offsets[1]
        first, end = r.back, r.back + r.visible
        if r.visible - max(left, 0) - max(-right, 0) < r.visible // 2:
            return first, end
        guard = GUARD + max(r.behind[0] - r.pulse, 0)
        return (max(first + left, min(first, guard)),
                min(end + right, max(end, r.total - r.pulse - GUARD - r.behind[2])))

    def rows(self, k, offsets):
        """First and last + 1 visible line of the picture k, counted from its blanking on"""
        field = self.fields[k]
        after = self.fields[k + 1] if k + 1 < len(self.fields) else None
        top, bottom = offsets[2], offsets[3]
        first, end = field.gap, field.gap + field.lines
        lines = [f.lines for f in self.raster.fields if f.flag == 0] or [field.lines]
        if lines[0] - max(top, 0) - max(-bottom, 0) < lines[0] // 2:
            return first, end
        last_sync = field.vs_fall[0] if field.vs_fall[1] > 0 else max(field.vs_fall[0] - 1, 0)
        limit = max(last_sync, field.vs_rise[0] + self.raster.behind[1]) + 3
        more = 0
        if bottom > 0 and after:
            more = max(min(bottom, after.vs_rise[0] - 1), 0)
        return max(first + top, min(first, limit)), end + min(bottom, 0) + more

    def expected(self):
        """The clocks [from, to) in which a pixel is visible, and the ones in which HBLANK is low"""
        r = self.raster
        used = self.used_offsets()
        visible, open_columns = [], []
        for k, field in enumerate(self.fields):
            first, end = self.rows(k, used[k][1])
            # VSYNC can start in the clock in which the last line of the core ends
            sync = self.place(k + 1, self.fields[k + 1].vs_rise) if k + 1 < len(self.fields) else self.end
            for line in range(first, end):
                start = self.starts[k] + line * r.total + r.front + r.pulse
                a, b = self.columns(used[k][1])
                visible.append((start + a, min(start + b, sync) if used[k][1][:4] != OFF else start + b))
            for line in range(0 if r.hblank_in_gap else field.gap, field.gap + field.lines):
                start = self.starts[k] + line * r.total + r.front
                offsets = used[k][1] if start >= used[k][0] else used[k - 1][1] if k else self.off
                a, b = self.columns(offsets)
                open_columns.append((start + r.pulse + a, start + r.pulse + b))
        return visible, open_columns

    def check(self, changes):
        """Compare the output of the bench. changes: (clock, HBLANK, VBLANK), clocks of this run"""
        r = self.raster
        errors = []
        last = self.starts[-1]
        visible, open_columns = self.expected()
        found_visible, found_open = [], []
        vblank_edges = []
        for i, (clock, hblank, vblank) in enumerate(changes):
            until = changes[i + 1][0] if i + 1 < len(changes) else self.end
            for low, found in ((hblank == "0" and vblank == "0", found_visible), (hblank == "0", found_open)):
                if low and until > clock:
                    if found and found[-1][1] == clock:
                        found[-1] = (found[-1][0], until)
                    else:
                        found.append((clock, until))
            if i and vblank != changes[i - 1][2]:
                vblank_edges.append(clock)
        used = self.used_offsets()
        begin = RESET
        if not self.reset:
            begin = [load for load, _ in used if load >= self.requests[0][0]][0] + r.total
        for name, wanted, found in (("picture", visible, found_visible), ("HBLANK", open_columns, found_open)):
            wanted = [w for w in wanted if w[0] >= begin and w[1] <= last]
            found = [f for f in found if f[0] >= begin and f[1] <= last]
            if wanted != found:
                bad = [("missing",) + self.where(w) for w in sorted(set(wanted) - set(found))]
                bad += [("wrong",) + self.where(f) for f in sorted(set(found) - set(wanted))]
                errors.append("%s: %d lines missing, %d wrong, for example %s" % (
                    name, len(set(wanted) - set(found)), len(set(found) - set(wanted)),
                    "; ".join(str(b) for b in sorted(bad, key=lambda b: b[1:])[:4])))
        for k, field in enumerate(self.fields):
            pulses = [(self.place(k, field.vs_rise), self.place(k, field.vs_fall))]
            pulses += [(at, at + r.pulse) for at in range(self.starts[k] + r.front, self.starts[k + 1], r.total)]
            for start, stop in pulses:
                i = bisect.bisect_right(found_visible, (start, last))
                for a, b in found_visible[max(i - 1, 0):i + 1]:
                    if a < stop and b > start:
                        errors.append("visible during a pulse: " + str(self.where((max(a, start), min(b, stop)))))
                        break
        errors = errors[:6]
        loads = [u[0] for u in used]
        syncs = set(self.place(k, field.vs_rise) for k, field in enumerate(self.fields))
        for clock in vblank_edges:
            k = bisect.bisect_right(loads, clock) - 1
            if k >= 0 and clock > begin and used[k][1] != self.off and clock > loads[k] + 1 and clock < last and clock not in syncs:
                if (clock - self.starts[k] - r.front - VBLANK_DELAY) % r.total:
                    errors.append("VBLANK changes at " + str(self.where((clock, clock))))
                    break
        return errors

    def where(self, interval):
        r = self.raster
        k = bisect.bisect_right(self.starts, interval[0]) - 1
        line, clock = divmod(interval[0] - self.starts[k], r.total)
        return ("picture %d line %d" % (k, line),
                "columns %d to %d" % (clock - r.front - r.pulse, clock - r.front - r.pulse + interval[1] - interval[0] - 1),
                "offsets %s" % (self.used_offsets()[min(k, len(self.fields) - 1)][1],))


# --------------------------------------------------------------------------------------------------
# The rasters
# --------------------------------------------------------------------------------------------------

def named_rasters():
    """(raster, settings). The lines and columns are shorter than the real ones, their order is not."""
    # Minimig: the field flag changes inside of the last visible line
    def amiga(flip):
        return [Field(10, 43, (4, 12), (6, 125), 0, flip), Field(10, 42, (3, 125), (6, 12), 1, flip)]
    every = [((10, 0, 0, 0), 4), ((-20, 0, 0, 0), 4), ((0, 0, 0, 1), 4), ((0, 0, 0, 2), 4), ((0, 0, 0, 3), 4),
             ((0, 0, 0, 2047), 4), ((0, 0, -3, 0), 4), ((0, 0, -2048, 0), 4), ((5, -7, 6, -5), 4),
             ((0, 0, 2047, 2), 4), (OFF, 4), ((-2048, 2047, -2048, 2047), 4)]
    return [
        (Raster("Amiga, interlaced", 12, 33, 32, 223, 77, amiga((-1, 278))), every),
        (Raster("the same, flag with HBLANK", 12, 33, 32, 223, 77, amiga((0, 0))), every),
        (Raster("the same, flag between the two places of VSYNC", 12, 33, 32, 223, 77, amiga((4, 0))), every),
        (Raster("the same, flag at the end of VBLANK", 12, 33, 32, 223, 77, amiga((9, 77))), every),
        # video_sync.vhd of the C64: VBLANK and VSYNC start in the same line, 13 lines are blank
        (Raster("C64 in NTSC", 10, 19, 29, 202, 2, [Field(13, 50, (0, 10), (4, 10))]), every),
        (Raster("C64 in PAL", 8, 19, 30, 191, 5, [Field(42, 54, (9, 8), (13, 8))]), every),
        # VSYNC starts together with the blanking or one line behind it
        (Raster("VSYNC with VBLANK", 11, 20, 30, 150, 0, [Field(12, 28, (0, 0), (3, 0))]), every),
        (Raster("VSYNC one line behind the picture", 11, 20, 30, 150, 11, [Field(12, 28, (1, 11), (4, 11))]), every),
        (Raster("no front porch, VSYNC in the middle of the first line", 0, 20, 30, 150, 50,
                [Field(12, 28, (0, 120), (2, 120))]), every),
        # The sync reshaper makes HSYNC longer than the back porch leaves room for, and VSYNC, too
        (Raster("longer pulses", 20, 24, 76, 180, 10, [Field(16, 40, (4, 20), (5, 20))], 98, 3, 15), every),
        (Raster("longer pulses, longer than the core allows", 20, 24, 50, 180, 10,
                [Field(12, 40, (4, 20), (5, 20))], 98, 6, 21), every),
        (Raster("no HBLANK between two pictures", 11, 20, 30, 150, 11, [Field(12, 28, (3, 11), (6, 11))],
                hblank_in_gap=False), every),
    ]


def random_raster(g, number):
    front, pulse, back = g.choice((0, g.randint(0, 40))), g.randint(6, 40), g.choice((1, g.randint(1, 60)))
    visible = g.randint(64, 160)
    total = front + pulse + back + visible
    blank = total - visible

    def clock():
        return g.choice((0, front, front + pulse, blank, g.randrange(total), g.randrange(total)))

    gap = g.randint(6, 18)
    lines = g.randint(20, 40)
    rise = g.randint(0, gap - 4) * total + clock()
    length = g.choice((g.randint(1, 3) * total, g.randint(1, 3) * total + total // 2, g.randint(20, 3 * total)))

    def place(at):
        return divmod(at, total)

    def end(at, last):
        return place(min(at, last * total + total - 1))

    behind = g.choice(((0, 0, 0), (0, 0, g.randint(9, 40)), (g.randint(1, 120), g.randint(1, 5), g.randint(9, 40))))
    if g.random() < 0.4:
        flag = g.choice((0, 1))
        fields = [Field(gap, lines, place(rise), end(rise + length, gap - 1), flag, (0, 0))]
    else:
        # The second field: VSYNC half a line earlier or later, or at the same place
        gaps = (gap, max(gap + g.choice((-1, 0, 0, 1)), 6))
        heights = (lines, lines + g.choice((-1, 0, 1)))
        second = max(rise + g.choice((-1, 0, 1, 1)) * (total // 2), 0)
        fields = []
        anywhere = g.random() < 0.5
        flip = g.choice(((-1, blank + g.randrange(visible)), (0, 0), (0, clock()), "with VSYNC", "behind VSYNC",
                         (gap - 2, clock()), (gap - 2, clock())))
        for i, at in enumerate((rise, second)):
            stop = at + length if anywhere else rise + length
            here = flip
            if flip == "with VSYNC":
                here = place(at)
            elif flip == "behind VSYNC":
                here = end(max(stop, at + 1), gaps[i] - 1)
            fields.append(Field(gaps[i], heights[i], place(at), end(max(stop, at + 1), gaps[i] - 1), i, here))
    return Raster("random %d" % number, front, pulse, back, visible, g.randint(0, blank), fields,
                  *behind)


def random_settings(g):
    def value(small, large):
        return g.choice((0, 0, g.randint(-small, small), g.randint(-small, small), g.randint(-large, large),
                         g.choice((-2048, 2047))))
    result = [((value(12, 60), value(12, 60), value(4, 30), value(4, 30)), g.randint(2, 4)) for _ in range(5)]
    if g.random() < 0.3:
        result.insert(2, (OFF, 3))
    return result


# --------------------------------------------------------------------------------------------------

class Failure(Exception):
    pass


def call(*arguments, cwd):
    done = subprocess.run([NVC, "--std=2008"] + list(arguments), cwd=cwd, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, universal_newlines=True)
    if done.returncode != 0:
        raise Failure("nvc %s\n%s" % (" ".join(arguments), done.stdout[-2000:]))
    return done.stdout


def play(runs, build):
    """Play all runs in one simulation. Returns the changes of the output for each of them."""
    with open(os.path.join(build, "rasters.txt"), "w") as output:
        for run in runs:
            output.write("\n".join(run.input()) + "\n")
    log = call("-r", "--ieee-warnings=off", "tb_overscan_rasters", cwd=build)
    if "RASTERS PLAYED" not in log:
        raise Failure("the bench did not end:\n" + log[-2000:])
    with open(os.path.join(build, "blanking.txt")) as text:
        lines = [line.split() for line in text]
    if int(lines[-1][0]) != sum(run.end for run in runs):
        raise Failure("the bench played %s clocks, not %d" % (lines[-1][0], sum(run.end for run in runs)))
    changes = [(int(clock), hblank, vblank) for clock, hblank, vblank in lines[:-1]]
    clocks = [c[0] for c in changes]
    result, start = [], 0
    for run in runs:
        a, b = bisect.bisect_right(clocks, start), bisect.bisect_left(clocks, start + run.end)
        here = [(0,) + changes[a - 1][1:]] + [(c - start, h, v) for c, h, v in changes[a:b]]
        result.append(here)
        start += run.end
    return result


def main():
    parser = argparse.ArgumentParser(description="The overscan on many rasters")
    parser.add_argument("mode", nargs="?", choices=("quick", "full"), default="quick")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--keep", action="store_true")
    arguments = parser.parse_args()
    build = tempfile.mkdtemp(prefix="m2m-overscan.")
    bad = 0
    try:
        call("-a", DUT, os.path.join(HERE, "tb_overscan_rasters.vhd"), cwd=build)
        call("-e", "tb_overscan_rasters", cwd=build)
        generator = random.Random(arguments.seed)
        runs = [Run(raster, settings, generator) for raster, settings in named_rasters()]
        for number in range(24 if arguments.mode == "quick" else 600):
            runs.append(Run(random_raster(generator, number), random_settings(generator), generator,
                            generator.random() < 0.7))
        clocks = pictures = 0
        for first in range(0, len(runs), 40):
            part = runs[first:first + 40]
            for run, changes in zip(part, play(part, build)):
                errors = run.check(changes)
                clocks += run.end
                pictures += len(run.fields)
                named = not run.raster.name.startswith("random")
                if errors:
                    bad += 1
                    print("FAIL  " + run.raster.describe())
                    for error in errors:
                        print("      " + error)
                elif named:
                    print("ok    " + run.raster.name)
            sys.stdout.flush()
        print("%d rasters, %d pictures, %d clocks" % (len(runs), pictures, clocks))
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
