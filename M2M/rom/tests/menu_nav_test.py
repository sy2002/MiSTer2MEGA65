#!/usr/bin/env python3
"""Test of the navigation in the options menu (../menu.asm).

menu_nav_test.asm runs the menu with the keys of a script and prints every
step. The scripts stand here. menu_model.py plays them as well and says what
has to happen.

done by sy2002 in 2026 and licensed under GPL v3
"""

from menu_model import (CORNERS, DRIVES, KEY_CLOSE, KEY_DOWN, KEY_FIRST, KEY_LAST, KEY_MENUUP, KEY_SELALT, KEY_SELECT,
                        KEY_UP, LARGE, REDRAW, SAMPLE, SINGLE, Session, Stopped, items, source, table, words)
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


def drives():
    """Lines that appear and disappear."""
    s = Session(DRIVES)
    s.at(0, " Drives: %s")                          # the start line is hidden
    s.press(KEY_SELECT)
    s.at(1, " One drive")
    s.go(KEY_DOWN, " A is an image")
    s.press(KEY_SELECT, KEY_MENUUP, KEY_UP)
    s.at(0, " A: %s")                               # now the start line is there
    s.go(KEY_DOWN, " Drives: %s")
    s.press(KEY_SELECT, KEY_DOWN)
    s.at(1, " Two drives")
    s.press(KEY_SELECT)                             # swaps the modes of drive B,
    s.go(KEY_DOWN, " B is real")                    # the selected one is hidden
    s.press(KEY_SELECT)
    s.press(KEY_MENUUP, KEY_DOWN)
    s.at(0, " Turbo")
    s.press(KEY_CLOSE)
    return s


def turbo():
    """The first line of a submenu is hidden, and the mother is a switch."""
    s = Session(DRIVES)
    s.go(KEY_DOWN, " Display: %s")
    s.press(KEY_SELECT)
    s.at(2, " 50 Hz")
    s.press(KEY_MENUUP)
    s.go(KEY_UP, " Turbo")
    s.press(KEY_SELECT, KEY_DOWN)                   # on: lines appear below it
    s.at(0, " 2x")
    s.go(KEY_DOWN, " Display: %s")
    s.press(KEY_SELECT)
    s.at(2, " 60 Hz")
    s.press(KEY_DOWN, KEY_SELECT, KEY_MENUUP)
    s.go(KEY_UP, " Turbo")
    s.press(KEY_SELECT, KEY_DOWN)                   # off
    s.at(0, " Display: %s")
    s.press(KEY_MENUUP)
    return s


def core():
    """The core selects items itself, and some of them are hidden."""
    s = Session(DRIVES, core={
        (10, 1): (" B is an image", 1),             # a hidden line becomes selected
        (10, 0): (" B is off", 1),
        (SINGLE | 15, 1): (" B is off", 1),         # from a visible to a hidden line
        (SINGLE | 15, 0): (" B is an image", 1),    # and back
    })
    s.press(KEY_SELECT, KEY_DOWN, KEY_SELECT)       # two drives
    s.go(KEY_DOWN, " Use an image in B")
    s.press(KEY_SELECT, KEY_SELECT)
    s.go(KEY_UP, " One drive")
    s.press(KEY_SELECT, KEY_DOWN, KEY_MENUUP, KEY_MENUUP)
    return s


def mother():
    """The core selects an item of a mother itself, and the line that the user has
    selected is not a mother."""
    s = Session(DRIVES, core={
        (SINGLE | 15, 1): (" Two drives", 1),
        (SINGLE | 15, 0): (" One drive", 1),
    })
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " Use an image in B")
    s.press(KEY_SELECT, KEY_UP)
    s.at(1, " B is real")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " Use an image in B")
    s.press(KEY_SELECT, KEY_UP)
    s.at(1, " B is off")
    s.press(KEY_MENUUP, KEY_MENUUP)
    return s


def background():
    """The core changes lines while the menu waits for a key."""
    s = Session(DRIVES)
    s.go(KEY_UP, " Close Menu")
    s.background(" Turbo", 1)                       # lines appear above the cursor
    s.press(KEY_UP)
    s.at(0, " Display: %s")
    s.press(KEY_UP)
    s.background(" Turbo", 1)                       # no change, and the menu goes on
    s.background(" Use an image in B", 1)           # the line is no mother
    s.press(KEY_SELECT, KEY_DOWN)
    s.at(0, " Display: %s")
    s.go(KEY_UP, " 2x")
    s.background(" Turbo", 0)                       # the line of the cursor disappears
    s.at(0, " Display: %s")
    s.press(KEY_SELECT)
    s.at(2, " 50 Hz")
    s.background(" Turbo", 1)                       # other lines in the submenu
    s.at(2, " 60 Hz")
    s.press(KEY_DOWN, KEY_SELECT, KEY_MENUUP)
    s.go(KEY_UP, " Drives: %s")
    s.press(KEY_SELECT)
    s.background(" Two drives", 1)                  # an item of a group
    s.press(KEY_UP, KEY_UP, KEY_UP)
    s.at(1, " B is real")
    s.press(KEY_SELECT, KEY_CLOSE)
    return s


