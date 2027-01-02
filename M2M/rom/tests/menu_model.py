#!/usr/bin/env python3
"""A model of the options menu (../menu.asm, ../menu_struct.asm, ../optm_deps.asm).

The tests of the menu engine compute their expected output with this model. It
follows the rules that the comments of these files describe, but it is written
independently of their code. It also holds the menus that the tests use, and
helpers that write them as assembly.

done by sy2002 in 2026 and licensed under GPL v3
"""

# The group word of a menu line as the firmware sees it
SINGLE = 0x8000         # a switch: on or off
SUBMENU = 0x4000
HEADLINE = 0x1000
OPEN = 0xC000           # opens a submenu: OPTM_G_SUBMENU
CLOSE = 0xC0FF          # closes it: OPTM_G_SUBMENU + OPTM_G_CLOSE
QUIT = 0x00FF           # closes the menu

KEY_UP, KEY_DOWN, KEY_SELECT, KEY_CLOSE, KEY_SELALT, KEY_MENUUP, KEY_FIRST, KEY_LAST = 1, 2, 3, 4, 5, 6, 7, 8
REDRAW = 0x8000         # added to a key: the menu is drawn anew in the background
CORE = 0x4000           # no key: the core sets a line in the background


DEPENDENT = 0x1000      # in the word of config.vhd that holds the dependency


def dep(mother, *items):
    """The dependency of a line like OPTM_DEP and OPTM_DEP2 in config.vhd: it is
    visible while one of these items of the group "mother" is selected."""
    return DEPENDENT | sum(1 << item for item in items) << 8 | mother


class Menu:
    """lines is a list of (text, group word, 1 = selected, dependency). The last
    two can be left out."""

    def __init__(self, lines, start=0):
        lines = [tuple(line) + (0, 0)[len(line) - 2:] for line in lines]
        self.texts, self.groups, self.selected, self.depends = map(list, zip(*lines))
        self.start = start

    def find(self, text):
        assert self.texts.count(text) == 1, text
        return self.texts.index(text)


def is_open(word):
    return word & SUBMENU and not word & 0xFF


def is_close(word):
    return word & SUBMENU and word & 0xFF


def number_of_submenus(groups):
    return sum(1 for word in groups if is_open(word))


def members(groups, group):
    return [i for i, word in enumerate(groups) if word & 0xFF == group]


def state(groups, selected, group):
    """The number of the selected item of a group, None if there is none. Of a
    switch: 1 = on, 0 = off."""
    lines = members(groups, group)
    if groups[lines[0]] & SINGLE:
        return selected[lines[0]]
    return next((k for k, i in enumerate(lines) if selected[i]), None)


def not_hidden(groups, selected, depends):
    """For each line: True if no dependency hides it."""
    result = []
    for word in depends:
        item = state(groups, selected, word & 0xFF) if word else None
        result.append(not word or item is not None and bool(word >> 8 & 0xF & 1 << item))
    return result


def build(groups, level, shown=None):
    """What OPTM_STRUCT_BUILD returns: a dictionary, or the index of the line
    with the broken bracket. shown is the result of not_hidden()."""
    submenu, last_open, stack = 0, 0, []
    result = {"words": [], "visible": 0, "parent": 0, "opener": 0}
    count = 0
    for i, word in enumerate(groups):
        if is_open(word):
            stack.append(submenu)
            count += 1
            last_open = i
            if count == level:
                result["parent"], result["opener"] = submenu, i
            region, visible, submenu = count, level == submenu, count
        else:
            region, visible = submenu, level == submenu
            if is_close(word):
                if not stack:
                    return i
                submenu = stack.pop()
            elif shown and not shown[i]:
                visible = False
        result["words"].append(region | (0x8000 if visible else 0))
        result["visible"] += visible
    return last_open if stack else result


