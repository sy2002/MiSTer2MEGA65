#!/usr/bin/env bash
# Test of reset_manager.vhd: short and long presses of the reset button, unsaved data, power-on.
#
# reset_manager_test.vhd says what the parts check. reset_manager_ref.vhd is the file of M2M V2.0.1.
# The power-on reset relies on registers without an initial value, which start at 0 in the FPGA. So the
# script also makes copies of the files in which they have this value.
#
# Needs GHDL ($GHDL or ghdl on the path) and Python 3. Runs for a few seconds.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3

set -u
here=$(cd "$(dirname "$0")" && pwd)
m2m=$(cd "$here/../.." && pwd)
ghdl=${GHDL:-ghdl}
flags="--std=08 -frelaxed"
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-resets.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}

# build <folder> <files>
build() {
   mkdir -p "$work/$1" && cd "$work/$1" || exit 1
   shift
   # shellcheck disable=SC2086
   { "$ghdl" -a $flags "$@" "$here/reset_manager_test.vhd" && "$ghdl" -e $flags reset_manager_test; } > log 2>&1 ||
      { head -20 log; fail "analysis"; }
}

# part <folder> <name> [generics]
part() {
   echo "$*" | sed 's/-gG_//g'
   cd "$work/$1" || exit 1
   local name=$2
   shift 2
   "$ghdl" -r --std=08 -frelaxed reset_manager_test -gG_PART="$name" "$@" > log 2>&1
   grep -q "reset_manager_test: done" log ||
      { sed -n -E 's/.*\((report note|report error)\): /   /p; /:error: /p' log | head -20; fail "$name"; }
}

command -v "$ghdl" > /dev/null || fail "GHDL not found"

build simulation "$m2m/debounce.vhd" "$m2m/reset_manager.vhd" "$here/reset_manager_ref.vhd"
for start in 0 1; do
   mkdir -p "$work/fpga$start"
   python3 - "$start" "$work/fpga$start" "$m2m/debounce.vhd" "$m2m/reset_manager.vhd" "$here/reset_manager_ref.vhd" <<'PYTHON' || fail "start values"
import os, re, sys
held, folder = sys.argv[1:3]
for path in sys.argv[3:]:
    text = open(path, encoding="latin-1").read()
    # outputs and signals without an initial value; core_reset_held can start at both values
    text = re.sub(r"(\w+\s*:\s*out\s+std_logic)(?=\s*(;|\)\s*;))", r"\1 := '0'", text, flags=re.I)
    text = re.sub(r"(signal\s+core_reset_held\s*:\s*std_logic)\s*;", r"\1 := '" + held + "';", text, flags=re.I)
    text = re.sub(r"(signal\s+\w+\s*:\s*std_logic)\s*;", r"\1 := '0';", text, flags=re.I)
    text = re.sub(r"(signal\s+\w+\s*:\s*std_logic_vector\([^)]*\))\s*;", r"\1 := (others => '0');", text, flags=re.I)
    text = re.sub(r"(signal\s+\w+\s*:\s*natural)\s*;", r"\1 := 0;", text, flags=re.I)
    left = re.findall(r"^\s*signal\s+(\w+)\s*:[^;:]*;", text, re.M | re.I)
    if left:
        sys.exit("signals without a start value in {0}: {1}".format(path, left))
    open(os.path.join(folder, os.path.basename(path)), "w", encoding="latin-1").write(text)
PYTHON
   build "fpga$start" "$work/fpga$start"/{debounce,reset_manager,reset_manager_ref}.vhd
done

part simulation rules
part simulation rules -gG_CLK_SPEED=7000
part fpga0 rules
part fpga1 rules -gG_HELD_INIT=1
for seed in 1 2; do
   part simulation equiv -gG_SEED=$seed
   part simulation random -gG_SEED=$seed
done
part fpga1 equiv -gG_SEED=3 -gG_HELD_INIT=1
part fpga0 random -gG_SEED=3
for start in 0 1; do
   for value in 0 1 U X; do
      part fpga$start poweron -gG_HELD_INIT=$start -gG_POWERON_HOLD=$value -gG_POWERON_LEN=3
      part fpga$start poweron -gG_HELD_INIT=$start -gG_POWERON_HOLD=$value -gG_POWERON_LEN=200
   done
done

echo "RESULT: PASS"
