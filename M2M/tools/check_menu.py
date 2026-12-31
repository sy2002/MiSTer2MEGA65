#!/usr/bin/env python3
"""Find mistakes in the menu of a core before a build, and print its sizes.

    python3 M2M/tools/check_menu.py [--list] [--strict] [--root <folder>]

The menu consists of parts that have to fit together: the texts OPTM_ITEMS, the
meanings OPTM_GROUPS and several constants in config.vhd, the numbers of drives
and ROMs and the size of the screen in globals.vhd, the constants C_MENU_* in
mega65.vhd, and the memory of the menu in m2m-rom.asm. Vivado checks only the
number of the entries in OPTM_GROUPS. The Shell finds some of the other mistakes
when the core starts, some when the user opens the menu, and some never. This
script reads the sources and finds them in less than a second.

It prints the sizes that a porter needs: the size of the settings file, the
highest view of the menu, and the memory of the menu. --list prints all lines
with their numbers. --strict makes an error of each constant C_MENU_* whose
number nobody checks (see below), and of a menu with settings and without any such
constant: the suite menu-rules does this, because the test runner shows no notes.
--root checks the core in another folder.

"error" is a mistake and makes the script fail, "note" is worth a look. The last
line is "RESULT: PASS" or "RESULT: FAIL ...".

The constants C_MENU_* in CORE/vhdl/mega65.vhd

A constant C_MENU_<name> is the number of a menu line. A new line in the menu
moves all lines behind it, and then the constants are wrong. The script can only
notice this if it knows which line is meant. So write the text of the line behind
the constant, without the space at its beginning:

    constant C_MENU_HDMI_ZOOM : natural := 31;   -- menu: "HDMI: Zoom-in"

If several lines have the same text, write the label of the submenu or the
headline above the line in front of it:

    constant C_MENU_DF1_IMG   : natural := 24;   -- menu: "Drive 1" > "Disk Image"

A block of lines has the texts of its two ends, in the order of the numbers:

    subtype C_MENU_VOLUME is natural range 162 downto 142;   -- menu: "0%" .. "100%"

Other words can follow behind the last text. A note names the constants that have
no such comment, because nobody checks their numbers, and the ones whose text
fits to more than one line. Two lines with the same text below the same headline
cannot be told apart. The note says this, too.

done by sy2002 in 2026 and licensed under GPL v3
"""

import argparse
import collections
import os
import re
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))

BITS = 512              # of the menu: M2M$CFM_DATA, one for each line and each flag
WINDOW = 4096           # QNICE reads a text of config.vhd through a window of this size
SECOND = "the Shell replaces only the first %s and shows the other one as it is"
FRAME = 2               # characters that the frame of a window needs in each direction
MAX_TOPICS = 15         # help lines; the topic 0 is the welcome screen
RMB_PATH_SIZE = 256     # of remember.asm

# The bits of an entry in OPTM_GROUPS. They are the format between config.vhd and the Shell.
GROUP, STDSEL, LINE, START, HEADLINE = 0xFF, 0x100, 0x200, 0x400, 0x1000
SINGLESEL, ACTION = 0x8000, 1 << 30
CLOSE = 255
KINDS = {0: "choice", SINGLESEL: "switch", 0x8800: "drive", 0xA000: "help", 0xC000: "submenu", 0x18000: "ROM",
         SINGLESEL | ACTION: "action"}
KIND_BITS = 0x18000 | 0xC000 | 0xA000 | 0x8800 | ACTION

# The constants OPTM_G_* of the template. All others are the group numbers of the core.
FLAG_NAMES = ["OPTM_G_" + name for name in "TEXT CLOSE STDSEL LINE START HEADLINE SINGLESEL MOUNT_DRV HELP SUBMENU"
              " LOAD_ROM DEPENDENT ACTION".split()]

# A dependency: the group number of the mother and the items that make the line visible
Dependency = collections.namedtuple("Dependency", "mother items")


class SourceError(Exception):
    """The script cannot read the sources."""


# ---- VHDL: constants and their values ------------------------------------------------------------

TOKEN = re.compile(r"""\s*(?:
      (?P<string>"(?:[^"]|"")*")
    | (?P<char>'[^\n]'(?!\w))
    | (?P<bits>[xX]"[0-9A-Fa-f_]*")
    | (?P<based>\d+\#[0-9A-Fa-f_]+\#)
    | (?P<number>\d[\d_]*(?:\.\d+)?)
    | (?P<name>[A-Za-z]\w*(?:\.[A-Za-z]\w*)*)
    | (?P<sign>=>|\*\*|[-+*/&(),'])
)""", re.X)


def without_comments(text):
    """Two dashes in a string do not start a comment."""
    return re.sub(r"""("[^"\n]*")|('"')|--[^\n]*|/\*.*?\*/""", lambda m: m.group(1) or m.group(2) or "", text, flags=re.S)


