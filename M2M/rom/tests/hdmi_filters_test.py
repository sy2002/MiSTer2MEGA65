#!/usr/bin/env python3
"""Test of the HDMI filters, in a simulation of QNICE.

hdmi_filters_test.asm switches through the filters with the routines of the
Shell. It runs on the real CPU together with the real qnice_wrapper.vhd, and
hdmi_filters_tb.vhd prints what arrives at the scaler. This script knows which
tables each filter needs and compares them with the files in M2M/video_filters.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import subprocess
import tempfile

import menu_bits_test
from testbed import HERE, QNICE, TestbedError, assemble, compare, report, routine

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
TABLES = os.path.join(ROOT, "M2M", "video_filters")
GHDL = os.environ.get("GHDL", "ghdl")

FILES = menu_bits_test.FILES + """M2M/vhdl/av_pipeline/video_modes_pkg.vhd M2M/vhdl/controllers/HDMI/types_pkg.vhd
    CORE/vhdl/globals.vhd CORE/vhdl/config.vhd M2M/vhdl/tdp_ram.vhd M2M/vhdl/2port2clk_ram.vhd
    M2M/vhdl/qnice2hyperram.vhd M2M/vhdl/controllers/M65/mouse_input.vhdl M2M/vhdl/qnice_wrapper.vhd
    M2M/rom/tests/hdmi_filters_tb.vhd""".split()

# The simulation loads the firmware of the test, and the firmware controls the
# scaler, as in a core with a menu of filters.
CHANGES = dict(menu_bits_test.CHANGES)
CHANGES["globals.vhd"] = (r'(constant QNICE_FIRMWARE_M2M .*:= ).*;', r'\1"hdmi_filters_test.rom";')
CHANGES["config.vhd"] = (r'(constant ASCAL_USAGE .*:= ).*;', r'\1 1;')

# The testbench does not have to know the inputs of qnice_wrapper that do not matter
DEFAULTS = [(r"(:\s*in\s+std_logic)(?=\s*(;|$|--))", r"\1 := '0'"),
            (r"(:\s*in\s+(?:std_logic_vector|unsigned)\([^)]*\))(?=\s*(;|$|--))", r"\1 := (others => '0')")]

# Mode of the scaler (ascal.vhd), horizontal and vertical table
NEAREST, SHARP_BILINEAR, BICUBIC, POLYPHASE = 0, 2, 3, 4
FILTERS = {
    "NONE":      (NEAREST, None, None),
    "SHARP":     (SHARP_BILINEAR, None, None),
    "BICUBIC":   (BICUBIC, None, None),
    "SMOOTH":    (POLYPHASE, "GS_Sharpness_050", "GS_Sharpness_050"),
    "LANCZOS":   (POLYPHASE, "lanczos2_12", "lanczos2_12"),
    "SCANLINES": (POLYPHASE, "lanczos2_12", "Scan_Br_110_80"),
    "SVIDEO":    (POLYPHASE, "CRT_Sim_SVideo_H", "Scan_Br_110_80"),
    "COMPOSITE": (POLYPHASE, "CRT_Sim_Composite_H", "Scan_Br_110_80"),
}

# The mode that the core asks for in hdmi_filters_tb.vhd. It counts until the
# firmware sets a filter: the scaler follows the core from the first clock cycle
# on, and ASCAL_INIT only stops that.
CORE_MODE = POLYPHASE + BICUBIC

# The steps of hdmi_filters_test.asm
STEPS = [("start of the Shell", (CORE_MODE, "lanczos2_12", "Scan_Br_110_80"))]
STEPS += [("filter " + name, FILTERS[name]) for name in
          "COMPOSITE NONE SMOOTH SHARP LANCZOS SCANLINES BICUBIC SVIDEO LANCZOS".split()]
STEPS += [("filter NONE again", FILTERS["NONE"]), ("filter 0x0008 does not exist: the default", FILTERS["LANCZOS"]),
          ("filter SCANLINES again", FILTERS["SCANLINES"]),
          ("filter 0xFFFE does not exist: the default", FILTERS["LANCZOS"])]
STEPS += [("menu line %d" % line, FILTERS[name]) for line, name in
          ((511, "BICUBIC"), (300, "SVIDEO"), (17, "NONE"), (16, "SMOOTH"))]
STEPS += [("no menu line selected: the default", FILTERS["LANCZOS"]),
          ("the core controls the mode", (CORE_MODE, "lanczos2_12", "Scan_Br_110_80"))]


def table(name):
    with open(os.path.join(TABLES, name + ".asm")) as f:
        words = re.findall(r"0x([0-9A-F]{4})", re.sub(r";.*", "", f.read()))
    if len(words) != 256:
        raise TestbedError("%s.asm has %d words instead of 256" % (name, len(words)))
    return words


def simulate(folder):
    """Return the lines that the testbench prints."""
    files = []
    for name in FILES:
        path, name = os.path.join(ROOT, name), os.path.basename(name)
        if name in CHANGES or name == "qnice_wrapper.vhd":
            with open(path) as f:
                text = f.read()
            if name in CHANGES:
                text, found = re.subn(CHANGES[name][0], CHANGES[name][1], text)
                if not found:
                    raise TestbedError("%s does not contain the line that the test changes" % name)
            else:
                ports, end, rest = text.partition("end entity qnice_wrapper;")
                for pattern, new in DEFAULTS:
                    ports = re.sub(pattern, new, ports, flags=re.M)
                text = ports + end + rest
            path = os.path.join(folder, name)
            with open(path, "w") as f:
                f.write(text)
        files.append(path)
    options = ["--std=08", "-frelaxed", "-fsynopsys"]
    for command in (["-a"] + options + files, ["-e"] + options + ["hdmi_filters_tb"],
                    ["-r"] + options + ["hdmi_filters_tb", "--ieee-asserts=disable", "--max-stack-alloc=0"]):
        done = subprocess.run([GHDL] + command, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        output = done.stdout.decode("latin-1")
        if done.returncode != 0:
            raise TestbedError("ghdl %s failed:\n%s" % (command[0], output[-2000:]))
    return output.rstrip("\n").split("\n")


def test():
    code = "".join(routine("tools.asm", name) for name in
                   ("M2M$GET_SETTING", "_M2M$GOSSTTNG", "M2M$SET_SETTING", "M2M$LOAD_POLYPHASE"))
    code += routine("gencfg.asm", "ASCAL_INIT")
    with tempfile.TemporaryDirectory() as folder:
        out = assemble("hdmi_filters_test", folder, {"hdmi_filters_code.asm": code})
        subprocess.run([os.path.join(QNICE, "assembler", "qasm2rom"), out,
                        os.path.join(folder, "hdmi_filters_test.rom")], stdout=subprocess.DEVNULL)
        lines = simulate(folder)

    found = {tuple(table(name)): name for name in
             ("lanczos2_12", "Scan_Br_110_80", "GS_Sharpness_050", "CRT_Sim_SVideo_H", "CRT_Sim_Composite_H")}
    results, previous = [], (None, None)
    for number, (name, (mode, horizontal, vertical)) in enumerate(STEPS, 1):
        # A filter without tables does not touch the memory of the scaler
        writes = 512 if horizontal else 0
        previous = (horizontal, vertical) if horizontal else previous
        expected = ["step %04X, mode %X, %d writes, %s, %s" % ((number, mode, writes) + previous)]
        got = ["the firmware has already come to an end"]
        if number <= len(lines):
            words = lines[number - 1].split()
            if len(words) != 3 + 512:
                raise TestbedError("unexpected output: " + lines[number - 1][:200])
            got = ["step %s, mode %X, %s writes, %s, %s" % (
                words[0], int(words[1], 16), words[2],
                found.get(tuple(words[3:259]), "unknown table"), found.get(tuple(words[259:]), "unknown table"))]
        results.append(compare(name, expected, got))
    return results + [compare("the end", ["600D"], [line.split()[0] for line in lines[len(STEPS):]])]


if __name__ == "__main__":
    report(test)
