#!/usr/bin/env python3
"""The ROM of the demo core changes the ball, and a wrong file is refused.

    test_demo_rom.py [quick|full]

Runs tb_demo_rom.vhd: MEGA65_Core gets files over the bus of QNICE, in the way in which the
firmware sends them, and the bench reads the ball out of the next picture. quick looks at the
picture after one good and one wrong file, full after each step. The files:

* the one that make_ball.py makes: the ball has the picture of the file, and the background
  shines through where the picture is transparent
* one byte too short, one byte too long, and a long one that would overwrite the beginning
  of the RAM if the device did not look at the upper bits of the address. The ball does not
  show this mistake, because the device refuses the file. So QNICE reads the RAM back.
* one with another head
* one that has only the first two letters of the head, after a good file: the device must not
  remember the other two letters from the file before
* another good file, and then Space, which unloads it

The paddle gets its colors from a plain RAM: it has them as soon as the bit of its menu line is on. One
of its columns is transparent. A file for the ball that comes afterwards must not change this RAM.

After each wrong file and after Space the ball has its built-in color again. While a file is
copied, the core must not use it: it is a mixture of the old file and the new one.

Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

# @PORT-TODO: This folder only tests the demo core: delete it together with the demo core.

import os
import re
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
from core_box import ROOT, CoreBox, Failure, menu_lines  # noqa: E402

sys.path.insert(0, os.path.join(ROOT, "M2M", "vhdl", "democore"))
from make_ball import PADDLE, make, make_paddle  # noqa: E402

BUILT_IN = "EE4020"
GREEN = "40EE20"                        # the paddle without a file
BACKGROUND = {"88CCAA", "557766"}
IDLE, READY, ERROR = 0, 2, 3
WRONG_LENGTH, WRONG_HEAD = (1, "Not_204_bytes_long_\\n"), (2, "This_is_no_ball____\\n")

GOOD = make()
OTHER = make("\n".join(["W" * 10 + "." * 10, "D" * 20] * 5))
# (step for the bench, what it is, file or None, answer, (error, text), look at the picture in quick)
STEPS = [
    (None, "no file", None, IDLE, None, False),
    (GOOD, "a good file", GOOD, READY, None, True),
    (GOOD[:2], "only two letters after a good file", None, ERROR, WRONG_LENGTH, False),
    (GOOD[:-1], "a byte is missing", None, ERROR, WRONG_LENGTH, False),
    (GOOD + b"\x01", "a byte too much", None, ERROR, WRONG_LENGTH, False),
    (GOOD + b"X" * 300, "a file that is longer than the RAM", None, ERROR, WRONG_LENGTH, False),
    (b"BELL" + GOOD[4:], "another head", None, ERROR, WRONG_HEAD, True),
    (OTHER, "another good file", OTHER, READY, None, False),
    ("U", "unloaded", None, IDLE, None, False),
]


def colors(value):
    """The colors that a byte can have in the picture of the core. 0 is transparent. All others have 3, 3 and 2 bits, repeated
    until there are 8."""
    red, green, blue = value >> 5, value >> 2 & 7, value & 3
    return BACKGROUND if value == 0 else {
        "%02X%02X%02X" % (red << 5 | red << 2 | red >> 1, green << 5 | green << 2 | green >> 1, blue * 0x55)}


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "quick"
    if mode not in ("quick", "full"):
        print(__doc__)
        return 2
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-demo-rom.")
    try:
        box = CoreBox(os.path.join(build, "core"), empty=("audio_volume",))
        lines = []
        for step, _, _, _, _, look in STEPS:
            look = int(look or mode == "full")
            lines.append("N %d" % look if step is None else "U %d" % look if step == "U" else
                         "L %d %d %s" % (look, len(step), " ".join("%02X" % byte for byte in step)))
        paddle = make_paddle(PADDLE[:50] + "." + PADDLE[51:])
        line = [text for text, _ in menu_lines()].index(" Paddle: %s")
        # before the last file for the ball
        lines.insert(-2, "P 1 %d %s" % (line, " ".join("%02X" % byte for byte in paddle)))
        lines.append("C 0")
        box.write("files.txt", "\n".join(lines) + "\n")
        box.compile(os.path.join(HERE, "tb_demo_rom.vhd"))
        output = box.run("tb_demo_rom")
        found = re.findall(r"^STEP answer=(\d+) error=(\d+) status=\d+ early=(.) head=(\d+) text=(.*)"
                           r"(?:\nRAM (.*))?(?:\nBALL ?(.*))?", output, re.M)
        if len(found) != len(STEPS):
            raise Failure("%d steps, not %d\n%s" % (len(found), len(STEPS), output[-1000:]))
        for (step, name, wanted, answer, message, look), (got, error, early, head, text, ram, ball) in zip(STEPS, found):
            before = len(errors)
            if step not in (None, "U") and bytes.fromhex(ram) != step[:256]:
                errors.append("%s: the beginning of the RAM is not the beginning of the file" % name)
            if int(got) != answer:
                errors.append("%s: the device answers %s, wanted %d" % (name, got, answer))
            if (int(error), text) != (message or (0, "_" * 21)):
                errors.append("%s: error %s \"%s\"" % (name, error, text))
            if early != "0":
                errors.append("%s: the core uses the file before it is complete" % name)
            if step not in (None, "U") and head != "".join("%d" % (step[i:i + 1] == GOOD[i:i + 1]) for i in range(4)):
                errors.append("%s: the head of the file is compared wrong, or it is the one of the file before: %s" % (name, head))
            pixels = ball.split()
            if len(pixels) != (200 if look or mode == "full" else 0):
                errors.append("%s: %d pixels" % (name, len(pixels)))
            for number, pixel in enumerate(pixels):
                if pixel not in (colors(wanted[4 + number]) if wanted else {BUILT_IN}):
                    errors.append("%s: pixel %d of the ball is %s" % (name, number, pixel))
                    break
            print("%s  %s" % ("FAIL" if len(errors) > before else "ok  ", name))
        built_in, loaded = [line.split() for line in re.findall(r"^PADDLE (.*)", output, re.M)]
        right = built_in == [GREEN] * 100 and len(loaded) == 100 and all(
            pixel in colors(value) for pixel, value in zip(loaded, paddle))
        print("%s  the colors of the paddle" % ("ok  " if right else "FAIL"))
        errors += [] if right else ["the paddle does not have the colors of its file, or it has them too early"]
    except Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(build)
    for error in errors[:10]:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