def validate(groups, start):
    """What OPTM_STRUCT_VAL returns: ("OK", submenus, height of the largest
    view) or ("ERR", class, line). The first problem in the order of the lines
    counts, an open bracket at the end comes last."""
    depth, last_open = 0, 0
    for i, word in enumerate(groups):
        if is_close(word):
            if not depth:
                return "ERR", 0, i
            if i == start:
                return "ERR", 2, i
            depth -= 1
            continue
        if i == start and depth:
            return "ERR", 2, i
        if is_open(word):
            depth += 1
            last_open = i
    if depth:
        return "ERR", 1, last_open
    submenus = number_of_submenus(groups)
    return "OK", submenus, max(build(groups, level)["visible"] for level in range(submenus + 1))


def summary(groups, selected, opener, shown=None):
    """What OPTM_SUMM_SCAN returns: ("FOUND", line) or ("ERR", class). A hidden
    line only counts if there is no other one."""
    depth, hidden = 0, None
    for i in range(opener + 1, len(groups)):
        word = groups[i]
        if is_open(word):
            depth += 1
        elif is_close(word):
            if not depth:
                return ("ERR", 1) if hidden is None else ("FOUND", hidden)
            depth -= 1
        elif not depth and 1 <= word <= 254 and selected[i]:
            if not shown or shown[i]:
                return "FOUND", i
            hidden = i if hidden is None else hidden
    return "ERR", 0


def validate_dependencies(groups, depends, special):
    """What OPTM_DEPS_VAL returns: ("OK",) or ("ERR", class, line)."""
    for i, word in enumerate(depends):
        if not word & DEPENDENT:
            continue
        if groups[i] & SUBMENU or groups[i] & 0xFF == QUIT or special[i]:
            return "ERR", 4, i
        mother, items = word & 0xFF, word >> 8 & 0xF
        if mother in (0, 0xFF):
            return "ERR", 0, i
        if mother == groups[i] & 0xFF:
            return "ERR", 3, i
        lines = members(groups, mother)
        if not lines:
            return "ERR", 0, i
        switch = any(groups[j] & SINGLE for j in lines)
        if not items or items >> (2 if switch else len(lines)):
            return "ERR", 1, i
    for i, word in enumerate(groups):
        group = word & 0xFF
        if word & SUBMENU or group in (0, QUIT):
            continue
        first = members(groups, group)[0]
        if (depends[i] ^ depends[first]) & (DEPENDENT | 0xFF):
            return "ERR", 2, i
    return ("OK",)


def always_hidden(groups, depends):
    """What OPTM_DEPS_MINHID returns: for each mother the number of lines that
    are hidden in the state that hides the fewest, and the sum of them."""
    result = 0
    for mother in {word & 0xFF for word in depends if word & DEPENDENT}:
        lines = members(groups, mother)
        states = 2 if any(groups[j] & SINGLE for j in lines) else min(len(lines), 4)
        result += min(sum(1 for word in depends if word & DEPENDENT and word & 0xFF == mother
                          and not word >> 8 & 1 << k) for k in range(states))
    return result


class Stopped(Exception):
    """A fatal error has stopped the core."""


