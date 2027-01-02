#!/usr/bin/env python3
"""Run the complete firmware of a core in the QNICE emulator.

The other tests take single routines of the Shell and give them stand-ins for
the rest. This module runs everything at once, from power-on: the firmware as
make_rom.sh builds it, the menu and the help pages of config.vhd (GHDL prints
them), an SD card, and a user who presses keys. shell_emu.c plays the hardware.

    with Shell() as shell:
        user = User()
        user.press("SPACE")             # leave the welcome screen
        user.press("HELP")              # open the menu
        user.screen()
        trace = shell.run(user, card=card)
        print(trace.screens[0])

Shell() builds the core in CORE/. A test that needs a certain menu, drives or
callbacks brings a core of its own, so that it still works when CORE/ is a real
core: Shell(Core(menu=...)), see there.

What it cannot show: the hardware. The devices are as shell_emu.c describes them,
the core does not exist, and time is measured in instructions.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import shutil
import subprocess
import tempfile

from make_rom_test import ROOT, Tree
from testbed import HERE, QNICE, TestbedError

GHDL = os.environ.get("GHDL", "ghdl")
TIMEOUT = 300
VHDL = ("M2M/QNICE/vhdl/tools.vhd M2M/vhdl/av_pipeline/video_modes_pkg.vhd CORE/vhdl/globals.vhd"
        " CORE/vhdl/config.vhd M2M/rom/tests/shell_devices.vhd").split()

# qnice.c: main() gets another name, and access_memory() asks m2m_access() first
PATCHES = [
    ("int main(int argc, char **argv) {", "int qnice_main(int argc, char **argv) {"),
    ("unsigned int access_memory(unsigned int address, unsigned int operation, unsigned int value) {",
     "#include <stdarg.h>\nstatic int m2m_active = 0;\n"
     "static int m2m_access(unsigned address, int write, unsigned value);\n"
     "unsigned int access_memory(unsigned int address, unsigned int operation, unsigned int value) {"),
    ("  address &= 0xffff;\n  value   &= 0xffff;\n",
     "  address &= 0xffff;\n  value   &= 0xffff;\n"
     "  if (m2m_active) {\n    int word = m2m_access(address, operation == WRITE_MEMORY, value);\n"
     "    if (word >= 0) return word;\n  }\n"),
]


def tool(command, folder, what):
    done = subprocess.run(command, cwd=folder, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if done.returncode != 0:
        raise TestbedError("%s failed:\n%s" % (what, done.stdout.decode("latin-1")[-2000:]))
    return done.stdout.decode("latin-1")


class Screen:
    """What the user sees: the lines without the frame, a color per line (blank,
    > highlighted, # title), and the columns that have it, for example "5-10"."""

    def __init__(self, numbers, lines):
        self.x, self.y, self.width, self.height = numbers
        self.full = [line[1:self.width + 1] for line in lines]          # with the frame
        self.lines = [line[1:-1].rstrip() for line in self.full[1:-1]]
        self.colors = [line[self.width + 2] for line in lines[1:-1]]
        self.parts = [line[self.width + 3:].split() for line in lines[1:-1]]

    @property
    def selected(self):
        """The text of the highlighted line."""
        return " / ".join(line.strip() for line, color in zip(self.lines, self.colors) if color == ">")

    def __contains__(self, text):
        return any(text in line for line in self.lines)

    def __str__(self):
        return "\n".join("|%s|%s" % (line, color) for line, color in zip(self.full, [" "] + self.colors + [" "]))


class Trace:
    """What happened: screens (None if there was none), settings (one list of
    bits per command), events (lines of shell_emu.c without the @), and the
    text of the serial console."""

    def __init__(self, output):
        self.screens, self.settings, self.events, self.console = [], [], [], ""
        lines = iter(output.split("\n"))
        for line in lines:
            if line.startswith("@SCREEN OFF"):
                self.screens.append(None)
            elif line.startswith("@SCREEN"):
                numbers = [int(number) for number in line.split()[1:]]
                self.screens.append(Screen(numbers, [next(lines) for _ in range(numbers[3])]))
            elif line == "@SETTINGS":
                banks = [int(word, 16) for word in (next(lines) + " " + next(lines)).split()]
                self.settings.append([bank >> bit & 1 for bank in banks for bit in range(16)])
            elif line.startswith("@"):
                self.events.append(line[1:])
            else:
                self.console += line + "\n"
        self.end = self.events[-1] if self.events else "NOTHING"
        self.stack = self.browser_stack = self.banks = None     # lowest addresses, highest register bank
        for event in self.events:
            if event.startswith("STACK"):
                words = event.split()
                self.stack, self.browser_stack, self.banks = int(words[1], 16), int(words[2], 16), int(words[4])

    def of(self, *kinds):
        """The events that begin with one of these words, in their order."""
        return [event for event in self.events if event.split()[0] in kinds]


class User:
    """The script of a session."""

    def __init__(self):
        self.script = []

    def do(self, command, *numbers):
        self.script.append(" ".join([command] + ["%X" % number for number in numbers]))
        return self

    def press(self, *keys, hold=0):
        """Press keys one after the other. "SHIFT+F9" are two keys at once."""
        for names in keys:
            self.do("key", sum(KEYS[name] for name in names.split("+")), hold)
        return self

    def hold(self, name, ms):
        """Hold a key down from the power-on on. This has to be the first command."""
        return self.do("hold", KEYS[name], ms)

    def at(self, address, command, *numbers):
        """Do something when the firmware comes to this address the next time:
        at(shell.labels["OPTM_SHOW"], "write", 0, 0x41)
        Several commands: "write 0 41; card 1", with hexadecimal numbers."""
        return self.do("at %X %s" % (address, command), *numbers)

    def screen(self):
        return self.do("screen")

    def settings(self):
        return self.do("settings")

    def wait(self, ms):
        return self.do("wait", ms)


def read_keys():
    with open(os.path.join(HERE, "..", "sysdef.asm")) as f:
        return {name: int(value, 16) for name, value in re.findall(r"^M2M\$KEY_(\w+)\s+\.EQU\s+(0x\w+)", f.read(), re.M)}


KEYS = read_keys()


class Card:
    """An SD card. It keeps its content from one run to the next one."""

    def __init__(self, fat):
        self.fat = fat                      # Fat32 of mkfat32.py
        self.folder = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.folder.name, "card.img")
        fat.write_raw(self.path)

    def place(self, name):
        node = self.fat._find(name)
        return (self.fat.layout["data_start"] + (node.cluster - 2) * self.fat.spc) * 512, node.size

    def read(self, name):
        """The content of a file, as the firmware has left it."""
        start, size = self.place(name)
        with open(self.path, "rb") as f:
            f.seek(start)
            return f.read(size)

    def replace(self, name, data):
        """Another content of the same size."""
        start, size = self.place(name)
        assert len(data) == size
        with open(self.path, "r+b") as f:
            f.seek(start)
            f.write(data)


