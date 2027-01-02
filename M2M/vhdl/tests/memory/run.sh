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

elaborate() {
   local bench
   for bench in "$@"; do
      "${ghdl}" -e --std=08 "${bench}" || fail "${bench} does not elaborate"
   done
}

# run <bench> <generics>
run() {
   local bench=$1
   shift
   echo "== ${bench} $*"
   "${ghdl}" -r --std=08 "${bench}" --ieee-asserts=disable-at-0 "$@" || fail "${bench} $*"
}

# run_and_stop <message> <bench> <generics>: the bench has to end with this message
run_and_stop() {
   local message=$1 bench=$2
   shift 2
   echo "== ${bench} $* (has to stop with: ${message})"
   if "${ghdl}" -r --std=08 "${bench}" --ieee-asserts=disable-at-0 "$@" > stop.log 2>&1; then
      fail "${bench} $* does not stop"
   fi
   grep -qF "${message}" stop.log || { cat stop.log; fail "${bench} $* stops for another reason"; }
}

analyze "${test_dir}/avm_test_pkg.vhd" "${test_dir}/avm_test_memory.vhd" "${test_dir}/avm_test_master.vhd"

case "${1:-}" in
   avm_cache)
      analyze "${memory_dir}/avm_cache.vhd" "${test_dir}/tb_avm_cache.vhd" "${test_dir}/tb_avm_cache_random.vhd"
      elaborate tb_avm_cache tb_avm_cache_random
      run tb_avm_cache -gG_CACHE_SIZE=8
      run tb_avm_cache -gG_CACHE_SIZE=8 -gG_ADDRESS_SIZE=22 -gG_LATENCY=0
      run tb_avm_cache -gG_CACHE_SIZE=4 -gG_LATENCY=3
      run tb_avm_cache_random -gG_CACHE_SIZE=8 -gG_SEED=1
      run tb_avm_cache_random -gG_CACHE_SIZE=8 -gG_SEED=2 -gG_STALL=0 -gG_GAP=0 -gG_LATENCY=0
      run tb_avm_cache_random -gG_CACHE_SIZE=4 -gG_SEED=3
      run tb_avm_cache_random -gG_CACHE_SIZE=2 -gG_SEED=4 -gG_STALL=60 -gG_GAP=50
      ;;
   avm_decrease)
      analyze "${memory_dir}/avm_decrease.vhd" "${test_dir}/avm_decrease_reference.vhd" \
         "${test_dir}/tb_avm_decrease_compare.vhd" "${test_dir}/tb_avm_decrease_random.vhd"
      elaborate tb_avm_decrease_compare tb_avm_decrease_random
      run tb_avm_decrease_compare -gG_SHIFT=3 -gG_SEED=1
      run tb_avm_decrease_compare -gG_SHIFT=3 -gG_SEED=2 -gG_RESET=0 -gG_STALL=10
      run tb_avm_decrease_compare -gG_SHIFT=1 -gG_SEED=3 -gG_CYCLES=100000
      run tb_avm_decrease_random -gG_SHIFT=3 -gG_MAX_BURST=31 -gG_SEED=1
      run tb_avm_decrease_random -gG_SHIFT=3 -gG_SEED=2 -gG_STALL=0 -gG_GAP=0 -gG_LATENCY=0
      run tb_avm_decrease_random -gG_SHIFT=1 -gG_SEED=3 -gG_BURST_SIZE=5 -gG_MAX_BURST=15
      ;;
   avm_increase)
      analyze "${m2m_vhdl}/axi_fifo_small.vhd" "${memory_dir}/avm_increase.vhd" \
         "${test_dir}/tb_avm_increase_random.vhd" "${test_dir}/tb_avm_increase_abandoned.vhd"
      elaborate tb_avm_increase_random tb_avm_increase_abandoned
      run tb_avm_increase_random -gG_SHIFT=3 -gG_SEED=1
      run tb_avm_increase_random -gG_SHIFT=3 -gG_SEED=2 -gG_STALL=0 -gG_GAP=0 -gG_LATENCY=0
      run tb_avm_increase_random -gG_SHIFT=1 -gG_SEED=3 -gG_GAP=60 -gG_MAX_BURST=255 -gG_REQUESTS=1000
      run tb_avm_increase_random -gG_SHIFT=2 -gG_SEED=4 -gG_BURST_SIZE=4 -gG_MAX_BURST=15
      run tb_avm_increase_abandoned -gG_SHIFT=2
      run tb_avm_increase_abandoned -gG_SHIFT=1 -gG_STALL=0 -gG_GAP=0
      run_and_stop "Simultaneous read+write not allowed inside a write burst" \
         tb_avm_increase_abandoned -gG_READ_AND_WRITE=true
      ;;
   *)
      fail "usage: $0 avm_cache | avm_decrease | avm_increase"
      ;;
esac

echo "RESULT: PASS"
