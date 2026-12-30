#!/usr/bin/env python3
"""Read every source file of the Vivado projects with a simulator, without Vivado.

    check_sources.py <exceptions> --tool nvc|ghdl|iverilog [--root <repository>]

The files are those of CORE/CORE-R*.xpr, so a new file is checked as soon as it is in the
projects.

nvc       analyzes all VHDL files of each board and elaborates the complete design of the
          board, from the pins down to the last FIFO. This finds wrong syntax, names, types
          and widths. Takes seconds.
ghdl      analyzes the VHDL files of all boards together. It does not elaborate them, so it
          finds less than nvc, and it takes about half a minute.
iverilog  reads all Verilog and SystemVerilog files with Icarus Verilog and elaborates every
          module that no other one contains. This finds wrong syntax and names, a file that is
          missing in the projects, and a signal at the port of an instance in a generate
          block that is declared further down in the module: Vivado makes a new signal with
          the same name inside of the block, which nothing drives, and only warns about it.
          The word "generate" is optional in Verilog, and the check does not need it. The same
          name in an expression, such as the right side of an assign, is harmless, and so is
          an element or a part of a vector at a port, because it makes no new signal.
          Icarus Verilog 12.0 does not see such a signal. The check tries it out first. A version
          like this counts as a missing tool: the check stops there and says so, because a suite
          that passes looks the same as one that has checked everything.

At the border between the languages the check compares the names of the ports in both directions:
nvc and ghdl for a Verilog module in a VHDL file, where the directions and the widths have to fit
as well, and iverilog for a VHDL entity in a Verilog file. The Xilinx libraries are the stubs in
M2M/vhdl/tests/stubs.

A file that a tool cannot read, although Vivado can, is named in the list of exceptions, one
per line: the tool, the path from the root of the repository and the reason. The tools then
get an empty body in the place of the file. The check fails if a file is not readable and not
in the list, and also if a file in the list is readable: so the list always says exactly what
nobody checks. A Verilog file is only readable if the design can be elaborated with it: Icarus
Verilog uses the default values of the parameters, and stops at a mistake in a part of the
file that the design has switched off. The list of the template is CORE/tests/projects/unchecked.txt.

The last line is "RESULT: PASS" or "RESULT: FAIL ...", and "RESULT: SKIP ..." with the status 2 if
the tool is too old for the check.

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

sys.dont_write_bytecode = True
import check_xpr  # noqa: E402
import cut_entity  # noqa: E402
import vhdl_reader  # noqa: E402

TOOLS = ("nvc", "ghdl", "iverilog")
VHDL = (".vhd", ".vhdl")
VERILOG = (".v", ".sv")
NO_SOURCE = (".xdc", ".tcl")            # Vivado reads these
STUBS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "vhdl", "tests", "stubs")

# Files that a build step makes and that a design reads when it is elaborated, as paths from the
# root of the repository. The check does not need their contents.
BUILD_PRODUCTS = ("CORE/m2m-rom/m2m-rom.rom", "CORE/m2m-rom/m2m-strings.rom", "CORE/m2m-rom/video_filters.rom",
                  "M2M/QNICE/monitor/monitor.rom")

NVC = ["--std=2008", "-L", "."]
GHDL = ["-a", "--std=08", "-frelaxed", "-fsynopsys", "-P."]
IVERILOG = ["-g2012", "-t", "null", "-Wimplicit"]
LATE_DECLARATION = ["-gno-strict-declaration"]  # an older Icarus Verilog does not know it
IMPLICIT_WIRE = r"^(\S+?):(\d+): warning: implicit definition of wire '(\S+?)'"
LATE_SIGNAL = """module late(input d, output q);
if (1) begin : g
stage s(.d(any), .q(q));
end
wire any;
assign any = d;
endmodule
module stage(input d, output q);
assign q = d;
endmodule
"""

errors = []


class TooOld(Exception):
    """The tool cannot find what the check is there for."""


def error(text):
    errors.append(text)
    print("   " + text)


def kind_of(path):
    return os.path.splitext(path)[1].lower()


def read(path):
    with open(path, encoding="latin-1") as f:
        return f.read()


def read_exceptions(path):
    """Return {tool: {file: reason}}."""
    result = {tool: collections.OrderedDict() for tool in TOOLS}
    with open(path) as f:
        for number, line in enumerate(f, 1):
            words = line.split("#")[0].split(None, 2)
            if not words:
                continue
            if len(words) < 3 or words[0] not in TOOLS:
                raise SystemExit("RESULT: FAIL {0}:{1}: a line is a tool ({2}), a file and a reason"
                                 .format(os.path.basename(path), number, ", ".join(TOOLS)))
            result[words[0]][words[1]] = words[2].strip()
    return result


# --------------------------------------------------------------------------------------------------
# Verilog modules in VHDL
# --------------------------------------------------------------------------------------------------

def verilog_code(text):
    """Return a Verilog file without comments and with empty strings. The line numbers stay."""
    return re.sub(r"//[^\n]*|/\*.*?\*/|\"(?:[^\"\\\n]|\\.)*\"",
                  lambda match: '""' if match.group(0)[0] == '"' else " " + "\n" * match.group(0).count("\n"), text, flags=re.S)


def places_of(code, signal):
    """Yield (position, blocks) for each place in the body of a module where the signal stands. The blocks
    around it are named by their positions, from the outside to the inside. An "if", "for" or "case" with a
    single instance in the place of "begin" and "end" is a block, too."""
    blocks, level, start = [], 0, 0                     # start: of the current statement
    for token in re.finditer(r"[();]|\b(?:begin|end|function|endfunction|task|endtask|endcase|generate|endgenerate)\b"
                             r"|(?<![\w$])" + re.escape(signal) + r"(?![\w$])", code):
        word = token.group(0)
        if word == signal:
            if not code[:token.start()].rstrip().endswith("."):         # .name is a port of an instance
                statement = re.sub(r"^\s*:\s*\w+|^\s*`\w[^\n]*", "", code[start:token.start()], flags=re.M)
                single = re.match(r"\s*(?:(?:if|for|else|case[xz]?)\b|[^(\[:]*:(?!:))", statement)
                yield token.start(), blocks + [start] if single else list(blocks)
        elif word == "(":
            level += 1
        elif word == ")":
            level = max(level - 1, 0)
        elif word != ";" or level == 0:                 # "for (i = 0; ...)" does not end a statement
            level, start = 0, token.end()
            if word in ("begin", "function", "task"):
                blocks.append(start)
            elif word in ("end", "endfunction", "endtask") and blocks:
                blocks.pop()


def used_above(text, line, signal):
    """The simulator says that an instance in this line makes a new signal. Is there a signal with this name
    further down in the same module, outside of the generate block of the instance? A name in another
    block or in a function is another signal."""
    code = verilog_code(text)
    first = sum(len(row) + 1 for row in code.split("\n")[:line - 1])
    module = max([0] + [match.end() for match in re.finditer(r"\bmodule\b", code) if match.start() < first])
    places = list(places_of(code[module:].partition("endmodule")[0], signal))
    here = next((place for place in places if place[0] >= first - module), None)
    return here is not None and any(position > here[0] and len(blocks) < len(here[1]) and blocks == here[1][:len(blocks)]
                                    for position, blocks in places)


def verilog_modules(text):
    """Yield (name, parameters, ports) of the modules in a Verilog file. The parameters are the text of
    "#(...)", and a port is (name, direction, range as it is written)."""
    for module in re.finditer(r"\bmodule\s+(?:automatic\s+)?(\w+)(.*?)\bendmodule\b", verilog_code(text), re.S):
        head, _, body = module.group(2).partition(";")
        start = re.match(r"\s*#\s*\(", head)
        end = vhdl_reader.closing(head, start.end() - 1) + 1 if start else 0
        parameters, head = head[:end], head[end:]
        # Usually the directions are in the head. If not, each declaration in the body ends with a semicolon.
        declarations = [head] if re.search(r"\b(input|output|inout)\b", head) else \
            re.findall(r"^\s*((?:input|output|inout)\b[^;]*)", body, re.M)
        ports, direction, limits = [], None, ""
        for declaration in declarations:
            for item in re.split(r",|(?=\b(?:input|output|inout)\b)", declaration):
                match = re.search(r"\b(input|output|inout)\b", item)
                if match:
                    direction, limits, item = match.group(1), "", item[match.end():]
                item = item.split("=")[0]
                found = re.search(r"\[[^\]]*\]", item)
                limits = found.group(0) if found else limits
                names = re.findall(r"\b[A-Za-z_]\w*", re.sub(r"\[[^\]]*\]", " ", item))
                if direction and names:
                    ports.append((names[-1], direction, limits))
        yield module.group(1), parameters, ports


def empty_modules(text):
    """Return the modules of a Verilog file with empty bodies. A port becomes one bit if the file
    declares its type or the names in its range outside of the module."""
    result = ""
    for name, parameters, ports in verilog_modules(text):
        inside = set(re.findall(r"[A-Za-z_]\w*", parameters))
        ports = ["{0} {1} {2}".format(direction, limits if set(re.findall(r"[A-Za-z_]\w*", limits)) <= inside else "", port)
                 for port, direction, limits in ports]
        result += "module {0} {1} ({2});\nendmodule\n".format(name, parameters, ", ".join(ports))
    return result


def modules_of(text):
    """Return {name: {port: (direction, width)}} of the modules in a Verilog file. The width is 0 if it
    depends on a parameter. The names are in lower case, because VHDL does not care."""
    def width(limits):
        numbers = re.match(r"\[\s*(\d+)\s*:\s*(\d+)\s*\]$", limits)
        return abs(int(numbers.group(1)) - int(numbers.group(2))) + 1 if numbers else int(not limits)

    return {name.lower(): {port.lower(): (direction, width(limits)) for port, direction, limits in ports}
            for name, _, ports in verilog_modules(text)}


def parameters_of(text):
    """Return {name: [parameter]} of the modules in a Verilog file."""
    result = {}
    for name, parameters, _ in verilog_modules(text):
        inside = parameters[parameters.find("(") + 1:-1]
        items = [inside[start:end].split("=")[0] for start, end in vhdl_reader.split(inside, ",")]
        names = [re.findall(r"[A-Za-z_]\w*", item) for item in items]
        result[name.lower()] = [words[-1].lower() for words in names if words and "localparam" not in words]
    return result


def empty_architectures(text):
    """Return a VHDL file with its packages and entities, but with empty architectures."""
    code = cut_entity.blank_comments(text)
    unit = re.compile(r"^\s*(?:library\s+\w+(?:\s*,\s*\w+)*\s*;|(?:entity|package|context)\s+\w+\s+is\b|package\s+body\b"
                      r"|(?:architecture|configuration)\s+\w+\s+of\b)", re.I | re.M)
    result, pos = "", 0
    for head in re.finditer(r"\barchitecture\s+(\w+)\s+of\s+(\w+)\s+is\b", code, re.I):
        following = unit.search(code, head.end())
        end = following.start() if following else len(code)
        lines = "\n" * code.count("\n", head.start(), end)      # the line numbers stay
        result += text[pos:head.start()] + "architecture {0} of {1} is begin end;".format(*head.groups()) + lines
        pos = end
    return result + text[pos:]


def width_of(vhdl_type):
    """Return the width of a VHDL type, or 0 if it is not a number."""
    if re.match(r"std_u?logic\s*$|bit\s*$", vhdl_type, re.I):
        return 1
    match = re.search(r"\(\s*(\d+)\s+(?:downto|to)\s+(\d+)\s*\)\s*$", vhdl_type, re.I)
    return abs(int(match.group(1)) - int(match.group(2))) + 1 if match else 0


def check_verilog_instances(source, code, modules):
    """Compare the instances of Verilog modules in a VHDL file with the modules. Return the names of
    the modules that the file uses without a component declaration."""
    name = os.path.basename(source)
    direct = set()
    for unit, ports in vhdl_reader.components_of(code).items():
        for port, info in ports.items() if unit in modules else ():
            if port not in modules[unit]:
                error("{0}: the Verilog module {1} has no port {2}".format(name, unit, port))
                continue
            direction, width = modules[unit][port]
            if direction != {"in": "input", "out": "output"}.get(info.direction, "inout"):
                error("{0}: the port {1} of the Verilog module {2} is an {3}".format(name, port, unit, direction))
            if width and width_of(info.type) and width != width_of(info.type):
                error("{0}: the port {1} of the Verilog module {2} has {3} bits".format(name, port, unit, width))
    for instance in vhdl_reader.instances(code):
        if instance.unit not in modules:
            continue
        if instance.kind == "entity":
            direct.add(instance.unit)
        ports = modules[instance.unit]
        for port in [vhdl_reader.formal_port(formal, ports) for formal in instance.ports]:
            if port not in ports:
                error("{0}: {1} connects {2}, but the Verilog module {3} has no such port"
                      .format(name, instance.label, port, instance.unit))
    return direct


def entity_for(module, parameters, ports):
    """Return an entity with the parameters and ports of a Verilog module, as Vivado offers it to VHDL.
    Every parameter becomes an integer."""
    generics = "generic ({0});".format("; ".join(name + " : integer := 0" for name in parameters)) if parameters else ""
    lines = []
    for port, (direction, width) in ports.items():
        vhdl_type = "std_logic" if width == 1 else "std_logic_vector" + \
            ("({0} downto 0)".format(width - 1) if width else "")
        lines.append("{0} : {1} {2}".format(port, {"input": "in", "output": "out"}.get(direction, "inout"), vhdl_type))
    return "library ieee; use ieee.std_logic_1164.all;\nentity {0} is {1} port (\n   {2});\nend entity;\n" \
           "architecture verilog of {0} is begin end architecture;\n".format(module, generics, ";\n   ".join(lines))


def module_for(name, declaration, code):
    """Return an empty Verilog module with the generics and ports of a VHDL entity or component. The
    names are written as in the instances in the Verilog code, because VHDL does not care about upper
    and lower case. So the check does not notice when only the case is different. Vivado does: it
    stops with [Synth 8-448]."""
    spelled = {word.lower(): word for instance in re.findall(r"\b" + name + r"\b([^;]*);", code)
               for word in re.findall(r"\.\s*(\w+)\s*\(", instance)}
    generics = re.sub(r"\bgeneric\b", "port", declaration, count=1, flags=re.I) if re.search(r"\bgeneric\b", declaration, re.I) else ""
    parameters = ", ".join("parameter {0} = 0".format(spelled.get(generic, generic)) for generic in vhdl_reader.ports_of(generics))
    ports = []
    for port, info in vhdl_reader.ports_of(declaration).items():
        direction = {"in": "input", "out": "output"}.get(info.direction, "inout")
        ports.append("{0} [{1}:0] {2}".format(direction, max(width_of(info.type), 1) - 1, spelled.get(port, port)))
    return "module {0} {1} (\n   {2});\nendmodule\n".format(name, "#({0})".format(parameters) if parameters else "", ",\n   ".join(ports))


# --------------------------------------------------------------------------------------------------
# The simulators
# --------------------------------------------------------------------------------------------------

class Checker:
    def __init__(self, root, tool, exceptions, folder):
        self.root = root
        self.tool = tool
        self.program = os.environ.get(tool.upper(), tool)
        self.exceptions = exceptions
        self.folder = folder
        self.reported = set()
        if not shutil.which(self.program):
            raise SystemExit("RESULT: FAIL {0} not found".format(tool))

    def run(self, *arguments):
        """Return (status, output)."""
        result = subprocess.run([self.program] + [a for a in arguments if a], cwd=self.folder, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, universal_newlines=True, errors="replace")
        return result.returncode, result.stdout.replace(self.root + "/", "").replace(self.folder + "/", "")

    def report(self, what, status, output):
        """Print the messages of a failed run."""
        if status == 0:
            return True
        # nvc: "** Error: text" and "> file:line" below it, others: "file:line:column: error: text"
        found = re.findall(r"^\*\* (?:Error|Fatal): (?:\(init\): )?(.*)\n(?:\s*> (\S+):(\d+)$)?", output, re.M)
        if not found:
            found = [(text, source, line) for source, line, text in
                     re.findall(r"^(\S+?):(\d+):(?:\d+:)?\s*(?:error:|sorry:|(?=syntax error))\s*(.*)", output, re.M)]
        text, source, line = found[0] if found else ((output.splitlines() or ["status {0}".format(status)])[0], "", "")
        place = "{0}:{1}: ".format(source, line) if source else ""
        error("{0}: {1}{2}: {3}".format(what, place, self.tool, text))
        if output in self.reported:
            return False                                # the same on another board
        self.reported.add(output)
        lines = output.splitlines()
        first = next((i for i, line in enumerate(lines) if text in line), 0)
        for line in lines[first:first + 20]:
            print("      " + line)
        sources = sorted({source for _, source, _ in found if source})
        if len(sources) > 1:
            print("      files with errors: " + ", ".join(sources))
        return False

    def path(self, source):
        return os.path.join(self.root, source)

    # -- VHDL ---------------------------------------------------------------------------------------

    def order(self, files):
        """Return the files so that each one comes after those whose units it uses."""
        where = {unit: source for source in files for unit in check_xpr.units_of(source, self.root)[0]}
        result, seen = [], set()

        def add(source):
            if source in seen:
                return
            seen.add(source)
            _, used, components = check_xpr.units_of(source, self.root)
            for unit in sorted(used | components):
                if unit in where:
                    add(where[unit])
            result.append(source)

        for source in files:
            add(source)
        return result

    def analyze(self, *paths):
        return self.run(*((NVC + ["-a", "--relaxed"] if self.tool == "nvc" else GHDL) + list(paths)))

    def libraries(self):
        for library in ("unisim", "xpm"):
            options = ["--std=2008", "--work=" + library, "-a"] if self.tool == "nvc" else \
                      ["-a", "--std=08", "--work=" + library]
            self.report("stub of " + library, *self.run(*(options + [os.path.join(STUBS, library + "_vcomponents.vhd")])))

    def shell(self, source, make):
        """Write a copy of a file in which make() has emptied all bodies, and return its path."""
        path = os.path.join(self.folder, os.path.basename(source))
        with open(path, "w", encoding="latin-1") as f:
            f.write(make(read(self.path(source))))
        return path

    def of_other_boards(self, files, others, shared):
        """Return the files of other boards whose units the files use. Only a file that all boards share
        may do this: it has a generate statement that is off on this board."""
        known = {unit for source in files for unit in check_xpr.units_of(source, self.root)[0]}
        used = {unit for source in files if source in shared for unit in check_xpr.units_of(source, self.root)[1]}
        return [source for source in others
                if source not in files and check_xpr.units_of(source, self.root)[0] & (used - known)]

    def check_vhdl(self, name, files, verilog, others=(), shared=()):
        """Analyze the files in a new library. Return whether all of them are fine."""
        for old in glob.glob(os.path.join(self.folder, "work*")) + glob.glob(os.path.join(self.folder, "*.o")):
            shutil.rmtree(old) if os.path.isdir(old) else os.remove(old)
        modules, parameters, direct = {}, {}, set()
        for source in verilog:
            modules.update(modules_of(read(self.path(source))))
            parameters.update(parameters_of(read(self.path(source))))
        before = len(errors)
        for source in files:
            direct |= check_verilog_instances(source, cut_entity.blank_comments(read(self.path(source))), modules)
        paths = []
        for module in sorted(direct):
            paths.append(os.path.join(self.folder, module + "_verilog.vhd"))
            with open(paths[-1], "w") as f:
                f.write(entity_for(module, parameters[module], modules[module]))
        listed = []
        others = self.of_other_boards(files, others, shared)
        for source in self.order(files + others):
            if source in self.exceptions:
                listed.append(source)
            paths.append(self.shell(source, empty_architectures) if source in listed + others else self.path(source))
        if not self.report(name, *self.analyze(*paths)):
            return False
        for source in listed:
            if self.analyze(self.path(source))[0] == 0:
                error("{0}: {1} is readable, take it out of the list of exceptions".format(self.tool, source))
        print("   {0}: {1} VHDL files analyzed".format(name, len(files + others) - len(listed + others)))
        return len(errors) == before

    def elaborate(self, name, top):
        """Elaborate the design and give it the files that it opens. Their paths are relative to
        the folder in which Vivado works, or to the folder of the source file."""
        given = set()
        while True:
            status, output = self.run(*(NVC + ["-e", "--no-save", top]))
            match = re.search(r"failed to open (\S+): No such file.*?\n\s*>\s*(\S+?):\d+", output, re.S)
            if not match or match.group(1) in given:
                break
            given.add(match.group(1))
            target = os.path.normpath(os.path.join(self.folder, match.group(1)))
            names = [os.path.relpath(target, os.path.join(self.folder, "..", "..", "..")),
                     os.path.normpath(os.path.join(os.path.dirname(match.group(2)), match.group(1)))]
            found = [path for path in (os.path.join(self.root, name) for name in names) if os.path.isfile(path)]
            product = any(name.replace(os.sep, "/") in BUILD_PRODUCTS for name in names)
            if not product and not found:
                break
            os.makedirs(os.path.dirname(target), exist_ok=True)
            if product:
                with open(target, "w") as f:
                    f.write(16 * "0" + "\n")
            else:
                shutil.copy(found[0], target)
        if self.report(name, status, output):
            print("   {0}: {1} elaborated".format(name, top))

    # -- Verilog ------------------------------------------------------------------------------------

    def declarations(self, vhdl):
        """Return {name: declaration} of the VHDL entities and of the Xilinx components."""
        result = {}
        for library in ("unisim", "xpm"):
            code = cut_entity.blank_comments(read(os.path.join(STUBS, library + "_vcomponents.vhd")))
            for match in re.finditer(r"\bcomponent\s+(\w+)\b(.*?)\bend\s+component\b", code, re.I | re.S):
                result[match.group(1).lower()] = match.group(2)
        for source in vhdl:
            code = cut_entity.blank_comments(read(self.path(source)))
            result.update({name.lower(): code[start:end] for name, start, end in cut_entity.find_entities(code)})
        return result

    def run_verilog(self, options, paths, vhdl):
        """Elaborate the files, with an empty module for each VHDL entity that they use."""
        status, output = self.run(*(options + paths)) if paths else (0, "")
        missing = set(re.findall(r"Unknown module type: (\w+)", output))
        if missing:                                     # some or all of them are VHDL entities
            entities = self.declarations(vhdl)
            code = "".join(verilog_code(read(path)) for path in paths)
            shells = os.path.join(self.folder, "vhdl_entities.v")
            with open(shells, "w") as f:
                f.write("".join(module_for(unit, entities[unit.lower()], code) for unit in sorted(missing) if unit.lower() in entities))
            status, output = self.run(*(options + paths + [shells]))
        return status, output

    def late_signals(self):
        """Return the options for a late declaration, or None if the program does not work at all. An Icarus
        Verilog that does not warn about a signal above its declaration is too old, although it can read the
        files: nobody would look for these signals, and Vivado builds a design in which they are lost."""
        options = [] if "Unsupported" in self.run(*(IVERILOG + LATE_DECLARATION + [os.devnull]))[1] else LATE_DECLARATION
        probe = os.path.join(self.folder, "late_signal.v")
        with open(probe, "w") as f:
            f.write(LATE_SIGNAL)
        status, output = self.run(*(IVERILOG + options + [probe]))
        if re.search(IMPLICIT_WIRE, output, re.M):
            return options
        version = re.search(r"^Icarus Verilog version \d.*", self.run("-V")[1], re.M)
        if status == 0 and version:
            raise TooOld("found {0}, but the check needs one that warns about a signal above its declaration. Tested is "
                         "14.0 (devel), as in the OSS CAD Suite of December 2026. Without the warning nobody looks for "
                         "signals that Vivado loses".format(version.group(0)))
        first = (output.splitlines() or ["no output"])[0]
        error("{0} does not work: {1}".format(self.program, "it prints nothing about a module with a mistake" if status == 0
                                              and not output else "status {0}, {1}".format(status, first)))
        return None

    def check_verilog(self, name, files, vhdl, late):
        options = IVERILOG + ["-I" + self.path(folder) for folder in sorted({os.path.dirname(f) for f in files})] + late
        paths = collections.OrderedDict()
        # Packages come first, like in Vivado
        for source in sorted(files, key=lambda source: not re.search(r"^\s*package\s", read(self.path(source)), re.M)):
            paths[source] = self.shell(source, empty_modules) if source in self.exceptions else self.path(source)
        listed = [source for source in paths if source in self.exceptions]
        status, output = self.run_verilog(options, list(paths.values()), vhdl)
        if not self.report(name, status, output):
            return
        for source, line, signal in sorted(set(re.findall(IMPLICIT_WIRE, output, re.M))):
            text = read(self.path(source)) if source in files else ""
            if text and used_above(text, int(line), signal):
                error("{0}:{1}: a generate block connects {2} above its declaration. Vivado makes another signal of "
                      "it, which nothing drives. Move the declaration up".format(source, line, signal))
        for source in listed:                           # alone (-i: other modules are missing) and in the design
            if self.run(*(options + ["-i", self.path(source)]))[0] == 0 and \
                    self.run_verilog(options, list(dict(paths, **{source: self.path(source)}).values()), vhdl)[0] == 0:
                error("{0}: {1} is readable, take it out of the list of exceptions".format(self.tool, source))
        print("   {0}: {1} Verilog files analyzed and elaborated".format(name, len(files) - len(listed)))


def main():
    parser = argparse.ArgumentParser(description="Read every source file of the Vivado projects with a simulator")
    parser.add_argument("exceptions", help="list of the files that a tool cannot read")
    parser.add_argument("--tool", choices=TOOLS, required=True)
    parser.add_argument("--root", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."),
                        help="repository to check (default: the one with this script)")
    arguments = parser.parse_args()
    root = os.path.realpath(arguments.root)
    tool = arguments.tool
    exceptions = read_exceptions(arguments.exceptions)[tool]

    projects = collections.OrderedDict()
    for path in sorted(glob.glob(os.path.join(root, "CORE", "CORE-R*.xpr"))):
        name = os.path.basename(path)
        board = re.search(r"-(R\d+)\.xpr$", path).group(1)
        projects[board] = [source for source in check_xpr.read_project(path, board, root)]
        for source in projects[board]:
            if not os.path.isfile(os.path.join(root, source)):
                errors.append("{0}: {1} does not exist".format(name, source))
            elif kind_of(source) not in VHDL + VERILOG + NO_SOURCE:
                error("{0}: nobody checks {1}: unknown kind of file".format(name, source))
    if not projects:
        error("there is no project CORE/CORE-R*.xpr")
    listed = set().union(*projects.values()) if projects else set()
    for source in exceptions:
        if source not in listed:
            error("{0} is in the list of exceptions, but in no project".format(source))
    if any(re.search(r"M2M/QNICE/\S+ does not exist", text) for text in errors):
        print("   The submodule is missing: git submodule update --init --recursive")
    if check_xpr.errors or errors:
        print("RESULT: FAIL " + (check_xpr.errors + errors)[0])
        return 1

    work = tempfile.mkdtemp(prefix="m2m-check-sources.")
    try:
        # Vivado works in CORE/CORE-R*.runs/synth_1, and the design opens files relative to it
        folder = os.path.join(os.path.realpath(work), "CORE", "runs", "synth_1")
        os.makedirs(folder)
        checker = Checker(root, tool, exceptions, folder)

        def of_kind(files, kinds):
            return [source for source in files if kind_of(source) in kinds]

        print(tool)
        if tool == "nvc":
            checker.libraries()
            everything = of_kind(sorted(listed), VHDL)
            shared = set(everything).intersection(*projects.values())
            for board, files in projects.items():
                name = "CORE-{0}.xpr".format(board)
                if checker.check_vhdl(name, of_kind(files, VHDL), of_kind(files, VERILOG), everything, shared):
                    checker.elaborate(name, "mega65_" + board.lower())
        elif tool == "ghdl":
            checker.libraries()
            files = list(collections.OrderedDict((source, None) for files in projects.values() for source in files))
            checker.check_vhdl("all projects", of_kind(files, VHDL), of_kind(files, VERILOG))
        else:
            done, late = {}, checker.late_signals()
            for board, files in projects.items() if late is not None else ():
                name, vhdl, files = "CORE-{0}.xpr".format(board), of_kind(files, VHDL), of_kind(files, VERILOG)
                if sorted(files) in done.values():
                    print("   {0}: the same Verilog files".format(name))
                else:
                    checker.check_verilog(name, files, vhdl, late)
                    done[board] = sorted(files)
    except TooOld as reason:
        print("RESULT: SKIP {0}".format(reason))
        return 2
    finally:
        shutil.rmtree(work)

    for source, reason in exceptions.items():
        print("   not checked: {0}: {1}".format(source, reason))
    if errors:
        print("RESULT: FAIL {0} error{1}, the first one: {2}".format(len(errors), "s" * (len(errors) > 1), errors[0]))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