# The meaning of a menu line: a group number plus these bits (OPTM_G_... in config.vhd)
CLOSE, SELECTED, LINE, START, HEADLINE = 0xFF, 0x100, 0x200, 0x400, 0x1000
SINGLE, DRIVE, HELP, SUBMENU, ROM = 0x8000, 0x8800, 0xA000, 0xC000, 0x18000

DRIVES_DEVICE, BUFFERS, ROM_DEVICES = 0x0101, 0x0110, 0x0120

# The callbacks that do nothing. A test replaces the ones that it needs. As in
# every assembler file, a label begins in the first column, an instruction does not.
CALLBACKS = {
    "START_FIRMWARE": " RBRA START_SHELL, 1",
    "SUBMENU_SUMMARY": " XOR R8, R8\n RET",
    "FILTER_FILES": " XOR R8, R8\n RET",
    "PREP_LOAD_IMAGE": " XOR R8, R8\n XOR R9, R9\n RET",
    "UNLOAD_CRTROM": " AND 0xFFFB, SR\n RET",
    "PREP_START": " XOR R8, R8\n XOR R9, R9\n RET",
    "OSM_SEL_PRE": " XOR R8, R8\n XOR R9, R9\n RET",
    "OSM_SEL_POST": " XOR R8, R8\n XOR R9, R9\n RET",
    "HANDLE_CORE_IO": " RET",
    "SC_KEY": " AND 0xFFFB, SR\n RET",
    "CUSTOM_MSG": " XOR R8, R8\n RET",
}

