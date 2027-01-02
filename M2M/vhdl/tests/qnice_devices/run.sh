#!/usr/bin/env bash
# This suite selects every device of the framework by its id and checks that the right one gets the
# access and answers (qnice_wrapper.vhd).
#
# QNICE puts every address on its bus, also while it reads nothing. A device that uses the address
# as an index has to check it, otherwise a simulation stops. So the suite walks through all addresses
# of the system info device (qnice_wrapper.vhd) and of the file loading registers (qnice_csr.vhd)
# and checks the answers.
#
# Needs GHDL ($GHDL or ghdl on the path) and Python 3. Runs for a few seconds.
#
# MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3

set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
ghdl=${GHDL:-ghdl}
flags="--std=08 -frelaxed"
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-qnice-devices.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}

# run_quiet <name> <command>: show the output of the command only if it fails
run_quiet() {
   local log="$work/$1.log"
   shift
   "$@" > "$log" 2>&1 || { sed 's/^/   /' "$log" | tail -20; return 1; }
}

# simulate <folder> <top unit> <last words of the test> [options]
simulate() {
   local lib=$1 unit=$2 words=$3
   shift 3
   run_quiet elaborate bash -c "cd '$lib' && '$ghdl' -e $flags $unit" || return 1
   run_quiet run bash -c "cd '$lib' && '$ghdl' -r $flags $unit $* --stop-time=100ms" || return 1
   grep -q "$words" "$work/run.log" || { sed 's/^/   /' "$work/run.log" | tail -20; return 1; }
   sed -n "s/.*(report note): /   /p" "$work/run.log"
}

command -v "$ghdl" > /dev/null || fail "GHDL not found"

# The firmware has the ids once more, as M2M$<name> in sysdef.asm. Both lists need the same names and
# numbers. Only the device C_DEV_OSM_CONFIG has another name there, M2M$CONFIG.
python3 - "$repo/M2M/vhdl/qnice_wrapper.vhd" "$repo/M2M/rom/sysdef.asm" <<'PYTHON' || fail "sysdef.asm and qnice_wrapper.vhd have different devices"
import re, sys
wrapper, sysdef = (open(name, encoding="latin-1").read() for name in sys.argv[1:])
vhdl = {name.replace("OSM_CONFIG", "CONFIG"): int(number, 16) for name, number in
        re.findall(r'^\s*constant\s+C_DEV_(\w+)\s*:[^:]*:=\s*x"([0-9A-Fa-f]{4})"', wrapper, re.M)}
names = sysdef[sysdef.index("\nM2M$RAMROM_DEV "):sysdef.index("\nM2M$RAMROM_4KWIN ")]
firmware = {name: int(number, 16) for name, number in
            re.findall(r"^M2M\$(\w+)\s+\.EQU\s+0x([0-9A-Fa-f]{4})", names, re.M) if name != "RAMROM_DEV"}
for name in sorted(set(vhdl) | set(firmware), key=lambda name: (vhdl.get(name, 0xFFFF), name)):
    if vhdl.get(name) != firmware.get(name):
        print("   %s: %s in qnice_wrapper.vhd, %s in sysdef.asm" % (name, *(
            "0x%04X" % where[name] if name in where else "missing" for where in (vhdl, firmware))))
print("%d device ids, the same in the firmware" % len(vhdl) if vhdl == firmware else "")
sys.exit(vhdl != firmware or not vhdl)
PYTHON

m2m="$repo/M2M/vhdl"
cut="$work/cut"
mkdir -p "$cut"

# The wrapper is the real one. The entities inside of it have empty bodies, and
# QNICE gets the body that contains the test. qnice_bus_test.vhd is analyzed after
# the empty bodies, and the simulator takes the last one.
parts=()
while IFS= read -r entity; do
   # relative paths, because the repository itself may lie below a folder named "tests"
   file=$(cd "$repo" && grep -rliE "^[[:space:]]*entity[[:space:]]+$entity[[:space:]]+is" M2M/vhdl CORE/vhdl |
          grep -v -e '/test/' -e '/tests/' | head -1)
   [ -n "$file" ] || fail "no source file for the entity $entity"
   python3 "$repo/M2M/tools/cut_entity.py" "$repo/$file" "$entity" "$cut/$entity.vhd" || fail "cannot cut the entity $entity"
   parts+=("$cut/$entity.vhd")
