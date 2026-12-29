#!/usr/bin/env bash
# Test of amiga_mouse.vhd: an Amiga mouse becomes a Commodore 1351.
#
#   run.sh         the quick parts
#   run.sh long    also the parts with a mouse that moves for a long time
#
# amiga_mouse_test.vhd says what the parts check. Needs GHDL ($GHDL or ghdl on the path).
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3

set -u
here=$(cd "$(dirname "$0")" && pwd)
m2m=$(cd "$here/../.." && pwd)
ghdl=${GHDL:-ghdl}
flags="--std=08 -frelaxed"
length=${1:-short}
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-amiga-mouse.XXXXXX") || exit 1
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
   "$ghdl" -r --std=08 -frelaxed amiga_mouse_test -gG_PART="$name" "$@" > log 2>&1
   grep -q "amiga_mouse_test: done" log ||
      { sed -n -E 's/.*\((report note|report error)\): /   /p; /:error: /p' log | head -30; fail "$name"; }
}

command -v "$ghdl" > /dev/null || fail "GHDL not found"
cd "$work" || exit 1

# The hardware uses the default values of the generics of amiga_mouse.vhd. The test hands its own values to
# the DUT, so a wrong default would pass all parts below. Both files have to agree.
for generic in G_FILTER_NS G_STEP_US G_BACKLOG G_CONFIRM_US G_STUCK_MS; do
   value="s/^ *$generic *: *natural *:= *([0-9_]+).*/\\1/p"
   dut=$(sed -n -E "$value" "$m2m/amiga_mouse.vhd")
   test=$(sed -n -E "$value" "$here/amiga_mouse_test.vhd")
   [ -n "$dut" ] && [ "$dut" = "$test" ] ||
      fail "the default of $generic is '$dut' in amiga_mouse.vhd and '$test' in amiga_mouse_test.vhd"
done

# shellcheck disable=SC2086
{ "$ghdl" -a $flags "$m2m/amiga_mouse.vhd" "$here"/amiga_mouse_{pkg,test}.vhd &&
  "$ghdl" -e $flags amiga_mouse_test; } > log 2>&1 || { grep -A2 error log | head -20; fail "analysis"; }

fast="-gG_STEP_US=1"                        # the rate limiter lets every count through at once
other="-gG_CLK_HZ=32727273"                 # the clock runs 3.8 % faster than G_CLK_FREQ says
small="-gG_STEP_US=10 -gG_CONFIRM_US=100 -gG_STUCK_MS=5"

# shellcheck disable=SC2086
{
   part powerup -gG_ENABLED=true
   part powerup -gG_ENABLED=false
   part double $fast
   part pulse $fast
   part pulse $fast $other
   part rate_tick
   part times
   part buttons $small
   part defaults -gG_CLK_HZ=100000 -gG_FREQ=100000
   part dir $fast
   if [ "$length" = long ]; then
      part dir
      part times $other
      part enable
      part model $fast -gG_PHASE_X=60 -gG_PHASE_Y=120 -gG_SEED=1
      part model $fast -gG_PHASE_X=90 -gG_PHASE_Y=75 -gG_SEED=2
      part model $fast -gG_PHASE_X=120 -gG_PHASE_Y=100 -gG_SEED=3
      part rate_follow
      part rate_follow -gG_PARITY=1
      part rate_follow -gG_PHASE_X=60 -gG_PHASE_Y=120
      part rate_follow -gG_PHASE_X=60 -gG_PHASE_Y=120 -gG_PARITY=1
      part rate_sat
      part driver -gG_PHASE_X=70 -gG_PHASE_Y=110 -gG_SEED=4
      part driver -gG_PHASE_X=110 -gG_PHASE_Y=70 -gG_SEED=5 -gG_FRAME_NS=16715000 $other
   fi
}

echo "synthesis"
# shellcheck disable=SC2086
"$ghdl" --synth $flags -gG_CLK_FREQ=54000000 amiga_mouse > netlist.vhd 2> log ||
   { tail -5 log; fail "GHDL cannot synthesize amiga_mouse.vhd"; }
grep -q -i latch log && fail "amiga_mouse.vhd has a latch"

echo "RESULT: PASS"
