#!/usr/bin/env python3
"""Test of the keyboard shortcuts of the demo core (CORE/m2m-rom/shortcut_keys.asm).

It belongs to the keys of the demo core. When you give the keys another meaning,
change EXPECTED as well.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from menu_model import source
from testbed import HERE, compare, report, run

VHDL = HERE + "/../../../CORE/vhdl/"

EXPECTED = """KEY 0000
PRESS {OPTM_G_Drive_X}
KEY 0000
PRESS {OPTM_G_Drive_X}
KEY 0001
KEY 0001
KEY 0002
SET {OSM_HDMI_ZOOM}
TO 0001
SAVE LATER
HDMI zoom-in: on
KEY 0002
SET {OSM_HDMI_ZOOM}
TO 0000
SAVE LATER
HDMI zoom-in: off
KEY 0003
KEY 0003
KEY 0004
KEY 0004
KEY 0005
KEY 0005"""


def test():
    names = {}
    for file, old, new in (("mega65.vhd", "C_MENU_", "OSM_"), ("config.vhd", "OPTM_G_", "OPTM_G_")):
        with open(VHDL + file) as f:
            for name, value in re.findall(r"^constant %s(\w+)\s*:.*?:=\s*(\d+)\s*;" % old, f.read(), re.M):
                names[new + name] = int(value)
    got = run("shortcut_keys_test", files={
        "shortcut_names.asm": source(["%-31s .EQU %d" % item for item in names.items()])})
    expected = EXPECTED.format(**{name: "%04X" % value for name, value in names.items()})
    return [compare("F9 to F14", expected.split("\n"), got)]


if __name__ == "__main__":
    report(test)
