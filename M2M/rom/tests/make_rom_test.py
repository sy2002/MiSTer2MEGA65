#!/usr/bin/env python3
"""Test of CORE/m2m-rom/make_rom.sh: it must not hand an unusable firmware to Vivado.

The test works in a temporary copy. It builds the firmware of the core once,
and then small stand-ins with the defects that a porter can cause. All builds
run without a working clipboard, as on a machine without a desktop.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
ROM_MAX = 28672         # the ROM ends at 0x7000, where the I/O starts

# The layout of a firmware in the smallest form
STAND_IN = """
                .ORG    {start}
START           HALT
{code}
                .BLOCK  {fill}
END_OF_ROM      .DW     0
{behind}
                .ORG    {variables}
VARIABLE        .BLOCK  10
"""

failures = []


def check(name, ok, output=""):
    print("%-4s %s" % ("ok" if ok else "FAIL", name))
    if not ok:
        failures.append(name)
        for line in output.splitlines()[-8:]:
            print("     | " + line)


class Tree:
    """A copy of the parts of the repository that make_rom.sh reads and writes."""

    def __init__(self, folder):
        self.rom_dir = os.path.join(folder, "CORE", "m2m-rom")
        shutil.copytree(os.path.join(ROOT, "CORE", "m2m-rom"), self.rom_dir)
        shutil.copytree(os.path.join(ROOT, "CORE", "vhdl"), os.path.join(folder, "CORE", "vhdl"))
        # The Shell includes files that make_rom.sh generates in CORE/m2m-rom.
        # So it has to be a copy: a link would lead to the files of the repository.
        framework = os.path.join(ROOT, "M2M")
        shutil.copytree(framework, os.path.join(folder, "M2M"),
                        ignore=lambda path, names: ["QNICE"] if path == framework else [])
        os.symlink(os.path.join(framework, "QNICE"), os.path.join(folder, "M2M", "QNICE"))

        clipboard = os.path.join(folder, "bin")
        os.mkdir(clipboard)
        for tool in ("pbcopy", "xclip"):
            with open(os.path.join(clipboard, tool), "w") as f:
                f.write("#!/bin/sh\nexit 1\n")
            os.chmod(os.path.join(clipboard, tool), 0o755)
        self.env = dict(os.environ, PATH=clipboard + os.pathsep + os.environ["PATH"])

    def path(self, name):
        return os.path.join(self.rom_dir, name)

    def no_result(self):
        """Is there nothing that Vivado could take for a firmware?"""
        return not any(os.path.exists(self.path(name)) for name in ("m2m-rom.rom", "m2m-strings.rom"))

    def words(self, name):
        with open(self.path(name)) as f:
            return [line.split() for line in f]

    def build(self, script="./make_rom.sh", folder=None):
        done = subprocess.run(["bash", script], cwd=folder or self.rom_dir, env=self.env,
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT)
        return done.returncode, done.stdout.decode("latin-1")

    def build_stand_in(self, start="0x0000", code="", fill=1, behind="", variables="0x8000"):
        with open(self.path("m2m-rom.asm"), "w") as f:
            f.write(STAND_IN.format(start=start, code=code, fill=fill, behind=behind,
                                    variables=variables))
        return self.build()

    def expect_error(self, name, text, **defect):
        status, out = self.build_stand_in(**defect)
        check(name, status == 1 and text in out and self.no_result(), out)


def names_test(tree):
    """The firmware gets names for the menu and for the devices."""
    vhdl = os.path.join(tree.rom_dir, "..", "vhdl")
    texts = {}
    for name in ("mega65.vhd", "config.vhd", "globals.vhd"):
        with open(os.path.join(vhdl, name), encoding="latin-1") as f:
            texts[name] = f.read()

    expected = {}
    for file, old, new in (("mega65.vhd", "C_MENU_", "OSM_"), ("config.vhd", "OPTM_G_", "OPTM_G_"),
                           ("config.vhd", "OPTM_FLAG_", "OPTM_FLAG_"), ("globals.vhd", "C_DEV_", "DEV_")):
        for name, value in re.findall(r"^constant %s(\w+)\s*:.*?:=\s*(.*?);" % old, texts[file], re.M):
            if not value.startswith("16#"):
                expected[new + name] = int(value.strip('x"'), 16 if '"' in value else 10)

    def names():
        with open(tree.path("osm_const.asm")) as f:
            return {name: int(value, 0) for name, value in re.findall(r"^(\w+)\s+\.EQU\s+(\w+)$", f.read(), re.M)}

    check("menu lines, menu groups, flags and devices get names", len(expected) > 3 and names() == expected)

    def change(name, file, add, error, remove=None, **more):
        """Add a line to a VHDL file or remove all lines that contain a text."""
        with open(os.path.join(vhdl, file), "w", encoding="latin-1") as f:
            f.write(re.sub(r".*%s.*\n" % remove, "", texts[file]) if remove else texts[file] + add)
        status, out = tree.build_stand_in()
        if error:
            check(name, status == 1 and error in out and tree.no_result(), out)
        else:
            check(name, status == 0 and names() == dict(expected, **more), out)
        with open(os.path.join(vhdl, file), "w", encoding="latin-1") as f:
            f.write(texts[file])

    change("other ways to write a constant", "mega65.vhd",
           "   Constant\tc_menu_A_B:natural:=99 ; -- x\n-- constant C_MENU_C : natural := 5;\n", None, OSM_A_B=99)
    change("a constant on two lines is an error", "mega65.vhd", "constant C_MENU_LONG : natural :=\n   7;\n",
           "constant C_MENU_LONG in line %d" % (texts["mega65.vhd"].count("\n") + 1))
    change("a constant that has to be calculated is an error", "config.vhd",
           "constant OPTM_G_NEXT : integer := OPTM_G_OTHER + 1;\n", "constant OPTM_G_NEXT")
    change("a core without the number of its flags is an error", "config.vhd", "", "cannot read the constant OPTM_FLAGS",
           remove="constant OPTM_FLAGS ")
    change("constants in comments get no name", "mega65.vhd",
           "/* text\nconstant C_MENU_A : natural := 5;\n */ constant C_MENU_B : natural := 6; /* x */ -- /*\n"
           "constant C_MENU_C : natural := 7;\n", None, OSM_B=6, OSM_C=7)
    change("a group in hex gets a name, a flag does not", "config.vhd",
           "constant OPTM_G_A : integer := 16#000FE#;\nconstant OPTM_G_B : integer := 16#00100#;\n", None,
           OPTM_G_A=0xFE)
    for what, text in (("two constants on one line", "constant C_MENU_A : natural := 5; constant C_MENU_LOST : natural := 6;"),
                       ("two names in one constant", "constant C_MENU_A, C_MENU_LOST : natural := 5;"),
                       ("the name on the next line", "constant\n   C_MENU_LOST : natural := 5;"),
                       ("a constant behind a signal", "signal x : bit; constant C_MENU_LOST : natural := 5;")):
        change("%s: an error" % what, "mega65.vhd", text + "\n", "constant C_MENU_LOST in line")

    # The author of a core may have a name with a letter that is not ASCII
    locale, tree.env["LC_ALL"] = tree.env.get("LC_ALL"), "en_US.UTF-8"
    change("a Latin-1 letter in a comment is no error", "config.vhd", "-- f\374r\n", None)
    tree.env.pop("LC_ALL")
    if locale is not None:
        tree.env["LC_ALL"] = locale

    change("a core without names for its menu is an error", "mega65.vhd", "", "no constant C_MENU_", remove="C_MENU_")


def filters_test(tree):
    """make_rom.sh hands the tables of the core to make_filter_rom.sh."""
    with open(tree.path("make_rom.sh")) as f:
        script = f.read()
    # The comment above the list shows how to write a table into it
    example = re.search(r"^# +CORE_FILTERS=\((.+)\)$", script, re.M)
    check("make_rom.sh has an example for a filter table of the core", example is not None)
    for name, table, error in (("a filter table of the core", example.group(1) if example else "", None),
                               ("a filter table that is missing is an error", "no-such-table.asm", "not found")):
        with open(tree.path("make_rom.sh"), "w") as f:
            f.write(re.sub(r"^CORE_FILTERS=\([^)]*\)", "CORE_FILTERS=(%s)" % table, script, flags=re.M))
        status, out = tree.build_stand_in()
        if error:
            check(name, status == 1 and error in out and not os.path.exists(tree.path("m2m-rom.rom")) and
                  not os.path.exists(tree.path("video_filters.rom")), out)
        else:
            check(name, status == 0 and "6/8 slots" in out and len(tree.words("video_filters.rom")) == 8 * 256, out)
    with open(tree.path("make_rom.sh"), "w") as f:
        f.write(script)


def ram_test(tree, out):
    """Variables, heaps and stacks have to fit into the RAM. out is the output of a good build."""
    free = re.search(r"Shell RAM: (\d+) words are free\.", out)
    check("make_rom.sh says how many words of RAM are free", free is not None, out)

    # As many remembered files as it takes to fill the RAM
    config = os.path.join(tree.rom_dir, "..", "vhdl", "config.vhd")
    with open(config, encoding="latin-1") as f:
        text = f.read()
    files = int(re.search(r"^constant RMB_FILES\s*:\s*natural\s*:=\s*(\d+);", text, re.M).group(1))
    if files and free:
        more = int(free.group(1)) // 257 + 1
        with open(config, "w", encoding="latin-1") as f:
            f.write(re.sub(r"^(constant RMB_FILES\s*:\s*natural\s*:=\s*)\d+", r"\g<1>%d" % (files + more), text, flags=re.M))
        status, out = tree.build()
        missing = more * 257 - int(free.group(1))
        check("RMB_FILES = %d is an error" % (files + more),
              status == 1 and "the RAM is too small" in out and "need %d words more" % missing in out and tree.no_result(), out)

        # Who does what the message says gets a firmware, and the menu checker agrees with it
        with open(tree.path("m2m-rom.asm")) as f:
            firmware = f.read()
        line = re.search(r"^ *(HEAP_SIZE\s+\.EQU.*)$", out, re.M)
        with open(tree.path("m2m-rom.asm"), "w") as f:
            f.write(re.sub(r"(#else.*?\n)HEAP_SIZE .*?\n", lambda m: "%s%s\n" % (m.group(1), line.group(1)), firmware, flags=re.S)
                    if line else firmware)
        status, out = tree.build()
        check("with the new line for HEAP_SIZE it builds", status == 0 and "Shell RAM: 0 words are free." in out, out)
        done = subprocess.run([sys.executable, os.path.join(tree.rom_dir, "..", "..", "M2M", "tools", "check_menu.py")],
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        check("and check_menu.py accepts the line", line is not None and done.returncode == 0, done.stdout)
        with open(tree.path("m2m-rom.asm"), "w") as f:
            f.write(firmware)
        with open(config, "w", encoding="latin-1") as f:
            f.write(text)

    sizes = "HEAP .EQU 0x9000\nMENU_HEAP_SIZE .EQU 0x0800\nHEAP_SIZE .EQU 0x%04X\nSTACK_SIZE .EQU 0x0600\nVAR$STACK_START .EQU 0xFEE0\n"
    status, out = tree.build_stand_in(code=sizes % 0x60DE)
    check("a firmware that fills the RAM builds", status == 0 and "Shell RAM: 0 words are free." in out, out)
    tree.expect_error("one word of RAM more is an error", "need 1 words more", code=sizes % 0x60DF)


def remembered_files_test(tree):
    """A core that remembers nothing can delete the menu lines of the example."""
    vhdl = os.path.join(tree.rom_dir, "..", "vhdl")
    if not os.path.exists(tree.path("remembered_files.asm")):
        return
    sources = {}
    for name in os.listdir(tree.rom_dir):
        if name.endswith(".asm") and name != "osm_const.asm":
            with open(tree.path(name)) as f:
                sources[name] = set(re.findall(r"\b(?:OSM|OPTM_G)_\w+", re.sub(r";.*", "", f.read())))
    names = sources.pop("remembered_files.asm") - set().union(*sources.values())
    texts = {}
    for name in ("config.vhd", "mega65.vhd"):
        with open(os.path.join(vhdl, name), encoding="latin-1") as f:
            texts[name] = text = f.read()
        for constant in names:
            text = re.sub(r"^constant %s\s*:.*\n" % constant.replace("OSM_", "C_MENU_", 1), "", text, flags=re.M | re.I)
        text = re.sub(r"^(constant RMB_FILES\s*:\s*natural\s*:=\s*)\d+", r"\g<1>0", text, flags=re.M)
        with open(os.path.join(vhdl, name), "w", encoding="latin-1") as f:
            f.write(text)
    status, out = tree.build()
    check("RMB_FILES = 0 without the menu lines of the remembered files: %s" % ", ".join(sorted(names)), status == 0, out)
    for name, text in texts.items():
        with open(os.path.join(vhdl, name), "w", encoding="latin-1") as f:
            f.write(text)


def run(folder):
    tree = Tree(folder)

    status, out = tree.build()
    size = re.search(r"Shell ROM: (\d+)/%d words\." % ROM_MAX, out)
    check("the firmware of the core builds", status == 0 and size is not None, out)
    if failures:
        return
    size = int(size.group(1))
    rom = tree.words("m2m-rom.rom")
    image = tree.words("m2m-rom.out")
    check("the ROM holds every word of the code at its address",
          len(rom) == size and all(int(record[0], 16) == address and int(record[1], 16) == int(word[0], 2)
                                   for address, (word, record) in enumerate(zip(rom, image))))
    check("everything behind the ROM is a variable",
          len(image) > size and all(int(record[0], 16) >= 0x8000 for record in image[size:]))
    wrapper = os.path.join(folder, "M2M", "vhdl", "qnice_wrapper.vhd")
    with open(wrapper) as f:
        vhdl = f.read()
    characters = 1 << int(re.search(r"constant C_STRROM_ADDR_WIDTH\s*:\s*natural\s*:=\s*(\d+);", vhdl).group(1))
    used = re.search(r"String ROM: (\d+)/(\d+) characters", out)
    strings = tree.words("m2m-strings.rom")
    check("the string ROM has the size of its block RAM and holds the messages",
          used and 0 < int(used.group(1)) <= int(used.group(2)) == len(strings) == characters
          and b"FATAL ERROR" in bytes(int(word[0], 16) for word in strings), out)

    remembered_files_test(tree)
    ram_test(tree, out)
    names_test(tree)
    filters_test(tree)

    # START and END_OF_ROM are two words of the stand-in
    status, out = tree.build_stand_in(fill=ROM_MAX - 2)
    check("a firmware that fills the ROM builds",
          status == 0 and "Shell ROM: %d/%d words." % (ROM_MAX, ROM_MAX) in out, out)
    tree.expect_error("one word more is an error", "exceeds", fill=ROM_MAX - 1)
    tree.expect_error("code behind END_OF_ROM is an error", "after the END_OF_ROM marker",
                      behind="                .DW     1")
    tree.expect_error("a gap in the ROM is an error", "outside the contiguous image",
                      code="                .ORG    0x0100")
    tree.expect_error("an unknown label is an error", "assembling m2m-rom.asm failed",
                      code="                RBRA    NO_SUCH_LABEL, 1")
    tree.expect_error("a missing include file is an error", "preprocessor failed",
                      code='#include "no-such-file.asm"')

    # It does not matter where the script is started
    tree.build_stand_in()
    for name, script, start in (("the root of the core", os.path.join("CORE", "m2m-rom", "make_rom.sh"), folder),
                                ("another folder", tree.path("make_rom.sh"), os.path.join(folder, "bin"))):
        os.remove(tree.path("m2m-rom.rom"))
        before = os.listdir(start)
        status, out = tree.build(script, start)
        check("make_rom.sh starts in %s" % name,
              status == 0 and os.path.exists(tree.path("m2m-rom.rom")) and os.listdir(start) == before, out)
        if status:
            tree.build_stand_in()

    # With CDPATH in the environment "cd" may go into the same folder of another core
    other = os.path.join(folder, "other")
    shutil.copytree(tree.rom_dir, os.path.join(other, "CORE", "m2m-rom"))
    tree.env["CDPATH"] = other
    status, out = tree.build(os.path.join("CORE", "m2m-rom", "make_rom.sh"), folder)
    del tree.env["CDPATH"]
    check("make_rom.sh does not follow CDPATH into another core", status == 0
          and os.path.exists(os.path.join(other, "CORE", "m2m-rom", "m2m-rom.rom")) and "other" not in out, out)

    # A core that does not use the Shell has no strings to move
    status, out = tree.build_stand_in()
    check("without strrom.asm the string ROM is empty",
          status == 0 and "String ROM: not used" in out
          and set(word[0] for word in tree.words("m2m-strings.rom")) == {"00"}, out)
    with open(wrapper, "w") as f:
        f.write(vhdl.replace("C_STRROM_ADDR_WIDTH ", "C_OTHER_WIDTH "))
    tree.expect_error("an unknown size of the string ROM is an error", "C_STRROM_ADDR_WIDTH")
    with open(wrapper, "w") as f:
        f.write(vhdl)

    status, out = tree.build_stand_in(start="0x8000", variables="0x9000")
    check("a firmware for RAM builds and is not judged as a ROM",
          status == 0 and "Firmware for RAM" in out, out)

    # A fresh clone has no assembler. The firmware of the build above is still there.
    link = os.path.join(folder, "M2M", "QNICE")
    os.remove(link)
    old = os.path.exists(tree.path("m2m-rom.rom"))
    status, out = tree.build()
    check("a missing assembler is an error, and no old firmware is left",
          old and status == 1 and "make_qasm.sh" in out and tree.no_result(), out)

    left = [name for name in os.listdir(tree.rom_dir) if name.startswith("__") or name.endswith(".tmp")]
    check("no temporary file is left", not left, " ".join(left))


def main():
    with tempfile.TemporaryDirectory() as folder:
        run(folder)
    if failures:
        print("RESULT: FAIL " + ", ".join(failures))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
