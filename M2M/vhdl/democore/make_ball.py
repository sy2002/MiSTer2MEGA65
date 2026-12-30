#!/usr/bin/env python3
"""Make a ROM for the demo core: a picture for the ball of the game.

    make_ball.py ball.rom

Copy the file to the SD card and load it with the line "ROM" of the menu. Space on this line
unloads it again.

The picture is below. It has 10 lines with 20 pixels, because a pixel of the demo core is half as
wide as it is high. Each letter stands for a color, and a point is transparent. The file has the
four letters BALL at its beginning and then one byte for each pixel: 3 bits red, 3 bits green and
2 bits blue. CORE/vhdl/demo_rom.vhd checks the letters and the length.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import sys

HEAD = b"BALL"

COLORS = {           # red, green (0 to 7), blue (0 to 3)
    ".": (0, 0, 0),
    "W": (7, 7, 3),
    "Y": (7, 6, 0),
    "O": (7, 4, 0),
    "R": (6, 1, 0),
    "D": (3, 0, 0),
}

PICTURE = """
......YYYYYYYY......
...YYYYYYYYYYYYOO...
..YYYWWWYYYYYYYOOO..
.YYYWWWWYYYYYYOOOOR.
YYYYWWWYYYYYYOOOOORR
YYYYYYYYYYYYOOOOORRR
.OYYYYYYYYOOOOOORRD.
..OOOOOOOOOOOORRRD..
...OOOOOOOORRRRDD...
......RRRRRRDD......
"""


def make(picture=PICTURE):
    """Return the file for a picture of 10 lines with 20 letters"""
    lines = picture.split()
    if len(lines) != 10 or any(len(line) != 20 for line in lines):
        raise ValueError("the picture needs 10 lines with 20 pixels")
    pixels = [COLORS[letter] for line in lines for letter in line]
    return HEAD + bytes(red << 5 | green << 2 | blue for red, green, blue in pixels)


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    with open(sys.argv[1], "wb") as rom:
        rom.write(make())
    return 0


if __name__ == "__main__":
    sys.exit(main())
