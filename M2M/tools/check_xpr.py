#!/usr/bin/env python3
"""Check that the Vivado projects of all boards list the same files.

    check_xpr.py <board list> [--root <repository>]

A file that is added to one project and forgotten in the others breaks the build of the
other boards, and nobody notices before somebody builds them. The script compares
CORE/CORE-R*.xpr:

- All projects list the same files, with the same type and the same use. Only the files in
  the board list belong to some of the boards.
- Every file exists, is listed once and has a path that starts with $PPRDIR. Upper and lower
  case are those of the real name, because Vivado runs on Linux, too.
- The type of every file is one that Vivado knows. Another word in the project file makes
  Vivado crash when it opens the project. VHDL files of M2M need the type VHDL2008.
- Design sources are used in synthesis, and no file is disabled by hand (UserDisabled).
- The top unit is the one of the board.
- Every package, entity and component that a listed VHDL file uses is in a listed file or in
  the Xilinx libraries. This finds a new file that is missing in all projects. A file that all
  boards share may also use an entity that only other boards have, because a generate statement
  can switch it off.

What it does not see: a file that only Verilog files use, and constraint or Tcl files that
are missing in all projects. check_sources.py finds the missing Verilog files.

The board list has one file per line: the boards, separated by commas, and the path from the
root of the repository. "#" starts a comment. The list of the template is
CORE/tests/projects/boards.txt.

Needs Python 3 only. The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import argparse
import glob
import os
import re
import sys
import xml.etree.ElementTree as ElementTree

sys.dont_write_bytecode = True
import cut_entity  # noqa: E402
import vhdl_reader  # noqa: E402

# What Vivado accepts as SFType; None is a file without a type
TYPES = {
    ".vhd": (None, "VHDL2008"),
    ".vhdl": (None, "VHDL2008"),
    ".v": (None, "SVerilog"),
    ".sv": (None, "SVerilog"),
}

errors = []
cache = {}              # path: units of the file
folders = {}            # path of a folder: names in it


def error(text):
    errors.append(text)
    print("   " + text)


def real_name(root, source):
    """Return the path as the file system writes it, or None if the file does not exist."""
    result, folder = [], root
    for part in source.split("/"):
        if folder not in folders:
            folders[folder] = os.listdir(folder) if os.path.isdir(folder) else []
        names = folders[folder]
        if part not in names and part != "..":
            part = next((name for name in names if name.lower() == part.lower()), None)
            if part is None:
                return None
        result.append(part)
        folder = os.path.normpath(os.path.join(folder, part))
    return "/".join(result)


def read_board_list(path):
    """Return {file: boards}."""
    result = {}
    with open(path) as f:
        for number, line in enumerate(f, 1):
            words = line.split("#")[0].split()
            if len(words) == 2:
                result[words[1]] = words[0].split(",")
            elif words:
                error("{0}:{1}: a line is the boards and one file".format(os.path.basename(path), number))
    return result


def read_project(path, board, root):
    """Return {file: (file set, type, attributes)}."""
    name = os.path.basename(path)
    files = {}
    try:
        tree = ElementTree.parse(path).getroot()
    except ElementTree.ParseError as problem:
        error("{0} is damaged: {1}".format(name, problem))
        return files
    for file_set in tree.iter("FileSet"):
        if file_set.get("Type") == "DesignSrcs":
            tops = [option.get("Val") for option in file_set.iter("Option") if option.get("Name") == "TopModule"]
            if tops != ["mega65_" + board.lower()]:
                error("{0}: the top unit is {1}".format(name, ", ".join(tops) or "missing"))
        for item in file_set.findall("File"):
            source = item.get("Path")
            if not source.startswith("$PPRDIR/"):
                error("{0}: {1} does not start with $PPRDIR".format(name, source))
                continue
            source = os.path.normpath(os.path.join(root, "CORE", source[len("$PPRDIR/"):]))
            source = os.path.relpath(source, root).replace(os.sep, "/")
            if source in files:
                error("{0}: {1} is listed twice".format(name, source))
            info = item.find("FileInfo")
            file_type = info.get("SFType") if info is not None else None
            # Vivado sets AutoDisabled by itself when the design does not use a file
            attributes = sorted((a.get("Name"), a.get("Val")) for a in item.iter("Attr")
                                if a.get("Name") != "AutoDisabled")
            files[source] = (file_set.get("Name"), file_type, attributes)

            real = real_name(root, source)
            if real is None:
                error("{0}: {1} does not exist".format(name, source))
            elif real != source:
                error("{0}: {1} is called {2}".format(name, source, real))
            extension = os.path.splitext(source)[1].lower()
            if file_type not in TYPES.get(extension, (None,)):
                error("{0}: {1} has the unknown type {2}".format(name, source, file_type))
            elif source.startswith("M2M/") and extension in (".vhd", ".vhdl") and file_type != "VHDL2008":
                error("{0}: {1} needs the type VHDL2008".format(name, source))
            if ("UserDisabled", "1") in attributes:
                error("{0}: {1} is disabled".format(name, source))
            if extension in TYPES and file_set.get("Type") == "DesignSrcs" and ("UsedIn", "synthesis") not in attributes:
                error("{0}: {1} is not used in synthesis".format(name, source))
    return files


def units_of(source, root):
    """Return (units in the file, units of the library work that it uses, components that it uses)."""
    path = os.path.join(root, source)
    extension = os.path.splitext(source)[1].lower()
    if extension not in TYPES or not os.path.isfile(path):
        return set(), set(), set()
    if path not in cache:
        with open(path, encoding="latin-1") as f:
            text = f.read()
        used, components = set(), set()
        if extension in (".vhd", ".vhdl"):
            code = cut_entity.blank_comments(text).lower()
            units = set(re.findall(r"^\s*(?:entity|package|configuration|context)\s+(\w+)\s+(?:is|of)\b", code, re.M))
            used = set(re.findall(r"(?<![\w.])work\.(\w+)", code))
            components = {i.unit for i in vhdl_reader.instances(code) if i.kind == "component"}
        else:
            units = set(re.findall(r"^\s*(?:module|package)\s+(?:automatic\s+)?(\w+)", text.lower(), re.M))
        cache[path] = (units, used, components)
    return cache[path]


def check_units(name, files, others, shared, root, xilinx):
    """Every unit that the VHDL files use is in one of the files.

    A file that all boards share may use a unit of the others: a generate statement that is off
    on this board uses it.
    """
    known = {"all"}                                     # "use work.all" names no unit
    for source in files:
        known |= units_of(source, root)[0]
    elsewhere = set().union(*[units_of(source, root)[0] for source in others])
    for source in files:
        _, used, components = units_of(source, root)
        for unit in sorted((used | components - xilinx) - known - (elsewhere if source in shared else set())):
            error("{0}: no listed file contains {1}, which {2} uses".format(name, unit, source))
            known.add(unit)


def xilinx_components():
    """The components that the stubs of the Xilinx libraries declare."""
    names = set()
    for library in ("unisim", "xpm"):
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "vhdl", "tests", "stubs",
                            library + "_vcomponents.vhd")
        with open(path, encoding="latin-1") as f:
            names |= set(vhdl_reader.components_of(cut_entity.blank_comments(f.read())))
    return names


def main():
    parser = argparse.ArgumentParser(description="Compare the Vivado projects of all boards")
    parser.add_argument("list", help="file with the files that only some boards have")
    parser.add_argument("--root", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."),
                        help="repository to check (default: the one with this script)")
    arguments = parser.parse_args()
    root = os.path.normpath(os.path.abspath(arguments.root))

    boards_of = read_board_list(arguments.list)
    xilinx = xilinx_components()
    projects = {}
    for path in sorted(glob.glob(os.path.join(root, "CORE", "CORE-R*.xpr"))):
        board = re.search(r"-(R\d+)\.xpr$", path).group(1)
        projects[board] = read_project(path, board, root)
        print("{0}: {1} files".format(os.path.basename(path), len(projects[board])))
    everything = set().union(*projects.values())
    shared = everything.intersection(*projects.values())
    for board, files in projects.items():
        if all(os.path.isfile(os.path.join(root, source)) for source in files):
            check_units("CORE-{0}.xpr".format(board), files, everything - set(files), shared, root, xilinx)
    if len(projects) < 2:
        error("there are fewer than two projects CORE/CORE-R*.xpr")

    for source in sorted(everything | set(boards_of)):
        expected = [board for board in projects if board in boards_of.get(source, projects)]
        found = [board for board in projects if source in projects[board]]
        for board in expected:
            if board not in found:
                error("{0} is missing in CORE-{1}.xpr".format(source, board))
        for board in found:
            if board not in expected:
                error("{0} does not belong into CORE-{1}.xpr".format(source, board))
        if len({repr(projects[board][source]) for board in found}) > 1:
            error("{0} has not the same type and use in all projects".format(source))

    if errors:
        print("RESULT: FAIL {0} error{1}, the first one: {2}".format(len(errors), "s" * (len(errors) > 1), errors[0]))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
