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

It also knows how many cells a name with [*] stands for, if the range of the vector or of the
generate statement is made of numbers, generics and the constants of the architecture.

Names are compared in upper and lower case, as Vivado does. This is no synthesis: the module
does not know whether Vivado merges a register or removes it. It does not look into Verilog
modules, and a name behind one of them always counts as found. A search with -hierarchical
counts as found if the word for the cell is anywhere in a Verilog file of the project.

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

# children: [(name, unit, {generic: expression})], registers: {name: range of the vector, or None},
# ports: names of the ports, or None if nobody knows them, loops: {label: range} of the generate
# statements with "for", constants: {name: expression} of the generics and of the architecture
Entity = collections.namedtuple("Entity", "children registers ports loops constants")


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


def value_of(expression, constants):
    """The value of an expression, None if it is not made of whole numbers and these constants."""
    expression = re.sub(r"[a-z]\w*", lambda m: str(constants.get(m.group(0).lower())), expression, flags=re.I)
    if not re.fullmatch(r"[\d_\s+*/()-]+", expression):
        return None
    try:
        return eval(expression.strip().replace("/", "//"))      # nothing but digits and operators
    except (SyntaxError, ZeroDivisionError):
        return None


def length_of(limits, constants):
    """The number of elements of a range, for example of "G_SIZE - 1 downto 0", or None."""
    ends = [value_of(end, constants) for end in re.split(r"\b(?:downto|to)\b", limits, flags=re.I)]
    return abs(ends[0] - ends[1]) + 1 if len(ends) == 2 and None not in ends else None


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
            generics = {formal: body[slice(*actuals[0])] for formal, actuals in instance.generics.items()}
            children.append((prefix(at.start()) + instance.label, instance.unit, generics))
        loops = dict(re.findall(r"\b(\w+)\s*:\s*for\s+\w+\s+in\s+([^;]*?)\s+generate\b", body, re.I))
        head = re.sub(r"\bport\s*\(.*", "", code[start:end], flags=re.I | re.S)     # the generics
        constants = dict(re.findall(r"\b(\w+)\s*:\s*\w+\s*:=\s*([^;]+?)\s*(?=;|\)\s*;)", head))
        constants.update(re.findall(r"\bconstant\s+(\w+)\s*:\s*\w+\s*:=\s*([^;]+)", body, re.I))
        constants = {constant.lower(): expression for constant, expression in constants.items()}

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
        registers = {}
        for where, target in driven:
            target = declared.get(target.lower())
            if target:
                kind = types[target].strip().lower()
                vector = re.match(r"(?:std_u?logic_vector|unsigned|signed)\b(?:\s*\((.*)\))?", kind, re.S)
                scalar = re.match(r"std_u?logic\b(?!_)|boolean\b", kind)
                if not scalar:
                    registers[where + target + "_reg[0]"] = vector and vector.group(1)
                if not vector:
                    registers[where + target + "_reg"] = None
                if not vector and not scalar:
                    registers[where + target + MEMORY] = None
        result[name.lower()] = Entity(children, registers, ports_with_case(code[start:end]), loops, constants)
    return result


@functools.lru_cache(maxsize=None)                      # the boards share most of the files
def entities_of(path):
    return read_entities(cut_entity.blank_comments(path.read_text(encoding="latin-1")))


@functools.lru_cache(maxsize=None)
def words_of(path):
    return set(re.findall(r"[A-Za-z_]\w*", re.sub(r"//[^\n]*|/\*.*?\*/", " ", path.read_text(encoding="latin-1"), flags=re.S)))