def already():
    """The core selects an item that is selected already."""
    s = Session(DRIVES, core={
        (11, 0): (" One drive", 1),                 # visible
        (11, 1): (" B is off", 1),                  # hidden after "Two drives"
    })
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " A is an image")
    s.press(KEY_SELECT)
    s.go(KEY_UP, " Two drives")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " A is real")
    s.press(KEY_SELECT, KEY_MENUUP, KEY_MENUUP)
    return s


def first_last():
    """Cursor left and right go to the first and to the last line."""
    s = Session(SAMPLE)
    s.press(KEY_LAST)
    s.at(0, " Close Menu")
    s.press(KEY_LAST)                               # it is there already
    s.at(0, " Close Menu")
    s.press(KEY_FIRST)                              # skips title and separator
    s.at(0, " Drive 8: %s")
    s.press(KEY_FIRST)
    s.at(0, " Drive 8: %s")
    s.go(KEY_DOWN, " Volume: %s")                   # from the middle
    s.press(KEY_FIRST)
    s.at(0, " Drive 8: %s")
    s.go(KEY_DOWN, " Display: %s")
    s.press(KEY_SELECT, KEY_LAST)                   # stays inside of the submenu
    s.at(1, " Back from display")
    s.press(REDRAW | KEY_FIRST)
    s.at(1, " 16:9")
    s.go(KEY_DOWN, " Filter: %s")
    s.press(KEY_SELECT, KEY_DOWN, KEY_LAST)         # and of the one in there
    s.at(2, " Back from filter")
    s.press(KEY_FIRST)
    s.at(2, " Sharp")
    s.press(KEY_SELECT, KEY_MENUUP, KEY_MENUUP, KEY_MENUUP)
    return s


def first_hidden():
    """The first line is hidden, then it is visible, and so is a later one."""
    s = Session(DRIVES)
    s.press(KEY_LAST, KEY_FIRST)
    s.at(0, " Drives: %s")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " A is an image")
    s.press(KEY_SELECT, KEY_LAST)
    s.at(1, " Back from drives")
    s.press(KEY_FIRST)
    s.at(1, " One drive")
    s.press(KEY_MENUUP, KEY_LAST, KEY_FIRST)
    s.at(0, " A: %s")
    s.go(KEY_UP, " Display: %s")
    s.press(KEY_SELECT, KEY_LAST, KEY_FIRST)
    s.at(2, " 50 Hz")
    s.press(KEY_MENUUP)
    s.go(KEY_UP, " Turbo")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " Display: %s")
    s.press(KEY_SELECT, KEY_LAST, KEY_FIRST)
    s.at(2, " 60 Hz")
    s.press(KEY_CLOSE)
    return s


def large():
    """512 lines, with mothers in the lines 255, 256, 400 and 510."""
    s = Session(LARGE)
    s.press(KEY_UP, KEY_UP)
    s.at(0, " Switch 510")
    s.press(KEY_SELECT, KEY_UP)                     # hides a line
    s.at(0, " First or third")
    s.press(KEY_DOWN, KEY_SELECT, KEY_UP)           # and shows it again
    s.at(0, " While 510 is on")
    s.press(KEY_FIRST)
    s.go(KEY_DOWN, " Page 5: %s")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " Switch 255")
    s.press(KEY_SELECT, KEY_DOWN, KEY_SELECT, KEY_LAST, KEY_SELECT)
    s.go(KEY_DOWN, " While 256 is on")
    s.press(KEY_SELECT, KEY_UP)
    s.at(0, " While 255 is on")
    s.go(KEY_UP, " Page 8: %s")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " Second of three")
    s.press(KEY_SELECT, KEY_MENUUP)
    s.go(KEY_DOWN, " While 510 is on")              # goes over the hidden line
    s.press(KEY_CLOSE)
    return s


def forbidden():
    """The core deselects an item of a group, although it is not selected. This
    is a mistake, so it stops the core. No script can follow after this one."""
    s = Session(DRIVES, core={(11, 0): (" Two drives", 0)})
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " A is an image")
    try:
        s.press(KEY_SELECT)
    except Stopped:
        return s
    raise AssertionError("this has to be an error")


SCRIPTS = [sample, corners, first_last, drives, turbo, first_hidden, core, mother, background, already, large,
           forbidden]


def test():
    sessions = [script() for script in SCRIPTS]
    lines = []
    for i, s in enumerate(sessions):
        lines += items("ITEMS_%d" % i, s.menu.texts)
        lines += words("GROUPS_%d" % i, s.menu.groups)
        lines += words("STATE_%d" % i, s.menu.selected)
        lines += words("DEPS_%d" % i, s.menu.depends)
        lines += words("CORE_%d" % i, *([word, item, *action] for (word, item), action in s.core.items()), [0])
    lines += table("SCRIPTS", [
        ([s.menu.start, len(s.menu.groups)] + ["%s_%d" % (name, i) for name in
         ("ITEMS", "GROUPS", "STATE", "DEPS", "CORE")] + [len(s.keys)], s.keys)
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
