# The drives keep working while the menu closes

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

Each time the user closes the menu, the Shell waits a third of a second, so that the core does not see the last key. In this time it serves no virtual drive. A machine that reads from a disk image at this moment waits as well, and a drive or a loader that gives up after a few hundred milliseconds reports an error.

## Who needs it

Every core with virtual drives, and every core that does work in `HANDLE_CORE_IO`.

## Does your core have it?

Run this in the root of your core:

```
grep -n WAIT333MS_IO M2M/rom/options.asm
```

If it finds nothing, you do not have it. The C64, Amiga and Game Boy cores do not have it.

## Files

- `M2M/rom/tools.asm`: `WAIT333MS_IO`
- `M2M/rom/options.asm`: the label `_HLP_RET` in `HELP_MENU`
- `M2M/rom/tests/menu_close_test.py` and its entry in `M2M/rom/tests/suite.json`, `shell_emu.c` (the commands `read` and `stamp`) with `shell_emu.py`, `shell_devices.vhd`, `make_rom_test.py` and `mkfat32.py`, `help_menu_test.asm`, `shortcuts_test.asm` and `polyphase_test.asm`

## How to take it over

1. Take the routine `WAIT333MS_IO`. It calls `HANDLE_IO` until the time is over, and it measures the time with the cycle counter, because `HANDLE_IO` can take any time. Keep `WAIT333MS` for the other places that call it.
2. At `_HLP_RET`, call `WAIT333MS_IO` instead of `WAIT333MS`. Do not remove the wait: without it the core sees the Return key that has closed the menu.
3. If your core has the tests `help-menu` and `shortcuts`, their stand-in for the wait gets the new name. `polyphase_test.asm` includes the whole `tools.asm`, so it needs a stand-in for `HANDLE_IO`.

## Test

`python3 run_tests.py menu-close` runs the complete firmware. The machine asks for a block at the moment when the user closes the menu, in three ways, and for a second one while the Shell waits. Each block has to come at once, and the waiting time has to be as long as before.

The suite runs the complete firmware, so it needs more than this card: `feature-string-rom.md`, `feature-settings-flags.md`, `feature-keyboard-shortcuts.md`, `fix-menu-key-shortcut.md` (one of the three ways is the key F9, which must not run its shortcut), and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. Without them it stops with a message like `config.vhd: the constant OPTM_FLAGS is there 0 times`. Then leave it out and try the change by hand.

## Origin

Found by reading in a review of the documentation. Repaired and tested in the template by sy2002.
