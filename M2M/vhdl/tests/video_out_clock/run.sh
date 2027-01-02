#!/usr/bin/env bash
# --------------------------------------------------------------------------------------------------
# MiSTer2MEGA65 Framework
#
# Bench: a long press of the reset button and the pixel clock of HDMI, see
# tb_video_out_clock_reset.vhd
#
#    ./run.sh [--keep]
#
# The current video_out_clock.vhd has to pass. Then the same bench runs with four broken copies and
# has to find the defect of each: this proves that it sees what it is made for.
#
#    at_once      the reset stops the MMCM and skips the switch to the backup clock
#    no_wait      the MMCM is reset one clock after the switch is requested
#    early_write  the registers of the MMCM are written while it is not in reset
#    late_count   the reset does not go through SYNC1, and cfg_cnt sees it one clock later than the
#                 other registers, as after a slow route: the path of the reset has no timing
#
# Ends with "RESULT: PASS" (exit status 0) or "RESULT: FAIL ..." (exit status 1).
# Needs nvc ($NVC) and Python 3.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
# --------------------------------------------------------------------------------------------------

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../../../.." && pwd)
NVC=${NVC:-nvc}
SOURCE=$REPO/M2M/vhdl/controllers/HDMI/video_out_clock.vhd

KEEP=0
case "${1:-}" in
   "") ;;
   --keep) KEEP=1 ;;
   *) echo "usage: $0 [--keep]"; exit 2 ;;
esac

fail() { echo "RESULT: FAIL $1"; exit 1; }

command -v "$NVC" >/dev/null 2>&1 || fail "$NVC not found"

BUILD=$(mktemp -d "${TMPDIR:-/tmp}/m2m-video-out-clock.XXXXXX") || fail "no build folder"
cleanup() { if [ $KEEP -eq 1 ]; then echo "build folder: $BUILD"; else rm -rf -- "$BUILD"; fi; }
trap cleanup EXIT

# The broken copies
python3 - "$SOURCE" "$BUILD" <<'EOF' || fail "video_out_clock.vhd does not look as expected"
import sys

RESET = "      if rsti_s = '1' then                                 -- full reset\n"
SWITCH = "        clk_mux   <= '0';                                  -- Switch to alternate clock\n"
COUNT = "        cfg_cnt   <= \"11\";\n"
STATE = "        cfg_state <= RESET_WAIT;\n"
COPIES = {
    "at_once": [
        (SWITCH + COUNT + STATE, "        cfg_rst   <= '1';\n        cfg_state <= RESET;\n"),
        ("  mmcm_rst <= cfg_rst;\n", "  mmcm_rst <= cfg_rst or rsti;\n")],
    "no_wait": [
        (SWITCH + COUNT, SWITCH + "        cfg_cnt   <= \"00\";\n")],
    "early_write": [
        (SWITCH + COUNT + STATE, SWITCH + COUNT + "        cfg_state <= RESET;\n")],
    "late_count": [
        ("begin\n\n  MAIN:", "  signal rsti_late    : std_logic := '0';\nbegin\n\n  MAIN:"),
        (SWITCH + COUNT, SWITCH),
        (RESET, "      rsti_late <= rsti;\n"
                "      if rsti_late = '1' then cfg_cnt <= \"11\"; end if;\n"
                "      if rsti = '1' then\n")],
}
source = open(sys.argv[1], encoding="utf-8").read()
for name, changes in COPIES.items():
    text = source
    for old, new in changes:
        if text.count(old) != 1:
            sys.exit("found %d times, not once:\n%s" % (text.count(old), old))
        text = text.replace(old, new)
    open("%s/%s.vhd" % (sys.argv[2], name), "w", encoding="utf-8").write(text)
EOF

# run <name> <file with video_out_clock> <severity>: prints the findings, status 0 if the bench
# passes. The simulation ends at the first message of this severity.
run() {
   local dir=$BUILD/$1
   local nvc=("$NVC" --std=2008 --work="work:$dir/work" -L "$dir")
   mkdir -p "$dir"
   ( "$NVC" --std=2008 --work="unisim:$dir/unisim" -a "$HERE/unisim_models.vhd" &&
     "${nvc[@]}" -a "$REPO/M2M/vhdl/cdc_stable.vhd" "$2" "$HERE/tb_video_out_clock_reset.vhd" &&
     "${nvc[@]}" -e tb_video_out_clock_reset &&
     "${nvc[@]}" -r --stop-time=100ms --exit-severity="$3" tb_video_out_clock_reset
   ) > "$dir/log" 2>&1
   echo "--- video_out_clock.vhd: $1"
   grep -o "long press: unlocked edges.*\|sweep: [0-9]* cases.*" "$dir/log"
   grep -o "FAIL  .*" "$dir/log" | head -6
   if ! grep -q "TB PASSED\|FAIL  " "$dir/log"; then
      tail -20 "$dir/log"
      fail "the simulation of '$1' did not finish"
   fi
   grep -q "TB PASSED" "$dir/log"
}

# broken <name> <finding>: the bench has to stop at this finding
broken() {
   run "$1" "$BUILD/$1.vhd" error && fail "the bench does not find the defect of $1"
   grep -q "FAIL  .*$2" "$BUILD/$1/log" || fail "the bench finds something else in $1"
}

run current "$SOURCE" failure || fail "the current video_out_clock.vhd"
broken at_once     "clko pauses for more than 100 ns"
broken no_wait     "an edge of the unlocked MMCM reaches the scaler"
broken early_write "a write to the MMCM while its RST is low"
broken late_count  "an edge of the unlocked MMCM reaches the scaler"

echo "RESULT: PASS"
