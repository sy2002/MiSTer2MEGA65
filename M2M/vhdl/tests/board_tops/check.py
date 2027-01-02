#!/usr/bin/env python3
"""Check the wiring between the board tops, the framework and the core without Vivado.

    check.py [--root <repository>] [--without-ghdl]

A signal between the framework and the core passes through six files: framework.vhd,
CORE/vhdl/mega65.vhd and the four board tops. Vivado reports a forgotten port after
minutes, only for the board that is built, and not at all if the port is an output or
has a default value. This script looks at all four boards within seconds:

1. Every instance of an entity in the tops and in framework.vhd names every port. A port
   that is not used is connected to "open". The generic G_BOARD names the right board.
   In the tops, framework and MEGA65_Core the name of a port ends with its direction:
   _i, _o or _io. The floppy ports f_* of the core go to the pins of the same name.
2. In the tops and in framework.vhd every signal has a driver and a reader, and
   framework.vhd reads all its inputs. The tops, framework.vhd, mega65.vhd and main.vhd
   drive all their outputs. A vector needs a driver for every bit, and a signal that only one branch
   of an "if generate" drives needs one in the other branches too, but bits that only one
   branch drives are not found. Nothing in these files has two drivers.
3. Every bit of every port of a top has one pin and an I/O standard in the constraint
   files, no pin is used twice, and the constraints name only ports that exist.
4. GHDL analyzes the tops against the real declarations of all entities in them, and
   framework.vhd against those of the entities in it. Then it elaborates the tops with
   the real framework.vhd. This finds wrong names, types and widths.

README.md says what the script does not see. test_check.py tests the script itself.

Needs GHDL ($GHDL or ghdl on the path). The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import argparse
import collections
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", "..", "..", ".."))
sys.path.insert(0, os.path.join(REPO, "M2M", "tools"))
sys.dont_write_bytecode = True
import cut_entity  # noqa: E402
import vhdl_reader  # noqa: E402

BOARDS = ("r3", "r4", "r5", "r6")
LIBRARIES = ("unisim", "xpm")

# Pins that no top drives: the JTAG port of the keyboard controller is not used.
UNDRIVEN_PINS = {"kb_tck_o", "kb_tms_o", "kb_tdi_o", "kb_jtagen_o"}

# Signals that a board has no use for: the audio output of R3 needs no reset.
UNREAD_SIGNALS = {("r3", "audio_reset")}

# Ports whose name does not end with the direction, and their direction: the pins of the debug header.
OTHER_NAMES = {"dbg_io_10": "inout", "dbg_io_11": "inout"}

GHDL_FLAGS = ["--std=08", "-frelaxed", "-P."]

errors = []


def error(text):
    errors.append(text)
    print("   " + text)


# --------------------------------------------------------------------------------------------------
# Reading VHDL
# --------------------------------------------------------------------------------------------------

def read(path):
    with open(path, encoding="latin-1") as f:
        return f.read()


def stub_of(library):
    return os.path.join(REPO, "M2M/vhdl/tests/stubs", library + "_vcomponents.vhd")


class Sources:
    """All entities and packages of the framework and the core."""

    def __init__(self, root):
        self.root = root
        self.files = {}         # entity: path
        self.ports = {}         # entity: ports
        self.board_generic = set()  # entities with the generic G_BOARD
        self.packages = {}      # package: path
        self.code = {}          # path: code without comments
        paths = [os.path.join(root, "M2M/QNICE/vhdl/tools.vhd")]
        for folder in ("M2M/vhdl", "CORE/vhdl"):
            for pattern in ("**/*.vhd", "**/*.vhdl"):
                paths += sorted(glob.glob(os.path.join(root, folder, pattern), recursive=True))
        for path in paths:
            if re.search(r"/(tests?|democore)/", path[len(root):]) or not os.path.isfile(path):
                continue
            code = self.code[path] = cut_entity.blank_comments(read(path))
            for name, start, end in cut_entity.find_entities(code):
                self.files.setdefault(name.lower(), path)
                self.ports.setdefault(name.lower(), vhdl_reader.ports_of(code[start:end]))
                if re.search(r"\bG_BOARD\s*:", code[start:end], re.I):
                    self.board_generic.add(name.lower())
            for match in re.finditer(r"^\s*package\s+(\w+)\s+is\b", code, re.I | re.M):
                self.packages.setdefault(match.group(1).lower(), path)
        self.components = {}    # components of the Xilinx libraries: ports
        for library in LIBRARIES:
            self.components.update(vhdl_reader.components_of(cut_entity.blank_comments(read(stub_of(library)))))

    def entity_instances(self, path):
        return [i for i in vhdl_reader.instances(self.code[path]) if i.kind == "entity" and i.library == "work"]

    def children(self, path):
        """The entities that a file instantiates."""
        return list(collections.OrderedDict((i.unit, None) for i in self.entity_instances(path)))

    def usage(self, path):
        """Return ({name: Port} of the declared signals, Usage) of the architecture in a file."""
        code = self.code[path]
        declarations, statements = vhdl_reader.architecture(code)
        local = vhdl_reader.components_of(declarations)

        def find_ports(instance):
            if instance.kind == "entity":
                return self.ports.get(instance.unit)
            return local.get(instance.unit) or self.components.get(instance.unit) or self.ports.get(instance.unit)

        signals = vhdl_reader.signals_in(declarations)
        known = list(signals) + list(self.ports[cut_entity.find_entities(code)[0][0].lower()])
        line = code.count("\n", 0, len(code) - len(statements)) + 1
        usage = vhdl_reader.Usage(declarations, statements, known, find_ports, line)
        signals.update(usage.local)
        return signals, usage

    def packages_of(self, paths):
        """The package files that the files need, in the order of their dependencies."""
        order = []

        def add(path):
            for name in re.findall(r"\bwork\.(\w+)", self.code[path]):
                package = self.packages.get(name.lower())
                if package and package != path and package not in order:
                    add(package)
                    if package not in order:
                        order.append(package)

        for path in paths:
            add(path)
        return order


# --------------------------------------------------------------------------------------------------
# 1. and 2. Port maps, drivers and readers
# --------------------------------------------------------------------------------------------------

def check_port_maps(sources, path, board=None):
    name = os.path.basename(path)
    for instance in sources.entity_instances(path):
        ports = sources.ports.get(instance.unit)
        if ports is None:
            error("{0}: {1}: no source file for entity {2}".format(name, instance.label, instance.unit))
            continue
        connected = [vhdl_reader.formal_port(formal, ports) for formal in instance.ports]
        for port in ports:
            if port not in connected:
                error("{0}: {1} does not connect {2} of {3} (write \"=> open\" if that is right)"
                      .format(name, instance.label, port, instance.unit))
        for port in connected:
            if port not in ports:
                error("{0}: {1} connects {2}, but {3} has no such port"
                      .format(name, instance.label, port, instance.unit))
        if board and instance.unit in sources.board_generic and "g_board" not in instance.generics:
            error("{0}: {1} does not name the generic G_BOARD".format(name, instance.label))
        for start, end in instance.generics.get("g_board", []) if board else []:
            value = read(path)[start:end].strip()
            if value != "\"MEGA65_{0}\"".format(board.upper()):
                error("{0}: G_BOARD of {1} is {2}".format(name, instance.label, value))


def check_floppy_pins(sources, path):
    """Each floppy port of the core belongs to one pin: two swapped ones can make the drive write."""
    name = os.path.basename(path)
    for instance in sources.entity_instances(path):
        for port, actuals in instance.ports.items() if instance.unit == "mega65_core" else ():
            for start, end in actuals if str(port).startswith("f_") else ():
                actual = sources.code[path][start:end].strip()
                if actual.lower() != port:
                    error("{0}: {1} connects the floppy port {2} to {3}".format(name, instance.label, port, actual))


def check_directions(sources, entity):
    for port, info in sources.ports[entity].items():
        directions = [direction for suffix, direction in (("_i", "in"), ("_o", "out"), ("_io", "inout"))
                      if port.endswith(suffix)]
        if info.direction not in directions and info.direction != OTHER_NAMES.get(port):
            error("{0}: the port {1} has the direction {2}, which does not fit its name"
                  .format(entity, info.name, info.direction))


def undriven(usage, name, info, places):
    """Return a message with a place for the name if a signal or an output, or a part of it, has no
    driver. "places" are the generate branches in which something reads it."""
    drivers = usage.drivers.get(name)
    if not drivers:
        return "nothing drives {0}"
    if info.initialized:
        return None
    bits = vhdl_reader.undriven_bits(drivers, info.type)
    if bits:
        return "nothing drives bit " + bits + " of {0}"
    generate = vhdl_reader.undriven_branch(drivers, places, usage.generates)
    if generate:
        return "{0} has no driver" + " in some branch of the generate statement in line {0}".format(generate.line)
    return None


def check_drivers(sources, path, usage):
    """Every output has a driver or a default value, and nothing has two drivers."""
    name = os.path.basename(path)
    entity = cut_entity.find_entities(sources.code[path])[0][0].lower()
    bidirectional = set()
    for port, info in sources.ports[entity].items():
        if info.direction == "inout":
            bidirectional.add(port)
            if port not in usage.drivers and not info.initialized:
                error("{0}: nothing drives the output {1}".format(name, info.name))
        elif info.direction != "in" and not info.initialized and port not in UNDRIVEN_PINS:
            message = undriven(usage, port, info, [()])
            if message:
                error("{0}: {1}".format(name, message.format("the output " + info.name)))
    for signal, drivers in usage.drivers.items():
        two = vhdl_reader.second_driver(drivers) if signal not in bidirectional else None
        if two:
            error("{0}: {1} has two drivers: {2} and {3}".format(name, signal, two[0].source, two[1].source))


def check_core_outputs(sources):
    """MEGA65_Core drives each of its outputs. Many of them are low active, and a floppy drive or a
    cartridge must not see the level that synthesis chooses for an output without a driver. The entity
    main (CORE/vhdl/main.vhd) is the machine inside of it, and mega65.vhd only passes its outputs on."""
    for entity in ("mega65_core", "main"):
        if entity in sources.files:
            path = sources.files[entity]
            check_drivers(sources, path, sources.usage(path)[1])


def check_framework_inputs(sources, path):
    """framework.vhd uses each of its inputs. A core may ignore inputs, so this is no rule for mega65.vhd."""
    usage = sources.usage(path)[1]
    for port, info in sources.ports["framework"].items():
        if info.direction == "in" and port not in usage.read:
            error("{0}: nothing reads the input {1}".format(os.path.basename(path), info.name))


def check_signals(sources, path, board=None):
    """Every signal has a driver and a reader. framework.vhd may declare a signal and not use it at all."""
    name = os.path.basename(path)
    signals, usage = sources.usage(path)
    for signal, info in signals.items():
        message = undriven(usage, signal, info, usage.read.get(signal, ()))
        if message and (board or signal in usage.drivers or signal in usage.read):
            error("{0}: {1}".format(name, message.format("the signal " + signal)))
        elif signal not in usage.read and signal in usage.drivers and (board, signal) not in UNREAD_SIGNALS:
            error("{0}: nothing reads the signal {1}".format(name, signal))
    check_drivers(sources, path, usage)


# --------------------------------------------------------------------------------------------------
# 3. Constraints
# --------------------------------------------------------------------------------------------------

def port_bits(name, ports):
    """Return the names of all bits, as the constraint files write them."""
    bits = []
    for info in ports.values():
        if re.match(r"std_u?logic$", info.type, re.I):
            bits.append(info.name)
            continue
        match = re.search(r"\(\s*(\d+)\s+(?:downto|to)\s+(\d+)\s*\)$", info.type, re.I)
        if match:
            low, high = sorted(int(x) for x in match.groups())
            bits += ["{0}[{1}]".format(info.name, i) for i in range(low, high + 1)]
        else:
            error("{0}: cannot read the type of {1}: {2}".format(name, info.name, info.type))
    return bits


def port_patterns(line):
    """Yield the names in all [get_ports ...] of a line."""
    for match in re.finditer(r"\[\s*get_ports\b", line):
        depth, end = 1, match.end()
        while end < len(line) and depth:
            depth += {"[": 1, "]": -1}.get(line[end], 0)
            end += 1
        words = re.sub(r"\[\s*list\b", " ", line[match.end():end - 1])
        if re.search(r"\s-(regexp|filter|of_objects)\b", words):
            continue                                    # needs Vivado
        for word in re.sub(r"[{}\"]", " ", words).split():
            if word.count("]") > word.count("["):       # the end of "[list ...]"
                word = word[:-1]
            if word and not word.startswith("-") and "$" not in word:
                yield word


def check_pins(sources, board):
    top = "mega65_" + board
    bits = port_bits(top, sources.ports[top])
    board_file = "M2M/MEGA65-{0}.xdc".format(board.upper())
    pin_of, standard_of, port_at = {}, {}, {}
    for name in (board_file, "M2M/common.xdc", "CORE/CORE.xdc"):
        text = re.sub(r"\\\n", " ", read(os.path.join(sources.root, name)))
        for number, line in enumerate(text.split("\n"), 1):
            line = re.sub(r"(^|;)\s*#.*", "", line)
            ports = []
            for pattern in port_patterns(line):
                regex = re.escape(pattern).replace(r"\*", ".*").replace(r"\?", ".")
                found = [bit for bit in bits if re.match(regex + r"(\[\d+\])?$", bit)]
                ports += found
                if not found:
                    error("{0}:{1}: {2} has no port {3}".format(name, number, top, pattern))
            pin = re.search(r"\bPACKAGE_PIN\s+(\w+)", line)
            standard = re.search(r"\bIOSTANDARD\s+(\w+)", line)
            for port in ports:
                if standard:
                    standard_of[port] = standard.group(1)
                if pin:
                    if port in pin_of:
                        error("{0}:{1}: second pin for {2}".format(name, number, port))
                    if port_at.get(pin.group(1), port) != port:
                        error("{0}:{1}: pin {2} belongs to {3} and to {4}"
                              .format(name, number, pin.group(1), port_at[pin.group(1)], port))
                    pin_of[port] = pin.group(1)
                    port_at[pin.group(1)] = port
    for bit in bits:
        if bit not in pin_of:
            error("{0}: no pin for {1}".format(board_file, bit))
        elif bit not in standard_of:
            error("{0}: no I/O standard for {1}".format(board_file, bit))
    return len(bits)


# --------------------------------------------------------------------------------------------------
# 4. GHDL
# --------------------------------------------------------------------------------------------------

class Ghdl:
    def __init__(self, folder):
        self.program = os.environ.get("GHDL", "ghdl")
        self.folder = folder
        if not shutil.which(self.program):
            raise SystemExit("RESULT: FAIL GHDL not found")

    def run(self, what, *arguments):
        result = subprocess.run([self.program] + list(arguments), cwd=self.folder, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, universal_newlines=True)
        if result.returncode != 0:
            lines = result.stdout.replace(self.folder + "/", "").splitlines()
            first = next((line for line in lines if "error" in line), "no message")
            error("{0}: GHDL: {1}".format(what, re.sub(r"^.*?error:\s*", "", first)))
            for line in lines[:12]:
                print("      " + line)
        return result.returncode == 0

    def analyze(self, what, *files):
        return self.run(what, "-a", *(GHDL_FLAGS + list(files)))

    def elaborate(self, what, unit):
        # GHDL compares the widths of ports and assignments when the elaborated design starts.
        return self.run(what, "-e", *(GHDL_FLAGS + [unit])) and \
               self.run(what, "-r", *(GHDL_FLAGS + [unit, "--stop-time=1ns"]))


def cut(sources, entity, folder):
    path = os.path.join(folder, entity + ".vhd")
    with open(path, "w", encoding="latin-1") as f:
        f.write(cut_entity.cut(read(sources.files[entity]), entity))
    return path


def check_ghdl(sources, tops, framework):
    folder = tempfile.mkdtemp(prefix="m2m-board-tops.")
    try:
        ghdl = Ghdl(folder)
        for library in LIBRARIES:
            ghdl.run("stub of the library " + library, "-a", "--std=08", "--work=" + library, stub_of(library))

        parts = []
        for path in tops.values():
            parts += [name for name in sources.children(path) if name not in parts]
        inner = [name for name in sources.children(framework) if name not in parts]
        missing = [name for name in parts + inner if name not in sources.files]
        if missing:
            return                                  # already reported
        if "qnice_tools" not in sources.packages and any("work.qnice_tools" in code.lower() for code in sources.code.values()):
            error("M2M/QNICE/vhdl/tools.vhd is missing: git submodule update --init --recursive")
            return
        files = sources.packages_of(list(tops.values()) + [sources.files[name] for name in parts])
        files += [cut(sources, name, folder) for name in parts]
        if not ghdl.analyze("packages and entity declarations", *files):
            return
        for path in tops.values():
            name = os.path.basename(path)
            if ghdl.analyze(name, path):
                print("   {0}: analyzed".format(name))

        # The same tops with the real framework instead of its declaration
        done = set(files)
        files = [f for f in sources.packages_of([framework] + [sources.files[name] for name in inner]) if f not in done]
        files += [cut(sources, name, folder) for name in inner]
        if ghdl.analyze("entities inside of framework.vhd", *files) and ghdl.analyze("framework.vhd", framework):
            for board, path in tops.items():
                name = "framework.vhd in " + os.path.basename(path)
                if ghdl.analyze(name, path) and ghdl.elaborate(name, "mega65_" + board):
                    print("   {0}: analyzed and elaborated".format(name))
    finally:
        shutil.rmtree(folder)


# --------------------------------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description="Check the board tops against the framework and the core")
    parser.add_argument("--root", default=REPO, help="repository to check (default: the one with this script)")
    parser.add_argument("--without-ghdl", action="store_true", help="only the checks that need no simulator")
    arguments = parser.parse_args()
    root = os.path.abspath(arguments.root)

    sources = Sources(root)
    framework = os.path.join(root, "M2M/vhdl/framework.vhd")
    tops = collections.OrderedDict((b, os.path.join(root, "M2M/vhdl/top_mega65-{0}.vhd".format(b))) for b in BOARDS)

    print("port maps, drivers and readers")
    for board, path in tops.items():
        check_port_maps(sources, path, board)
        check_floppy_pins(sources, path)
        check_directions(sources, "mega65_" + board)
        check_signals(sources, path, board)
    for entity in ("framework", "mega65_core"):
        check_directions(sources, entity)
    check_port_maps(sources, framework)
    check_signals(sources, framework)
    check_framework_inputs(sources, framework)
    check_core_outputs(sources)
    print("   {0} ports of framework, {1} ports of MEGA65_Core"
          .format(len(sources.ports["framework"]), len(sources.ports["mega65_core"])))

    print("pins")
    for board in BOARDS:
        print("   {0}: {1} pins".format(board.upper(), check_pins(sources, board)))

    if not arguments.without_ghdl:
        print("GHDL")
        check_ghdl(sources, tops, framework)

    if errors:
        print("RESULT: FAIL {0} error{1}, the first one: {2}".format(len(errors), "s" * (len(errors) > 1), errors[0]))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
