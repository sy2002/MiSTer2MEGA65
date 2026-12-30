#!/usr/bin/env python3
"""Do the two stacks of the Shell have enough room?

The hardware does not say when a stack is full. The general stack runs over the
end of the heap that holds the list of a folder, and the stack of the file browser
runs over the return addresses of the main loop: the Shell then starts again when
the menu closes. This test reads the sizes at the end of CORE/m2m-rom/m2m-rom.asm
from the listing and checks two things, for the firmware in ROM and for the one
that runs in RAM:

  layout  heaps, stacks and variables fit into the RAM, so that each stack
          really has the words that STACK_SIZE and B_STACK_SIZE promise
  depth   the deepest chains of calls leave MARGIN words

The deepest chains open a file or a folder with a name of 255 characters, the
longest that FAT32 allows. FAT32$CD_OR_OF copies the path onto the stack (every
folder of the path costs its length plus two words) and reserves a directory
handle and a directory entry there, and FAT32$DIR_LIST collects a long name on
the stack, 13 words for each of its 20 entries.

  load     a line of the menu loads a file: OPTM_RUN reserves a word per menu
           line, and FAT32$FILE_OPEN gets a name of 255 characters
  restore  a remembered file lies 126 folders deep (remember.asm)
  redraw   the menu is drawn again below OPTM_RUN: two words per menu line
  browse   on the stack of the file browser: it opens a folder whose name has
           255 characters

The numbers *_REST are the words of a chain that depend neither on the menu nor
on the name. The test runs the first two and the last chain with the complete
firmware (shell_emu.py) and stops if one of them has become deeper.

If a callback of your core opens a file or needs much of the stack, add it here.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, SINGLE, START, Card, Core, Shell, User
from testbed import compare, report

MARGIN = 64
LONGEST = 255                           # characters of a name or of a path
LONG_NAME = 20 * 13                     # FAT32$DIR_LIST: a name of 255 characters
FOLDERS = 126                           # as many as fit into a path of 255 characters
LOAD_REST = 26
RESTORE_REST = 15
REDRAW_REST = 51
BROWSE_REST = 10

MENU = [
    (" A:%s", DRIVE | START | 1),
    (" B:%s", DRIVE | 2),
    (" Keep", SINGLE | 3, "KEEP"),
    (" Close Menu", CLOSE),
]
CODE = """
RMB_SLOT        XOR     R8, R8
                XOR     R9, R9
                MOVE    OSM_KEEP, R10
                MOVE    1, R11
                MOVE    1, R12
                RET
