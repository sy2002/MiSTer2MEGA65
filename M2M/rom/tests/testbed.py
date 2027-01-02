#!/usr/bin/env python3
"""Assembles a QNICE test program, runs it in the emulator and judges its output.

As a program:   python3 testbed.py menu_test
                runs menu_test.asm and compares the output with menu_test.exp

As a module:    run(name) returns the output of a test program as a list of
                lines, compare() and report() do the rest. See llist_test.py.

Everything happens in a temporary folder.

done by sy2002 in 2026 and licensed under GPL v3
"""

import difflib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import traceback

HERE = os.path.dirname(os.path.abspath(__file__))
QNICE = os.path.join(HERE, "..", "..", "QNICE")
TIMEOUT = 60            # a program that runs away never ends by itself


class TestbedError(Exception):
    pass


def assemble(name, folder, files={}):
    """Assemble <name>.asm of this folder into the given one, return the .out file.

    files holds generated sources that the test program includes: {name: text}.
    """
    source = os.path.join(HERE, name + ".asm")
    plain = os.path.join(folder, name + "-pre.asm")
    out = os.path.join(folder, name + ".out")
    for file_name, text in files.items():
        with open(os.path.join(folder, file_name), "w") as f:
            f.write(text)
    compiler = shutil.which("cc") or "gcc"
    done = subprocess.run([compiler, "-xc", "-E", "-I", folder, source], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if done.returncode != 0:
        raise TestbedError("the C preprocessor failed on %s.asm:\n%s" % (name, done.stderr.decode()))
    with open(plain, "wb") as f:
        f.writelines(line for line in done.stdout.splitlines(True) if not line.startswith(b"#"))
    done = subprocess.run([os.path.join(QNICE, "assembler", "qasm"), plain, out],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if done.returncode != 0 or not os.path.exists(out):
        raise TestbedError("%s.asm does not assemble:\n%s" % (name, done.stdout.decode("latin-1")))
    return out


def run(name, typed="", card=None, files={}):
    """Run <name>.asm from 0x8000 on until it returns to the Monitor.

    typed is what the program reads from the keyboard, card is the file name of
    an SD card image, files see assemble().
    """
    with tempfile.TemporaryDirectory() as folder:
        out = assemble(name, folder, files)
        command = [os.path.join(QNICE, "emulator", "qnice")]
        if card:
            command += ["-a", card]
        command += ["-b", "0x8000", os.path.join(QNICE, "monitor", "monitor.out"), out]
        try:
            done = subprocess.run(command, input=typed.encode("latin-1"), stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, cwd=folder, timeout=TIMEOUT)
        except subprocess.TimeoutExpired:
            raise TestbedError("%s.asm did not end within %d seconds" % (name, TIMEOUT))

    text = done.stdout.decode("latin-1").replace("\r", "")
    program, prompt, _ = text.partition("\nQMON> ")
    if done.returncode != 0 or not prompt:
        raise TestbedError("%s.asm did not return to the Monitor (status %d):\n%s"
                           % (name, done.returncode, text[-1000:]))
    return program.rstrip("\n").split("\n")


def routine(file_name, label):
    """Return the source of one routine of a file of the Shell, from its label
    to the next comment that starts at the beginning of a line."""
    with open(os.path.join(HERE, "..", file_name)) as f:
        source = f.read()
    found = re.findall(r"^%s\s.*(?:\n(?!;).*)*\n" % re.escape(label), source, re.M)
    if len(found) != 1:
        raise TestbedError("%s: the label %s is there %d times" % (file_name, label, len(found)))
    return found[0]


def sysdef():
    """The constants of sysdef.asm for a test in which the hardware registers are
    plain RAM: 0xFFE0 to 0xFFFF become 0x6FE0 to 0x6FFF."""
    with open(os.path.join(HERE, "..", "sysdef.asm")) as f:
        lines = re.findall(r"^\S+\s+\.EQU.*\n", f.read(), re.M)
    return "".join(re.sub(r"^(M2M\$(?!CSR_)\S+\s+\.EQU\s+)0xFF([EF]\w)", r"\g<1>0x6F\2", line) for line in lines)


def variables():
    """The variables of the Shell (shell_vars.asm). make_rom.sh generates a part
    of them from globals.vhd. Here there is room for one drive and one ROM."""
    folder = os.path.join(HERE, "..")
    with open(os.path.join(folder, "shell_vars.asm")) as f:
        source = f.read()
    source = re.sub(r'^#include "\.\./\.\./CORE/.*\n', "", source, flags=re.M)
    source = source.replace('#include "', '#include "%s/' % folder)
    return "".join("%s .EQU 1\n" % name for name in ("VDRIVES_MAX", "CRTROM_MAN_MAX", "CRTROM_AUT_MAX")) + source


def screen():
    """screen.asm with the video RAM of the menu in plain RAM: the characters
    at TB_CHARS and the colors at TB_COLORS. Use it together with sysdef()."""
    with open(os.path.join(HERE, "..", "screen.asm")) as f:
        code = f.read().replace("M2M$RAMROM_DATA", "TB_CHARS")
    store = r"^(\s+MOVE\s+)M2M\$SA_COL_STD, @R1\+\+.*\n"
    found = len(re.findall(store, code, re.M))
    if found != 2 or code.count("M2M$VRAM_ATTR") != 2:
        raise TestbedError("screen.asm writes colors at new places: adapt screen() in testbed.py")
    return re.sub(store, r"\1R1, R7\n                ADD     TB_COLORS, R7\n                SUB     TB_CHARS, R7\n"
                         r"\1M2M$SA_COL_STD, @R7\n                ADD     1, R1\n", code, flags=re.M)


def compare(what, expected, got):
    """Print one line, and the differences if there are any. Return True if equal.
    The values are lists of lines, or anything else that can be compared."""
    same = expected == got
    print("%-4s %s" % ("ok" if same else "FAIL", what))
    if not same:
        def lines(value):
            value = list(value) if isinstance(value, (list, tuple)) else [value]
            return value if all(isinstance(line, str) for line in value) else [repr(part) for part in value]
        for line in difflib.unified_diff(lines(expected), lines(got), "expected", "got", lineterm="", n=1):
            print("     | " + line)
    return same


def settings_path(config_vhd):
    """The path of the file with the settings on the SD card: CFG_FILE in the text of
    config.vhd. A core builds it from other constants, make_release.py reads them."""
    root = os.path.join(HERE, "..", "..", "..")
    if root not in sys.path:
        sys.path.append(root)
    sys.dont_write_bytecode = True              # leave nothing behind in the root
    from make_release import vhdl_string
    return vhdl_string(config_vhd, "CFG_FILE")


def report(test):
    """Call test(), which returns a list of the results of compare(), and end the program."""
    try:
        results = test()
        failed = results.count(False)
        reason = "%d of %d comparisons" % (failed, len(results)) if failed else None
        if not results:
            reason = "nothing was compared"
    except TestbedError as e:
        print(e)
        reason = str(e).split("\n")[0].rstrip(":")
    except Exception as e:                      # for example a screen that is not there
        traceback.print_exc(file=sys.stdout)
        reason = "%s: %s" % (type(e).__name__, str(e).split("\n")[0])
    print("RESULT: FAIL " + reason if reason else "RESULT: PASS")
    sys.exit(1 if reason else 0)


def main():
    if len(sys.argv) != 2 or not re.match(r"\w+$", sys.argv[1]):
        sys.exit("usage: testbed.py <name of a test program that has a file .exp>")
    name = sys.argv[1]
    with open(os.path.join(HERE, name + ".exp")) as f:
        expected = f.read().rstrip("\n").split("\n")
    report(lambda: [compare(name, expected, run(name))])


if __name__ == "__main__":
    main()
