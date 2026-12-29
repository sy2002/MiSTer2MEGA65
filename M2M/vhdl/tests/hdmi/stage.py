#!/usr/bin/env python3
"""Compile the real framework.vhd with only the parts that a bench wants to look at.

The benches of the HDMI path use the real wiring from the ports of framework.vhd
down to the scaler. Everything else in the framework becomes an empty shell: its
entity with an empty body. So a bench starts in seconds, and it needs no change
when somebody adds a port or an instance to the framework.

    stage = Stage(build_folder)
    stage.compile_framework(real=["framework", "av_pipeline", "digital_pipeline"])
    stage.compile("tb_something.vhd")
    print(stage.run("tb_something"))

The bench instantiates the entity framework_box. It has no ports. Inside of it is
the instance i_framework, and each port of framework.vhd is connected to a signal
of the same name in the box. A bench reads and forces these signals with external
names:

    <<signal .tb_something.i_box.qnice_zoom_crop_i : std_logic>>

Needs nvc (the environment variable NVC, otherwise the program on the path).

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import glob
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "M2M", "tools"))
from cut_entity import blank_comments, cut, find_entities  # noqa: E402
from vhdl_reader import ports_of  # noqa: E402

STUBS = os.path.join(ROOT, "M2M", "vhdl", "tests", "stubs")
PACKAGES = ["M2M/QNICE/vhdl/tools.vhd", "M2M/vhdl/controllers/HDMI/types_pkg.vhd",
            "M2M/vhdl/av_pipeline/video_modes_pkg.vhd", "CORE/vhdl/globals.vhd"]


class Failure(Exception):
    pass


class Stage:
    def __init__(self, build, root=ROOT):
        self.build = build
        self.root = root
        self.nvc = os.environ.get("NVC") or "nvc"
        self.changes = {}        # file name -> [(regular expression, replacement)]
        os.makedirs(build, exist_ok=True)
        for library in ("unisim", "xpm"):
            self.call("--work=" + library, "-a", os.path.join(STUBS, library + "_vcomponents.vhd"))
        self.entities = {}
        self.packages = {}
        for path in glob.glob(os.path.join(root, "M2M", "vhdl", "**", "*.vhd*"), recursive=True):
            if os.sep + "tests" + os.sep in path or os.sep + "democore" + os.sep in path:
                continue
            text = open(path, encoding="utf-8").read()
            for name in re.findall(r"^\s*entity\s+(\w+)\s+is", text, re.I | re.M):
                self.entities[name.lower()] = path
            for name in re.findall(r"^\s*package\s+(\w+)\s+is", text, re.I | re.M):
                self.packages[name.lower()] = path

    def call(self, *arguments):
        done = subprocess.run([self.nvc, "--std=2008", "-L", "."] + list(arguments), cwd=self.build,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        if done.returncode != 0:
            raise Failure("nvc " + " ".join(arguments) + "\n" + done.stdout[-3000:])
        return done.stdout

    def change(self, file_name, pattern, replacement):
        """Compile a changed copy of a source file: the pattern has to match exactly once."""
        self.changes.setdefault(file_name, []).append((pattern, replacement))

    def source(self, path):
        if not os.path.exists(path):
            raise Failure("there is no file %s (is the submodule M2M/QNICE checked out?)" % (
                os.path.relpath(path, self.root)))
        text = open(path, encoding="utf-8").read()
        for pattern, replacement in self.changes.get(os.path.basename(path), []):
            text, count = re.subn(pattern, lambda _: replacement, text, flags=re.S)
            if count != 1:
                raise Failure("%s: %d matches, not one: %s" % (os.path.basename(path), count, pattern))
        return text

    def compile_text(self, name, text):
        path = os.path.join(self.build, name)
        with open(path, "w", encoding="utf-8") as output:
            output.write(text)
        self.call("-a", "--relaxed", path)

    def compile(self, path):
        self.call("-a", "--relaxed", os.path.join(HERE, path))

    def compile_packages(self):
        for path in PACKAGES:
            self.packages = {name: other for name, other in self.packages.items() if not other.endswith(path)}
            self.compile_text(os.path.basename(path), self.source(os.path.join(self.root, path)))

    def compile_entity(self, entity, real, done):
        """Compile an entity after all entities that it uses; empty, if it is not in the list."""
        if entity in done:
            return
        done.add(entity)
        path = self.entities[entity]
        text = self.source(path)
        for package in re.findall(r"\buse\s+work\.(\w+)\.", blank_comments(text), re.I):
            if package.lower() in self.packages:
                self.compile_text(package + ".vhd", self.source(self.packages.pop(package.lower())))
        if entity in real:
            for used in re.findall(r"\bentity\s+work\.(\w+)", blank_comments(text), re.I):
                self.compile_entity(used.lower(), real, done)
        else:
            # Before the first event some values are out of range. A real part does not mind, an
            # empty one has to take them, too.
            text = re.sub(r"(:\s*in\s+)natural(\s+range\s+\w+\s+to\s+\w+)?", r"\1integer",
                          cut(text, entity), flags=re.I)
        self.compile_text(entity + ".vhd", text)

    def compile_framework(self, real):
        self.compile_packages()
        self.compile_entity("framework", real, set())
        code = blank_comments(self.source(self.entities["framework"]))
        start, end = [(first, last) for name, first, last in find_entities(code) if name == "framework"][0]
        lines, maps = [], []
        for port in ports_of(code[start:end]).values():
            subtype = " ".join(port.type.split())
            value = ""
            if port.direction == "in":
                value = {"std_logic": " := '0'", "natural": " := 0"}.get(subtype.lower(), "")
                if re.match(r"std_logic_vector|unsigned|signed", subtype, re.I):
                    value = " := (others => '0')"
            lines.append("   signal %s : %s%s;" % (port.name, subtype, value))
            maps.append("         %s => %s" % (port.name, port.name))
        self.compile_text("framework_box.vhd", """\
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library work;
use work.qnice_tools.all;
use work.globals.all;
use work.types_pkg.all;
use work.video_modes_pkg.all;

entity framework_box is
end entity framework_box;

architecture box of framework_box is
%s
begin
   i_framework : entity work.framework
      generic map (
         G_BOARD => "MEGA65_R6"
      )
      port map (
%s
      );
end architecture box;
""" % ("\n".join(lines), ",\n".join(maps)))

    def run(self, top, *generics):
        """Elaborate and run a bench. Returns what it reported."""
        self.call("-e", *(["-g" + generic for generic in generics] + [top]))
        return self.call("-r", "--ieee-warnings=off", "--exit-severity=failure", top)
