# The tables of the HDMI filters leave the firmware ROM

- Kind: feature
- Area: firmware
- Size: S

## What you get

The ROM of the firmware ends at 28,672 words, and a table of an HDMI filter takes 256 of them. The firmware never executes a table, it only copies it into the scaler. So the tables now live in a block RAM of their own, which QNICE reads as device `0x0008`. The five tables of the eight filters no longer take 1,280 words of the ROM, and there is room for three tables of your core. The price is one block RAM of 36 Kbit.

## Who needs it

Every core that has the eight HDMI filters or tables of its own.

## Does your core have it?

Run this in the root of your core:

```
grep -rn 'C_DEV_[A-Z0-9_]*VFILTERS' M2M/vhdl CORE/vhdl
```

- No output: you do not have it.
- `C_DEV_VFILTERS` in `M2M/vhdl/qnice_wrapper.vhd`: you have it.
- `C_DEV_C64_VFILTERS` in `CORE/vhdl`: this is the version of the C64 core. Its block RAM is a device of the core and holds three of the five tables. The other two are still in the firmware ROM.

## Files

- `M2M/tools/make_filter_rom.sh`: writes the file for the block RAM
- `CORE/m2m-rom/make_rom.sh`: the part "Generate video_filters.rom", which calls it
- `M2M/vhdl/qnice_wrapper.vhd`: `C_DEV_VFILTERS`, `C_VFILTERS_ADDR_WIDTH`, `C_VFILTERS_FILE`, `qnice_vfilters_data`, the instance `i_vfilters`, and its line in the process `qnice_ramrom_devices`
- `M2M/rom/sysdef.asm`: `M2M$VFILTERS`
- `M2M/rom/filters.asm`: the numbers of the slots `M2M$VF_*`, and no more `#include` of a table
- `M2M/rom/tools.asm`: `M2M$LOAD_POLYPHASE` and `_M2M$LOAD_TABLE`
- the tests: `M2M/rom/tests/hdmi_filters_test.asm`, `hdmi_filters_test.py`, `polyphase_test.asm`, `polyphase_test.exp` and `make_rom_test.py` (`filters_test`), and `M2M/tools/tests/video_filters/` (`make_rom_test`). An older `polyphase_test.asm` does not assemble with the new `tools.asm` and `filters.asm`

## How to take it over

1. Take the files and the pieces. If your `make_rom.sh` is much older, it is enough to call `make_filter_rom.sh` anywhere in front of the assembler and to stop when it fails.
2. `make_rom.sh` writes `video_filters.rom` into `CORE/m2m-rom`, next to `m2m-rom.rom`. Vivado reads it when it builds the block RAM. The project does not need a new file, because `synth_pre.tcl` runs `make_rom.sh` before every synthesis. Make sure that git ignores the file (`CORE/m2m-rom/*.rom` in `.gitignore`).
3. The order of the tables is written down twice: in `make_filter_rom.sh` and in the constants `M2M$VF_*` in `filters.asm`. Change both together. The test `hdmi_filters_test.py` finds a difference.
4. If your core has the version of the C64 core, remove its device: the entity `video_filters` with its instance and its files, `C_DEV_C64_VFILTERS`, the part in `make_rom.sh`, `_LHF_STREAM` and the constants `C64_FLT_*`.
5. If your firmware uses the labels of the tables, such as `LANCZOS2_12`, replace them by the slots, here `M2M$VF_LANCZOS`. `M2M$LOAD_POLYPHASE` accepts both a slot and a pointer. So a table that is not in the block RAM can stay in the firmware ROM: include its file in your `m2m-rom.asm`.

To add a table of your core, write its `.asm` file into `CORE_FILTERS` in `make_rom.sh`, with its path as seen from `CORE/m2m-rom`: `CORE_FILTERS=(../../M2M/video_filters/SharpBilinear_080.asm)`. The first one gets the slot `M2M$VF_CORE`. `M2M/video_filters/README.md` explains how to make a table.

A trap: a simulation that contains `qnice_wrapper.vhd` needs the file, too. Run `make_rom.sh` first, or change the path as `hdmi_filters_test.py` does.

## Test

`python3 run_tests.py hdmi-filters video-filters make-rom polyphase`

`video-filters` needs only this card and the folder `M2M/video_filters/` of `feature-hdmi-filters.md`. The others need more:

- `polyphase`: the file `M2M/rom/strrom.asm` of `feature-string-rom.md`. Your core does not have to use the string ROM for it.
- The suite of `feature-hdmi-filters.md`: this card and `feature-menu-512-items.md`, because it selects the menu lines 300 and 511.
- `make-rom`: everything that the `make_rom.sh` of the template does, that is `fix-rom-ceiling-guard.md`, `feature-string-rom.md`, `feature-settings-flags.md`, `tool-osm-const-export.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. In a core with less it says FAIL although this change is right.

## Origin

C64MEGA65, commit `f1d16004` by sy2002. New in the template: the block RAM is a device of the framework and holds all tables, and the core can add its own.
