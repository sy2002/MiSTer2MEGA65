#!/usr/bin/env python3
"""
Reads the runs of sim.py: as a module for the checks of the scenarios, and as a
program for people.

    results.py screens RUN [NAME]   the screens of a run as text
    results.py serial RUN           what the firmware printed on the serial line
    results.py menu RUN             every change of the menu bits, with the menu lines
    results.py drives RUN           what the core saw of its virtual drives
    results.py card RUN             the blocks that the firmware wrote to the SD card
    results.py stack RUN            stack and register banks: the limits, and the call
                                    chains of the deepest points
    results.py events RUN           what the script did and how long it took

RUN is the name of a scenario or the folder of a session. A scenario with more
than one session: NAME:2 is the second session, without a number it is the first.

done by sy2002 in 2026 and licensed under GPL v3
"""

import bisect
import os
import re
import sys

import sim

INVERSE = 0x8000            # attribute of the highlighted line (M2M$SA_INVERSE)
MARKS = {7: "*", 61: "="}   # selected items: M2M$OPT_SEL_MULTI and M2M$OPT_SEL_SINGLE
SIGNS = {0: " ", 16: ">", 17: "<", 196: "-", 254: "#"}      # space, folders, lines, progress bar; see sysdef.asm
START_MESSAGE = "MiSTer2MEGA65 Firmware and Shell"          # LOG_M2M in strings.asm
FATAL_MESSAGE = r"FATAL ERROR:(.*?)(?:Core stopped|QMON>|\Z)"        # ERR_FATAL and ERR_FATAL_STOP there


def read(folder, name):
    path = os.path.join(folder, name)
    if not os.path.exists(path):
        raise sim.SimError("%s is missing: run the scenario again" % path)
    with open(path, encoding="latin-1") as f:
        return f.read()


class Screen:
    """The window that the firmware shows at the time of the command "screen".

    shown    the window is switched on (True or False)
    rows     its lines without the frame, as text. "*" marks the selected item of
             a group and "=" a switch that is on; signs without an ASCII code are "~"
    text     all rows in one string
    cursor   the highlighted row without blanks at its ends, or ""
    """

    def __init__(self, folder, name):
        head, *lines = read(folder, "screen_%s.txt" % name).strip("\n").split("\n")
        self.name = name
        registers = dict(word.split("=") for word in head.split())
        self.shown = registers["osm"] == "1"
        words = [[int(word, 16) for word in line.split()] for line in lines]
        x, y = int(registers["xy"][:2], 16), int(registers["xy"][2:], 16)
        dx, dy = int(registers["dxdy"][:2], 16), int(registers["dxdy"][2:], 16)
        window = [row[x + 1:x + dx - 1] for row in words[y + 1:y + dy - 1]]
        self.rows = ["".join(map(self.character, row)).rstrip() for row in window]
        self.text = "\n".join(self.rows)
        self.cursor = next((self.rows[i].strip() for i, row in enumerate(window) if len(row) > 1 and row[1] & INVERSE), "")

    @staticmethod
    def character(word):
        code = word & 0xFF
        return MARKS.get(code) or SIGNS.get(code) or (chr(code) if 32 <= code < 127 else "~")

    def __contains__(self, text):
        """'"some text" in screen': it is on the screen and the window is shown."""
        return self.shown and text in self.text

    def selected(self):
        """The texts of the rows with a selection mark."""
        return [row[1:].strip() for row in self.rows if row[:1] in MARKS.values()]


