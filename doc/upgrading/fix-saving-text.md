# Two drives that save at the same time get their own names back

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

While a virtual drive has unsaved data, its menu line shows `<Saving>`. The Shell keeps the old text of the line and puts it back when the drive is ready. There is one place for this text, for all drives together. When two drives save at the same time, the first one gets the name of the second one back, and it keeps the wrong name until the next mount.

Now each drive has a place of its own. The second part of the fix matters for keyboard shortcuts: when an image was mounted while the menu was closed, and the drive already saves when the menu opens, the line came back without its label, for example `GAME.D64` instead of `8:GAME.D64`.

## Who needs it

Every core with more than one virtual drive that can be written to. The second part is for every core that has `feature-keyboard-shortcuts.md`, also with one drive.

## Does your core have it?

Run this in the root of your core:

```
grep -c 'Parking slots' M2M/rom/shell_vars.asm
```

A 0 means that you do not have it.

## Files

- `M2M/rom/options.asm`: the check of the memory in `HELP_MENU` (behind `_HLP_HEAP1_OK`), and the cases 2a and 2b in `OPTM_CB_SHOW`
- `M2M/rom/shell_vars.asm`: the comment at `OPTM_HEAP`
- `CORE/m2m-rom/m2m-rom.asm`: the comment at `MENU_HEAP_SIZE`
- `M2M/rom/tests/drive_lines_test.asm`, `drive_lines_test.py`, `menu_model.py`, and the entry in `suite.json`
- `M2M/tools/check_menu.py`, see `tool-menu-checker.md`

## How to take it over

1. Take all three places in `options.asm`. The check of the memory and the two cases belong together: with only one of them, the Shell writes behind the memory that the menu has reserved.
2. The menu needs `OPTM_DX + 2` more words on its heap for each drive after the first one. When there is not enough room, the Shell stops with "Heap corruption: Hint: OPTM_HEAP_SIZE", but only when the user opens the menu. So run `python3 M2M/tools/check_menu.py`: it does the calculation for your core and prints how much is free. If it is too small, make `MENU_HEAP_SIZE` in your `m2m-rom.asm` larger and both `HEAP_SIZE` smaller by the same number. Correct the calculation in the comment behind each `HEAP_SIZE` as well, for example `; 29184 - 1024 = 28160`: the script compares it with the two numbers.
3. If your own code uses `OPTM_HEAP_LAST`: it points to the place of drive 0 now, and the place of drive n is `n` times `@SCR$OSM_O_DX` words behind it.

## Test

`python3 run_tests.py drive-lines menu-rules`. In `drive-lines`, three drives save in every order, with short and long names, and the test looks at the text of each line. `menu-rules` checks the heap of the menu.

`drive-lines` needs the menu engine of `feature-menu-nested.md`. In a core with an older one it does not assemble: then leave it out. `menu-rules` is the script of `tool-menu-checker.md`.

## Origin

C64MEGA65, commits `41898742`, `8b9a2ad4` and `2731524f` by sy2002, 2026-11-13. The check of the heap comes from `1fcea432`, where it is a part of a larger test. `drive-lines` is a new and shorter test.
