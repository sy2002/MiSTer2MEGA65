#!/usr/bin/env bash
# MiSTer2MEGA65 Framework
#
# Bench of qnice2hyperram.vhd: a reset of the HyperRAM while QNICE waits for a read. The header of
# tb_qnice2hyperram.vhd says how. Without the watchdog the bench has to see that QNICE hangs.
#
# GHDL names the simulator (default: ghdl from the path), and BRIDGE the file under test, if it
# is not the one of this repository.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3

set -uo pipefail

test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tests=$(dirname -- "${test_dir}")
m2m_vhdl=$(dirname -- "${tests}")
bridge=${BRIDGE:-${m2m_vhdl}/qnice2hyperram.vhd}
ghdl=${GHDL:-ghdl}

fail() {
   echo "RESULT: FAIL $*"
   exit 1
}

command -v "${ghdl}" >/dev/null 2>&1 || fail "GHDL is not installed"

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/m2m-qnice2hyperram.XXXXXX") || fail "no temporary folder"
trap 'rm -rf -- "${work_dir}"' EXIT
cd -- "${work_dir}" || fail "no temporary folder"

flags=(--std=08 -frelaxed -P.)

# build <folder> <hyperram_config.vhd>
build() {
   mkdir -p "$1" && cd "$1" || fail "no temporary folder"
   "${ghdl}" -a --std=08 --work=xpm "${tests}/stubs/xpm_vcomponents.vhd" &&
   "${ghdl}" -a "${flags[@]}" \
      "${m2m_vhdl}/memory/axi_fifo.vhd" "${m2m_vhdl}/memory/avm_fifo.vhd" \
      "${m2m_vhdl}/memory/avm_arbit.vhd" \
      "${m2m_vhdl}/controllers/hyperram/hyperram_errata.vhd" "$2" \
      "${m2m_vhdl}/controllers/hyperram/hyperram_ctrl.vhd" \
      "${tests}/memory/avm_test_pkg.vhd" "${tests}/memory/avm_test_memory.vhd" \
      "${tests}/hyperram/hyperram_device.vhd" "${bridge}" \
      "${test_dir}/bridge_memory.vhd" "${test_dir}/tb_qnice2hyperram.vhd" &&
   "${ghdl}" -e "${flags[@]}" tb_qnice2hyperram || fail "the files do not compile"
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

# The controller waits 150 us after each reset. Here it waits 1.5 us.
config=${m2m_vhdl}/controllers/hyperram/hyperram_config.vhd
[ "$(grep -c 'C_INIT_DELAY : integer := 15000;' "${config}")" = 1 ] || fail "C_INIT_DELAY not found"
sed 's/C_INIT_DELAY : integer := 15000;/C_INIT_DELAY : integer := 150;/' "${config}" > hyperram_config.vhd
build quick ../hyperram_config.vhd

# Program 1 is a single read. The bench waits after it, so an answer that comes twice does no harm.
run quick tb_qnice2hyperram -gG_LAST_PROGRAM=1 -gG_OFFSETS=100
clean hang wrong
seen repeated
run quick tb_qnice2hyperram -gG_LAST_PROGRAM=1 -gG_REAL=true -gG_INIT_CLOCKS=200 -gG_TIMEOUT_CYCLES=1000
clean hang wrong
seen repeated

echo "With the read comes an answer that nobody waits for"
run quick tb_qnice2hyperram -gG_SURPLUS=true -gG_LAST_PROGRAM=1 -gG_OFFSETS=2
clean hang wrong

echo "Without the watchdog QNICE has to hang"
run quick tb_qnice2hyperram -gG_LAST_PROGRAM=1 -gG_TIMEOUT_CYCLES=1000000000
seen hang

echo "RESULT: PASS"