class Session:
    """One session of a run: from power-on to the end of its script."""

    def __init__(self, folder):
        self.folder = folder
        self.events = [(float(line.split()[0]), line.split(None, 1)[1]) for line in
                       read(folder, "events.log").strip().split("\n")]
        bytes_ = [line.split() for line in read(folder, "uart.log").strip().split("\n") if line]
        self.serial_bytes = [(float(when), int(code, 16)) for when, code in bytes_]
        self.serial = "".join(chr(code) for _, code in self.serial_bytes).replace("\r", "")
        self.registers = []                 # (time, name, value) of control_m, control_d and csr
        for line in read(folder, "regs.log").strip().split("\n"):
            when, rest = line.split(None, 1)
            name, value = rest.split("=", 1) if rest.startswith("control") else ("csr", rest[4:])
            self.registers.append((float(when), name, value))

    def problems(self):
        """Commands of the script that did not see what they waited for."""
        found = [text for _, text in self.events if re.match(r"TIMEOUT|ERROR", text)]
        if self.events[-1][1] != "end of script":
            found.append("the script did not come to its end")
        return found

    def fatal(self):
        """The text of the first fatal error that the Shell printed on the serial line, or ""."""
        found = re.search(FATAL_MESSAGE, self.serial, re.S)
        return " ".join(found.group(1).split()) if found else ""

    def screen(self, name):
        return Screen(self.folder, name)

    def when(self, screen):
        """The time at which a screen was taken, in microseconds."""
        for when, text in self.events:
            if text == "screen " + screen:
                return when
        raise sim.SimError("the script has no screen " + screen)

    def times(self, log, text):
        """The times of the lines of a log that contain a text, in microseconds: for
        example times("drives.log", "drive 0 unsaved"), times("sd.log", "write")."""
        return [float(line.split()[0]) for line in read(self.folder, log).split("\n") if text in line]

    def register(self, name, screen):
        """The value of control_m, control_d or csr when a screen was taken."""
        value = None
        for when, which, new in self.registers:
            if when > self.when(screen):
                break
            if which == name:
                value = new
        return value

    def csr(self, screen):
        """The control and status register, for example {"reset": 0, "keyboard": 1, ...}."""
        return {name: int(value, 16) for name, value in
                (word.split("=") for word in self.register("csr", screen).split())}

    def menu_bits(self, screen):
        """The menu lines (numbers from 0) whose bit of control_m is set."""
        value = int(self.register("control_m", screen), 16)
        return {bit for bit in range(512) if value >> bit & 1}

    def drives(self):
        """What the core saw of its virtual drives, in order: (drive, event, values).
        Events: mounted, unmounted, wrote, read, unsaved, all (data saved)."""
        events = []
        for line in read(self.folder, "drives.log").strip().split("\n"):
            match = re.match(r"\S+ drive (\d+) (\w+)(.*)", line)
            if match:
                values = dict(re.findall(r"(\w+)=(\w+)", match.group(3)))
                values = {name: bytes.fromhex(value) if name == "data" else int(value) for name, value in values.items()}
                events.append((int(match.group(1)), match.group(2), values))
        return events

    # A scenario with a function back_card() has two cards. back=True means the one in the slot at the back.

    def blocks_of(self, name):
        lines = [line.split() for line in read(self.folder, name).strip().split("\n") if line]
        return [(int(number), bytes.fromhex(data)) for number, data in lines]

    def writes(self, back=False):
        """The blocks that the firmware wrote to the SD card, in order."""
        return self.blocks_of("sdwrites_back.log" if back else "sdwrites.log")

    def blocks_before(self, back=False):
        return dict(self.blocks_of("sdcard_back.blk" if back else "sdcard.blk"))

    def blocks_after(self, back=False):
        """The SD card at the end of the session: {number: 512 bytes}."""
        blocks = self.blocks_before(back)
        blocks.update(self.writes(back))
        return blocks

    # ---- limits ------------------------------------------------------------

    def depth(self):
        """How deep the stacks and the register banks were used, and what there is:
        {what: (used, limit)}. The numbers are words and banks."""
        values = sim.read_listing(os.path.join(self.folder, "m2m-rom.lis"))
        lines = [dict(re.findall(r"(\w+)=(\w+)", line)) for line in read(self.folder, "spy.log").strip().split("\n")]
        lowest = {name: min(int(line[name], 16) for line in lines) for name in ("sp_min", "bsp_min")}
        # The stack of the file browser is below VAR$STACK_START, and the main stack is below that one. It grows
        # down to the end of the heap.
        browser = values["VAR$STACK_START"] - 2 - values["B_STACK_SIZE"]
        heap = values["HEAP"] + values["MENU_HEAP_SIZE"] + values["HEAP_SIZE"]
        banks = int(re.search(r"constant SHADOW_REGFILE_SIZE\s*:\s*natural\s*:=\s*(\d+)",
                              read(self.folder, "source/M2M/vhdl/QNICE/qnice_globals.vhd")).group(1))
        result = {"register banks": (max(int(line["bank_max"]) for line in lines) + 1, banks),
                  "main stack": (max(0, browser - lowest["sp_min"]), browser - heap)}
        if lowest["bsp_min"] < 0xFFFF:
            result["stack of the file browser"] = (values["VAR$STACK_START"] - 2 - lowest["bsp_min"], values["B_STACK_SIZE"])
        elif int(lines[-1]["browser_calls"]):
            raise sim.SimError("the file browser has run, and the testbench did not see it change to its own stack, so "
                               "nothing has checked this stack: see the process spy in qsys_tb.vhd")
        return result


