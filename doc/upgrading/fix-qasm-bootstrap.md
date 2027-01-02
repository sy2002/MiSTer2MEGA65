# A fresh clone can build its assembler, and a missing assembler is an error

- Kind: fix
- Area: build
- Size: S

## What goes wrong without it

The programs of the QNICE assembler are not in git. When they are missing, `make_rom.sh` prints an error but ends with status 0. Vivado takes that for a success and builds a bitstream with an old firmware, or with none.

`make_qasm.sh` builds the assembler, and also the two files `sysdef.asm` and `monitor.def` that the firmware includes from QNICE. You do not need the complete QNICE toolchain with its C compiler for that.

## Who needs it

Every core.

## Does your core have it?

Run this in the root of your core:

```
git ls-files CORE/make_qasm.sh
sed -n '/assembler\/qasm/,/^fi/p' CORE/m2m-rom/make_rom.sh | grep -w exit
```

The first command has to print the name of the file. The second one has to print `exit 1`. If it prints `exit` alone, your build does not stop.

## Files

- `CORE/make_qasm.sh`
- `CORE/m2m-rom/make_rom.sh`, the check at the top
- `.gitignore`
- `M2M/rom/tests/make_rom_test.py`, which comes with `fix-rom-ceiling-guard.md`

## How to take it over

1. Copy `CORE/make_qasm.sh` and keep it executable.
2. Remove the line `CORE/make_qasm.sh` from `.gitignore`. Otherwise git does not offer you the new file, and it is missing in the next clone.
3. Take the check at the top of `make_rom.sh`. The important part is `exit 1`.

The script needs a C compiler and Perl, and the path of the clone must not contain a space, because the scripts of QNICE cannot handle one. Run it again after an update of the submodule `M2M/QNICE`.

## Test

Take the assembler away and build the firmware. The build has to end with status 1:

```
mv M2M/QNICE/assembler/qasm M2M/QNICE/assembler/qasm.away
( cd CORE/m2m-rom && ./make_rom.sh ); echo "status $?"
mv M2M/QNICE/assembler/qasm.away M2M/QNICE/assembler/qasm
```

`python3 M2M/rom/tests/make_rom_test.py` has this case, too. The test comes with `fix-rom-ceiling-guard.md` and expects the complete `make_rom.sh` of the template. In a core that has only this card it ends at its first case with `RESULT: FAIL the firmware of the core builds`, although this change is right.

There is no automatic test for `make_qasm.sh`. Rename `M2M/QNICE/assembler/qasm`, run the script and build the firmware.

## Origin

C64MEGA65: `CORE/make_qasm.sh` (`bc763594`) and the exit status in `make_rom.sh`. The step that builds the files of the QNICE Monitor is new in the template. The scripts are by sy2002.
