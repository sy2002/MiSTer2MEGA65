#!/usr/bin/env bash
# MiSTer2MEGA65 vdrives regression test
#
#    run_vdrives_test.sh [ghdl|nvc]
#
# Without an argument the test runs with every simulator that is there. GHDL and NVC in the
# environment name the programs, otherwise ghdl and nvc are searched in the path. The last line is
# "RESULT: PASS" or "RESULT: FAIL ...".
#
# vdrives_keep_test resets the drives at random moments: 1,500 times with GHDL and 400 times with nvc,
# which is the one in the group "gate".
#
# This framework is based on the MiSTer project.
# Powered by MiSTer2MEGA65.
# MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3.

set -u

test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
vdrives=$(CDPATH= cd -- "${test_dir}/.." && pwd)/vdrives.vhd
ghdl=${GHDL:-ghdl}
nvc=${NVC:-nvc}

test_workdir=$(mktemp -d "${TMPDIR:-/tmp}/m2m-vdrives-test.XXXXXX") || exit 1
trap 'rm -rf -- "${test_workdir}"' EXIT

sources=("${test_dir}/globals_stub.vhd" "${vdrives}" "${test_dir}/vdrives_test.vhd" "${test_dir}/vdrives_transfer_test.vhd"
   "${test_dir}/vdrives_keep_test.vhd")
stub="${test_dir}/xpm_cdc_array_single_stub.vhd"

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}

# simulate <text at the end of a good run> <command>: run a bench, show the output if it fails
simulate() {
   local text=$1
   shift
   "$@" > log 2>&1 && grep -q "${text}" log || { tail -20 log; fail "${tool}: ${text%%:*}"; }
   echo "${tool}: ${text}"
}

run_ghdl() {
   "${ghdl}" -a --std=08 --work=xpm "${stub}" && "${ghdl}" -a --std=08 -P. "${sources[@]}" || fail "GHDL: analysis"
   for unit in vdrives_legacy_port_test vdrives_test vdrives_transfer_test vdrives_keep_test; do
      "${ghdl}" -e --std=08 -P. "${unit}" || fail "GHDL: elaboration of ${unit}"
   done
   simulate "vdrives_test: PASS" "${ghdl}" -r --std=08 -P. vdrives_test --assert-level=error
   for blksz in 1 2; do
      simulate "vdrives_transfer_test: PASS" "${ghdl}" -r --std=08 -P. vdrives_transfer_test -gG_BLKSZ=${blksz} --assert-level=error
   done
   simulate "vdrives_keep_test: PASS" "${ghdl}" -r --std=08 -P. vdrives_keep_test --assert-level=error
}

run_nvc() {
   "${nvc}" --std=2008 --work=xpm -a "${stub}" && "${nvc}" --std=2008 -L . -a "${sources[@]}" || fail "nvc: analysis"
   "${nvc}" --std=2008 -L . -e --no-save vdrives_legacy_port_test || fail "nvc: elaboration of vdrives_legacy_port_test"
   simulate "vdrives_test: PASS" "${nvc}" --std=2008 -L . -e --no-save vdrives_test -r --exit-severity=error
   for blksz in 1 2; do
      simulate "vdrives_transfer_test: PASS" "${nvc}" --std=2008 -L . -e --no-save -gG_BLKSZ=${blksz} vdrives_transfer_test -r --exit-severity=error
   done
   simulate "vdrives_keep_test: PASS" "${nvc}" --std=2008 -L . -e --no-save -gG_RUNS=400 vdrives_keep_test -r --exit-severity=error
}

# vdrives_reset_test puts reset_manager.vhd behind vdrives.vhd. It takes the complete stub of xpm, so it
# has a folder of its own.
m2m=$(CDPATH= cd -- "${test_dir}/.." && pwd)
reset_sources=("${test_dir}/globals_stub.vhd" "${vdrives}" "${m2m}/debounce.vhd" "${m2m}/reset_manager.vhd"
   "${test_dir}/vdrives_reset_test.vhd")
reset_stub="${test_dir}/stubs/xpm_vcomponents.vhd"

run_reset_ghdl() {
   "${ghdl}" -a --std=08 --work=xpm "${reset_stub}" && "${ghdl}" -a --std=08 -frelaxed -P. "${reset_sources[@]}" &&
      "${ghdl}" -e --std=08 -frelaxed -P. vdrives_reset_test || fail "GHDL: analysis of vdrives_reset_test"
   simulate "vdrives_reset_test: PASS" "${ghdl}" -r --std=08 -frelaxed -P. vdrives_reset_test --assert-level=error
}

run_reset_nvc() {
   "${nvc}" --std=2008 --work=xpm -a "${reset_stub}" && "${nvc}" --std=2008 -L . -a "${reset_sources[@]}" ||
      fail "nvc: analysis of vdrives_reset_test"
   simulate "vdrives_reset_test: PASS" "${nvc}" --std=2008 -L . -e --no-save vdrives_reset_test -r --exit-severity=error
}

done=0
for tool in ghdl nvc; do
   if [ $# -eq 0 ] || [ "$1" = "${tool}" ]; then
      if command -v "${!tool}" > /dev/null; then
         mkdir "${test_workdir}/${tool}" && cd "${test_workdir}/${tool}" || exit 1
         "run_${tool}"
         mkdir "${test_workdir}/${tool}_reset" && cd "${test_workdir}/${tool}_reset" || exit 1
         "run_reset_${tool}"
         done=1
      elif [ $# -ne 0 ]; then
         fail "${tool} not found"
      fi
   fi
done
[ ${done} -eq 1 ] || fail "neither GHDL nor nvc found"
echo "RESULT: PASS"