class Vhdl:
    """The constants of VHDL files. It understands what the constants of a core consist
    of: numbers, texts, other constants, + - * / ** & and lists in parentheses."""

    def __init__(self, *files):
        self.sources, self.values, self.busy = {}, {}, set()
        for name, text in files:
            code = without_comments(text)
            for found in re.finditer(r"\bconstant\s+(\w+)\s*:[^;:]*:=((?:\"[^\"]*\"|';'|[^\";])*);", code, re.I):
                self.sources.setdefault(found.group(1).upper(), (name, found.group(2)))

    def __contains__(self, name):
        return name.upper() in self.sources

    def names(self, beginning):
        return [name for name in self.sources if name.startswith(beginning)]

    def get(self, name, default=None):
        """The value of a constant."""
        name = name.upper()
        if name not in self.sources:
            if default is None:
                raise SourceError("there is no constant %s" % name)
            return default
        if name not in self.values:
            if name in self.busy:
                raise SourceError("the constant %s needs its own value" % name)
            self.busy.add(name)
            try:
                self.values[name] = Expression(self, self.tokens(name)).complete()
            except SourceError as error:
                raise SourceError("%s, constant %s: %s" % (self.sources[name][0], name, error))
            self.busy.discard(name)
        return self.values[name]

    def tokens(self, name):
        """[(type, text), ...] of the value of a constant."""
        file, text = self.sources[name.upper()]
        tokens, position, text = [], 0, text.rstrip()
        while position < len(text):
            found = TOKEN.match(text, position)
            if not found:
                raise SourceError("cannot read %r" % text[position:position + 30].strip())
            tokens.append((found.lastgroup, found.group(found.lastgroup)))
            position = found.end()
        return tokens


class Expression:
    """Calculates the value of a list of tokens."""

    def __init__(self, constants, tokens):
        self.constants, self.tokens, self.position = constants, tokens, 0

    def next_is(self, *signs):
        return self.position < len(self.tokens) and self.tokens[self.position] in [("sign", sign) for sign in signs]

    def take(self, sign=None):
        if self.position >= len(self.tokens):
            raise SourceError("the value ends too early")
        token = self.tokens[self.position]
        if sign and token != ("sign", sign):
            raise SourceError("%r instead of %r" % (token[1], sign))
        self.position += 1
        return token

    def complete(self):
        value = self.sum()
        if self.position < len(self.tokens):
            raise SourceError("cannot read the value from %r on" % self.tokens[self.position][1])
        return value

    def sum(self):
        value = self.product()
        while self.next_is("+", "-", "&"):
            sign, right = self.take()[1], self.product()
            if sign == "&" and isinstance(value, str) and isinstance(right, str):
                value += right
            elif sign != "&" and isinstance(value, (int, float)) and isinstance(right, (int, float)):
                value = value + right if sign == "+" else value - right
            else:
                raise SourceError("%s does not fit between its two sides" % sign)
        return value

    def product(self):
        value = self.power()
        while self.next_is("*", "/"):
            sign, right = self.take()[1], self.power()
            if not isinstance(value, (int, float)) or not isinstance(right, (int, float)) or (sign == "/" and not right):
                raise SourceError("%s does not fit between its two sides" % sign)
            if sign == "*":
                value *= right
            else:
                value = value // right if isinstance(value, int) and isinstance(right, int) else value / right
        return value

    def power(self):
        value = self.primary()
        if self.next_is("**"):
            self.take()
            value **= self.primary()
        return value

    def arguments(self):
        """The list behind an opening parenthesis: ([values], {name or number: value})."""
        values, named = [], {}
        while not self.next_is(")"):
            start = self.position
            if self.tokens[start][0] in ("name", "number") and self.tokens[start + 1:start + 2] == [("sign", "=>")]:
                self.position += 2
                named[self.tokens[start][1].lower()] = self.sum()
            else:
                values.append(self.sum())
            if not self.next_is(")"):
                self.take(",")
        self.take(")")
        return values, named

    def primary(self):
        if self.next_is("-"):
            self.take()
            return -self.primary()
        if self.next_is("("):
            self.take()
            values, named = self.arguments()
            if not named and len(values) == 1:
                return values[0]
            if values and named:
                raise SourceError("a list that has names for some of its values only")
            if named and all(name.isdigit() for name in named):
                return [named[name] for name in sorted(named, key=int)]
            return named or values
        kind, text = self.take()
        if kind == "string":
            return text[1:-1].replace('""', '"')
        if kind == "char":
            return text[1]
        if kind == "bits":
            return int(text[2:-1].replace("_", "") or "0", 16)
        if kind == "based":
            base, digits, _ = text.split("#")
            return int(digits.replace("_", ""), int(base))
        if kind == "number":
            return float(text) if "." in text else int(text.replace("_", ""))
        if kind == "name":
            return self.name(text.split(".")[-1].upper())
        raise SourceError("%r is not the beginning of a value" % text)

    def name(self, name):
        if self.next_is("'"):
            self.take()
            attribute = self.take()[1].upper()
            if attribute == "LENGTH":
                return len(self.constants.get(name))
            if (name, attribute) == ("CHARACTER", "VAL"):
                self.take("(")
                return chr(self.arguments()[0][0])
            raise SourceError("cannot calculate %s'%s" % (name, attribute.lower()))
        if name in ("TRUE", "FALSE"):
            return name == "TRUE"
        if self.next_is("("):
            self.take()
            values, _ = self.arguments()
            if name in ("OPTM_DEP", "OPTM_DEP2") and len(values) == (2 if name == "OPTM_DEP" else 3):
                return Dependency(values[0], sorted(set(values[1:])))
            raise SourceError("cannot calculate %s(...)" % name)
        return self.constants.get(name)


