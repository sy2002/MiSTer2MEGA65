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
#   RESULT R6 TIMING-FAILED WNS=.. WHS=.. BUS-SKEW=..
#   RESULT R6 SIGNOFF-FAILED WNS=.. WHS=..
#
# WNS is the worst setup slack and WHS the worst hold slack, in ns. BUS-SKEW is
# there if setup and hold are met and a bus skew constraint is not: the bits of a
# word that crosses between two clocks arrive too far apart. After
# SIGNOFF-FAILED the lines "GATE R6: .." below the result name the problems, for
# example a constraint that does not find its object, see signoff_gates.tcl. The
# complete log of a board is build_R?.log. The exit code is 0 only if every board
# is OK.
#
# Ctrl-C stops the run together with everything that Vivado has started. For a
# run in the background, "kill <number of build_all.sh>" does the same. Then
# there is no summary, and the exit code is 130 (Ctrl-C) or 143 (kill).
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
#   REROLL_MAX_MISS=<ns>  largest setup, hold or bus skew miss that gets
#                         re-rolled (default 0.3); a bigger miss is a real
#                         timing problem
#   STOP_WAIT=<s>         seconds that Vivado gets to end after Ctrl-C, before it
#                         is ended by force (default 10)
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

# Vivado starts processes of its own for the synthesis and the implementation. They
# do not end with it, and without help they go on for hours after a Ctrl-C. So
# Vivado runs as a background job with "set -m", which gives it a process group of
# its own, and a signal to this script ends the whole group.
#
# This works with the old bash 3.2 of macOS, too, which has no setsid. The terminal
# belongs to the script then, so Vivado must not read from it.
run_vivado() {
    set -m
    vivado -mode batch -notrace "$@" < /dev/null &
    set +m
    wait $!
}

# The process groups of the processes $@ and of all processes below them: a child
# may have a group of its own. Never 0 or 1, because "kill -- -1" hits everything.
groups_below() {
    ps -A -o pid= -o ppid= -o pgid= | awk -v tops="$*" '
        BEGIN { n = split(tops, list, " "); for (i = 1; i <= n; i++) top[list[i]] = 1 }
        { parent[$1] = $2; group[$1] = $3 }
        END {
            for (p in parent) {
                q = p
                while (!(q in top) && (q in parent) && q > 1) q = parent[q]
                if (q in top && group[p] > 1) found[group[p]] = 1
            }
            for (g in found) print "group=" g
        }'
}

# If nobody can read the output of this script any more, an echo fails, and the bash
# 3.2 of macOS prints its text again in every $( .. ) that follows. So a number from
# there counts only if it is the last job or has "group=" in front of it.
stop_vivado() {
    local top="" groups word g tops seconds=0
    set +u                                  # $! does not exist before the first job
    for word in $(jobs -p); do
        [ "${word}" != "$!" ] || top=${word}
    done
    [ -n "${top}" ] || return 0
    groups=${top}
    for word in $(groups_below "${top}"); do
        case "${word}" in group=*) groups="${groups} ${word#group=}" ;; esac
    done
    for g in ${groups}; do kill -TERM -- "-${g}" 2>/dev/null; done
    while :; do
        tops=${groups}
        groups=""
        for g in ${tops}; do kill -0 -- "-${g}" 2>/dev/null && groups="${groups} ${g}"; done
        [ -n "${groups}" ] || return 0
        [ "${seconds}" -lt "${STOP_WAIT:-10}" ] || break
        sleep 1
        seconds=$((seconds + 1))
    done
    for g in ${groups}; do kill -KILL -- "-${g}" 2>/dev/null; done
}

# A message on the way out. Behind a pipe, for example to tee, Ctrl-C ends the reader
# as well, and then SIGPIPE would end this script before Vivado is stopped. In a
# subshell the message can fail without any effect on the script.
say() { ( trap '' PIPE; echo "$1" ) >&2 2>/dev/null; }

# nohup keeps SIGHUP away from the script, also with this trap.
stopped() {
    trap '' HUP INT QUIT TERM
    say ""
    say "=== Stopping, this can take ${STOP_WAIT:-10} seconds ==="
    stop_vivado
    say "=== Stopped $(date), a board that was not finished has no result ==="
    exit "$1"
}
trap 'stopped 129' HUP
trap 'stopped 130' INT
trap 'stopped 131' QUIT
trap 'stopped 143' TERM

for board in "${boards[@]}"; do
    # If Vivado does not start, the log of an earlier run must not answer for
    # this one. The re-roll files of an earlier run describe an older bitstream.
    rm -f "build_${board}.log" "build_${board}_reroll.log"
    rm -f "CORE-${board}.runs/impl_1/mega65_$(lower "${board}")_reroll"*
    echo "=== ${board}: build started $(date) ==="
    run_vivado -source build_bitstream.tcl \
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
    skew=$(sed -n 's/.* BUS-SKEW=\([^ ]*\).*/\1/p' <<< "${result}")
    if ! awk -v w="${wns}" -v h="${whs}" -v s="${skew}" -v m="${max_miss}" \
            'BEGIN { exit !(w != "" && h != "" && w + 0 >= -m && h + 0 >= -m && s + 0 >= -m) }'; then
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
    run_vivado -source reroll_bitstream.tcl \
               -log "build_${board}_reroll.log" -journal "build_${board}_reroll.jou" \
               -tclargs "${board}" "${jobs}" "${wns}" "${whs}" ${skew:+"${skew}"}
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
