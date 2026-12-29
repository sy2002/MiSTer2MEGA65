#!/usr/bin/env bash
# Build the QNICE assembler for this machine, and the QNICE files that the
# firmware includes. None of them is in git, so run this once after cloning,
# after an update of M2M/QNICE, and when another operating system has compiled
# its own assembler into the same folder.
#
# done by sy2002 in 2026 and licensed under GPL v3

cd "$(dirname "${BASH_SOURCE[0]}")/../M2M/QNICE" || exit 1

if [ ! -f assembler/qasm.c ]; then
    echo "ERROR: M2M/QNICE is empty. Run: git submodule update --init --recursive"
    exit 1
fi

if command -v cc > /dev/null 2>&1; then
    compiler=cc
elif command -v gcc > /dev/null 2>&1; then
    compiler=gcc
else
    echo "ERROR: no C compiler found, neither cc nor gcc."
    exit 1
fi

if ! command -v perl > /dev/null 2>&1; then
    echo "ERROR: Perl not found. QNICE needs it to make the header files of its emulator."
    exit 1
fi

case "$PWD" in
    *[[:space:]]*)
        echo "ERROR: the path of this clone contains a space: $PWD"
        echo "       The scripts of QNICE cannot handle that. Move the clone to another folder."
        exit 1 ;;
esac

"$compiler" assembler/qasm.c -o assembler/qasm || exit 1
"$compiler" assembler/qasm2rom.c -o assembler/qasm2rom -std=c99 || exit 1

# The firmware includes sysdef.asm and monitor.def, the emulator sysdef.h. They
# come from the QNICE Monitor. Its script does not report errors, so we look at
# what it made.
cd monitor || exit 1
rm -f monitor.out ../dist_kit/sysdef.asm ../dist_kit/monitor.def ../dist_kit/sysdef.h
./compile_and_distribute.sh
for file in monitor.out ../dist_kit/sysdef.asm ../dist_kit/monitor.def ../dist_kit/sysdef.h; do
    if [ ! -s "$file" ]; then
        echo "ERROR: building the QNICE Monitor failed, there is no $(basename "$file")."
        exit 1
    fi
done
