#!/usr/bin/env python3
"""Test of the keyboard shortcuts of the demo core (CORE/m2m-rom/shortcut_keys.asm).

@PORT-TODO: This test belongs to the keys of the demo core. When you give the keys
another meaning, change KEYS as well.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from menu_model import source, words
from testbed import HERE, compare, report, run

VHDL = HERE + "/../../../CORE/vhdl/"

# The function key, the result of VD_NEXT_DISK or the line of the volume, and what has to happen
KEYS = [
    (0, 0, "PRESS {OPTM_G_Drive_X}"),
    (1, 0, "SESSION 0000|NEXT DISK 0000|MESSAGE Drive X: SIDE B.D64 SHOW"),
    (1, 1, "SESSION 0000|NEXT DISK 0000|PRESS {OPTM_G_Drive_X}"),       # no image: open the browser
    (1, 2, "SESSION 0000|NEXT DISK 0000|Drive X: no other disk image"),
    (1, 3, "SESSION 0000|NEXT DISK 0000|Drive X: still saving"),
    (1, 4, "SESSION 0000|NEXT DISK 0000|PRESS {OPTM_G_Drive_X}"),       # another SD card
    (2, 0, "SET {OSM_HDMI_ZOOM}|TO 0001|SAVE LATER|HDMI zoom-in: on"),
    (2, 0, "SET {OSM_HDMI_ZOOM}|TO 0000|SAVE LATER|HDMI zoom-in: off"),
    (3, 0, ""),
] + [
    # F13 and F14: the new line, then the old one. At the two ends there is only the message
    (4, line, "SET {OSM_VOLUME_100+%d}|TO 0001|SET {OSM_VOLUME_100+%d}|TO 0000|SAVE LATER|Volume: %d%%|REPEAT"
     % (line + 1, line, 95 - 5 * line)) for line in range(20)
] + [
    (5, line, "SET {OSM_VOLUME_100+%d}|TO 0001|SET {OSM_VOLUME_100+%d}|TO 0000|SAVE LATER|Volume: %d%%|REPEAT"
     % (line - 1, line, 105 - 5 * line)) for line in range(1, 21)
] + [(4, 20, "Volume: 0%|REPEAT"), (5, 0, "Volume: 100%|REPEAT")]


def test():
    names = {}
    for file, old, new in (("mega65.vhd", "C_MENU_", "OSM_"), ("config.vhd", "OPTM_G_", "OPTM_G_")):
        with open(VHDL + file) as f:
            for name, value in re.findall(r"^constant %s(\w+)\s*:.*?:=\s*(\d+)\s*;" % old, f.read(), re.M):
                names[new + name] = int(value)
    keys = words("KEYS", *([key, result] for key, result, _ in KEYS), [0xFFFF])
    got = run("shortcut_keys_test", files={
        "shortcut_names.asm": source(["%-31s .EQU %d" % item for item in names.items()] + keys)})
    expected = []
    for key, _, lines in KEYS:
        lines = re.sub(r"{(\w+)\+?(\d*)}", lambda m: "%04X" % (names[m.group(1)] + int(m.group(2) or 0)), lines)
        expected += ["KEY %04X" % key] + [line for line in lines.split("|") if line]
    return [compare("F9 to F14", expected, got)]


if __name__ == "__main__":
    report(test)
