# Settings that have no line in the menu

- Kind: feature
- Area: menu
- Size: M

## What you get

Your core can remember something that the user does not see in the menu, for example "do not show this warning again". Such a setting is called a flag. `config.vhd` lists the flags behind the menu:

```vhdl
constant OPTM_FLAGS       : natural := 1;
constant OPTM_FLAG_WARN_X : natural := 0;
```

Flag n is bit `OPTM_SIZE + n` of the menu bits and byte `OPTM_SIZE + n` of the settings file. The firmware reads and writes it like a menu line, with `M2M$GET_SETTING` and `M2M$SET_SETTING`. It is 0 until something sets it, and it costs no memory of the menu.

## Who needs it

Every core that wants the warning windows or that has something else to remember.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'OPTM_FLAGS' M2M/rom/options.asm
```

If it finds nothing, you do not have it.

## Files

- `CORE/vhdl/config.vhd`: the constant `OPTM_FLAGS`
- `CORE/m2m-rom/make_rom.sh`: passes `OPTM_FLAGS` and the names `OPTM_FLAG_...` on to the firmware
- `M2M/rom/options.asm`: the size of the menu and of the settings file, loading, saving and the search for changes
- `M2M/rom/tools.asm`: the limit in `M2M$GET_SETTING` and `M2M$SET_SETTING`
- `M2M/rom/strings.asm`: the message about the size of the menu
- `M2M/tools/make_config.sh`: the size of the settings file
- `M2M/rom/tests/settings_file_test.py`, and the tools that this test and others like it use: `shell_emu.py`, `shell_emu.c`, `shell_devices.vhd`, `make_rom_test.py` and `mkfat32.py` in the same folder

## How to take it over

1. Take over `feature-menu-512-items.md` and `tool-osm-const-export.md` first.
2. Add `OPTM_FLAGS` to `config.vhd`, with 0 if your core has no flags. It has to be there: `make_rom.sh` stops without it.
3. In `make_rom.sh`, take the functions `read_number` and `export_number` and the call for `OPTM_FLAGS`, the line for `OPTM_FLAG_` and the exception for it in `export_names`.
4. Take the five places in `options.asm` together: the check of the number of lines, the size of the file, the loops that load and save, and `ROSM_CHANGES`. The loops and `ROSM_CHANGES` ask the routine `ROSM_NO_SETTING` whether a line holds a setting. It says "yes" for every flag before it reads the tables of `config.vhd`, because they end with the menu. The routine and the constant `OPTM_ACTION` in `menu.asm`, which it uses, belong to `feature-menu-action-items.md`: take that card along, or at least these two. Leave out what belongs to `feature-remember-files.md` until you take that card: the line with `RMB_CFG_BYTES` in the check of the size, and the calls of `RMB$...`. Otherwise the firmware does not assemble.
5. Take the limit in `tools.asm`, too: `_M2M$GOSSTTNG`, which `M2M$GET_SETTING` and `M2M$SET_SETTING` call, has to accept `OPTM_SIZE + OPTM_FLAGS` settings. Without this, the first use of a flag stops the Shell with a fatal error, although the check above says that you have the feature. The sum can be 512 at most.
6. With one flag more, the settings file is one byte longer. An old file is not accepted any more, so make a new one with `M2M/tools/make_config.sh` and give the file a new name with each version of your core.
7. Test programs that include `tools.asm` or pieces of `options.asm` have to define `OPTM_FLAGS`.

## Test

`python3 run_tests.py settings-file menu-start menu-bits`

The suites also need other cards. Without them they stop, or they say FAIL although your change is right:

- `settings-file` builds the complete firmware and runs it in the QNICE emulator: `feature-string-rom.md`, `feature-keyboard-shortcuts.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`.
- `menu-start`: `feature-osm-deps.md` and the cards that it needs.
- `menu-bits`: the routine `ROSM_NO_SETTING`, see step 4.

## Origin

C64MEGA65, issue #213, commit `b3c704d0` by sy2002, 2026-12-17. The test is new.
