#!/usr/bin/env bash
# --------------------------------------------------------------------------------------------------
# MiSTer2MEGA65 Framework
#
# Bench: MiSTer's output stage ("Audio improvements") as av_pipeline.vhd uses it, see README.md
#
#    ./run.sh [--keep]
#
#    --keep  keeps the build folder (the samples, the logs, the parameters read from the sources)
#
# Runs the real audio_out.v and iir_filter.v with the generic, the sample_rate and the coefficients
# that stage.py reads from av_pipeline.vhd, framework.vhd and globals.vhd, and checks that the stage
# delivers one clean sample for every sample that HDMI and the DAC take. mutants.py in this folder
# shows that the bench can fail.
#
# Ends with "RESULT: PASS" (exit status 0) or "RESULT: FAIL ..." (exit status 1).
# Requirements: Icarus Verilog (iverilog and vvp in the PATH, or $IVERILOG and $VVP), Python 3.
# REPO selects another source tree (mutants.py uses it). Runtime one to three minutes.
#
# done by sy2002 in 2026 and licensed under GPL v3
# --------------------------------------------------------------------------------------------------

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=${REPO:-$(cd "$HERE/../../../.." && pwd)}

KEEP=${KEEP:-0}
for a in "$@"; do
   case "$a" in
      --keep) KEEP=1 ;;
      *) echo "usage: $0 [--keep]"; exit 2 ;;
   esac
done

BUILD=$(mktemp -d "${TMPDIR:-/tmp}/m2m-audio-out.XXXXXX") && [ -n "$BUILD" ] && [ -d "$BUILD" ] ||
   { echo "RESULT: FAIL no build folder"; exit 1; }

echo "=== the output stage of av_pipeline.vhd"
python3 "$HERE/stage.py" --repo "$REPO" --build "$BUILD"
RC=$?

if [ "$KEEP" = 1 ]; then
   echo "build directory kept: $BUILD"
else
   rm -rf "$BUILD"
fi
exit $RC
