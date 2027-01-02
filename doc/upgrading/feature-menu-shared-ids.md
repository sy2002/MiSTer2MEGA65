# Several switches can share a menu group

- Kind: feature
- Area: menu
- Size: S

## What you get

A block of switches that belong together needs only one group number, for example five switches for the memory of a machine, or the three lines "Unmount X on reset" to "Unmount Z on reset" in the demo core. Each switch keeps its own mark in the menu, its own bit and its own byte in the settings file, because all of this belongs to the line and not to the group. The Shell has always worked like this. Now it is a rule that a core can rely on, with a test and a check.

The rules:

- Only plain switches (`OPTM_G_SINGLESEL`) can share a number. A line that mounts a drive, loads a ROM, opens a help page or starts an action needs a number of its own, because the Shell takes the first line with the number. So does each choice.
- All of them use the same constant. Two constants with the same number are a mistake for `check_menu.py`.
- No other line can depend on a shared number.
- If one of the switches depends on another group, all of them have to depend on this group. The items can be different.
- `OSM_SEL_PRE` and `OSM_SEL_POST` get only the number, and on or off. Read the bits with `M2M$GET_SETTING` to find out which switch the user has changed. In `OSM_SEL_PRE` the bits still have the old state.
- `SC$PRESS` selects the first switch with the number. If this line is hidden or in a submenu, it selects nothing, also when another one is visible.

## Who needs it

Every core that has many switches, or that shares a number already.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/rom/tests/menu_shared_test.py
```

If the file exists, you have the test. The behavior is the same in the C64, Amiga and Game Boy cores and in all older versions of the Shell.

## Files

- `CORE/vhdl/config.vhd`: the comment above the constants of the menu groups
- `M2M/tools/check_menu.py`: `Check.shared`, see `tool-menu-checker.md`
- `M2M/rom/tests/menu_shared_test.py` and its entry in `M2M/rom/tests/suite.json`. The tools that it uses come with `feature-settings-flags.md` and `feature-menu-nested.md` (`menu_model.py`)

## How to take it over

1. Take the comment and the test. The firmware does not change.
2. Take `check_menu.py`, which enforces the rules.
3. If a callback of your core compares the group number of a shared number, let it read the bits.

## Test

`python3 run_tests.py menu-shared check-menu`. `menu-shared` switches lines with the same number in the complete firmware, saves the settings and starts the core again.

For this it builds the firmware and runs it in the QNICE emulator. So it needs `feature-string-rom.md`, `feature-settings-flags.md`, `feature-keyboard-shortcuts.md`, `feature-osm-deps.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. In a core without them leave it out: this card changes nothing in the firmware. `check-menu` is the suite of `tool-menu-checker.md`.

## Origin

Asked in issue #40, because the VIC-20 core does it with the switches for its memory. The rules and the test were written for the template by sy2002.