class Run:
    """All sessions of a scenario, and the result of its check."""

    def __init__(self, folder, known=None):
        # Expectations that fail because of a known defect: {what: regular expression for the detail}
        self.known = known or {}
        self.sessions = []
        while os.path.isdir(os.path.join(folder, "session%d" % (len(self.sessions) + 1))):
            self.sessions.append(Session(os.path.join(folder, "session%d" % (len(self.sessions) + 1))))
        if not self.sessions:
            raise sim.SimError("there is no run in %s" % folder)
        self.failures = []
        self.unknown = 0                # failures that are no known defect

    def __getattr__(self, name):
        """A scenario with one session does not need to name it: run.screen("menu")."""
        if name.startswith("__") or name == "sessions":
            raise AttributeError(name)
        return getattr(self.sessions[0], name)

    def expect(self, good, what, detail=""):
        """Note whether something is as it should be. what says what should be, detail
        what is there."""
        known = not good and what in self.known and re.search(self.known[what], detail)
        print("   %-5s %s%s" % ("ok" if good else "known" if known else "FAIL", what, " (%s)" % detail if detail else ""))
        if not good and what in self.known and not known:
            print("         this is not the known defect, which looks like this: " + self.known[what])
        if not good:
            self.failures.append(what)
            self.unknown += not known
        return good


def check(scenario, folder):
    """Judge a run: what holds for every run, then the check of the scenario."""
    defect, fails = getattr(scenario, "KNOWN_DEFECT", None), getattr(scenario, "FAILS", {})
    for what, pattern in fails.items():
        if re.search(pattern, ""):
            raise sim.SimError("FAILS has to tell what the defect looks like, and this fits to everything: " + what)
    run = Run(folder, fails)
    sim.sources_of_run = os.path.join(run.sessions[0].folder, "source")
    ran, wanted = len(run.sessions), len(scenario.SESSIONS)
    run.expect(ran == wanted, "every session ran", "%d of %d" % (ran, wanted) if wanted > 1 else "")
    for number, (session, script) in enumerate(zip(run.sessions, scenario.SESSIONS), 1):
        where = "session %d: " % number if wanted > 1 else ""
        problems = session.problems()
        if problems and session.fatal():
            problems.append("fatal error of the Shell: " + session.fatal())
        run.expect(not problems, where + "the script saw all it waited for", "; ".join(problems))
        message = sim.first_message(os.path.join(session.folder, "simulator.log"))
        run.expect(not message, where + "the simulator had nothing to complain about", message)
        resets = sum(line.split()[:1] == ["reset"] for line in script.split("\n"))
        starts = session.serial.count(START_MESSAGE)
        run.expect(starts == resets, where + "the Shell never started by itself",
                   "%d starts, %d of them by the script" % (starts, resets) if starts != resets else "")
        try:
            for what, (used, limit) in session.depth().items():
                run.expect(used <= limit, where + "within the limit: " + what, "%d of %d" % (used, limit))
        except sim.SimError as e:
            run.expect(False, where + "every stack was checked", str(e))
    if ran == wanted:
        try:
            scenario.check(run)
        except (LookupError, ValueError, sim.SimError) as e:
            # for example the first block that the core has read, when it has not read any
            run.expect(False, "the check finds everything that it looks at", "%s: %s" % (type(e).__name__, e))

    # A defect that the scenario shows. When it is gone, the scenario has to lose this mark.
    if defect:
        print("   known defect: " + " ".join(defect.split()))
    gone = [what for what in fails if what not in run.failures]
    for what in gone:
        print("   FAIL  this works now, remove it from FAILS: " + what)
    return not gone and not run.unknown


