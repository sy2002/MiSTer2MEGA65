#!/usr/bin/env python3
"""
Emulator test of the key repeat of cursor up and cursor down in
M2M/rom/keyboard.asm.

KEYB$SCAN and KEYB$SCAN_ACC measure the repeat with the cycle counter
IO$CYC_MID (one tick = 65536 / 50 MHz = 1.31 ms) and follow a repeat profile,
a table of intervals in ticks: KEYB_REP_STD for KEYB$SCAN, the accelerating
KEYB_REP_ACC for KEYB$SCAN_ACC (file browser only).

1. Profiles: reads both tables from keyboard.asm and checks their structure,
   their shape, that the formula of generator() gives the acceleration phase
   and the numbers that the user feels (lines after 1.5 to 5 s, 1000 entries
   in 15 s).
2. Callers: a static check of the firmware sources that only the file browser
   (_S_INPUT_LOOP in selectfile.asm) calls KEYB$SCAN_ACC.
3. Emulator: runs the real KEYB$INIT, KEYB$SCAN, KEYB$SCAN_ACC and
   KEYB$GETKEY of a copy of keyboard.asm in which M2M$KEYBOARD and IO$CYC_MID
   are variables of the testbed (TB_KEYB, TB_CYC); the copy must not use any
   other IO register. Each scenario is a data file of calls. After every call
   the testbed prints a trace line: inputs, KEYB_PRESSED, KEYB_NEWKEYS, the
   four state words, the keys from KEYB$GETKEY and every register of the
   caller that changed (also SP, the bank and the bank two above).
4. Model: an independent Python model of the scanner produces the expected
   trace, line by line. Each scenario also has checks of its own on the trace
   of the real code (step times against the profile, no burst, one bit and no
   queue, the order of KEYB$GETKEY, ...) that count in absolute ticks.
5. Mutants: defects in the copy of keyboard.asm; each must make the trace
   differ from the model.

Usage:  python3 keyrepeat_test.py [--keep] [--no-mutants]
        --keep        keeps the work folder with the testbed and the traces
        --no-mutants  skips the mutants
Ends with "RESULT: PASS" (exit status 0) or "RESULT: FAIL" (exit status 1).
Needs:  python3, cc, the QNICE assembler, emulator and monitor.out (see
        README.md). It assembles in a temporary folder of its own.

done by sy2002 in 2026 and licensed under GPL v3
"""

import math
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
QNICE = os.path.join(REPO, "M2M", "QNICE")
ASM = os.path.join(QNICE, "assembler", "asm")
EMU = os.path.join(QNICE, "emulator", "qnice")
MON = os.path.join(QNICE, "monitor", "monitor.out")
QSYSDEF = os.path.join(QNICE, "dist_kit", "sysdef.asm")
QMONDEF = os.path.join(QNICE, "dist_kit", "monitor.def")
M2MSYSDEF = os.path.join(REPO, "M2M", "rom", "sysdef.asm")
KEYBOARD = os.path.join(REPO, "M2M", "rom", "keyboard.asm")
KEYB_VARS = os.path.join(REPO, "M2M", "rom", "keyboard_vars.asm")

TICK = 65536 / 50000000          # one count of IO$CYC_MID in seconds
TB_DATA = 0xA000                  # the script of a run
TB_DATA_END = 0xFD00              # stack and variables of the Monitor above
ALL = 0xFFFF                      # fetch keys until KEYB$GETKEY returns 0
GK_LIMIT = 17                     # at most 17 calls in that mode

FAILS = []


def fail(msg):
    FAILS.append(msg)
    print("FAIL: " + msg)


def ok(msg):
    print("PASS: " + msg)


def h(v):
    return "%04X" % (v & 0xFFFF)


# ---------------------------------------------------------------------------
# Sources
# ---------------------------------------------------------------------------
def code_part(line):
    """The code of a line of QNICE assembly, without its comment"""
    i = line.find(";")
    return line if i < 0 else line[:i]


def number(tok):
    tok = tok.strip()
    return int(tok, 16) if tok.lower().startswith("0x") else int(tok)


def read_profile(text, label):
    """The words of the table at label: the .DW line of the label and the
    .DW lines without a label that follow it"""
    lines = text.split("\n")
    start = [i for i, l in enumerate(lines) if re.match(r"^%s\s+\.DW\s" % re.escape(label), code_part(l))]
    if len(start) != 1:
        sys.exit("ERROR: the table %s is not found exactly once in keyboard.asm" % label)
    words = []
    for i in range(start[0], len(lines)):
        c = code_part(lines[i])
        m = re.match(r"^(%s)?\s+\.DW\s+(.*)$" % re.escape(label) if i == start[0] else r"^()\s+\.DW\s+(.*)$", c)
        if not m:
            break
        words += [number(t) for t in m.group(2).split(",")]
    return words


def key_bits():
    keys = {}
    for line in open(M2MSYSDEF):
        m = re.match(r"^(M2M\$KEY_\w+)\s+\.EQU\s+(0x[0-9A-Fa-f]+|\d+)", line)
        if m:
            keys[m.group(1)] = number(m.group(2))
    for k in ("M2M$KEY_UP", "M2M$KEY_DOWN"):
        if k not in keys:
            sys.exit("ERROR: %s is not defined in M2M/rom/sysdef.asm" % k)
    return keys


# the two hardware registers that the code reads, and their replacements
REWIRE = [("M2M$KEYBOARD", "TB_KEYB"), ("IO$CYC_MID", "TB_CYC")]


def rewired_copy(text):
    """keyboard.asm with M2M$KEYBOARD and IO$CYC_MID replaced by variables of
    the testbed in the code (the comments stay as they are)"""
    out, count = [], {a: 0 for a, _ in REWIRE}
    for n, line in enumerate(text.split("\n"), 1):
        i = line.find(";")
        code, comment = (line, "") if i < 0 else (line[:i], line[i:])
        for a, b in REWIRE:
            code, k = re.subn(re.escape(a) + r"(?![\w$])", b, code)
            count[a] += k
        left = re.findall(r"(?:IO|M2M)\$\w+", code)
        left = [s for s in left if not s.startswith("M2M$KEY_")]
        if left or re.search(r"\bMOVE\s+0x[Ff][Ff][0-9A-Fa-f]{2}\s*,\s*R\d", code):
            sys.exit("ERROR: keyboard.asm line %d refers to a register that the testbed does not replace: %s\n"
                     "       adapt REWIRE in keyrepeat_test.py" % (n, line.strip()))
        out.append(code + comment)
    for a, _ in REWIRE:
        if count[a] == 0:
            sys.exit("ERROR: the code of keyboard.asm does not read %s any more: adapt REWIRE in "
                     "keyrepeat_test.py" % a)
    return "\n".join(out)


# ---------------------------------------------------------------------------
# 1. The profiles
# ---------------------------------------------------------------------------
# A profile is the amount of intervals L, then the intervals I(1) to I(L) in
# ticks; I(L) is used for all further repeats. These are the numbers that we
# want:
SPEC_STD = [229, 38]
SPEC_ACC_L = 83
SPEC_ACC_FIRST = 229                 # as KEYB_REP_STD
SPEC_ACC_CONST = (25, 38)            # 25 intervals of 38
SPEC_ACC_PHASE = (56, 36, 11)        # 56 intervals from 36 down to 11
SPEC_ACC_LAST = 10
SPEC_TABLE = [(1.5, 26), (2, 38), (3, 90), (4, 166), (5, 243)]
SPEC_1000 = (1000, 15)               # 1000 entries in 15 seconds
# after 25 repeats at 20 steps per second (1.5 s after the key press) the
# speed doubles every 0.75 s until it reaches 76 steps per second, 2.9 s after
# the key press
SPEC_ACC_START_S = 1.5
SPEC_ACC_END_S = 2.9


def generator():
    """The acceleration phase: the speed starts at one step per 38 ticks and
    doubles every 0.75 s; the phase ends before the first interval of 10 or
    less, and 10 is the last entry. Its first value is 38 again, that is why
    KEYB_REP_ACC has 25 and not 24 intervals of 38."""
    v0 = 1 / (38 * TICK)
    t, seq = 0.0, []
    while True:
        x = 1 / (v0 * 2 ** (t / 0.75) * TICK)
        if abs(x - math.floor(x) - 0.5) < 1e-9:
            fail("generator: the interval %r is exactly between two integers, round() is ambiguous" % x)
        iv = round(x)
        if iv <= 10:
            return seq + [10]
        seq.append(iv)
        t += iv * TICK


def lines_after(prof, seconds):
    """Lines that the cursor has moved after a hold of the given time: the
    key press plus every repeat until then (the last interval repeats)"""
    limit = seconds / TICK
    n, t, i = 1, 0, 0
    while True:
        t += prof[min(i, len(prof) - 1)]
        if t > limit + 1e-9:
            return n
        n, i = n + 1, i + 1


def time_to_bottom(prof, entries):
    """Time in seconds that the cursor needs from the first to the last of
    the given number of entries: entries - 1 moves, the first of them is the
    key press itself, the others are repeats"""
    t = 0
    for i in range(entries - 2):
        t += prof[min(i, len(prof) - 1)]
    return t * TICK


