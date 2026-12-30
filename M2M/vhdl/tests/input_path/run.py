#!/usr/bin/env python3
"""Runs the way of the inputs through the real framework.vhd and qnice_wrapper.vhd, see input_path_test.vhd.

Needs GHDL ($GHDL or ghdl on the path). Runs for a few seconds.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "M2M", "tools"))
sys.dont_write_bytecode = True
import cut_entity  # noqa: E402

GHDL = os.environ.get("GHDL", "ghdl")
FLAGS = ["--std=08", "-frelaxed", "-P."]

PACKAGES = ["M2M/QNICE/vhdl/tools.vhd", "M2M/vhdl/controllers/HDMI/types_pkg.vhd",
            "M2M/vhdl/av_pipeline/video_modes_pkg.vhd", "M2M/vhdl/QNICE/qnice_globals.vhd"]

# the entities of the input path, with the files that they need, in the order of their dependencies
REAL = {"qnice_wrapper": ["qnice_wrapper.vhd"],
        "cdc_stable": ["cdc_stable.vhd"],
        "debouncer": ["debounce.vhd", "amiga_mouse.vhd", "debouncer.vhd"],
        "reset_manager": ["reset_manager.vhd"]}


def fail(text):
    print("RESULT: FAIL " + text)
    sys.exit(1)


def read(path):
    with open(path, encoding="latin-1") as f:
        return f.read()


def write(path, text):
    with open(path, "w", encoding="latin-1") as f:
        f.write(text)
    return path


def ghdl(work, what, *arguments):
    result = subprocess.run([GHDL] + list(arguments), cwd=work, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, universal_newlines=True, timeout=600)
    if result.returncode:
        print("\n".join(result.stdout.splitlines()[:20]))
        fail(what)
    return result.stdout


def entity_files():
    """Return {entity: path} of M2M/vhdl, and of config.vhd, which qnice_wrapper.vhd instantiates."""
    files = {"config": os.path.join(ROOT, "CORE", "vhdl", "config.vhd")}
    for folder, _, names in os.walk(os.path.join(ROOT, "M2M", "vhdl")):
        if "tests" in folder.split(os.sep) or "democore" in folder.split(os.sep):
            continue
        for name in names:
            if name.endswith((".vhd", ".vhdl")):
                code = cut_entity.blank_comments(read(os.path.join(folder, name)))
                for entity, _, _ in cut_entity.find_entities(code):
                    files[entity.lower()] = os.path.join(folder, name)
    return files


def children_of(path):
    """Return the entities that a file instantiates."""
    code = cut_entity.blank_comments(read(path))
    return [name.lower() for name in re.findall(r":\s*entity\s+work\.(\w+)", code, re.I)]


def ports_of(path, entity):
    """Return {port: (direction, type, has a default)} of an entity with one port per line."""
    code = cut_entity.blank_comments(read(path))
    for name, start, end in cut_entity.find_entities(code):
        if name.lower() == entity:
            return {port.lower(): (direction.lower(), kind.strip(), default != "")
                    for port, direction, kind, default in
                    re.findall(r"^\s*(\w+)\s*:\s*(inout|in|out)\s+([^;:\n]*)(:=)?", code[start:end], re.M | re.I)}
    fail("no entity " + entity)


def complete_port_map(text, ports):
    """Connect the ports of framework that the test does not name."""
    named = re.findall(r"^\s*(\w+)\s*=>", text[text.index("port map"):text.index("@OTHER_PORTS@")], re.M)
    lines = []
    for port, (direction, kind, initialized) in ports.items():
        if port in named:
            continue
        value = "open"
        if direction == "in" and not initialized:
            value = "'0'" if re.match(r"std_logic$", kind) else \
                    "(others => '0')" if "(" in kind else \
                    "C_VGA_ADJUST_OFF" if kind == "vga_adjust_t" else \
                    "0" if kind.startswith("integer") else kind + "'left"
        lines.append("{0} => {1}".format(port, value))
    return text.replace("@OTHER_PORTS@", ",\n         ".join(lines))


def globals_with(work, **values):
    """Write a copy of globals.vhd with other values of some constants."""
    text = read(os.path.join(ROOT, "CORE/vhdl/globals.vhd"))
    for name, value in values.items():
        text, count = re.subn(r"(\bconstant\s+" + name + r"\s*:\s*\w+\s*:=\s*)\w+", r"\g<1>" + value, text, flags=re.I)
        if count != 1:
            fail("no constant {0} in globals.vhd".format(name))
    return write(os.path.join(work, "globals.vhd"), text)


def run(work, joy_filter):
    print("JOY_FILTER = " + joy_filter)
    framework = os.path.join(ROOT, "M2M/vhdl/framework.vhd")
    files = entity_files()
    ports = ports_of(framework, "framework")

    for library in ("unisim", "xpm"):
        ghdl(work, "stub of " + library, "-a", "--std=08", "--work=" + library,
             os.path.join(ROOT, "M2M/vhdl/tests/stubs", library + "_vcomponents.vhd"))

    children = children_of(framework) + children_of(files["qnice_wrapper"])
    sources = [os.path.join(ROOT, name) for name in PACKAGES]
    # A core clock of 20 MHz makes the simulation faster. The reset manager counts milliseconds of a board
    # clock of 200 kHz, but it gets 100 MHz: a long press of the reset button takes 3 ms instead of 1.5 s.
    sources += [globals_with(work, CORE_CLK_SPEED="20_000_000", BOARD_CLK_SPEED="200_000", JOY_FILTER=joy_filter),
                os.path.join(HERE, "input_path_pkg.vhd")]
    for child in sorted(set(children) - set(REAL)):
        sources.append(write(os.path.join(work, child + ".vhd"), cut_entity.cut(read(files[child]), child)))
    for names in REAL.values():
        sources += [os.path.join(ROOT, "M2M/vhdl", name) for name in names]
    test = read(os.path.join(HERE, "input_path_test.vhd"))
    sources += [os.path.join(HERE, "input_path_stubs.vhd"), framework,
                write(os.path.join(work, "input_path_test.vhd"), complete_port_map(test, ports))]
    ghdl(work, "analysis", "-a", *(FLAGS + sources))
    ghdl(work, "elaboration", "-e", *(FLAGS + ["input_path_test"]))

    osm_bits = int(re.search(r"\((\d+)\s+downto", ports["main_osm_control_m_o"][1]).group(1)) + 1
    output = ghdl(work, "input_path_test", "-r", *(FLAGS + ["input_path_test", "-gG_OSM_BITS=" + str(osm_bits),
                                                           "-gG_JOY_FILTER=" + joy_filter,
                                                           "--ieee-asserts=disable-at-0"]))
    for line in re.findall(r"\(report note\): (.*)", output):
        print("   " + line)
    if "input_path_test: done" not in output:
        fail("the test did not end")


def main():
    for joy_filter in ("true", "false"):
        with tempfile.TemporaryDirectory(prefix="m2m-input-path.") as work:
            run(work, joy_filter)
    print("RESULT: PASS")


if __name__ == "__main__":
    main()
