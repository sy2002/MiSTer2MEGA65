# The build stops when the firmware does not fit into the ROM

- Kind: fix
- Area: build
- Size: M

## What goes wrong without it

The ROM of QNICE ends at `0x7000`, because the window to the devices starts there. A larger firmware assembles without an error. On the machine, the CPU then reads the content of a device instead of the code, and the Shell fails in strange ways.

`make_rom.sh` now stops when the firmware has more than 28,672 words, and when the assembler or the C preprocessor reports an error. It also stops when code or a text stands in the RAM, where the firmware does not find it, or a variable in the ROM, where every write to it is lost: an `#include` at the wrong place is enough. And it stops when `C_VDNUM`, `C_CRTROMS_MAN_NUM` or `C_CRTROMS_AUTO_NUM` in `globals.vhd` is no plain number: Vivado calculates `1 + 1`, but the script took the first number, and the core stopped with a fatal error at its start. It prints the size, for example `Shell ROM: 23136/28672 words.` It removes the variables from the end of `m2m-rom.rom`, where they only made the ROM larger. A machine without a clipboard can build the firmware as well.

## Who needs it

Every core. The firmware grows with every feature that you take over, and the Amiga core has already used 96 percent of the ROM.

## Does your core have it?

Run this in the root of your core:

```
grep -c ROM_MAX_WORDS CORE/m2m-rom/make_rom.sh
```

A 0 means that you do not have it. If it is another number, run this as well:

```
grep -c ROM_VARIABLE CORE/m2m-rom/make_rom.sh
```

A 0 means that you have only the older part, without the checks for code in the RAM, for a variable in the ROM and for the three amounts.

## Files

- `CORE/m2m-rom/make_rom.sh`, everything from the comment "Assemble and generate various output files" to the end, and `read_number` and `export_amount` with their calls in the part "Generate globals.asm"
- `M2M/tools/asm_strrom.sh`, which it calls, and `M2M/vhdl/qnice_wrapper.vhd`, where it reads the size of the string ROM: both come with `feature-string-rom.md`
- `M2M/rom/tests/make_rom_test.py`

## How to take it over

1. In your `make_rom.sh`, replace the call of `../../M2M/QNICE/assembler/asm` and everything behind it by the end of the template's script. It also builds the string ROM, so take `feature-string-rom.md` in the same step, and make one commit of both. Keep the parts above it, where your core generates its own files, and take the lines `CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")" || exit 1` and `export LC_ALL=C` from the top of the template's script. With the first one it runs from every folder.
2. In the part "Generate globals.asm", replace the three `awk` lines for `C_VDNUM`, `C_CRTROMS_MAN_NUM` and `C_CRTROMS_AUTO_NUM` by `read_number`, `export_amount` and its three calls, together with the lines that fill `vdrives_max` and `crtrom_man_max`. If your script has the function `export_number`, take the new one, which calls `read_number`. Then the lines below "Generate shell_fhandles.asm" that read the two amounts again, and turn 0 into 1, can go.
3. Make sure that the line with `END_OF_ROM` in your `m2m-rom.asm` is the last one before the variables. Code, strings and include files of your core belong above it. If they do not, the build stops and says so.
4. A comparison of the new `m2m-rom.rom` with the old one does not help: the messages have moved to the string ROM, so nearly every line is different. Run the suites `make-rom` and `strrom` instead.

A core that counts the lines of `m2m-rom.rom` to find the size, as the Game Boy core does, can drop that check. It counts the variables too and reports a full ROM too early.

## Test

`python3 M2M/rom/tests/make_rom_test.py` builds the firmware of your core and then small ones that are too large, have a gap, have code behind `END_OF_ROM` or behind the variables, have a variable in the ROM or do not assemble. It also changes the constants in the VHDL. It takes one to two minutes and needs the QNICE assembler (`CORE/make_qasm.sh`).

The test checks the complete `make_rom.sh` of the template, so it needs `fix-qasm-bootstrap.md` and `feature-string-rom.md`. Four of its functions test other cards. Without such a card the test says FAIL, although this change is right. Then remove the call of this function from `run` in `make_rom_test.py`:

- `ram_test` needs the constant `RMB_FILES` of `feature-remember-files.md` in `config.vhd` (0 is enough), and `tool-menu-checker.md` if it is not 0.
- `remembered_files_test` needs the lines with `REMEMBER_FILES` in `remembered_files.asm`, see `feature-remember-files.md`. Without that file it does nothing.
- `names_test` needs `tool-osm-const-export.md` and `feature-settings-flags.md`.
- `filters_test` needs `feature-filter-rom-device.md`.

## Origin

C64MEGA65 (`d232525c`, `d9f33076`), taken over by the Amiga core (`b110b18`), issue #81. Written by sy2002.
