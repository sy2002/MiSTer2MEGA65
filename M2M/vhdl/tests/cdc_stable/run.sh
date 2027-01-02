#!/usr/bin/env bash
# Test of cdc_stable.vhd: a bus that crosses into another clock domain never shows a mix of two values.
#
# Needs GHDL ($GHDL or ghdl on the path). Runs for a few seconds.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3

set -u
here=$(cd "$(dirname "$0")" && pwd)
ghdl=${GHDL:-ghdl}
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-cdc-stable.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}

command -v "$ghdl" > /dev/null || fail "GHDL not found"
cd "$work" || exit 1
{ "$ghdl" -a --std=08 "$here/../../cdc_stable.vhd" "$here/cdc_stable_test.vhd" &&
  "$ghdl" -e --std=08 cdc_stable_test; } > log 2>&1 || { head -20 log; fail "analysis"; }
"$ghdl" -r --std=08 cdc_stable_test > log 2>&1
sed -n -E 's/.*\((report note|assertion [a-z]+)\): /   /p; /:error: /p' log
grep -q "cdc_stable_test: done" log || fail "cdc_stable.vhd"
echo "RESULT: PASS"
