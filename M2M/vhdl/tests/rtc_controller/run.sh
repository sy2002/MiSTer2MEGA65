#!/usr/bin/env bash
# --------------------------------------------------------------------------------------------------
# MiSTer2MEGA65 Framework
#
# Bench: the running clock of rtc_controller.vhd and the flag that announces a new time, see
# tb_rtc_controller.vhd
#
# The current rtc_controller.vhd has to pass with the clock chips of all boards. Then the bench runs
# with broken copies of the file and has to find the defect each time: this proves that it sees what
# it is made for.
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

python3 - "$i2c/rtc_controller.vhd" "$work" <<'PYTHON' || fail "rtc_controller.vhd does not look as expected"
import os, sys

source, work = sys.argv[1:]
text = open(source, encoding="utf-8").read()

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
}
for name, (old, new) in copies.items():
    if old and text.count(old) != 1:
        sys.exit("found %d times, not once: %s" % (text.count(old), old))
    os.mkdir(os.path.join(work, name))
    with open(os.path.join(work, name, "rtc_controller.vhd"), "w", encoding="utf-8") as f:
        f.write(text.replace(old, new) if old else text)
PYTHON

# build <copy>
build() {
   # shellcheck disable=SC2086
   ( cd "$work/$1" &&
     "$ghdl" -a $flags "$i2c/rtc_master.vhd" rtc_controller.vhd "$here/tb_rtc_controller.vhd" &&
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
   simulate current $run || { sed 's/.*:(/(/' "$work/current/log" | tail -15; fail "rtc_controller.vhd with $run"; }
   echo "${run%% *}: $(sed -n 's/.*tb_rtc_controller: \(.* midnights.*\)/\1/p' "$work/current/log")"
done

for copy in always31 from0 noleapyear tensdigit flipatnight noflip; do
   build $copy
   simulate $copy MEGA65_R6 0 12 && fail "the bench does not find the defect of the copy '$copy'"
   first=$(sed -n 's/.*(report warning): //p' "$work/$copy/log" | head -1)
   [ -n "$first" ] || { sed 's/.*:(/(/' "$work/$copy/log" | tail -15; fail "the copy '$copy' ends without a message"; }
   echo "broken copy $copy: $first"
done

echo "RESULT: PASS"
