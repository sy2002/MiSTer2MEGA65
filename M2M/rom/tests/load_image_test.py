#!/usr/bin/env python3
"""Test of LOAD_IMAGE (../shell.asm), which loads a disk image.

The core tells LOAD_IMAGE the type of the image, a number from 0 to 3. It has
to come back at the end, together with the complete file in the device. The
device of a ROM hears about the new file before the first byte, but only if the
core accepts it: otherwise the ROM that is loaded has to stay.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import tempfile

from mkfat32 import Fat32
from testbed import compare, report, routine, run

SIZE = 3001


def test():
    card = Fat32()
    card.add_file("/TEST.IMG", bytes(i & 0xFF for i in range(SIZE)))
    with tempfile.TemporaryDirectory() as temp:
        image = os.path.join(temp, "card.img")
        card.write_raw(image)
        got = run("load_image_test", card=image, files={"load_image.asm": routine("shell.asm", "LOAD_IMAGE")})
    return [
        compare("the SD card is mounted", ["0000"], got[:1]),
        compare("the four image types", ["0000 %04X %04X" % (kind, SIZE) for kind in range(4)], got[1:5]),
        compare("the core refuses the file", ["0017 4321 0000"], got[5:6]),
        compare("the core refuses a ROM", ["0017 4321 0000"], got[6:7]),
        compare("the core accepts a ROM", ["CSR 0105 0001 FFFF", "0000 0000 %04X" % SIZE], got[7:9]),
        compare("the core drops the ROM and refuses the file", ["CSR 0105 0001 FFFF", "0017 4321 0000"], got[9:]),
    ]


if __name__ == "__main__":
    report(test)
