#!/usr/bin/env python3
"""Test of M2M/tools/check_vhdl.py: it accepts a small core, and it finds each mistake that is put
into a copy of the core or of its list of files.

    test_check_vhdl.py nvc|ghdl

The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", ".."))

CONFIG, MAIN, LIST = "CORE/vhdl/config.vhd", "CORE/vhdl/main.vhd", "files.txt"
FILES = {
    CONFIG: """package types is
   type t_groups is array (natural range <>) of natural;
end package;
use work.types.all;
entity config is
   port (group_o : out natural);
end entity;
architecture synthesis of config is
   constant OPTM_SIZE   : natural := 3;
   constant OPTM_GROUPS : t_groups(0 to OPTM_SIZE - 1) := (1, 2,
                                                           3);
begin
   group_o <= OPTM_GROUPS(0);
end architecture;
""",
    MAIN: """library unisim;
use unisim.vcomponents.all;
entity main is
   generic (G_BOARD : string);
   port (clk_i : in bit; data_o : out bit_vector(7 downto 0));
end entity;
architecture synthesis of main is
   signal data : bit_vector(7 downto 0);
begin
   assert G_BOARD = "MEGA65_R6" report "this core is for R6" severity failure;
   i_part : entity work.part generic map (G_SIZE => 16) port map (clk_i => clk_i, data_o => data);
   data_o <= data;
end architecture;
""",
    "M2M/vhdl/part.vhd": """entity part is
   generic (G_SIZE : natural);
   port (clk_i : in bit; data_o : out bit_vector(7 downto 0));
end entity;
architecture synthesis of part is
begin
   assert G_SIZE mod 8 = 0 report "G_SIZE must be a multiple of 8" severity failure;
   data_o <= (others => clk_i);
end architecture;
""",
    "CORE/vhdl/tests/bench.vhd": "This file belongs to a test.\n",
    LIST: """# files
M2M/vhdl/part.vhd       # a comment
CORE/vhdl/config.vhd
CORE/vhdl/main.vhd

elaborate config
elaborate main G_BOARD=MEGA65_R6
""",
}

# (name, file, old text, new text, what the message contains)
CASES = (
    ("a file of the core that is not in the list", LIST, "CORE/vhdl/main.vhd\n", "", "CORE/vhdl/main.vhd is not in the list"),
    ("a file that does not exist", LIST, "vhdl/part.vhd ", "vhdl/parts.vhd ", "M2M/vhdl/parts.vhd does not exist"),
    ("a file that is in the list twice", LIST, "CORE/vhdl/main.vhd\n", "CORE/vhdl/main.vhd\nCORE/vhdl/main.vhd\n", "files.txt:5: CORE/vhdl/main.vhd is in the list twice"),
    ("two files in one line", LIST, "config.vhd\nCORE", "config.vhd CORE", "files.txt:3: one file per line"),
    ("nothing to elaborate", LIST, "elaborate config\nelaborate main G_BOARD=MEGA65_R6\n", "", "files.txt: no line"),
    ("no unit behind elaborate", LIST, "elaborate main G_BOARD", "elaborate G_BOARD", "files.txt:7: elaborate needs the name of a unit"),
    ("a unit that does not exist", LIST, "elaborate config", "elaborate konfig", "elaboration of konfig"),
    ("the wrong order", LIST, "M2M/vhdl/part.vhd       # a comment\nCORE/vhdl/config.vhd\nCORE/vhdl/main.vhd\n",
     "CORE/vhdl/config.vhd\nCORE/vhdl/main.vhd\nM2M/vhdl/part.vhd\n", "analysis"),
    ("a wrong name", MAIN, "data_o <= data;", "data_o <= date;", "analysis"),
    ("a menu with too few groups", CONFIG, "(1, 2,", "(1,", "RESULT: FAIL"),
    ("a wrong width of a port", MAIN, "signal data : bit_vector(7", "signal data : bit_vector(6", "main.vhd"),
)
# The same for mistakes that GHDL does not find
ASSERTIONS = (
    ("an assertion of the core", LIST, "G_BOARD=MEGA65_R6", "G_BOARD=MEGA65_R3", "this core is for R6"),
    ("an assertion in an instance", MAIN, "G_SIZE => 16", "G_SIZE => 12", "G_SIZE must be a multiple of 8"),
)


def main():
    tool = sys.argv[1]
    failed = []
    for name, path, old, new, message in (("no mistake", LIST, "", "", None),) + CASES + ASSERTIONS:
        if tool == "ghdl" and (name, path, old, new, message) in ASSERTIONS:
            continue
        root = tempfile.mkdtemp(prefix="m2m-test-vhdl.")
        try:
            # The script checks the repository in which it is
            os.makedirs(os.path.join(root, "M2M/tools"))
            shutil.copy(os.path.join(ROOT, "M2M/tools/check_vhdl.py"), os.path.join(root, "M2M/tools"))
            shutil.copytree(os.path.join(ROOT, "M2M/vhdl/tests/stubs"), os.path.join(root, "M2M/vhdl/tests/stubs"))
            for source, text in FILES.items():
                if source == path and message:
                    text = text.replace(old, new)
                os.makedirs(os.path.dirname(os.path.join(root, source)), exist_ok=True)
                with open(os.path.join(root, source), "w") as f:
                    f.write(text)
            result = subprocess.run([sys.executable, os.path.join(root, "M2M/tools/check_vhdl.py"), os.path.join(root, LIST),
                                     "--tool", tool], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        finally:
            shutil.rmtree(root)
        output = result.stdout
        last = output.splitlines()[-1] if output else ""
        if message is None:
            # GHDL finds less, and the check has to say so
            notice = "the widths of assignments and the assertions are not checked" in output
            good = result.returncode == 0 and last == "RESULT: PASS" and notice == (tool == "ghdl")
        else:
            good = result.returncode == 1 and last.startswith("RESULT: FAIL ") and message in output and \
                FILES[path].count(old) == 1
        print("{0} {1}: {2}".format("ok  " if good else "BAD ", name, last))
        if not good:
            failed.append(name)
            print("     " + output.replace("\n", "\n     "))
    print("RESULT: FAIL " + ", ".join(failed) if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
