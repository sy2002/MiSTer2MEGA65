#!/usr/bin/env python3
"""Every type of memory for ROMs works (C_CRTROMTYPE_... in globals.vhd).

The complete firmware runs in the emulator (shell_emu.py). It loads ROMs at the
start and from the menu, and this test looks at the bytes that arrive in the
memory of the device, at the menu, and at the window with the registers for the
status: only a device of the type C_CRTROMTYPE_DEVICE has it. For the others an
access to this window hits their memory, or the registers of the HyperRAM chip.

done by sy2002 in 2026 and licensed under GPL v3
"""

from mkfat32 import Fat32
from shell_emu import CLOSE, ROM, SINGLE, START, Card, Core, Shell, User
from testbed import compare, report

DEVICE, HYPERRAM, SDRAM, MANDATORY, OPTIONAL, PLAIN = range(6)  # C_CRTROMTYPE_...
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
    window, mandatory or optional, file). And one with ROMs for the menu: (type,
    device or window)."""

    def __init__(self, menu, auto=(), manual=(), **more):
        super().__init__(menu, roms=len(manual), **more)
        self.auto, self.manual = auto, manual

    def vhdl(self):
        word = lambda number: 'x"%04X"' % number
        entries, names, start = [], [], 0
        for kind, target, mode, name in self.auto:
            entries += [word(kind), word(target), word(mode), word(start)]
            names.append('"%s" & ENDSTR' % name)
            start += len(name) + 1
        constants = super().vhdl()
        constants["C_CRTROMS_MAN"] = "(%s)" % ", ".join([word(n) for entry in self.manual for n in entry] + [word(0xEEEE)] * 3)
        if self.auto:
            constants.update({"C_CRTROMS_AUTO_NUM": len(self.auto), "C_CRTROMS_AUTO_NAMES": " & ".join(names),
                              "C_CRTROMS_AUTO": "(%s)" % ", ".join(entries + [word(0xEEEE)])})
        return constants


def card():
    fat = Fat32()
    for name, content in FILES.items():
        fat.add_file(name, content)
    fat.add_file("/settings", b"\xFF" * (len(ROM_MENU) + 256))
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
            (HYPERRAM, 0x0300, OPTIONAL, "/gone.rom"), (PLAIN, B, OPTIONAL, "/three.rom")]
    with Shell(RomCore(MENU, roms)) as shell:
        for (kind, target, _, name), what in zip(roms, ("a device", "the HyperRAM", "a file that is not there", "a plain device")):
            device, window = (target, 0) if kind != HYPERRAM else (HYPERRAM_ID, target)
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

    # a type that does not exist, in each of the two lists
    for name, lists in (("C_CRTROMS_AUTO", {"auto": [(SDRAM, 0x0400, MANDATORY, "/one.rom")]}), ("C_CRTROMS_MAN", {"manual": [(SDRAM, 0x0400)]})):
        with Shell(RomCore(MENU, **lists)) as shell:
            trace = shell.run(User(), card())
            results.append(compare("the type SDRAM in %s stops the core" % name, ["MONITOR", True, True],
                                   [trace.end, "Illegal type" in trace.console, "Error code: 0002" in trace.console]))
    return results


CARTRIDGE, HYPER, FLAT, SECOND = 0x0120, 0x0234, 0x0122, 0x0123     # device, window of the HyperRAM, two devices
# A device with registers comes behind the ones without them: each ROM has its own flag "loaded"
ROMS = [(DEVICE, CARTRIDGE), (HYPERRAM, HYPER), (PLAIN, FLAT), (DEVICE, SECOND)]
ROM_MENU = [
    (" Cartridge:%s", ROM | START | 1),
    (" Hyper:%s", ROM | 2),
    (" Plain:%s", ROM | 3),
    (" Second:%s", ROM | 5),
    (" Keep", SINGLE | 4, "KEEP"),
    (" Close Menu", CLOSE),
]
CALLBACKS = {
    # the machine is in reset while the plain ROM arrives
    "PREP_LOAD_IMAGE": """ INCRB
                MOVE    M2M$CSR, R0
                CMP     3, R10
                RBRA    TB_PLI_RET, !Z
                OR      M2M$CSR_RESET, @R0
