#!/usr/bin/env python3
"""
Full-system simulation of the Shell: builds the simulation and runs scenarios.

    sim.py list                          the scenarios and what each of them shows
    sim.py run SCENARIO [SCENARIO ...]   simulate the scenarios and check them
    sim.py check SCENARIO [...]          only check the runs that are there
    sim.py folder                        where the runs are

A SCENARIO is the name of a file in the folder scenarios/ without its .py, or
the path of such a file. README.md explains how to write one and how to look at
a run with results.py.

Everything goes into the folder $QSYS_WORK, by default a folder with the name
m2m-fullsystem-... in the temporary folder of the system. Each run builds the
firmware of the core anew, in a copy. Do not run a scenario twice at the same
time: both would use the same folder.

    --board R3     the board that the firmware sees; the default is R6
    --keep-going   simulate the next session although the one before has errors

A run changes nothing in the repository, and it fails if a file there is different
afterwards.

The simulation uses the files of the repository as they are, with these changes
in copies of them. All of them are in this file.

    register_file.vhd  The registers start with zero, as in the FPGA. In a
                       simulation they are undefined at the start, and the
                       firmware clears a register with XOR, which leaves an
                       undefined register undefined.
    config.vhd         The address on the bus is an index into OPTM_GROUPS all
                       the time, also when it is larger than the menu. The
                       hardware does not care, a simulator stops. So the index
                       gets a limit.
    block_rom.vhd      A line in the syntax of VHDL-87 is rewritten.
    sdcard.vhd         The body is replaced by the model of controller and card
                       in tb/sdcard_model_arch.vhd.

Time compression: a simulated second takes many minutes, and the firmware likes
to wait. So its clocks run 128 times faster than its work. A scenario can choose
another number with SPEEDUP.

    cycle_counter.vhd  counts 128 per clock cycle. The firmware measures the two
                       seconds before the first access to the SD card with it,
                       and how long a message stays on the screen.
    config.vhd,        VD_ANTI_THRASHING_DELAY and the default for it are
    vdrives.vhd        divided by 128: a virtual drive saves its data 15 ms
                       after the last write instead of 2 s.
    m2m-rom.rom        the loops of WAIT333MS and WAIT1SEC are shorter. The limit
                       of the guard of the SD card (SDG_LIMIT in sdguard.asm) is
                       longer: it is the time in which the firmware has to fill
                       a sector, and the firmware does not run faster.
    qnice_globals.vhd  the serial line runs at 1,562,500 Baud, not at 115,200

done by sy2002 in 2026 and licensed under GPL v3
"""

import argparse
import glob
import importlib.util
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
# Two clones on one computer get a folder each
WORK = os.path.abspath(os.environ.get("QSYS_WORK") or os.path.join(
    tempfile.gettempdir(), "m2m-fullsystem-%08x" % zlib.crc32(ROOT.encode())))
NVC = os.environ.get("NVC") or shutil.which("nvc") or "nvc"
SPEEDUP = 128
MARKER = "m2m-fullsystem"                       # a file with this name marks a folder that a run may delete
MAX_OUTPUT = 20 * 1024 * 1024                   # messages of the simulator per session

# The design in the order of analysis. If globals.vhd or config.vhd of your core uses another package, add its file.
XPM = "M2M/vhdl/tests/xpm_cdc_array_single_stub.vhd"
VHDL = """M2M/vhdl/QNICE/qnice_globals.vhd M2M/QNICE/vhdl/tools.vhd M2M/QNICE/vhdl/cpu_constants.vhd
    M2M/QNICE/vhdl/alu_shifter.vhd M2M/QNICE/vhdl/alu.vhd M2M/QNICE/vhdl/register_file.vhd
    M2M/QNICE/vhdl/qnice_cpu.vhd M2M/QNICE/vhdl/block_rom.vhd M2M/QNICE/vhdl/block_ram.vhd
    M2M/QNICE/vhdl/fifo.vhd M2M/QNICE/vhdl/basic_uart.vhd M2M/QNICE/vhdl/bus_uart.vhd
    M2M/QNICE/vhdl/EAE.vhd M2M/QNICE/vhdl/sdcard.vhd M2M/QNICE/vhdl/cycle_counter.vhd
    M2M/vhdl/QNICE/qnice_mmio.vhd M2M/vhdl/QNICE/sdmux.vhd M2M/vhdl/QNICE/qnice.vhd
    M2M/vhdl/controllers/HDMI/types_pkg.vhd M2M/vhdl/av_pipeline/video_modes_pkg.vhd
    CORE/vhdl/globals.vhd CORE/vhdl/config.vhd M2M/vhdl/tdp_ram.vhd M2M/vhdl/2port2clk_ram.vhd
    M2M/vhdl/2port2clk_ram_byteenable.vhd M2M/vhdl/qnice2hyperram.vhd
    M2M/vhdl/controllers/M65/mouse_input.vhdl M2M/vhdl/qnice_wrapper.vhd M2M/vhdl/vdrives.vhd""".split()