class Session:
    """Plays keys on a menu and writes down what menu_nav_test.asm prints:

    K L=<level> C=<cursor> P=<parent> O=<opener> M=<rows with a mark>
      H=<highlighted row> T=<rows with a title>    the menu waits for a key
    W I=<line> Y=<row>                             a line with %s is drawn
    S G=<group word> I=<item> K=<key>              the selection callback runs
    F I=<line> O=<old line>                        the core selects a line itself,
                                                   FFFF: no other line changes
    A H=<highlighted rows>                         after OPTM_SELECT for all lines
    R C=<cursor>                                   the menu is closed

    core says what the core does in the selection callback, for example
    {(3, 1): (" Off", 1)}: when item 1 of group 3 is selected, it calls OPTM_SET
    to select the line " Off". background() does the same while the menu waits
    for a key.
    """

    def __init__(self, menu, core={}):
        self.menu = menu
        self.core = {(word, item): (menu.find(text), value) for (word, item), (text, value) in core.items()}
        self.groups = menu.groups
        self.selected = list(menu.selected)
        self.level = 0
        self.cursor = menu.start
        self.keys = []
        self.trace = []
        self.waiting = False
        self.show()
        self.skip_hidden()

    def structure(self):
        shown = not_hidden(self.groups, self.selected, self.menu.depends)
        return build(self.groups, self.level, shown)

    def rows(self):
        """The visible lines and their rows in the window: {line: row}. The frame
        is row 0."""
        lines = [i for i, word in enumerate(self.structure()["words"]) if word & 0x8000]
        return {line: row for row, line in enumerate(lines, 1)}

    def wait(self):
        """The menu waits for a key."""
        now, rows = self.structure(), self.rows()
        self.trace.append("K L=%04X C=%04X P=%04X O=%04X M=%s H=%s T=%s" % (
            (self.level, self.cursor, now["parent"], now["opener"]) + tuple(
                "".join(" %04X" % rows[i] for i in rows if shown(i)) for shown in (
                    lambda i: self.selected[i], lambda i: i == self.cursor, lambda i: self.groups[i] & HEADLINE))))
        self.waiting = True

    def skip_hidden(self):
        """The menu does not start on a line that is hidden."""
        if not self.structure()["words"][self.cursor] & 0x8000:
            self.move(1)

    def show(self):
        for line, row in self.rows().items():
            if "%s" in self.menu.texts[line]:
                self.trace.append("W I=%04X Y=%04X" % (line, row))

    def selectable(self, i):
        return self.groups[i] & (SUBMENU | 0xFF)

    def move(self, step):
        words = self.structure()["words"]
        while True:
            self.cursor = (self.cursor + step) % len(self.groups)
            if words[self.cursor] & 0x8000 and self.selectable(self.cursor):
                return

    def jump(self, lines):
        """To the first of these lines that is visible and can be selected."""
        words = self.structure()["words"]
        self.cursor = next(i for i in lines if words[i] & 0x8000 and self.selectable(i))

    def leave(self):
        now = self.structure()
        self.level, self.cursor = now["parent"], now["opener"]
        self.show()

    def enter(self):
        self.level = self.structure()["words"][self.cursor] & 0x7FFF
        self.move(1)
        self.show()

    def select(self, key):
        """Return True if this closes the menu."""
        line, word = self.cursor, self.groups[self.cursor]
        if is_open(word):
            self.enter()
            return False
        if is_close(word):
            self.leave()
            return False
        group = [i for i, other in enumerate(self.groups) if other == word]
        if word & SINGLE:
            self.selected[line] ^= 1
            item = self.selected[line]
        elif self.selected[line]:
            return False
        else:
            for i in group:
                self.selected[i] = int(i == line)
            item = group.index(line)
        self.trace.append("S G=%04X I=%04X K=%04X" % (word, item, key))
        changed = self.is_mother(word)
        if (word, item) in self.core:
            changed |= self.force(*self.core[word, item])
        if word == QUIT:
            return True
        if changed:
            self.show()
            self.skip_hidden()
        return False

    def is_mother(self, word):
        return any(other & 0xFF == word & 0xFF for other in self.menu.depends if other)

    def force(self, line, value):
        """The core calls OPTM_SET. Return True if this changes a mother."""
        if self.groups[line] & SINGLE:
            old, self.selected[line] = self.selected[line], value
            self.trace.append("F I=%04X O=FFFF" % line)
            return old != value and self.is_mother(self.groups[line])
        if not value:
            self.trace += ["menu.asm: OPTM_SET", "Unsetting (R9=0) is illegal for menu",
                           "groups. One item always needs to be 1.", "0000"]
            raise Stopped
        group = members(self.groups, self.groups[line] & 0xFF)
        old = next(i for i in group if self.selected[i])
        self.selected[old], self.selected[line] = 0, 1
        self.trace.append("F I=%04X O=%04X" % (line, 0xFFFF if old == line else old))
        return old != line and self.is_mother(self.groups[line])

    def background(self, text, value):
        """The core calls OPTM_SET while the menu waits for a key."""
        if not self.waiting:
            self.wait()
        line = self.menu.find(text)
        self.keys.append(CORE | value << 8 | line)
        if self.force(line, value):
            self.show()
            self.skip_hidden()
            self.waiting = False

    def press(self, *keys):
        """Play some keys. If one closes the menu, the program opens it again
        at the same place for the next one."""
        for key in keys:
            if self.trace[-1:] and self.trace[-1].startswith("R"):
                self.show()
                self.skip_hidden()
            if not self.waiting:
                self.wait()
            self.waiting = False
            self.keys.append(key)
            if key & REDRAW:
                self.trace.append("A H=" + "".join(" %04X" % row for row in self.rows().values()))
                self.show()
                key &= ~REDRAW
            closed = False
            if key == KEY_UP:
                self.move(-1)
            elif key == KEY_DOWN:
                self.move(1)
            elif key == KEY_FIRST:
                self.jump(range(len(self.groups)))
            elif key == KEY_LAST:
                self.jump(reversed(range(len(self.groups))))
            elif key == KEY_CLOSE or key == KEY_MENUUP and self.level == 0:
                closed = True
            elif key == KEY_MENUUP:
                self.leave()
            else:
                closed = self.select(key)
            if closed:
                self.trace.append("R C=%04X" % self.cursor)

    def go(self, key, text):
        """Press the key until the cursor is on the line with this text."""
        target = self.menu.find(text)
        for _ in self.groups:
            if self.cursor == target:
                return
            self.press(key)
        raise AssertionError("the key %d does not lead to %r" % (key, text))

    def at(self, level, text):
        """Make sure that a script does what its author has in mind."""
        place = self.level, self.menu.texts[self.cursor]
        assert place == (level, text), "%r instead of %r" % (place, (level, text))


