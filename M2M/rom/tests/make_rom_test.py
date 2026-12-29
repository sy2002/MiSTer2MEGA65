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

    def words(self, name):
        with open(self.path(name)) as f:
            return [line.split() for line in f]

    def build(self):
        done = subprocess.run(["bash", "./make_rom.sh"], cwd=self.rom_dir, env=self.env,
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
        check(name, status == 1 and text in out and not os.path.exists(self.path("m2m-rom.rom")), out)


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

    status, out = tree.build_stand_in(start="0x8000", variables="0x9000")
    check("a firmware for RAM builds and is not judged as a ROM",
          status == 0 and "Firmware for RAM" in out, out)

    # A fresh clone has no assembler. The firmware of the build above is still there.
    link = os.path.join(folder, "M2M", "QNICE")
    os.remove(link)
    old = os.path.exists(tree.path("m2m-rom.rom"))
    status, out = tree.build()
    check("a missing assembler is an error, and no old firmware is left",
          old and status == 1 and "make_qasm.sh" in out and not os.path.exists(tree.path("m2m-rom.rom")), out)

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