RMB_SLOT_TEXT   RET
"""
PRESS_A = """ MOVE    R8, @--SP                       ; every key opens the browser of drive A
                MOVE    1, R8
                RSUB    SC$PRESS, 1
                MOVE    @SP++, R8
                AND     0xFFFB, SR
                RET"""


def chains(labels, lines):
    """The deepest chains: the ones of the general stack, and the one of the file browser."""
    frames = labels["FAT32$FDH_STRUCT_SIZE"] + labels["FAT32$DE_STRUCT_SIZE"] + LONG_NAME
    general = {"load": LOAD_REST + lines + LONGEST + 2 + frames, "redraw": REDRAW_REST + 2 * lines}
    if labels.get("RMB_FILES", 0):
        general["restore"] = RESTORE_REST + FOLDERS * 3 + frames
    return general, BROWSE_REST + LONGEST + 2 + frames


def check(build, labels, lines, start):
    """Compare the sizes with the need. start is the first address of the stack."""
    heap_end = labels["HEAP"] + labels["MENU_HEAP_SIZE"] + labels["HEAP_SIZE"]
    browser = labels["B_STACK_SIZE"]
    general = labels["STACK_SIZE"] - browser
    chain, browse = chains(labels, lines)
    name, deepest = max(chain.items(), key=lambda item: item[1])
    left = start - 2 - labels["STACK_SIZE"] - heap_end      # START_SHELL pushes two words first
    print("     %s: %d words of RAM are free, general stack: %d of %d (%s), stack of the file browser: %d of %d"
          % (build, left, deepest, general, name, browse, browser))
    problems = []
    if left < 0:
        problems.append("the RAM is too small by %d words: make HEAP_SIZE smaller" % -left)
    if general - deepest < MARGIN:
        problems.append("the general stack needs %d words more: make STACK_SIZE larger and HEAP_SIZE smaller"
                        % (deepest + MARGIN - general))
    if browser - browse < MARGIN:
        problems.append("the file browser needs %d words more: make B_STACK_SIZE and STACK_SIZE larger and HEAP_SIZE smaller"
                        % (browse + MARGIN - browser))
    return problems


def this_core():
    """The core in CORE/, and the same numbers with a mistake each."""
    results = []
    with Shell() as shell:
        lines, labels, start = shell.number("OPTM_SIZE"), shell.labels, shell.stack_start
        results.append(compare("the firmware in ROM", [], check("ROM", labels, lines, start)))

        # The firmware in RAM runs on the stack of the Monitor, whose variables lie at 0xFEE0
        source = shell.read("m2m-rom.asm")
        with open(shell.path("m2m-rom.asm"), "w") as f:
            f.write(re.sub(r"^#define RELEASE\s*$", "", source, flags=re.M))
        shell.build_firmware()
        results.append(compare("the firmware in RAM", [], check("RAM", dict(shell.labels, RMB_FILES=0), lines, start)))

    chain, browse = chains(labels, lines)
    general = labels["STACK_SIZE"] - labels["B_STACK_SIZE"]
    free = start - 2 - labels["STACK_SIZE"] - labels["HEAP"] - labels["MENU_HEAP_SIZE"] - labels["HEAP_SIZE"]
    print("     and now with mistakes:")
    for what, wrong, count in (
            ("one variable too many", dict(labels, HEAP=labels["HEAP"] + free + 1), lines),
            ("a general stack that is too small", dict(labels, STACK_SIZE=labels["B_STACK_SIZE"] + max(chain.values()) + MARGIN - 1), lines),
            ("a stack of the browser that is too small", dict(labels, B_STACK_SIZE=browse + MARGIN - 1, STACK_SIZE=general + browse + MARGIN - 1), lines),
            ("a menu that is too large", labels, lines + general - chain["load"] - MARGIN + 1)):
        results.append(compare(what, 1, len(check("ROM", wrong, count, start))))
    return results


def measure():
    """Run the deepest chains and compare them with the numbers in this file."""
    name = "a very long name " * 14
    file, folder = name + "of a file.d64", name + "of a folder" + "x" * 6
    assert len(folder) == LONGEST and len(file) <= LONGEST and len("/a" * (FOLDERS + 1) + "/x") > LONGEST
    file = file.replace(".d64", "x" * (LONGEST - len(file)) + ".d64")
    deep = "/a" * FOLDERS + "/x"
    fat = Fat32()
    for path in ("/" + file, "/" + folder + "/one.d64", deep):
        fat.add_file(path, b"1" * 512)
    size = len(MENU) + 256
    fat.add_file("/settings", bytes([0, 0, 1, 0]) + deep.encode().ljust(256, b"\0"))
    card = Card(fat)
    empty = Fat32()
    empty.add_file("/" + file, b"1" * 512)
    empty.add_file("/" + folder + "/one.d64", b"1" * 512)
    empty.add_file("/settings", b"\xFF" * size)

    core = Core(MENU, drives=2, callbacks={"SC_KEY": PRESS_A}, code=CODE, settings={"RMB_FILES": 1})
    with Shell(core) as shell:
        chain, browse = chains(shell.labels, len(MENU))
        used = lambda trace: shell.browser_stack - trace.stack
        idle = shell.run(User(), card=card)                                         # the restore at the start
        load = shell.run(User().press("F9", "DOWN", "RETURN"), card=Card(empty))    # the file behind the folder
        # another drive makes the browser start again, two words deeper
        user = User().press("HELP", "RETURN", "RUNSTOP", "DOWN", "RETURN", "RETURN").screen()
        folder_opened = shell.run(user, card=Card(empty))
        browser = shell.stack_start - 2 - folder_opened.browser_stack

    print("     measured: restore %d words, load %d, browse %d" % (used(idle), used(load), browser))
    return [
        compare("the files were mounted", [1, 1, "one.d64"],
                [len(idle.of("MOUNT")), len(load.of("MOUNT")), folder_opened.screens[0].lines[1]]),
        compare("restore: %d words as calculated" % chain["restore"], chain["restore"], used(idle)),
        # what a core does in SC_KEY before it calls the Shell differs by some words
        compare("load: not more than the %d words that we calculate, but close to it" % chain["load"], True,
                0 <= chain["load"] - used(load) < 16),
        compare("browse: %d words as calculated" % browse, browse, browser),
    ]


if __name__ == "__main__":
    report(lambda: this_core() + measure())
