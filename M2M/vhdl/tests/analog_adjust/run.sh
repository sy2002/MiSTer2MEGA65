#!/usr/bin/env bash
# --------------------------------------------------------------------------------------------------
# MiSTer2MEGA65 Framework
#
# Benches: position and overscan of the analog VGA picture
#
#    ./run.sh [quick|full] [--keep]
#
#    tb_analog_overscan.vhd     analog_overscan.vhd alone: each edge moves by its offset
#    tb_analog_positioner.vhd   analog_positioner.vhd alone, with six rasters
#    tb_analog_adjust.vhd       both together with the sync reshaper in analog_pipeline.vhd, at the
#                               pins of the VGA connector
#
# quick, for the gate, leaves out some runs. full has all of them, and one of the positioner with the
# real numbers of a core that has 54 MHz and PAL timing. The other rasters are small.
#
# check_overscan.py tests analog_overscan.vhd with many more rasters, and check_analog_pins.py the
# whole path with the real scandoubler.
#
# Ends with "RESULT: PASS" (exit status 0) or "RESULT: FAIL ..." (exit status 1).
# Needs nvc ($NVC).
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
# --------------------------------------------------------------------------------------------------

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../../../.." && pwd)
AV=$REPO/M2M/vhdl/av_pipeline
NVC=${NVC:-nvc}

KEEP=0
FULL=0
for a in "$@"; do
   case "$a" in
      quick) FULL=0 ;;
      full) FULL=1 ;;
      --keep) KEEP=1 ;;
      *) echo "usage: $0 [quick|full] [--keep]"; exit 2 ;;
   esac
done

fail() { echo "RESULT: FAIL $1"; exit 1; }

command -v "$NVC" >/dev/null 2>&1 || fail "$NVC not found"

BUILD=$(mktemp -d "${TMPDIR:-/tmp}/m2m-analog-adjust.XXXXXX") || fail "no build folder"
cleanup() { if [ $KEEP -eq 1 ]; then echo "build folder: $BUILD" >&2; else rm -rf -- "$BUILD"; fi; }
trap cleanup EXIT
cd "$BUILD" || fail "no build folder"

"$NVC" --std=2008 -a "$AV/video_modes_pkg.vhd" "$REPO/M2M/vhdl/tdp_ram.vhd" \
   "$REPO/M2M/vhdl/2port2clk_ram.vhd" "$AV/vga_osm.vhd" "$AV/vga_recover_counters.vhd" \
   "$AV/video_overlay.vhd" "$AV/vga_sync_reshaper.vhd" "$AV/analog_positioner.vhd" \
   "$AV/analog_overscan.vhd" "$HERE/models.vhd" "$AV/analog_pipeline.vhd" \
   "$HERE/tb_analog_overscan.vhd" "$HERE/tb_analog_positioner.vhd" "$HERE/tb_analog_adjust.vhd" \
   > analysis.log 2>&1 || { tail -20 analysis.log; fail "the files do not analyze"; }

BAD=0
RUNS=0
# run <name> <bench> [-g...]
run() {
   local name=$1 bench=$2 log
   shift 2
   RUNS=$((RUNS + 1))
   log="$BUILD/log.txt"
   "$NVC" --std=2008 -e "$@" "$bench" > "$log" 2>&1 &&
      "$NVC" --std=2008 -r --ieee-warnings=off --stop-time=5sec "$bench" >> "$log" 2>&1
   if grep -q "TB PASSED" "$log" && ! grep -q "FAIL" "$log"; then
      echo "ok    $name"
   else
      echo "FAIL  $name"
      grep -i "fail\|error\|fatal" "$log" | head -8
      BAD=$((BAD + 1))
   fi
}

run "overscan"                              tb_analog_overscan
run "overscan, VBLANK changes with HBLANK"  tb_analog_overscan -gG_VBLANK_EARLY=true
run "overscan, interlaced"                  tb_analog_overscan -gG_INTERLACED=true

run "position, doubled and interlaced"      tb_analog_positioner -gG_DOUBLED=true -gG_FIELD_X2=125
if [ $FULL -eq 1 ]; then
   run "position, longer HSYNC behind it"      tb_analog_positioner -gG_HS_WIDTH=40
   run "position, progressive"                 tb_analog_positioner
   run "position, interlaced"                  tb_analog_positioner -gG_FIELD_X2=125
   run "position, fields of 62 and 63 lines"   tb_analog_positioner -gG_FIELD_X2=125 -gG_VS_QUANT=true
   run "position, doubled"                     tb_analog_positioner -gG_DOUBLED=true
   run "position, 54 MHz with 625 lines at 50 Hz" tb_analog_positioner -gG_SHORT=true -gG_P=3456 \
      -gG_WH=254 -gG_FIELD_X2=625 -gG_DE_ON=562 -gG_DE_OFF=3374 -gG_LINE_A=22 -gG_LINE_B=310
fi

FONT=-gG_FONT=$REPO/M2M/font/Anikki-8x8-m2m.rom
run "analog pipeline with sync reshaper"    tb_analog_adjust "$FONT"
run "VGA_ADJUST is false"                   tb_analog_adjust "$FONT" -gG_ADJUST=false
[ $FULL -eq 0 ] || run "analog pipeline without it" tb_analog_adjust "$FONT" -gG_RESHAPE=false

[ $BAD -eq 0 ] || fail "$BAD of $RUNS runs"
echo "RESULT: PASS"
