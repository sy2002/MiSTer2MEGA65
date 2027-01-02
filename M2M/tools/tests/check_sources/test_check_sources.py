#!/usr/bin/env python3
"""Test of M2M/tools/check_sources.py: it accepts a small repository with two projects, and it finds
each mistake that is put into a copy of it.

    test_check_sources.py <tool> [<tool> ...]

The tools are nvc, ghdl and iverilog. The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import contextlib
import io
import os
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
import check_sources  # noqa: E402
import check_xpr  # noqa: E402

TOP = """library ieee;
use ieee.std_logic_1164.all;
use work.types.all;

entity mega65_r{0} is
   port (clk_i : in std_logic; data_o : out t_data);
end entity;

architecture synthesis of mega65_r{0} is
begin
   i_part : entity work.part
      generic map (G_FILE => "../../../CORE/m2m-rom/m2m-rom.rom")
      port map (clk_i => clk_i, data_o => data_o);
   i_vendor : entity work.vendor generic map (G_VENDOR => work.vendor_types.C_VENDOR);
end architecture;
"""
PART = """library ieee;
use ieee.std_logic_1164.all;
use std.textio.all;
use work.types.all;

library unisim;
use unisim.vcomponents.all;

entity part is
   generic (G_FILE : string);
   port (clk_i : in std_logic; data_o : out t_data);
end entity;

architecture synthesis of part is
   component filter is
      port (Clk : in std_logic; d : in std_logic_vector(7 downto 0); q : out std_logic_vector(7 downto 0));
   end component;

   impure function lines_in(name : string) return natural is
      file f : text open read_mode is name;
      variable l : line;
      variable result : natural := 0;
   begin
      while not endfile(f) loop
         readline(f, l);
         result := result + 1;
      end loop;
      return result;
   end function;

   constant C_LINES : natural := lines_in(G_FILE);
   constant C_FONT  : natural := lines_in("../font/font.rom");
   signal clk  : std_logic;
   signal sync : std_logic;
   signal data : t_data;
begin
   i_bufg : bufg port map (i => clk_i, o => clk);
   i_csync : entity work.csync generic map (LENGTH => 5) port map (clk => clk, hsync => '0', csync => sync);
   data <= (0 => sync, others => '0');
   -- Only R6 has this file
   gen_dac : if false generate
      i_dac : entity work.dac port map (clk_i => clk);
   end generate gen_dac;
   i_filter : filter port map (Clk => clk, d => data, q => data_o);
end architecture;
"""
SOURCES = {
    "M2M/vhdl/top_r{0}.vhd": TOP,
    "M2M/r{0}.xdc": "# pins\n",
    "M2M/vhdl/part.vhd": PART,
    "M2M/vhdl/types.vhd": "library ieee;\nuse ieee.std_logic_1164.all;\npackage types is\n"
                          "   subtype t_data is std_logic_vector(7 downto 0);\nend package;\n",
    # A file that no simulator reads
    "M2M/vhdl/vendor.vhd": "package vendor_types is\n   constant C_VENDOR : natural := 1;\nend package;\n"
                           "entity vendor is\n   generic (G_VENDOR : natural);\nend entity;\n"
                           "architecture synthesis of vendor is\nbegin\n   vendor syntax;\nend architecture;\n",
    "M2M/vhdl/vendor.sv": "module vendor_sv #(parameter W = 2) (input clk, input [W-1:0] d);\n   vendor syntax here;\nendmodule\n",
    "M2M/vhdl/csync.sv": "module csync #(parameter LENGTH = 16'h0004, parameter OTHER = 2) (\n   input clk, hsync, // a comment, with a comma\n   output reg csync\n);\n"
                         "always @(posedge clk) csync <= hsync ^ late;\nreg late = 0;\nendmodule\n",
    "M2M/vhdl/filter.v": "module filter(clk, d, q);\ninput clk;\ninput [7:0] d;\noutput [7:0] q;\n"
                         "stage #(.W(8)) s(.clk(clk), .d(d), .q(q));\n"
                         "marker #(.DEPTH(3)) m(.CLK(clk));\nvendor_sv #(.W(8)) v(.clk(clk), .d(d));\nendmodule\n",
    "M2M/vhdl/marker.vhd": "entity marker is\n   generic (Depth : natural);\n   port (Clk : in bit);\nend entity;\narchitecture a of marker is\nbegin\nend architecture;\n",
    "M2M/vhdl/dac.vhd": "library ieee;\nuse ieee.std_logic_1164.all;\nentity dac is\n   port (clk_i : in std_logic);\nend entity;\n"
                        "architecture a of dac is\nbegin\nend architecture;\n",
    "M2M/vhdl/stage.v": "module stage #(parameter W = 4) (input clk, input [W-1:0] d, output reg [W-1:0] q);\n"
                        "always @(posedge clk) q <= d;\nendmodule\n",
}
EXCEPTIONS = """# tool, file, reason
nvc       M2M/vhdl/vendor.vhd  a syntax of its own
ghdl      M2M/vhdl/vendor.vhd  a syntax of its own
iverilog  M2M/vhdl/vendor.sv   a syntax of its own
"""
VHDL = ("nvc", "ghdl")

FILE = """      <File Path="$PPRDIR/../{0}">
        <FileInfo{1}>
          <Attr Name="UsedIn" Val="synthesis"/>
        </FileInfo>
      </File>
