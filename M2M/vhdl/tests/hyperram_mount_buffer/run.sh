#!/usr/bin/env bash
# MiSTer2MEGA65 Framework
#
# Bench of hyperram_mount_buffer.vhd, see the header of tb_hyperram_mount_buffer.vhd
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
   "${test_dir}/${bench}.vhd" &&
"${ghdl}" -e --std=08 -P. "${bench}" || fail "the files do not compile"

for seed in 1 2; do
   echo "== seed ${seed}"
   "${ghdl}" -r --std=08 -P. "${bench}" --ieee-asserts=disable-at-0 -gG_SEED=${seed} > run.log 2>&1
   sed -n 's/.*COUNTERS /   /p' run.log
   grep -q "${bench}: ok" run.log || { tail -5 run.log; fail "seed ${seed}"; }
done

echo "RESULT: PASS"