# What the checks and the cards read of the design. Each session keeps a copy, so that a check fits to the run that it
# judges, also when PATCHES has changed these files or when the repository has changed since then.
SOURCES = ("CORE/vhdl", "M2M/tools", "M2M/vhdl/QNICE")
sources_of_run = ROOT


class SimError(Exception):
    pass


def source(name):
    """The path of a file of the design, as the run used it that is built or judged now."""
    path = os.path.join(sources_of_run, name)
    if not os.path.exists(path):
        raise SimError("%s is missing: run the scenario again" % path)
    return path


# ---- changes in the copies -------------------------------------------------

def changes(speedup):
    """File name: list of (regular expression, replacement, how often it has to match).
    None: at least once."""
    return {
        "register_file.vhd": [
            (r"(signal LowerRegisterWindow\s*: rega);", r"\1 := (others => (others => '0'));", 1),
            (r"(signal UpperRegisters\s*: upper_register_array);", r"\1 := (others => (others => '0'));", 1)],
        "block_rom.vhd": [
            (r"file\s+rom_file\s*:\s*text\s+is\s+in\s+rom_file_name;",
             "file rom_file : text open read_mode is rom_file_name;", None)],
        "config.vhd": [
            (r"OPTM_GROUPS\(index\)", "OPTM_GROUPS(minimum(index, OPTM_SIZE - 1))", None),
            (r"(constant VD_ANTI_THRASHING_DELAY\s*:\s*natural\s*:=\s*)(\d+);",
             lambda m: "%s%d;" % (m.group(1), max(1, int(m.group(2)) // speedup)), 1)],
        "vdrives.vhd": [
            (r"to_unsigned\(2000, 16\)", "to_unsigned(%d, 16)" % (2000 // speedup), 1),
            (r"to_unsigned\(2 \* QNICE_CLK_SPEED, 32\)", "to_unsigned(2 * QNICE_CLK_SPEED / %d, 32)" % speedup, 1)],
        "cycle_counter.vhd": [(r"counter <= counter \+ 1;", "counter <= counter + %d;" % speedup, 1)],
        "qnice_globals.vhd": [(r"(constant UART_DIVISOR\s*:\s*natural\s*:=\s*)27;", r"\g<1>2;", 1)],
    }


def sdcard_with_model(text):
    """The entity of the SD card controller, with the model as its body."""
    entity = re.search(r"^library.*?^end\s+(entity\s+)?sdcard\s*;", text, re.S | re.M | re.I)
    if not entity:
        raise SimError("sdcard.vhd does not contain the entity sdcard")
    with open(os.path.join(HERE, "tb", "sdcard_model_arch.vhd")) as f:
        return (entity.group(0) + "\n\nlibrary ieee;\nuse ieee.std_logic_1164.all;\nuse ieee.numeric_std.all;\n"
                "library std;\nuse std.textio.all;\n\n" + f.read())


def substitute(text, table, name):
    for old, new, times in table:
        text, found = re.subn(old, new, text)
        if found != times and (times is not None or found == 0):
            raise SimError("%s: %d matches instead of %s for %s" % (name, found, times or "some", old))
    return text


def sources(tree, speedup):
    """Write the changed copies. Returns the list of files to analyze."""
    table = changes(speedup)
    files, used = [], set()
    for path in VHDL:
        path, name = os.path.join(tree, path), os.path.basename(path)
        if name in table or name == "sdcard.vhd":
            with open(path, encoding="latin-1") as f:
                text = substitute(f.read(), table.get(name, []), name)
            if name == "sdcard.vhd":
                text = sdcard_with_model(text)
            used.add(name)
            path = os.path.join(tree, "changed", name)
            with open(path, "w", encoding="latin-1") as f:
                f.write(text)
        files.append(path)
    if set(table) - used:
        raise SimError("the simulation does not contain " + ", ".join(set(table) - used))
    return files + [os.path.join(HERE, "tb", "qsys_tb.vhd")]


def fingerprint():
    """The files that the simulation copies or links, with a checksum: {name: number}."""
    found = {}
    for part in ("CORE/m2m-rom", "CORE/vhdl", "M2M"):
        for folder, folders, files in os.walk(os.path.join(ROOT, part)):
            folders[:] = [name for name in folders if name not in ("tests", "__pycache__")]
            for name in files:
                path = os.path.join(folder, name)
                if os.path.isfile(path) and not name.endswith((".out", ".lis", ".def")):
                    with open(path, "rb") as f:
                        found[os.path.relpath(path, ROOT)] = zlib.crc32(f.read())
    return found


# ---- firmware --------------------------------------------------------------

def make_tree(tree, patches):
    """Copy what the simulation needs, change it as the scenario wants, and build the
    firmware. So the simulation never uses an old firmware, and the files of the
    repository stay as they are."""
    ignore = shutil.ignore_patterns("*.out", "*.lis", "*.def", "__pycache__", "tests")
    # Everything that PATCHES may change is a copy, and links lead to the rest of M2M. The Shell includes files that
    # make_rom.sh generates in CORE/m2m-rom, so M2M/rom has to be a copy, too.
    copies = {"CORE": ("m2m-rom", "vhdl"), "M2M": ("rom", "tools", "vhdl"), "M2M/QNICE": ("vhdl",)}
    for folder, parts in copies.items():
        os.mkdir(os.path.join(tree, folder))
        for part in os.listdir(os.path.join(ROOT, folder)):
            original, copy = os.path.join(ROOT, folder, part), os.path.join(tree, folder, part)
            if part in parts:
                shutil.copytree(original, copy, ignore=ignore)
            elif folder != "CORE" and folder + "/" + part not in copies:
                os.symlink(original, copy)
    os.mkdir(os.path.join(tree, "changed"))
    # The simulator runs in run/a/b: from there the names of the two ROM files in the design lead to CORE/m2m-rom
    os.makedirs(os.path.join(tree, "run", "a", "b"))
    os.symlink(os.path.join("..", "CORE"), os.path.join(tree, "run", "CORE"))

    for name, table in patches.items():
        inside = os.path.realpath(tree) + os.sep
        if not os.path.realpath(os.path.join(tree, name)).startswith(inside):
            raise SimError("PATCHES cannot change %s: the simulation has no copy of this file, only a link" % name)
        with open(os.path.join(tree, name), encoding="latin-1") as f:
            text = substitute(f.read(), [(old, new, 1) for old, new in table], name)
        with open(os.path.join(tree, name), "w", encoding="latin-1") as f:
            f.write(text)

    # The assembler of QNICE copies its result to the clipboard, which this must not touch
    clipboard = os.path.join(tree, "bin")
    os.mkdir(clipboard)
    for tool in ("pbcopy", "xclip"):
        with open(os.path.join(clipboard, tool), "w") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(os.path.join(clipboard, tool), 0o755)
    done = subprocess.run(["bash", "./make_rom.sh"], cwd=os.path.join(tree, "CORE", "m2m-rom"),
                          env=dict(os.environ, PATH=clipboard + os.pathsep + os.environ["PATH"]),
                          stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if done.returncode:
        raise SimError("make_rom.sh failed:\n" + done.stdout.decode("latin-1")[-3000:])


def read_listing(path):
    """The labels and constants of a listing of the assembler: {name: value}."""
    with open(path, encoding="latin-1") as f:
        text = f.read()
    return {name: int(value, 16) for name, value in
            re.findall(r"(?<!\S)([A-Za-z_$][\w$.]*)\s*: 0x([0-9A-Fa-f]{4})", text[text.index("EQU-list:"):])}


def change_waits(rom, listing, speedup):
    """Divide the inner counters of WAIT333MS and WAIT1SEC, and multiply the limit of
    the guard of the SD card. rom is the list of the lines of the ROM file."""
    for label in ("_W333MS_L1", "_W1S_L1"):
        where = listing[label] + 1              # MOVE 0xFFFF, R1: the second word is the number
        if rom[where] != "1" * 16:
            raise SimError("%s in tools.asm does not start with MOVE 0xFFFF" % label)
        rom[where] = format(0xFFFF // speedup, "016b")
    where = listing["_SDGF_LIMIT"] + 1          # CMP SDG_LIMIT, R1
    if rom[where] != format(listing["SDG_LIMIT"], "016b"):
        raise SimError("_SDGF_LIMIT in sdguard.asm does not start with CMP SDG_LIMIT")
    rom[where] = format(min(0xFFFF, listing["SDG_LIMIT"] * speedup), "016b")


# ---- scripts ---------------------------------------------------------------

# The commands of tb/qsys_tb.vhd and what follows them. A typing error should not cost the minutes of a run.
NUMBER, KEYS = r"\d{1,7}", r"\S+"
COMMANDS = {"reset": "", "reset_core": "", "press": KEYS + r"( [1-9]\d{0,2})?", "goto": ".+", "ready": NUMBER,
            "screen": r"[\w-]+", "keys": KEYS, "patience": NUMBER, "wait_ms": NUMBER, "wait_osm": "[01] " + NUMBER,
            "wait_uart": NUMBER + " .+", "send": ".+", "sd": "(int|ext) [01]",
            "drive_read": " ".join([NUMBER] * 3), "drive_write": " ".join([NUMBER] * 4), "wait_saved": NUMBER,
            "mark": ".+", "end": ""}
MAX_BLOCKS = 32                                 # of one request of a drive: the size of the buffer in vdrives.vhd


def translate(script, listing):
    """The script with key names instead of masks: "press UP" is "press 0001", and
    "press DOWN 3" three of them. "goto TEXT" is "goto DOWN TEXT", "goto UP TEXT" the
    other direction. {LABEL} stands for the address of a label of the firmware."""
    masks = {name[len("M2M$KEY_"):]: value for name, value in listing.items() if name.startswith("M2M$KEY_")}

    def mask(names, line):
        value = 0
        for name in names.split("+"):
            if name == "NONE":
                continue
            if name not in masks:
                raise SimError("unknown key %s in the line: %s\nkeys: %s" % (name, line, " ".join(sorted(masks))))
            value |= masks[name]
        return "%04X" % value

    def address(match):
        if match.group(1) not in listing:
            raise SimError("the firmware has no label " + match.group(1))
        return "%04X" % listing[match.group(1)]

    out, screens = [], {"end"}                  # the testbench itself takes a last screen with the name "end"
    for line in re.sub(r"\{([\w$]+)\}", address, script).strip("\n").split("\n"):
        words = line.split()
        if not words or words[0].startswith("#"):
            continue
        if words[0] not in COMMANDS or not re.fullmatch(COMMANDS[words[0]], " ".join(words[1:])):
            raise SimError("wrong command in the script: " + line)
        if words[0] == "screen":
            if words[1] in screens:
                raise SimError("the script needs another name for this screen, it has one of this name: " + line)
            screens.add(words[1])
        if words[0].startswith("drive_") and not 1 <= int(words[3]) <= MAX_BLOCKS:
            raise SimError("a drive moves 1 to %d blocks at once: %s" % (MAX_BLOCKS, line))
        if words[0] == "press":
            times = int(words[2]) if len(words) > 2 else 1
            out += ["press " + mask(words[1], line)] * times
        elif words[0] == "keys":
            out.append("keys " + mask(words[1], line))
        elif words[0] == "goto":
            text = line.split(None, 1)[1]
            key = "DOWN"
            if words[1] in ("UP", "DOWN") and len(words) > 2:
                key, text = text.split(None, 1)
            out.append("goto %s %s" % (mask(key, line), text))
        else:
            out.append(line.strip())
    return "\n".join(out) + "\n"


# ---- simulation ------------------------------------------------------------

def first_message(log):
    """The first message of the simulator after the start of the design, or "". While a
    design starts there are always some about undefined values."""
    with open(log, errors="replace") as f:
        lines = f.read(100000).split("\n")
    for number, line in enumerate(lines):
        when = re.search(r"(\d+)(ps|ns|us|ms)\+\d+:", line)
        if when and (when.group(2) in ("us", "ms") or int(when.group(1)) > 100) and "FINISH called" not in line:
            return "\n".join(lines[number:number + 5])
    return ""


def simulate(folder, tree, script, cards, speedup, options):
    """One session: from power-on to the end of the script. cards holds the blocks of
    the two SD cards, {number: 512 bytes} or None for each of them."""
    os.makedirs(folder)
    for part in SOURCES:
        shutil.copytree(os.path.join(tree, part), os.path.join(folder, "source", part))
    cwd = os.path.join(tree, "run", "a", "b")
    rom_folder = os.path.join(tree, "CORE", "m2m-rom")
    shutil.copy(os.path.join(rom_folder, "m2m-rom.lis"), folder)
    listing = read_listing(os.path.join(folder, "m2m-rom.lis"))
    with open(os.path.join(cwd, "stim.txt"), "w") as f:
        f.write(translate(script, listing))
    for card, name in zip(cards, ("sdcard.blk", "sdcard_back.blk")):
        if card is not None:
            write_blocks(os.path.join(cwd, name), card)

    library = os.path.join(tree, "lib")
    shutil.rmtree(library, ignore_errors=True)
    os.mkdir(library)
    nvc = [NVC, "--std=2008", "-M", "256m", "-H", "2g", "--ieee-warnings=off-at-0", "-L", library]
    generics = ["-gG_BOARD=MEGA65_" + options.board, "-gG_BIT_TIME=%d" % (16 * 2),
                "-gG_BSTACK_LO=%d" % (listing["VAR$STACK_START"] - 2 - listing["B_STACK_SIZE"]),
                "-gG_BROWSER=%d" % listing["SELECT_FILE"]]
    log = os.path.join(folder, "simulator.log")
    start = time.time()
    for command in ([*nvc, "--work=xpm:" + os.path.join(library, "xpm"), "-a", os.path.join(ROOT, XPM)],
                    [*nvc, "--work=work:" + os.path.join(library, "work"), "-a", "--relaxed",
                     *sources(tree, speedup), "-e", *generics, "qsys_tb", "-r", "qsys_tb"]):
        with open(log, "a") as f:
            try:
                process = subprocess.Popen(command, cwd=cwd, stdout=f, stderr=subprocess.STDOUT)
            except OSError as e:
                raise SimError("cannot start nvc: %s" % e)
            while process.poll() is None:
                time.sleep(0.2)
                if os.path.getsize(log) > MAX_OUTPUT:
                    process.kill()
                    process.wait()
                    raise SimError("stopped, because the simulator printed too many messages, most of the time because "
                                   "the CPU has read an undefined value. The first one of %s:\n%s"
                                   % (log, first_message(log)))
        if process.returncode:
            with open(log, errors="replace") as f:
                raise SimError("nvc failed, see %s:\n%s" % (log, f.read()[-3000:]))
    seconds = time.time() - start

    for name in os.listdir(cwd):
        shutil.move(os.path.join(cwd, name), os.path.join(folder, name))
    with open(os.path.join(folder, "events.log")) as f:
        simulated = float(f.read().strip().split("\n")[-1].split()[0]) / 1000
    print("   %.0f ms simulated in %.0f s" % (simulated, seconds), flush=True)


def write_blocks(path, blocks):
    with open(path, "w") as f:
        for number in sorted(blocks):
            f.write("%d %s\n" % (number, blocks[number].hex().upper()))


def load_scenario(name):
    path = name if name.endswith(".py") else os.path.join(HERE, "scenarios", name + ".py")
    if not os.path.exists(path):
        raise SimError("no scenario %s; sim.py list shows all of them" % name)
    spec = importlib.util.spec_from_file_location("scenario", path)
    module = importlib.util.module_from_spec(spec)
    sys.path.insert(0, HERE)
    spec.loader.exec_module(module)
    module.name = os.path.splitext(os.path.basename(path))[0]
    module.about = " ".join(module.__doc__.strip().split("\n\n")[0].split())
    return module


def run_folder(scenario):
    return os.path.join(WORK, scenario.name)


def new_folder(folder):
    """An empty folder for a run. The one of the run before is deleted, and nothing else."""
    if os.path.exists(folder):
        if not os.path.exists(os.path.join(folder, MARKER)):
            raise SimError("%s is in the way: it is not the result of a run (no file %s in it), so it is not deleted. "
                           "Delete it yourself or choose another folder with QSYS_WORK" % (folder, MARKER))
        shutil.rmtree(folder)
    os.makedirs(folder)
    with open(os.path.join(folder, MARKER), "w") as f:
        f.write("The next run of this scenario deletes this folder.\n")


def run(scenario, options):
    """Simulate the sessions of a scenario. Each one starts with the SD cards that the
    session before has left."""
    import results
    global sources_of_run
    patches = getattr(scenario, "PATCHES", {})
    if isinstance(patches, dict):
        patches = [patches] * len(scenario.SESSIONS)
    if len(patches) != len(scenario.SESSIONS):
        raise SimError("PATCHES has %d entries for %d sessions" % (len(patches), len(scenario.SESSIONS)))
    speedup = getattr(scenario, "SPEEDUP", SPEEDUP)
    folder = run_folder(scenario)
    new_folder(folder)
    tree = os.path.join(folder, "design")
    rom = os.path.join(tree, "CORE", "m2m-rom", "m2m-rom.rom")
    cards = None
    for number, script in enumerate(scenario.SESSIONS, 1):
        if number == 1 or patches[number - 1] != patches[number - 2]:
            shutil.rmtree(tree, ignore_errors=True)
            os.mkdir(tree)
            make_tree(tree, patches[number - 1])
            listing = read_listing(rom[:-3] + "lis")
            for text in scenario.SESSIONS:
                translate(text, listing)            # before the first simulation, because of the typing errors
            with open(rom) as f:
                lines = f.read().split("\n")
            change_waits(lines, listing, speedup)
            with open(rom, "w") as f:
                f.write("\n".join(lines))
        if cards is None:
            sources_of_run = tree
            cards = [getattr(scenario, name)().build() if hasattr(scenario, name) else None for name in ("card", "back_card")]
        session = os.path.join(folder, "session%d" % number)
        simulate(session, tree, script, cards, speedup, options)
        done = results.Session(session)
        cards = [None if blocks is None else done.blocks_after(back) for back, blocks in enumerate(cards)]
        if number < len(scenario.SESSIONS) and not options.keep_going and done.problems():
            print("   the next session is left out, because this one has errors")
            break
    shutil.rmtree(tree)


def main():
    parser = argparse.ArgumentParser(usage="see the head of this file")
    parser.add_argument("command", choices=["list", "run", "check", "folder"])
    parser.add_argument("scenario", nargs="*")
    parser.add_argument("--board", default="R6")
    parser.add_argument("--keep-going", action="store_true")
    options = parser.parse_intermixed_args()       # options may stand between the words
    if options.command == "folder":
        print(WORK)
        return 0
    if options.command == "list":
        for path in sorted(glob.glob(os.path.join(HERE, "scenarios", "*.py"))):
            scenario = load_scenario(path)
            print("%-14s %s" % (scenario.name, scenario.about))
        return 0

    if not options.scenario:
        parser.error("which scenario? sim.py list shows all of them")

    import results
    failed = []
    for name in options.scenario:
        try:
            scenario = load_scenario(name)
            print("%s: %s" % (scenario.name, scenario.about), flush=True)
            if options.command == "run":
                before = fingerprint()
                try:
                    run(scenario, options)
                finally:
                    after = fingerprint()
                    changed = sorted(path for path in set(before) | set(after) if before.get(path) != after.get(path))
                    if changed:
                        raise SimError("files of the repository have changed during the run, and a run must not do this. "
                                       "If you have changed them yourself, judge the run with sim.py check: "
                                       + ", ".join(changed))
            if not results.check(scenario, run_folder(scenario)):
                failed.append(name)
        except SimError as e:
            print("   " + str(e))
            failed.append(name)
        sys.stdout.flush()
    print("RESULT: FAIL " + ", ".join(failed) if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    # results.py and cards.py import this file as the module "sim": there must not be two of it
    sys.path.insert(0, HERE)
    import sim
    sys.exit(sim.main())
