#!/usr/bin/env bash
# Checks the stub libraries: GHDL and nvc accept them, the behavioral models do what README.md says,
# and the files of M2M that use Xilinx parts analyze against them.
#
#    run.sh [ghdl|nvc]
#
# Without an argument the script uses every simulator that is there ($GHDL and $NVC, or ghdl and nvc
# on the path). Runs for a few seconds.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3

set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
ghdl=${GHDL:-ghdl}
nvc=${NVC:-nvc}
only=${1:-}
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-stubs.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}

# quiet <command>: show the output of the command only if it fails
quiet() {
   "$@" > "$work/log" 2>&1 || { sed 's/^/   /' "$work/log" | tail -20; return 1; }
}

# files that use the Xilinx libraries, with the packages that they need
m2m="$repo/M2M/vhdl"
users=("$repo/M2M/QNICE/vhdl/tools.vhd" "$m2m/av_pipeline/video_modes_pkg.vhd" "$repo/CORE/vhdl/globals.vhd"
       "$m2m/cdc_stable.vhd" "$m2m/clk_m2m.vhd" "$m2m/vdrives.vhd" "$m2m/memory/axi_fifo.vhd"
       "$m2m/controllers/HDMI/video_out_clock.vhd" "$m2m/controllers/HDMI/serialiser_10to1_selectio.vhd"
       "$m2m/controllers/M65/audio.vhd" "$m2m/controllers/M65/max10.vhdl"
       "$m2m/controllers/hyperram/hyperram_tx.vhd" "$m2m/controllers/hyperram/hyperram_fifo.vhd"
       "$m2m/controllers/hyperram/hyperram_rx.vhd")

# clock ratios for the FIFO: about the same speed, slow reader, slow writer
ratios=("5000 5003" "5000 17100" "17100 5000")

# configurations for the clock cycles of the FIFO. G_PAUSE is how long it takes no words after a reset
fifo_tests=("-gG_STAGES=2 -gG_PAUSE=29" "-gG_STAGES=3 -gG_PAUSE=37" "-gG_COMMON=true -gG_PAUSE=5"
            "-gG_S_HALF_PS=5000 -gG_M_HALF_PS=17100 -gG_PAUSE=58" "-gG_S_HALF_PS=21500 -gG_M_HALF_PS=5000 -gG_PAUSE=19")

if [ "$only" != nvc ] && command -v "$ghdl" > /dev/null; then
   cd "$work" && mkdir ghdl && cd ghdl || exit 1
   echo "GHDL"
   quiet "$ghdl" -a --std=08 --work=unisim "$here/unisim_vcomponents.vhd" || fail "GHDL: unisim"
   quiet "$ghdl" -a --std=08 --work=xpm "$here/xpm_vcomponents.vhd" || fail "GHDL: xpm"
   quiet "$ghdl" -a --std=08 -frelaxed -P. "$here/stubs_test.vhd" "$here/fifo_test.vhd" "${users[@]}" || fail "GHDL: analysis"
   echo "   ${#users[@]} files analyzed"
   quiet "$ghdl" -e --std=08 -frelaxed -P. stubs_test || fail "GHDL: elaboration"
   for ratio in "${ratios[@]}" common; do
      if [ "$ratio" = common ]; then
         options="-gG_COMMON=true"
      else
         options="-gG_S_HALF_PS=${ratio% *} -gG_M_HALF_PS=${ratio#* }"
      fi
      # shellcheck disable=SC2086
      quiet "$ghdl" -r --std=08 -frelaxed -P. stubs_test $options --stop-time=20ms || fail "GHDL: models ($options)"
      grep -q "stubs_test: done" "$work/log" || fail "GHDL: the test of the models did not end ($options)"
   done
   quiet "$ghdl" -e --std=08 -frelaxed -P. fifo_test || fail "GHDL: elaboration"
   for options in "${fifo_tests[@]}"; do
      # shellcheck disable=SC2086
      quiet "$ghdl" -r --std=08 -frelaxed -P. fifo_test $options --stop-time=1ms || fail "GHDL: clock cycles of the FIFO ($options)"
      grep -q "fifo_test: done" "$work/log" || fail "GHDL: the test of the FIFO did not end ($options)"
   done
   echo "   models: ok"
fi

if [ "$only" != ghdl ] && command -v "$nvc" > /dev/null; then
   cd "$work" && mkdir nvc && cd nvc || exit 1
   echo "nvc"
   quiet "$nvc" --std=2008 --work=unisim -a "$here/unisim_vcomponents.vhd" || fail "nvc: unisim"
   quiet "$nvc" --std=2008 --work=xpm -a "$here/xpm_vcomponents.vhd" || fail "nvc: xpm"
   quiet "$nvc" --std=2008 -L . -a --relaxed "$here/stubs_test.vhd" "$here/fifo_test.vhd" "${users[@]}" || fail "nvc: analysis"
   echo "   ${#users[@]} files analyzed"
   for ratio in "${ratios[@]}" common; do
      if [ "$ratio" = common ]; then
         options="-gG_COMMON=true"
      else
         options="-gG_S_HALF_PS=${ratio% *} -gG_M_HALF_PS=${ratio#* }"
      fi
      # shellcheck disable=SC2086
      quiet "$nvc" --std=2008 -L . -e --no-save $options stubs_test -r --stop-time=20ms || fail "nvc: models ($options)"
      grep -q "stubs_test: done" "$work/log" || fail "nvc: the test of the models did not end ($options)"
   done
   for options in "${fifo_tests[@]}"; do
      # shellcheck disable=SC2086
      quiet "$nvc" --std=2008 -L . -e --no-save $options fifo_test -r --stop-time=1ms || fail "nvc: clock cycles of the FIFO ($options)"
      grep -q "fifo_test: done" "$work/log" || fail "nvc: the test of the FIFO did not end ($options)"
   done
   echo "   models: ok"
fi

[ -d "$work/ghdl" ] || [ -d "$work/nvc" ] || fail "no simulator found: ${only:-GHDL or nvc}"
echo "RESULT: PASS"
