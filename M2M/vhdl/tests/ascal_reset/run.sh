#!/usr/bin/env bash
# --------------------------------------------------------------------------------------------------
# MiSTer2MEGA65 Framework
#
# Bench: a reset in the middle of a write burst or a read request of the scaler, see
# tb_ascal_reset.vhd
#
#    ./run.sh [--keep]
#
# Runs the real files from the scaler down to the HyperRAM controller. The current ascal.vhd has to
# pass. Then the same bench runs without the two reset lines, together and one by one, and without
# the reset of the read request, and has to find the defect each time: this proves that the bench
# sees what it is made for.
#
# Ends with "RESULT: PASS" (exit status 0) or "RESULT: FAIL ..." (exit status 1).
# Needs nvc ($NVC) and Python 3. GHDL 5.1.1 stops with an internal error at the check that looks at
# a signal inside of the scaler.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
# --------------------------------------------------------------------------------------------------

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../../../.." && pwd)
NVC=${NVC:-nvc}

KEEP=0
case "${1:-}" in
   "") ;;
   --keep) KEEP=1 ;;
   *) echo "usage: $0 [--keep]"; exit 2 ;;
esac

fail() { echo "RESULT: FAIL $1"; exit 1; }

command -v "$NVC" >/dev/null 2>&1 || fail "$NVC not found"

BUILD=$(mktemp -d "${TMPDIR:-/tmp}/m2m-ascal-reset.XXXXXX") || fail "no build folder"
cleanup() { if [ $KEEP -eq 1 ]; then echo "build folder: $BUILD"; else rm -rf -- "$BUILD"; fi; }
trap cleanup EXIT

# The files of the design. Two of them need a small change for the simulation:
#    ascal.vhd             Two expressions are negative for a moment after the start, as long as
#                          the scaler has not seen a picture. The hardware wraps, a simulator stops.
#                          They get the wrap in writing.
#    hyperram_config.vhd   It waits 150 us after each reset. The bench presses reset more than a
#                          hundred times, so it waits 1.5 us here.
python3 - "$REPO/M2M/vhdl" "$BUILD" <<'EOF' || fail "a source file does not look as expected"
import sys

vhdl, build = sys.argv[1:]

def patch(source, target, changes):
    text = open(source, encoding="utf-8").read()
    for old, new in changes:
        if text.count(old) != 1:
            sys.exit("%s: found %d times, not once: %s" % (source, text.count(old), old.strip()))
        text = text.replace(old, new)
    open(target, "w", encoding="utf-8").write(text)

patch(vhdl + "/controllers/hyperram/hyperram_config.vhd", build + "/hyperram_config.vhd",
      [("C_INIT_DELAY : integer := 15000;", "C_INIT_DELAY : integer := 150;")])

wrap = [("          o_pshift<=o_off(0) -1;",
         "          o_pshift<=(o_off(0) + 15) MOD 16;"),
        ("            o_ihsizem<=o_ihsize + o_off(0) - 2;",
         "            o_ihsizem<=(o_ihsize + o_off(0) + 4094) MOD 4096;")]
request = ("\n      avl_write_i<='0';\n      avl_write_sync<='0';", "\n      avl_write_sync<='0';")
linebuf = ("\n      i_wr<='0';\n      i_wdelay<=0;", "\n      i_wdelay<=0;")
read = ("\n      avl_readack<='0';\n      avl_read_i<='0';", "\n      avl_readack<='0';")
for name, defects in (("current", []), ("both", [request, linebuf]),
                      ("request", [request]), ("linebuf", [linebuf]), ("read", [read])):
    patch(vhdl + "/av_pipeline/ascal.vhd", "%s/ascal_%s.vhd" % (build, name), wrap + defects)
EOF

# run <variant of ascal.vhd> <resets at a write> <resets at a read> [may-stop]: prints the counters.
# With may-stop the simulation may end before the last reset.
run() {
   local dir=$BUILD/$1
   local files=("$BUILD/ascal_$1.vhd"
                "$REPO/M2M/vhdl/memory/avm_decrease.vhd"
                "$REPO/M2M/vhdl/memory/avm_arbit.vhd"
                "$REPO/M2M/vhdl/memory/avm_arbit_general.vhd"
                "$REPO/M2M/vhdl/controllers/hyperram/hyperram_errata.vhd"
                "$BUILD/hyperram_config.vhd"
                "$REPO/M2M/vhdl/controllers/hyperram/hyperram_ctrl.vhd"
                "$HERE/tb_ascal_reset.vhd")
   mkdir -p "$dir"
   ( cd "$dir" &&
     "$NVC" --std=2008 -a "${files[@]}" &&
     "$NVC" --std=2008 -e -gG_OFFSETS="$2" -gG_READS="$3" tb_ascal_reset &&
     "$NVC" --std=2008 -r --ieee-warnings=off tb_ascal_reset ) > "$dir/log" 2>&1
   echo "--- ascal.vhd: $1"
   grep -o "reset at clock .*\|COUNTERS .*" "$dir/log"
   if [ "${4:-}" != may-stop ] && ! grep -q "COUNTERS " "$dir/log"; then
      grep -v -i "warning" "$dir/log" | tail -20
      fail "the simulation of '$1' did not finish"
   fi
}

# counter <variant> <name>
counter() { sed -n "s/.*COUNTERS .*$2=\([0-9]*\).*/\1/p" "$BUILD/$1/log"; }

run current 128 32
[ "$(counter current hits)" -ge 40 ] || fail "too few resets hit a write request, the bench proves nothing"
[ "$(counter current inread)" -ge 8 ] || fail "too few resets hit a read request, the bench proves nothing"
for c in phantom linebuf cut lost wrong idle dark; do
   [ "$(counter current $c)" = 0 ] || fail "the current ascal.vhd: $c=$(counter current $c)"
done

run both 64 0
for c in phantom linebuf cut lost; do
   [ "$(counter both $c)" != 0 ] || fail "without both reset lines the bench finds no error in '$c'"
done

run request 32 0
for c in phantom cut; do
   [ "$(counter request $c)" != 0 ] || fail "without the reset of avl_write_i the bench finds no error in '$c'"
done

run linebuf 32 0
[ "$(counter linebuf linebuf)" != 0 ] || fail "without the reset of i_wr the bench finds no error"

# The scaler gets an answer that it did not ask for and counts below zero, where a simulator stops
run read 0 8 may-stop
grep -q "of a read: request during the reset" "$BUILD/read/log" ||
   fail "without the reset of avl_read_i the bench finds no request during the reset"

echo "RESULT: PASS"
