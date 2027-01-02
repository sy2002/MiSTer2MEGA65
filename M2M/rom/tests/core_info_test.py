#!/usr/bin/env python3
"""Test of the report about the picture on the serial console (../coreinfo.asm).

The Shell compares two measurements of the picture: the one of the scaler
(ASCAL) and the one of the counters of M2M. It warns when they differ, for
example because a zoom window cuts the picture. When the core sends no picture
at all, the scaler shows 1 x 1, because av_pipeline.vhd adds 1 to its last
column and its last line, and the counters show 0 x 0. This is no difference
between the two.

The complete firmware runs in the emulator (shell_emu.py), which prints the
report about 2.5 seconds after the start.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from mkfat32 import Fat32
from shell_emu import CLOSE, SELECTED, START, Card, Core, Shell, User
from testbed import compare, report

WARNING = "Warning: ASCAL and M2M measurements diverge."
# What it is, size of the scaler, size of the counters, warning
PICTURES = [
    ("a picture", (720, 576), (720, 576), False),
    ("a zoom window", (512, 400), (720, 576), True),
    ("only the height differs", (720, 575), (720, 576), True),
    ("no blanking arrives at the scaler", (1, 1), (720, 576), True),
    ("no horizontal blanking", (1, 1), (0, 288), True),
    ("no picture", (1, 1), (0, 0), False),
]


def test():
    results = []
    menu = [(" One", 1 | SELECTED | START), (" Two", 1), (" Close Menu", CLOSE)]
    with Shell(Core(menu)) as shell:
        devices = shell.devices
        for what, scaler, counters, wanted in PICTURES:
            # The system info device (0x00FF), window 0x0030: both sizes, and nothing else
            shell.devices = devices + ["M FF 30 0 %X %X %X %X" % (scaler + counters)]
            console = shell.run(User().wait(4000).press("SPACE"), card=Card(Fat32())).console
            sizes = [tuple(map(int, size)) for size in re.findall(r"DX= *(\d+) +DY= *(\d+)", console)]
            results.append(compare(what, ([scaler, counters], wanted), (sizes, WARNING in console)))
    return results


if __name__ == "__main__":
    report(test)
