#!/usr/bin/env python3
"""A model of the options menu (../menu.asm and ../menu_struct.asm).

The tests of the menu engine compute their expected output with this model. It
follows the rules that menu.asm and menu_struct.asm describe, but it is written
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

KEY_UP, KEY_DOWN, KEY_SELECT, KEY_CLOSE, KEY_SELALT, KEY_MENUUP = 1, 2, 3, 4, 5, 6
REDRAW = 0x8000         # added to a key: the menu is drawn anew in the background


class Menu:
    """lines is a list of (text, group word) or (text, group word, 1 = selected)."""

    def __init__(self, lines, start=0):
        self.texts = [line[0] for line in lines]
        self.groups = [line[1] for line in lines]
        self.selected = [line[2] if len(line) > 2 else 0 for line in lines]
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


def build(groups, level):
    """What OPTM_STRUCT_BUILD returns: a dictionary, or the index of the line
    with the broken bracket."""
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
            region, shown, submenu = count, level == submenu, count
        else:
            region, shown = submenu, level == submenu
            if is_close(word):
                if not stack:
                    return i
                submenu = stack.pop()
        result["words"].append(region | (0x8000 if shown else 0))
        result["visible"] += shown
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


def summary(groups, selected, opener):
    """What OPTM_SUMM_SCAN returns: ("FOUND", line) or ("ERR", class)."""
    depth = 0
    for i in range(opener + 1, len(groups)):
        word = groups[i]
        if is_open(word):
            depth += 1
        elif is_close(word):
            if not depth:
                return "ERR", 1
            depth -= 1
        elif not depth and 1 <= word <= 254 and selected[i]:
            return "FOUND", i
    return "ERR", 0


class Session:
    """Plays keys on a menu and writes down what menu_nav_test.asm prints:

    K L=<level> C=<cursor> P=<parent> O=<opener>   the menu waits for a key
    W I=<line>                                     a line with %s is drawn
    S G=<group word> I=<item> K=<key>              the selection callback runs
    R C=<cursor>                                   the menu is closed
    """

    def __init__(self, menu):
        self.menu = menu
        self.groups = menu.groups
        self.selected = list(menu.selected)
        self.level = 0
        self.cursor = menu.start
        self.keys = []
        self.trace = []
        self.show()

    def structure(self):
        return build(self.groups, self.level)

    def show(self):
        words = self.structure()["words"]
        for i, text in enumerate(self.menu.texts):
            if "%s" in text and words[i] & 0x8000:
                self.trace.append("W I=%04X" % i)

    def selectable(self, i):
        return self.groups[i] & (SUBMENU | 0xFF)

    def move(self, step):
        words = self.structure()["words"]
        while True:
            self.cursor = (self.cursor + step) % len(self.groups)
            if words[self.cursor] & 0x8000 and self.selectable(self.cursor):
                return

    def leave(self):
        now = self.structure()
        self.level, self.cursor = now["parent"], now["opener"]
        self.show()

    def enter(self):
        self.level = self.structure()["words"][self.cursor] & 0x7FFF
        self.cursor += 1
        while not self.selectable(self.cursor):
            self.cursor += 1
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
        members = [i for i, other in enumerate(self.groups) if other == word]
        if word & SINGLE:
            self.selected[line] ^= 1
            item = self.selected[line]
        elif self.selected[line]:
            return False
        else:
            for i in members:
                self.selected[i] = int(i == line)
            item = members.index(line)
        self.trace.append("S G=%04X I=%04X K=%04X" % (word, item, key))
        return word == QUIT

    def press(self, *keys):
        """Play some keys. If one closes the menu, the program opens it again
        at the same place for the next one."""
        for key in keys:
            if self.trace[-1:] and self.trace[-1].startswith("R"):
                self.show()
            now = self.structure()
            self.trace.append("K L=%04X C=%04X P=%04X O=%04X"
                              % (self.level, self.cursor, now["parent"], now["opener"]))
            self.keys.append(key)
            if key & REDRAW:
                self.show()
                key &= ~REDRAW
            closed = False
            if key == KEY_UP:
                self.move(-1)
            elif key == KEY_DOWN:
                self.move(1)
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
