#!/usr/bin/env python3
"""Test of the options menu as a user sees it (../options.asm with ../menu.asm).

help_menu_test.asm opens the menu, presses the keys of a script and prints the
window each time the menu waits for a key. This script holds the menu and the
keys. menu_model.py plays them as well, and render() draws what the user has to
see: the visible lines with their marks and colors, the separator lines and the
selected item in the headline of a submenu.

It also checks the size of the window: the start has to end with a message if
the window is larger than the screen.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re

from menu_model import (CLOSE, HEADLINE, KEY_CLOSE, KEY_DOWN, KEY_MENUUP, KEY_SELECT, KEY_UP, Menu, OPEN, QUIT, SINGLE,
                        Session, dep, items, not_hidden, source, summary, table, words)
from testbed import HERE, compare, report, routine, run, sysdef, variables

FORMAT = 0x2DEF             # config.vhd knows dependent lines
OLD = 0xEEEE                # it does not
SCREEN = 40, 25             # TB_WIDTH and TB_HEIGHT
WINDOW = 24, 12             # including the frame
FRAME = 2
MOUNT = 0x2000              # no key: the mount status of the drive changes
KEYS = {KEY_UP: "M2M$KEY_UP", KEY_DOWN: "M2M$KEY_DOWN", KEY_SELECT: "M2M$KEY_RETURN", KEY_CLOSE: "M2M$KEY_HELP",
        KEY_MENUUP: "M2M$KEY_RUNSTOP"}

LINES = [
    (" Demo", HEADLINE),
    (" Audio: %s", OPEN),                   # submenu 1
    (" Mono", 1),
    (" Stereo", 1, 1),
    (" Filter: %s", OPEN),                  # submenu 2 inside of submenu 1
    (" Soft", 2, 1),
    (" Hard", 2),
    (" Back from filter", CLOSE),
    (" Back from audio", CLOSE),
    ("", 0),                                # a separator line
    (" Drive", SINGLE | 3),                 # a line that mounts a drive
    (" Read only", SINGLE | 4, 0, dep(3, 1)),
    (" Video: %s", OPEN),                   # submenu 3 behind the other two
    (" PAL", 5, 1),
    (" Back from video", CLOSE),
    (" Close Menu", QUIT),
]
DRIVE = 10
MENU = Menu(LINES, start=1)
ALL_VISIBLE = Menu([line[:3] for line in LINES], start=1)


class Window(Session):
    """A session that writes down the window instead of numbers."""

    def show(self):
        pass

    def wait(self):
        width, height = WINDOW[0] - FRAME, WINDOW[1] - FRAME
        shown = not_hidden(self.groups, self.selected, self.menu.depends)
        lines = []
        for i in self.rows():
            text = self.menu.texts[i]
            if "%s" in text:
                item = summary(self.groups, self.selected, i, shown)[1]
                text = text.replace("%s", self.menu.texts[item].strip())
            if self.selected[i]:
                text = ("=" if self.groups[i] & SINGLE else "*") + text[1:]
            color = ">" if i == self.cursor else "#" if self.groups[i] & HEADLINE else " "
            lines.append((color, text or "-" * width))
        if self.level and len(lines) < height - 1:  # a line below a short submenu
            lines.append((" ", "-" * width))
        lines += [(" ", "")] * (height - len(lines))
        self.trace += ["|%s%s|" % (color, text.ljust(width)) for color, text in lines]
        self.trace.append("= REGISTER %04X" % sum(on << i for i, on in enumerate(self.selected)))

    def press(self, *keys):
        for key in keys:
            super().press(key)
            if not self.trace[-1].startswith("R"):
                continue
            self.trace[-1:] = ["= CLOSED 0000", "R"]
            if self.groups[self.cursor] == QUIT:    # the next time it opens at the top
                self.selected[self.cursor] = 0
                self.cursor = self.menu.start

    def mount(self, on):
        """The mount status of the drive changes, for example after a reset."""
        self.background(self.menu.texts[DRIVE], on)
        self.keys[-1] = MOUNT | on << 8


def script(menu):
    s = Window(menu)
    s.press(KEY_SELECT)                             # the submenus and their items
    s.at(1, " Mono")
    s.press(KEY_SELECT, KEY_DOWN, KEY_DOWN)
    s.at(1, " Filter: %s")
    s.background(" Stereo", 1)                      # the mark goes to another line
    s.press(KEY_SELECT, KEY_DOWN, KEY_SELECT, KEY_CLOSE, KEY_UP, KEY_MENUUP, KEY_MENUUP)
    s.go(KEY_DOWN, " Drive")
    s.press(KEY_SELECT, KEY_DOWN)                   # mount the drive: a new line
    if menu is MENU:
        s.at(0, " Read only")
    s.go(KEY_DOWN, " Read only")
    s.press(KEY_SELECT)
    s.go(KEY_DOWN, " Close Menu")
    s.mount(0)                                      # a reset unmounts the drive
    s.press(KEY_UP)
    s.at(0, " Video: %s")
    s.press(KEY_SELECT, KEY_MENUUP)
    s.background(" Drive", 1)                       # the core selects lines itself
    s.press(KEY_UP)
    s.at(0, " Read only")
    s.background(" Drive", 0)
    s.background(" Drive", 0)
    s.go(KEY_DOWN, " Close Menu")
    s.press(KEY_SELECT)
    s.at(0, " Audio: %s")
    s.press(KEY_CLOSE)
    return s


def tables(label, menu):
    """The tables of config.vhd that the menu needs: the source, and a list of
    (selector, address, size) for TB_WINDOW."""
    n = len(menu.groups)
    nothing = [0] * n
    start = [int(i == menu.start) for i in range(n)]
    lines = [int(not text) for text in menu.texts]
    drives = [int(i == DRIVE) for i in range(n)]
    out, index = [], []
    for name, data in (
            ("GROUPS", menu.groups), ("STDSEL", menu.selected), ("LINES", lines), ("START", start), ("ICOUNT", [n]),
            ("MOUNT", drives), ("HELP", nothing), ("CRTROM", nothing), ("DEPS", menu.depends)):
        out += words("%s_%s" % (label, name), data)
        index += ["M2M$CFG_OPTM_" + name, "%s_%s" % (label, name), len(data)]
    out += words(label + "_GENERAL", [0] * 32) + items(label + "_ITEMS", menu.texts)
    size = sum(len(text) + 2 for text in menu.texts) + 1
    index += ["M2M$CFG_GENERAL", label + "_GENERAL", 32, "M2M$CFG_OPTM_ITEMS", label + "_ITEMS", size, 0]
    return out + words(label, index)


def shell_code():
    """options.asm, screen.asm and what they need of the rest, changed as the
    head of help_menu_test.asm says."""
    def read(name):
        with open(os.path.join(HERE, "..", name)) as f:
            return f.read()

    def replace(old, new, code, times):
        code, n = re.subn(old, new, code, flags=re.M)
        assert n == times, "%s: %d instead of %d times" % (old, n, times)
        return code

    screen = replace(r"M2M\$RAMROM_DATA", "TB_CHARS", read("screen.asm"), 4)
    screen = replace(r"^(\s+MOVE\s+)M2M\$SA_COL_STD, @R1\+\+.*\n",
                     r"\1R1, R7\n                ADD     TB_COLORS, R7\n                SUB     TB_CHARS, R7\n"
                     r"\1M2M$SA_COL_STD, @R7\n                ADD     1, R1\n", screen, 2)
    options = replace(r"ADD     M2M\$RAMROM_DATA, R10", "ADD     TB_COLORS, R10", read("options.asm"), 1)
    options = replace(r"(^ROSM_NO_SETTING (?:.*\n)*?\s+MOVE\s+R3, @R2\n)", r"\1                RSUB    TB_WINDOW, 1\n", options, 1)
    drives = replace(r"^(VD_CAD_READ|VD_DRV_READ) ", r"TB_\1 ", read("vdrives.asm"), 2)
    drives = drives.replace(routine("vdrives.asm", "VD_NEXT_DISK"), "")     # needs the file browser
    tools = "".join(routine("tools.asm", name) for name in (
        "M2M$RPL_S", "M2M$GET_SETTING", "_M2M$GOSSTTNG", "M2M$SET_SETTING", "M2M$FORCE_MENU", "SAVE_DEVSEL"))
    tools = replace(r"(RESTORE_DEVSEL(?:.*\n)*?\s+MOVE\s+@R1, @R0\n)", r"\1                RSUB    TB_WINDOW, 1\n", tools, 1)
    code = options + screen + drives + tools
    return re.sub(r"(MOVE\s+M2M\$CFG_\w+, @R\d.*\n)", r"\1                RSUB    TB_WINDOW, 1\n", code)


def test():
    sessions = [("with dependent lines", FORMAT, script(MENU)),
                ("a config.vhd without dependent lines", OLD, script(ALL_VISIBLE))]
    # The largest window, and windows that do not fit. The code is the largest
    # valid value for OPTM_DX or OPTM_DY.
    sizes = [((SCREEN[0], SCREEN[1]), "= START OK"),
             ((SCREEN[0] + 1, SCREEN[1]), "= FATAL OPTM_F_WINX %04X" % (SCREEN[0] - FRAME)),
             ((SCREEN[0], SCREEN[1] + 1), "= FATAL OPTM_F_WINY %04X" % (SCREEN[1] - FRAME)),
             ((255, 255), "= FATAL OPTM_F_WINX %04X" % (SCREEN[0] - FRAME))]

    code = shell_code()
    messages = []
    for name in ("strings.asm", "menu.asm"):
        with open(os.path.join(HERE, "..", name)) as f:
            messages += re.findall(r"^((?:ERR_|OPTM_F_)\w+)\s+\.ASCII", f.read(), re.M)
    generated = words("NAMES", *([name, "NAME_" + name] for name in messages), [0])
    generated += ['NAME_%s .ASCII_W "%s"' % (name, name) for name in messages]
    generated += tables("TABLES_0", MENU) + tables("TABLES_1", ALL_VISIBLE)
    generated += table("CASES", [
        ([WINDOW[0], WINDOW[1], kind, "TABLES_%d" % i, len(s.keys)], [KEYS.get(key, key) for key in s.keys])
        for i, (_, kind, s) in enumerate(sessions)] + [
        ([size[0], size[1], FORMAT, "TABLES_0", 0],) for size, _ in sizes])

    got = run("help_menu_test", files={
        "help_menu_code.asm": code, "help_menu_cases.asm": source(generated),
        "help_menu_sysdef.asm": sysdef(), "help_menu_vars.asm": variables()})
    got = [line for line in got if line[:1] in "|=" and line]       # without the log

    results = []
    for name, _, s in sessions:
        wanted = ["= START OK"] + [line for line in s.trace if line[:1] in "|="]
        results.append(compare("%s: %d keys" % (name, len(s.keys)), wanted, got[:len(wanted)]))
        got = got[len(wanted):]
    return results + [compare("windows that fit and that do not", [line for _, line in sizes], got)]


if __name__ == "__main__":
    report(test)