FIRMWARE = """#define RELEASE
#include "../../M2M/rom/main.asm"
#include "../../M2M/rom/shell.asm"
{names}
{code}
END_OF_ROM      .DW 0
                .ORG    0x8000
{variables}
#include "../../M2M/rom/shell_vars.asm"
MENU_HEAP_SIZE  .EQU {MENU_HEAP_SIZE}
HEAP_SIZE       .EQU {HEAP_SIZE}
HEAP            .BLOCK 1
                .ORG    0xFEE0
STACK_SIZE      .EQU {STACK_SIZE}
B_STACK_SIZE    .EQU {B_STACK_SIZE}
#include "../../M2M/rom/main_vars.asm"
"""


class Core:
    """A small core for tests. It takes config.vhd and globals.vhd of CORE/ and
    replaces what is special there.

    menu        lines (text, meaning) or (text, meaning, name). The firmware
                knows the number of the line as OSM_<name>
    flags       names of the settings without a menu line, OPTM_FLAG_<name>
    drives      number of virtual drives. Their buffers are the devices 0x0110,
                0x0111, ...
    roms        number of cartridges and ROMs that the user can load. They are
                the devices 0x0120, 0x0121, ...
    callbacks   {name: source} in QNICE assembler, one instruction per line
    code        more source, with labels at the beginning of a line
    variables   more variables
    pages       [welcome screen] + [topic, ...], a topic is a list of pages. The
                pages of the topic n belong to the n-th line with HELP
    settings    constants of config.vhd, for example {"WELCOME_ACTIVE": "false"}
    """

    def __init__(self, menu, flags=(), drives=0, roms=0, callbacks={}, code="", variables="", pages=None, settings={}, width=30):
        self.menu = [line if len(line) == 3 else line + (None,) for line in menu]
        self.flags, self.drives, self.roms = flags, drives, roms
        self.code, self.variables = code, variables
        self.callbacks = dict(CALLBACKS, **callbacks)
        self.names = {"OSM_" + name: i for i, (_, _, name) in enumerate(self.menu) if name}
        self.names.update({"OPTM_FLAG_" + name: i for i, name in enumerate(flags)})
        self.settings = {"OPTM_SIZE": len(menu), "OPTM_DX": width, "OPTM_DY": min(30, len(menu)), "OPTM_FLAGS": len(flags),
                         "RMB_FILES": 0,
                         "WELCOME_ACTIVE": "false", "DIR_START": '"/"', "CFG_FILE": '"/settings"',
                         "SAVE_SETTINGS": "true", "VD_ANTI_THRASHING_DELAY": 2000, "VD_ITERATION_SIZE": 100,
                         "OPTM_S_MOUNT": '"<Mount Drive>"', "OPTM_S_CRTROM": '"<Load>"', "OPTM_S_SAVING": '"<Saving>"',
                         "OPTM_ITEMS": " &\n".join('"%s\\n"' % text for text, _, _ in self.menu),
                         "OPTM_GROUPS": "(%s)" % ", ".join("16#%X#" % meaning for _, meaning, _ in self.menu)}
        if pages:
            self.settings.update(self.help(pages))
        self.settings.update(settings)

    @staticmethod
    def help(topics):
        """The constants of the welcome screen and the help pages."""
        most, data, records = max(2, max(map(len, topics))), "", []
        for pages in topics:
            starts = [len(data) + sum(map(len, pages[:i])) for i in range(len(pages))]
            fill = [0] * (most - len(pages))
            records.append("(page_count => %d, page_start => (%s), page_length => (%s))" % (
                len(pages), ", ".join(map(str, starts + fill)), ", ".join(map(str, [len(page) for page in pages] + fill))))
            data += "".join(pages)
        quoted = data.replace('"', '""')
        return {"WHS_RECORDS": len(topics), "WHS_MAX_PAGES": most, "WHS": "(%s)" % ", ".join(records),
                "WHS_DATA": " &\n".join('"%s"' % quoted[i:i + 1000] for i in range(0, len(quoted), 1000))}

    def vhdl(self):
        """The constants of globals.vhd."""
        word = lambda number: 'x"%04X"' % number
        buffers = [word(BUFFERS + i) for i in range(self.drives)] + [word(0xEEEE)] * 2
        roms = sum([[word(0), word(ROM_DEVICES + i)] for i in range(self.roms)], []) + [word(0xEEEE)] * 3
        return {"C_VDNUM": self.drives, "C_VD_DEVICE": word(DRIVES_DEVICE), "C_VD_BUFFER": "(%s)" % ", ".join(buffers),
                "C_CRTROMS_MAN_NUM": self.roms, "C_CRTROMS_MAN": "(%s)" % ", ".join(roms),
                "C_CRTROMS_AUTO_NUM": 0, "C_CRTROMS_AUTO_NAMES": '"" & ENDSTR',
                "C_CRTROMS_AUTO": "(%s)" % ", ".join([word(0xEEEE)] * 5)}

    def firmware(self, sizes):
        """The file m2m-rom.asm. sizes are the heaps and stacks of CORE/."""
        names = "\n".join("%-15s .EQU %d" % item for item in self.names.items())
        code = "".join("%s%s\n\n" % (name, source.rstrip()) for name, source in self.callbacks.items())
        return FIRMWARE.format(names=names, code=code + self.code, variables=self.variables, **sizes)


