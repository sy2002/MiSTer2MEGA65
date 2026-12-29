#!/usr/bin/env bash
# MiSTer2MEGA65 Framework
#
# Bench of qnice2hyperram.vhd: a reset of the HyperRAM while QNICE reads and writes, and the
# real QNICE CPU that works with the HyperRAM. The headers of the two tb_*.vhd say how.
#
#    ./run.sh         the quick set
#    ./run.sh long    the real start time of the HyperRAM and the real watchdog, more random runs
#
# The quick set also takes the protection away: no watchdog, a watchdog that does not know about
# the reset, and a queue that is cleared by the reset. Each time the bench has to find the damage.
#
# GHDL names the simulator (default: ghdl from the path), and BRIDGE the file under test, if it
# is not the one of this repository.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3

set -uo pipefail

test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tests=$(dirname -- "${test_dir}")
m2m_vhdl=$(dirname -- "${tests}")
qnice_vhdl=${m2m_vhdl}/../QNICE/vhdl
bridge=${BRIDGE:-${m2m_vhdl}/qnice2hyperram.vhd}
ghdl=${GHDL:-ghdl}

fail() {
   echo "RESULT: FAIL $*"
   exit 1
}

case "${1:-}" in
   "" | long) ;;
   *) echo "usage: $0 [long]"; exit 2 ;;
esac
command -v "${ghdl}" >/dev/null 2>&1 || fail "GHDL is not installed"

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/m2m-qnice2hyperram.XXXXXX") || fail "no temporary folder"
trap 'rm -rf -- "${work_dir}"' EXIT
cd -- "${work_dir}" || fail "no temporary folder"

# -fsynopsys: qnice_cpu.vhd uses the packages of Synopsys
flags=(--std=08 -frelaxed -fsynopsys -P.)

# build <folder> <hyperram_config.vhd>
build() {
   mkdir -p "$1" && cd "$1" || fail "no temporary folder"
   "${ghdl}" -a --std=08 --work=xpm "${tests}/stubs/xpm_vcomponents.vhd" &&
   "${ghdl}" -a "${flags[@]}" \
      "${m2m_vhdl}/QNICE/qnice_globals.vhd" "${qnice_vhdl}/cpu_constants.vhd" \
      "${qnice_vhdl}/alu_shifter.vhd" "${qnice_vhdl}/alu.vhd" \
      "${qnice_vhdl}/register_file.vhd" "${qnice_vhdl}/qnice_cpu.vhd" \
      "${m2m_vhdl}/memory/axi_fifo.vhd" "${m2m_vhdl}/memory/avm_fifo.vhd" \
      "${m2m_vhdl}/memory/avm_cache.vhd" "${m2m_vhdl}/memory/avm_arbit.vhd" \
      "${m2m_vhdl}/controllers/hyperram/hyperram_errata.vhd" "$2" \
      "${m2m_vhdl}/controllers/hyperram/hyperram_ctrl.vhd" \
      "${tests}/memory/avm_test_pkg.vhd" "${tests}/memory/avm_test_memory.vhd" \
      "${tests}/hyperram/hyperram_device.vhd" "${bridge}" \
      "${test_dir}/bridge_memory.vhd" "${test_dir}/tb_qnice2hyperram.vhd" \
      "${test_dir}/tb_qnice2hyperram_cpu.vhd" &&
   "${ghdl}" -e "${flags[@]}" tb_qnice2hyperram &&
   "${ghdl}" -e "${flags[@]}" tb_qnice2hyperram_cpu || fail "the files do not compile"
   cd ..
}

# run <folder> <bench> <generics>: prints the counters, the log stays in run.log
run() {
   local dir=$1 bench=$2
   shift 2
   echo "== $* ${dir} ${bench}" | sed 's/-gG_//g'
   ( cd "${dir}" && "${ghdl}" -r "${flags[@]}" "${bench}" --ieee-asserts=disable-at-0 "$@" ) > run.log 2>&1
   grep -q "${bench}: " run.log || { tail -5 run.log; fail "${bench} does not reach its end"; }
   sed -n 's/.*COUNTERS /   /p' run.log
}

# good <folder> <bench> <generics>: the run has to be without an error
good() {
   run "$@"
   grep -q "$2: ok" run.log || { grep warning run.log | grep -v "metavalue detected" | head -5; fail "$*"; }
}

# counter <name>: value in the last run
counter() {
   sed -n "s/.*COUNTERS .*$1=\([0-9]*\).*/\1/p" run.log
}