# ---- the menu ------------------------------------------------------------------------------------

class Line:
    """One line of the menu."""

    def __init__(self, index, text, terms):
        self.index, self.text = index, text
        self.names = [name for name, _ in terms if name.startswith("OPTM_G_") and name not in FLAG_NAMES]
        self.dependencies = [value for _, value in terms if isinstance(value, Dependency)]
        values = [value for _, value in terms if isinstance(value, int)]
        self.word = 0
        for value in values:
            self.word |= value
        self.adds_up = sum(values) == self.word         # false if a bit is there twice
        self.group = self.word & GROUP
        self.dependency = self.dependencies[0] if self.dependencies else None
        self.kind = KINDS.get(self.word & KIND_BITS)
        if self.kind == "choice" and self.group in (0, CLOSE):
            self.kind = "close" if self.group else "text"
        elif self.kind == "submenu":
            self.kind = {0: "open", CLOSE: "back"}.get(self.group)
        self.around = []                                # the lines that open the submenus around it
        self.headline = None                            # the headline above it in the same view

    selectable = property(lambda self: self.kind != "text")
    grouped = property(lambda self: self.kind in ("choice", "switch", "drive", "ROM", "help", "action"))
    selected = property(lambda self: bool(self.word & STDSEL))
    view = property(lambda self: self.around[-1].index if self.around else None)

    def __str__(self):
        return 'line %d "%s"' % (self.index, self.text.strip())


def read_lines(config):
    """The lines of the menu, and what is wrong with the two lists as a whole."""
    items, size, errors = config.get("OPTM_ITEMS"), config.get("OPTM_SIZE"), []
    if re.search(r"\\(?!n)", items):
        errors.append("OPTM_ITEMS: a backslash without a lower-case n behind it. Each line ends with \\n")
    if not items.endswith("\\n"):
        errors.append("OPTM_ITEMS: the last line does not end with \\n")
        items += "\\n"
    texts = items.split("\\n")[:-1]

    tokens = config.tokens("OPTM_GROUPS")
    if tokens[:1] != [("sign", "(")] or tokens[-1:] != [("sign", ")")]:
        raise SourceError("config.vhd: OPTM_GROUPS is not a list in parentheses")
    entries, depth = [[[]]], 0                          # entries of terms of tokens
    for token in tokens[1:-1]:
        depth += {("sign", "("): 1, ("sign", ")"): -1}.get(token, 0)
        if depth == 0 and token == ("sign", ","):
            entries.append([[]])
        elif depth == 0 and token == ("sign", "+"):
            entries[-1].append([])
        else:
            entries[-1][-1].append(token)
    lines = []
    for index, entry in enumerate(entries):
        try:
            terms = [(term[0][1].upper() if term else "", Expression(config, term).complete()) for term in entry]
        except SourceError as error:
            raise SourceError("config.vhd, entry %d of OPTM_GROUPS: %s" % (index, error))
        lines.append(Line(index, texts[index] if index < len(texts) else "", terms))

    for name, count in (("OPTM_ITEMS has %d lines", len(texts)), ("OPTM_GROUPS has %d entries", len(lines))):
        if count != size:
            errors.append(name % count + ", but OPTM_SIZE is %d" % size)
    if not errors and len(texts) != len(lines):
        errors.append("OPTM_ITEMS and OPTM_GROUPS have different lengths")
    return lines, len(items), errors