# ---- the menu of the core --------------------------------------------------

def menu_lines():
    """The texts of OPTM_ITEMS in config.vhd."""
    with open(sim.source("CORE/vhdl/config.vhd"), encoding="latin-1") as f:
        text = f.read()
    # Without the comments. A string can contain "--", and a comment can contain anything.
    text = re.sub(r"""("[^"\n]*"|'.')|--[^\n]*""", lambda match: match.group(1) or "", text)
    text = re.search(r'constant\s+OPTM_ITEMS\s*:\s*string\s*:=((?:"[^"]*"|[^";])*);', text, re.I).group(1)
    return "".join(re.findall(r'"([^"]*)"', text)).split("\\n")[:-1]


def menu_line(text):
    """The number of the menu line with this text, counted from 0. This is also its
    bit in control_m and its byte in the file with the settings."""
    found = [number for number, line in enumerate(menu_lines()) if line.strip() == text]
    if len(found) != 1:
        raise sim.SimError('config.vhd has %d menu lines "%s"' % (len(found), text))
    return found[0]


def menu_bit(name):
    """The value of a constant C_MENU_... in mega65.vhd: the bit of control_m that the
    core reads for a menu item. It has to be the number of the line of this item."""
    with open(sim.source("CORE/vhdl/mega65.vhd"), encoding="latin-1") as f:
        found = re.findall(r"^\s*constant\s+%s\s*:\s*\w+\s*:=\s*(\d+)\s*;" % re.escape(name), f.read(), re.M | re.I)
    if len(found) != 1:
        raise sim.SimError("mega65.vhd has %d constants %s with a number" % (len(found), name))
    return int(found[0])


# ---- views for people ------------------------------------------------------

def show_screens(session, only=None):
    names = [text.split()[1] for _, text in session.events if text.startswith("screen ")]
    for name in [only] if only else names:
        screen = session.screen(name)
        print("---- %s%s" % (name, "" if screen.shown else " (switched off)"))
        rows = screen.text.rstrip().split("\n")
        for row in rows if screen.shown else []:
            print((">" if screen.cursor and row.strip() == screen.cursor else " ") + "|" + row)


def show_serial(session):
    line, start = "", None
    for when, code in session.serial_bytes:
        start = when if start is None else start
        if code == 10:
            print("%12.0f  %s" % (start, line))
            line, start = "", None
        elif code != 13:
            line += chr(code)
    if line:
        print("%12.0f  %s" % (start, line))


def show_menu(session):
    names, before = menu_lines(), 0

    def text(bits):
        return ", ".join("%d %s" % (bit, names[bit].strip() if bit < len(names) else "?") for bit in bits) or "-"
    for when, name, value in session.registers:
        if name == "control_m" and int(value, 16) != before:
            now = int(value, 16)
            print("%12.0f  on: %s   off: %s" % (when, text([b for b in range(512) if (now & ~before) >> b & 1]),
                                                text([b for b in range(512) if (before & ~now) >> b & 1])))
            before = now


def show_drives(session):
    for line in read(session.folder, "drives.log").strip().split("\n"):
        print(line if len(line) < 150 else line[:150] + "...")


