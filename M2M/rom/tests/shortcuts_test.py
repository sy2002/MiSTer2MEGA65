#!/usr/bin/env python3
"""Test of the keyboard shortcuts (../shortcuts.asm).

shortcuts_test.asm plays the events that stand here: it presses F9 to F14, lets
time pass, selects menu lines without showing the menu, and opens the menu in
between. The class Shell plays the same events and says what has to happen. The
menu engine is the real one, and its model is the class Session of
menu_model.py.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from menu_model import (DRIVES, KEY_CLOSE, KEY_DOWN, KEY_FIRST, KEY_LAST, KEY_SELECT, KEY_UP, QUIT, SINGLE, Menu,
                        Session, items, source, words)
from testbed import HERE, TestbedError, compare, report, run

# Registers of the hardware that the test program replaces by variables
REGISTERS = {r"IO\$CYC_MID": "TB_TIME", r"M2M\$KEYBOARD": "TB_KEYBOARD", r"M2M\$CSR(?!\w)": "TB_CSR",
             r"M2M\$OSM_XY": "TB_OSM_XY", r"M2M\$OSM_DXDY": "TB_OSM_DXDY"}

# Bits of the control register and of the keyboard, see ../sysdef.asm
CSR_PAUSE, CSR_OSM, CSR_KBD_JOY = 0x0002, 0x0004, 0x0038
F1, HELP, F9, F11, F13, SHIFT = 0x0100, 0x0080, 0x0400, 0x0800, 0x1000, 0x2000
NO_KEY = 0xFFFF

SCREEN_WIDTH, SCREEN_HEIGHT = 45, 36

# Time is counted with 50 MHz / 65536 = 763 Hz
SECOND = 763
TOAST = SECOND                      # a message is visible for one second
SAVE = 3 * SECOND                   # settings are saved after three seconds
REPEAT_FIRST, REPEAT_NEXT = 381, 115    # 0.5 seconds, then 0.15

REPEATS = [0, 0, 0, 0, 1, 1]        # the actions of F13 and F14 repeat

# The menu, and in front of "Close Menu" a line that opens a help page
HELP_GROUP = 18
LINES = list(zip(DRIVES.texts, DRIVES.groups, DRIVES.selected, DRIVES.depends))
MENU = Menu(LINES[:-1] + [(" Help", SINGLE | HELP_GROUP)] + LINES[-1:], start=DRIVES.start)
HELP_LINE = MENU.find(" Help")


class HelpSession(Session):
    """The core shows a help page (HANDLE_HELP), then the line is off again. The
    menu is drawn again if it was visible."""
    visible = False

    def select(self, key):
        line = self.cursor
        closed = super().select(key)
        if line == HELP_LINE:
            self.selected[line] = 0
            self.trace.append("PAGE")
            if self.visible:
                self.show()
                self.trace.append("ON")
        return closed


def code():
    """shortcuts.asm and the end of HELP_MENU with the replaced registers."""
    with open(HERE + "/../shortcuts.asm") as f:
        text = f.read()
    with open(HERE + "/../options.asm") as f:
        end = re.findall(r"^_HLP_HEAP2_OK .*?^ +RET\n", f.read(), re.M | re.S)
    if len(end) != 1:
        raise TestbedError("options.asm: the end of HELP_MENU is not where it was")
    text += end[0]
    for register, variable in REGISTERS.items():
        text = re.sub(register, variable, text)
    return text


class Shell:
    """Knows what has to happen, and collects the events for the test program."""

    def __init__(self):
        self.menu = HelpSession(MENU)
        self.menu.trace = []
        self.selected = MENU.start
        self.events, self.trace = [], []
        self.time, self.keyboard = 0, NO_KEY
        self.csr, self.window = CSR_KBD_JOY, (0, 0)
        self.message = None         # time when the message was shown
        self.save = None            # time of the last change
        self.unsaved = self.browser = False
        self.held = None            # key, function, time, waiting time
        self.key_was_read = True

    # What the test program prints

    def out(self, name, *numbers):
        self.trace.append(" ".join([name] + ["%04X" % (n & 0xFFFF) for n in numbers]))

    def event(self, routine, *arguments, texts=()):
        """The second text comes first, and the program gets its address."""
        number = len(self.events) + 1
        lines = words("EVENT_%d" % number, [routine] + ["TEXT_%d" % number] * (len(texts) - 1) + list(arguments))
        for text in texts[::-1]:
            lines.append('                .ASCII_W "%s"' % text)
        if len(texts) == 2:
            lines.insert(-1, "TEXT_%d" % number)
        self.events.append(lines)
        self.out("EVENT", number)

    def state(self):
        self.out("STATE", self.csr, *self.window)

    def on(self):
        self.csr |= CSR_OSM
        self.out("ON")

    def off(self):
        self.csr &= ~CSR_OSM
        self.out("OFF")

    # Messages

    def show(self, text):
        width = min(len(text), 47, SCREEN_WIDTH - 4)
        x, y = (SCREEN_WIDTH - width - 4) // 2, SCREEN_HEIGHT - 4
        self.out("CLEAR")
        self.out("FRAME", x, y, width + 4, 3)
        self.out("TEXT", x + 2, y + 1)
        self.trace[-1] += "|%s|" % text[:width]
        self.window = x << 8 | y, width + 4 << 8 | 3
        self.csr |= CSR_OSM
        self.message = self.time

    def hide(self):
        if self.message is not None:
            self.message = None
            self.off()

    # Menu sessions

    def session(self, action):
        self.hide()
        self.key_was_read = False
        self.out("HELP", 1)
        self.csr = self.csr & ~CSR_KBD_JOY | CSR_PAUSE
        self.out("REMEMBER")
        result = action()
        self.off()
        self.out("SAVE", 0)
        if self.key_was_read:
            self.out("WAIT")
        self.csr = self.csr & ~CSR_PAUSE | CSR_KBD_JOY
        return result

    def played(self):
        """Take over what the model of the menu has written down."""
        for line in self.menu.trace:
            kind, _, rest = line.partition(" ")
            if kind == "S":
                self.trace.append("SELECT " + " ".join(re.findall(r"=(\w+)", rest)))
                self.key_was_read = self.key_was_read or self.browser
            elif kind == "W":
                self.trace.append("DRAW " + rest[2:6])
            elif kind == "K":
                self.trace.append("MENU %s %s" % (rest[2:6], rest[9:13]))
            elif kind == "PAGE":
                self.out("WINDOW")
                self.out("PAGE")
                self.out("SPACE")
                self.off()
                self.key_was_read = True
            elif kind == "ON":
                self.on()
        self.menu.trace = []

    def choose(self, group):
        """Return on the first line of the group, but only if it is visible in the
        main menu."""
        line = next((i for i, word in enumerate(MENU.groups) if word & 0xFF == group), None)
        if line is None:
            return 0
        level, self.menu.level = self.menu.level, 0
        done = bool(self.menu.structure()["words"][line] & 0x8000)
        if done:
            self.menu.cursor = line
            self.menu.select(KEY_SELECT)
            self.played()
        self.menu.level = level
        return int(done)

    # Events

    def main(self, time, key=0, held=NO_KEY):
        """A pass of the main loop: a new key, and all keys that are held."""
        self.event("EV_MAIN", time, held, key)
        self.time, self.keyboard = time, held
        if key == HELP:
            self.hide()
            self.held = None
        if self.message is not None and (time - self.message) % 0x10000 >= TOAST:
            self.hide()
        if self.save is not None and (time - self.save) % 0x10000 >= SAVE:
            self.out("SAVE", 1)
            self.save = time if self.unsaved else None
        if self.held:
            old, function, last, delay = self.held
            if held & old:
                self.held = None
            elif (time - last) % 0x10000 >= delay:
                self.out("KEY", function)
                self.held = old, function, time, REPEAT_NEXT
        if key in (F9, F11, F13):
            function = [F9, F11, F13].index(key) * 2 + (0 if held & SHIFT else 1)
            self.out("KEY", function)
            self.held = (key, function, time, REPEAT_FIRST) if REPEATS[function] else None
        self.state()

    def press(self, group):
        self.event("EV_PRESS", group)
        self.out("RESULT", self.session(lambda: self.choose(group)))
        self.state()

    def set(self, text):
        """The session does not run the menu engine, but calls OPTM_SET."""
        line = MENU.find(text)
        self.event("EV_SET", line)

        def action():
            self.menu.force(line, 1)
            self.menu.trace = []
            return 0xFFFF if old == line else old   # the line that was selected before
        old = [i for i in range(len(MENU.groups)) if MENU.groups[i] & 0xFF == MENU.groups[line] & 0xFF
               and self.menu.selected[i]][0]
        self.out("RESULT", self.session(action))
        self.state()

    def help(self, *keys):
        """The user opens the menu and presses these keys in there."""
        self.event("EV_HELP", *keys)
        self.out("HELP", 0)
        self.csr = self.csr & ~CSR_KBD_JOY | CSR_PAUSE
        self.out("REMEMBER")
        self.menu.show()
        self.played()
        self.on()
        self.menu.cursor = self.selected
        self.menu.skip_hidden()
        self.menu.visible = True
        self.menu.press(*keys)
        self.menu.visible = False
        self.played()
        self.off()
        self.out("SAVE", 0)
        closed = MENU.groups[self.menu.cursor] == QUIT
        self.selected = MENU.start if closed else self.menu.cursor
        self.out("WAIT")
        self.csr = self.csr & ~CSR_PAUSE | CSR_KBD_JOY
        self.state()

    def toast(self, *texts):
        self.event("EV_TOAST" if len(texts) == 1 else "EV_TOAST2", texts=texts)
        self.show("".join(texts))
        self.state()

    def save_later(self):
        self.event("EV_SAVE_LATER")
        self.save = self.time
        self.state()

    def poke(self, variable, value):
        self.event("EV_POKE", variable, value)
        self.state()

    def drive_is_unsaved(self, value):
        self.unsaved = value
        self.poke("TB_UNSAVED", int(value))

    def browser_opens(self, value):
        self.browser = value
        self.poke("TB_BROWSER", int(value))


def keys():
    s = Shell()
    for key in (F9, F11, F13, F1, SHIFT, 0):
        s.main(100, key, NO_KEY & ~key)
        s.main(100, key, NO_KEY & ~key & ~SHIFT)
    return s


def repeat():
    """The action repeats while the key is held down."""
    s = Shell()
    s.main(1000, F13, NO_KEY & ~F13)
    s.main(1000 + REPEAT_FIRST - 1, 0, NO_KEY & ~F13)
    s.main(1000 + REPEAT_FIRST, 0, NO_KEY & ~F13)
    s.main(1000 + REPEAT_FIRST + REPEAT_NEXT - 1, 0, NO_KEY & ~F13)
    s.main(1000 + REPEAT_FIRST + REPEAT_NEXT, 0, NO_KEY & ~F13 & ~SHIFT)    # Shift does not matter any more
    s.main(9000, 0, NO_KEY)                                                 # released
    s.main(9500, 0, NO_KEY & ~F13)
    s.main(65500, F13, NO_KEY & ~F13 & ~SHIFT)                              # F14, and the clock wraps around
    s.main(65535, 0, NO_KEY & ~F13)
    s.main(65500 + REPEAT_FIRST - 65536, 0, NO_KEY & ~F13)
    s.main(500, F9, NO_KEY & ~F13 & ~F9)                                    # another key ends it
    s.main(2000, 0, NO_KEY & ~F13 & ~F9)
    s.main(3000, F13, NO_KEY & ~F13)
    s.main(3001, HELP, NO_KEY & ~F13 & ~HELP)                               # and so does Help
    s.main(4000, 0, NO_KEY & ~F13)
    return s


def messages():
    s = Shell()
    s.toast("Hi")
    s.main(TOAST - 1)
    s.main(TOAST)
    s.main(5000)
    s.toast("Volume: ", "95%")
    s.main(5000 + TOAST - 1)
    s.toast("a new message starts the time again")
    s.main(5000 + TOAST)
    s.main(5000 + 2 * TOAST - 1)
    s.main(65000)
    s.toast("the clock wraps around")
    s.main(65000 + TOAST - 65536 - 1)
    s.main(65000 + TOAST - 65536)
    s.toast("Help removes the message")
    s.main(300, HELP, NO_KEY & ~HELP)
    s.toast("x" * (SCREEN_WIDTH - 4))
    s.toast("x" * (SCREEN_WIDTH - 3))                                       # too long for the screen
    s.toast("too long for the buffer ", "0123456789" * 4)
    s.toast("")
    return s


def saving():
    s = Shell()
    s.save_later()
    s.main(SAVE - 1)
    s.save_later()                                                          # one more change
    s.main(SAVE)
    s.main(2 * SAVE - 2)
    s.main(2 * SAVE - 1)
    s.main(3 * SAVE)                                                        # only once
    s.drive_is_unsaved(1)
    s.save_later()
    s.main(4 * SAVE)                                                        # tries again
    s.main(5 * SAVE - 1)
    s.main(5 * SAVE)
    s.drive_is_unsaved(0)
    s.main(6 * SAVE)
    s.main(7 * SAVE)
    s.help(KEY_CLOSE)                                                       # saves as always
    return s


def select():
    """Select menu lines without the menu."""
    s = Shell()
    s.press(13)                                     # a switch: on, which shows some lines
    s.press(14)                                     # selected already
    s.press(13)                                     # off
    s.press(14)                                     # now hidden
    s.press(10)                                     # in a submenu
    s.press(99)                                     # there is no such group
    s.browser_opens(1)
    s.press(13)                                     # reads a key of the user: wait
    s.press(14)                                     # no key: do not wait
    s.browser_opens(0)
    s.press(13)
    s.toast("goes away when a session starts")
    s.press(13)
    s.main(TOAST)
    s.press(HELP_GROUP)                             # a help page: only the page is visible, and wait
    s.press(13)
    s.press(HELP_GROUP)
    s.help(KEY_LAST, KEY_UP, KEY_SELECT, KEY_CLOSE)     # from the menu: the menu comes back
    return s


def between():
    """The place of the user in the menu stays as it is."""
    s = Shell()
    s.press(13)                                     # before the menu was ever open
    s.help(KEY_SELECT, KEY_DOWN, KEY_CLOSE)         # close it in a submenu
    s.press(13)
    s.help(KEY_DOWN, KEY_CLOSE)
    s.set(" Two drives")                            # without the menu engine
    s.set(" Two drives")
    s.help(KEY_FIRST, KEY_DOWN, KEY_SELECT, KEY_LAST, KEY_SELECT, KEY_LAST, KEY_SELECT)
    s.browser_opens(1)
    s.press(13)
    s.help(KEY_CLOSE)
    s.press(14)
    return s


SCRIPTS = [keys, repeat, messages, saving, select, between]


def test():
    results = []
    for script in SCRIPTS:
        shell = script()
        lines = items("ITEMS", MENU.texts) + words("GROUPS", MENU.groups) + words("STATE", MENU.selected)
        lines += words("DEPS", MENU.depends)
        lines += ["MENU_SIZE       .EQU    %d" % len(MENU.groups), "START_LINE      .EQU    %d" % MENU.start]
        lines += words("SC_REPEATS", REPEATS) + ["HELP_LINE       .EQU    %d" % HELP_LINE]
        lines += words("EVENTS", ["EVENT_%d" % (i + 1) for i in range(len(shell.events))], [0])
        lines += sum(shell.events, [])
        got = run("shortcuts_test", files={"shortcuts_code.asm": code(), "shortcuts_events.asm": source(lines)})
        results.append(compare("%s: %d events" % (script.__name__, len(shell.events)), shell.trace, got))
    return results


if __name__ == "__main__":
    report(test)
