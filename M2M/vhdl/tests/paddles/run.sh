#!/usr/bin/env bash
# Test of mouse_input.vhdl: the measurement of the four paddle pins of the two joystick ports.
#
#   run.sh         a short run of every part
#   run.sh long    the same parts with many more measuring cycles
#
# The parts:
#
#   identity   both ports in Commodore mode: every output equals that of the reference
#              mouse_input_ref.vhdl, for random signals of every kind: paddles, a 1351 mouse, chatter
#              and noise
#   atari      both ports in Atari mode: charge times from 0 to 600 us, noise, every result from 0 to
#              255 has to appear
#   mixed      one port in each mode: the Commodore port must not notice the other one
#   modes      the modes change at random clock cycles
#   power-up   the first cycles with each combination of the modes
#   synthesis  no latch, and the synchronizer of the pins has the attribute async_reg
#
# paddles_test.vhd says what it checks. paddles_board.vhd is a model of the circuit on the board.
# Needs GHDL ($GHDL or ghdl on the path).
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3

set -u
here=$(cd "$(dirname "$0")" && pwd)
dut=$(cd "$here/../../controllers/M65" && pwd)/mouse_input.vhdl
ghdl=${GHDL:-ghdl}
flags="--std=08 -frelaxed"
length=${1:-short}
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-paddles.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}

# part <title> <cycles short> <cycles long> [generics]
part() {
   local title=$1 cycles=$2
   [ "$length" = long ] && cycles=$3
   shift 3
   echo "$title: $cycles cycles"
   "$ghdl" -r --std=08 -frelaxed paddles_test -gG_CYCLES="$cycles" "$@" > log 2>&1
   sed -n -E 's/.*\((report note|report error)\): /   /p; /:error: /p' log
   grep -q "paddles_test: done" log || fail "$title"
}

command -v "$ghdl" > /dev/null || fail "GHDL not found"
cd "$work" || exit 1

# shellcheck disable=SC2086
{ "$ghdl" -a $flags "$dut" "$here/mouse_input_ref.vhdl" "$here"/paddles_{pkg,board,test}.vhd &&
  "$ghdl" -e $flags paddles_test; } > log 2>&1 || { grep -A2 error log | head -20; fail "analysis"; }

part "identity" 40 600 -gG_PART=identity -gG_AMIGA=5
for modes in 00 11 01 10 rn; do
   part "power-up, modes $modes" 6 20 -gG_PART=powerup -gG_MODES=$modes
done
part "modes" 20 600 -gG_PART=modes -gG_SEED=2
if [ "$length" = long ]; then
   # these parts go through a fixed list of charge times and need all of their cycles
   part "atari" 377 377 -gG_PART=atari -gG_MODES=11
   part "mixed" 235 235 -gG_PART=mixed -gG_MODES=01
   part "mixed" 235 235 -gG_PART=mixed -gG_MODES=10
fi

echo "synthesis"
# shellcheck disable=SC2086
"$ghdl" --synth $flags mouse_input > netlist.vhd 2> log || { tail -5 log; fail "GHDL cannot synthesize mouse_input.vhdl"; }
grep -q -i latch log && fail "mouse_input.vhdl has a latch"
for stage in pot_pins_d pot_pins_dd; do
   grep -q "attribute async_reg of $stage : signal is \"true\";" netlist.vhd || fail "$stage has no async_reg"
done

echo "RESULT: PASS"