def check_profiles(std_words, acc_words):
    bad = []
    for name, w in (("KEYB_REP_STD", std_words), ("KEYB_REP_ACC", acc_words)):
        if not w or w[0] != len(w) - 1:
            bad.append("%s: the length word %s is not the number of intervals that follow (%d)"
                       % (name, w[:1], len(w) - 1))
        if any(not 1 <= x <= 0xFFFF for x in w[1:]):
            bad.append("%s: an interval is not between 1 and 65535" % name)
    std, acc = std_words[1:], acc_words[1:]
    # standard profile
    if std != SPEC_STD:
        bad.append("KEYB_REP_STD is %s, SPEC_STD says %s" % (std, SPEC_STD))
    if round(0.3 / TICK) != SPEC_STD[0] or "%.1f" % (SPEC_STD[1] * TICK * 1000) != "49.8" \
            or "%.2f" % (1 / (SPEC_STD[1] * TICK)) != "20.08":
        bad.append("the numbers for KEYB_REP_STD (300 ms, 49.8 ms, 20.08 steps per second) "
                   "do not fit its intervals")
    # profile for long lists
    n_c, v_c = SPEC_ACC_CONST
    n_p, hi_p, lo_p = SPEC_ACC_PHASE
    if len(acc) != SPEC_ACC_L:
        bad.append("KEYB_REP_ACC has %d intervals, SPEC_ACC_L says %d" % (len(acc), SPEC_ACC_L))
    if 1 + n_c + n_p + 1 != SPEC_ACC_L:
        bad.append("SPEC_ACC_*: 1 + %d + %d + 1 is not L = %d" % (n_c, n_p, SPEC_ACC_L))
    if acc[:1] != [SPEC_ACC_FIRST] or acc[:1] != std[:1]:
        bad.append("KEYB_REP_ACC: the first interval %s is not %d, the first interval of KEYB_REP_STD"
                   % (acc[:1], SPEC_ACC_FIRST))
    if acc[1:1 + n_c] != [v_c] * n_c or v_c != std[-1]:
        bad.append("KEYB_REP_ACC: intervals 2 to %d are not %d x %d (the speed of KEYB_REP_STD)" % (1 + n_c, n_c, v_c))
    phase = acc[1 + n_c:1 + n_c + n_p]
    if len(phase) != n_p or phase[0] != hi_p or phase[-1] != lo_p:
        bad.append("KEYB_REP_ACC: the acceleration phase is not %d intervals from %d down to %d" % (n_p, hi_p, lo_p))
    if acc[-1:] != [SPEC_ACC_LAST] or acc[-1] >= lo_p:
        bad.append("KEYB_REP_ACC: the last interval is %s, not %d" % (acc[-1:], SPEC_ACC_LAST))
    if any(b > a for a, b in zip(acc[1:], acc[2:])):
        bad.append("KEYB_REP_ACC: an interval after the first one is longer than the one before it")
    if "%.1f" % (SPEC_ACC_LAST * TICK * 1000) != "13.1" or "%.1f" % (1 / (SPEC_ACC_LAST * TICK)) != "76.3":
        bad.append("the numbers for the last interval (13.1 ms, 76.3 steps per second) do not fit")
    gen = generator()
    if gen[0] != v_c:
        bad.append("generator: the first value is %d, not %d" % (gen[0], v_c))
    if acc[n_c:] != gen:
        bad.append("generator: KEYB_REP_ACC from interval %d on is not the sequence of generator()\n"
                   "      table:     %s\n      generator: %s" % (n_c + 1, acc[n_c:], gen))
    # the start and the end of the acceleration
    t25 = sum(acc[:n_c]) * TICK              # time of the 25th repeat
    tend = sum(acc[:-1]) * TICK              # the last interval starts
    if round(t25, 1) != SPEC_ACC_START_S or round(tend, 1) != SPEC_ACC_END_S:
        bad.append("25 repeats after %.3f s (wanted %.1f s), 76 steps per second after %.3f s (wanted %.1f s)"
                   % (t25, SPEC_ACC_START_S, tend, SPEC_ACC_END_S))
    # lines after 1.5 to 5 s
    got = [(s, lines_after(acc, s)) for s, _ in SPEC_TABLE]
    if got != SPEC_TABLE:
        bad.append("SPEC_TABLE: %s, the profile gives %s" % (SPEC_TABLE, got))
    t1000 = time_to_bottom(acc, SPEC_1000[0])
    if round(t1000) != SPEC_1000[1]:
        bad.append("1000 entries take %.2f s, SPEC_1000 says %d s" % (t1000, SPEC_1000[1]))
    for b in bad:
        fail("profiles: " + b)
    if not bad:
        ok("profiles: structure, shape and generator() (KEYB_REP_STD %s, KEYB_REP_ACC %d "
           "intervals); lines after 1.5/2/3/4/5 s: %s; 1000 entries in %.2f s"
           % (std, len(acc), "/".join(str(n) for _, n in got), t1000))


# ---------------------------------------------------------------------------
# 2. The callers
# ---------------------------------------------------------------------------
ACC_CALLER = ("M2M/rom/selectfile.asm", "_S_INPUT_LOOP")


def firmware_sources():
    for top in ("M2M/rom", "CORE/m2m-rom"):
        for d, dirs, files in os.walk(os.path.join(REPO, top)):
            dirs[:] = sorted(x for x in dirs if x != "tests")
            for f in sorted(files):
                if f.endswith(".asm"):
                    yield os.path.relpath(os.path.join(d, f), REPO)


def check_callers():
    bad, found = [], {}
    for rel in firmware_sources():
        label = None
        for n, line in enumerate(open(os.path.join(REPO, rel), errors="replace"), 1):
            code = code_part(line.rstrip("\n"))
            m = re.match(r"^([A-Za-z_$][\w$]*)", code)
            if m:
                label = m.group(1)
            for name in re.findall(r"KEYB\$SCAN(?:_ACC)?(?![\w$])", code):
                if rel == "M2M/rom/keyboard.asm" and code.startswith(name):
                    continue                                    # the definition
                if not re.match(r"^\s*(?:[A-Za-z_$][\w$]*)?\s+[AR]SUB\s+%s\s*,\s*1\s*$" % re.escape(name), code):
                    bad.append("%s:%d uses %s other than in a direct call: %s" % (rel, n, name, code.strip()))
                    continue
                if name == "KEYB$SCAN_ACC" and rel.startswith("CORE"):
                    continue                                    # a core may have long lists of its own
                found.setdefault(name, []).append((rel, label))
    if found.get("KEYB$SCAN_ACC") != [ACC_CALLER]:
        bad.append("KEYB$SCAN_ACC is called at %s and not only at %s" % (found.get("KEYB$SCAN_ACC"), ACC_CALLER))
    for b in bad:
        fail("callers: " + b)
    if not bad:
        ok("callers: KEYB$SCAN_ACC only at _S_INPUT_LOOP (selectfile.asm), KEYB$SCAN at %d other places"
           % len(found["KEYB$SCAN"]))


# ---------------------------------------------------------------------------
# 3. The model
# ---------------------------------------------------------------------------
class Model:
    """KEYB$INIT, KEYB$SCAN/KEYB$SCAN_ACC and KEYB$GETKEY, written from the
    rules, not from the code. profiles: {"S": intervals of KEYB_REP_STD,
    "A": intervals of KEYB_REP_ACC}; keys: (cursor down, cursor up)."""

    def __init__(self, profiles, keys):
        self.prof, self.keys = profiles, keys
        self.init()

    def init(self):
        # KEYB$INIT clears the four state words (T and N of both keys) and
        # sets KEYB_PRESSED to all ones: a key that is held when KEYB$INIT
        # runs does not count as new.
        self.pressed, self.new = 0xFFFF, 0
        self.T, self.N = [0, 0], [0, 0]

    def scan(self, e, K, C):
        I = self.prof[e]
        L = len(I)
        H = ~K & 0xFFFF                                       # held keys
        self.new |= H & ~self.pressed & 0xFFFF                # a key that went down is new
        self.pressed = H
        for j, k in enumerate(self.keys):                     # T: time of the last step, N: interval
            if not H & k:
                self.N[j] = 0
            elif self.N[j] == 0:
                self.N[j], self.T[j] = 1, C
            else:
                i = min(self.N[j], L)
                if (C - self.T[j]) % 65536 >= I[i - 1]:
                    self.new |= k
                    self.T[j] = C
                    if self.N[j] < L:
                        self.N[j] += 1

    def getkey(self):
        b = self.new & -self.new
        self.new &= ~b
        return b

    def state(self):
        return " ".join(h(v) for v in (self.pressed, self.new, self.T[0], self.N[0], self.T[1], self.N[1]))


# operations of the script (the interpreter of the testbed knows them)
OP_END, OP_MARK, OP_INIT, OP_SCAN, OP_RUN = 0, 1, 2, 3, 4


