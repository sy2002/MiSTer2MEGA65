#!/usr/bin/env python3
"""Test of the string ROM in a simulation of QNICE.

It takes three parts to print a string of the string ROM: asm_strrom.sh has to
put it into the right place, the block RAM in qnice_wrapper.vhd has to deliver
it in time, and STRROM$OPEN has to find it and to leave no trace of its work.
strrom_sim_test.asm uses all of them, with strings that fill the string ROM up
to its last character, and with ordinary strings.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import subprocess
import tempfile

import menu_bits_test
from testbed import HERE, QNICE, TestbedError, compare, report, routine

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
GHDL = os.environ.get("GHDL", "ghdl")
NAME = "strrom_sim_test"
WINDOW = 4096
TAIL = 20

FILES = menu_bits_test.FILES + """M2M/vhdl/av_pipeline/video_modes_pkg.vhd M2M/vhdl/controllers/HDMI/types_pkg.vhd
    CORE/vhdl/globals.vhd CORE/vhdl/config.vhd M2M/vhdl/tdp_ram.vhd M2M/vhdl/2port2clk_ram.vhd
    M2M/vhdl/qnice2hyperram.vhd M2M/vhdl/controllers/M65/mouse_input.vhdl M2M/vhdl/qnice_wrapper.vhd
    M2M/rom/tests/strrom_sim_tb.vhd""".split()

# The simulation loads the firmware of the test, and the testbench does not have
# to know the inputs that do not matter.
CHANGES = dict(menu_bits_test.CHANGES)
CHANGES["globals.vhd"] = (r'(constant QNICE_FIRMWARE_M2M .*:= ).*;', r'\1"%s.rom";' % NAME)
CHANGES["qnice_wrapper.vhd"] = (r'(constant C_STRROM_FILE .*:= ).*;', r'\1"strings.rom";')
DEFAULTS = [(r"(:\s*in\s+std_logic)(?=\s*(;|$|--))", r"\1 := '0'"),
            (r"(:\s*in\s+(?:std_logic_vector|unsigned)\([^)]*\))(?=\s*(;|$|--))", r"\1 := (others => '0')")]

# TB_SELECTIONS and TB_DEVTEXT in strrom_sim_test.asm, C_TEXT in strrom_sim_tb.vhd
SELECTIONS = ["0100 FFFF", "0007 0002", "0002 0300", "0000 0000", "8000 0001"]
DEVICE = ("0100 0123", "Text of a device")
ORDINARY = "In the ROM\nof the firmware"


def long_text(length):
    """A text with a number every eight characters."""
    return "".join("%06d. " % i for i in range(0, length, 8))[:length]


# T_LONG_n fills a 4k window but for 95 words, which T_END_n takes. So the last
# string ends with the last character of the string ROM. T_TAIL_n is a label
# inside of T_LONG_n: printing the whole string would take too long.
STRINGS = {"T_SHORT": "Short text", "T_EMPTY": "", "T_LINES": "One\nTwo\n"}
for n in "123":
    STRINGS["T_LONG_" + n] = long_text(4000 + int(n))[int(n):]
    STRINGS["T_TAIL_" + n] = STRINGS["T_LONG_" + n][-TAIL:]
    STRINGS["T_END_" + n] = long_text(WINDOW - 4000 - 2 + int(n))[int(n):]


def strings_asm():
    lines = [";STRROM_BEGIN"]
    for name, text in STRINGS.items():
        label = name
        if name.startswith("T_LONG"):
            for i in range(0, len(text) - TAIL, 100):
                lines.append('%-15s .ASCII_P "%s"' % (label, text[i:min(i + 100, len(text) - TAIL)]))
                label = ""
            continue                # T_TAIL_n is its end
        lines.append('%-15s .ASCII_W "%s"' % (label, text.replace("\n", "\\n")))
    return "\n".join(lines + [";STRROM_END", ""])


def expected(source, address):
    """What the firmware prints. address holds the labels of the firmware."""
    texts = dict(STRINGS, TB_ORDINARY=ORDINARY)
    texts["M2M$RAMROM_DATA"] = DEVICE[1]
    output, turn = "", 0

    def select():
        nonlocal turn
        turn += 1
        return SELECTIONS[(turn - 1) % len(SELECTIONS)]

    cases = re.search(r"^TB_CASES(?:.*\n)+?.*\.DW +0\n", source, re.M).group(0)
    for name, string in re.findall(r"\.DW +([\w$]+), ([\w$]+)", cases):
        selected = DEVICE[0] if string == "M2M$RAMROM_DATA" else select()
        if name != "SCR$PRINTSTR":
            output += texts[string]
        output += "\n=0000 0000 0000 %s\n" % selected
        if name == "SCR$PRINTSTR":
            output += "\n".join((texts[string].split("\n") + ["", ""])[:3]) + "\n"

    values = re.search(r"^TB_VALUES (?:.*\n)+?TB_VALUES_END", source, re.M).group(0)
    values = re.findall(r"[\w$]+", re.sub(r"TB_VALUES|\.DW|_END$", " ", values))
    positions = {address[name]: address["position of " + name] for name in STRINGS}
    positions[address["STRROM$TAB"]] = 0
    for value in values:
        value = address.get(value) if value in address else int(value, 0)
        for flags in (0, 0x24):
            selected, opened = select(), value
            now = selected
            if value in positions:
                opened, now = 0x7000 + positions[value] % WINDOW, "0007 %04X" % (positions[value] // WINDOW)
            output += "\n=%04X 0002 %04X %s\n" % (opened, flags, now)
            output += "\n=%04X FFFE %04X %s\n" % (opened, flags, selected)
    output += texts["T_END_3"][0] + texts["T_SHORT"][0] + "\n=0000 0000 0000 %s\n" % select()
    return (output + texts["T_SHORT"][0]).split("\n")


def build(folder):
    """Build the firmware like the one of a core. Returns its source and its labels."""
    with open(os.path.join(HERE, NAME + ".asm")) as f:
        source = f.read()
    files = {
        NAME + ".asm": re.sub(r'#include "\.\./', '#include "%s/M2M/rom/' % ROOT, source),
        "strrom_sim_strings.asm": strings_asm(),
        "strrom_sim_code.asm": routine("tools.asm", "SAVE_DEVSEL") + routine("tools.asm", "LOG_STR"),
    }
    for name, text in files.items():
        with open(os.path.join(folder, name), "w") as f:
            f.write(text)
    done = subprocess.run(["bash", os.path.join(ROOT, "M2M", "tools", "asm_strrom.sh"), NAME + ".asm", "strings", "14"],
                          cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    output = done.stdout.decode("latin-1")
    if done.returncode != 0 or "String ROM: 16384/16384 characters" not in output:
        raise TestbedError("asm_strrom.sh did not fill the string ROM to its last character:\n" + output)

    with open(os.path.join(folder, NAME + ".lis"), encoding="latin-1") as f:
        listing = f.read()
    address = {name: int(value, 16) for name, value in
               re.findall(r"(\S+)\s*: 0x([0-9A-Fa-f]{4})", listing[listing.index("EQU-list:"):])}
    for name, value in re.findall(r"^\d+ .*? (T_\w+) +\.DW +0x(\w+)", listing, re.M):
        address["position of " + name] = int(value, 16)
    return source, address


def simulate(folder):
    """Return the output of the firmware."""
    files = []
    for name in FILES:
        path, name = os.path.join(ROOT, name), os.path.basename(name)
        if name in CHANGES:
            with open(path) as f:
                text, found = re.subn(CHANGES[name][0], CHANGES[name][1], f.read())
            if not found:
                raise TestbedError("%s does not contain the line that the test changes" % name)
            if name == "qnice_wrapper.vhd":
                # The block RAM of the HDMI filters does not matter here: an empty file
                text = text.replace("../../CORE/m2m-rom/video_filters.rom", "video_filters.rom")
                open(os.path.join(folder, "video_filters.rom"), "w").close()
                ports, end, rest = text.partition("end entity qnice_wrapper;")
                for pattern, new in DEFAULTS:
                    ports = re.sub(pattern, new, ports, flags=re.M)
                text = ports + end + rest
            path = os.path.join(folder, name)
            with open(path, "w") as f:
                f.write(text)
        files.append(path)
    options = ["--std=08", "-frelaxed", "-fsynopsys"]
    # GHDL reads the string ROM on its stack. A core can have a larger one: no limit
    at_run = ["--ieee-asserts=disable", "--max-stack-alloc=0"]
    for command in (["-a"] + options + files, ["-e"] + options + ["strrom_sim_tb"],
                    ["-r"] + options + ["strrom_sim_tb"] + at_run):
        done = subprocess.run([GHDL] + command, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        output = done.stdout.decode("latin-1")
        if done.returncode != 0:
            raise TestbedError("ghdl %s failed:\n%s" % (command[0], output[-2000:]))
    return output


def test():
    with tempfile.TemporaryDirectory() as folder:
        source, address = build(folder)
        output = simulate(folder).replace("\r", "").rstrip("\n")
    # TB_REPORT prints five numbers without blanks
    got = ["=" + " ".join(line[i:i + 4] for i in range(1, len(line), 4)) if line.startswith("=") else line
           for line in output.split("\n")]
    return [compare("what the firmware prints", expected(source, address), got)]


if __name__ == "__main__":
    report(test)
