#!/usr/bin/env python3
"""Runs the crossing of the date and time in the real framework.vhd, see rtc_crossing_test.vhd.

The entities inside of framework.vhd are empty, except cdc_stable and the stand-ins of
rtc_crossing_stubs.vhd. Copies of cdc_stable.vhd and of the model of xpm_cdc_array_single
get a delay for each bit in front of their first flip-flop.

The current files have to pass with several clocks of the core. Then the bench runs with
broken copies and has to see a mix of two times: this proves that it sees what it is made for.

Needs GHDL ($GHDL or ghdl on the path). The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "board_tops"))
sys.dont_write_bytecode = True
import check  # noqa: E402  the reader of the sources and the calls of GHDL

# Periods of the clock of the core in ps: 100 MHz, 54 MHz (demo core), 31.5 MHz (C64), 28.4 MHz (Amiga)
PERIODS = (10_000, 18_518, 31_718, 35_242)

# The delays are all different for the first 64 bits, and less than 8 ns
DELAYS = """
   route : for i in routed'range generate
      routed(i) <= transport {0}(i) after ((i * 37 + 11) mod 64) * 125 ps;
   end generate route;
"""


def fail(text):
    print("RESULT: FAIL " + text)
    sys.exit(1)


def change(text, pattern, new):
    """Replace the one place that fits the pattern."""
    text, count = re.subn(pattern, new, text, flags=re.M | re.S)
    if count != 1:
        fail("a source file does not look as expected: {0} is there {1} times".format(pattern, count))
    return text


def with_delays(text, entity, register, source):
    """Give each bit of the signal source its own delay on its way to the register."""
    parts = r"(^architecture \w+ of " + entity + r" is\n.*?)(^begin\n)(.*?" + register + r"\s*<=\s*)" + source + ";"
    return change(text, parts, r"\1   signal routed : std_logic_vector(" + source + r"'range);\n\2" +
                  DELAYS.format(source) + r"\3routed;")


def bit_by_bit(text):
    """framework.vhd with a chain of flip-flops for each bit instead of cdc_stable."""
    start = text.index("i_qnice2main_rtc")
    end = text.index(";", start)
    block = text[start:end]
    for old, new in ((r"entity work\.cdc_stable", "xpm_cdc_array_single"), (r"G_REGISTER_SRC\s*=> true,", ""),
                     ("G_DATA_SIZE", "WIDTH"), ("src_clk_i", "src_clk"), ("src_data_i", "src_in"),
                     ("dst_clk_i", "dest_clk"), ("dst_data_o", "dest_out")):
        block = change(block, old, new)
    return text[:start] + block + text[end:]


def other_ports(ports, named):
    """Connect the ports of framework that the test does not name."""
    lines = []
    for port in ports.values():
        if port.name not in named:
            value = "open"
            if port.direction == "in" and not port.initialized:
                value = "'0'" if port.type.lower() == "std_logic" else \
                        "(others => '0')" if "(" in port.type else \
                        "C_VGA_ADJUST_OFF" if port.type.lower() == "vga_adjust_t" else \
                        "0" if port.type.lower().startswith(("integer", "natural")) else port.type + "'left"
            lines.append("{0} => {1}".format(port.name, value))
    return ",\n         ".join(lines)


def simulate(sources, change_framework=None, change_cdc=None, periods=PERIODS):
    """Return the output of the simulation for each period."""
    framework = sources.files["framework"]
    with tempfile.TemporaryDirectory(prefix="m2m-rtc-crossing.") as folder:
        ghdl = check.Ghdl(folder)

        def write(name, text):
            path = os.path.join(folder, name)
            with open(path, "w", encoding="latin-1") as f:
                f.write(text)
            return path

        xpm = with_delays(check.read(check.stub_of("xpm")), "xpm_cdc_array_single", r"chain\(0\)", "src_in")
        cdc = with_delays(check.read(sources.files["cdc_stable"]), "cdc_stable", "dst_data_d", "src_data")
        text = check.read(framework)
        test = check.read(os.path.join(HERE, "rtc_crossing_test.vhd"))
        named = re.findall(r"^\s*(\w+)\s*=>", test[test.index("port map"):test.index("@OTHER_PORTS@")], re.M)

        inner = [name for name in sources.children(framework) if name != "cdc_stable"]
        files = sources.packages_of([framework] + [sources.files[name] for name in inner])
        files += [check.cut(sources, name, folder) for name in inner]
        files += [write("cdc_stable.vhd", change_cdc(cdc) if change_cdc else cdc),
                  os.path.join(HERE, "rtc_crossing_stubs.vhd"),
                  write("framework.vhd", change_framework(text) if change_framework else text),
                  write("test.vhd", test.replace("@OTHER_PORTS@", other_ports(sources.ports["framework"], named)))]
        if not (ghdl.run("library unisim", "-a", "--std=08", "--work=unisim", check.stub_of("unisim")) and
                ghdl.run("library xpm", "-a", "--std=08", "--work=xpm", write("xpm.vhd", xpm)) and
                ghdl.analyze("the sources", *files) and
                ghdl.run("the test", "-e", *(check.GHDL_FLAGS + ["rtc_crossing_test"]))):
            fail("the test does not compile")

        for period in periods:
            result = subprocess.run([ghdl.program, "-r"] + check.GHDL_FLAGS +
                                    ["rtc_crossing_test", "-gG_CORE_CLK_PS=" + str(period),
                                     "--ieee-asserts=disable-at-0", "--stop-time=100ms"],
                                    cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    universal_newlines=True)
            yield period, result.stdout


def main():
    sources = check.Sources(check.REPO)

    for period, output in simulate(sources):
        done = re.search(r"rtc_crossing_test: (.*)", output)
        if not done:
            print("\n".join(output.splitlines()[:5]))
            fail("framework.vhd with a period of {0} ps".format(period))
        print("period {0} ps: {1}".format(period, done.group(1)))

    broken = {"each bit crosses on its own": {"change_framework": bit_by_bit},
              "cdc_stable does not compare": {"change_cdc": lambda text: change(
                  text, r"if dst_data_d = dst_data_dd then", "if true then")}}
    for name, copy in broken.items():
        for period, output in simulate(sources, periods=PERIODS[1:2], **copy):
            found = re.search(r"the core sees .*?(?=, the last two)", output)
            if not found:
                print("\n".join(output.splitlines()[:5]))
                fail("the bench does not find the defect of the copy: " + name)
            print("broken copy, {0}: {1}".format(name, found.group(0)))

    print("RESULT: PASS")


if __name__ == "__main__":
    main()