# ---------------------------------------------------------------------------
# Menus
# ---------------------------------------------------------------------------

# A small menu with everything that real cores use
SAMPLE = Menu([
    (" Demo", HEADLINE),
    ("", 0),
    (" Drive 8: %s", SINGLE | 1),
    (" Module: %s", SINGLE | 2),
    ("", 0),
    (" Display: %s", OPEN),                 # submenu 1
    (" Display", HEADLINE),
    ("", 0),
    (" 16:9", 3),
    (" 4:3", 3, 1),
    ("", 0),
    (" Filter: %s", OPEN),                  # submenu 2 inside of submenu 1
    (" Filter", HEADLINE),
    (" Sharp", 4),
    (" CRT", 4, 1),
    (" Back from filter", CLOSE),
    (" Flicker-free", SINGLE | 5, 1),
    (" Back from display", CLOSE),
    (" Volume: %s", OPEN),                  # submenu 3
    (" 0%", 6),
    (" 50%", 6),
    (" 100%", 6, 1),
    (" Back from volume", CLOSE),
    (" Advanced", OPEN),                    # submenu 4 without a radio group
    (" Invert", SINGLE | 7),
    (" Scaling: %s", OPEN),                 # submenu 5 inside of submenu 4
    (" Small", 8, 1),
    (" Large", 8),
    (" Back from scaling", CLOSE),
    (" Back from advanced", CLOSE),
    ("", 0),
    (" Joysticks: %s", OPEN),               # submenu 6 behind the volume
    (" Normal", 9, 1),
    (" Swapped", 9),
    (" Back from joysticks", CLOSE),
    (" Close Menu", QUIT),
], start=2)

# A submenu that begins with another one, and an empty submenu
CORNERS = Menu([
    (" 50%", 1, 1),
    (" A: %s", OPEN),
    (" B: %s", OPEN),
    (" x", 2, 1),
    (" Back from B", CLOSE),
    (" Back from A", CLOSE),
    (" Empty", OPEN),
    (" Back from empty", CLOSE),
    (" Close Menu", QUIT),
])

