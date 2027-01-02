# Warning windows: explain a risky setting before it is switched on

- Kind: feature
- Area: menu
- Size: L

## What you get

Some settings have side effects that surprise people. When the user selects such a line, a window that fills the screen explains what can happen. Nothing has changed at this moment, and the machine keeps running.

- To go on, the user presses cursor left, right, up and down, one after the other. So nobody does it by accident.
- Space, Run/Stop and Enter go back.
- F13 and then Enter ticks "Do not show this warning again". The tick is saved together with the settings.

If the setting resets the machine, the window can also wait until all virtual drives have saved their data. The reset would lose it otherwise.

In the demo core, "Sync: Raw" in the submenu for HDMI shows such a window.

## Who needs it

Every core with settings that can make software fail, reset the machine or leave the user without a picture.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/rom/warnings.asm
```

If the file is not there, you do not have it.

## Files

- `M2M/rom/warnings.asm`: the windows; included at the end of `M2M/rom/shell.asm`
- `M2M/rom/vdrives.asm`: from `VD_ANY_DIRTY` to `_VDAD_DRV_C1`
- `CORE/m2m-rom/warning_windows.asm`: which selection needs a warning, and the texts
- `CORE/m2m-rom/m2m-rom.asm`: the call of `WARN_PRE` in `OSM_SEL_PRE`, and the `#include`
- `CORE/vhdl/config.vhd`: one flag for each warning, `OPTM_FLAG_WARN_...`
- `M2M/rom/tests/warnings_test.py`, and the entries for `WARN$WAIT` and `WARN$CONFIRM` in `strrom_test.py`

## How to take it over

1. Take over these cards first: `feature-string-rom.md`, `feature-keyboard-shortcuts.md`, `feature-settings-flags.md` and `feature-select-cancel.md`.
2. Copy `warnings.asm` and its `#include`, which stands between `#ifdef RELEASE` and `#endif`: a firmware that runs in RAM has no room for the windows. Take the lines from `VD_ANY_DIRTY` to the `RET` behind `_VDAD_DRV_C1`, they belong together. `WARN$CONFIRM` calls `RMB$IS_AUTO`, which belongs to `feature-remember-files.md`. Until you take that card, leave out the call and the branch behind it, otherwise the firmware does not assemble. The same holds for the question `SDG$TELL` in the loop of `WARN$WAIT`, which belongs to `fix-sd-slot-guard.md`: until you take that card, leave out the four lines from `RSUB SDG$TELL, 1` to `RBRA _WARNW_OPEN, C`.
3. Copy `warning_windows.asm` and write your own `WARN_PRE`. The file has two examples of the demo core. "Sync: Raw" is the pattern for a warning. "White ball" is a window that only says why a line does not work at the moment. Take it out as the head of the file says, if your core has no use for it. For a warning, compare the group and the item, and call `WARN$CONFIRM` with the text, the number of the flag, and 1 in `R10` if the setting resets the machine. Then connect it in `OSM_SEL_PRE` as `m2m-rom.asm` does. It has to come before everything else in there. `WARN$CONFIRM` asks the drives with `VD_ANY_DIRTY`, and it does so again after it has drawn the menu: a drive can hand in a block meanwhile, and the reset would take it away. If you take the steps one by one instead, follow the rule in the comment of `VD_ANY_DIRTY`: this question comes last, and the reset follows at once. Do not call `HANDLE_IO` in between. It looks at the drives first and may then write a sector to the SD card, and a block that comes in this time is lost.
4. **Mind the size of the screen.** The window needs 45 x 33 characters, that is `VGA_DX`/16 and `VGA_DY`/16 in `globals.vhd`. A screen of 720 x 540 pixels or more has them. On a smaller screen the Shell stops with "The screen is too small" when a window opens. Then change the positions at the beginning of `warnings.asm` and shorten the texts at its end. The size of the letters that the user selects does not matter: it changes the pixels, not the number of characters.
5. A line of your text has at most 42 characters. The title is line 2, the text has the lines 4 to 17. The suite `warnings` checks the texts of `warning_windows.asm`.
6. With the flags the settings file becomes longer. Make a new one with `M2M/tools/make_config.sh`.
7. A keyboard shortcut that writes a setting itself with `M2M$SET_SETTING` shows no window. One that uses `SC$PRESS` does.

The firmware grows by about 550 words, and the string ROM by about 1,900 characters without the texts of your core. These are the texts of all windows in `warnings.asm`, also of the ones that later cards use.

## Test

`python3 run_tests.py warnings strrom bank-depth`

`strrom` belongs to `feature-string-rom.md`. It compares lines of `shell.asm` with the template, so without `fix-sd-slot-guard.md` take `strrom_test.py` from another commit, as the section "Test" of that card says.

`warnings` also tests the question at `_HM_MOUNTED` of `fix-load-wait.md`: without it the suite says FAIL although this change is right, because Space takes a disk out of its drive while a block of it waits. The suite also needs the constants `RMB_FILES` and `RMB_PATH_SIZE` of `feature-remember-files.md` in `config.vhd`. Until you take that card, write these two lines into the file:

```vhdl
constant RMB_FILES         : natural := 0;
constant RMB_PATH_SIZE     : natural := 256;
```

## Origin

C64MEGA65, issue #213, commits `b3c704d0`, `b59bbda0` and `f4179b06` by sy2002, 2026-12-17. New in the template: `WARN$CONFIRM`, which does what every warning needs, the check of the screen size, and a shorter test.