"""

# (name, tools, file, old text, new text, what the message contains, or None if the script accepts it)
P, F = "M2M/vhdl/part.vhd", "M2M/vhdl/filter.v"
GENERATE = "/* a comment\n */ wire [1:0] y;\ngenerate genvar i;\nfor (i = 0; i < 2; i = i + 1) begin : g\n   {0}\nend\nendgenerate\n" \
           "wire signed [1:0] many, any, late_too = 2'b11;\nassign any = d[0];\nmarker #"
# The word "generate" is optional. {0} is the block, {1} the declaration of the signal behind it
BLOCK = "wire [1:0] y;\nlocalparam ONE = 1;\n{0}\n{1}\nmarker #"
STAGE = "stage #(.W(1)) x(.clk(any), .d(d[0]), .q(y[0]));"
ANY = "wire any = d[0];"
OWN = "stage #(.W(1)) x(.clk(clk), .d(d[0]), .q(own)); stage #(.W(1)) z(.clk(clk), .d(own), .q(y[0]));"
ABOVE = "a generate block connects any above its declaration"
XPR, LIST = "CORE/CORE-R{0}.xpr", "unchecked.txt"
CASES = (
    # The top names the ROM of the firmware as Vivado sees it, and Vivado also looks next to the source file
    ("a file of a build step, relative to the source file", ("nvc",), "M2M/vhdl/top_r{0}.vhd", "../../../CORE/m2m-rom/", "../../CORE/m2m-rom/", None),
    ("no VHDL behind the begin", VHDL, P, "begin\n   i_bufg", "begin\n   this is not vhdl at all;\n   i_bufg", "part.vhd"),
    ("no VHDL in the top of one board", VHDL, "M2M/vhdl/top_r6.vhd", "begin\n", "begin\n   this is not vhdl at all;\n", "top_r6.vhd"),
    ("a wrong width", ("nvc",), P, "d => data,", "d => data(6 downto 0),", "nvc: length of value 7"),
    ("a data file does not exist", ("nvc",), P, "font/font.rom", "font/fond.rom", "failed to open ../font/fond.rom"),
    ("a component with a port that the module does not have", VHDL, P, "Clk : in std_logic; d ", "Clock : in std_logic; d ",
     "the Verilog module filter has no port clock"),
    ("a component with a wrong width", VHDL, P, "q : out std_logic_vector(7", "q : out std_logic_vector(8", "the port q of the Verilog module filter has 8 bits"),
    ("a component with a wrong direction", VHDL, P, "Clk : in ", "Clk : out ", "the port clk of the Verilog module filter is an input"),
    ("an instance with a wrong port of a module", VHDL, P, "hsync => '0'", "hsink => '0'", "i_csync connects hsink"),
    ("an instance with a wrong parameter of a module", VHDL, P, "LENGTH => 5", "WIDTH => 5", "part.vhd:38"),
    ("an instance without an input of a module", VHDL, P, "hsync => '0', ", "", "part.vhd:38"),
    ("a unit that only another board has", ("nvc",), "M2M/vhdl/top_r3.vhd", "i_vendor : entity work.vendor generic", "i_top : entity work.mega65_r6 generic", "top_r3.vhd"),
    ("no Verilog", ("iverilog",), F, "input clk;", "input clk clk;", "filter.v"),
    ("a wrong name in Verilog", ("iverilog",), F, ".d(d), .q", ".e(d), .q", "is not a port of s"),
    ("a file that only Verilog uses is not in the projects", ("iverilog",), XPR, FILE.format("M2M/vhdl/stage.v", ""), "", "Unknown module type: stage"),
    ("a wrong port of a VHDL entity in Verilog", ("iverilog",), F, ".CLK(clk)", ".CLOCK(clk)", "is not a port of m"),
    ("a wrong generic of a VHDL entity in Verilog", ("iverilog",), F, ".DEPTH(3)", ".HEIGHT(3)", "HEIGHT"),
    ("a VHDL entity that Verilog uses is not in the projects", ("iverilog",), XPR, FILE.format("M2M/vhdl/marker.vhd", ' SFType="VHDL2008"'), "",
     "Unknown module type: marker"),
    ("an unknown kind of file", ("nvc", "iverilog"), XPR, "r{0}.xdc", "core.xci", "nobody checks M2M/core.xci"),
    ("a file that nobody can read and that is not in the list", VHDL, LIST, "{1:<10}M2M/vhdl/vendor.vhd  a syntax of its own\n", "", "vendor.vhd"),
    ("the same in Verilog", ("iverilog",), LIST, "iverilog  M2M/vhdl/vendor.sv   a syntax of its own\n", "", "vendor.sv"),
    ("a readable file in the list", VHDL, "M2M/vhdl/vendor.vhd", "   vendor syntax;\n", "", "vendor.vhd is readable"),
    ("a readable Verilog file in the list", ("iverilog",), "M2M/vhdl/vendor.sv", "   vendor syntax here;\n", "", "vendor.sv is readable"),
    # Icarus Verilog reads this file alone, because it does not see that stage has no such parameter
    ("a Verilog file in the list that stops the design", ("iverilog",), "M2M/vhdl/vendor.sv", "   vendor syntax here;\n",
     "   stage #(.NO(3)) s(.clk(clk), .d(d), .q());\n", None),
    ("a file of the list that is in no project", ("nvc",), LIST, "nvc       M2M/vhdl/vendor.vhd", "nvc       M2M/vhdl/vendor2.vhd", "vendor2.vhd is in the list of exceptions, but in no project"),
    # A name at the port of an instance makes a new signal, if it is not declared yet
    ("an instance in a generate block uses a signal above its declaration", ("iverilog",), F, "marker #",
     GENERATE.format("stage #(.W(1)) x(.clk(any), .d(d[0]), .q(y[i]));"), "filter.v:10: a generate block connects any above its declaration"),
    ("the same in an expression at the port", ("iverilog",), F, "marker #",
     GENERATE.format("stage #(.W(1)) x(.clk(clk && any), .d(d[0]), .q(y[i]));"), "filter.v:10: a generate block connects any"),
    ("the left side of an assign in a generate block", ("iverilog",), F, "marker #",
     GENERATE.format("assign late_too = y[i];"), "filter.v:10: a generate block connects late_too"),
    ("a loop without the word generate", ("iverilog",), F, "marker #",
     BLOCK.format("for (genvar i = 0; i < 1; i = i + 1) begin : g\n   " + STAGE + "\nend", ANY), "filter.v:9: " + ABOVE),
    ("an if without the word generate", ("iverilog",), F, "marker #", BLOCK.format("if (ONE) begin : g\n   " + STAGE + "\nend", ANY), "filter.v:9: " + ABOVE),
    ("a case without the word generate", ("iverilog",), F, "marker #",
     BLOCK.format("case (ONE)\n1: begin : g\n   " + STAGE + "\nend\nendcase", ANY), "filter.v:10: " + ABOVE),
    ("an if without begin and end", ("iverilog",), F, "marker #", BLOCK.format("if (ONE)\n   " + STAGE, ANY), "filter.v:9: " + ABOVE),
    ("a case without begin and end", ("iverilog",), F, "marker #", BLOCK.format("case (ONE)\n1: " + STAGE + "\nendcase", ANY), "filter.v:9: " + ABOVE),
    ("a block inside of another one", ("iverilog",), F, "marker #",
     BLOCK.format("if (ONE) begin : g\nif (ONE) begin : h\n   " + STAGE + "\nend\n" + ANY + "\nend", ""), "filter.v:10: " + ABOVE),
    ("the declaration in the line of the instance", ("iverilog",), F, "marker #", BLOCK.format("if (ONE) begin : g " + STAGE + " end " + ANY, ""), "filter.v:8: " + ABOVE),
    ("a late signal with the type int", ("iverilog",), F, "marker #",
     BLOCK.format("if (ONE) begin : g " + STAGE + " end", "int any;\nalways @(posedge clk) any <= d;"), "filter.v:8: " + ABOVE),
    ("a late signal with a type of its own", ("iverilog",), F, "marker #",
     BLOCK.format("typedef logic t_bit;\nif (ONE) begin : g " + STAGE + " end", "t_bit any;\nassign any = d[0];"), "filter.v:9: " + ABOVE),
    ("a late signal with the type tri1", ("iverilog",), F, "marker #", BLOCK.format("if (ONE) begin : g " + STAGE + " end", "tri1 any;\nassign any = d[0];"), "filter.v:8: " + ABOVE),
    # These are connected correctly. csync.sv has such a name outside of a generate block.
    ("the right side of an assign in a generate block", ("iverilog",), F, "marker #", GENERATE.format("assign y[i] = any;"), None),
    ("an always block in a generate block", ("iverilog",), F, "marker #", GENERATE.format("reg r; always @(posedge clk) r <= any;"), None),
    ("a signal of the generate block that nobody declares", ("iverilog",), F, "marker #",
     GENERATE.format("stage #(.W(1)) x(.clk(clk), .d(d[0]), .q(own)); stage #(.W(1)) z(.clk(clk), .d(own), .q(y[i]));"), None),
    ("another block has a signal with this name", ("iverilog",), F, "marker #",
     BLOCK.format("if (ONE) begin : g " + OWN + " end", "if (ONE) begin : h\n   wire own = d[1];\n   assign y[1] = own;\nend"), None),
    ("a function has an input with this name", ("iverilog",), F, "marker #",
     BLOCK.format("if (ONE) begin : g " + OWN + " end", "function f;\n   input own;\n   f = !own;\nendfunction"), None),
    ("the instance behind it has a port with this name", ("iverilog",), F, "marker #",
     BLOCK.format("if (ONE) begin : g " + OWN.replace("own", "CLK") + " end", ""), None),
    ("an element of a vector that is declared below", ("iverilog",), F, "marker #",
     GENERATE.format("stage #(.W(1)) x(.clk(many[i]), .d(d[0]), .q(y[i]));"), None),
    ("an instance outside of a generate block", ("iverilog",), F, "marker #",
     "wire y;\nstage #(.W(1)) x(.clk(any), .d(d[0]), .q(y));\nwire any;\nassign any = d[0];\nmarker #", None),
    ("no reason", ("nvc",), LIST, "ghdl      M2M/vhdl/vendor.vhd  a syntax of its own", "ghdl      M2M/vhdl/vendor.vhd", "unchecked.txt:3"),
)


def write_repository(root):
    """Return {path: text}."""
    files = {"M2M/font/font.rom": "0000\n", "M2M/core.xci": "\n", LIST: EXCEPTIONS}
    for board in "36":
        entries = ""
        for pattern, text in SOURCES.items():
            name = pattern.format(board)
            files[name] = text.format(board) if name != pattern else text
            if board == "6" or not name.endswith("dac.vhd"):
                entries += FILE.format(name, ' SFType="VHDL2008"' if name.endswith(".vhd") else "")
        files[XPR.format(board)] = (
            '<Project>\n  <FileSets>\n    <FileSet Name="sources_1" Type="DesignSrcs">\n' + entries +
            '      <Config>\n        <Option Name="TopModule" Val="mega65_r' + board + '"/>\n      </Config>\n'
            "    </FileSet>\n  </FileSets>\n</Project>\n")
    for name, text in files.items():
        os.makedirs(os.path.dirname(os.path.join(root, name)), exist_ok=True)
        with open(os.path.join(root, name), "w") as f:
            f.write(text)
    return files


def run(root, tool):
    """Run the script in this process, because starting Python for every case takes time. Return its
    status and what it prints."""
    del check_sources.errors[:], check_xpr.errors[:]
    sys.argv[1:] = [os.path.join(root, LIST), "--tool", tool, "--root", root]
    with contextlib.redirect_stdout(io.StringIO()) as output:
        try:
            status = check_sources.main()
        except SystemExit as stop:                      # a text is the message, and the status is 1
            print(stop.code)
            status = 1
    return status, output.getvalue()


# Programs in the place of Icarus Verilog: what it is, the program, the status and a part of the last line. {0} is
# Python and {1} the real program.
#
# Version 12.0 does not know the option for late declarations, and it never warns about a signal that is declared
# further down. It does not see the mistake that this suite is there for, so the suite must not pass without a word.
# A program that is broken is no old version: this is a failure.
OLD_ICARUS = """#!{0}
import subprocess, sys
if "-V" in sys.argv:
    print("Icarus Verilog version 12.0 (stable) (v12_0)")
    sys.exit(0)
