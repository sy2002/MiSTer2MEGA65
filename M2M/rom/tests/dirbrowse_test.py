#!/usr/bin/env python3
"""Test of the directory browser (../dirbrowse.asm).

The script builds an SD card image, lets dirbrowse_test.asm print some of its
folders and compares the lists with its own idea of the right order.

Names that are numbers have folders of their own here. The browser compares two
numbers by their length and everything else by its characters, and these two
rules do not fit together: a folder 1990 lands behind a file 7, and the order of
9, 10 and "10 small" depends on their order on the card.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import tempfile

from mkfat32 import Fat32
from testbed import HERE, compare, report, run

HIDDEN = 0x22

# A name that ends with "/" is a folder. The order here is the order on the card.
FOLDERS = {
    "/": ["zebra.d64", "Many/", "GAME.D64", "apple.d64", "Apple2.d64", "Numbers/", "years/",
          "A name with blanks.crt", "_first.prg", "Deep/", "Full/", "x" * 251 + ".d64"],
    "/Numbers": ["100", "9", "11", "1", "20", "2", "10", "readme.txt"],
    "/years": ["1990/", "85/", "2026/", "1/", "notes/", "old.txt/", "1990.txt", "About.TXT", "1990.d64"],
    "/Deep/Level One/level2": ["b", "A", "c"],
    "/Many": ["file number %03d with a rather long name" % (i * 7 % 200) for i in range(200)],
}
PROMPT = "Enter start path: "
FILTER = "Hide .TXT files (y/n): "


def show(name):
    return "<%s>" % name[:-1] if name.endswith("/") else name


def is_text_file(name):
    return ".TXT" in name.upper() and not name.endswith("/")


def in_order(names):
    """The entry "..", then the folders, then the files. By name in upper case,
    and names that are numbers by their value. In front of each name stands the
    folder flag, by which the Shell knows what the user has selected."""
    def key(name):
        plain = name.rstrip("/")
        number = int(plain) if plain.isdigit() else -1
        return name != "../", not name.endswith("/"), number < 0, number, plain.upper()
    return ["%04X %s" % (name.endswith("/"), show(name)) for name in sorted(names, key=key)]


def fits(names, heap_size):
    """The names that fit on the heap: each one needs its characters, the
    brackets of a folder, a zero, a flag, two words for the start cluster and
    three words that link the list."""
    used = 0
    for count, name in enumerate(names):
        used += len(show(name)) + 7
        if used > heap_size:
            return names[:count]
    return names


def full_folder(heap_size, too_much, last):
    """A folder that needs so many words more than the heap has. The last entry decides it."""
    names, left = [], heap_size - (len("<..>") + 7)
    while left > 150:
        names.append("%03d fills the heap" % len(names))
        left -= len(names[-1]) + 7
    end = "/" if last == "folder" else ""
    length = left + too_much - 7
    return names + ["z" * (length - len(show("z" + end)) + 1) + end]


def test():
    with open(os.path.join(HERE, "dirbrowse_test.asm")) as f:
        heap_size = int(re.search(r"HEAP_SIZE\s+\.EQU\s+(\d+)", f.read()).group(1))

    # The last file or folder ends with the heap, or 1 to 4 words behind it
    folders = dict(FOLDERS)
    for last in ("file", "folder"):
        for too_much in range(5):
            folders["/Full/%s, %d words too much" % (last, too_much)] = full_folder(heap_size, too_much, last)
    for free in range(4):
        folders["/Full/%d words free, one more file" % free] = full_folder(heap_size, -free, "file") + ["zz one more"]

    card = Fat32()
    for folder, names in folders.items():
        for name in names:
            path = folder.rstrip("/") + "/" + name
            if name.endswith("/"):
                card.add_dir(path)
            else:
                card.add_file(path, b"x")
        card.add_file(folder.rstrip("/") + "/hidden.d64", b"x", attrib=HIDDEN)

    results = []
    with tempfile.TemporaryDirectory() as temp:
        image = os.path.join(temp, "card.img")
        card.write_raw(image)

        def browse(path, answer):
            lines = run("dirbrowse_test", typed="%s\n%s\n" % (path, answer), card=image)
            start = [i for i, line in enumerate(lines) if line.startswith(PROMPT)]
            return lines[start[0]:] if start else lines

        for folder, names in folders.items():
            # Every folder but the root starts with the entry ".."
            names = names if folder == "/" else ["../"] + names
            read = fits(names, heap_size)
            warning = [] if read == names else [
                "Warning: More files in this path than memory permits.",
                "Amount of read file names (in hex): %04X" % len(read)]
            results.append(compare("%s has %d entries%s" % (folder, len(names), ", too many for the heap" if warning else ""),
                                   [PROMPT + folder, FILTER + "n"] + warning + in_order(read), browse(folder, "n")))

        names = ["../"] + FOLDERS["/years"]
        results.append(compare("/years without its text files",
                               [PROMPT + "/years", FILTER + "y"] + in_order(n for n in names if not is_text_file(n)),
                               browse("/years", "y")))
        results.append(compare("a path that does not exist",
                               [PROMPT + "/no", FILTER + "n", "Path not found: /no"], browse("/no", "n")))
    return results


if __name__ == "__main__":
    report(test)
