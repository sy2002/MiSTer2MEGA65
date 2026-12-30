#!/usr/bin/env python3
"""Does the menu of the core fit into MENU_HEAP_SIZE?

HELP_MENU (../options.asm) copies the menu of CORE/vhdl/config.vhd to the heap
in front of the one of the file browser. When there is not enough room, the
Shell stops with an error, but only when the user opens the menu for the first
time. This script does the same calculation with the VHDL files, and it checks
that HEAP_SIZE in CORE/m2m-rom/m2m-rom.asm got smaller when MENU_HEAP_SIZE got
larger. It prints the numbers.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import sys

from testbed import HERE

ROOT = os.path.join(HERE, "..", "..", "..")
WINDOW = 4096           # QNICE reads the text of the menu through this window
FRAME = 2


class HeapError(Exception):
    pass


def read(name):
    with open(os.path.join(ROOT, name), encoding="latin-1") as f:
        return f.read()


def find(pattern, text, what):
    found = re.findall(pattern, text, re.M | re.S | re.I)
    if len(found) != 1:
        raise HeapError("%s is there %d times" % (what, len(found)))
    return found[0]


def without_comments(text):
    """A text of the menu can contain two dashes, too: they do not start a comment."""
    return re.sub(r'("[^"\n]*")|--.*', lambda m: m.group(1) or "", text)


def vhdl_number(name, text):
    return int(find(r"^\s*constant\s+%s\s*:[^=]*:=\s*(\d+)\s*;" % name, text, name))


def submenus(config):
    """The number of lines that open a submenu: they have the flag and no menu group."""
    names = {name.upper(): int(value, 16) if value_16 else int(value_10)
             for name, value_16, value, value_10 in
             re.findall(r"^\s*constant\s+(OPTM_G_\w+)\s*:[^=]*:=\s*(?:(16#)([0-9A-F]+)#|(\d+))\s*;", config, re.M | re.I)}
    body = find(r"constant\s+OPTM_GROUPS\s*:.*?:=\s*\((.*?)\)\s*;", config, "OPTM_GROUPS")
    count = 0
    for line in re.sub(r"OPTM_DEP2?\s*\([^)]*\)", "0", body, flags=re.I).split(","):
        if "OPTM_G_SUBMENU" in line.upper():
            count += all(names[word] & 0xFF == 0 for word in re.findall(r"OPTM_G_\w+", line.upper()))
    return count


def check(config, globals_vhd, firmware, menu):
    """Return the lines of the report. Raise HeapError if something does not fit."""
    config, globals_vhd = without_comments(config), without_comments(globals_vhd)
    items = find(r'constant\s+OPTM_ITEMS\s*:\s*string\s*:=((?:"[^"]*"|[^";])*);', config, "OPTM_ITEMS")
    items = "".join(re.findall(r'"([^"]*)"', items))
    size = vhdl_number("OPTM_SIZE", config)
    record = int(find(r"^OPTM_STRUCTSIZE\s+\.EQU\s+(\d+)", menu, "OPTM_STRUCTSIZE"))
    # Behind the record: the text with its end, four words per line, one spare word
    menu_words = record + len(items) + 1 + 4 * size + 1
    # Two texts per drive: the one of its line, and the one that <Saving> replaces
    texts = 2 * vhdl_number("C_VDNUM", globals_vhd) + submenus(config) + vhdl_number("C_CRTROMS_MAN_NUM", globals_vhd)
    text_words = texts * (vhdl_number("OPTM_DX", config) + FRAME)
    heap = int(find(r"^MENU_HEAP_SIZE\s+\.EQU\s+(\d+)", firmware, "MENU_HEAP_SIZE"))
    free = heap - menu_words - text_words
    report = ["%5d words: the menu with %d lines and %d characters" % (menu_words, size, len(items)),
              "%5d words: %d texts for the lines with %%s" % (text_words, texts),
              "%5d words: MENU_HEAP_SIZE, %d are free" % (heap, free)]
    if free < 0:
        raise HeapError("MENU_HEAP_SIZE has %d words, the menu needs %d" % (heap, heap - free))
    if len(items) >= WINDOW:
        raise HeapError("OPTM_ITEMS has %d characters, the maximum is %d" % (len(items), WINDOW - 1))

    # HEAP_SIZE with its calculation in the comment: "; 29696 - 1024 = 28672"
    lines = re.findall(r"^HEAP_SIZE\s+\.EQU\s+(\d+)(?:\s*;\s*(\d+)\s*-\s*(\d+)\s*=\s*(\d+))?", firmware, re.M)
    if not lines:
        raise HeapError("HEAP_SIZE is missing")
    for value, both, minus, result in lines:
        if not both:
            raise HeapError("HEAP_SIZE %s needs a comment like \"; %d - %d = %s\""
                            % (value, int(value) + heap, heap, value))
        if int(minus) != heap or int(both) - int(minus) != int(result) or value != result:
            raise HeapError("HEAP_SIZE %s does not fit to its comment and to MENU_HEAP_SIZE %d" % (value, heap))
        report.append("%5s words: HEAP_SIZE, %s together with MENU_HEAP_SIZE" % (value, both))
    return report


def main():
    files = [read("CORE/vhdl/config.vhd"), read("CORE/vhdl/globals.vhd"), read("CORE/m2m-rom/m2m-rom.asm"),
             read("M2M/rom/menu.asm")]
    try:
        print("\n".join(check(*files)))
    except HeapError as e:
        print("RESULT: FAIL %s" % e)
        return 1

    # Mistakes on purpose
    heap = int(re.search(r"^MENU_HEAP_SIZE\s+\.EQU\s+(\d+)", files[2], re.M).group(1))
    needed = sum(int(line.split()[0]) for line in check(*files)[:2])
    for size, what in ((needed - 1, "the menu needs"), (heap + 1, "does not fit to its comment")):
        wrong = re.sub(r"(?m)^(MENU_HEAP_SIZE\s+\.EQU\s+)\d+", r"\g<1>%d" % size, files[2])
        try:
            check(files[0], files[1], wrong, files[3])
            found = False
        except HeapError as e:
            found = what in str(e)
        if not found:
            print("RESULT: FAIL a wrong MENU_HEAP_SIZE of %d is not found" % size)
            return 1

    # A semicolon and two dashes in a text of the menu
    item = " A;B -- C\\n"
    wrong = re.sub(r"(?i)(constant\s+OPTM_ITEMS\s*:\s*string\s*:=)", lambda m: '%s\n"%s" &' % (m.group(1), item), files[0])
    try:
        grown = int(check(wrong, *files[1:])[0].split()[0]) - int(check(*files)[0].split()[0])
    except HeapError:
        grown = 0
    if grown != len(item):
        print("RESULT: FAIL the line \"%s\" adds %d words instead of %d" % (item, grown, len(item)))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
