#!/usr/bin/env bash
# Tests of m2m_keyb.vhd: the real keyboard chain of M2M with a model of the MEGA65 keyboard.
#
#   menu_key_test   the key, or the pair of keys, that opens and closes the menu
#   capslock_test   the filtered Caps Lock state for the core
#   mega_key_test   the state of the MEGA key for the right click of an Amiga mouse
#
# Needs GHDL ($GHDL or ghdl on the path). Runs for a few seconds.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3

set -u
here=$(cd "$(dirname "$0")" && pwd)
m2m=$(cd "$here/../.." && pwd)
ghdl=${GHDL:-ghdl}
flags="--std=08 -frelaxed"
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-keyboard.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}

# Each test belongs to one feature. A core that has only some of them shortens this list.
tests="menu_key_test capslock_test mega_key_test"

command -v "$ghdl" > /dev/null || fail "GHDL not found"
cd "$work" || exit 1

# shellcheck disable=SC2086
"$ghdl" -a $flags "$m2m"/controllers/M65/{kb_matrix_ram,mega65kbd_to_matrix,matrix_to_keynum}.vhdl \
   "$m2m/m2m_keyb.vhd" "$here/keyboard_model.vhd" > log 2>&1 || { head -20 log; fail "analysis"; }

for test in $tests; do
   echo "$test"
   # shellcheck disable=SC2086
   "$ghdl" -a $flags "$here/$test.vhd" > log 2>&1 || { head -20 log; fail "analysis of $test"; }
   # shellcheck disable=SC2086
   "$ghdl" -e $flags $test || fail "elaboration of $test"
   # shellcheck disable=SC2086
   "$ghdl" -r $flags $test --stop-time=2sec > log 2>&1
   sed -n -E 's/.*\((report note|assertion [a-z]+|error)\): /   /p' log
   grep -q "$test: done" log || fail "$test"
done

echo "RESULT: PASS"