class Names:
    def __init__(self, board, root=ROOT):
        entities, self.verilog = {}, set()              # the words in the Verilog files
        for item in ElementTree.parse(str(root / "CORE" / f"CORE-{board}.xpr")).getroot().iter("File"):
            path = root / "CORE" / item.get("Path").replace("$PPRDIR/", "")
            if path.suffix.lower() in (".vhd", ".vhdl") and path.is_file():
                entities.update(entities_of(path))
            elif path.suffix.lower() in (".v", ".sv") and path.is_file():
                self.verilog |= words_of(path)
        for library in ("unisim", "xpm"):
            text = (ROOT / "M2M/vhdl/tests/stubs" / f"{library}_vcomponents.vhd").read_text()
            for match in re.finditer(r"\bcomponent\s+(\w+)\b(.*?)\bend\s+component\b",
                                     cut_entity.blank_comments(text), re.I | re.S):
                entities.setdefault(match.group(1).lower(), Entity([], {}, ports_with_case(match.group(2)), {}, {}))

        self.instances = {}                             # path: names of the ports, or None
        self.registers = set()
        self.lengths = {}                               # path: one length or None for each "[0]" in it

        def walk(unit, path, lengths, generics):
            entity = entities[unit]
            values = dict(generics)
            for name, expression in entity.constants.items():
                values.setdefault(name, value_of(expression, values))

            def lengths_of(name):                       # of the generate statements in front of a name
                return lengths + [length_of(entity.loops.get(label, ""), values)
                                  for label in re.findall(r"(\w+)\[0\]\.", name)]

            for name, limits in entity.registers.items():
                self.registers.add(path + name)
                self.lengths[path + name] = lengths_of(name) + [length_of(limits or "", values)] * name.endswith("[0]")
            for name, child, actuals in entity.children:
                self.instances[path + name] = entities[child].ports if child in entities else None
                self.lengths[path + name] = lengths_of(name)
                if child in entities:
                    actuals = {formal: value_of(actual, values) for formal, actual in actuals.items()}
                    walk(child, path + name + "/", lengths_of(name), actuals)
        walk("mega65_" + board.lower(), "", [], {})
        self.ports = entities["mega65_" + board.lower()].ports

    @staticmethod
    def pattern(name, options=()):
        """A name in a constraint file as a regular expression. -hierarchical looks for it on every level
        of the design. -filter compares the property NAME, which is the complete path."""
        if "-regexp" in options:
            return re.compile(name + r"\Z")
        search = "-hierarchical" in options or "-filter" in options
        name = re.escape(re.sub(r"\[\d+\]", "[0]", name)).replace(r"\*", ".*" if search else "[^/]*").replace(r"\?", ".")
        return re.compile(("(?:.*/)?" if "-hierarchical" in options else "") + name + r"\Z")

    def cells(self, name, options=()):
        """Return the cells that a name stands for."""
        pattern = self.pattern(name, options)
        return [cell for cell in list(self.instances) + list(self.registers) if pattern.match(cell)]

    def pins(self, name, options=()):
        """Return the pins that a name stands for."""
        cell, _, pin = name.rpartition("/")
        pattern = self.pattern(pin, {"-regexp"} & set(options))
        result = []
        for found in self.cells(cell, options):
            if found in self.registers:
                ports = MEMORY_PINS if found.endswith(MEMORY) else REGISTER_PINS
            else:
                ports = self.instances[found] or ()
            result += [found + "/" + port for port in ports if pattern.match(port)]
        return result

    def has_port(self, name):
        """Return whether the board top has a port that a name stands for."""
        pattern = self.pattern(re.sub(r"\[[^][]*\]$", "", name))
        return any(pattern.match(port) for port in self.ports)

    def is_known(self, name, options=()):
        """Return whether there is such a cell or pin, or whether the name is inside of a module that is
        not in VHDL."""
        if self.cells(name, options) or self.pins(name, options):
            return True
        if "-regexp" in options:
            return False
        parts = name.split("/")
        if options:
            cell = [part for part in parts if part not in REGISTER_PINS][-1:]
            word = re.sub(r"_reg(?:\[.*)?$|\[.*", "", cell[0]) if cell else ""
            return bool(re.search(r"\w", word)) and any(map(self.pattern(word).match, self.verilog))
        outside = [cell for i in range(1, len(parts)) for cell in self.cells("/".join(parts[:i]))]
        return any(cell in self.instances and self.instances[cell] is None for cell in outside)

    def number_of(self, name):
        """Return how many cells a name with [*] stands for, or how many pins with this name they have.
        None if nobody knows it."""
        cells = self.cells(name) or self.cells(name.rpartition("/")[0])
        indices = re.findall(r"\[([^]]*)\]", name)
        total = 0
        for cell in cells:
            number = 1
            for i, length in enumerate(self.lengths[cell]):
                if i >= len(indices) or not indices[i].isdigit():       # a number is one element
                    number = number and length and number * length
            if not number or len(indices) > len(self.lengths[cell]):    # the index of a pin, for example
                return None
            total += number
        return total or None
