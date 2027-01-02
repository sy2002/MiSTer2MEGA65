#!/usr/bin/env python3
"""The complete firmware runs in the emulator (shell_emu.py), from power-on on.

First with the core in CORE/: it has to start, the menu has to open and close.
This finds a menu that does not fit into its memory, a wrong OPTM_SIZE and
everything else that the Shell answers with a fatal error. If it still has the
example of a remembered file (CORE/m2m-rom/remembered_files.asm), this file has to
come back.

Then with a small core of the test, in which a user walks through a submenu, a
help page and the file browser, mounts a disk image, and the core writes to it.
This core sends no picture: the Shell reports this without a warning. The suite
core-info has the other cases of this report.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from mkfat32 import Fat32
from shell_emu import (CLOSE, DRIVE, HEADLINE, HELP, LINE, SELECTED, START, SUBMENU, Card, Core, Shell, User)
from testbed import compare, report, settings_path

MENU = [
    ("Test Core", HEADLINE),
    ("", LINE),
    (" Video: %s", SUBMENU),
    (" PAL", 1 | SELECTED, "PAL"),
    (" NTSC", 1, "NTSC"),
    (" Back", SUBMENU | CLOSE),
    (" Drive:%s", DRIVE | START | 2, "DRIVE"),
    (" About", HELP | 3),
    (" Close Menu", CLOSE),
]


def this_core():
    fat = Fat32()
    fat.add_file("/m2m/readme.txt", b"1")
    with Shell() as shell:
        user = User().screen().press("SPACE").screen().press("HELP").screen().press("HELP").screen()
        trace = shell.run(user, card=Card(fat))
        menu = trace.screens[2]
        size = shell.number("OPTM_DX") + 2, shell.number("OPTM_DY") + 2
        lines = shell.read("config.vhd")
        remembered = remembered_file(shell) if "OSM_REMEMBER_X" in shell.labels else []
    if trace.end != "END":
        print(trace.console[-600:])
    title = [line.strip() for line in menu.lines if line.strip()][0] if menu else "nothing"
    results = [
        compare("this core starts, its menu opens and closes", ["END", True, None], [trace.end, bool(menu), trace.screens[3]]),
        compare("keyboard and joysticks are connected in the end", "ALL", (["CONNECTED ALL"] + trace.of("CONNECTED"))[-1].split()[1]),
        compare("the size of the menu and its first line", [size, True],
                [menu and (menu.width, menu.height), title.split("%")[0][:8] in lines]),
    ]
    print("     %d words of the general stack are free, %d of the one of the file browser, register bank %d is the highest"
          % (trace.stack - shell.labels["HEAP"] - shell.labels["MENU_HEAP_SIZE"] - shell.labels["HEAP_SIZE"],
             trace.browser_stack - shell.browser_stack, trace.banks))
    return results + remembered


def remembered_file(shell):
    """The example of the demo core: "Remember Drive X" is on, and the file is there or not."""
    switch, bits = shell.labels["OSM_REMEMBER_X"], shell.number("OPTM_SIZE") + shell.number("OPTM_FLAGS")
    settings = settings_path(shell.read("config.vhd"))
    defaults = shell.run(User().settings()).settings[0][:bits]
    defaults[switch] = 1

    def card(path):
        fat = Fat32()
        fat.add_file("/m2m/one.d64", b"1" * 1024)
        fat.add_file(settings, bytes(defaults) + path.encode().ljust(256 * shell.number("RMB_FILES"), b"\0"))
        return Card(fat)

    # The file is there. Then look for the switch in the menu, from the last line on upwards
    user = User().press("SPACE", "HELP").screen().press("RIGHT")
    for _ in range(20):
        user.screen().press("UP")
    there = shell.run(user, card=card("/m2m/one.d64"))
    found = [i for i, screen in enumerate(there.screens[1:]) if screen and "Remember Drive X" in screen.selected]
    # It is gone: a window. "Not now", and then the switch of the empty drive is switched off
    after = card("/m2m/gone.d64")
    user = User().press("SPACE").screen().press("RUNSTOP", "HELP", "RIGHT", *["UP"] * (found or [0])[0]).press("RETURN", "HELP")
    gone = shell.run(user.wait(4000), card=after)
    window, saved = gone.screens[0], after.read(settings)
    return [
        compare("drive X gets its disk image again", ["MOUNT DRIVE 0", True], [event[:13] for event in there.of("MOUNT")] +
                [bool(there.screens[0]) and "one.d64" in str(there.screens[0])]),
        compare("the image is gone: a window with a title, the reason and the path", [True] * 3,
                [bool(window) and bool(window.lines[1]), bool(window) and " The file was not found." in window,
                 bool(window) and " /m2m/gone.d64" in window]),
        compare("the switch forgets the file of an empty drive", [True, 0, 0], [bool(found), saved[switch], saved[bits]]),
    ]


def small_core():
    fat = Fat32()
    fat.add_file("/two.d64", b"2" * 1024)
    fat.add_file("/one.d64", b"1" * 2048)
    fat.add_file("/Games/three.d64", b"3" * 1024)
    card = Card(fat)
    with Shell(Core(MENU, drives=1, pages=[["Welcome"], ["Page 1\\n"]])) as shell:
        shell.devices.append("M FF 30 0 1 1 0 0")                       # the sizes without a picture, see core_info_test.py
        user = User().press("HELP").screen()                            # 0: the menu
        user.press("UP", "RETURN").screen()                             # 1: the submenu
        user.press("DOWN", "RETURN", "RUNSTOP").screen().settings()     # 2: back, with NTSC
        user.press("DOWN", "DOWN", "RETURN").screen()                   # 3: a help page
        user.press("SPACE", "UP", "RETURN").screen()                    # 4: the file browser
        user.press("DOWN", "RETURN").screen().settings()                # 5: mounted
        user.press("HELP").screen()                                     # 6: closed
        user.do("write", 0, 0x41).wait(1000).do("write", 0, 0x42).press("HELP").screen()        # 7: unsaved data
        user.wait(4000).screen()                                        # 8: saved
        user.press("SPACE").screen()                                    # 9: unmounted
        user.press("HELP").wait(1000)                                   # the main loop writes the report about the picture
        trace = shell.run(user, card=card)
        pal, ntsc, drive = shell.line("PAL"), shell.line("NTSC"), shell.line("DRIVE")
    s = trace.screens
    line = lambda n: s[n].lines[3]
    return [
        compare("the menu", ["Test Core", "-" * 30, " Video: PAL", " Drive:<Mount Drive>", " About", " Close Menu"], s[0].lines[:6]),
        compare("the line at the start", "Drive:<Mount Drive>", s[0].selected),
        compare("the submenu", ["*PAL", " NTSC", " Back"], s[1].lines[:3]),
        compare("NTSC is selected", [" Video: NTSC", 0, 1], [s[2].lines[2], trace.settings[0][pal], trace.settings[0][ntsc]]),
        compare("a help page and the file browser fill the screen", [(0, 0), (s[4].width, s[4].height)], [(s[3].x, s[3].y), (s[3].width, s[3].height)]),
        compare("the file browser", ["<Games>", "one.d64", "two.d64"], s[4].lines[:3]),
        compare("the image is mounted", ["=Drive:one.d64", 1], [line(5), trace.settings[1][drive]]),
        compare("the menu is closed", None, s[6]),
        compare("the menu while the drive saves and later", ["=Drive:<Saving>", "=Drive:one.d64", " Drive:<Mount Drive>"], [line(7), line(8), line(9)]),
        compare("events of the drive", ["MOUNT DRIVE 0 SIZE 2048 TYPE 0", "SAVED DRIVE 0", "UNMOUNT DRIVE 0 SIZE 0 TYPE 0"],
                trace.of("MOUNT", "SAVED", "LOST", "UNMOUNT")),
        compare("the file on the card", b"B" * 512 + b"1" * 1536, card.read("/one.d64")),
        compare("the report about the picture: there is none, and no warning", [("1", "1"), ("0", "0"), False],
                re.findall(r"DX= *(\d+) +DY= *(\d+)", trace.console) + ["Warning: ASCAL" in trace.console]),
        compare("the end of the script", "END", trace.end),
    ]


if __name__ == "__main__":
    report(lambda: this_core() + small_core())