class Shell:
    """The firmware of a core, built in a temporary folder and ready to run."""

    def __init__(self, core=None):
        self.temporary = tempfile.TemporaryDirectory()
        self.folder = self.temporary.name
        try:
            self.tree = Tree(self.folder)
            if core:
                self.replace_core(core)
            self.build_firmware()
            self.build_emulator()
            self.print_devices()
        except BaseException:
            self.temporary.cleanup()
            raise

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.temporary.cleanup()

    def path(self, name):
        return os.path.join(self.folder, "CORE", "vhdl" if name.endswith(".vhd") else "m2m-rom", name)

    def read(self, name):
        with open(self.path(name)) as f:
            return f.read()

    def replace_core(self, core):
        for name, constants in (("config.vhd", core.settings), ("globals.vhd", core.vhdl())):
            text = self.read(name)
            for constant, value in constants.items():
                # from the name to the first semicolon that is not in a string or a comment
                pattern = r'^(constant\s+%s\s*:[^=]*:=)(?:"[^"]*"|--[^\n]*|[^;"-]|-(?!-))*;' % constant
                text, found = re.subn(pattern, lambda m: "%s %s;" % (m.group(1), value), text, flags=re.M | re.I)
                if found != 1:
                    raise TestbedError("%s: the constant %s is there %d times" % (name, constant, found))
            with open(self.path(name), "w") as f:
                f.write(text)
        firmware = self.read("m2m-rom.asm")
        sizes = {name: int(re.findall(r"^%s\s+\.EQU\s+(\d+)" % name, firmware, re.M)[-1])
                 for name in ("MENU_HEAP_SIZE", "HEAP_SIZE", "STACK_SIZE", "B_STACK_SIZE")}
        sizes["HEAP_SIZE"] -= 257 * core.settings["RMB_FILES"]      # the RAM of the remembered files
        with open(self.path("m2m-rom.asm"), "w") as f:
            f.write(core.firmware(sizes))

    def number(self, name, file="config.vhd"):
        """The value of a constant of config.vhd or globals.vhd."""
        found = re.search(r"^constant\s+%s\s*:\s*natural\s*:=\s*(\d+)" % name, self.read(file), re.M | re.I)
        if not found:
            raise TestbedError("%s: there is no constant %s" % (file, name))
        return int(found.group(1))

    def line(self, name):
        """The bit of a menu line (its name in Core) or of a flag."""
        if "OSM_" + name in self.labels:
            return self.labels["OSM_" + name]
        return self.number("OPTM_SIZE") + self.labels["OPTM_FLAG_" + name]

    def build_firmware(self):
        status, output = self.tree.build()
        if status != 0:
            raise TestbedError("make_rom.sh failed:\n" + output[-2000:])
        with open(self.path("m2m-rom.lis"), encoding="latin-1") as f:
            labels = f.read().rpartition("EQU-list:")[2]        # and the list of labels behind it
        self.labels = {name: int(value, 16) for name, value in re.findall(r"(\S+)\s*: (0x\w+)", labels)}
        self.stack_start = self.labels.get("VAR$STACK_START", 0xFEE0)       # a firmware in RAM does not know it
        self.browser_stack = self.stack_start - 2 - self.labels["B_STACK_SIZE"]

    def build_emulator(self):
        with open(os.path.join(QNICE, "emulator", "qnice.c")) as f:
            source = f.read()
        for old, new in PATCHES:
            if source.count(old) != 1:
                raise TestbedError("qnice.c has changed: %r is there %d times" % (old, source.count(old)))
            source = source.replace(old, new)
        with open(os.path.join(self.folder, "emulator.c"), "w") as f:
            f.write(source + '#include "%s"\n' % os.path.join(HERE, "shell_emu.c"))
        emulator = os.path.join(QNICE, "emulator")
        tool([shutil.which("cc") or "gcc", "-O2", "-w", "-DUSE_SD", "-DUSE_UART", "-I", emulator, "-o", "shell_emu",
              "emulator.c", os.path.join(emulator, "sd.c")], self.folder, "the C compiler")

    def print_devices(self):
        size = {name: self.number(name) for name in ("OPTM_SIZE", "WHS_RECORDS", "WHS_MAX_PAGES")}
        options = ["--std=08", "-frelaxed"]
        work = os.path.join(self.folder, "ghdl")
        os.mkdir(work)
        files = [os.path.join(self.folder if name.startswith("CORE") else ROOT, name) for name in VHDL]
        tool([GHDL, "-a"] + options + files, work, "ghdl -a")
        tool([GHDL, "-e"] + options + ["shell_devices"], work, "ghdl -e")
        printed = tool([GHDL, "-r"] + options + [
            "shell_devices", "-gG_LINES=%(OPTM_SIZE)d" % size, "-gG_TOPICS=%(WHS_RECORDS)d" % size,
            "-gG_PAGES=%(WHS_MAX_PAGES)d" % size], work, "ghdl -r")
        self.devices = [line for line in printed.split("\n") if line.startswith("M ")]
        strings = self.read("m2m-strings.rom").split()
        self.devices += ["M 7 %X %X %s" % (i >> 12, i & 0xFFF, " ".join(strings[i:i + 256])) for i in range(0, len(strings), 256)]

    def run(self, user, card=None, back=None, roms=(), size=None):
        """Run a session from power-on. roms are the devices for cartridges and
        ROMs, size is another size of the screen, in characters."""
        devices = self.devices + ["R %X" % device for device in roms]
        if size:
            devices += ["M FF %X %X %X" % (adapter, word, size[0] << 8 | size[1]) for adapter in (0x10, 0x11) for word in (0, 2)]
        for slot, inserted in ((0, card), (1, back)):
            if inserted:
                devices.append("S %d %s" % (slot, inserted.path))
        for name, lines in (("devices", devices), ("script", user.script)):
            with open(os.path.join(self.folder, name), "w") as f:
                f.write("\n".join(lines) + "\n")
        try:
            done = subprocess.run(["./shell_emu", self.path("m2m-rom.out"), "devices", "script", "%X" % self.browser_stack],
                                  cwd=self.folder, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, timeout=TIMEOUT)
        except subprocess.TimeoutExpired:
            raise TestbedError("the firmware did not come to the end of the script within %d seconds" % TIMEOUT)
        output = done.stdout.decode("latin-1")
        if done.returncode != 0 or "\n@STACK" not in output:
            raise TestbedError("shell_emu failed (status %d):\n%s" % (done.returncode, output[-2000:]))
        trace = Trace(output)
        self.check_limits(trace)
        return trace

    def check_limits(self, trace):
        """What the hardware does not forgive, although the emulator goes on."""
        heap_end = self.labels["HEAP"] + self.labels["MENU_HEAP_SIZE"] + self.labels["HEAP_SIZE"]
        if trace.of("WRITE"):
            raise TestbedError("the firmware writes into a read-only device or into itself: %s" % trace.of("WRITE")[0])
        if trace.banks > 63:
            raise TestbedError("the firmware uses register bank %d, but QNICE has only the banks 0 to 63" % trace.banks)
        if trace.stack < heap_end:
            raise TestbedError("the general stack ran %d words into the heap" % (heap_end - trace.stack))
