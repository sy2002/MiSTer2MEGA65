#!/usr/bin/env bash
# --------------------------------------------------------------------------------------------------
# MiSTer2MEGA65 Framework
#
# Bench: the running clock of rtc_controller.vhd, the flag that announces a new time, and the
# commands of rtc_master.vhd for the clock chip, see tb_rtc_controller.vhd
#
# The current files have to pass with the clock chips of all boards. Then the bench runs with broken
# copies of them and has to find the defect each time: this proves that it sees what it is made for.
#
# Ends with "RESULT: PASS" (exit status 0) or "RESULT: FAIL ..." (exit status 1).
# Needs GHDL ($GHDL or ghdl on the path) and Python 3.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
# --------------------------------------------------------------------------------------------------

set -u
here=$(cd "$(dirname "$0")" && pwd)
i2c=$(cd "$here/../../i2c" && pwd)
ghdl=${GHDL:-ghdl}
flags="--std=08 -frelaxed"

fail() { echo "RESULT: FAIL $1"; exit 1; }

command -v "$ghdl" > /dev/null || fail "GHDL not found"
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-rtc-controller.XXXXXX") || fail "no build folder"
trap 'rm -rf -- "$work"' EXIT

python3 - "$i2c" "$work" <<'PYTHON' || fail "a source file does not look as expected"
import os, sys

i2c, work = sys.argv[1:]
files = ("rtc_controller.vhd", "rtc_master.vhd")

flip = "rtc_internal(64) <= not rtc_internal(64);"
weekday = "rtc_internal(63 downto 56) <= (rtc_internal(63 downto 56) + 1) mod 7;"
copies = {
    "current":       ("", ""),
    "always31":      ("highest := last_day(rtc_internal(47 downto 40), rtc_internal(55 downto 48));", "null;"),
    "from0":         ('X"00_01_01_00_00_00_00"', 'X"00_00_00_00_00_00_00"'),
    "noleapyear":    ('return X"29";', 'return X"28";'),
    "tensdigit":     ("year(1) = year(4)", "year(1) = '0'"),
    "flipatnight":   (weekday, weekday + " " + flip),
    "noflip":        (flip, "null;"),
    "writeagain":    ("write           <= '0';", "null;"),
    "midnight":      ("arg(63 downto 56) & arg(31 downto 0) & X\"00\";", "arg(63 downto 56) & X\"0000000000\";"),
    "midnight_r3":   ("arg(63 downto 8) & X\"00\") or", "arg(63 downto 32) & X\"00000000\") or"),
    "12am_r3":       ("when X\"12\"         => hours := X\"00\";", "when X\"12\"         => null;"),
    "evening_r3":    ("X\"18\"", "X\"12\""),
}
for name, (old, new) in copies.items():
    os.mkdir(os.path.join(work, name))
    found = 0
    for file in files:
        with open(os.path.join(i2c, file), encoding="utf-8") as f:
            text = f.read()
        if old:
            found += text.count(old)
            text = text.replace(old, new)
        with open(os.path.join(work, name, file), "w", encoding="utf-8") as f:
            f.write(text)
    if old and found != 1:
        sys.exit("found %d times, not once: %s" % (found, old))
PYTHON

# build <copy>
build() {
   # shellcheck disable=SC2086
   ( cd "$work/$1" &&
     "$ghdl" -a $flags rtc_master.vhd rtc_controller.vhd "$here/tb_rtc_controller.vhd" &&
     "$ghdl" -e $flags tb_rtc_controller ) > "$work/$1/log" 2>&1 ||
      { tail -20 "$work/$1/log"; fail "$1 does not compile"; }
}

# simulate <copy> <board> <hours> <years>
simulate() {
   # shellcheck disable=SC2086
   ( cd "$work/$1" && "$ghdl" -r $flags tb_rtc_controller -gG_BOARD="$2" -gG_HOURS="$3" -gG_YEARS="$4" \
        --ieee-asserts=disable-at-0 ) > "$work/$1/log" 2>&1
   grep -q "tb_rtc_controller: done" "$work/$1/log"
}

build current
for run in "MEGA65_R6 2 100" "MEGA65_R3 0 1"; do
   # shellcheck disable=SC2086
   simulate current $run || { sed 's/.*:(/(/' "$work/current/log" | tail -15; fail "the current files with $run"; }
   echo "${run%% *}: $(sed -n 's/.*tb_rtc_controller: \(.* midnights.*\)/\1/p' "$work/current/log")"
done

for copy in always31 from0 noleapyear tensdigit flipatnight noflip writeagain \
            midnight midnight_r3 12am_r3 evening_r3; do
   case $copy in *_r3) board=MEGA65_R3 ;; *) board=MEGA65_R6 ;; esac
   build $copy
   simulate $copy $board 0 12 && fail "the bench does not find the defect of the copy '$copy'"
   first=$(sed -n 's/.*(report warning): //p' "$work/$copy/log" | head -1)
   [ -n "$first" ] || { sed 's/.*:(/(/' "$work/$copy/log" | tail -15; fail "the copy '$copy' ends without a message"; }
   echo "broken copy $copy: $first"
done

echo "RESULT: PASS"
