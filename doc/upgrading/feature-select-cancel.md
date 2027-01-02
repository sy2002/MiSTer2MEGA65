# The core can refuse a selection in the menu

- Kind: feature
- Area: menu
- Size: S

## What you get

Sometimes a selection is wrong at this moment, or the user changes his mind in a warning window. The callback `OSM_SEL_PRE` can now return `OSM_SEL_CANCEL` in `R8`. Then the Shell restores the state from before the selection, draws the menu again and does nothing else. The hardware has not seen the new setting, and `OSM_SEL_POST` does not run.

In the demo core, "White ball" is refused in this way while a ROM is loaded, and a window says why (`WARN_PRE` in `CORE/m2m-rom/warning_windows.asm`).

Without this change, every value in `R8` except 0 is a fatal error, and a core can only select the old item again with `M2M$FORCE_MENU`. The Shell then goes on as if it was a normal selection.

## Who needs it

Every core that wants to say no to a selection. The warning windows need it, see `feature-warning-windows.md`.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'OSM_SEL_CANCEL' M2M/rom/options.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/options.asm`: `_OPTMC_CANCEL` in `OPTM_CB_SEL`
- `M2M/rom/sysdef.asm`: the constant `OSM_SEL_CANCEL`
- `CORE/m2m-rom/m2m-rom.asm`: the comment of `OSM_SEL_PRE`
- `M2M/rom/tests/select_cancel_test.py`. The tools that it uses come with `feature-settings-flags.md` and `feature-menu-nested.md` (`menu_model.py`)

## How to take it over

1. Take the constant, the comparison behind the call of `OSM_SEL_PRE` and the block `_OPTMC_CANCEL`.
2. The block looks at `OPTM_DIRECT`, a variable of `feature-keyboard-shortcuts.md`. Without the shortcuts, leave these three lines out, so that the menu is always drawn again.
3. In your `OSM_SEL_PRE`, decide before anything else changes. Return `R8` = `OSM_SEL_CANCEL` and `R9` = 0.
4. A line that mounts a drive or loads a ROM can be refused as well: the file browser does not open. Only "Close Menu" cannot be refused: the menu closes whatever `OSM_SEL_PRE` returns.
5. The first two instructions of the block clear `SC_P_DONE`. So `SC$PRESS` returns 0 when the core has refused the line, and a shortcut does not report a change that did not happen. Without the shortcuts, leave them out as well.

## Test

`python3 run_tests.py select-cancel`

The test builds the complete firmware and runs it in the QNICE emulator. So it also needs `feature-string-rom.md`, `feature-settings-flags.md`, `feature-keyboard-shortcuts.md`, `feature-osm-deps.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. Without them it stops at once. Then leave it out and try by hand a line that your `OSM_SEL_PRE` refuses: the menu has to look as before.

## Origin

C64MEGA65, issue #213, commit `b3c704d0` by sy2002, 2026-12-17. The test is new.