def show_card(session):
    for back in (False, True):
        writes = session.writes(back)
        if not writes:
            continue
        print("card in the slot at the back:" if back else "card:")
        blocks = session.blocks_before(back)
        for number, data in writes:
            old = blocks.get(number, bytes(512))
            changed = [i for i in range(512) if old[i] != data[i]]
            print("block %d: %d bytes changed%s" % (number, len(changed), "".join(
                " %d:%02X>%02X" % (i, old[i], data[i]) for i in changed[:12]) + (" ..." if len(changed) > 12 else "")))
            blocks[number] = data


def show_stack(session):
    for what, (used, limit) in session.depth().items():
        print("%s: %d of %d" % (what, used, limit))
    labels, calls = [], {}              # address behind a call: (address, instruction)
    with open(os.path.join(session.folder, "m2m-rom.lis"), encoding="latin-1") as f:
        for line in f:
            if line.startswith("EQU-list"):
                break
            match = re.match(r"\d{6}  ([0-9A-F]{4})  ([0-9A-F]{4})(?:  ([0-9A-F]{4}))?", line)
            if match:
                code = line[26:].rstrip("\n").split(";")[0]
                words = code.split()
                if words and not code[0].isspace():
                    labels.append((int(match.group(1), 16), words.pop(0)))
                if words and words[0] in ("RSUB", "ASUB"):
                    calls[int(match.group(1), 16) + (2 if match.group(3) else 1)] = " ".join(words)
    labels.sort()

    def routine(address):
        """The routine, and the next label with an underscore behind it: some of them are routines, too."""
        position = bisect.bisect_right(labels, (address, "~")) - 1
        nearest = position
        while position >= 0 and labels[position][1].startswith("_"):
            position -= 1
        if position < 0:
            return "?"
        return labels[position][1] + (" (%s)" % labels[nearest][1] if nearest != position else "")
    last = {}
    for line in read(session.folder, "spy_peaks.log").strip().split("\n"):
        last[line.split()[1]] = line
    for what, line in last.items():
        head, stack = line.split(" stack", 1)
        values = dict(re.findall(r"(\w+)=(\w+)", head))
        print("\n%s: bank %s, stack pointer %s, after %s us\n   in %s" % (
            {"bank": "highest register bank", "sp": "lowest point of the main stack",
             "browser_sp": "lowest point of the stack of the file browser"}[what],
            values["bank"], values["sp"], head.split(".")[0], routine(int(values["pc"], 16))))
        for word in stack.split():
            # The address behind a call is a return address. Texts and counters on the stack are below 0x0100,
            # and a saved register can still look like a return address by chance.
            if int(word, 16) in calls and int(word, 16) >= 0x100:
                print("   called by %-40s in %s" % (calls[int(word, 16)], routine(int(word, 16))))


def show_events(session):
    keys = {value: name[len("M2M$KEY_"):] for name, value in
            sim.read_listing(os.path.join(session.folder, "m2m-rom.lis")).items() if name.startswith("M2M$KEY_")}

    def names(match):
        mask = int(match.group(2), 16)
        return match.group(1) + ("+".join(name for value, name in sorted(keys.items()) if value & mask) or "NONE")
    for when, text in session.events:
        print("%12.0f  %s" % (when, re.sub(r"^((?:TIMEOUT |ERROR )?(?:press|keys) )([0-9A-F]{4})", names, text)))


VIEWS = {"screens": show_screens, "serial": show_serial, "menu": show_menu, "drives": show_drives,
         "card": show_card, "stack": show_stack, "events": show_events}


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in VIEWS:
        sys.exit(__doc__.strip())
    name, _, number = sys.argv[2].partition(":")
    folder = name if os.path.isdir(name) else os.path.join(sim.WORK, name)
    if not os.path.exists(os.path.join(folder, "events.log")):
        folder = os.path.join(folder, "session" + (number or "1"))
    sim.sources_of_run = os.path.join(folder, "source")
    try:
        VIEWS[sys.argv[1]](Session(folder), *sys.argv[3:])
    except sim.SimError as e:
        sys.exit(str(e))


if __name__ == "__main__":
    main()
