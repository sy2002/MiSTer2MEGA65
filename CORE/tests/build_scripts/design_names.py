"""The names of the cells and pins of a board's design, read from its VHDL files.

A constraint names an object by its path, for example

    i_framework/i_video_out_clock/clki_div_reg/Q

If somebody renames the instance or the register, the constraint does nothing any more, and
Vivado only warns about it. Names(board) walks through the design from the board top on, as far
as the instances of the Vivado project go, and knows which paths there are:

- an instance: its label, and in a generate statement or a block "label.instance" or
  "label[0].instance"
- a register: the signal or port with "_reg" behind it, if a statement with a clock edge drives it,
  and "[0]" behind that if it is a vector. The number of an index is not checked.
- a memory in LUTs: the signal with "_reg_0_63_0_2/RAMA" behind it. The numbers are examples.
- a pin: a port of the instance, or C, D, Q, R, S or CE of a register, or CLK of a memory
- a port of the board top. Whether an index fits is not checked.

Names are compared in upper and lower case, as Vivado does. This is no synthesis: the module
does not know whether Vivado merges a register or removes it. It does not look into Verilog
modules, and a name behind one of them always counts as found.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import collections
import functools
import re
import sys
from pathlib import Path
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parent.parent.parent.parent
sys.path.insert(0, str(ROOT / "M2M" / "tools"))
sys.dont_write_bytecode = True
import cut_entity  # noqa: E402
import vhdl_reader  # noqa: E402

REGISTER_PINS = {"C", "D", "Q", "R", "S", "CE"}
MEMORY = "_reg_0_63_0_2/RAMA"
MEMORY_PINS = {"CLK"}

# children: [(name, unit)], registers: names, ports: names of the ports, or None if nobody knows them
Entity = collections.namedtuple("Entity", "children registers ports")


def outer_labels(code):
    """Return a function that gives the labels of the generate statements and blocks around a position,
    as a prefix for the names in them."""
    events = []                                         # (position, label with the index, or None at the end)
    for match in re.finditer(r"\b(\w+)\s*:\s*(if|case|for)\b(?:(?!\bthen\b|\bloop\b|;).)*?\bgenerate\b"
                             r"|\b(\w+)\s*:\s*block\b|\bend\s+(?:generate|block)\b", code, re.I | re.S):
        label = match.group(1) or match.group(3)
        events.append((match.end(), label and label + ("[0]" if (match.group(2) or "").lower() == "for" else "")))

    def prefix(position):
        stack = []
        for where, label in events:
            if where > position:
                break
            stack.append(label) if label else stack.pop()
        return "".join(label + "." for label in stack)
    return prefix


def ports_with_case(declaration):
    return [port.name for port in vhdl_reader.ports_of(declaration).values()]


def read_entities(code):
    """Return {name in lower case: Entity} of the entities in a VHDL file."""
    result = {}
    declarations = list(cut_entity.find_entities(code))
    for name, start, end in declarations:
        head = re.search(r"\barchitecture\s+\w+\s+of\s+" + name + r"\s+is\b", code, re.I)
        body = code[head.end():] if head else ""
        other = re.search(r"\barchitecture\s+\w+\s+of\s+\w+\s+is\b", body, re.I)
        body = body[:other.start()] if other else body
        prefix = outer_labels(body)

        children = []
        for instance in vhdl_reader.instances(body):
            at = re.search(r"\b" + instance.label + r"\s*:\s*(?:entity\b|component\b|[\w.]+\s+(?:generic|port)\s+map\b)",
                           body, re.I)
            children.append((prefix(at.start()) + instance.label, instance.unit))

        # The type of a signal or a port decides whether its register has an index
        types = {port.name: port.type for port in vhdl_reader.ports_of(code[start:end]).values()}
        for match in re.finditer(r"\bsignal\s+([\w\s,]+?)\s*:\s*([^;:]+)", body, re.I):
            types.update({signal: match.group(2) for signal in re.split(r"\s*,\s*", match.group(1))})
        declared = {signal.lower(): signal for signal in types}     # Vivado writes a name as in its declaration

        driven = set()                                  # (prefix, signal)
        for process in re.finditer(r"\bprocess\b(.*?)\bend\s+process\b", body, re.I | re.S):
            if re.search(r"\b(?:rising|falling)_edge\b|'event\b", process.group(1), re.I):
                targets = re.findall(r"(?:;|\bthen\b|\belse\b|\bbegin\b|\bloop\b|=>)\s*(\w+)\s*(?:\([^;]*?\)|\.\w+)*\s*<=",
                                     process.group(1), re.I)
                driven |= {(prefix(process.start()), target) for target in targets}
        for statement in re.finditer(r"(\w+)\s*(?:\([^;]*?\))?\s*<=[^;]*\bwhen\s+(?:rising|falling)_edge\b", body, re.I):
            driven.add((prefix(statement.start()), statement.group(1)))
        registers = set()
        for where, target in driven:
            target = declared.get(target.lower())
            if target:
                kind = types[target].strip().lower()
                vector = re.match(r"(?:std_u?logic_vector|unsigned|signed)\b", kind)
                scalar = re.match(r"std_u?logic\b(?!_)|boolean\b", kind)
                if not scalar:
                    registers.add(where + target + "_reg[0]")
                if not vector:
                    registers.add(where + target + "_reg")
                if not vector and not scalar:
                    registers.add(where + target + MEMORY)
        result[name.lower()] = Entity(children, registers, ports_with_case(code[start:end]))
    return result


@functools.lru_cache(maxsize=None)                      # the boards share most of the files
def entities_of(path):
    return read_entities(cut_entity.blank_comments(path.read_text(encoding="latin-1")))


class Names:
    def __init__(self, board, root=ROOT):
        entities = {}
        for item in ElementTree.parse(str(root / "CORE" / f"CORE-{board}.xpr")).getroot().iter("File"):
            path = root / "CORE" / item.get("Path").replace("$PPRDIR/", "")
            if path.suffix.lower() in (".vhd", ".vhdl") and path.is_file():
                entities.update(entities_of(path))
        for library in ("unisim", "xpm"):
            text = (ROOT / "M2M/vhdl/tests/stubs" / f"{library}_vcomponents.vhd").read_text()
            for match in re.finditer(r"\bcomponent\s+(\w+)\b(.*?)\bend\s+component\b",
                                     cut_entity.blank_comments(text), re.I | re.S):
                entities.setdefault(match.group(1).lower(), Entity([], set(), ports_with_case(match.group(2))))

        self.instances = {}                             # path: names of the ports, or None
        self.registers = set()

        def walk(unit, path):
            entity = entities[unit]
            self.registers.update(path + register for register in entity.registers)
            for name, child in entity.children:
                self.instances[path + name] = entities[child].ports if child in entities else None
                if child in entities:
                    walk(child, path + name + "/")
        walk("mega65_" + board.lower(), "")
        self.ports = entities["mega65_" + board.lower()].ports

    @staticmethod
    def pattern(name, regexp, hierarchical):
        """A name in a constraint file as a regular expression."""
        if regexp:
            return re.compile(name + r"\Z")
        name = re.escape(re.sub(r"\[\d+\]", "[0]", name)).replace(r"\*", ".*" if hierarchical else "[^/]*").replace(r"\?", ".")
        return re.compile(name + r"\Z")

    def cells(self, name, regexp=False, hierarchical=False):
        """Return the cells that a name stands for."""
        pattern = self.pattern(name, regexp, hierarchical)
        return [cell for cell in list(self.instances) + list(self.registers) if pattern.match(cell)]

    def pins(self, name, regexp=False, hierarchical=False):
        """Return the pins that a name stands for."""
        cell, _, pin = name.rpartition("/")
        pattern = self.pattern(pin, regexp, False)
        result = []
        for found in self.cells(cell, regexp, hierarchical):
            if found in self.registers:
                ports = MEMORY_PINS if found.endswith(MEMORY) else REGISTER_PINS
            else:
                ports = self.instances[found] or ()
            result += [found + "/" + port for port in ports if pattern.match(port)]
        return result

    def has_port(self, name):
        """Return whether the board top has a port that a name stands for."""
        pattern = self.pattern(re.sub(r"\[[^][]*\]$", "", name), False, True)
        return any(pattern.match(port) for port in self.ports)

    def is_known(self, name, regexp=False, hierarchical=False):
        """Return whether there is such a cell or pin, or whether the name is inside of a module that is
        not in VHDL."""
        if self.cells(name, regexp, hierarchical) or self.pins(name, regexp, hierarchical):
            return True
        parts = name.split("/")
        outside = [cell for i in range(1, len(parts)) for cell in ([] if regexp else self.cells("/".join(parts[:i])))]
        return any(cell in self.instances and self.instances[cell] is None for cell in outside)
