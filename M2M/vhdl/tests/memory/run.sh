#!/usr/bin/env bash
# MiSTer2MEGA65 Framework
#
# Runs the benches of one Avalon block in M2M/vhdl/memory:
#
#    ./run.sh avm_cache
#
# GHDL names the simulator (default: ghdl from the path), and MEMORY_DIR the
# folder with the block under test, if it is not the one of this repository.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3

set -uo pipefail

test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
m2m_vhdl=$(CDPATH= cd -- "${test_dir}/../.." && pwd)
memory_dir=${MEMORY_DIR:-${m2m_vhdl}/memory}
ghdl=${GHDL:-ghdl}

fail() {
   echo "RESULT: FAIL $*"
   exit 1
}

command -v "${ghdl}" >/dev/null 2>&1 || fail "GHDL is not installed"

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/m2m-memory-test.XXXXXX") || fail "no temporary folder"
trap 'rm -rf -- "${work_dir}"' EXIT
cd -- "${work_dir}" || fail "no temporary folder"

analyze() {
   "${ghdl}" -a --std=08 "$@" || fail "$* does not compile"
}

# run <bench> <generics>
run() {
   local bench=$1
   shift
   echo "== ${bench} $*"
   "${ghdl}" -r --std=08 "${bench}" --ieee-asserts=disable-at-0 "$@" || fail "${bench} $*"
}

analyze "${test_dir}/avm_test_pkg.vhd" "${test_dir}/avm_test_memory.vhd" "${test_dir}/avm_test_master.vhd"

case "${1:-}" in
   avm_cache)
      analyze "${memory_dir}/avm_cache.vhd" "${test_dir}/tb_avm_cache.vhd" "${test_dir}/tb_avm_cache_random.vhd"
      "${ghdl}" -e --std=08 tb_avm_cache || fail "tb_avm_cache does not elaborate"
      "${ghdl}" -e --std=08 tb_avm_cache_random || fail "tb_avm_cache_random does not elaborate"
      run tb_avm_cache -gG_CACHE_SIZE=8
      run tb_avm_cache -gG_CACHE_SIZE=8 -gG_ADDRESS_SIZE=22 -gG_LATENCY=0
      run tb_avm_cache -gG_CACHE_SIZE=4 -gG_LATENCY=3
      run tb_avm_cache_random -gG_CACHE_SIZE=8 -gG_SEED=1
      run tb_avm_cache_random -gG_CACHE_SIZE=8 -gG_SEED=2 -gG_STALL=0 -gG_GAP=0 -gG_LATENCY=0
      run tb_avm_cache_random -gG_CACHE_SIZE=4 -gG_SEED=3
      run tb_avm_cache_random -gG_CACHE_SIZE=2 -gG_SEED=4 -gG_STALL=60 -gG_GAP=50
      ;;
   *)
      fail "usage: $0 avm_cache"
      ;;
esac

echo "RESULT: PASS"