# Lines that depend on other lines. Each drive has one line for a disk image and
# one for a real drive. Drive B has a mother, and the mother has a mother, too:
# the number of drives decides which modes of drive B are visible.
DRIVES = Menu([
    (" Demo", HEADLINE),
    (" A: %s", SINGLE | 1, 0, dep(11, 0)),
    (" A: Real drive", 0, 0, dep(11, 1)),
    (" B: %s", SINGLE | 2, 0, dep(12, 0)),
    (" B: Real drive", 0, 0, dep(12, 1)),
    (" Drives: %s", OPEN),                  # submenu 1
    (" One drive", 10, 1),
    (" Two drives", 10),
    ("", 0),
    (" A is an image", 11),
    (" A is real", 11, 1),
    ("", 0),
    (" B is an image", 12, 0, dep(10, 1)),
    (" B is real", 12, 0, dep(10, 1)),
    (" B is off", 12, 1, dep(10, 0)),
    (" Use an image in B", SINGLE | 15),
    (" Back from drives", CLOSE),
    (" Turbo", SINGLE | 13),
    (" Turbo speed", HEADLINE, 0, dep(13, 1)),
    (" 2x", 14, 1, dep(13, 1)),
    (" 4x", 14, 0, dep(13, 1)),
    (" Display: %s", OPEN),                 # submenu 2
    (" 50 Hz", 16, 1, dep(13, 0)),
    (" 60 Hz", 17, 1, dep(13, 1)),
    (" 72 Hz", 17, 0, dep(13, 1)),
    (" Back from display", CLOSE),
    (" Close Menu", QUIT),
], start=1)


def large_menu():
    """A menu of 512 lines, which is the maximum: ten submenus with 45 items each
    and 42 lines in the main menu. Some lines have mothers around line 256 and
    far behind it."""
    lines = []
    for page in range(10):
        lines += [(" Page %d: %%s" % page, OPEN)]
        lines += [(" Item %d.%d" % (page, i), page + 1, int(i == 7)) for i in range(45)]
        lines += [(" Back from page %d" % page, CLOSE)]
    lines += [(" Line %d" % (len(lines) + i), 0) for i in range(41)] + [(" Close Menu", QUIT)]
    lines[255] = " Switch 255", SINGLE | 101
    lines[256] = " Switch 256", SINGLE | 102
    lines[300] = " On page 6", SINGLE | 103, 0, dep(101, 0)
    lines[400] = " First of three", 104, 1
    lines[401] = " Second of three", 104
    lines[402] = " Third of three", 104
    lines[480] = " While 255 is on", SINGLE | 105, 0, dep(101, 1)
    lines[481] = " While 256 is on", SINGLE | 106, 0, dep(102, 1)
    lines[482] = " First or third", SINGLE | 107, 0, dep(104, 0, 2)
    lines[483] = " While 510 is on", SINGLE | 108, 1, dep(109, 1)
    lines[510] = " Switch 510", SINGLE | 109, 1
    return Menu(lines)


LARGE = large_menu()


# ---------------------------------------------------------------------------
# Assembly
# ---------------------------------------------------------------------------


def words(label, *arrays):
    """The arrays, one after the other, behind one label."""
    out = [label]
    for array in arrays:
        for i in range(0, len(array), 8):
            out.append("                .DW     " + ", ".join(
                w if isinstance(w, str) else "0x%04X" % w for w in array[i:i + 8]))
    return out


def table(name, records):
    """A table of pointers to records. A record is a list of arrays."""
    out = words(name, ["%s_%d" % (name, i) for i in range(len(records))], [0])
    for i, record in enumerate(records):
        out += words("%s_%d" % (name, i), *record)
    return out


def items(label, texts):
    """The text of a menu like OPTM_ITEMS in config.vhd. The end of a line is a
    backslash and an n. The assembler would turn them into CR and LF inside of
    a string, so they are written as numbers."""
    out = [label]
    for text in texts:
        if text:
            out.append('                .ASCII_P "%s"' % text)
        out.append("                .DW     0x005C, 0x006E")
    return out + ["                .DW     0"]


def source(lines):
    return "\n".join(lines) + "\n"