if "-gno-strict-declaration" in sys.argv:
    print("Warning: Unknown/Unsupported Language generation no-strict-declaration.")
arguments = [a for a in sys.argv[1:] if a != "-gno-strict-declaration"]
if len(arguments) == len(sys.argv) - 1:
    arguments.insert(0, "-gno-strict-declaration")
done = subprocess.run([{1!r}] + arguments, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
print("".join(line for line in done.stdout.splitlines(True) if "implicit definition of wire" not in line), end="")
sys.exit(done.returncode)
"""
PROGRAMS = (
    ("a version that does not see a late signal", OLD_ICARUS, 2, "RESULT: SKIP found Icarus Verilog version 12.0 "),
    ("a program that prints nothing", "#!/bin/sh\nexit 0\n", 1, "does not work: it prints nothing"),
    ("a program that prints rubbish", "#!/bin/sh\necho 'no licence for version 1.0'\nexit 3\n", 1,
     "does not work: status 3, no licence for version 1.0"),
    ("a program that says its version and fails", "#!/bin/sh\necho 'Icarus Verilog version 12.0 (stable)'\nexit 1\n", 1,
     "does not work: status 1"),
    ("a good program that does not know -V", '#!/bin/sh\n[ "$1" = -V ] && exit 1\nexec "{1}" "$@"\n', 0, "RESULT: PASS"),
)


def play_icarus(text):
    """Run the script with this program in the place of Icarus Verilog."""
    root = tempfile.mkdtemp(prefix="m2m-test-sources.")
    real = os.environ.get("IVERILOG")
    try:
        write_repository(root)
        program = os.path.join(root, "played-iverilog")
        with open(program, "w") as f:
            f.write(text.format(sys.executable, shutil.which(real or "iverilog")))
        os.chmod(program, 0o755)
        os.environ["IVERILOG"] = program
        return run(root, "iverilog")
    finally:
        os.environ.pop("IVERILOG")
        if real:
            os.environ["IVERILOG"] = real
        shutil.rmtree(root)


def main():
    failed = []
    all_tools = sys.argv[1:]                            # run() changes the arguments
    for tool in all_tools:
        for name, tools, path, old, new, message in (("no mistake", (tool,), "", "", "", None),) + CASES:
            if tool not in tools:
                continue
            root = tempfile.mkdtemp(prefix="m2m-test-sources.")
            changes = 0
            try:
                files = write_repository(root)
                for board in "36" if "{0}" in path else "3" if path else "":
                    source = path.format(board)
                    text, wanted = files[source], old.format(board, tool)
                    changes += text.count(wanted) == 1
                    with open(os.path.join(root, source), "w") as f:
                        f.write(text.replace(wanted, new.format(board)))
                status, output = run(root, tool)
            finally:
                shutil.rmtree(root)
            last = output.splitlines()[-1] if output else ""
            if name == "no mistake" and status == 2:    # the installed tool is too old for this suite, too
                print(last)
                return 2
            if message is None:
                good = status == 0 and last == "RESULT: PASS" and (changes or not path)
            else:
                good = status == 1 and last.startswith("RESULT: FAIL ") and message in output and changes
            print("{0} {1}: {2}: {3}".format("ok  " if good else "BAD ", tool, name, last))
            if not good:
                failed.append("{0}: {1}".format(tool, name))
                print("     " + output.replace("\n", "\n     "))
    for name, program, wanted, message in PROGRAMS if "iverilog" in all_tools else ():
        status, output = play_icarus(program)
        last = output.splitlines()[-1] if output else ""
        good = status == wanted and message in last and (status != 1 or "1 error," in last)
        print("{0} iverilog: {1}: {2}".format("ok  " if good else "BAD ", name, last))
        if not good:
            failed.append(name)
            print("     " + output.replace("\n", "\n     "))
    print("RESULT: FAIL " + ", ".join(failed) if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
