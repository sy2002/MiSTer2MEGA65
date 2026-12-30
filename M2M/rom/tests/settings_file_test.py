#!/usr/bin/env python3
"""Test of the settings file on the SD card, with settings that have no menu line.

The complete firmware runs in the emulator (shell_emu.py) with a small menu and
three flags (OPTM_FLAGS in config.vhd). The key F9 switches one of them, F11
switches a menu line, and the core sets the last flag when the user selects this
line in the menu. The test compares the file on the card with the settings,
starts the core again with the same card, and tries files that are wrong.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import subprocess

from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, LINE, ROM, ROM_DEVICES, SELECTED, SINGLE, START, Card, Core, Shell, User
from testbed import compare, report

NEW = 0xFF
SAVED = "successfully stored"                           # message of ROSM_SAVE on the serial console
MENU = [
    (" One", 1 | START),
    (" Two", 1 | SELECTED),
    ("", LINE),
    (" Drive:%s", DRIVE | 2),
    (" Switch", SINGLE | 3, "SWITCH"),
    (" ROM:%s", ROM | 4),
    (" Close Menu", CLOSE),
]
FLAGS = "FIRST", "KEY", "LAST"

# F9 and F11 change a setting and save it later, as shortcut_keys.asm does
KEYS = """ SYSCALL(enter, 1)
                CMP     2, R8
                RBRA    TB_F11, Z
                MOVE    OPTM_ICOUNT, R8
                MOVE    @R8, R8
                ADD     OPTM_FLAG_KEY, R8
                RBRA    TB_SWITCH, 1
TB_F11          MOVE    OSM_SWITCH, R8
TB_SWITCH       RSUB    M2M$GET_SETTING, 1
                XOR     1, R9
                RSUB    M2M$SET_SETTING, 1
                RSUB    SC$SAVE_LATER, 1
                AND     0xFFFB, SR
                SYSCALL(leave, 1)
                RET"""
# The line "Switch" sets the flag LAST, on and off
SELECTED_LINE = """ SYSCALL(enter, 1)
                CMP     3, R8
                RBRA    TB_POST_RET, !Z
                MOVE    OPTM_ICOUNT, R8
                MOVE    @R8, R8
                ADD     OPTM_FLAG_LAST, R8
                MOVE    1, R9
                RSUB    M2M$SET_SETTING, 1
TB_POST_RET     SYSCALL(leave, 1)
                XOR     R8, R8
                XOR     R9, R9
                RET"""


def card_with(data):
    fat = Fat32()
    fat.add_file("/one.d64", b"1" * 1024)
    if data is not None:
        fat.add_file("/settings", bytes(data))
    return Card(fat)


def test():
    results = []
    with Shell(Core(MENU, flags=FLAGS, drives=1, roms=1, callbacks={"SC_KEY": KEYS, "OSM_SEL_POST": SELECTED_LINE})) as shell:
        lines, flag, switch = len(MENU), shell.line("KEY"), shell.line("SWITCH")
        size = lines + len(FLAGS)
        tools = os.path.join(shell.folder, "M2M", "tools")
        subprocess.run(["bash", "make_config.sh", "new.cfg", "auto"], cwd=tools, check=True)
        with open(os.path.join(tools, "new.cfg"), "rb") as f:
            fresh = f.read()
        results.append(compare("make_config.sh makes %d bytes" % size, [NEW] * size, list(fresh)))

        def session(card, *keys):
            """Return the settings at the start and at the end, and the trace."""
            user = User().settings()
            for key in keys:
                user.wait(4000) if key == "WAIT" else user.press(key)
            trace = shell.run(user.settings(), card=card, roms=[ROM_DEVICES])
            return [bits[:size] for bits in trace.settings] + [trace]

        changed = lambda a, b: [i for i in range(size) if a[i] != b[i]]
        content = lambda card: list(card.read("/settings"))

        # A new file: the default settings, no flag is set. F9 saves after a while.
        card = card_with(fresh)
        default, after, _ = session(card, "F9", "WAIT")
        results += [
            compare("a new file: Two is selected, no flag is set", [0, 1] + [0] * (size - 2), default),
            compare("F9 switches one flag", [flag], changed(default, after)),
            compare("the file has all settings", after, content(card)),
        ]

        # The next start: the flag is still there. F9 and F11 switch both kinds of settings.
        start, end, _ = session(card, "F9", "F11", "WAIT")
        results += [
            compare("the next start has the same settings", after, start),
            compare("a menu line and the flag change", [switch, flag], changed(start, end)),
            compare("the file has both", end, content(card)),
        ]

        # Closing the menu compares the settings with the ones from before: a flag counts, a mount and a
        # load do not. The file alone does not tell: a needless saving writes the same bytes again.
        start, end, _ = session(card, "HELP", "DOWN", "DOWN", "DOWN", "RETURN", "RETURN", "HELP", "WAIT")
        results.append(compare("a flag that changes alone is saved", [[shell.line("LAST")], end], [changed(start, end), content(card)]))
        before = content(card)
        load = ["DOWN", "DOWN", "RETURN", "RETURN", "HELP", "WAIT"]
        start, end, trace = session(card, "HELP", "DOWN", "DOWN", "RETURN", "RETURN", *load)
        files = [MENU.index(line) for line in MENU if "%s" in line[0]]
        results.append(compare("a mount and a load alone are not saved", [files, 0, before],
                               [changed(start, end), trace.console.count(SAVED), content(card)]))
        start, end, _ = session(card, "HELP", "DOWN", "DOWN", "RETURN", "RETURN", "DOWN", "RETURN", "UP", *load)
        results.append(compare("a menu line is saved, the mount and the load are not",
                               [0 if i in files else bit for i, bit in enumerate(end)], content(card)))

        # Files that do not fit: default settings, and nobody writes into them
        for what, data in (("without the flags", [0] * lines), ("one byte too long", [0] * (size + 1)), ("no file", None)):
            card = card_with(data)
            start, _, _ = session(card, "F9", "WAIT")
            results.append(compare(what + ": default settings", default, start))
            if data:
                results.append(compare(what + ": it stays as it is", data, content(card)))

        # A wrong value in the byte of a flag stops the core, like in every other byte
        trace = session(card_with([0] * flag + [2] + [0] * (size - flag - 1)))[-1]
        results.append(compare("a wrong value", [True, "MONITOR"], ["Illegal config value" in trace.console, trace.end]))
    return results


if __name__ == "__main__":
    report(test)
