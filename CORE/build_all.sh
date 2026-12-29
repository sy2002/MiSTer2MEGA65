#!/usr/bin/env bash
# Build the bitstreams of all four boards (R3, R4, R5, R6) one after another in
# Vivado batch mode, straight from the CORE-R?.xpr projects. Made for overnight
# runs.
#
# Usage: ./build_all.sh [--help] [board ...]
#
#   cd CORE
#   source /tools/Xilinx/Vivado/2025.1/settings64.sh   # or wherever Vivado is
#   nohup ./build_all.sh > build_all.out 2>&1 &
#
# The projects need Vivado 2022.2 or newer.
#
# Boards: optionally a subset, e.g. "./build_all.sh R4 R6" (case-insensitive).
# The bitstreams land where the IDE puts them, CORE-R?.runs/impl_1/mega65_r?.bit,
# and the output ends with a summary of one line per board:
#
#   RESULT R6 OK WNS=.. WHS=.. bit=..
#   RESULT R6 FAILED ..                  synthesis or implementation failed
#   RESULT R6 TIMING-FAILED WNS=.. WHS=..
#   RESULT R6 SIGNOFF-FAILED WNS=.. WHS=..
#
# WNS is the worst setup slack and WHS the worst hold slack, in ns. After
# SIGNOFF-FAILED the lines "GATE R6: .." below the result name the problems, for
# example a constraint that does not find its object, see signoff_gates.tcl. The
# complete log of a board is build_R?.log. The exit code is 0 only if every board
# is OK.
#
# Options:
#   --help       print this text
#
# Environment:
#   JOBS=<n>              parallel Vivado jobs per run (default 4)
#
# done by sy2002 in 2026 and licensed under GPL v3

set -u
cd "$(dirname "$0")"

# --help prints the comment block at the top of this file.
usage() { sed -n '2,/^[^#]/ s/^# \{0,1\}//p' "$(basename "$0")"; }

boards=()
for arg in "$@"; do
    case "${arg}" in
        -h|--help)   usage; exit 0 ;;
        -*)          echo "ERROR: unknown option '${arg}' - see $0 --help." >&2; exit 1 ;;
        *)           boards+=("${arg}") ;;
    esac
done
[ "${#boards[@]}" -gt 0 ] || boards=(R3 R4 R5 R6)

if ! command -v vivado >/dev/null 2>&1; then
    echo "ERROR: vivado is not on the PATH - source settings64.sh first." >&2
    exit 1
fi

# build_bitstream.tcl and the file names need upper case. Unknown boards are
# rejected here and not deep inside Vivado.
for i in "${!boards[@]}"; do
    boards[$i]=$(printf '%s' "${boards[$i]}" | tr '[:lower:]' '[:upper:]')
    if [ ! -f "CORE-${boards[$i]}.xpr" ]; then
        echo "ERROR: unknown board '${boards[$i]}' - no CORE-${boards[$i]}.xpr in $(pwd)." >&2
        echo "       Available: $(ls CORE-R*.xpr 2>/dev/null | sed 's/^CORE-\(.*\)\.xpr$/\1/' | tr '\n' ' ')" >&2
        exit 1
    fi
done

# The QNICE assembler binaries are not in git, and the OS that compiled them
# last wins. Rebuild them and assemble the firmware once, up front, so that a
# firmware problem stops the run before the first synthesis.
./make_qasm.sh || exit 1
( cd m2m-rom && ./make_rom.sh ) || exit 1

jobs="${JOBS:-4}"

# The last "RESULT <board> ..." line of a Vivado log, empty if there is none.
result_of() { grep -h "^RESULT $1 " "$2" 2>/dev/null | tail -n 1; }

for board in "${boards[@]}"; do
    # If Vivado does not start, the log of an earlier run must not answer for
    # this one.
    rm -f "build_${board}.log"
    echo "=== ${board}: build started $(date) ==="
    vivado -mode batch -notrace -source build_bitstream.tcl \
           -log "build_${board}.log" -journal "build_${board}.jou" \
           -tclargs "${board}" "${jobs}"
done

echo
echo "=== Summary $(date) ==="
failed=0
for board in "${boards[@]}"; do
    final=$(result_of "${board}" "build_${board}.log")
    [ -n "${final}" ] || final="RESULT ${board} FAILED - see build_${board}.log"
    echo "${final}"
    grep -h -e "^GATE ${board}:" -e "^BUS-SKEW ${board}: no " \
        "build_${board}.log" 2>/dev/null | sed 's/^/    /'
    case "${final}" in
        "RESULT ${board} OK "*) ;;
        *) failed=1 ;;
    esac
done
exit "${failed}"