TB_PLI_RET      XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET""",
    "OSM_SEL_POST": """ INCRB
                MOVE    M2M$CSR, R0
                CMP     3, R8
                RBRA    TB_POST_RET, !Z
                AND     M2M$CSR_UN_RESET, @R0
TB_POST_RET     XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET""",
    "UNLOAD_CRTROM": """ RSUB    CRTROM_M_UNLD, 1
                OR      0x0004, SR
                RET""",
}
# The plain ROM is a remembered file
CODE = """
RMB_SLOT        MOVE    1, R8
                MOVE    2, R9
                MOVE    OSM_KEEP, R10
                MOVE    1, R11
                MOVE    1, R12
                RET
RMB_SLOT_TEXT   RET
"""


def manual():
    results = []
    core = RomCore(ROM_MENU, manual=ROMS, callbacks=CALLBACKS, code=CODE, settings={"RMB_FILES": 1})
    with Shell(core) as shell:
        def run(user, sd):
            return shell.run(user, sd, roms=[CARTRIDGE, SECOND], size=(45, 36))
        lines = lambda screen: screen and screen.lines[:4]
        nothing = [" Cartridge:<Load>", " Hyper:<Load>", " Plain:<Load>", " Second:<Load>"]
        cursor = lambda down: ["HELP"] + ["DOWN"] * down
        browse = ["RETURN"] * 2                 # the first file is one.rom
        events = lambda trace: trace.of("WINDOW", "ROM", "RESET", "RUN")
        content = FILES["/one.rom"]

        # Only the device with the registers hears something at the start and
        # while the menu is open
        trace = run(User().press("HELP").screen().wait(1000), card())
        results.append(compare("start and menu", ["END", nothing, ["RUN"]], [trace.end, lines(trace.screens[0]), events(trace)]))

        # Load, look, open the menu again, unload with Space
        for number, name, device, window, expected in (
                (0, "Cartridge", CARTRIDGE, 0, ["ROM 0120 LOADING", "ROM 0120 LOADED", "ROM 0120 UNLOADED"]),
                (1, "Hyper", HYPERRAM_ID, HYPER, []), (2, "Plain", FLAT, 0, ["RESET", "RUN"]),
                (3, "Second", SECOND, 0, ["ROM 0123 LOADING", "ROM 0123 LOADED", "ROM 0123 UNLOADED"])):
            user = User().press(*cursor(number) + browse).screen().press("HELP", "HELP").screen()
            show(user, device, window, len(content)).press("SPACE").screen()
            trace = run(user, card())
            with_file = nothing[:]
            with_file[number] = "=%s:one.rom" % name
            results.append(compare(name + ": load and unload", ["END", with_file, with_file, "the file", nothing, ["RUN"] + expected],
                                   [trace.end] + [lines(screen) for screen in trace.screens[:2]] + [memory(trace, content)]
                                   + [lines(screen) for screen in trace.screens[2:]] + [events(trace)]))

        # Remember the plain ROM: the next start loads it again and asks nothing
        sd = card()
        trace = run(User().press("HELP", "DOWN", "DOWN", *browse).press("DOWN", "DOWN", "RETURN", "HELP").wait(1000), sd)
        trace = run(show(User().press("HELP").screen(), FLAT, 0, len(content)), sd)
        results.append(compare("remember the plain ROM", ["END", nothing[:2] + ["=Plain:one.rom"] + nothing[3:], "the file", ["RUN", "RESET", "RUN"]],
                               [trace.end, lines(trace.screens[0]), memory(trace, content), events(trace)]))

        # The parser of the device finds an error. The device has this file now,
        # so the menu shows its name, and Space unloads it.
        user = User().press("HELP", *browse).do("refuse", 1).press("RETURN", "DOWN", "DOWN", "RETURN").screen()
        user.press("SPACE", "RUNSTOP").screen().press("HELP", "HELP").screen().press("SPACE").screen()
        trace = run(user, card())
        bad = ["=Cartridge:three.rom"] + nothing[1:]
        results.append(compare("a file with an error", ["Error code: 0042", bad, bad, nothing, "ROM 0120 UNLOADED"],
                               [trace.screens[0].lines[0]] + [lines(screen) for screen in trace.screens[1:]] + [trace.of("ROM")[-1]]))
    return results


def test():
    return auto() + manual()


if __name__ == "__main__":
    report(test)
