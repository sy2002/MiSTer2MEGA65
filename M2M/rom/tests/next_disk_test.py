#!/usr/bin/env python3
"""Test of VD_NEXT_DISK (../vdrives.asm): mount the next disk image of a folder.

The script builds an SD card and lets next_disk_test.asm do what a user does:
mount images with the file browser and ask for the next one. The class User
knows how the browser sorts a folder, where its cursor is, and which image has
to come next.

The names avoid numbers: the browser compares two numbers by their length and
all other names by their characters, and these two rules do not fit together.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import tempfile

from dirbrowse_test import fits
from menu_model import source, words
from mkfat32 import Fat32
from testbed import HERE, compare, report, routine, run

# The keys of the MEGA65 (../sysdef.asm)
UP, DOWN, RETURN, RUNSTOP = 0x0001, 0x0002, 0x0010, 0x0040

# What VD_NEXT_DISK returns
OK, NOT_MOUNTED, NO_OTHER, UNSAVED, NEW_CARD = range(5)

BAD, EMPTY = 0xEE, None         # the core refuses the image, a file of 0 bytes
HIDDEN = 0x22

# Lines of the log of the Shell that do not matter here
LOG = ("Items in current directory", "Changing directory to", "Successfully loaded", "Mounted disk image")

# The folders with their entries in the order of the card. A file has an image
# type, a folder ends with "/".
FOLDERS = {
    "/": {"root b.D64": 0, "Games/": 0, "ROOT A.D64": 1, "One/": 0, "None/": 0, "readme.txt": 0, "Many/": 0},
    "/Games": {"zork side b.d64": 2, "Zork side A.d64": 1, "apple.D81": 3, "manual.txt": 0, "B.d64/": 0,
               "broken.d64": BAD, "Last/": 0, "empty one.d64": EMPTY, "empty two.d64": EMPTY,
               "A very long name of a game that does not fit into the menu - side a.d64": 0,
               "a very long name of a game that does not fit into the menu - Side B.d64": 1},
    "/Games/Last": {"last c.d64": 0, "last b.d64": BAD, "last a.d64": 2},
    "/Many": {"disk %s%s%s.d64" % (a, b, " with a very long name" * 9): 0 for a in "cab" for b in "fedcbahgjikomln"},
    "/One": {"only.d64": 1, "other.txt": 0},
    "/None": {"good.d64": 0, "bad.d64": BAD, "worse.d81": BAD},
}


# Files and folders that start behind the first 65,536 clusters, as on a card
# that is not almost empty. The low word of the start cluster is the one of the
# entry in front of them, so the firmware has to compare both words.
HIGH = ("/Games", "Zork side A.d64"), ("/Games", "Last/"), ("/", "ROOT A.D64")

HEAP_SIZE = 8192                # see next_disk_test.asm


def show(name):
    return "<%s>" % name[:-1] if name.endswith("/") else name


def listing(folder):
    """What the browser shows: "..", folders, images, sorted by their names. A
    folder that is too large for the heap is cut off in the order of the card."""
    names = [name for name in FOLDERS[folder] if name.endswith("/") or name.upper().endswith((".D64", ".D81"))]
    names = fits(([] if folder == "/" else ["../"]) + names, HEAP_SIZE)
    return sorted(names, key=lambda name: (name != "../", not name.endswith("/"), show(name).upper()))


class User:
    def __init__(self):
        self.events, self.trace = [], []
        self.sizes = {}
        self.card = 0                       # number of the SD card, 0: not mounted
        self.changed = self.unsaved = False
        self.drives = {}                    # drive: (card, folder, name)
        self.reset()
        self.last_drive = None

    def reset(self):
        self.folder, self.cursors = None, [0]

    def event(self, *numbers):
        self.events.append(numbers)

    def mounted(self, drive, name):
        image_type = FOLDERS[self.folder][name]
        self.trace += ["Selected file: " + name,
                       "STROBE %04X %04X %04X" % (drive, self.sizes[self.folder, name], image_type)]
        self.drives[drive] = self.card, self.folder, name

    def mount(self, drive, *path):
        """Mount an image with the file browser. The path is what the user
        selects one after the other; without a path he presses Return at once."""
        keys = []
        if self.changed:
            self.changed = False
            self.trace.append("SD card has been changed. Re-reading...")
            self.card += 1
            self.reset()
        self.card = self.card or 1
        if self.last_drive not in (None, drive):
            self.reset()
        self.last_drive = drive
        self.folder = self.folder or "/"
        for name in path or [None]:
            names = listing(self.folder)
            if name is None:
                name = names[self.cursors[-1]]
            step = names.index(name) - self.cursors[-1]
            keys += [DOWN if step > 0 else UP] * abs(step) + [RETURN]
            self.cursors[-1] += step
            if name == "../":
                self.cursors.pop()
                self.folder = self.folder.rpartition("/")[0] or "/"
            elif name.endswith("/"):
                self.cursors.append(0)
                self.folder = self.folder.rstrip("/") + "/" + name[:-1]
        self.event("EV_BROWSE", drive, *keys, 0xFFFF)
        self.mounted(drive, name)

    def next(self, drive):
        """Ask for the next disk. Return the status and the name."""
        self.event("EV_NEXT", drive)
        status, name = self.find_next(drive)
        self.trace.append("NEXT %04X" % status + (" " + name if name else ""))
        return status, name

    def find_next(self, drive):
        if drive not in self.drives:
            return NOT_MOUNTED, None
        card, folder, current = self.drives[drive]
        if self.changed or card != self.card:
            return NEW_CARD, None
        if (self.last_drive, self.folder) != (drive, folder):       # the browser goes there
            self.last_drive, self.folder = drive, folder
            self.cursors = [0] * (len(folder.split("/")) if folder != "/" else 1)
        names = listing(folder)
        images = [name for name in names if not name.endswith("/") and FOLDERS[folder][name] is not EMPTY]
        start = images.index(current)
        for name in images[start + 1:] + images[:start]:
            if FOLDERS[folder][name] != BAD:
                if self.unsaved:
                    return UNSAVED, None
                self.cursors[-1] = names.index(name)
                self.mounted(drive, name)
                return OK, name
        return NO_OTHER, None

    def new_card(self):
        self.changed = True
        self.event("EV_POKE", "SD_CHANGED", 1)

    def saving(self, value):
        self.unsaved = value
        self.event("EV_POKE", "TB_UNSAVED", int(value))


def one_drive(u):
    """Walk through folders until the first image comes again."""
    assert u.next(0) == (NOT_MOUNTED, None)
    u.mount(0, "Games/", "zork side b.d64")
    seen = [u.next(0)[1] for _ in range(5)]
    assert seen[-1] == "zork side b.d64" and seen[0].startswith("A very") and "apple.D81" in seen, seen
    u.mount(0)                                      # the browser shows the image that is mounted
    u.next(0)
    u.mount(0)
    u.mount(0, "../", "root b.D64")                 # it still knows the way back
    assert u.next(0) == (OK, "ROOT A.D64")
    assert u.next(0) == (OK, "root b.D64")
    u.mount(0, "Games/", "Last/", "last c.d64")
    assert u.next(0) == (OK, "last a.d64")
    assert u.next(0) == (OK, "last c.d64")          # over the broken one


def alone(u):
    """There is no other image."""
    u.mount(1, "One/", "only.d64")
    assert u.next(1) == (NO_OTHER, None)
    u.mount(1, "../", "None/", "good.d64")
    assert u.next(1) == (NO_OTHER, None)            # all others are broken
    u.mount(1)


def two_drives(u):
    """The browser changes between the folders of two drives."""
    u.mount(0, "Games/", "apple.D81")
    u.mount(1, "Games/", "Last/", "last a.d64")
    u.next(0)
    u.next(1)
    u.next(1)
    u.next(0)
    u.mount(0)
    u.next(1)
    u.mount(1, "../", "apple.D81")                  # in Games the cursor is at the top again
    u.mount(0, "Games/", "zork side b.d64")
    u.mount(1, "Games/", "Zork side A.d64")         # the browser is in this folder, but not for drive 0
    u.next(0)
    u.mount(0)
    u.mount(1, "One/", "only.d64")
    assert u.next(1) == (NO_OTHER, None)
    u.next(0)
    u.mount(0, "../", "Games/", "Last/", "last c.d64")
    u.next(0)


def many(u):
    """A folder that does not fit into the heap: the next one is one of those that
    do."""
    names = listing("/Many")
    assert 30 < len(names) < len(FOLDERS["/Many"])
    u.mount(1, "Many/", names[-1])
    assert u.next(1) == (OK, names[1])              # the browser has the list
    u.mount(0, "One/", "only.d64")
    assert u.next(1) == (OK, names[2])              # read the folder again
    u.mount(1)


def problems(u):
    u.mount(0, "Games/", "apple.D81")
    u.saving(True)
    assert u.next(0) == (UNSAVED, None)
    u.saving(False)
    u.mount(0)                                      # the browser opens: that name is forgotten
    assert u.next(0)[0] == OK
    u.mount(1, "ROOT A.D64")
    u.new_card()
    assert u.next(0) == (NEW_CARD, None)
    u.mount(1, "root b.D64")
    assert u.next(0) == (NEW_CARD, None)            # from the card before
    assert u.next(1) == (OK, "ROOT A.D64")
    u.mount(0, "Games/", "apple.D81")
    assert u.next(0)[0] == OK


def code():
    text = "".join(routine("shell.asm", name) for name in ("HANDLE_MOUNTING", "LOAD_IMAGE"))
    text += routine("vdrives.asm", "VD_NEXT_DISK")
    return registers(text)


def registers(text):
    return re.sub(r"M2M\$CSR(?!\w)", "TB_CSR", text).replace("M2M$KEYBOARD", "TB_KEYBOARD")


def test():
    results = []
    with tempfile.TemporaryDirectory() as folder:
        card, sizes = Fat32(), {}
        for path, files in FOLDERS.items():
            for name, content in files.items():
                full, high = path.rstrip("/") + "/" + name, (path, name) in HIGH
                if name.endswith("/"):
                    card.add_dir(full, high)
                    continue
                size = sizes[path, name] = 0 if content is EMPTY else 40 + len(sizes)
                card.add_file(full, bytes([content or 0] * size), high=high)
            card.add_file(path.rstrip("/") + "/hidden.d64", b"x", attrib=HIDDEN)
        image = os.path.join(folder, "card.img")
        card.write_raw(image)

        for script in (one_drive, alone, two_drives, many, problems):
            user = User()
            user.sizes = sizes
            script(user)
            lines = words("EVENTS", ["EVENT_%d" % i for i in range(len(user.events))], [0])
            for i, event in enumerate(user.events):
                lines += words("EVENT_%d" % i, event)
            got = run("next_disk_test", card=image,
                      files={"next_disk_code.asm": code(), "next_disk_events.asm": source(lines)})
            got = [line for line in got if not line.startswith(LOG)]
            results.append(compare("%s: %d events" % (script.__name__, len(user.events)), user.trace, got))
    return results


if __name__ == "__main__":
    report(test)
