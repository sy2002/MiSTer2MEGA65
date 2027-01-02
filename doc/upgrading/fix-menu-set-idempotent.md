# Selecting a menu item that is already selected no longer stops the core

- Kind: fix
- Area: menu
- Size: S

## What goes wrong without it

With `M2M$FORCE_MENU`, the firmware of a core can select a menu item itself, for example because two settings do not fit together. If the item is already selected, the core stops with "Did not find any menu group item that can be deselected".

Now nothing happens in this case. A core that tries to deselect an item of a group still stops, because one item of a group always has to be selected.

## Who needs it

Every core that calls `M2M$FORCE_MENU` or `OPTM_SET`. The C64 and the Amiga core avoid the error with a check in front of the call.

## Does your core have it?

Run this in the root of your core:

```
grep -c '^_OPTM_SET_1B *CMP *0, R11' M2M/rom/menu.asm
```

A 0 means that you do not have it.

## Files

- `M2M/rom/menu.asm`, `OPTM_SET`
- `M2M/rom/tools.asm`, the comment of `M2M$FORCE_MENU`
- `M2M/rom/tests/menu_nav_test.asm`, `menu_nav_test.py` and `menu_model.py`, which the test uses

## How to take it over

1. Behind `_OPTM_SET_1A`, save the old value of the item in `R11` before the new one is written. If you have taken `feature-osm-deps.md` from the template, then this is there already.
2. Behind `_OPTM_SET_1B`, jump to `_OPTM_SET_S` if the old value was not 0. Do not make this test earlier. At the first place it would also accept that an item of a group is deselected.
3. If your firmware has a check in front of `M2M$FORCE_MENU`, you can remove it.

## Test

`python3 run_tests.py menu-nav`. The case `already` belongs to this card.

The suite tests the whole menu engine of the template. It passes only in a core that also has `feature-menu-nested.md`, `feature-osm-deps.md`, `feature-menu-512-items.md`, `feature-menu-first-last.md` and `fix-osm-percent-fix.md`. Without the first two it does not assemble. Then leave it out and try the change by hand: select the same item twice with `M2M$FORCE_MENU`.

## Origin

Issue #70. Rhialto reported it for his PET core, found the place in the code and tested a first version of the change. No other core has it.
