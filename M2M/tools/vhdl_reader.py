"""Read VHDL well enough to answer: which ports does an entity have, which instances are in a
file, and who drives and who reads a signal?

This is no VHDL parser. It knows the statements that wrappers and board tops are made of and
reads everything else as "may drive and may read", so that a check stays silent when it does not
understand something. GHDL or nvc checks the syntax. check.py of the board tops and check_xpr.py
use this module.

All functions expect code from cut_entity.blank_comments: without comments, and with blanks
instead of string and character literals. Names in the results are in lower case.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import collections
import re

Port = collections.namedtuple("Port", "name direction type initialized")

# kind: "entity" or "component"; library: only for entities; generics and ports: {formal: [actual]}
# with the actuals as (start, end) in the code; positional actuals have a number as the formal
Instance = collections.namedtuple("Instance", "label kind library unit generics ports")

# source: what drives, for a message; key: a number for each process, statement or port that drives;
# suffix: the index or field, "" for the whole signal; branches: the branches of generate statements
# around it, as (number of the statement, number of the branch); certain: False if the direction of a
# port is not known; shared: the port is an inout
Driver = collections.namedtuple("Driver", "source key suffix branches certain shared")

# line: of the statement; kind: if, case or for; branches: how many; complete: one of them always exists
Generate = collections.namedtuple("Generate", "line kind branches complete")


def closing(code, start):
    """Return the position of the parenthesis that closes the one at start."""
    depth = 0
    for i in range(start, len(code)):
        depth += {"(": 1, ")": -1}.get(code[i], 0)
        if depth == 0:
            return i
    raise ValueError("unbalanced parentheses")


def split(code, separator, start=0, end=None):
    """Yield (start, end) of the parts between separators that are not inside of parentheses."""
    end = len(code) if end is None else end
    depth, last = 0, start
    for i in range(start, end):
        depth += {"(": 1, ")": -1}.get(code[i], 0)
        if code[i] == separator and depth == 0:
            yield last, i
            last = i + 1
    yield last, end


def ports_of(declaration):
    """Return {name: Port} of the declaration of an entity or a component."""
    ports = collections.OrderedDict()
    start = re.search(r"\bport\s*\(", declaration, re.I)
    if start:
        for begin, end in split(declaration, ";", start.end(), closing(declaration, start.end() - 1)):
            item = declaration[begin:end]
            match = re.match(r"\s*(?:signal\s+)?([\w\s,]+):\s*(inout|in|out|buffer)?\b(.*)", item, re.I | re.S)
            if match:
                for name in match.group(1).split(","):
                    ports[name.strip().lower()] = Port(name.strip(), (match.group(2) or "in").lower(),
                                                       match.group(3).split(":=")[0].strip(), ":=" in item)
    return ports


def components_of(code):
    """Return {name: {port: Port}} of the component declarations in the code."""
    pattern = r"\bcomponent\s+(\w+)\s+(?:is\s+)?((?:generic|port)\s*\(.*?)\bend\s+component\b"
    return {match.group(1).lower(): ports_of(match.group(2)) for match in re.finditer(pattern, code, re.I | re.S)}


def association(code, start, end):
    """Return {formal: [(start, end) of the actual]} of a port map or a generic map."""
    result = collections.OrderedDict()
    for number, (begin, stop) in enumerate(split(code, ",", start, end)):
        arrow = code.find("=>", begin, stop)
        if arrow < 0:
            result[number] = [(begin, stop)]
        else:
            formal = re.sub(r"\s+", " ", code[begin:arrow]).strip().lower()
            result.setdefault(formal, []).append((arrow + 2, stop))
    return result


def instances(code):
    """Return all instances of entities and components in the code."""
    result = []
    pattern = (r"\b(\w+)\s*:\s*(?:(entity)\s+(\w+)\.(\w+)(?:\s*\(\s*\w+\s*\))?|(component)\s+([\w.]+)"
               r"|([\w.]+)(?=\s+(?:generic|port)\s+map\b))")
    for match in re.finditer(pattern, code, re.I):
        maps, pos = {"generic": {}, "port": {}}, match.end()
        while True:
            head = re.compile(r"\s*(generic|port)\s+map\s*\(", re.I).match(code, pos)
            if not head:
                break
            pos = closing(code, head.end() - 1) + 1
            maps[head.group(1).lower()] = association(code, head.end(), pos - 1)
        if match.group(2):
            kind, library, unit = "entity", match.group(3).lower(), match.group(4)
        else:
            kind, library, unit = "component", None, (match.group(6) or match.group(7)).split(".")[-1]
        result.append(Instance(match.group(1), kind, library, unit.lower(), maps["generic"], maps["port"]))
    return result


def formal_port(formal, ports):
    """Return the name of the port that a formal belongs to, for example of "data_o(7 downto 0)"."""
    if isinstance(formal, int):
        return list(ports)[formal] if formal < len(ports) else str(formal)
    words = re.findall(r"\w+", formal)
    return next((word for word in words if word in ports), words[0])


def architecture(code):
    """Return the declarations and the statements of the first architecture, in lower case."""
    head = re.search(r"\barchitecture\s+\w+\s+of\s+\w+\s+is\b", code, re.I)
    if not head:
        raise ValueError("no architecture")
    code = code[head.end():].lower()
    inside = 0                                          # nested bodies of functions and procedures
    for start, end in split(code, ";"):
        text = code[start:end]
        first = re.match(r"\s*(\w+)", text)
        word = first.group(1) if first else ""
        if not inside and word == "begin":
            return code[:start + first.start(1)], code[start + first.end(1):]
        body = re.match(r"\s*(?:pure\s+|impure\s+)?(?:function|procedure)\b", text)
        if body and re.search(r"\bis\b(?!\s*new\b)", text):
            if not re.search(r"\bbegin\s+end\b", text):        # an empty body has no semicolon
                inside += 1
        elif inside and word == "end" and not re.match(r"\s*end\s+(if|loop|case|record|units)\b", text):
            inside -= 1
    raise ValueError("no begin of the architecture")


def signals_in(declarations):
    """Return {name: Port} of the declared signals, with "signal" as the direction."""
    result = collections.OrderedDict()
    for start, end in split(declarations, ";"):
        match = re.match(r"\s*signal\s+([\w\s,]+?)\s*:(.*)", declarations[start:end], re.S)
        if match:
            for name in re.split(r"\s*,\s*", match.group(1)):
                result[name] = Port(name, "signal", match.group(2).split(":=")[0].strip(), ":=" in match.group(2))
    return result


class Scope:
    """What the reader is inside of: a process, a branch of a generate statement or a block."""

    def __init__(self, kind, key=0, source=""):
        self.kind, self.key, self.source = kind, key, source
        self.branch = 0
        self.signals = {}                               # local signals: {name: name in Usage.local}

    def next_branch(self):
        self.branch += 1
        self.signals = {}


class Usage:
    """Who drives and who reads the signals in the statements of an architecture.

    drivers: {signal: [Driver]}
    read: {name: set of the generate branches in which something reads it}
    local: {name: Port} of the signals that are declared inside of a generate statement or a block.
    Their name has the line of the declaration behind it, because a name can be there twice.
    generates: {number: Generate}
    known: names of the signals and ports
    find_ports: function that returns the ports of an Instance, or None if nobody knows them
    line: number of the line in which the statements begin
    """

    def __init__(self, declarations, statements, known, find_ports, line=1):
        self.drivers = collections.defaultdict(list)
        self.read = collections.defaultdict(set)
        self.local = collections.OrderedDict()
        self.generates = {}
        self.known = set(known)
        self.find_ports = find_ports
        self.aliases = {}
        for match in re.finditer(r"\balias\s+(\w+)\b[^;]*?\bis\s+(\w+)([^;]*);", declarations):
            self.aliases[match.group(1)] = (match.group(2), match.group(3).strip())
        self.stack = []                                 # Scopes
        self.count = 0
        for start, end in split(statements, ";"):
            text = statements[start:end]
            self.line = line + statements.count("\n", 0, end - len(text.lstrip()))
            self.segment(text)

    # -- helpers ------------------------------------------------------------------------------------

    def number(self):
        self.count += 1
        return self.count

    def branches(self):
        return tuple((scope.key, scope.branch) for scope in self.stack if scope.kind == "generate")

    def local_name(self, name):
        for scope in reversed(self.stack):
            if name in scope.signals:
                return scope.signals[name]
        return name

    def is_signal(self, name):
        return name in self.known or name in self.aliases or self.local_name(name) != name

    def reads(self, text):
        for name in re.findall(r"(?<![\w.])[a-z]\w*", text):         # not the field of a record
            name = self.local_name(name)
            while name in self.aliases:
                name = self.aliases[name][0]
            self.read[name].add(self.branches())

    def drive(self, name, suffix, source, key, certain=True, shared=False):
        self.reads(suffix)
        name = self.local_name(name)
        while name in self.aliases:
            name, prefix = self.aliases[name]
            suffix = prefix + suffix
        suffix = re.sub(r"\s+", " ", suffix).strip()
        self.drivers[name].append(Driver(source, key, suffix, self.branches(), certain, shared))

    @staticmethod
    def name_and_suffix(text):
        """Return (name, suffix, end) of the name at the beginning of the text, or None."""
        match = re.match(r"\s*([a-z]\w*)", text)
        if not match:
            return None
        pos = match.end()
        while True:
            more = re.compile(r"\s*(\.\s*\w+|\()").match(text, pos)
            if not more:
                return match.group(1), text[match.end():pos], pos
            pos = closing(text, more.end() - 1) + 1 if more.group(1) == "(" else more.end()

    def assignment(self, text, source, key):
        """Handle "target <= ..." and return whether the text is an assignment to a signal."""
        targets = []
        aggregate = re.match(r"\s*\(", text)
        if aggregate:
            pos = closing(text, aggregate.end() - 1) + 1
            for start, end in split(text, ",", aggregate.end(), pos - 1):
                item = text[start:end].split("=>")[-1]
                found = self.name_and_suffix(item)
                if found:
                    targets.append(found)
        else:
            found = self.name_and_suffix(text)
            if not found:
                return False
            targets, pos = [found], found[2]
        arrow = re.compile(r"\s*<=").match(text, pos)
        if not arrow:
            return False
        for name, suffix, _ in targets:
            self.drive(name, suffix, source, key)
        self.reads(text[arrow.end():])
        return True

    def unknown(self, text, source, key):
        """A call of a procedure, for example: its arguments may be driven and read."""
        self.reads(text)
        for name in re.findall(r"\b[a-z]\w*", text):
            self.drive(name, "", source, key, certain=False)

    def instance(self, text):
        found = instances(text)[0]
        for actuals in found.generics.values():
            for start, end in actuals:
                self.reads(text[start:end])
        ports = self.find_ports(found)
        for formal, actuals in found.ports.items():
            port = ports.get(formal_port(formal, ports)) if ports else None
            direction = port.direction if port else None
            source = "{0} of instance {1} in line {2}".format(port.name if port else formal, found.label, self.line)
            for start, end in actuals:
                actual = text[start:end].strip()
                if actual == "open":
                    continue
                if direction in ("in", "inout", None):
                    self.reads(actual)
                if direction == "in":
                    continue
                name, suffix, _ = self.name_and_suffix(actual) or ("", "", 0)
                if not self.is_signal(name):
                    # a conversion around the signal, for example std_logic_vector(data)
                    name = next((n for n in re.findall(r"\w+", actual) if self.is_signal(n)), name)
                    suffix = ""
                if name:
                    self.drive(name, suffix, source, self.number(), direction is not None, direction == "inout")

    # -- statements ---------------------------------------------------------------------------------

    def segment(self, text):
        """Handle the text up to a semicolon. It can begin with several opening words."""
        label = ""
        while text.strip():
            if self.stack and self.stack[-1].kind == "process":
                self.sequential(text, self.stack[-1].source, self.stack[-1].key)
                return
            match = re.match(r"\s*(\w+)\s*:(?!=)", text)
            if match:
                label = match.group(1)
                rest = text[match.end():]
                if re.match(r"\s*(entity|component)\b|\s*[\w.]+\s+(generic|port)\s+map\b", rest):
                    self.instance(text)
                    return
                text = rest
                continue
            match = re.match(r"\s*end\s+(generate|block)\b", text)
            if match:
                if self.stack:
                    self.stack.pop()
                return
            if self.stack and re.match(r"\s*signal\b", text):
                for name, info in signals_in(text).items():
                    local = "{0} (declared in line {1})".format(name, self.line)
                    self.local[local] = info
                    self.stack[-1].signals[name] = local
                return
            if re.match(r"\s*(end|signal|constant|attribute|type|subtype|component|function|procedure|for\s+all)\b", text) \
               and not re.search(r"\bgenerate\b", text):
                return
            match = re.match(r"\s*(?:postponed\s+)?process\b\s*(\()?", text)
            if match:
                pos = closing(text, match.end() - 1) + 1 if match.group(1) else match.end()
                self.stack.append(Scope("process", self.number(),
                                        "{0} in line {1}".format(("process " + label).strip(), self.line)))
                text = re.sub(r"^\s*is\b", "", text[pos:])
                continue
            match = re.match(r"\s*(if|elsif|case|for)\b(.*?)\bgenerate\b", text, re.S)
            if match:
                self.reads(match.group(2))
                if match.group(1) == "elsif":
                    self.next_branch()
                else:
                    self.stack.append(Scope("generate", self.number()))
                    kind = match.group(1)
                    # The first choice of a case generate follows and starts the first branch
                    self.generates[self.stack[-1].key] = Generate(self.line, kind, int(kind != "case"), kind != "if")
                text = text[match.end():]
                continue
            match = re.match(r"\s*(?:(else)\s+(?:\w+\s*:\s*)?generate\b|when\b.*?=>)", text, re.S)
            if match and self.stack:
                self.next_branch(match.group(1) is not None)
                text = text[match.end():]
                continue
            match = re.match(r"\s*block\b(\s*\()?", text)
            if match:
                self.stack.append(Scope("block"))
                pos = closing(text, match.end() - 1) + 1 if match.group(1) else match.end()
                text = re.sub(r"^\s*is\b", "", text[pos:])
                continue
            match = re.match(r"\s*begin\b", text)
            if match:
                text = text[match.end():]
                continue
            match = re.match(r"\s*with\b(.*?)\bselect\b\??", text, re.S)
            if match:
                self.reads(match.group(1))
                text = text[match.end():]
                continue
            if re.match(r"\s*(assert|report)\b", text):
                self.reads(text)
            else:
                key, source = self.number(), "line {0}".format(self.line)
                if not self.assignment(text, source, key):
                    self.unknown(text, source, key)
            return

    def next_branch(self, last=False):
        """The next branch of the generate statement on top of the stack begins."""
        scope = self.stack[-1]
        scope.next_branch()
        if scope.key in self.generates:
            old = self.generates[scope.key]
            self.generates[scope.key] = old._replace(branches=old.branches + 1, complete=old.complete or last)

    def sequential(self, text, source, key):
        """Handle the text up to a semicolon inside of a process."""
        while text.strip():
            if re.match(r"\s*end\s+(postponed\s+)?process\b", text):
                self.stack.pop()
                return
            match = re.match(r"\s*(?:pure\s+|impure\s+)?(?:function|procedure)\b.*?\bis\b(?!\s*new\b)", text, re.S)
            if match:                                   # the statements of its body follow
                text = text[match.end():]
                continue
            if re.match(r"\s*(variable|constant|type|subtype|file|alias|attribute|shared|use|pure|impure|function|procedure)\b", text):
                self.reads(text)
                return
            match = re.match(r"\s*(?:if|elsif)\b(.*?)\bthen\b|\s*case\b\??(.*?)\bis\b|\s*when\b(.*?)=>"
                             r"|\s*(?:for|while)\b(.*?)\bloop\b|\s*with\b(.*?)\bselect\b\??"
                             r"|\s*(?:begin|else|loop)\b|\s*\w+\s*:(?!=)", text, re.S)
            if match:
                for group in match.groups():
                    self.reads(group or "")
                text = text[match.end():]
                continue
            if re.match(r"\s*(end|null)\b", text):
                return
            if re.match(r"\s*(wait|assert|report|exit|next|return)\b", text) or \
               re.match(r"[^<=]*:=", text):             # a variable
                self.reads(text)
            elif not self.assignment(text, source, key):
                self.unknown(text, source, key)
            return


def numbers(suffix):
    """Return (lowest, highest) of an index or a range in numbers, or None."""
    match = re.match(r"\(\s*(\d+)(?:\s*(?:downto|to)\s*(\d+))?\s*\)$", suffix)
    if not match:
        return None
    return tuple(sorted((int(match.group(1)), int(match.group(2) or match.group(1)))))


def overlap(first, second):
    """Whether two suffixes can mean the same bits. Unclear cases count as no."""
    if first == second or not first or not second:
        return True
    a, b = numbers(first), numbers(second)
    return a is not None and b is not None and a[0] <= b[1] and b[0] <= a[1]


def second_driver(drivers):
    """Return two drivers that drive the same signal at the same time, or None.

    Drivers in different generate statements, or in different branches of one, are not compared: the
    conditions may exclude each other. A signal at an inout port may have several drivers.
    """
    if any(driver.shared for driver in drivers):
        return None
    for i, first in enumerate(drivers):
        for second in drivers[i + 1:]:
            together = all(a == b for a, b in zip(first.branches, second.branches))
            if first.key != second.key and first.certain and second.certain and together and \
               overlap(first.suffix, second.suffix):
                return first, second
    return None


def undriven_bits(drivers, signal_type):
    """Return the bits of a vector that nothing drives, for example "7 downto 4", or None. The answer
    is None as well if an index or the range of the type is not a number, and for an array of vectors
    such as t_words(1 downto 0)(31 downto 0)."""
    match = re.match(r"[\w.\s]+(\(\s*\d+\s+(?:downto|to)\s+\d+\s*\))\s*$", signal_type.lower())
    bits = numbers(match.group(1)) if match else None
    driven = [numbers(driver.suffix) for driver in drivers]
    if not bits or None in driven or not all(driver.certain for driver in drivers):
        return None
    missing = [bit for bit in range(bits[0], bits[1] + 1) if not any(low <= bit <= high for low, high in driven)]
    if not missing:
        return None
    parts = []                                          # neighbors belong together
    for bit in missing:
        if parts and parts[-1][1] == bit - 1:
            parts[-1][1] = bit
        else:
            parts.append([bit, bit])
    return ", ".join(str(low) if low == high else "{0} downto {1}".format(high, low) for low, high in reversed(parts))


def undriven_branch(drivers, places, generates):
    """Return the Generate that leaves a signal without a driver, or None.

    That is so if all drivers are inside of one "if generate", one of its branches has no driver (or
    there is no "else"), and something reads the signal there or outside of all conditions. "places"
    are the branches in which the signal is read, () for an output. Drivers in several statements are
    not examined: together they may cover every case. The same is true for an "if generate" inside of
    a "for generate": it may be on in some of the steps only.
    """
    def conditions(branches):
        return [(key, branch) for key, branch in branches if generates[key].kind != "for"]

    first = [conditions(driver.branches)[:1] for driver in drivers]
    if [] in first or len({key for ((key, _),) in first}) != 1:
        return None
    if any(generates[driver.branches[0][0]].kind == "for" for driver in drivers):
        return None
    key = first[0][0][0]
    generate = generates[key]
    start = 1 if generate.kind == "case" else 0         # the first choice has the number 1
    without = set(range(start, start + generate.branches)) - {branch for ((_, branch),) in first}
    for place in places:
        around = dict(conditions(place))
        if around.get(key) in without or (not around and (without or not generate.complete)):
            return generate
    return None
