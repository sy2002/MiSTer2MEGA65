# The build stops when the firmware does not fit into the ROM

- Kind: fix
- Area: build
- Size: M

## What goes wrong without it

The ROM of QNICE ends at `0x7000`, because the window to the devices starts there. A larger firmware assembles without an error. On the machine, the CPU then reads the content of a device instead of the code, and the Shell fails in strange ways.

`make_rom.sh` now stops when the firmware has more than 28,672 words, when the assembler or the C preprocessor reports an error, and when something stands behind `END_OF_ROM`. It prints the size, for example `Shell ROM: 23136/28672 words.` It removes the variables from the end of `m2m-rom.rom`, where they only made the ROM larger. A machine without a clipboard can build the firmware as well.

## Who needs it

Every core. The firmware grows with every feature that you take over, and the Amiga core has already used 96 percent of the ROM.

## Does your core have it?

Run this in the root of your core:

```
grep -c ROM_MAX_WORDS CORE/m2m-rom/make_rom.sh
```

A 0 means that you do not have it.

## Files

- `CORE/m2m-rom/make_rom.sh`, everything from the comment "Assemble and generate various output files" to the end
- `M2M/tools/asm_strrom.sh`, which it calls, and `M2M/vhdl/qnice_wrapper.vhd`, where it reads the size of the string ROM: both come with `feature-string-rom.md`
- `M2M/rom/tests/make_rom_test.py`

## How to take it over

1. In your `make_rom.sh`, replace the call of `../../M2M/QNICE/assembler/asm` and everything behind it by the end of the template's script. It also builds the string ROM, so take `feature-string-rom.md` in the same step, and make one commit of both. Keep the parts above it, where your core generates its own files, and take the lines `CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")" || exit 1` and `export LC_ALL=C` from the top of the template's script. With the first one it runs from every folder.
2. Make sure that the line with `END_OF_ROM` in your `m2m-rom.asm` is the last one before the variables. Code, strings and include files of your core belong above it. If they do not, the build stops and says so.
3. A comparison of the new `m2m-rom.rom` with the old one does not help: the messages have moved to the string ROM, so nearly every line is different. Run the suites `make-rom` and `strrom` instead.

A core that counts the lines of `m2m-rom.rom` to find the size, as the Game Boy core does, can drop that check. It counts the variables too and reports a full ROM too early.

## Test

`python3 M2M/rom/tests/make_rom_test.py` builds the firmware of your core and then small ones that are too large, have a gap, have code behind `END_OF_ROM` or do not assemble. It takes 20 to 40 seconds and needs the QNICE assembler (`CORE/make_qasm.sh`).

The test checks the complete `make_rom.sh` of the template, so it needs `fix-qasm-bootstrap.md` and `feature-string-rom.md`. Three of its functions test other cards. Without such a card the test says FAIL, although this change is right. Then remove the call of this function from `run` in `make_rom_test.py`:

- `ram_test` needs the constant `RMB_FILES` of `feature-remember-files.md` in `config.vhd` (0 is enough).
- `names_test` needs `tool-osm-const-export.md` and `feature-settings-flags.md`.
- `filters_test` needs `feature-filter-rom-device.md`.

## Origin

C64MEGA65 (`d232525c`, `d9f33076`), taken over by the Amiga core (`b110b18`), issue #81. Written by sy2002.
