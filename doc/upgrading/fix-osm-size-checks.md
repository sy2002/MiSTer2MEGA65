# The Shell stops when the menu does not fit on the screen

- Kind: fix
- Area: menu
- Size: M

## What goes wrong without it

`OPTM_DX` and `OPTM_DY` in `config.vhd` set the size of the menu window in characters. If the window is larger than the screen, or if a menu has more lines than the window, the Shell writes outside of the memory that holds the menu. Lines of the menu are then missing or appear in the wrong place, and nothing tells you why.

With these checks the Shell stops with a message. It looks at the size of the window when the core starts, and at the number of lines each time a menu or a submenu is shown. The message names the constant that has to change. The error code is the largest value that is possible for `OPTM_DX` or `OPTM_DY`, or the number of lines of the menu.

## Who needs it

Every core, before somebody adds a line to its menu or makes the window larger. A core whose menu fits has no defect today: the checks find the next mistake. A core with a small screen reaches the limit first. A character has 16x16 pixels, and the frame of the window needs two characters in each direction, so these rules hold, with the results of the divisions rounded down:

```
OPTM_DX + 2 <= VGA_DX / 16
OPTM_DY + 2 <= VGA_DY / 16

core           screen (characters)   largest window   window of the core
C64MEGA65      45 x 33               43 x 31          25 x 29
AExp           45 x 36               43 x 34          23 x 34
gbc4mega65     32 x 28               30 x 26          28 x 25
```

## Does your core have it?

Run this in the root of your core:

```
grep -n -E "^OPTM_CHK_WIN|^_OPTM_SHOW_FIT" M2M/rom/menu.asm
```

Both names have to be in the output. The first one is the check of the window, the second one belongs to the check of the lines.

## Files

- `M2M/rom/menu.asm`: the messages `OPTM_F_WINX`, `OPTM_F_WINY` and `OPTM_F_MENUFIT`, the routine `OPTM_CHK_WIN`, and in `OPTM_SHOW` the part between the call of `_OPTM_STRUCT` and the label `_OPTM_SHOW_FIT`
- `M2M/rom/options.asm`: in `HELP_MENU_INIT` the call of `OPTM_CHK_WIN`, and the copy of `OPT_MENU_DATA` to the heap in front of `OPTM_INIT`
- `M2M/rom/tests/menu_test.asm` and `M2M/rom/tests/menu_test.exp`
- `M2M/rom/tests/help_menu_test.asm` and `M2M/rom/tests/help_menu_test.py`

## How to take it over

1. Take the messages and the routine `OPTM_CHK_WIN` in `menu.asm`.
2. In `OPTM_SHOW`, put the check of the lines behind the call of `_OPTM_STRUCT`. This routine returns the number of visible lines in R9, and the check needs it. The menus of the three cores in the table are not the one of M2M V2.0.1, but their `_OPTM_STRUCT` returns the same number, so the check fits there as well.
3. In `options.asm`, call `OPTM_CHK_WIN` behind the call of `OPTM_INIT`, with the size of the screen from `SCR$SYS_DX` and `SCR$SYS_DY`. Also copy `OPT_MENU_DATA` to `HEAP` in front of `OPTM_INIT`: `OPTM_CHK_WIN` reports its error through the function pointers in there, and without this copy they are only there after the menu was opened for the first time. The firmware then jumps to a random address instead of showing the message, and the machine can start again and again.
4. Build the firmware. The change needs 581 words of the ROM, 521 of them for the messages. The ROM holds 28,672 words, and the `make_rom.sh` of older cores does not tell you when the firmware is larger. If your core is nearly full, take `fix-rom-ceiling-guard.md` first.

If your core stops after that, its menu has never fit. Correct `OPTM_DX` or `OPTM_DY`, or move lines into a submenu.

## Test

`python3 run_tests.py menu-size` runs both checks in the QNICE emulator, with windows and menus that are exactly as large as possible and with some that are one character too large. It needs the card `tool-test-runner.md`.

The suite of the template also has cases for the menu engine of `feature-menu-nested.md` and `feature-osm-deps.md`. In a core without these two cards it does not assemble, because the menu has no field `OPTM_IR_DEPS`. For a core that still has the menu engine of M2M V2.0.1 take the test as it is in commit `5a145e72` of the template, which tests this card only. Run this in the root of your core:

```
git -C ../MiSTer2MEGA65 archive 5a145e72 M2M/rom/tests/menu_test.asm M2M/rom/tests/menu_test.exp | tar x
```

The record `TB_RECORD` in `menu_test.asm` stands for the description of a menu. It needs one word for each of the fields `OPTM_IR_...` in your `menu.asm`. If your menu has the field `OPTM_IR_DEPS`, the last word of the record has to be a 0 for it.

`python3 run_tests.py help-menu` starts the menu of the Shell with windows that are too wide and too high. This suite belongs to `feature-osm-deps.md`, and it also needs `feature-browser-scroll.md`, `feature-menu-action-items.md`, `feature-next-disk.md`, `feature-string-rom.md` and `fix-menu-close-drive-service.md`. Without them leave it out.

## Origin

Muse (Shoestring) reported a broken menu in the Apple II core, which led to this. MiSTer2MEGA65, commit `552b377` (2026-08-21) by sy2002.
