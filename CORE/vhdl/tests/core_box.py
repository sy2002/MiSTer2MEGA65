"""Compile MEGA65_Core with all files of the core for a bench, and read the menu of config.vhd.

    box = CoreBox(build_folder, empty=["main"], slowdown=1)
    box.compile("/path/tb_something.vhd")
    print(box.run("tb_something"))

The bench instantiates the entity core_box. It has no ports. Inside of it is the instance
i_core of MEGA65_Core, and each port is connected to a signal of the same name in the box. A
bench reads and forces these signals with external names:

    <<signal .tb_something.i_box.qnice_osm_control_i : std_logic_vector(511 downto 0)>>

empty names entities that get an empty body, because the bench does not need them and is
quicker without. Their files must not contain a package. slowdown is C_SLOWDOWN of clk_models.vhd.

Needs nvc (the environment variable NVC, otherwise the program on the path).

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import subprocess
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "M2M", "tools"))
sys.path.insert(0, os.path.join(HERE, "config"))
from check_vhdl import read_list  # noqa: E402
from config_test import OPTM_DEP, find_groups  # noqa: E402
from cut_entity import blank_comments, cut, find_entities  # noqa: E402
from vhdl_reader import ports_of  # noqa: E402

STUBS = os.path.join(ROOT, "M2M", "vhdl", "tests", "stubs")
CORE = os.path.join(ROOT, "CORE", "vhdl")

STDSEL, SINGLESEL, HELP, SUBMENU = 0x0100, 0x8000, 0x2000, 0x4000        # OPTM_G_* in config.vhd


class Failure(Exception):
    pass


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


class CoreBox:
    def __init__(self, build, empty=(), slowdown=1):
        self.build = build
        self.nvc = os.environ.get("NVC") or "nvc"
        os.makedirs(build)
        for library in ("unisim", "xpm"):
            self.call("--work=" + library, "-a", os.path.join(STUBS, library + "_vcomponents.vhd"))
        models, count = re.subn(r"(constant C_SLOWDOWN : positive := )1;", r"\g<1>%d;" % slowdown,
                                read(os.path.join(HERE, "clk_models.vhd")))
        assert count == 1
        self.call("--work=unisim", "-a", self.write("clk_models.vhd", models))
        for path in read_list(os.path.join(HERE, "static", "files.txt"))[0]:
            text = read(os.path.join(ROOT, path))
            cut_out = [name for name, _, _ in find_entities(blank_comments(text)) if name.lower() in empty]
            for name in cut_out:
                text = cut(text, name)
            self.call("-a", self.write(os.path.basename(path), text) if cut_out else os.path.join(ROOT, path))
        self.call("-a", self.write("core_box.vhd", self.box()))

    def call(self, *arguments):
        done = subprocess.run([self.nvc, "--std=2008", "-L", "."] + list(arguments), cwd=self.build,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        if done.returncode != 0:
            raise Failure("nvc " + " ".join(os.path.basename(a) for a in arguments) + "\n" + done.stdout[-3000:])
        return done.stdout

    def write(self, name, text):
        path = os.path.join(self.build, name)
        with open(path, "w", encoding="utf-8") as output:
            output.write(text)
        return path

    def box(self):
        code = blank_comments(read(os.path.join(CORE, "mega65.vhd")))
        start, end = [(first, last) for name, first, last in find_entities(code) if name == "MEGA65_Core"][0]
        lines, maps = [], []
        for port in ports_of(code[start:end]).values():
            subtype = " ".join(port.type.split())
            value = ""
            if port.direction == "in":
                value = {"std_logic": " := '0'"}.get(subtype.lower(), "")
                if re.match(r"std_logic_vector|unsigned|signed", subtype, re.I):
                    value = " := (others => '0')"
                if port.name.endswith("_n_i"):          # low-active: a key, a joystick, a pin
                    value = " := '1'"
            lines.append("   signal %s : %s%s;" % (port.name, subtype, value))
            maps.append("         %s => %s" % (port.name, port.name))
        context = "\n".join(re.findall(r"(?m)^(?:library|use) [^;]*;", code[:start] + code[start:end]))
        return """%s
entity core_box is
end entity core_box;

architecture box of core_box is
%s
begin
   i_core : entity work.MEGA65_Core
      generic map (
         G_BOARD => "MEGA65_R6"
      )
      port map (
%s
      );
end architecture box;
""" % (context, "\n".join(lines), ",\n".join(maps))

    def compile(self, path):
        self.call("-a", path)

    def run(self, top, *generics):
        """Elaborate and run a bench. Returns what it reported."""
        self.call("-e", *(["-g" + generic for generic in generics] + [top]))
        return self.call("-r", "--ieee-warnings=off", "--exit-severity=failure", top)


def menu_lines():
    """The lines of the menu: [(text, entry of OPTM_GROUPS)]"""
    source = read(os.path.join(CORE, "config.vhd"))
    names = {name: int(number.replace("16#", "0x").strip("#"), 0) for name, number in
             re.findall(r"constant\s+(OPTM_\w+)\s*:\s*\w+\s*:=\s*(16#\w+#|\d+)", source)}
    names.update(OPTM_DEP=OPTM_DEP, OPTM_DEP2=OPTM_DEP)
    groups = [eval(entry, names) for entry in find_groups(source)[2]]
    items = re.search(r"constant\s+OPTM_ITEMS\s*:\s*string\s*:=(.*?);", re.sub(r"--.*", "", source), re.S).group(1)
    texts = "".join(re.findall(r'"([^"]*)"', items)).split("\\n")[:-1]
    if len(texts) != len(groups):
        raise Failure("config.vhd: %d lines in OPTM_ITEMS, %d in OPTM_GROUPS" % (len(texts), len(groups)))
    return list(zip(texts, groups))
