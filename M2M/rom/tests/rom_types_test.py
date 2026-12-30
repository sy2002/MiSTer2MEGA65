#!/usr/bin/env python3
"""Every type of memory for ROMs works (C_CRTROMTYPE_... in globals.vhd).

The complete firmware runs in the emulator (shell_emu.py). It loads ROMs at the
start, and this test looks at the bytes that arrive in the memory of the device.

done by sy2002 in 2026 and licensed under GPL v3
"""

from mkfat32 import Fat32
from shell_emu import CLOSE, SINGLE, START, Card, Core, Shell, User
from testbed import compare, report

DEVICE, HYPERRAM, SDRAM, MANDATORY, OPTIONAL = range(5)         # C_CRTROMTYPE_...
HYPERRAM_ID, SYSINFO, ROMS_WINDOW = 0x0004, 0xFF, 0x20          # sysdef.asm
A, B = 0x0130, 0x0131                                           # two devices of the core

MENU = [
    (" Item", SINGLE | START | 1),
    (" Close Menu", CLOSE),
]


def data(first, size):
    """The content of a file: no two windows of 4k are the same."""
    return bytes((first + i + i // 4096) & 0xFF for i in range(size))


FILES = {"/one.rom": data(1, 5000), "/two.rom": data(2, 4096), "/three.rom": data(3, 4500)}


class RomCore(Core):
    """A core with a list of ROMs that are loaded at the start: (type, device or
    window, mandatory or optional, file)."""

    def __init__(self, menu, auto=(), **more):
        super().__init__(menu, **more)
        self.auto = auto

    def vhdl(self):
        word = lambda number: 'x"%04X"' % number
        entries, names, start = [], [], 0
        for kind, target, mode, name in self.auto:
            entries += [word(kind), word(target), word(mode), word(start)]
            names.append('"%s" & ENDSTR' % name)
            start += len(name) + 1
        constants = super().vhdl()
        if self.auto:
            constants.update({"C_CRTROMS_AUTO_NUM": len(self.auto), "C_CRTROMS_AUTO_NAMES": " & ".join(names),
                              "C_CRTROMS_AUTO": "(%s)" % ", ".join(entries + [word(0xEEEE)])})
        return constants


def card():
    fat = Fat32()
    for name, content in FILES.items():
        fat.add_file(name, content)
    return Card(fat)


def show(user, device, window, size):
    """Print the memory in which a file of this size has landed, and one word more."""
    for first in range(0, size + 1, 4096):
        user.do("memory", device, window + first // 4096, min(4096, size + 1 - first))
    return user


def memory(trace, content):
    """Is this the content of the memory that show() has printed? The word behind
    it is still zero."""
    got = [int(word, 16) for line in trace.of("MEMORY") for word in line.split()[3:]]
    wanted = list(content) + [0]
    if got == wanted:
        return "the file"
    places = [i for i, (a, b) in enumerate(zip(got, wanted)) if a != b]
    return "%d words, the first wrong one is %s" % (len(got), places[0] if places else "none")


def auto():
    results = []
    roms = [(DEVICE, A, MANDATORY, "/one.rom"), (HYPERRAM, 0x0234, MANDATORY, "/two.rom"),
            (HYPERRAM, 0x0300, OPTIONAL, "/gone.rom"), (HYPERRAM, 0x0400, OPTIONAL, "/three.rom")]
    with Shell(RomCore(MENU, roms)) as shell:
        for (kind, target, _, name), what in zip(roms, ("a device", "the HyperRAM", "a file that is not there", "the HyperRAM again")):
            device, window = (target, 0) if kind == DEVICE else (HYPERRAM_ID, target)
            content = FILES.get(name, b"")
            trace = shell.run(show(User().press("HELP").screen(), device, window, len(content)), card())
            results.append(compare("load at the start into " + what, ["END", " Item", "the file"],
                                   [trace.end, trace.screens[0].lines[0], memory(trace, content)]))

        # the core has more ROMs than the firmware has room for
        for number, name in ((0, "C_CRTROMS_MAN"), (1, "C_CRTROMS_AUT")):
            devices = shell.devices
            shell.devices = devices + ["M %X %X %X %X" % (SYSINFO, ROMS_WINDOW, number, 20)]
            trace = shell.run(User(), card())
            shell.devices = devices
            results.append(compare("too many ROMs in " + name, ["MONITOR", True, True],
                                   [trace.end, name in trace.console, "Error code: 0014" in trace.console]))

    # a type that does not exist
    with Shell(RomCore(MENU, [(SDRAM, 0x0400, MANDATORY, "/one.rom")])) as shell:
        trace = shell.run(User(), card())
        results.append(compare("the type SDRAM stops the core", ["MONITOR", True, True],
                               [trace.end, "Illegal type" in trace.console, "Error code: 0002" in trace.console]))
    return results


def test():
    return auto()


if __name__ == "__main__":
    report(test)
