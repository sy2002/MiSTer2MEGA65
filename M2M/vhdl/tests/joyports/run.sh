#!/usr/bin/env bash
# Test of debouncer.vhd: the two joystick ports in both directions.
#
#   run.sh         a short run of every part
#   run.sh long    more parts and longer runs
#
# joyports_test.vhd says what the parts check. debouncer_ref.vhd is debouncer.vhd of M2M V2.0.1.
# Needs GHDL ($GHDL or ghdl on the path).
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3

set -u
here=$(cd "$(dirname "$0")" && pwd)
m2m=$(cd "$here/../.." && pwd)
ghdl=${GHDL:-ghdl}
flags="--std=08 -frelaxed"
length=${1:-short}
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-joyports.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}

# part <name> [generics]
part() {
   echo "$*" | sed 's/-gG_//g'
   local name=$1
   shift
   "$ghdl" -r --std=08 -frelaxed joyports_test -gG_PART="$name" "$@" > log 2>&1
   sed -n -E 's/.*\((report note|report error)\): /   /p; /:error: /p' log | head -30
   grep -q "joyports_test: done" log || fail "$name"
}

command -v "$ghdl" > /dev/null || fail "GHDL not found"
cd "$work" || exit 1

# shellcheck disable=SC2086
{ "$ghdl" -a $flags "$m2m"/{debounce,amiga_mouse,debouncer}.vhd "$here"/{debouncer_ref,joyports_pin,joyports_test}.vhd &&
  "$ghdl" -e $flags joyports_test; } > log 2>&1 || { grep -A2 error log | head -20; fail "analysis"; }

# The mask has to last 3 us and two clock cycles: 96 cycles at 31.5 MHz, 164 at 54 MHz. The runs with the
# filter pretend a slower clock, so that its 1 ms passes sooner.
slow="-gG_FREQ=3152778 -gG_GUARD=11"
fast="-gG_FREQ=54000000 -gG_CLK_HZ=54000000 -gG_GUARD=164"
cycles=60000
[ "$length" = long ] && cycles=1000000

# shellcheck disable=SC2086
{
   part outputs -gG_CYCLES=$cycles
   part inputs -gG_CYCLES=$((cycles * 8)) -gG_SEED=2
   part inputs -gG_CYCLES=$((cycles * 4)) $slow -gG_FILTER=true
   part amiga -gG_CYCLES=$((cycles * 10)) $slow
   part edges
   part edges $fast
   part echo -gG_CYCLES=$cycles
   part powerup -gG_SEED=1
   part powerup -gG_SEED=3 -gG_FILTER=true
   if [ "$length" = long ]; then
      part outputs -gG_CYCLES=$cycles -gG_SEED=2 $slow -gG_FILTER=true
      part inputs -gG_CYCLES=$cycles -gG_SEED=2 $fast
      part inputs -gG_CYCLES=$((cycles * 4)) -gG_SEED=3 -gG_FILTER=true
      part amiga -gG_CYCLES=$((cycles * 4)) -gG_SEED=2 $slow -gG_FILTER=true
      part edges -gG_SEED=2 $slow
      part echo -gG_CYCLES=$cycles -gG_SEED=2 $fast
      part powerup -gG_SEED=2
   fi
}

echo "synthesis"
for filter in true false; do
   # shellcheck disable=SC2086
   "$ghdl" --synth $flags -gCLK_FREQ=54000000 -gG_FILTER=$filter debouncer > netlist.vhd 2> log ||
      { tail -5 log; fail "GHDL cannot synthesize debouncer.vhd"; }
   grep -q -i latch log && fail "debouncer.vhd has a latch"
   for stage in pins_d live_n lines_d lines_dd; do
      grep -q "attribute async_reg of $stage : signal is \"true\";" netlist.vhd || fail "$stage has no async_reg"
   done
done

echo "RESULT: PASS"
