#!/usr/bin/env bash
# Test of the key bits that m2m_keyb.vhd offers to the firmware, among them the keys of the shortcuts.
#
# Needs GHDL ($GHDL or ghdl on the path). Runs for a few seconds.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3

set -u
here=$(cd "$(dirname "$0")" && pwd)
m2m=$(cd "$here/../.." && pwd)
ghdl=${GHDL:-ghdl}
flags="--std=08 -frelaxed"
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-shortcut-keys.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}

command -v "$ghdl" > /dev/null || fail "GHDL not found"
cd "$work" || exit 1

# shellcheck disable=SC2086
"$ghdl" -a $flags "$m2m"/controllers/M65/{kb_matrix_ram,mega65kbd_to_matrix,matrix_to_keynum}.vhdl \
   "$m2m/m2m_keyb.vhd" "$here/shortcut_keys_test.vhd" > log 2>&1 || { head -20 log; fail "analysis"; }
# shellcheck disable=SC2086
"$ghdl" -e $flags shortcut_keys_test || fail "elaboration"
# shellcheck disable=SC2086
"$ghdl" -r $flags shortcut_keys_test --stop-time=1sec > log 2>&1
sed -n -E 's/.*\((report note|assertion [a-z]+|error)\): /   /p' log
grep -q "shortcut_keys_test: done" log || { tail -3 log; fail "shortcut_keys_test"; }

echo "RESULT: PASS"
