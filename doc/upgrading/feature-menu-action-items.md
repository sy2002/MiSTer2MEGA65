# Menu lines that start an action

- Kind: feature
- Area: menu
- Size: M

## What you get

A flag `OPTM_G_ACTION` for a menu line that does something once, like "Format disk" or "Reload settings", instead of holding a setting. An ordinary switch is wrong for such a line: its bit stays 1, the settings file remembers it, and the core does the same again at its next start. With the flag

- the bit is 1 only for a moment, and the mark in the menu disappears afterwards
- the settings file always has a 0 for the line, and a 1 in an old file is ignored
- the line is no reason to save the settings

The firmware can do the work in `OSM_SEL_POST`, or the hardware of the core looks for the rising edge of the bit. The bit is 1 for at least 1.3 ms, which is enough for each clock above 10 kHz. "New game" in the demo core is such a line: the process `p_menu_main` in `mega65.vhd` looks for the edge.

## Who needs it

Every core with a menu line that starts something.

## Does your core have it?

Run this in the root of your core:

```
grep -n OPTM_G_ACTION CORE/vhdl/config.vhd
```

If it finds nothing, you do not have it. The C64, Amiga and Game Boy cores do not have it. The Amiga core clears the bit of its line "Reload Screen Config" by hand in `OSM_SEL_POST`.

## Files

- `CORE/vhdl/config.vhd`: `OPTM_G_ACTION`, `OPTM_GTC`, the type `OPTM_GTYPE`, the answer for `SEL_OPTM_GROUPS`
- `M2M/rom/menu.asm`: `OPTM_ACTION`
- `M2M/rom/options.asm`: `ROSM_NO_SETTING` and its four callers, `OPTM_CB_SEL`
- `M2M/rom/tools.asm`: `WAIT_PULSE`
- `M2M/rom/tests/menu_action_test.py` and `menu_action_tb.vhd`, their entry in `M2M/rom/tests/suite.json`, `shell_emu.c` (the command `history`)
- `menu_bits_test.py`, `menu_bits_test.asm`, `rosm_save_test.asm`, `settings_file_test.py`, `help_menu_test.py` and `help_menu_test.asm` in the same folder
- `CORE/vhdl/tests/config/config_test.py`

## How to take it over

1. In `config.vhd`, take the constant `OPTM_G_ACTION` (`16#40000000#`) and the comment "Lines that start an action". Set `OPTM_GTC` to 31.
2. Change the type of the entries: `type OPTM_GTYPE is array (0 to OPTM_SIZE - 1) of natural;`. The old range `0 to 2**OPTM_GTC - 1` cannot be calculated with 31 bits, because it does not fit into an integer.
3. In the answer for `SEL_OPTM_GROUPS`, put bit 30 of the entry into bit 11 of the word. The four zeros behind bit 12 become this bit and three zeros. The group number stays in the bits 7 to 0.
4. Take `OPTM_ACTION` from `menu.asm`. If your `config.vhd` has another free bit in this word, both have to use the same one.
5. In `options.asm`, take the routine `ROSM_NO_SETTING`. It says whether a line mounts a drive, loads a ROM or starts an action. Four places ask it: the loop that reads the settings file (`_HLP_CA_13`), the loop that reads the default settings (`_HLP_S1`), `ROSM_CHANGES` and `ROSM_SAVE`. In the last two it replaces the separate checks for `OPTM_G_MOUNT_DRV` and `OPTM_G_LOAD_ROM`. The lines with `OPTM_FLAGS` in these places belong to `feature-settings-flags.md`, also the one behind `_HLP_CA_13`. Without that card leave them out, otherwise the firmware does not assemble.
6. In `OPTM_CB_SEL`, take the lines in front of `_OPTMC_PRE` and the block `_OPTMC_ACTION`, and let the jump behind `OSM_SEL_POST` go to `_OPTMC_ACTION`. The block calls `WAIT_PULSE` of `tools.asm`, which waits until the bit has arrived in the core. It measures the time with the cycle counter of QNICE.
7. Mark your lines: `OPTM_G_Format + OPTM_G_SINGLESEL + OPTM_G_ACTION`, each with a group of its own. Remove code that clears the bit by hand. Do not combine the flag with `OPTM_G_STDSEL`, and let no other line depend on it.
8. In hardware, use the rising edge of the bit in the clock domain of your core, not its level. If your core has `OPTM_PAUSE` = `true`, the whole pulse comes while the core is paused, so the logic that sees the edge must not stop then.
9. If your core has the tests of the list above, take their changes, too. Without the ones in `help_menu_test.py` and `help_menu_test.asm` the suite `help-menu` fails.

The number of lines and the size of the settings file do not change.

## Test

`python3 run_tests.py menu-action` runs the complete firmware with small menus and sends the shortest pulse through the clock domain crossings into a clock of 10 kHz. `python3 run_tests.py config-menu` checks the tables of your `config.vhd`, `menu-bits` and `rosm-save` the loops that load and save the settings.

The four suites test more than this card. In a core without the other cards they stop, or they say FAIL although your change is right. So leave out a suite until your core has what it needs:

- `menu-action`: `feature-string-rom.md`, `feature-settings-flags.md`, `feature-keyboard-shortcuts.md`, `feature-warning-windows.md`, `feature-osm-deps.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`.
- `config-menu`: `feature-osm-deps.md`, `feature-menu-512-items.md`, and the switch `RESET_KEEP` of `fix-gencfg-r7.md`.
- `menu-bits`: `feature-menu-512-items.md`.
- `rosm-save`: `feature-keyboard-shortcuts.md` and `fix-menu-close-two-drives.md`.

Without `menu-action` try it by hand: select the line two times. Each time the action has to start once, and the mark has to disappear.

The type with `natural` was simulated with GHDL and nvc. It was not synthesized.

## Origin

Asked for in issue #77. Written for the template by sy2002.