class Check:
    """All checks. errors and notes have the results, sizes the lines with the numbers."""

    def __init__(self, config, globals_vhd, mega65, firmware, menu_asm):
        self.errors, self.notes, self.sizes, self.lines = [], [], [], []
        self.unchecked = []                             # what is only an error with --strict
        self.config = Vhdl(("config.vhd", config))
        self.globals = Vhdl(("globals.vhd", globals_vhd))
        self.lines, self.characters, errors = read_lines(self.config)
        self.errors += errors
        self.dx, self.dy = self.config.get("OPTM_DX"), self.config.get("OPTM_DY")
        self.screen = [self.globals.get("VGA_" + side) // self.globals.get("FONT_" + side) for side in ("DX", "DY")]
        self.drives, self.roms = self.globals.get("C_VDNUM"), self.globals.get("C_CRTROMS_MAN_NUM")
        self.settings_file()
        if not self.errors:                             # with different lengths the rest would be nonsense
            self.structure()
            self.texts()
            self.groups()
            self.dependencies()
            self.heights()
            self.devices()
            self.summaries(firmware)
            self.constants(mega65)
            self.filters(firmware)
        self.pages()
        self.heap(firmware, menu_asm)

    def error(self, where, text=""):
        self.errors.append("%s: %s" % (where, text) if text else where)

    # -- the lines -----------------------------------------------------------------------------

    def structure(self):
        """Submenus, the start line, and the flags of each line."""
        around, headlines = [], {}
        for line in self.lines:
            if not line.adds_up:
                self.error(line, "a flag is there twice, so the sum has another meaning. OPTM_G_MOUNT_DRV, OPTM_G_LOAD_ROM"
                           " and OPTM_G_HELP contain OPTM_G_SINGLESEL already")
            elif line.kind is None:
                self.error(line, "this combination of flags has no meaning" +
                           (", OPTM_G_ACTION needs OPTM_G_SINGLESEL and no other kind of line" if line.word & ACTION else ""))
            if line.kind == "back" and not around:
                self.error(line, "it closes a submenu, but none is open")
            line.around = list(around)
            line.headline = headlines.get(line.view)
            if line.word & HEADLINE:
                headlines[line.view] = line
            if line.kind == "open":
                around.append(line)
                headlines.pop(line.index, None)
            elif line.kind == "back" and around:
                around.pop()
        for line in around:
            self.error(line, "this submenu is not closed: OPTM_G_SUBMENU + OPTM_G_CLOSE is missing")

        starts = [line for line in self.lines if line.word & START]
        if len(starts) != 1:
            self.error("OPTM_G_START", "exactly one line needs it, but %d have it" % len(starts))
        for line in starts:
            if not line.selectable or line.around:
                self.error(line, "OPTM_G_START has to be on a line of the main menu that the user can select")

    def texts(self):
        size, flags = len(self.lines), self.config.get("OPTM_FLAGS", 0)
        if size + flags > BITS:
            self.error("OPTM_SIZE + OPTM_FLAGS", "%d + %d is more than %d" % (size, flags, BITS))
        if self.characters >= WINDOW:
            self.error("OPTM_ITEMS", "%d characters, the maximum is %d" % (self.characters, WINDOW - 1))
        for line in self.lines:
            if line.word & LINE and (line.kind != "text" or line.text):
                self.error(line, "a line with OPTM_G_LINE has no text and cannot be selected")
            if line.selectable and not re.match(r" +\S", line.text):
                self.error(line, "a line that can be selected starts with a space and has a text")
            if "%s" in line.text and line.kind not in ("open", "drive", "ROM", None):
                self.error(line, "nothing replaces the %s here. It is for submenus and for lines that mount or load")
            elif line.text.count("%s") > 1 and line.kind != "open":     # a submenu: see summaries
                self.error(line, SECOND)
            length = len(line.text.replace("%s", "", 1))
            if length > self.dx:
                self.error(line, "%d characters, but OPTM_DX is %d" % (length, self.dx))

        numbers = collections.Counter()
        for name in self.config.names("OPTM_FLAG_"):
            number = self.config.get(name)
            numbers[number] += 1
            if not 0 <= number < flags:
                self.error(name, "it is %d, but OPTM_FLAGS is %d, so the numbers go up to %d" % (number, flags, flags - 1))
        for number in [number for number, count in numbers.items() if count > 1]:
            self.error("OPTM_FLAG_*", "%d constants have the number %d" % (numbers[number], number))

    def groups(self):
        """The menu groups, and what is selected at the start."""
        for name in self.config.names("OPTM_G_"):
            number = self.config.get(name)
            if name not in FLAG_NAMES and not 1 <= number <= 254:
                self.error(name, "it is %d, but a menu group has a number from 1 to 254" % number)
        self.members = collections.defaultdict(list)
        for line in self.lines:
            if line.grouped:
                self.members[line.group].append(line)
            if line.kind in ("open", "text", None) or not line.selected:
                if line.selected:
                    self.error(line, "OPTM_G_STDSEL has no meaning here")
            elif line.kind not in ("choice", "switch"):
                self.error(line, "OPTM_G_STDSEL is for settings. A line of this kind is always off at the start")
        for group, lines in sorted(self.members.items()):
            kinds, names = [line.kind for line in lines], {name for line in lines for name in line.names}
            where = "group %d (%s)" % (group, ", ".join(sorted(names)) or "without a name")
            numbers = "the lines %s" % ", ".join(str(line.index) for line in lines)
            if group == 0:
                self.error(lines[0], "a line of this kind needs a menu group")
            elif len(set(kinds)) > 1:
                self.error(where, "%s are of different kinds: %s" % (numbers, ", ".join(sorted(set(kinds)))))
            elif kinds[0] == "choice":
                selected = [line for line in lines if line.selected]
                if len(names) > 1:
                    self.error(where, "two choices with the same number, %s belong together for the Shell" % numbers)
                elif len(selected) != 1:
                    self.error(where, "%d lines have OPTM_G_STDSEL. In a choice, exactly one line is selected at the start"
                               % len(selected))
            elif len(lines) > 1:
                self.shared(where, numbers, lines)

    def shared(self, where, numbers, lines):
        """Several lines with one number, which are no choice. Switches can share a number, because
        their state, their bit and their byte in the settings file belong to the line. Two names
        with one number are a mistake: the core uses one name if it wants this."""
        if lines[0].kind != "switch":
            self.error(where, "%s need a number of their own, because the Shell takes the first line with it" % numbers)
        elif len({name for line in lines for name in line.names}) > 1:
            self.error(where, "%s are switches with the same number and different names. If they are to share it, use one"
                       " constant for all of them" % numbers)
        elif any(line.dependency and line.dependency.mother == lines[0].group for line in self.lines):
            self.error(where, "%s share this number, so no line can depend on it: the Shell would only look at the first"
                       " of them" % numbers)

    def default(self, group):
        """The number of the item that is selected in the default settings."""
        lines = self.members[group]
        if lines[0].kind != "choice":
            return int(lines[0].selected and lines[0].kind == "switch")
        return next((item for item, line in enumerate(lines) if line.selected), 0)

    def dependencies(self):
        mothers = {}                                    # group: mothers of its lines
        for line in self.lines:
            if line.grouped:
                mothers.setdefault(line.group, []).append(line.dependency and line.dependency.mother)
            if len(line.dependencies) > 1:
                self.error(line, "a line can have one dependency only. OPTM_DEP2 names two items")
            if not line.dependency:
                continue
            mother, items = line.dependency
            if line.kind in ("open", "back", "close", "help"):
                self.error(line, "the first and the last line of a submenu, lines that close the menu and help lines"
                           " cannot depend on another line")
            if mother not in self.members:
                self.error(line, "it depends on the group %d, but no line has this number" % mother)
                continue
            if mother == line.group:
                self.error(line, "it depends on its own group")
            kind, count = self.members[mother][0].kind, len(self.members[mother])
            if kind in ("action", "help"):
                self.error(line, "it depends on the group %d. A line that starts an action or shows a help page is"
                           " always off, so nothing can depend on it" % mother)
            limit = min(count, 4) if kind == "choice" else 2
            for item in items:
                if not 0 <= item < limit:
                    self.error(line, "it depends on the item %d of the group %d, but only the items 0 to %d can be used"
                               % (item, mother, limit - 1))
        for group, found in sorted(mothers.items()):
            if len(set(found)) > 1:
                self.error("group %d" % group, "all its lines have to depend on the same group, or none of them")
        for group in sorted(mothers):
            path = [group]
            while mothers.get(path[-1]) and mothers[path[-1]][0] is not None and mothers[path[-1]][0] not in path:
                path.append(mothers[path[-1]][0])
            last = mothers.get(path[-1], [None])[0]
            if last == group and len(path) > 1 and group == min(path):
                self.error("the groups %s" % ", ".join(map(str, path)), "they depend on each other in a circle, so the user"
                           " may never see them")

        # A hidden default. A choice that is hidden as a whole is right: it belongs to another item of its mother.
        for group, lines in sorted(self.members.items()):
            if lines[0].kind != "choice" or not lines[0].dependency or lines[0].dependency.mother not in self.members:
                continue
            visible = [self.default(line.dependency.mother) in line.dependency.items for line in lines if line.dependency]
            for line in lines:
                if line.selected and line.dependency and any(visible) and \
                        self.default(line.dependency.mother) not in line.dependency.items:
                    self.error(line, "it is selected at the start, but the user does not see it: the group %d starts with"
                               " its item %d. Other lines of the same choice are visible"
                               % (line.dependency.mother, self.default(line.dependency.mother)))

    def heights(self):
        """The largest number of lines that each view can show at the same time. Every dependent
        line has one mother, so each mother can be in its worst state."""
        views = collections.OrderedDict()               # line that opens the view: {mother: [items, ...]}
        for line in self.lines:
            views.setdefault(line.view, collections.defaultdict(list))
            mother = line.dependency.mother if line.dependency else None
            views[line.view][mother].append(line.dependency.items if line.dependency else ())
        self.heights = {}
        for view, mothers in views.items():
            self.heights[view] = len(mothers.pop(None, [])) + sum(
                max(sum(item in items for items in lines) for item in range(4)) for lines in mothers.values())
        highest = max(self.heights, key=self.heights.get)
        name = "the main menu" if highest is None else "the submenu of %s" % self.lines[highest]
        self.sizes.append("%5d lines: the highest view, %s. OPTM_DY is %d" % (self.heights[highest], name, self.dy))
        for view, height in self.heights.items():
            if height > self.dy:
                self.error("the main menu" if view is None else "the submenu of %s" % self.lines[view],
                           "up to %d lines are visible at the same time, but OPTM_DY is %d" % (height, self.dy))
        if self.heights[highest] < self.dy:
            self.notes.append("OPTM_DY can be %d, the window is higher than needed" % self.heights[highest])
        for name, size, screen in (("OPTM_DX", self.dx, self.screen[0]), ("OPTM_DY", self.dy, self.screen[1])):
            if size + FRAME > screen:
                self.error(name, "%d and the frame are more than the %d characters of the screen" % (size, screen))

    def devices(self):
        """Drives, ROMs and help topics: the Shell counts the lines of the menu."""
        for kind, count, name in (("drive", self.drives, "C_VDNUM"), ("ROM", self.roms, "C_CRTROMS_MAN_NUM")):
            lines = [line for line in self.lines if line.kind == kind]
            if len(lines) != count:
                self.error("%s in globals.vhd is %d" % (name, count), "but the menu has %d lines with %s"
                           % (len(lines), "OPTM_G_MOUNT_DRV" if kind == "drive" else "OPTM_G_LOAD_ROM"))
        topics = self.config.get("WHS") if "WHS" in self.config else []
        lines = [line for line in self.lines if line.kind == "help"]
        for topic, line in enumerate(lines, 1):
            if topic > MAX_TOPICS:
                self.error(line, "a menu can have %d help lines" % MAX_TOPICS)
            elif topic >= len(topics) or not self.page_count(topics[topic]):
                self.error(line, "the array WHS has no pages at the position %d for it" % topic)
        if len(topics) - 1 > len(lines):
            self.notes.append("%d of the %d help topics in WHS have no line with OPTM_G_HELP, so nobody can read them"
                              % (len(topics) - 1 - len(lines), len(topics) - 1))

    def summaries(self, firmware):
        """The %s of a submenu shows the selected item of the first choice inside (OPTM_SUMM_SCAN). If
        SUBMENU_SUMMARY returns a text, the Shell shows this text and looks for no %s."""
        empty = re.search(r"^SUBMENU_SUMMARY\s+XOR\s+R8, R8\s*(?:;.*)?\n\s+RET", firmware, re.M)
        for line in self.lines:
            if line.kind == "open" and line.text.count("%s") > 1:
                if empty:
                    self.error(line, SECOND)
                else:
                    self.notes.append("%s: %s, unless SUBMENU_SUMMARY in m2m-rom.asm returns the complete text of this"
                                      " line" % (line, SECOND))
            if line.kind == "open" and "%s" in line.text and \
                    not any(other.kind == "choice" and other.view == line.index for other in self.lines):
                what = "the %s shows the selected item of a choice, but this submenu has no choice of its own. "
                if empty:
                    self.error(line, what + "The Shell stops when the user opens the menu, unless SUBMENU_SUMMARY in"
                               " m2m-rom.asm returns a text")
                else:
                    self.notes.append("%s: %s" % (line, what + "SUBMENU_SUMMARY in m2m-rom.asm has to return a text for it,"
                                                  " otherwise the Shell stops when the user opens the menu"))

    def constants(self, mega65):
        """The constants C_MENU_* against the texts in their comments."""
        checked, several, silent = 0, 0, []
        declaration = re.compile(r"[ \t]*(?:constant[ \t]+C_MENU_\w+[ \t]*:[^:=\n]*:=[ \t]*(\d+)|subtype[ \t]+C_MENU_\w+"
                                 r"[ \t]+is[ \t]+\w+[ \t]+range[ \t]+(\d+)[ \t]+(?:down)?to[ \t]+(\d+))[ \t]*;(.*)", re.I)
        for start in re.finditer(r"^[ \t]*(?:constant|subtype)[ \t]+(C_MENU_\w+)", mega65, re.M | re.I):
            name, found = start.group(1), declaration.match(mega65, start.start())
            if not found:
                self.error(name, "cannot read its number. It has to stand in the same line as a decimal number, like"
                           " := 31;  or for a subtype  range 162 downto 142;")
                continue
            numbers = [int(number) for number in found.group(1, 2, 3) if number]
            wrong = [number for number in numbers if number >= len(self.lines)]
            if wrong:
                self.error(name, "%d is not a line of the menu, which has the lines 0 to %d" % (wrong[0], len(self.lines) - 1))
                continue
            comment = re.search(r"--\s*menu\s*:\s*(.*)", found.group(4), re.I)
            if not comment:
                silent.append(name)
                for number in numbers:
                    if not self.lines[number].text.strip():
                        self.error(name, "%d is a separator line" % number)
                continue
            checked += 1
            texts = re.match(r'"[^"]*"(?:\s*>\s*"[^"]*")*(\s*\.\.\s*"[^"]*")?', comment.group(1))
            if not texts or bool(texts.group(1)) != (len(numbers) == 2):
                self.error(name, 'cannot read its comment. It is  menu: "<text of the line>"  and for a subtype'
                           '  menu: "<first text>" .. "<last text>"')
                continue
            *path, text = re.findall(r'"([^"]*)"', texts.group(0))
            wanted = [path + [text]] if len(numbers) == 1 else [path, path[:-1] + [text]]
            unclear = False
            for number, names in zip(numbers, wanted):
                places = [str(line.index) for line in self.lines if self.fits(line, names)]
                if str(number) in places and len(places) > 1:
                    unclear = True
                    self.unclear(name, self.lines[number], places)
                if str(number) not in places:
                    self.error(name, "%d is %s, but the comment says %s%s" % (
                        number, str(self.lines[number]).partition(" ")[2].partition(" ")[2] or "another line",
                        " > ".join('"%s"' % name for name in names),
                        ". This is line %s" % " or ".join(places) if places else ". There is no such line"))
            several += unclear
        self.sizes.append("%5d constants C_MENU_*: %d fit to the text in their comment%s%s" % (
            checked + len(silent), checked - several, ", %d fit to several lines" % several if several else "",
            ", %d have no comment with a text" % len(silent) if silent else ""))
        self.unchecked += ['%s: nobody checks its number. Write the text of its line behind it:  -- menu: "<text of the line>"' % name
                           for name in silent]
        if not checked and not silent and any(line.kind in ("choice", "switch", "action") for line in self.lines):
            self.unchecked.append("C_MENU_*: mega65.vhd has no such constant, so nobody checks which line switches what")
        if silent:
            self.notes.append("nobody checks the numbers of these constants, because they have no comment with the text of"
                              " their line: %s" % ", ".join(silent))

    def unclear(self, name, line, places):
        """The comment of a constant fits to more than one line. Is there a better one?"""
        names = self.above(line) + [line.text.strip()]
        same = [str(other.index) for other in self.lines if self.fits(other, names)]
        listed = lambda numbers: ", ".join(numbers[:-1]) + " and " + numbers[-1]
        text = "%s: the text in its comment is there in the lines %s" % (name, listed(places))
        if len(same) > 1:
            text += ". No comment can tell the lines %s apart: change a text, or check yourself that %d is right" % (listed(same), line.index)
        else:
            text += '. If %d is right, write  %s  for it' % (line.index, " > ".join('"%s"' % part for part in names))
        self.notes.append(text)
        self.unchecked.append(text)

    @staticmethod
    def above(line):
        """The labels of the submenus around a line, and the headline above it."""
        return [opener.text.strip() for opener in line.around] + ([line.headline.text.strip()] if line.headline else [])

    def fits(self, line, names):
        """Does the line have this text, below these labels or headlines?"""
        return line.text.strip() == names[-1].strip() and all(name.strip() in self.above(line) for name in names[:-1])

    # -- the rest of config.vhd ----------------------------------------------------------------

    def filters(self, firmware):
        """Can the firmware select the filter of HDMI? With another ASCAL_USAGE the lines of the menu do nothing."""
        usage = self.config.get("ASCAL_USAGE", 1)
        if usage != 1 and re.search(r"^[^;\n]*M2M\$SET_FLT_MENU", firmware, re.M):
            self.error("ASCAL_USAGE", "it is %d, but the menu of the filters (M2M$SET_FLT_MENU in m2m-rom.asm) needs the 1. Otherwise"
                       " the scaler takes its filter from another place, and every line of the menu gives the same picture" % usage)

    @staticmethod
    def page_count(topic):
        return topic.get("page_count", 0) if isinstance(topic, dict) else 0

    def pages(self):
        """Do the welcome screen and the help pages fit into their window?"""
        if "WHS" not in self.config:
            return
        data, topics = self.config.get("WHS_DATA"), self.config.get("WHS")
        width, height = self.screen[0] - FRAME, self.screen[1] - FRAME
        for number, topic in enumerate(topics):
            starts, lengths = ([value] if isinstance(value, int) else value for value in (topic["page_start"], topic["page_length"]))
            if self.page_count(topic) > len(starts):
                self.error("WHS, position %d" % number, "it has %d pages, but WHS_MAX_PAGES is %d"
                           % (self.page_count(topic), len(starts)))
            for page, (start, length) in enumerate(list(zip(starts, lengths))[:self.page_count(topic)], 1):
                where = ("the welcome screen" if number == 0 else "help topic %d" % number) + ", page %d" % page
                rows = data[start:start + length].split("\\n")
                if start + length > len(data):
                    self.error(where, "it ends behind the end of WHS_DATA")
                # The last word of the window is the number of pages, and in front of it comes the end of the text
                if length > WINDOW - 2:
                    self.error(where, "%d characters, the maximum is %d" % (length, WINDOW - 2))
                for row in rows:
                    if len(row) > width:
                        self.error(where, 'the line "%s" has %d characters, the window has room for %d' % (row, len(row), width))
                used = max([i for i, row in enumerate(rows, 1) if row.strip()] or [0])
                if used > height:
                    self.error(where, "%d lines, the window has room for %d" % (used, height))

    def settings_file(self):
        size, flags = self.config.get("OPTM_SIZE"), self.config.get("OPTM_FLAGS", 0)
        files, path = self.config.get("RMB_FILES", 0), self.config.get("RMB_PATH_SIZE", RMB_PATH_SIZE)
        if files and path != RMB_PATH_SIZE:
            self.error("RMB_PATH_SIZE", "it is %d, but remember.asm needs %d" % (path, RMB_PATH_SIZE))
        parts = [(size, "the lines"), (flags, "the flags"), (files * path, "remembered files")]
        self.sizes.append("%5d bytes: the settings file, %s" % (size + flags + files * path, ", ".join(
            "%d for %s" % part for part in parts if part[0])))

    def heap(self, firmware, menu_asm):
        """MENU_HEAP_SIZE: HELP_MENU (options.asm) copies the menu there."""
        def number(name, text, where):
            found = re.findall(r"^%s\s+\.EQU\s+(\d+)" % name, text, re.M)
            if len(found) != 1:
                raise SourceError("%s: %s is there %d times" % (where, name, len(found)))
            return int(found[0])

        heap = number("MENU_HEAP_SIZE", firmware, "m2m-rom.asm")
        # The record, the text with its end, four words per line, one spare word
        size = len(self.lines)
        menu = number("OPTM_STRUCTSIZE", menu_asm, "menu.asm") + self.characters + 1 + 4 * size + 1
        # Two texts per drive: the one of its line, and the one that <Saving> replaces
        texts = 2 * self.drives + sum(line.kind == "open" for line in self.lines) + self.roms
        needed = menu + texts * (self.dx + FRAME)
        self.sizes += ["%5d words: the menu with %d lines and %d characters" % (menu, size, self.characters),
                       "%5d words: %d texts for the lines with %%s" % (needed - menu, texts),
                       "%5d words: MENU_HEAP_SIZE, %d are free" % (heap, max(0, heap - needed))]
        if needed > heap:
            self.error("MENU_HEAP_SIZE in m2m-rom.asm", "it has %d words, the menu needs %d" % (heap, needed))

        # HEAP_SIZE with its calculation in the comment: "; 29184 - 1024 = 28160"
        sizes = re.findall(r"^HEAP_SIZE\s+\.EQU\s+(\d+)(?:\s*;\s*(\d+)\s*-\s*(\d+)\s*=\s*(\d+))?", firmware, re.M)
        if not sizes:
            self.error("HEAP_SIZE", "m2m-rom.asm has no line that begins with it")
        for value, both, minus, result in sizes:
            if not both:
                self.error("HEAP_SIZE %s in m2m-rom.asm" % value, 'it needs a comment like "; %d - %d = %s"'
                           % (int(value) + heap, heap, value))
            elif int(minus) != heap or int(both) - int(minus) != int(result) or value != result:
                self.error("HEAP_SIZE %s in m2m-rom.asm" % value, "it does not fit to its comment and to MENU_HEAP_SIZE %d. If"
                           " one of the two gets larger, the other one has to get smaller" % heap)
            else:
                self.sizes.append("%5s words: HEAP_SIZE, %s together with MENU_HEAP_SIZE" % (value, both))


    def be_strict(self):
        self.errors += self.unchecked


def read_core(root):
    """The sources that Check needs."""
    texts = []
    for name in ("CORE/vhdl/config.vhd", "CORE/vhdl/globals.vhd", "CORE/vhdl/mega65.vhd", "CORE/m2m-rom/m2m-rom.asm",
                 "M2M/rom/menu.asm"):
        with open(os.path.join(root, name), encoding="latin-1") as f:
            texts.append(f.read())
    return texts


def print_lines(lines):
    for line in lines:
        kind = "separator" if line.word & LINE else "headline" if line.word & HEADLINE and line.kind == "text" else line.kind
        what = [kind or "?"] + (["group %d" % line.group] if line.grouped else [])
        if line.dependency:
            what.append("visible for group %d item %s" % (line.dependency.mother, " or ".join(map(str, line.dependency.items))))
        print("%5d  %-40s %s" % (line.index, "   " * len(line.around) + line.text, ", ".join(what)))


def main():
    parser = argparse.ArgumentParser(description="Find mistakes in the menu of a core, and print its sizes.")
    parser.add_argument("--list", action="store_true", help="print all lines of the menu with their numbers")
    parser.add_argument("--strict", action="store_true", help="a constant C_MENU_* that nobody checks is an error")
    parser.add_argument("--root", default=ROOT, help="the folder of the core (default: the one of this script)")
    options = parser.parse_args()
    try:
        check = Check(*read_core(options.root))
    except (OSError, SourceError) as error:
        print("RESULT: FAIL cannot read the menu: %s" % error)
        return 1
    if options.strict:
        check.be_strict()
    if options.list:
        print_lines(check.lines)
    print("\n".join(check.sizes))
    for note in check.notes:
        print("note:  " + note)
    for error in check.errors:
        print("error: " + error)
    print("RESULT: FAIL %d mistakes in the menu" % len(check.errors) if check.errors else "RESULT: PASS")
    return 1 if check.errors else 0


if __name__ == "__main__":
    sys.exit(main())
