#!/usr/bin/env python3
"""A user walks through the whole menu of the demo core.

    demo_menu_test.py [-v]

The complete firmware runs in the QNICE emulator (M2M/rom/tests/shell_emu.py). The user
opens each submenu, selects each line at least once, answers the windows, loads and unloads
the ROM, mounts a disk image, uses the keyboard shortcuts, closes the menu and switches the
machine off and on again. After each step the test compares the complete picture of the menu
and all bits of the menu with a small model (class Walk). It reads the lines out of
config.vhd, so it notices a line that is hidden, selected or summarized in another way than
OPTM_ITEMS and OPTM_GROUPS say. What is selected at the first start is written down in DEFAULTS.

What the bits do in the hardware is the subject of CORE/vhdl/tests/menu_wiring.

@PORT-TODO: This test belongs to the menu of the demo core. Write your own walk, or delete
this folder.

-v prints each picture. Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs
the QNICE tools, GHDL and a C compiler.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "CORE", "vhdl", "tests"))
sys.path.insert(0, os.path.join(ROOT, "M2M", "rom", "tests"))
from core_box import menu_lines  # noqa: E402
from mkfat32 import Fat32  # noqa: E402
from shell_emu import Card, Shell, User  # noqa: E402
from testbed import compare, report, settings_path  # noqa: E402

# The bits of an entry of OPTM_GROUPS
STDSEL, LINE, START, DRIVE, HEADLINE, HELP, SUBMENU, SINGLE = [1 << bit for bit in (8, 9, 10, 11, 12, 13, 14, 15)]
ROM, DEPENDENT, ACTION = 1 << 16, 1 << 29, 1 << 30
CLOSE = 0xFF

ROM_DEVICE, PADDLE_DEVICE = 0x0102, 0x0103              # C_DEV_DEMO_ROM, C_DEV_DEMO_PADDLE
CONFIRM = "LEFT", "RIGHT", "UP", "DOWN"                 # the four keys of a warning window
SHOWN = 500                                             # it closes 0.3 seconds after the last key
CLOCK = r"(\d\d):(\d\d):(\d\d)"
FILTERS = {" No Filter": "NONE", " Sharp Bilinear": "SHARP", " Bicubic": "BICUBIC", " Smooth": "SMOOTH", " Lanczos": "LANCZOS",
           " Scanlines": "SCANLINES", " CRT (S-Video)": "SVIDEO", " CRT (Composite)": "COMPOSITE"}
# The lines that are selected at the first start: each choice has one, and three switches are on
DEFAULTS = ["Unmount X on reset", "Unmount Y on reset", "Unmount Z on reset", "50 Hz", "720p 50 Hz 16:9", "720p 60 Hz 16:9", "Sync: Flicker-free", "Lanczos", "Size: 100%", "Standard",
            "100%", "Full Stereo", "100%"]                          # volume, stereo mix, size of the menu


class Walk:
    """The script of the user, and what he has to see after each step."""

    def __init__(self, shell, selected=None, files=None):
        self.shell, self.user = shell, User()
        self.lines = menu_lines()
        self.width, self.height = shell.number("OPTM_DX"), shell.number("OPTM_DY")
        self.flags = shell.number("OPTM_FLAGS")
        self.selected = list(selected) if selected else [
            int(bool(entry & STDSEL)) for _, entry in self.lines] + [0] * self.flags
        self.files = dict(files or {})                  # line of a drive or ROM: name of its file
        self.used = set()                               # lines that the user has selected
        self.checks = []                                # (what, picture, highlighted line, bits) or (what, words)
        self.views = [None]                             # the submenus around the cursor, None is the main menu
        self.cursor = next(i for i, (_, entry) in enumerate(self.lines) if entry & START)

    # -- the rules of the menu ---------------------------------------------------------------

    def kind(self, i):
        entry = self.lines[i][1]
        if entry & SUBMENU:
            return "back" if entry & CLOSE else "open"
        if not entry & CLOSE:
            return "text"
        return "close" if entry & CLOSE == CLOSE else "help" if entry & HELP else "action" if entry & ACTION else \
            "ROM" if entry & ROM else "drive" if entry & DRIVE else "switch" if entry & SINGLE else "choice"

    def group(self, i):
        return [j for j in range(len(self.lines)) if self.kind(j) not in ("open", "back", "text") and
                self.lines[j][1] & CLOSE == self.lines[i][1] & CLOSE]

    def visible(self, i):
        entry = self.lines[i][1]
        if not entry & DEPENDENT:
            return True
        mother = [j for j in range(len(self.lines)) if self.kind(j) not in ("open", "back", "text") and
                  self.lines[j][1] & CLOSE == entry >> 17 & 0xFF]
        item = [self.selected[j] for j in mother].index(1) if self.kind(mother[0]) == "choice" else self.selected[mother[0]]
        return bool(entry >> 25 & 1 << item)

    def view(self, opener):
        """The lines of the main menu or of a submenu that the user can see now."""
        result, depth = [], 0
        for i in range(0 if opener is None else opener + 1, len(self.lines)):
            kind = self.kind(i)
            if depth == 0 and self.visible(i):
                result.append(i)
            depth += (kind == "open") - (kind == "back")
            if depth < 0:
                break
        return result

    def label(self, i):
        """The text of a line, with what stands in the place of %s."""
        text = self.lines[i][0]
        if "%s" not in text:
            return text
        if self.kind(i) != "open":
            return text.replace("%s", self.files.get(i, "<Load>" if self.kind(i) == "ROM" else "<Mount Drive>"))
        choices = [j for j in self.view(i) if self.kind(j) == "choice" and self.selected[j]]
        if text == " HDMI: %s":                         # behind "50 Hz" or "60 Hz"
            choices = choices[1:]
        value = self.lines[choices[0]][0].strip()
        return text.replace("%s", "Mute" if text == " Volume: %s" and value == "0%" else value)

    def picture(self):
        result = [self.drawn(i) for i in self.view(self.views[-1])]
        if len(self.views) > 1 and len(result) + 2 <= self.height:
            result.append("-" * self.width)                 # the Shell closes a submenu that is shorter than the window
        return result + [""] * (self.height - len(result))

    def drawn(self, i):
        """A line on the screen: an item that is selected has a mark in the first column."""
        text = self.label(i)
        if self.lines[i][1] & LINE:
            return "-" * self.width
        if self.selected[i]:
            text = ("*" if self.kind(i) == "choice" else "=") + text[1:]
        return text.rstrip()

    # -- what the user does --------------------------------------------------------------------

    def look(self, what):
        self.user.screen().settings()
        self.checks.append((what, self.picture(), self.drawn(self.cursor).strip(), list(self.selected)))
        return self

    def window(self, what, *words):
        """A window that hides the menu: it has to contain these words."""
        self.user.screen().settings()
        self.checks.append((what, words, None, list(self.selected)))
        return self

    def go(self, text):
        """Move the cursor to the line with this text (as in config.vhd, without the first space)."""
        view = [i for i in self.view(self.views[-1]) if self.kind(i) != "text"]
        target = [i for i in view if self.lines[i][0].strip() == text]
        assert len(target) == 1, "there is no line \"%s\" at this place, or there are several" % text
        steps = view.index(target[0]) - view.index(self.cursor)
        self.user.press(*["DOWN" if steps > 0 else "UP"] * abs(steps))
        self.cursor = target[0]
        return self

    def enter(self, text):
        self.go(text).user.press("RETURN")
        self.used.add(self.cursor)
        self.views.append(self.cursor)
        self.cursor = next(i for i in self.view(self.cursor) if self.kind(i) != "text")
        return self.look("the submenu \"%s\"" % text)

    def back(self, key=None):
        """Leave the submenu, with its last line or with a key."""
        if key:
            self.user.press(key)
        else:
            self.go(self.lines[self.view(self.views[-1])[-1]][0].strip()).user.press("RETURN")
            self.used.add(self.cursor)
        self.cursor = self.views.pop()
        return self.look("back from \"%s\"" % self.lines[self.cursor][0].strip())

    def choose(self):
        """The new state after Return on this line."""
        if self.kind(self.cursor) == "choice":
            for i in self.group(self.cursor):
                self.selected[i] = int(i == self.cursor)
        else:
            self.selected[self.cursor] ^= 1
        self.used.add(self.cursor)

    def select(self, text, *keys):
        """Select a line. The keys answer the window that comes before the selection."""
        self.go(text).user.press("RETURN")
        if keys:
            self.window("the window of \"%s\"" % text, text.split(": ")[-1])
            self.user.press(*keys).wait(SHOWN)
        self.choose()
        return self.look("\"%s\"" % text)

    def everything(self):
        """Select each choice of this submenu, from the top to the bottom."""
        for i in self.view(self.views[-1]):
            if self.kind(i) == "choice":
                self.select(self.lines[i][0].strip())
        return self

    def missing(self):
        """The lines that the user can select, but never did."""
        return [i for i in range(len(self.lines)) if self.kind(i) != "text" and i not in self.used]

    # -- the comparison --------------------------------------------------------------------------

    def run(self, card):
        self.trace = trace = self.shell.run(self.user, card=card, roms=(ROM_DEVICE,))
        if trace.end != "END":
            print(trace.console[-600:])
        results = [compare("the end of the script, and the number of pictures", ["END", len(self.checks)], [trace.end, len(trace.screens)])]
        size = len(self.lines) + self.flags
        for (what, wanted, highlighted, bits), screen, settings in zip(self.checks, trace.screens, trace.settings):
            if "-v" in sys.argv:
                print(what, screen, "", sep="\n")
            if screen is None:
                results.append(compare(what, "a menu or a window", "nothing"))
                continue
            got = [i for i in range(512) if settings[i]]
            if highlighted is None:
                seen = [word for word in wanted if word in screen]
                results.append(compare(what, [list(wanted), [i for i in range(size) if bits[i]]], [seen, got]))
            else:
                picture = [re.sub(CLOCK, "00:00:00", line) for line in screen.lines]
                results.append(compare(what, [wanted, highlighted, [i for i in range(size) if bits[i]]],
                                       [picture, re.sub(CLOCK, "00:00:00", screen.selected), got]))
        return results


def times(trace):
    """The time in the first line of each picture of the main menu, in seconds."""
    found = [re.search(CLOCK, screen.lines[0]) for screen in trace.screens if screen]
    return [sum(int(part) * unit for part, unit in zip(time.groups(), (3600, 60, 1))) for time in found if time]


def new_card():
    fat = Fat32()
    fat.add_file("/m2m/ball.rom", b"BALL" + bytes(200))
    fat.add_file("/m2m/one.d64", b"1" * 1024)
    fat.add_file("/m2m/paddle.rom", bytes(range(1, 101)))
    fat.add_file("/m2m/too_large.rom", b"X" * (0x10000 + 100))              # the lower half of its size is right
    fat.add_file("/m2m/too_short.rom", b"X" * 99)
    return fat


def play(walk):
    """The lines of the main menu that belong to the game: the action, and a selection that is refused."""
    walk.select("White ball")
    walk.go("New game").user.press("RETURN")
    walk.used.add(walk.cursor)
    walk.look("\"New game\" does not stay selected")

    # The ROM is the first file of the folder, behind the way to the folder above
    walk.go("ROM: %s").user.press("RETURN")
    walk.window("the file browser for the ROM", "ball.rom", "one.d64")
    walk.user.press("DOWN", "RETURN")
    walk.files[walk.cursor] = "ball.rom"
    walk.choose()
    walk.look("the ROM is loaded")
    walk.go("White ball").user.press("RETURN")
    walk.window("\"White ball\" is refused, and a window says why", " White ball", " Press SPACE to continue.")
    walk.user.press("SPACE")
    walk.look("it did not change")
    walk.go("ROM: %s").user.press("SPACE")
    del walk.files[walk.cursor]
    walk.choose()
    walk.look("Space unloads the ROM")
    walk.select("White ball").select("White ball")


def plain_rom(walk):
    """The colors of the paddle go into a plain RAM, so the firmware looks at the size of the file."""
    walk.go("Paddle: %s").user.press("RETURN")
    walk.window("the file browser for the paddle", "ball.rom", "paddle.rom")
    for name, keys in (("ball.rom", ["DOWN"]), ("too_large.rom", ["DOWN"] * 4), ("too_short.rom", ["DOWN"])):
        walk.user.press(*keys + ["RETURN"])
        walk.window(name + " has another size", "Error code: 0001", "The colors of the paddle have 100 bytes.")
        walk.user.press("SPACE")
        walk.window("the file browser opens again", "paddle.rom")
    walk.user.do("memory", PADDLE_DEVICE, 0, 100)
    walk.user.press("UP", "UP", "RETURN")
    walk.files[walk.cursor] = "paddle.rom"
    walk.choose()
    walk.look("the colors are loaded")
    walk.user.do("memory", PADDLE_DEVICE, 0, 100)
    walk.user.press("SPACE")
    del walk.files[walk.cursor]
    walk.choose()
    walk.look("Space unloads them")


def drives(walk):
    walk.select("Remember Drive X")
    for drive in "XYZ":
        walk.select("Unmount %s on reset" % drive)
    walk.select("Unmount Y on reset")
    for drive in "ZYX":                                 # behind the ROM and the file with the settings
        walk.go("Drive %s:%%s" % drive).user.press("RETURN", "DOWN", "DOWN", "DOWN", "RETURN")
        walk.files[walk.cursor] = "one.d64"
        walk.choose()
        walk.look("a disk image in drive " + drive)


def hdmi(walk):
    """Dependent lines, a nested submenu and a window with a box."""
    walk.enter("HDMI: %s")
    for text in ("576p 50 Hz 4:3", "576p 50 Hz 5:4", "720p 50 Hz 16:9", "Sync: Off", "Sync: Flicker-free"):
        walk.select(text)
    walk.go("Sync: Raw").user.press("RETURN")
    walk.window("a window asks before \"Sync: Raw\"", " HDMI Sync: Raw")
    walk.user.press("SPACE")
    walk.look("the user leaves it: nothing has changed")
    walk.select("Sync: Raw", *CONFIRM).select("Sync: Flicker-free")
    walk.selected[len(walk.lines) + walk.shell.labels["OPTM_FLAG_WARN_RAW"]] = 1
    walk.go("Sync: Raw").user.press("RETURN", "F13", "RETURN", *CONFIRM).wait(SHOWN)
    walk.choose()
    walk.look("\"Sync: Raw\" and the box \"Do not show this warning again\"")
    walk.select("Sync: Flicker-free").select("Sync: Raw")                       # no window any more

    # The last one is the longest text in the main menu
    for text in ("60 Hz", "480p 59.94 Hz 4:3", "480p 59.94 Hz 5:4", "800x600 60 Hz 4:3", "720p 60 Hz 16:9", "720p 59.94 Hz 16:9"):
        walk.select(text)
    walk.back("RUNSTOP").enter("HDMI: %s")
    walk.select("50 Hz").select("60 Hz").select("480p 59.94 Hz 5:4")

    walk.enter("Filter: %s")
    for text in FILTERS:
        walk.user.at(walk.shell.labels["M2M$SET_FILTER"], "r8")                 # the number of the filter
        walk.select(text.strip())
    walk.back()
    walk.select("Zoom-in").select("Size: 90%").select("Size: 80%").select("Size: 100%").select("Zoom-in").select("Zoom-in")
    walk.select("Size: 90%").back()


def sound_and_vga(walk):
    walk.enter("VGA: %s").everything().back()
    walk.enter("Volume: %s").everything()
    walk.select("0%").back("RUNSTOP")                                           # "Volume: Mute"
    walk.enter("Volume: %s").select("35%").back()
    walk.select("Audio improvements").select("DVI (no sound)").select("Audio improvements")
    walk.enter("OSM: %s").everything().select("75%").back()


def about(walk):
    walk.go("About & Help").user.press("RETURN")
    walk.used.add(walk.cursor)
    for page in (1, 2, 3):
        walk.window("help page %d" % page, "%s %d of 3" % ("=" * 13, page))
        walk.user.press("RIGHT" if page < 3 else "SPACE")
    walk.look("back from the help pages")


def first_session(shell, card, settings):
    walk = Walk(shell)
    defaults = [line.strip() for (line, _), selected in zip(walk.lines, walk.selected) if selected]
    walk.user.press("SPACE", "HELP")
    walk.look("the menu after the first start")
    for part in (play, plain_rom, drives, hdmi, sound_and_vga, about):
        part(walk)
    walk.go("Close Menu").user.press("RETURN")
    walk.used.add(walk.cursor)
    walk.user.do("history", shell.labels["OSM_NEW_GAME"]).wait(5000)            # the drives write their data, the Shell the settings
    results = walk.run(card)

    trace, numbers = walk.trace, [shell.labels["M2M$FLT_" + name] for name in FILTERS.values()]
    pulse = [event.split() for event in trace.of("BIT")]
    saved = card.read(settings)
    # The file has a 0 for lines that hold no setting
    wanted = [0 if walk.kind(i) in ("drive", "ROM") else walk.selected[i] for i in range(len(walk.lines))] + walk.selected[len(walk.lines):]
    return walk, results + [
        compare("the lines that are selected at the first start", DEFAULTS, defaults),
        compare("the clock never shows zeros", 0, times(walk.trace).count(0)),
        compare("the user has selected each line", [], [walk.lines[i][0] for i in walk.missing()]),
        compare("\"New game\" was on once, for at least a millisecond", ["1", "0", True],
                [pulse[0][2], pulse[1][2], int(pulse[1][3]) - int(pulse[0][3]) >= 1000] if len(pulse) == 2 else pulse),
        compare("each filter has its number", ["R8 %04X" % number for number in numbers], trace.of("R8")),
        compare("the RAM of the paddle, after the refused files and with the right one", [[0] * 100, list(range(1, 101))],
                [[int(word, 16) for word in event.split()[3:]] for event in trace.of("MEMORY")]),
        compare("the walk came to the point where the Shell saves the settings", True, saved[:1] != b"\xFF"),      # as in test()
        compare("the settings file", wanted, list(saved[:len(wanted)])),
        compare("the remembered disk image", b"/m2m/one.d64", saved[len(wanted):].split(b"\0")[0]),
        compare("the ROM and the disk images", ["MOUNT DRIVE 2", "MOUNT DRIVE 1", "MOUNT DRIVE 0"],
                [event[:13] for event in trace.of("MOUNT")]),
    ]


def second_session(shell, card, before):
    """The core starts again: each selection is the saved one, and drive X has its image again."""
    lines = before.lines
    walk = Walk(shell, selected=before.selected)
    drive_x = next(i for i in range(len(lines)) if walk.kind(i) == "drive")
    for i in range(len(lines)):
        if walk.kind(i) in ("drive", "ROM"):
            walk.selected[i] = int(i == drive_x)
    walk.files[drive_x] = "one.d64"
    walk.user.at(shell.labels["M2M$SET_FILTER"], "r8").press("SPACE", "HELP")
    walk.look("the menu after the second start")
    for i in range(len(lines)):
        if walk.kind(i) == "open" and not lines[i][0].startswith(" Filter"):
            walk.enter(lines[i][0].strip())
            if lines[i][0].startswith(" HDMI"):
                walk.enter("Filter: %s").back("RUNSTOP")
            walk.back("RUNSTOP")
    walk.user.press("HELP")
    results = walk.run(card)
    selected = next(FILTERS[line] for i, (line, _) in enumerate(lines) if line in FILTERS and walk.selected[i])
    return results + [compare("the filter comes back", ["R8 %04X" % shell.labels["M2M$FLT_" + selected]], walk.trace.of("R8"))]


def clock_and_keys(shell, card):
    """The time in the first line, and the keys F11 to F14 while the menu is closed."""
    user = User().press("SPACE", "HELP").screen().wait(13000).screen()          # over the full hour
    user.press("HELP").wait(3000).press("HELP").screen()
    user.press("HELP", "HELP").screen().press("HELP", "HELP").screen().press("HELP")        # also within the same second
    messages = ["HDMI zoom-in: on", "Volume: 95%", "Volume: 100%", "Volume: 100%"]
    for key in ("F11", "F13", "SHIFT+F13", "SHIFT+F13"):
        user.press(key).screen().settings().wait(1500)
    user.press("F13", hold=6000).screen().settings().wait(1500)                 # the key repeats
    user.press("SHIFT+F13").screen().settings()
    trace = shell.run(user, card=card)
    first, later, again, at_once, twice = times(trace)
    volumes = [[i for i in range(21) if bits[shell.labels["OSM_VOLUME_100"] + i]] for bits in trace.settings]
    return [
        compare("the clock in the menu goes on, over the full hour", [True, True, True],
                [first < 13 * 3600 <= later, 12 <= later - first <= 14, 3 <= again - later <= 5]),
        compare("the time is there at once when the menu opens again", [True, True], [0 <= at_once - again <= 2, 0 <= twice - at_once <= 2]),
        compare("the messages of the keys F11, F13 and F14", messages + ["Volume: 0%", "Volume: 5%"],
                [screen.lines[0].strip() if screen else "" for screen in trace.screens[5:]]),
        compare("the lines of the volume", [[0], [1], [0], [0], [20], [19]], volumes),
        compare("F11 switches the zoom", [1] * 6, [bits[shell.labels["OSM_HDMI_ZOOM"]] for bits in trace.settings]),
    ]


def test():
    with Shell() as shell:
        settings = settings_path(shell.read("config.vhd"))
        fat = new_card()
        fat.add_file(settings, b"\xFF" * (shell.number("OPTM_SIZE") + shell.number("OPTM_FLAGS") + 256 * shell.number("RMB_FILES")))
        card = Card(fat)
        walk, results = first_session(shell, card, settings)
        return results + second_session(shell, card, walk) + clock_and_keys(shell, Card(new_card()))


if __name__ == "__main__":
    report(test)
