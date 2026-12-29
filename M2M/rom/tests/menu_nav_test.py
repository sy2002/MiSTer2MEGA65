#!/usr/bin/env python3
"""Test of the navigation in the options menu (../menu.asm).

menu_nav_test.asm runs the menu with the keys of a script and prints every
step. The scripts stand here. menu_model.py plays them as well and says what
has to happen.

done by sy2002 in 2026 and licensed under GPL v3
"""

from menu_model import (CORNERS, KEY_CLOSE, KEY_DOWN, KEY_MENUUP, KEY_SELALT, KEY_SELECT, KEY_UP, REDRAW,
                        SAMPLE, Session, items, source, table, words)
from testbed import compare, report, run


def sample():
    """Walk through a menu with two levels of submenus."""
    s = Session(SAMPLE)
    s.press(KEY_UP)                                 # wraps to the last line
    s.at(0, " Close Menu")
    s.press(KEY_DOWN)                               # and back to the first one
    s.at(0, " Drive 8: %s")
    s.press(KEY_SELECT, KEY_SELALT)                 # a switch: on and off

    s.go(KEY_DOWN, " Display: %s")
    s.press(KEY_SELECT)
    s.at(1, " 16:9")
    s.press(KEY_SELALT)                             # another item of the group
    s.press(KEY_SELECT)                             # selected already
    s.go(KEY_DOWN, " Filter: %s")
    s.press(KEY_SELECT)
    s.at(2, " Sharp")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " Back from filter")
    s.press(KEY_SELECT)                             # leave with "Back"
    s.at(1, " Filter: %s")
    s.press(KEY_SELECT, REDRAW | KEY_UP)            # wraps inside of the submenu
    s.at(2, " Back from filter")
    s.press(KEY_MENUUP)                             # leave with Run/Stop
    s.at(1, " Filter: %s")
    s.press(KEY_MENUUP)
    s.at(0, " Display: %s")

    s.go(KEY_DOWN, " Volume: %s")                   # texts that end with a %
    s.press(KEY_SELECT)
    s.at(3, " 0%")
    s.press(KEY_SELECT, KEY_MENUUP)

    s.go(KEY_DOWN, " Advanced")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " Scaling: %s")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " Large")
    s.press(KEY_CLOSE)                              # close it two levels deep
    s.press(REDRAW | KEY_SELECT)                    # it opens at the same place
    s.at(5, " Large")
    s.press(KEY_MENUUP)
    s.at(4, " Scaling: %s")
    s.press(KEY_MENUUP)
    s.at(0, " Advanced")
    s.press(KEY_MENUUP)                             # closes the menu
    s.go(KEY_UP, " Close Menu")
    s.press(KEY_SELECT)
    return s


def corners():
    s = Session(CORNERS)
    s.press(KEY_DOWN, KEY_SELECT)                   # the first line of the
    s.at(1, " B: %s")                               # submenu is a submenu
    s.press(KEY_SELECT)
    s.at(2, " x")
    s.press(KEY_MENUUP, KEY_DOWN)
    s.at(1, " Back from A")
    s.press(KEY_SELECT)
    s.at(0, " A: %s")
    s.press(KEY_DOWN, KEY_SELECT)                   # the submenu is empty
    s.at(3, " Back from empty")
    s.press(KEY_DOWN, KEY_SELECT)
    s.at(0, " Empty")
    s.press(KEY_MENUUP)
    return s


SCRIPTS = [sample, corners]


def test():
    sessions = [script() for script in SCRIPTS]
    lines = []
    for i, s in enumerate(sessions):
        lines += items("ITEMS_%d" % i, s.menu.texts)
        lines += words("GROUPS_%d" % i, s.menu.groups)
        lines += words("STATE_%d" % i, s.menu.selected)
    lines += table("SCRIPTS", [
        ([s.menu.start, len(s.menu.groups), "ITEMS_%d" % i, "GROUPS_%d" % i, "STATE_%d" % i, len(s.keys)], s.keys)
        for i, s in enumerate(sessions)])

    # One comparison per script
    got, blocks = run("menu_nav_test", files={"menu_nav_scripts.asm": source(lines)}), []
    for line in got:
        if line == "MENU" or not blocks:
            blocks.append([])
        blocks[-1].append(line)
    blocks += [[]] * (len(sessions) - len(blocks))
    return [compare("%s: %d keys" % (script.__name__, len(s.keys)), ["MENU"] + s.trace, block)
            for script, s, block in zip(SCRIPTS, sessions, blocks)]


if __name__ == "__main__":
    report(test)