class Scenario:
    """A named script of calls, built with init(), scan() and run(); held is
    the set of keys that are down (high active), the keyboard word is its
    complement. f: number of KEYB$GETKEY calls after the scan (ALL: until it
    returns 0). checks: functions that get the parsed trace lines of the
    scenario and return a list of problems."""

    def __init__(self, name, what):
        self.name, self.what, self.ops, self.checks = name, what, [], []
        self.n = 0                      # index of the next trace line

    def init(self, held, c):
        self.ops.append((OP_INIT, ~held & 0xFFFF, c & 0xFFFF))
        self.n += 1

    def scan(self, e, held, c, f=ALL):
        self.ops.append((OP_SCAN, "SA".index(e), ~held & 0xFFFF, c & 0xFFFF, f))
        self.n += 1
        return c

    def run(self, e, held, c0, d, n, f=ALL):
        """n scans at c0, c0 + d, ...; returns the counter of the last one"""
        assert 1 <= n <= 0xFFFF and 0 <= d <= 0xFFFF
        self.ops.append((OP_RUN, "SA".index(e), ~held & 0xFFFF, c0 & 0xFFFF, d, n, f))
        self.n += n
        return c0 + d * (n - 1)

    def hold(self, e, held, c0, ticks, d=1, f=ALL):
        """scans every d ticks from c0 up to c0 + ticks (c0 + ticks itself if d
        divides ticks)"""
        return self.run(e, held, c0, d, ticks // d + 1, f)

    def words(self):
        w = []
        for op in self.ops:
            w += list(op)
        return w


def model_lines(model, scn):
    """The expected trace of a scenario"""
    out = []
    for op in scn.ops:
        if op[0] == OP_INIT:
            _, K, C = op
            model.init()
            out.append("I %s %s %s : %s" % (h(K), h(C), model.state(), h(0)))
            continue
        if op[0] == OP_SCAN:
            _, e, K, C, f = op
            calls = [(C, f)]
        else:
            _, e, K, C0, d, n, f = op
            calls = [((C0 + i * d) & 0xFFFF, f) for i in range(n)]
        for C, f in calls:
            model.scan("SA"[e], K, C)
            st = model.state()
            gets = []
            if f == ALL:
                for _ in range(GK_LIMIT):
                    gets.append(model.getkey())
                    if gets[-1] == 0:
                        break
            else:
                gets = [model.getkey() for _ in range(f)]
            limit = " !" if f == ALL and gets[-1] != 0 else ""
            out.append("%s %s %s %s :%s%s : %s" % ("SA"[e], h(K), h(C), st, "".join(" " + h(g) for g in gets),
                                                   limit, h(0)))
    return out


def parse(line):
    """A trace line as a dict"""
    head, rest = line.split(" :", 1)
    t = head.split()
    r = {"kind": t[0], "K": int(t[1], 16), "C": int(t[2], 16), "P": int(t[3], 16), "NEW": int(t[4], 16),
         "T": (int(t[5], 16), int(t[7], 16)), "N": (int(t[6], 16), int(t[8], 16))}
    if t[0] == "I":
        r["gets"], r["mask"] = [], int(rest.split()[0], 16)
    else:
        gets, mask = rest.split(" :")
        r["gets"] = [int(g, 16) for g in gets.split() if g != "!"]
        r["mask"] = int(mask.split()[0], 16)
    r["held"] = ~r["K"] & 0xFFFF
    return r


# ---------------------------------------------------------------------------
# Checks that state the rules in numbers, on the trace of a scenario
# ---------------------------------------------------------------------------
def steps_of(recs, key):
    """(absolute tick, index of the record) of every call that returned key;
    the absolute time adds the differences of the counter between calls"""
    out, t, last = [], 0, None
    for i, r in enumerate(recs):
        if last is not None:
            t += (r["C"] - last) & 0xFFFF
        last = r["C"]
        if key in r["gets"]:
            out.append((t, i))
    return out


def follows_profile(recs, key, prof_of):
    """The rules for one key, in absolute time, for scenarios in which every
    call fetches all keys and the profile of a call is prof_of(record): a
    press is new (unless KEYB$INIT ran since the last scan), a held key steps
    at the first scan at which the interval is over and never before,
    interval n of a hold is I(n) (I(L) after the end of the profile), one step
    per call at most, nothing after a release. The time since the last step
    counts modulo 65536: a caller that does not scan for 65536 ticks or more
    gets the step up to one interval later."""
    bad = []
    t = 0
    last_c = None
    held = False
    after_init = True
    n = last_step = None
    for i, r in enumerate(recs):
        if last_c is not None:
            t += (r["C"] - last_c) & 0xFFFF
        last_c = r["C"]
        if r["kind"] == "I":
            after_init, held = True, False
            continue
        cnt = r["gets"].count(key)
        if cnt > 1:
            bad.append("call %d (C %s): the key comes %d times" % (i, h(r["C"]), cnt))
        down = bool(r["held"] & key)
        if down and not held:                            # the scanner sees it for the first time
            if cnt != (0 if after_init else 1):
                bad.append("call %d (C %s): press of %s %s" % (i, h(r["C"]), h(key),
                                                                "is new" if cnt else "is not new"))
            n, last_step = 1, t
        elif down:
            prof = prof_of(r)
            iv = prof[min(n, len(prof)) - 1]
            due = (t - last_step) % 65536 >= iv           # time differences are modulo 65536
            if bool(cnt) != due:
                bad.append("call %d (C %s): %s %d ticks after the last step, interval %d is %d ticks"
                           % (i, h(r["C"]), "step" if cnt else "no step", t - last_step, n, iv))
            if cnt:
                n, last_step = n + 1, t
        elif cnt:
            bad.append("call %d (C %s): the released key comes" % (i, h(r["C"])))
        held = down
        after_init = False
    return bad


def check_follows(key, prof):
    """follows_profile with the profile of the entry point of each call
    (scenarios in which the entry point does not change during a hold)"""
    return lambda recs: follows_profile(recs, key, lambda r: prof[r["kind"]])


def check_count(key, n):
    def f(recs):
        c = sum(r["gets"].count(key) for r in recs)
        return [] if c == n else ["%s comes %d times, expected %d" % (h(key), c, n)]
    return f


def check_step_times(key, prof, until):
    """With a scan on every tick: step k comes exactly sum(I(1..k)) ticks
    after the press (I(L) after the end of the profile)"""
    def f(recs):
        st = steps_of(recs, key)
        if not st:
            return ["no steps"]
        t0 = st[0][0]
        got = [t - t0 for t, _ in st[1:]]
        want, t, k = [], 0, 0
        while True:
            t += prof[min(k, len(prof) - 1)]
            if t > until:
                break
            want.append(t)
            k += 1
        if got != want:
            for a, b in zip(got + [None] * len(want), want + [None] * len(got)):
                if a != b:
                    return ["step times: got %s, profile %s (first difference)" % (a, b)]
        return []
    return f


def check_table(key, prof_name):
    """SPEC_TABLE on the trace: lines that the cursor moved after 1.5, 2, 3,
    4 and 5 seconds"""
    def f(recs):
        st = steps_of(recs, key)
        t0 = st[0][0]
        got = [(s, sum(1 for t, _ in st if t - t0 <= s / TICK)) for s, _ in SPEC_TABLE]
        return [] if got == SPEC_TABLE else ["%s: lines after 1.5..5 s %s, SPEC_TABLE says %s"
                                             % (prof_name, got, SPEC_TABLE)]
    return f


def check_masks(recs):
    bad = [r for r in recs if r["mask"]]
    return ["register contract: mask %s at C %s" % (h(bad[0]["mask"]), h(bad[0]["C"]))] if bad else []


# ---------------------------------------------------------------------------
# Scenarios
# ---------------------------------------------------------------------------
def scenarios(prof, keys):
    DOWN, UP = keys["M2M$KEY_DOWN"], keys["M2M$KEY_UP"]
    RET, SPACE = keys["M2M$KEY_RETURN"], keys["M2M$KEY_SPACE"]
    STD, ACC = prof["S"], prof["A"]
    I1 = STD[0]
    others = [1 << b for b in range(16) if (1 << b) not in (DOWN, UP)]
    S = []

    # -- a tap shorter than the first interval, and a hold of exactly I(1)
    s = Scenario("tap", "a tap shorter than I(1) gives the key once, a hold of exactly I(1) ticks one repeat, "
                        "with either entry point")
    c = 0x0100
    for e in "SA":
        for key in (DOWN, UP):
            s.init(0, c)
            c = s.scan(e, 0, c + 1)
            for ticks in (prof[e][0] - 1, prof[e][0]):
                c = s.hold(e, key, c + 1, ticks)            # held from c + 1 to c + 1 + ticks
                c = s.hold(e, 0, c + 1, 5)
    s.checks += [check_count(DOWN, 6), check_count(UP, 6), check_follows(DOWN, prof), check_follows(UP, prof)]
    S.append(s)

    # -- a hold with a scan on every tick, standard profile
    until = I1 + 40 * STD[-1] + 7
    s = Scenario("hold_std", "KEYB$SCAN, a scan on every tick: step k exactly sum(I(1..k)) ticks after the press")
    s.init(0, 0x7000)
    c = s.scan("S", 0, 0x7001)
    c = s.hold("S", DOWN, c + 1, until)
    s.hold("S", 0, c + 1, 3)
    s.checks += [check_step_times(DOWN, STD, until), check_follows(DOWN, prof)]
    S.append(s)

    # -- the same with the profile for long lists, through the whole profile
    #    and beyond 5 seconds (SPEC_TABLE)
    total = int(5.2 / TICK)
    assert total > sum(ACC) + 50 * ACC[-1]
    s = Scenario("hold_acc", "KEYB$SCAN_ACC, a scan on every tick for %d ticks: step k exactly sum(I(1..k)) "
                             "ticks after the press, then every I(L); SPEC_TABLE" % total)
    s.init(0, 0x2345)
    c = s.scan("A", 0, 0x2346)
    c = s.hold("A", UP, c + 1, total)
    s.hold("A", 0, c + 1, 3)
    s.checks += [check_step_times(UP, ACC, total), check_table(UP, "KEYB_REP_ACC"), check_follows(UP, prof)]
    S.append(s)

    # -- a caller that is busy for longer than an interval: one step, no burst
    gaps = [1, 2, 3, 300, 1, 1, 50, 1, 37, 38, 39, 1, 100, 1000, 1, 2, 5000, 20, 20, 228, 229, 230, 1,
            12345, 32767, 1, 32768, 1, 40000, 3, 65535, 1, 1, 7, 13, 40, 2, 9, 77, 1]
    for e in "SA":
        s = Scenario("coarse_" + e, "%s, scans at irregular distances of 1 to 65535 ticks: one step at most per "
                                    "call, at the first scan after the interval, the next interval starts there"
                     % ("KEYB$SCAN" if e == "S" else "KEYB$SCAN_ACC"))
        s.init(0, 0xFFF0)
        c = s.scan(e, 0, 0xFFF1)
        for rep in range(3):
            c = s.scan(e, DOWN, c + 1 + rep)
            for g in gaps:
                c = s.scan(e, DOWN, c + g)
            c = s.hold(e, DOWN, c + 1, 600, 3)           # the acceleration of KEYB_REP_ACC
            for g in gaps[::-1]:
                c = s.scan(e, DOWN, c + g)
            c = s.scan(e, 0, c + 1)
        s.checks += [check_follows(DOWN, prof)]
        S.append(s)

    # -- a time difference of exactly 65536 ticks is 0
    s = Scenario("gap_65536", "differences are taken modulo 65536: no step at the same counter value and after a "
                              "gap of exactly 65536 ticks")
    s.init(0, 0x0400)
    c = s.scan("S", 0, 0x0401)
    i_press = s.n
    c = s.scan("S", DOWN, c + 1)                     # press
    c = s.scan("S", DOWN, c)                         # the same counter value: e = 0
    c = s.scan("S", DOWN, c + 65536)                 # e = 0 again
    i_rep = s.n + I1 - 1                             # the scan I(1) ticks after the press
    c = s.hold("S", DOWN, c + 1, I1 + 2)
    s.scan("S", 0, c + 1)

    def gap_check(recs, want=(i_press, i_rep)):
        st = [i for i, r in enumerate(recs) if DOWN in r["gets"]]
        return [] if st == list(want) else ["steps at the calls %s, expected %s" % (st, list(want))]
    s.checks += [gap_check]
    S.append(s)

    # -- both keys held, pressed and released at different times
    for e in "AS":
        s = Scenario("both_keys_" + e, "both keys held, pressed and released at different times: each key repeats "
                                       "on its own")
        s.init(0, 0x9000)
        c = s.scan(e, 0, 0x9001)
        c = s.hold(e, DOWN, c + 1, 99)
        c = s.hold(e, DOWN | UP, c + 1, 600)
        c = s.hold(e, UP, c + 1, 199)
        c = s.hold(e, UP | DOWN, c + 1, 500, 2)
        c = s.hold(e, DOWN, c + 1, 300)
        c = s.hold(e, 0, c + 1, 3)
        s.checks += [check_follows(DOWN, prof), check_follows(UP, prof)]
        S.append(s)

    # -- release and press again
    s = Scenario("release_press", "a release stops the repeat at once, the next press is new and starts with I(1)")
    s.init(0, 0x5555)
    c = s.scan("A", 0, 0x5556)
    for held_for, off_for in ((500, 1), (260, 3), (I1 + 3, 1), (1800, 40), (30, 1), (300, 2)):
        c = s.hold("A", DOWN, c + 1, held_for)
        c = s.hold("A", 0, c + 1, off_for - 1)
    s.checks += [check_follows(DOWN, prof)]
    S.append(s)

    # -- keys other than cursor up and down never repeat
    s = Scenario("other_keys", "the other 14 keys and the two unused bits never repeat, alone or together with "
                               "cursor down, with either entry point")
    s.init(0, 0x3000)
    c = s.scan("S", 0, 0x3001)
    mix = sum(others)
    for e in "SA":
        for k in others:
            c = s.hold(e, k, c + 1, 600, 7)
            c = s.scan(e, 0, c + 1)
        c = s.hold(e, mix | DOWN, c + 1, 700, 2)           # all of them with cursor down
        c = s.hold(e, mix, c + 1, 100, 2)
        c = s.scan(e, 0, c + 1)

    def others_check(recs):
        bad = []
        for k in others:
            n = sum(r["gets"].count(k) for r in recs)
            if n != 4:                                     # two presses with each entry point
                bad.append("key %s comes %d times, expected 4 (once per press)" % (h(k), n))
        return bad
    s.checks += [others_check, check_follows(DOWN, prof)]
    S.append(s)

    # -- the counter wraps around between two steps, at several phases
    s = Scenario("wrap", "the counter wraps around at several phases of the first two intervals and of the last "
                         "interval: steps as without the wrap")
    for e in "SA":
        P = prof[e]
        for x in (1, I1 - 1, I1, I1 + 1, I1 + P[1] - 1, I1 + P[1], I1 + P[1] + 1):
            c0 = 65536 - x                                  # the wrap comes x ticks after the press
            s.init(0, c0 - 2)
            c = s.scan(e, 0, c0 - 1)
            c = s.hold(e, DOWN, c0, I1 + 2 * P[1] + 5)
            s.scan(e, 0, c + 1)
    late = sum(ACC[:-1])                                    # the last interval of KEYB_REP_ACC starts
    for x in range(late + 1, late + 2 * ACC[-1] + 1, 3):
        c0 = 65536 - x
        s.init(0, c0 - 2)
        c = s.scan("A", 0, c0 - 1)
        c = s.hold("A", DOWN, c0, late - 20, 4)
        c = s.hold("A", DOWN, c + 1, 60)
        s.scan("A", 0, c + 1)
    s.checks += [check_follows(DOWN, prof)]
    S.append(s)

    # -- a key that is held when KEYB$INIT runs, presses that the scanner did
    #    not see
    s = Scenario("init_held", "a key held at KEYB$INIT is not new and repeats I(1) after the first scan, so is a "
                              "key pressed between KEYB$INIT and the first scan; a key pressed between two scans "
                              "after a scan that saw it released is new")
    s.init(DOWN, 0x8000)
    i_first = s.n
    c = s.scan("A", DOWN, 0x8000 + 50)
    c = s.hold("A", DOWN, c + 1, I1 + 50)
    c = s.scan("A", 0, c + 1)
    s.init(RET, c + 1)
    c = s.hold("S", RET, c + 2, 300, 10)
    c = s.scan("S", 0, c + 1)
    c = s.scan("S", RET, c + 1)
    s.init(0, c + 1)
    c = s.scan("S", UP, c + 300)                          # pressed after KEYB$INIT, before the first scan
    c = s.hold("S", UP, c + 1, I1 + 10)
    c = s.scan("S", 0, c + 1)
    i_last = s.n
    c = s.scan("S", UP, c + 5000)                         # pressed while nothing called the scanner

    def init_check(recs):
        bad = []
        r = recs[i_first]
        if r["gets"] != [0] or r["N"][0] != 1 or r["T"][0] != r["C"]:
            bad.append("a key held at KEYB$INIT, first scan: keys %s, N %d, T %s" % (r["gets"], r["N"][0], h(r["T"][0])))
        n = sum(r["gets"].count(RET) for r in recs)
        if n != 1:
            bad.append("Return held at KEYB$INIT comes %d times, expected once (the press after the release)" % n)
        if recs[i_last]["gets"] != [UP, 0]:
            bad.append("a press between two scans: keys %s, expected new" % recs[i_last]["gets"])
        return bad
    s.checks += [init_check, check_follows(DOWN, prof), check_follows(UP, prof)]
    S.append(s)

    # -- repeats that nobody fetches: one bit, no queue
    s = Scenario("unfetched", "repeats that nobody fetches: one bit, no queue, the bit of a step before the "
                              "release is fetched once and nothing comes after it")
    s.init(0, 0x1000)
    c = s.scan("A", 0, 0x1001)
    c = s.hold("A", DOWN, c + 1, 1500, 1, 0)              # 27 steps, no fetch
    i_a = s.n
    c = s.scan("A", DOWN, c + 1, ALL)
    c = s.hold("A", DOWN, c + 1, 400, 1, 0)
    i_b = s.n
    c = s.scan("A", 0, c + 1, 0)                          # released, the bit is still set
    c = s.scan("A", 0, c + 1, ALL)
    c = s.hold("A", 0, c + 1, 300, 5, ALL)
    i_c = s.n
    c = s.hold("A", DOWN | UP, c + 1, 900, 1, 1)          # both keys, one fetch per call
    c = s.hold("A", 0, c + 1, 20, 1, 1)

    def unfetched_check(recs):
        bad = []
        steps = sum(1 for p, r in zip(recs[1:i_a], recs[2:i_a]) if r["T"][0] != p["T"][0])
        if steps < 20 or recs[i_a]["gets"] != [DOWN, 0]:
            bad.append("%d steps without a fetch, then keys %s, expected the key once" % (steps, recs[i_a]["gets"]))
        if not recs[i_b]["NEW"] & DOWN or recs[i_b + 1]["gets"] != [DOWN, 0] or \
                any(r["gets"] != [0] for r in recs[i_b + 2:i_c]):
            bad.append("after the release: %s" % [r["gets"] for r in recs[i_b:i_b + 4]])
        return bad
    s.checks += [unfetched_check]
    S.append(s)

    # -- the order in which KEYB$GETKEY returns several new keys
    s = Scenario("getkey_order", "KEYB$GETKEY returns the new keys lowest bit first, repeats included")
    s.init(0, 0x4000)
    c = s.scan("S", 0, 0x4001)
    many = DOWN | UP | RET | keys["M2M$KEY_HELP"] | keys["M2M$KEY_SHIFT"] | 0x8000
    i_all = s.n
    c = s.scan("S", many, c + 1, ALL)
    c = s.scan("S", 0, c + 1)
    c = s.scan("S", many, c + 1, 0)
    i_one = s.n
    for _ in range(8):
        c = s.scan("S", many, c + 1, 1)
    c = s.scan("S", 0, c + 1)
    c = s.hold("S", UP, c + 1, I1 - 1)
    i_mix = s.n
    c = s.scan("S", UP | SPACE, c + 1, ALL)               # a repeat and a new key in one scan
    c = s.scan("S", 0, c + 1)

    def order_check(recs):
        bad = []
        want = [b for b in (1 << i for i in range(16)) if b & many] + [0]
        if recs[i_all]["gets"] != want:
            bad.append("several new keys: %s, expected %s" % (recs[i_all]["gets"], want))
        one = [r["gets"][0] for r in recs[i_one:i_one + 8]]
        if one != want[:-1] + [0, 0]:
            bad.append("one fetch per call: %s" % one)
        if recs[i_mix]["gets"] != [UP, SPACE, 0]:
            bad.append("a repeat and a new key: %s" % recs[i_mix]["gets"])
        return bad
    s.checks += [order_check]
    S.append(s)

    # -- a change of the entry point in the middle of a hold
    s = Scenario("switch", "the profile belongs to the call: from KEYB_REP_ACC to KEYB_REP_STD with N = 40 > L "
                           "(N stays, I(L) of KEYB_REP_STD) and back, with N = L + 1 = 3, from KEYB_REP_STD to "
                           "KEYB_REP_ACC, and a change on every scan")
    phases = []                                          # (first and last trace line, entry point)
    s.init(0, 0x6000)
    c = s.scan("A", 0, 0x6001)

    def hold_phase(e, c0, ticks):
        a = s.n
        c1 = s.hold(e, DOWN, c0, ticks)
        phases.append((a, s.n - 1, e))
        return c1
    c = hold_phase("A", c + 1, sum(ACC[:39]) + 5)       # 39 steps: N = 40
    c = hold_phase("S", c + 1, 300)
    c = hold_phase("A", c + 1, 300)
    c = s.scan("A", 0, c + 1)
    c = hold_phase("A", c + 1, sum(ACC[:2]) + 1)         # 2 steps: N = 3 = L + 1 of KEYB_REP_STD
    c = hold_phase("S", c + 1, 200)
    c = s.scan("S", 0, c + 1)
    c = hold_phase("S", c + 1, I1 + 5 * STD[1] + 3)      # from KEYB_REP_STD to KEYB_REP_ACC
    c = hold_phase("A", c + 1, 1500)
    c = s.scan("A", 0, c + 1)
    for k in range(600):                                 # the entry point changes on every scan
        c = s.scan("SA"[k % 2], DOWN, c + 1)
    s.scan("S", 0, c + 1)

    def switch_check(recs):
        """every hold of this scenario has a scan on every tick; step k of a
        hold comes when the time since step k - 1 reaches I(min(N, L)) of the
        profile of the scan, and N grows by one per step while N < L of that
        profile"""
        bad = []
        holds = [[phases[0], phases[1], phases[2]], [phases[3], phases[4]], [phases[5], phases[6]]]
        for hold in holds:
            n = last = None
            for a, b, e in hold:
                P = prof[e]
                for i in range(a, b + 1):
                    r = recs[i]
                    got = DOWN in r["gets"]
                    if n is None:
                        want, n, last = True, 1, i         # the press
                    else:
                        want = i - last >= P[min(n, len(P)) - 1]
                        if want:
                            last = i
                            if n < len(P):
                                n += 1
                    if got != want or r["N"][0] != n:
                        bad.append("trace line %d (%s): step %s, N %d; expected step %s, N %d"
                                   % (i, e, got, r["N"][0], want, n))
                        return bad
        if {recs[i]["N"][0] for i in range(phases[1][0], phases[1][1] + 1)} != {40}:
            bad.append("N with KEYB$SCAN after the change is not 40 throughout")
        if {recs[i]["N"][0] for i in range(phases[4][0], phases[4][1] + 1)} != {3}:
            bad.append("N with KEYB$SCAN at L + 1 is not 3 throughout")
        return bad
    s.checks += [switch_check]
    S.append(s)

    # -- a hold that lasts longer than 65536 ticks
    for e, d in (("A", 10), ("S", 19)):
        P = prof[e]
        ticks = 70000
        s = Scenario("long_hold_" + e, "a hold of %d ticks (more than 65536) with a scan every %d ticks: steps "
                                       "every I(L) to the end, N stays L" % (ticks, d))
        s.init(0, 0x0001)
        c = s.scan(e, 0, 0x0002)
        c = s.hold(e, UP, c + 1, ticks, d)
        s.scan(e, 0, c + 1)

        def long_check(recs, P=P, d=d):
            bad = follows_profile(recs, UP, lambda r: P)
            held = [r for r in recs if r["held"]]
            if held[-1]["N"][1] != len(P):
                bad.append("N at the end: %d, expected L = %d" % (held[-1]["N"][1], len(P)))
            st = steps_of(recs, UP)
            if st[-1][0] - st[0][0] <= 65536:
                bad.append("the hold is not longer than 65536 ticks")
            gaps = {b[0] - a[0] for a, b in zip(st[-200:], st[-199:])}
            want = {-(-P[-1] // d) * d}
            if gaps != want:
                bad.append("steps at the end every %s ticks, expected %s" % (sorted(gaps), sorted(want)))
            return bad
        s.checks += [long_check]
        S.append(s)

    for s in S:
        s.checks.append(check_masks)
    # the scenarios that catch most defects first: the run of a mutant stops
    # at the first difference
    first = ("tap", "hold_std", "hold_acc", "coarse_S", "coarse_A", "switch")
    S.sort(key=lambda s: first.index(s.name) if s.name in first else len(first))
    return S


def random_scenario(seed, n_calls, keys):
    """A seeded random script: keyboard words, steps of the counter (0 to
    65535 ticks), entry points, fetches, now and then KEYB$INIT"""
    DOWN, UP = keys["M2M$KEY_DOWN"], keys["M2M$KEY_UP"]
    r = random.Random(seed)
    s = Scenario("random_%d" % seed, "seeded random script of %d calls, the complete state after every call" % n_calls)
    c = r.randrange(65536)
    held = 0
    e = r.choice("SA")
    s.init(held, c)
    calls = 0
    while calls < n_calls:
        x = r.random()
        if x < 0.05:
            held ^= DOWN
        elif x < 0.10:
            held ^= UP
        elif x < 0.13:
            held ^= 1 << r.randrange(16)
        elif x < 0.14:
            held = 0
        elif x < 0.145:
            held = r.randrange(65536)
        if r.random() < 0.03:
            e = "A" if e == "S" else "S"
        f = r.choice((0, 0, 1, 1, 2, ALL, ALL, ALL))
        y = r.random()
        if y < 0.05:
            d = 0
        elif y < 0.35:
            d = 1
        elif y < 0.55:
            d = r.randint(2, 12)
        elif y < 0.75:
            d = r.randint(13, 45)
        elif y < 0.88:
            d = r.randint(46, 300)
        elif y < 0.95:
            d = r.randint(301, 5000)
        elif y < 0.98:
            d = r.randint(5001, 32767)
        else:
            d = r.randint(32768, 65535)
        if r.random() < 0.004:
            s.init(held, c + d)
            c += d
            calls += 1
        elif r.random() < 0.1:
            n = r.randint(2, 60)
            c = s.run(e, held, c + d, r.choice((1, 1, 2, 3, 5, 10)), n, f)
            calls += n
        else:
            c = s.scan(e, held, c + d, f)
            calls += 1
    s.checks.append(check_masks)
    return s


# ---------------------------------------------------------------------------
# The testbed
# ---------------------------------------------------------------------------
RESTORE = """                MOVE    TB_SR0, R8              ; back to the bank and the stack
                MOVE    @R8, R8                 ; pointer of this routine, also
                AND     0xFF00, R8              ; if the call changed them (the
                AND     0x00FF, SR              ; register check has reported
                OR      R8, SR                  ; that already)
                MOVE    TB_SP0, R8
                MOVE    @R8, SP
                ADD     1, SP"""

STUB = """%(name)s INCRB
                RSUB    TB_SETREGS, 1
                RSUB    %(target)s, 1
                RSUB    TB_CHECK, 1
%(restore)s
                DECRB
                RET
"""

TESTBED = r"""; generated by keyrepeat_test.py - do not edit
;
; Testbed for the key repeat of keyboard.asm: an interpreter of the script at
; TB_DATA (a data file that the emulator loads next to this program). The
; copy of keyboard.asm reads TB_KEYB instead of M2M$KEYBOARD and TB_CYC
; instead of IO$CYC_MID.

#include "%QSYSDEF%"
#include "%QMONDEF%"
#include "%M2MSYSDEF%"

TB_DATA         .EQU    %TB_DATA%

                .ORG    0x8000

                MOVE    S_BEGIN, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                MOVE    S_PSTD, R8              ; the profiles as assembled
                MOVE    KEYB_REP_STD, R9
                RSUB    TB_DUMP, 1
                MOVE    S_PACC, R8
                MOVE    KEYB_REP_ACC, R9
                RSUB    TB_DUMP, 1
                MOVE    TB_PC, R0
                MOVE    TB_DATA, @R0
                MOVE    TB_CALLNO, R0
                MOVE    0, @R0

TB_NEXT         RSUB    TB_ARG, 1               ; R8: next operation
                CMP     %OP_MARK%, R8
                RBRA    TB_MARK, Z
                CMP     %OP_INIT%, R8
                RBRA    TB_INIT, Z
                CMP     %OP_SCAN%, R8
                RBRA    TB_SCAN, Z
                CMP     %OP_RUN%, R8
                RBRA    TB_RUN, Z
                CMP     %OP_END%, R8
                RBRA    TB_END, Z
                MOVE    S_BADOP, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                HALT
TB_END          MOVE    S_DONE, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                HALT

; MARK id: prints == id
TB_MARK         MOVE    S_MARK, R8
                SYSCALL(puts, 1)
                RSUB    TB_ARG, 1
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                RBRA    TB_NEXT, 1

; INIT K C: KEYB$INIT at the keyboard word K and the counter C
TB_INIT         MOVE    TB_KEYB, R0
                RSUB    TB_ARG, 1
                MOVE    R8, @R0
                MOVE    TB_CYC, R0
                RSUB    TB_ARG, 1
                MOVE    R8, @R0
                MOVE    TB_MASK, R0
                MOVE    0, @R0
                MOVE    TB_IGN, R0
                MOVE    0, @R0
                MOVE    0x0049, R8              ; I
                SYSCALL(putc, 1)
                RSUB    TB_PR_IN, 1
                RSUB    TB_CALL_INIT, 1
                RSUB    TB_PR_ST, 1
                MOVE    S_SEP, R8
                SYSCALL(puts, 1)
                RSUB    TB_PR_MASK, 1
                SYSCALL(crlf, 1)
                RBRA    TB_NEXT, 1

; SCAN E K C F: one scan (E = 0: KEYB$SCAN, 1: KEYB$SCAN_ACC) at the keyboard
; word K and the counter C, then F calls of KEYB$GETKEY (0xFFFF: until it
; returns 0, at most 17 calls)
TB_SCAN         RSUB    TB_ARGS, 1
                MOVE    TB_F, R0
                RSUB    TB_ARG, 1
                MOVE    R8, @R0
                RSUB    TB_STEP, 1
                RBRA    TB_NEXT, 1

; RUN E K C D N F: N scans like SCAN at the counter values C, C + D, ...
TB_RUN          RSUB    TB_ARGS, 1
                RSUB    TB_ARG, 1
                MOVE    R8, R1                  ; R1: D
                RSUB    TB_ARG, 1
                MOVE    R8, R2                  ; R2: N
                MOVE    TB_F, R0
                RSUB    TB_ARG, 1
                MOVE    R8, @R0
_TB_RUN_LOOP    RSUB    TB_STEP, 1
                MOVE    TB_CYC, R0
                ADD     R1, @R0
                SUB     1, R2
                RBRA    _TB_RUN_LOOP, !Z
                RBRA    TB_NEXT, 1

; reads E, K and C of the script into TB_E, TB_KEYB and TB_CYC
TB_ARGS         INCRB
                MOVE    TB_E, R0
                RSUB    TB_ARG, 1
                MOVE    R8, @R0
                MOVE    TB_KEYB, R0
                RSUB    TB_ARG, 1
                MOVE    R8, @R0
                MOVE    TB_CYC, R0
                RSUB    TB_ARG, 1
                MOVE    R8, @R0
                DECRB
                RET

; R8: the next word of the script
TB_ARG          INCRB
                MOVE    TB_PC, R0
                MOVE    @R0, R1
                MOVE    @R1++, R8
                MOVE    R1, @R0
                DECRB
                RET

; one scan and its fetches, prints the trace line
TB_STEP         INCRB
                MOVE    TB_MASK, R0
                MOVE    0, @R0
                MOVE    TB_IGN, R0
                MOVE    0, @R0
                MOVE    0x0053, R8              ; S
                MOVE    TB_E, R0
                CMP     0, @R0
                RBRA    _TB_STEP_E, Z
                MOVE    0x0041, R8              ; A
_TB_STEP_E      SYSCALL(putc, 1)
                RSUB    TB_PR_IN, 1
                MOVE    TB_E, R0
                CMP     0, @R0
                RBRA    _TB_STEP_ACC, !Z
                RSUB    TB_CALL_STD, 1
                RBRA    _TB_STEP_ST, 1
_TB_STEP_ACC    RSUB    TB_CALL_ACC, 1
_TB_STEP_ST     RSUB    TB_PR_ST, 1
                MOVE    S_SEP, R8
                SYSCALL(puts, 1)
                MOVE    TB_IGN, R0              ; KEYB$GETKEY returns R8
                MOVE    0x0100, @R0
                MOVE    TB_F, R0
                MOVE    @R0, R1                 ; R1: fetches
                CMP     0, R1
                RBRA    _TB_STEP_FE, Z
                MOVE    R1, R2                  ; R2: calls left
                CMP     0xFFFF, R1
                RBRA    _TB_STEP_FL, !Z
                MOVE    17, R2
_TB_STEP_FL     RSUB    TB_CALL_GK, 1
                MOVE    TB_R8, R3
                MOVE    @R3, R3                 ; R3: the key
                MOVE    R3, R8
                RSUB    TB_HEX, 1
                CMP     0xFFFF, R1
                RBRA    _TB_STEP_FC, !Z
                CMP     0, R3                   ; until 0
                RBRA    _TB_STEP_FE, Z
_TB_STEP_FC     SUB     1, R2
                RBRA    _TB_STEP_FL, !Z
                CMP     0xFFFF, R1
                RBRA    _TB_STEP_FE, !Z
                MOVE    S_LIMIT, R8             ; 17 calls and still a key
                SYSCALL(puts, 1)
_TB_STEP_FE     MOVE    S_SEP, R8
                SYSCALL(puts, 1)
                RSUB    TB_PR_MASK, 1
                SYSCALL(crlf, 1)
                DECRB
                RET

; the calls of the routines under test
%STUBS%

; Sets R0 to R12 and R0 to R7 of the bank two above to the patterns
; TB_BASE + n x 0x1111 (n = 0 to 12, then 13 to 20), with TB_BASE = TB_CALLNO
; x 0x0101; keeps SP and SR in TB_SP0 and TB_SR0
TB_SETREGS      MOVE    TB_SP0, R0
                MOVE    SP, @R0
                MOVE    TB_SR0, R0
                MOVE    SR, @R0
                MOVE    TB_CALLNO, R0
                ADD     1, @R0
                MOVE    @R0, R8
                MOVE    R8, R9
                AND     0xFFFD, SR              ; clear X: shift in 0
                SHL     8, R9
                ADD     R9, R8                  ; R8: TB_BASE
                MOVE    TB_BASE, R0
                MOVE    R8, @R0
                MOVE    R8, R9
                ADD     0xDDDD, R9              ; R9: pattern 13
                INCRB
                INCRB
                MOVE    R9, R0
                ADD     0x1111, R9
                MOVE    R9, R1
                ADD     0x1111, R9
                MOVE    R9, R2
                ADD     0x1111, R9
                MOVE    R9, R3
                ADD     0x1111, R9
                MOVE    R9, R4
                ADD     0x1111, R9
                MOVE    R9, R5
                ADD     0x1111, R9
                MOVE    R9, R6
                ADD     0x1111, R9
                MOVE    R9, R7
                DECRB
                DECRB
                MOVE    R8, R0
                ADD     0x1111, R8
                MOVE    R8, R1
                ADD     0x1111, R8
                MOVE    R8, R2
                ADD     0x1111, R8
                MOVE    R8, R3
                ADD     0x1111, R8
                MOVE    R8, R4
                ADD     0x1111, R8
                MOVE    R8, R5
                ADD     0x1111, R8
                MOVE    R8, R6
                ADD     0x1111, R8
                MOVE    R8, R7
                ADD     0x1111, R8
                MOVE    R8, R9
                ADD     0x1111, R9
                MOVE    R9, R10
                ADD     0x1111, R10
                MOVE    R10, R11
                ADD     0x1111, R11
                MOVE    R11, R12
                ADD     0x1111, R12
                RET

; Compares the registers with the patterns of TB_SETREGS and ORs the
; differences into TB_MASK: bit n for Rn (n = 0 to 12), bit 13 stack pointer,
; bit 14 register bank, bit 15 a register of the bank two above; the bits of
; TB_IGN do not count. Keeps R8 in TB_R8.
TB_CHECK        MOVE    SR, @--SP
                MOVE    R12, @--SP
                MOVE    R11, @--SP
                MOVE    R10, @--SP
                MOVE    R9, @--SP
                MOVE    R8, @--SP
                MOVE    R7, @--SP
                MOVE    R6, @--SP
                MOVE    R5, @--SP
                MOVE    R4, @--SP
                MOVE    R3, @--SP
                MOVE    R2, @--SP
                MOVE    R1, @--SP
                MOVE    R0, @--SP
                MOVE    TB_R8, R0
                MOVE    R8, @R0
                MOVE    SP, R0                  ; R0: the saved R0 to R12, SR
                MOVE    TB_BASE, R2
                MOVE    @R2, R2                 ; R2: pattern of R0
                XOR     R1, R1                  ; R1: differences
                MOVE    1, R3                   ; R3: bit of the register
                MOVE    13, R4
_TB_CHK_REG     CMP     @R0++, R2
                RBRA    _TB_CHK_REG_OK, Z
                OR      R3, R1
_TB_CHK_REG_OK  ADD     0x1111, R2
                AND     0xFFFD, SR
                SHL     1, R3
                SUB     1, R4
                RBRA    _TB_CHK_REG, !Z
                MOVE    SP, R4                  ; stack pointer
                ADD     14, R4
                MOVE    TB_SP0, R5
                CMP     @R5, R4
                RBRA    _TB_CHK_SP_OK, Z
                OR      0x2000, R1
_TB_CHK_SP_OK   MOVE    @R0, R4                 ; register bank
                MOVE    TB_SR0, R5
                XOR     @R5, R4
                AND     0xFF00, R4
                RBRA    _TB_CHK_BK_OK, Z
                OR      0x4000, R1
_TB_CHK_BK_OK   MOVE    R1, R9                  ; R9: differences
                MOVE    R2, R10                 ; R10: pattern 13
                MOVE    TB_SR0, R5
                MOVE    @R5, R11
                AND     0xFF00, R11
                ADD     0x0200, R11             ; R11: the bank two above
                MOVE    SR, R12                 ; R12: SR of this routine
                AND     0x00FF, SR
                OR      R11, SR
                CMP     R0, R10
                RBRA    _TB_CHK_B2_X, !Z
                ADD     0x1111, R10
                CMP     R1, R10
                RBRA    _TB_CHK_B2_X, !Z
                ADD     0x1111, R10
                CMP     R2, R10
                RBRA    _TB_CHK_B2_X, !Z
                ADD     0x1111, R10
                CMP     R3, R10
                RBRA    _TB_CHK_B2_X, !Z
                ADD     0x1111, R10
                CMP     R4, R10
                RBRA    _TB_CHK_B2_X, !Z
                ADD     0x1111, R10
                CMP     R5, R10
                RBRA    _TB_CHK_B2_X, !Z
                ADD     0x1111, R10
                CMP     R6, R10
                RBRA    _TB_CHK_B2_X, !Z
                ADD     0x1111, R10
                CMP     R7, R10
                RBRA    _TB_CHK_B2_OK, Z
_TB_CHK_B2_X    OR      0x8000, R9
_TB_CHK_B2_OK   MOVE    R12, SR                 ; back to the bank of this routine
                MOVE    TB_IGN, R5
                MOVE    @R5, R5
                NOT     R5, R5
                AND     R5, R9
                MOVE    TB_MASK, R5
                OR      R9, @R5
                ADD     14, SP
                RET

; prints the keyboard word and the counter
TB_PR_IN        INCRB
                MOVE    TB_KEYB, R0
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                MOVE    TB_CYC, R0
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                DECRB
                RET

; prints the variables of keyboard_vars.asm
TB_PR_ST        INCRB
                MOVE    KEYB_PRESSED, R0
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                MOVE    KEYB_NEWKEYS, R0
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                MOVE    KEYB_CDN_T, R0
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                MOVE    KEYB_CDN_N, R0
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                MOVE    KEYB_CUP_T, R0
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                MOVE    KEYB_CUP_N, R0
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                DECRB
                RET

TB_PR_MASK      INCRB
                MOVE    TB_MASK, R0
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                DECRB
                RET

; prints a blank and R8 as four hex digits
TB_HEX          INCRB
                MOVE    R8, R0
                MOVE    0x0020, R8
                SYSCALL(putc, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                DECRB
                RET

; prints the string R8 and the table R9 (its first word and as many words as
; that first word says, at most 300)
TB_DUMP         INCRB
                SYSCALL(puts, 1)
                MOVE    R9, R0
                MOVE    @R0, R1
                ADD     1, R1
                MOVE    300, R2
                CMP     0, R1
                RBRA    _TB_DUMP_CAP, Z
                CMP     R1, R2
                RBRA    _TB_DUMP_L, !N
_TB_DUMP_CAP    MOVE    R2, R1
_TB_DUMP_L      MOVE    @R0++, R8
                RSUB    TB_HEX, 1
                SUB     1, R1
                RBRA    _TB_DUMP_L, !Z
                SYSCALL(crlf, 1)
                DECRB
                RET

S_BEGIN         .ASCII_W "== BEGIN =="
S_DONE          .ASCII_W "DONE"
S_MARK          .ASCII_W "=="
S_SEP           .ASCII_W " :"
S_LIMIT         .ASCII_W " !"
S_BADOP         .ASCII_W "UNKNOWN OPERATION"
S_PSTD          .ASCII_W "PSTD"
S_PACC          .ASCII_W "PACC"

TB_PC           .BLOCK  1                       ; next word of the script
TB_E            .BLOCK  1                       ; entry point of the scan
TB_F            .BLOCK  1                       ; fetches after the scan
TB_KEYB         .BLOCK  1                       ; replaces M2M$KEYBOARD
TB_CYC          .BLOCK  1                       ; replaces IO$CYC_MID
TB_MASK         .BLOCK  1                       ; register differences
TB_IGN          .BLOCK  1                       ; registers that do not count
TB_R8           .BLOCK  1                       ; R8 after the call
TB_SP0          .BLOCK  1
TB_SR0          .BLOCK  1
TB_CALLNO       .BLOCK  1
TB_BASE         .BLOCK  1

; the copy of keyboard.asm and the real variables
#include "keyboard_copy.asm"
#include "%KEYB_VARS%"

TB_PROGRAM_END  .BLOCK  1
"""


def testbed_source():
    stubs = "\n".join(STUB % {"name": "%-15s" % n, "target": t, "restore": RESTORE}
                      for n, t in (("TB_CALL_INIT", "KEYB$INIT"), ("TB_CALL_STD", "KEYB$SCAN"),
                                   ("TB_CALL_ACC", "KEYB$SCAN_ACC"), ("TB_CALL_GK", "KEYB$GETKEY")))
    src = TESTBED
    for k, v in (("%QSYSDEF%", QSYSDEF), ("%QMONDEF%", QMONDEF), ("%M2MSYSDEF%", M2MSYSDEF),
                 ("%KEYB_VARS%", KEYB_VARS), ("%TB_DATA%", "0x%04X" % TB_DATA), ("%STUBS%", stubs),
                 ("%OP_END%", str(OP_END)), ("%OP_MARK%", str(OP_MARK)), ("%OP_INIT%", str(OP_INIT)),
                 ("%OP_SCAN%", str(OP_SCAN)), ("%OP_RUN%", str(OP_RUN))):
        src = src.replace(k, v)
    return src


class Work:
    """The work folder: assembles a testbed with a given copy of keyboard.asm
    and runs data files"""

    def __init__(self, path):
        self.path = path
        b = os.path.join(path, "bin")
        os.makedirs(b)
        for tool in ("pbcopy", "xclip"):             # the asm wrapper pipes into the clipboard
            p = os.path.join(b, tool)
            open(p, "w").write("#!/bin/sh\ncat > /dev/null\n")
            os.chmod(p, 0o755)
        self.env = dict(os.environ, PATH=b + os.pathsep + os.environ.get("PATH", ""), QNICE_ASM_NO_ROM="1",
                        LC_ALL="C")

    def assemble(self, kb_copy, name):
        open(os.path.join(self.path, "keyboard_copy.asm"), "w").write(kb_copy)
        open(os.path.join(self.path, name + ".asm"), "w").write(testbed_source())
        out = os.path.join(self.path, name + ".out")
        if os.path.exists(out):
            os.remove(out)
        r = subprocess.run([ASM, name + ".asm"], cwd=self.path, capture_output=True, text=True,
                           timeout=120, env=self.env)
        if not os.path.exists(out) or "rror" in r.stdout + r.stderr:
            return None, "assembly failed: " + (r.stdout + r.stderr)[-2000:]
        top = max(int(l.split()[0], 16) for l in open(out) if l.strip())
        if top >= TB_DATA:
            sys.exit("ERROR: the testbed reaches 0x%04X, above TB_DATA 0x%04X" % (top, TB_DATA))
        return out, ""

    def data_file(self, words, name):
        p = os.path.join(self.path, name)
        with open(p, "w") as f:
            for i, w in enumerate(words):
                f.write("0x%04X 0x%04X\n" % (TB_DATA + i, w & 0xFFFF))
        return p

    def run(self, prog, data, exp, keep_name=None, stop_early=True, timeout=120):
        """Runs the emulator and compares its trace with exp line by line.
        Returns (lines read, None) or (lines read, description of the first
        difference); stops the emulator at the first difference if
        stop_early."""
        p = subprocess.Popen([EMU, "-b", "0x8000", MON, prog, data], stdin=subprocess.DEVNULL,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        timer = threading.Timer(timeout, p.kill)
        timer.start()
        got, diff, started = [], None, False
        try:
            for raw in p.stdout:
                l = raw.replace("\r", "").rstrip()
                if not started:
                    started = l == "== BEGIN =="
                    continue
                if not l:
                    continue
                i = len(got)
                got.append(l)
                e = exp[i] if i < len(exp) else "<end of the expected trace>"
                if diff is None and l.upper() != e.upper():
                    diff = (i, l, e)
                    if stop_early:
                        break
                if l == "DONE":
                    break
        finally:
            timer.cancel()
            p.kill()
            p.wait()
        if keep_name:
            open(os.path.join(self.path, keep_name), "w").write("\n".join(got) + "\n")
        if diff is None and (not got or got[-1] != "DONE"):
            diff = (len(got), "<end of the output>", exp[len(got)] if len(got) < len(exp) else "?")
        return got, diff


def describe(diff, exp, names):
    i, g, e = diff
    scn = "?"
    for l in exp[:i + 1]:
        if l.startswith("== "):
            scn = names.get(int(l[3:], 16), "?")
    return "scenario %s, trace line %d:\n      got:      %s\n      expected: %s" % (scn, i + 1, g, e)


def pack(scns, header):
    """Packs the scenarios into runs whose scripts fit into the data area.
    Returns [(words, expected lines, [scenario indices])]."""
    cap = TB_DATA_END - TB_DATA
    runs, cur = [], None
    for k, s in enumerate(scns):
        w = [OP_MARK, k] + s.words()
        if len(w) + 1 > cap:
            sys.exit("ERROR: the script of scenario %s does not fit into the data area" % s.name)
        if cur is None or len(cur[0]) + len(w) + 1 > cap:
            cur = ([], list(header), [])
            runs.append(cur)
        cur[0].extend(w)
        cur[2].append(k)
    for words, exp, ks in runs:
        words.append(OP_END)
    return runs


# ---------------------------------------------------------------------------
# 5. Mutants
# ---------------------------------------------------------------------------
I = "\n" + " " * 16      # a new line of code, indented like keyboard.asm


def sub(*pairs):
    """A mutant replaces the only match of each regular expression (in the
    code of the copy, comments included) by its replacement"""
    def mutate(text):
        for pattern, repl in pairs:
            text, n = re.subn(pattern, repl, text, flags=re.M)
            if n != 1:
                return None
        return text
    return mutate


def ins(c):
    """the regular expression of a whole line with the instruction c (group 1:
    its label, if any, and the indentation)"""
    return r"^((?:[A-Za-z_$][\w$]*)?[ \t]+)" + re.escape(c).replace(r"\ ", r"\s+") + r"[^\n]*$"


# the scanner ends with the DECRB that follows its second call of the helper
SCAN_END = r"(RSUB[ \t]+_KEYB_TYPEMATIC, 1[^\n]*\n(?:[ \t]*\n)*)([ \t]+DECRB[^\n]*\n)"


# Equivalent mutants, which no test can catch because the code behaves the
# same with them (listed so that they are not reported as gaps):
#   * the key-down path without its RET: it falls into the interval test with
#     R1 = 0 (the N that it read), so R1 points to the length word L of the
#     profile, e = 0 and L > 0: no step, nothing else changes
#   * the clamp for N >= L instead of N > L: for N = L it loads L again
#   * cursor up handled before cursor down: the two keys share no state
#   * the comparison of the new interval number with L by the signed V flag
#     instead of N: both numbers are below 0x8000
#   * T = C written as MOVE TB_CYC (a second read of the counter) instead of
#     ADD R3, @R5: the counter does not move during a call in the testbed
#     (and on the hardware the difference is at most one tick)
MUTANTS = [
    # the interval test
    ("interval_test_inverted", sub((ins("RBRA _KEYB_TYPEM_RET, N"), r"\1RBRA    _KEYB_TYPEM_RET, !N"))),
    ("step_one_tick_late", sub((ins("CMP @R1, R3"), r"\1CMP     R3, @R1"),
                               (ins("RBRA _KEYB_TYPEM_RET, N"), r"\1RBRA    _KEYB_TYPEM_RET, !N"))),
    ("step_one_tick_early", sub((ins("CMP @R1, R3"), r"\1ADD     1, R3" + I + "CMP     @R1, R3"),
                                (ins("RBRA _KEYB_TYPEM_RET, N"), r"\1RBRA    _KEYB_TYPEM_RET, N" + I + "SUB     1, R3"))),
    ("signed_comparison", sub((ins("RBRA _KEYB_TYPEM_RET, N"), r"\1RBRA    _KEYB_TYPEM_RET, V"))),
    ("difference_reversed", sub((ins("SUB @R5, R3"), r"\1MOVE    @R5, R1" + I + "SUB     R3, R1" + I
                                 + "MOVE    R1, R3" + I + "MOVE    R7, R1" + I + "ADD     @R6, R1"))),
    # the time stamp
    ("stamp_not_updated", sub((ins("ADD R3, @R5"), r""))),
    ("stamp_plus_interval", sub((ins("ADD R3, @R5"), r"\1ADD     @R1, @R5"))),
    ("stamp_on_every_scan", sub((ins("ADD R3, @R5"), r""),
                                (ins("SUB @R5, R3"), r"\1SUB     @R5, R3" + I + "ADD     R3, @R5"))),
    ("stamp_not_set_at_press", sub((ins("MOVE R3, @R5"), r""))),
    ("first_interval_one_late", sub((ins("MOVE R3, @R5"), r"\1ADD     1, R3" + I + "MOVE    R3, @R5"))),
    ("first_interval_is_i2", sub((ins("MOVE 1, @R6"), r"\1MOVE    2, @R6"))),
    # the interval number
    ("n_not_advanced", sub((ins("ADD 1, @R6"), r""))),
    ("n_past_the_end", sub((ins("CMP @R7, @R6"), r""), (ins("RBRA _KEYB_TYPEM_RET, !N"), r""))),
    ("n_one_past_the_end", sub((ins("CMP @R7, @R6"), r"\1CMP     @R6, @R7"),
                               (ins("RBRA _KEYB_TYPEM_RET, !N"), r"\1RBRA    _KEYB_TYPEM_RET, N"))),
    ("n_not_cleared_on_release", sub((ins("MOVE 0, @R6"), r""))),
    ("no_clamp", sub((ins("CMP R1, @R7"), r"\1RBRA    _KEYB_TYPEM_I, 1"))),
    ("clamp_to_l_minus_1", sub((ins("MOVE @R7, R1"), r"\1MOVE    @R7, R1" + I + "SUB     1, R1"))),
    # keys, bits, profiles
    ("state_of_wrong_key", sub((ins("MOVE KEYB_CUP_T, R5"), r"\1MOVE    KEYB_CDN_T, R5"))),
    ("wrong_key_bit", sub((ins("MOVE M2M$KEY_UP, R4"), r"\1MOVE    M2M$KEY_LEFT, R4"))),
    ("newkey_not_set", sub((ins("OR R4, @R2"), r""))),
    ("profiles_swapped", sub((ins("MOVE KEYB_REP_STD, R7"), r"\1MOVE    KEYB_REP_TMP, R7"),
                             (ins("MOVE KEYB_REP_ACC, R7"), r"\1MOVE    KEYB_REP_STD, R7"),
                             (ins("MOVE KEYB_REP_TMP, R7"), r"\1MOVE    KEYB_REP_ACC, R7"))),
    ("acc_uses_std", sub((ins("MOVE KEYB_REP_ACC, R7"), r"\1MOVE    KEYB_REP_STD, R7"))),
    # the part of the scanner that the change kept
    ("pressed_not_stored", sub((ins("MOVE R0, @R1"), r""))),
    ("getkey_does_not_clear", sub((ins("AND R2, @R1"), r""))),
    # the register contract
    ("r8_clobbered", sub((r"^(_KEYB_SCAN[ \t]+)(MOVE[^\n]*)$", r"\1MOVE    0, R8" + I + r"\2"))),
    ("bank_not_restored", sub((SCAN_END, r"\1"))),
    ("caller_bank_used", sub((r"^(KEYB\$SCAN[ \t]+)INCRB", r"\1MOVE    R0, R0"),
                             (r"^(KEYB\$SCAN_ACC[ \t]+)INCRB", r"\1MOVE    R0, R0"), (SCAN_END, r"\1"))),
    ("touches_next_bank", sub((SCAN_END, r"\1" + " " * 16 + "INCRB" + I + "MOVE    0, R3" + I + "DECRB\n" + r"\2"))),
]


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
def main():
    args = sys.argv[1:]
    keep, no_mut = "--keep" in args, "--no-mutants" in args
    for tool in (ASM, EMU, MON):
        if not os.path.exists(tool):
            sys.exit("missing %s: build the tools of QNICE first, see README.md" % tool)

    src = open(KEYBOARD).read()
    std_words, acc_words = read_profile(src, "KEYB_REP_STD"), read_profile(src, "KEYB_REP_ACC")
    keys = key_bits()
    check_profiles(std_words, acc_words)
    check_callers()

    prof = {"S": std_words[1:], "A": acc_words[1:]}
    kb = rewired_copy(src)
    scns = scenarios(prof, keys) + [random_scenario(seed, 2000, keys) for seed in (1, 2, 3)]
    names = {k: s.name for k, s in enumerate(scns)}

    model = Model(prof, (keys["M2M$KEY_DOWN"], keys["M2M$KEY_UP"]))
    header = ["PSTD " + " ".join(h(w) for w in std_words), "PACC " + " ".join(h(w) for w in acc_words)]
    runs = pack(scns, header)
    per_scn = {}
    for words, exp, ks in runs:
        for k in ks:
            lines = model_lines(model, scns[k])
            per_scn[k] = lines
            exp += ["== " + h(k)] + lines
        exp.append("DONE")
    calls = sum(len(v) for v in per_scn.values())

    work = Work(tempfile.mkdtemp(prefix="keyrepeat_test."))
    try:
        data = [work.data_file(words, "run%d.dat.out" % n) for n, (words, _, _) in enumerate(runs)]
        for n, (_, exp, _) in enumerate(runs):
            open(os.path.join(work.path, "run%d.exp" % n), "w").write("\n".join(exp) + "\n")
        prog, err = work.assemble(kb, "keyrepeat_tb")
        if prog is None:
            fail("real code: " + err)
        else:
            got_all = []
            for n, (words, exp, ks) in enumerate(runs):
                got, diff = work.run(prog, data[n], exp, keep_name="run%d.got" % n, stop_early=False)
                if diff:
                    fail("real code, run %d: %s" % (n, describe(diff, exp, names)))
                    break
                got_all.append((got, ks))
            else:
                ok("real code: %d calls in %d scenarios (%d emulator run%s) match the model line by line, "
                   "register contract kept, profiles as assembled equal the tables of the source"
                   % (calls, len(scns), len(runs), "" if len(runs) == 1 else "s"))
                # the checks of each scenario on the trace of the real code
                for got, ks in got_all:
                    cur, recs = None, {}
                    for l in got:
                        if l.startswith("== "):
                            cur = int(l[3:], 16)
                            recs[cur] = []
                        elif cur is not None and l[:1] in "ISA" and l != "DONE":
                            recs[cur].append(parse(l))
                    for k in ks:
                        s = scns[k]
                        bad = []
                        for chk in s.checks:
                            bad += chk(recs[k])
                        if bad:
                            fail("scenario %s (%s): %s" % (s.name, s.what, "; ".join(bad[:3])))
                        else:
                            ok("scenario %-16s %5d calls: %s" % (s.name, len(recs[k]), s.what))
                coverage(scns, got_all, keys)

        if not no_mut and prog is not None:
            caught = 0
            for name, mutate in MUTANTS:
                mkb = mutate(kb)
                if mkb is None:
                    fail("mutant %s: its pattern is not found exactly once: adapt the mutant" % name)
                    continue
                mprog, err = work.assemble(mkb, "keyrepeat_mut")
                if mprog is None:
                    fail("mutant %s does not assemble: %s" % (name, err))
                    continue
                where = None
                for n, (words, exp, ks) in enumerate(runs):
                    got, diff = work.run(mprog, data[n], exp, timeout=60)
                    if diff:
                        where = describe(diff, exp, names).replace("\n", " ")
                        break
                if where:
                    caught += 1
                    print("PASS: mutant %-26s caught: %s" % (name, re.sub(r"\s+", " ", where)[:150]))
                else:
                    fail("mutant %s not caught" % name)
            if caught == len(MUTANTS):
                ok("all %d mutants caught" % len(MUTANTS))
    finally:
        if keep:
            print("work folder: %s" % work.path)
        else:
            shutil.rmtree(work.path, ignore_errors=True)
    print("RESULT: PASS" if not FAILS else "RESULT: FAIL (%d)" % len(FAILS))
    return 1 if FAILS else 0


def coverage(scns, got_all, keys):
    """A summary of what the random scripts reached"""
    DOWN, UP = keys["M2M$KEY_DOWN"], keys["M2M$KEY_UP"]
    st = dict(calls=0, repeats=0, wraps=0, switches=0, inits=0, big=0, maxn=0)
    for got, ks in got_all:
        cur, prev = None, None
        for l in got:
            if l.startswith("== "):
                cur, prev = int(l[3:], 16), None
                continue
            if cur is None or not scns[cur].name.startswith("random") or l[:1] not in "ISA":
                continue
            r = parse(l)
            st["calls"] += 1
            if r["kind"] == "I":
                st["inits"] += 1
            elif prev is not None and prev["kind"] != "I":
                for j, k in enumerate((DOWN, UP)):
                    if prev["N"][j] and r["N"][j] and r["T"][j] != prev["T"][j]:
                        st["repeats"] += 1
                        if r["T"][j] < prev["T"][j]:
                            st["wraps"] += 1
                        if (r["C"] - prev["C"]) & 0xFFFF >= 32768:
                            st["big"] += 1
                    if prev["N"][j] > 2 and r["N"][j] and r["kind"] != prev["kind"]:
                        st["switches"] += 1
                st["maxn"] = max(st["maxn"], *r["N"])
            prev = r
    print("INFO: random scripts: %(calls)d calls, %(repeats)d repeats, %(wraps)d of them across the wrap of the "
          "counter, %(big)d after a gap of 32768 ticks or more, %(switches)d changes of the entry point with N > 2, "
          "%(inits)d KEYB$INIT, largest N %(maxn)d" % st)


if __name__ == "__main__":
    sys.exit(main())
