# The firmware gets the names of menu lines, menu groups and devices

- Kind: tool
- Area: build
- Size: S

## What you get

The bit of a menu item is the number of its line. When you add a line, all bits behind it move, and a firmware that has such a number in its code works with the wrong line. With this change `make_rom.sh` reads the constants out of the VHDL files of the core and writes them into `osm_const.asm`. The firmware uses names, and the names always have the numbers of the VHDL.

| In the VHDL | In the firmware |
| --- | --- |
| `C_MENU_HDMI_ZOOM` in `mega65.vhd` | `OSM_HDMI_ZOOM` |
| `OPTM_G_Filter` in `config.vhd` | `OPTM_G_Filter` |
| `C_DEV_DEMO_VD` in `globals.vhd` | `DEV_DEMO_VD` |

Each constant has to stand on a line of its own with a plain number. The build stops when it cannot read one of them, and when there are none for the menu. The flags of the menu in `config.vhd`, for example `OPTM_G_HELP`, get no name: these are the values above `16#FF#`, and `OPTM_G_TEXT` and `OPTM_G_CLOSE`.

## Who needs it

Every core with firmware of its own that works with menu lines, for example in `OSM_SEL_POST`.

## Does your core have it?

Run this in the root of your core:

```
grep -n osm_const CORE/m2m-rom/make_rom.sh
```

If it finds nothing, you do not have it. The C64, Amiga and Game Boy cores have an older version. Its names start with `C64_`, `AEXP_` or `GBC_`, and it skips a constant that it cannot read without a word.

## Files

- `CORE/m2m-rom/make_rom.sh`: the part "Generate osm_const.asm"
- `CORE/m2m-rom/m2m-rom.asm`: the include of `osm_const.asm`
- `.gitignore`: `CORE/m2m-rom/osm_const.asm`
- `M2M/rom/tests/make_rom_test.py`, the function `names_test`

## How to take it over

1. Take the three pieces. The script needs the line `export LC_ALL=C` at its top: without it the `awk` of macOS stops at an umlaut in a VHDL file that is written in Latin-1. `osm_const.asm` belongs in front of `END_OF_ROM`. It takes no room in the ROM.
2. Replace the numbers in your firmware by names.
3. If your core has the older version, you can keep its names: change the third argument of `export_names`, for example `C64_OSM_` instead of `OSM_`. Code from the template then needs your names as well.

## Test

`python3 run_tests.py make-rom`. The function `names_test` in `make_rom_test.py` has the cases of this card.

The suite tests the complete `make_rom.sh` of the template. It passes only in a core that also has `fix-qasm-bootstrap.md`, `fix-rom-ceiling-guard.md`, `feature-string-rom.md`, `feature-settings-flags.md` and `feature-filter-rom-device.md`, and in `config.vhd` the constant `RMB_FILES` of `feature-remember-files.md`. 0 is enough. With another number the suite also needs `tool-menu-checker.md`, and if there is a file `remembered_files.asm`, it needs the lines with `REMEMBER_FILES` in there. Without one of them it says FAIL, although this change is right; without the string ROM this happens at the first case, `the firmware of the core builds`. Then build the firmware and compare `CORE/m2m-rom/osm_const.asm` with the constants in your VHDL files.

## Origin

The C64, Amiga (AExp) and Game Boy cores (gbc4mega65) by sy2002. New in the template: the neutral names, the devices, and the check that no constant is lost.
