# Settings that have no line in the menu

- Kind: feature
- Area: menu
- Size: S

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
- `M2M/rom/tests/settings_file_test.py` and the tool that it uses, `shell_emu.py`

## How to take it over

1. Take over `feature-menu-512-items.md` and `tool-osm-const-export.md` first.
2. Add `OPTM_FLAGS` to `config.vhd`, with 0 if your core has no flags. It has to be there: `make_rom.sh` stops without it.
3. In `make_rom.sh`, take the function `export_number` and its call, the line for `OPTM_FLAG_` and the exception for it in `export_names`.
4. Take the five places in `options.asm` together: the check of the number of lines, the size of the file, the loops that load and save, and `ROSM_CHANGES`. In the last two, the test "is this a menu line?" has to come before the tables of `config.vhd` are read, because they end with the menu.
5. Take the limit in `tools.asm`, too: `_M2M$GOSSTTNG`, which `M2M$GET_SETTING` and `M2M$SET_SETTING` call, has to accept `OPTM_SIZE + OPTM_FLAGS` settings. Without this, the first use of a flag stops the Shell with a fatal error, although the check above says that you have the feature. The sum can be 512 at most.
6. With one flag more, the settings file is one byte longer. An old file is not accepted any more, so make a new one with `M2M/tools/make_config.sh` and give the file a new name with each version of your core.
7. Test programs that include `tools.asm` or pieces of `options.asm` have to define `OPTM_FLAGS`.

## Test

`python3 run_tests.py settings-file menu-start menu-bits`

## Origin

C64MEGA65, issue #213, commit `b3c704d0` by sy2002, 2026-12-17. The test is new.