# seen <counters>: the last run must have seen each of them
seen() {
   local name
   for name in "$@"; do
      [ "$(counter "${name}")" != 0 ] || fail "$name=0, the run proves nothing"
   done
}

# clean <counters>: the last run must have seen none of them
clean() {
   local name
   for name in "$@"; do
      [ "$(counter "${name}")" = 0 ] || fail "$name=$(counter "${name}")"
   done
}

config=${m2m_vhdl}/controllers/hyperram/hyperram_config.vhd

if [ "${1:-}" = long ]; then
   build real "${config}"
   times=(-gG_REAL=true -gG_INIT_CLOCKS=15000 -gG_TIMEOUT_CYCLES=32768 -gG_SHORT_RESET=0)
   good real tb_qnice2hyperram "${times[@]}" -gG_LONG_RESET=20000 -gG_OFFSETS=12 -gG_STEP=11
   seen repeated in_work queue_full
   # 2 ms are longer than the watchdog, like each press of the button. Only then it matters that the
   # watchdog stands still, so without this the same run has to fail.
   press=(-gG_LONG_RESET=200000 -gG_FIRST_PROGRAM=3 -gG_LAST_PROGRAM=8 -gG_OFFSETS=3 -gG_STEP=37)
   good real tb_qnice2hyperram "${times[@]}" "${press[@]}"
   run real tb_qnice2hyperram "${times[@]}" "${press[@]}" -gG_CURE=none
   seen unpaired
   for seed in 1 2 3 4 5; do
      good real tb_qnice2hyperram -gG_RANDOM=50000 -gG_SEED=${seed}
      good real tb_qnice2hyperram_cpu -gG_SEED=${seed} -gG_INSTRUCTIONS=2700
      good real tb_qnice2hyperram_cpu -gG_SEED=${seed} -gG_INSTRUCTIONS=2700 -gG_CACHE=true
   done
   good real tb_qnice2hyperram
   echo "RESULT: PASS"
   exit 0
fi

# The controller waits 150 us after each reset. Here it waits 1.5 us.
[ "$(grep -c 'C_INIT_DELAY : integer := 15000;' "${config}")" = 1 ] || fail "C_INIT_DELAY not found"
sed 's/C_INIT_DELAY : integer := 15000;/C_INIT_DELAY : integer := 150;/' "${config}" > hyperram_config.vhd
build quick ../hyperram_config.vhd

echo "The CPU, with one and with two operands in the HyperRAM, also with a cache"
good quick tb_qnice2hyperram_cpu
good quick tb_qnice2hyperram_cpu -gG_CACHE=true -gG_WAIT_GATE=true -gG_SEED=2

echo "The CPU, with resets while it reads"
resets=(-gG_RESETS=true -gG_TIMEOUT_CYCLES=200 -gG_INIT_CLOCKS=60)
good quick tb_qnice2hyperram_cpu "${resets[@]}"
seen resets

echo "With the cache directly behind the bridge a reset has to stop QNICE, see rule 3 in avm_cache.vhd"
run quick tb_qnice2hyperram_cpu "${resets[@]}" -gG_CACHE=true
seen hang

echo "Resets"
good quick tb_qnice2hyperram -gG_OFFSETS=50 -gG_STEP=2
seen repeated in_work queue_full
good quick tb_qnice2hyperram -gG_OFFSETS=15 -gG_STEP=7 -gG_HR_HALF_PS=4871 -gG_PHASE_PS=3300
good quick tb_qnice2hyperram -gG_RANDOM=15000
seen repeated in_work queue_full

echo "Resets, with the real controller of the HyperRAM"
good quick tb_qnice2hyperram -gG_REAL=true -gG_INIT_CLOCKS=200 -gG_TIMEOUT_CYCLES=1000 \
   -gG_LONG_RESET=2500 -gG_OFFSETS=10 -gG_STEP=13
seen repeated in_work queue_full

echo "With each read comes an answer that nobody waits for"
good quick tb_qnice2hyperram -gG_SURPLUS=true -gG_OFFSETS=1

echo "Without the watchdog QNICE has to hang"
run quick tb_qnice2hyperram -gG_TIMEOUT_CYCLES=1000000000 -gG_OFFSETS=50
seen hang

echo "A watchdog that does not know about the reset has to give wrong data"
run quick tb_qnice2hyperram -gG_CURE=none -gG_OFFSETS=10
seen wrong unpaired

echo "A queue that is cleared by the reset has to lose writes, but the data is right"
run quick tb_qnice2hyperram -gG_CURE=flush -gG_OFFSETS=10
seen lost
clean hang wrong unpaired

echo "RESULT: PASS"
