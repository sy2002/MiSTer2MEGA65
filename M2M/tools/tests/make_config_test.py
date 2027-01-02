#!/usr/bin/env python3
"""Test of make_config.sh, which makes the config file for the settings of the menu.

The size has to be right for the core in CORE/ and for small copies of
config.vhd, from every folder. Without a file, or with wrong arguments, the
script ends with status 1, because make_release.py and other scripts rely on it.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.dont_write_bytecode = True

from check_menu import ROOT, Vhdl  # noqa: E402

SCRIPT = os.path.join("M2M", "tools", "make_config.sh")
CONFIG = os.path.join("CORE", "vhdl", "config.vhd")
SMALL = """
-- constant OPTM_SIZE : natural := 99;
constant OPTM_SIZE         : natural := 10;  -- 11 lines; or 12
  constant  OPTM_FLAGS : natural:=2;
constant RMB_FILES         : natural := 3;
constant RMB_PATH_SIZE     : natural := 256;
"""


# In this locale the sed of macOS stops at a letter in Latin-1
UTF8 = dict({name: value for name, value in os.environ.items() if name != "LC_ALL"}, LANG="en_US.UTF-8", LC_CTYPE="en_US.UTF-8")


def main():
    failed = []

    def check(what, wanted, got):
        print("%-4s %s" % ("ok" if wanted == got else "FAIL", what))
        if wanted != got:
            failed.append(what)
            print("     expected %r, got %r" % (wanted, got))

    with open(os.path.join(ROOT, CONFIG), encoding="latin-1") as f:
        core = Vhdl(("config.vhd", f.read()))
    size = core.get("OPTM_SIZE") + core.get("OPTM_FLAGS") + core.get("RMB_FILES") * core.get("RMB_PATH_SIZE")

    with tempfile.TemporaryDirectory() as folder:
        def run(*arguments, script=os.path.join(ROOT, SCRIPT), cwd=folder):
            """Status, and the size of the new file if all its bytes are 0xFF."""
            target = os.path.join(cwd, arguments[0]) if arguments else ""
            done = subprocess.run(["bash", script] + list(arguments), cwd=cwd, stdin=subprocess.DEVNULL, env=UTF8,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
            if not os.path.isfile(target):
                return done.returncode, None
            with open(target, "rb") as f:
                data = f.read()
            os.remove(target)
            return done.returncode, len(data) if data == b"\xff" * len(data) else data

        check("the file of the core in CORE/", (0, size), run("core.cfg", "auto"))
        check("a number", (0, 5), run("5 bytes.cfg", "5"))
        for arguments in ((), ("one.cfg",), ("three.cfg", "auto", "auto"), ("size.cfg", "0"), ("size.cfg", "-3"), ("size.cfg", "all")):
            check("wrong: " + (" ".join(arguments) or "no arguments"), (1, None), run(*arguments))
        check("wrong: a folder that does not exist", (1, None), run(os.path.join("no", "folder.cfg"), "auto"))

        copy = os.path.join(folder, "a core")
        for name in (SCRIPT, CONFIG):
            os.makedirs(os.path.dirname(os.path.join(copy, name)))
        shutil.copy(os.path.join(ROOT, SCRIPT), os.path.join(copy, SCRIPT))
        for what, text, wanted in (("lines, flags and remembered files", SMALL, (0, 780)),
                                   ("a letter in Latin-1", 'constant AUTHOR : string := "J\xf6rg";\n' + SMALL, (0, 780)),
                                   ("wrong: OPTM_FLAGS is missing", SMALL.replace("OPTM_FLAGS", "FLAGS"), (1, None)),
                                   ("wrong: OPTM_SIZE is no number", SMALL.replace("10;", "5 + 5;"), (1, None))):
            with open(os.path.join(copy, CONFIG), "w", encoding="latin-1") as f:
                f.write(text)
            check(what, wanted, run("small.cfg", "auto", script=os.path.join(copy, SCRIPT)))
            check(what + ", started in M2M/tools", wanted,
                  run("small.cfg", "auto", script="make_config.sh", cwd=os.path.join(copy, "M2M", "tools")))
    print("RESULT: FAIL " + failed[0] if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
