# OSM_SEL_POST gets the key again

- Kind: fix
- Area: menu
- Size: S

## What goes wrong without it

The callback `OSM_SEL_POST` is promised the key of the user in `R10`: Return or Space. For a line that mounts a drive it gets 0 instead, and for a line that loads a ROM it gets 1, because `OPTM_CB_SEL` uses `R10` for the mode of `HANDLE_MOUNTING` in between. So code like "after Space on drive 8" never runs. For all other lines, `R10` has whatever `OSM_SEL_PRE` has left there.

## Who needs it

Every core whose `OSM_SEL_POST` looks at `R10`, or whose `OSM_SEL_PRE` changes `R10`.

## Does your core have it?

Run this in the root of your core:

```
grep -n -B 1 'RSUB *OSM_SEL_POST, 1' M2M/rom/options.asm
```

You have it if the line in front of the call copies a register to `R10`. The C64, Amiga and Game Boy cores do not have it.

## Files

- `M2M/rom/options.asm`: `OPTM_CB_SEL`
- `CORE/m2m-rom/m2m-rom.asm`: the comments of `OSM_SEL_POST` and `OSM_SEL_PRE`
- `M2M/rom/tests/select_post_test.py` and its entry in `M2M/rom/tests/suite.json`, and `shell_emu.py`, `shell_emu.c`, `shell_devices.vhd`, `make_rom_test.py` and `mkfat32.py` in the same folder, which the test uses

## How to take it over

1. In `OPTM_CB_SEL`, save the key at the beginning, next to the copies of `R8` and `R9`: `MOVE R10, R7`. Check that `R7` is free there until `OSM_SEL_POST` returns, in the register bank in front of `INCRB`.
2. Copy it back with `MOVE R7, R10` in front of `RSUB OSM_SEL_POST, 1`.
3. Save `R10` in the same way around `OSM_SEL_PRE`: `MOVE R10, R2` behind the copies of `R8` and `R9` there, and `MOVE R2, R10` behind the label `_OPTMC_START`. Then `HANDLE_MOUNTING` gets the right key, also when `OSM_SEL_PRE` changes the register.
4. Take the comment of `OSM_SEL_POST`. It also says what `R9` means for each kind of line: for a drive or a ROM it is the state from before the file browser, so read the bit of the line with `M2M$GET_SETTING` if you need to know whether a file is mounted.

## Test

`python3 run_tests.py select-post` selects a line of each kind with both keys and by a keyboard shortcut, and compares what the two callbacks get.

The suite runs the complete firmware, so it needs more than this card: `feature-string-rom.md`, `feature-settings-flags.md`, `feature-keyboard-shortcuts.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. Without them it stops with a message like `config.vhd: the constant OPTM_FLAGS is there 0 times`. Then leave it out and try the change by hand.

## Origin

Found by reading while the chapter about the menu was written. Repaired and tested in the template by sy2002.
