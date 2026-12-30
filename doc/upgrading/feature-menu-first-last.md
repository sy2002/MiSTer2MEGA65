# Cursor left and right jump to the first and last line of the menu

- Kind: feature
- Area: menu
- Size: S

## What you get

In the menu and in every submenu, cursor left goes to the first line and cursor right to the last one, which is "Close Menu" or "Back". Lines that cursor up and down skip are skipped here as well. This saves many key presses in a long menu.

## Who needs it

Every core. It needs no change in `config.vhd`.

## Does your core have it?

Run this in the root of your core:

```
grep -n OPTM_KEY_FIRST M2M/rom/menu.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/menu.asm`: `OPTM_KEY_FIRST`, `OPTM_KEY_LAST` and the parts behind `_OPTM_RUN_FL1` and `_OPTM_RUN_FL2`
- `M2M/rom/options.asm`: the end of `OPT_MENU_GETKEY`
- `M2M/rom/tests/`: `menu_keys_test.asm`, `menu_keys_test.py`, `menu_nav_test.asm`, `menu_nav_test.py` and `menu_model.py`

## How to take it over

Take the pieces of both files. The jump to `_OPTM_RUN_FL1` stands in the line behind `_OPTM_RUN_3`. The code uses the search of cursor up and down. The menu engine of M2M V2.0.1 has the same labels, but nobody has tried it there.

If your core shows help about the keys of the menu, add the two keys there.

## Test

`python3 run_tests.py menu-nav menu-keys`

`menu-keys` needs only this card. `menu-nav` walks through the whole menu engine of the template: it also needs `feature-menu-nested.md`, `feature-osm-deps.md`, `fix-menu-set-idempotent.md` and `fix-osm-percent-fix.md`. In a core with an older menu it does not assemble. Then leave it out and try cursor left and right in the main menu and in a submenu.

## Origin

C64MEGA65, issue #258, commit `faf59124` by sy2002.
