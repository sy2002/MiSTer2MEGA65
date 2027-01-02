#!/usr/bin/env bash
# MiSTer2MEGA65 Framework
#
# Bench of hyperram_ctrl.vhd, see the header of tb_hyperram_ctrl.vhd
#
# It runs a second time with a copy of the controller that sends the write mask of the word before.
# Older versions of the controller do that. The bench has to find it.
#
# GHDL names the simulator (default: ghdl from the path), and CTRL the file under test, if it is not
# the one of this repository.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3

set -uo pipefail

test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tests=$(dirname -- "${test_dir}")
ctrl=${CTRL:-$(dirname -- "${tests}")/controllers/hyperram/hyperram_ctrl.vhd}
ghdl=${GHDL:-ghdl}
bench=tb_hyperram_ctrl

fail() {
   echo "RESULT: FAIL $*"
   exit 1
}

command -v "${ghdl}" >/dev/null 2>&1 || fail "GHDL is not installed"

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/m2m-hyperram.XXXXXX") || fail "no temporary folder"
trap 'rm -rf -- "${work_dir}"' EXIT
cd -- "${work_dir}" || fail "no temporary folder"

# run <hyperram_ctrl.vhd> <seed>
run() {
   rm -f -- *.cf *.o
   "${ghdl}" -a --std=08 "${tests}/memory/avm_test_pkg.vhd" "${tests}/memory/avm_test_master.vhd" \
      "${test_dir}/hyperram_device.vhd" "$1" "${test_dir}/${bench}.vhd" &&
   "${ghdl}" -e --std=08 "${bench}" || fail "the files do not compile"
   "${ghdl}" -r --std=08 "${bench}" --ieee-asserts=disable-at-0 -gG_SEED="$2" > run.log 2>&1
   sed -n 's/.*COUNTERS /   /p' run.log
   grep -q "${bench}: " run.log || { tail -5 run.log; fail "the bench does not reach its end"; }
}

for seed in 1 2; do
   echo "== seed ${seed}"
   run "${ctrl}" "${seed}"
   grep -q "${bench}: ok" run.log || fail "seed ${seed}"
done

echo "== the mask of the word before"
old='not avm_byteenable_i when state = WRITE_BURST_ST'
if grep -q "${old}" "${ctrl}"; then
   sed "s/${old}/not byteenable when state = WRITE_BURST_ST/" "${ctrl}" > broken.vhd
   run broken.vhd 1
   grep -q "${bench}: ok" run.log && fail "the bench does not find the wrong mask"
else
   fail "the write mask is not where it was in hyperram_ctrl.vhd"
fi

echo "RESULT: PASS"