done < <(sed -n -E 's/^[^-]*:[[:space:]]*entity[[:space:]]+work\.([A-Za-z0-9_]+).*/\1/p' "$m2m/qnice_wrapper.vhd" | sort -u)

# The top unit: a second entity with the ports of the wrapper, around the real one. A port that has a
# signal of the same name in qnice_bus_test_pkg is connected to it.
python3 - "$repo" "$here/qnice_bus_test.vhd" "$cut/qnice_devices_top.vhd" <<'PYTHON' || fail "cannot write the top unit"
import re, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1] + "/M2M/tools")
import cut_entity, vhdl_reader
text = open(sys.argv[1] + "/M2M/vhdl/qnice_wrapper.vhd", encoding="latin-1").read()
code = cut_entity.blank_comments(text)
name, start, end = cut_entity.find_entities(code)[0]
entity = re.sub(r"(?i)\b" + name + r"\b", "qnice_devices_top", code[start:end])
signals = re.findall(r"^ *signal +(\w+)", open(sys.argv[2]).read(), re.M)
ports = [port.name for port in vhdl_reader.ports_of(code[start:end]).values()]
if not set(ports) & set(signals):
    sys.exit("no port has a signal")
lines = ["{0} => {1}{0}".format(port, "work.qnice_bus_test_pkg." if port in signals else "") for port in ports]
open(sys.argv[3], "w").write(entity + """
architecture bus_test of qnice_devices_top is
begin
   i_wrapper : entity work.qnice_wrapper
      generic map (G_BOARD => G_BOARD)
      port map (
         """ + ",\n         ".join(lines) + """);
end architecture bus_test;
""")
PYTHON

# The demo core has no automatically loaded ROM. The second run gives it two of them.
python3 - "$repo/CORE/vhdl/globals.vhd" "$cut/globals_roms.vhd" <<'PYTHON' || fail "cannot change globals.vhd"
import re, sys
text = open(sys.argv[1], encoding="latin-1").read()
values = {
    "C_CRTROMS_AUTO_NAMES": '"/m2m/kernal.rom" & ENDSTR & "/m2m/a;b--c.rom" & ENDSTR',
    "C_CRTROMS_AUTO_NUM": "2",
    "C_CRTROMS_AUTO": '(x"0000", x"0101", x"0003", x"0000", x"0001", x"0040", x"0004", x"0011", x"EEEE")',
}
for name, value in values.items():
    # a string may contain a semicolon
    pattern = r'(constant\s+' + name + r'\s*:[^;]*?:=)(?:"[^"\n]*"|--[^\n]*|[^;"])*;'
    text, count = re.subn(pattern, lambda m: m.group(1) + " " + value + ";", text)
    if count != 1:
        sys.exit("constant " + name + " not found")
open(sys.argv[2], "w", encoding="latin-1").write(text)
PYTHON

for run in demo roms; do
   lib="$work/$run"
   globals="$repo/CORE/vhdl/globals.vhd"
   [ $run = roms ] && globals="$cut/globals_roms.vhd"
   mkdir -p "$lib"
   # shellcheck disable=SC2086
   run_quiet analyze "$ghdl" -a $flags --workdir="$lib" \
      "$repo/M2M/QNICE/vhdl/tools.vhd" "$m2m/QNICE/qnice_globals.vhd" \
      "$m2m/controllers/HDMI/types_pkg.vhd" "$m2m/av_pipeline/video_modes_pkg.vhd" "$globals" \
      "${parts[@]}" "$here/qnice_bus_test.vhd" "$m2m/qnice_wrapper.vhd" "$cut/qnice_devices_top.vhd" || fail "analysis of qnice_wrapper.vhd"
   echo "device ids and system info device, globals.vhd: $run"
   simulate "$lib" qnice_devices_top "qnice_bus_test: done" -gG_BOARD=MEGA65_R6 || fail "qnice_wrapper.vhd ($run)"
done

lib="$work/csr"
mkdir -p "$lib"
# shellcheck disable=SC2086
run_quiet analyze "$ghdl" -a $flags --workdir="$lib" "$m2m/qnice_csr.vhd" "$here/qnice_csr_test.vhd" ||
   fail "analysis of qnice_csr.vhd"
echo "file loading registers"
simulate "$lib" qnice_csr_test "qnice_csr_test: done" || fail "qnice_csr.vhd"

echo "RESULT: PASS"
