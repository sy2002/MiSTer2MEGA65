#!/usr/bin/env bash
# Build the bitstreams of all four boards (R3, R4, R5, R6) one after another in
# Vivado batch mode, straight from the CORE-R?.xpr projects. Made for overnight
# runs.
#
# Usage: ./build_all.sh [--no-reroll] [--help] [board ...]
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
# Re-roll: a board that only just missed timing is implemented again from the
# checkpoints of its own build with other placer and router directives
# (reroll_bitstream.tcl), until an attempt meets timing. If that one passes the
# sign-off gates, it replaces the bitstream, and mega65_r?_reroll.txt next to it
# records the directives. If not, the re-roll ends with SIGNOFF-FAILED.
# See doc/developers/timing-closure.md.
#
#   RESULT R3 OK after re-roll 2/15 (..) WNS=.. WHS=.. bit=..
#   RESULT R3 REROLL-FAILED ..           no attempt met timing
#
# Options:
#   --no-reroll  skip the re-roll pass, a board that missed timing stays failed
#   --help       print this text
#
# Environment:
#   JOBS=<n>              parallel Vivado jobs per run (default 4)
#   REROLL_MAX_MISS=<ns>  largest setup or hold miss that gets re-rolled
#                         (default 0.3); a bigger miss is a real timing problem
#
# done by sy2002 in 2026 and licensed under GPL v3

set -u
cd "$(dirname "$0")"

# --help prints the comment block at the top of this file.
usage() { sed -n '2,/^[^#]/ s/^# \{0,1\}//p' "$(basename "$0")"; }

boards=()
reroll=1
for arg in "$@"; do
    case "${arg}" in
        -h|--help)   usage; exit 0 ;;
        --no-reroll) reroll=0 ;;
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
max_miss="${REROLL_MAX_MISS:-0.3}"

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# The last "RESULT <board> ..." line of a Vivado log, empty if there is none.
result_of() { grep -h "^RESULT $1 " "$2" 2>/dev/null | tail -n 1; }

for board in "${boards[@]}"; do
    # If Vivado does not start, the log of an earlier run must not answer for
    # this one. The re-roll files of an earlier run describe an older bitstream.
    rm -f "build_${board}.log" "build_${board}_reroll.log"
    rm -f "CORE-${board}.runs/impl_1/mega65_$(lower "${board}")_reroll"*
    echo "=== ${board}: build started $(date) ==="
    vivado -mode batch -notrace -source build_bitstream.tcl \
           -log "build_${board}.log" -journal "build_${board}.jou" \
           -tclargs "${board}" "${jobs}"
done

# Second pass: re-roll the boards that only missed timing.
note=()
rerolled=()
for i in "${!boards[@]}"; do
    board=${boards[$i]}
    result=$(result_of "${board}" "build_${board}.log")
    case "${result}" in
        "RESULT ${board} TIMING-FAILED "*) ;;
        *) continue ;;
    esac
    if [ "${reroll}" = "0" ]; then
        note[$i]="not re-rolled: --no-reroll"
        continue
    fi
    wns=$(sed -n 's/.* WNS=\([^ ]*\).*/\1/p' <<< "${result}")
    whs=$(sed -n 's/.* WHS=\([^ ]*\).*/\1/p' <<< "${result}")
    if ! awk -v w="${wns}" -v h="${whs}" -v m="${max_miss}" \
            'BEGIN { exit !(w != "" && h != "" && w + 0 >= -m && h + 0 >= -m) }'; then
        note[$i]="not re-rolled: the miss is larger than REROLL_MAX_MISS=${max_miss} ns"
        continue
    fi
    # The re-roll continues from the checkpoints of this build, so they must be
    # newer than the journal of its Vivado session.
    run="CORE-${board}.runs/impl_1"
    b=$(lower "${board}")
    stale=""
    for f in "${run}/mega65_${b}_opt.dcp" "${run}/mega65_${b}_physopt.dcp" \
             "${run}/mega65_${b}_postroute_physopt.dcp"; do
        [ "${f}" -nt "build_${board}.jou" ] || stale="${f}"
    done
    if [ -n "${stale}" ]; then
        note[$i]="not re-rolled: ${stale} is missing or older than this build"
        continue
    fi
    echo "=== ${board}: re-roll started $(date) ==="
    vivado -mode batch -notrace -source reroll_bitstream.tcl \
           -log "build_${board}_reroll.log" -journal "build_${board}_reroll.jou" \
           -tclargs "${board}" "${jobs}" "${wns}" "${whs}"
    rerolled[$i]=1
done

# The result of a board is the last RESULT line in the log of its re-roll, or in
# the log of its build if there was no re-roll. make_release.py uses the same rule
# (_result_of_log). Keep the two in step.
echo
echo "=== Summary $(date) ==="
failed=0
for i in "${!boards[@]}"; do
    board=${boards[$i]}
    first=$(result_of "${board}" "build_${board}.log")
    [ -n "${first}" ] || first="RESULT ${board} FAILED - see build_${board}.log"
    final="${first}"
    if [ -n "${rerolled[$i]:-}" ]; then
        final=$(result_of "${board}" "build_${board}_reroll.log")
        [ -n "${final}" ] || final="RESULT ${board} REROLL-FAILED - see build_${board}_reroll.log"
    fi
    echo "${final}"
    if [ -n "${rerolled[$i]:-}" ]; then
        echo "    first pass: ${first#"RESULT ${board} "}"
        grep -h -e "^REROLL ${board} " -e "^GATE ${board}:" -e "^BUS-SKEW ${board}: no " \
            "build_${board}_reroll.log" 2>/dev/null | sed 's/^/    /'
    else
        grep -h -e "^GATE ${board}:" -e "^BUS-SKEW ${board}: no " \
            "build_${board}.log" 2>/dev/null | sed 's/^/    /'
    fi
    if [ -n "${note[$i]:-}" ]; then echo "    ${note[$i]}"; fi
    case "${final}" in
        "RESULT ${board} OK "*) ;;
        *) failed=1 ;;
    esac
done
exit "${failed}"
