#!/usr/bin/env bash
# MiSTer2MEGA65 Framework
#
# Benches of hyperram_mount_buffer.vhd, see the headers of tb_hyperram_mount_buffer.vhd and
# tb_mount_buffer_resets.vhd
#
# GHDL names the simulator (default: ghdl from the path).
#
# MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3

set -uo pipefail

test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tests=$(dirname -- "${test_dir}")
m2m_vhdl=$(dirname -- "${tests}")
ghdl=${GHDL:-ghdl}
bench=tb_hyperram_mount_buffer
resets=tb_mount_buffer_resets

fail() {
   echo "RESULT: FAIL $*"
   exit 1
}

command -v "${ghdl}" >/dev/null 2>&1 || fail "GHDL is not installed"

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/m2m-mount-buffer.XXXXXX") || fail "no temporary folder"
trap 'rm -rf -- "${work_dir}"' EXIT
cd -- "${work_dir}" || fail "no temporary folder"

"${ghdl}" -a --std=08 --work=xpm "${tests}/stubs/xpm_vcomponents.vhd" &&
"${ghdl}" -a --std=08 -P. \
   "${m2m_vhdl}/memory/axi_fifo.vhd" "${m2m_vhdl}/memory/avm_fifo.vhd" \
   "${m2m_vhdl}/qnice2hyperram.vhd" "${m2m_vhdl}/hyperram_mount_buffer.vhd" \
   "${tests}/memory/avm_test_pkg.vhd" "${tests}/memory/avm_test_memory.vhd" \
   "${test_dir}/${bench}.vhd" \
   "${m2m_vhdl}/controllers/hyperram/hyperram_errata.vhd" "${m2m_vhdl}/controllers/hyperram/hyperram_ctrl.vhd" \
   "${tests}/hyperram/hyperram_device.vhd" "${test_dir}/${resets}.vhd" &&
"${ghdl}" -e --std=08 -P. "${bench}" && "${ghdl}" -e --std=08 -P. "${resets}" || fail "the files do not compile"

for seed in 1 2; do
   echo "== seed ${seed}"
   "${ghdl}" -r --std=08 -P. "${bench}" --ieee-asserts=disable-at-0 -gG_SEED=${seed} > run.log 2>&1
   sed -n 's/.*COUNTERS /   /p' run.log
   grep -q "${bench}: ok" run.log || { grep "report warning" run.log; tail -3 run.log; fail "seed ${seed}"; }
done

# A press of the button lasts longer than the queue has room, but short resets are harder
for length in 1 2 60 700; do
   echo "== a reset of ${length} clock cycles at every phase of a copy"
   "${ghdl}" -r --std=08 -P. "${resets}" --ieee-asserts=disable-at-0 -gG_LENGTH=${length} > run.log 2>&1
   sed -n 's/.*COUNTERS /   /p' run.log
   grep -q "${resets}: ok" run.log || { grep "report warning" run.log; tail -3 run.log; fail "resets of ${length} clock cycles"; }
done

echo "RESULT: PASS"
