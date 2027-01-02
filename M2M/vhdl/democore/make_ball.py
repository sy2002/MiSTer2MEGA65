#!/usr/bin/env python3
"""Make the two ROMs for the demo core: a picture for the ball of the game, and colors for the paddle.

    make_ball.py ball.rom [paddle.rom]

Copy the files to the SD card and load them with the lines "ROM" and "Paddle" of the menu. Space on
such a line unloads the file again.

The picture is below. It has 10 lines with 20 pixels, because a pixel of the demo core is half as
wide as it is high. Each letter stands for a color, and a point is transparent. The file has the
four letters BALL at its beginning and then one byte for each pixel: 3 bits red, 3 bits green and
2 bits blue. CORE/vhdl/demo_rom.vhd checks the letters and the length. The file for the paddle has
only the colors of its 100 columns, from the left to the right.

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

PADDLE = "".join(20 * letter for letter in "DROYW")


def make(picture=PICTURE):
    """Return the file for a picture of 10 lines with 20 letters"""
    lines = picture.split()
    if len(lines) != 10 or any(len(line) != 20 for line in lines):
        raise ValueError("the picture needs 10 lines with 20 pixels")
    pixels = [COLORS[letter] for line in lines for letter in line]
    return HEAD + to_bytes(pixels)


def make_paddle(columns=PADDLE):
    """Return the file for a paddle with 100 columns"""
    if len(columns) != 100:
        raise ValueError("the paddle needs 100 columns")
    return to_bytes(COLORS[letter] for letter in columns)


def to_bytes(colors):
    return bytes(red << 5 | green << 2 | blue for red, green, blue in colors)


def main():
    if len(sys.argv) not in (2, 3):
        print(__doc__)
        return 2
    for name, content in zip(sys.argv[1:], (make(), make_paddle())):
        with open(name, "wb") as rom:
            rom.write(content)
    return 0


if __name__ == "__main__":
    sys.exit(main())
