# A menu text that ends with a percent sign no longer shifts the menu

- Kind: fix
- Area: menu
- Size: S

## What goes wrong without it

The menu looks for `%s` in the texts of its lines. After a `%` that is not followed by an `s` it skips one character too many. If the `%` is the last character of a line, as in " 100%", it does not see the end of the line and counts all following lines wrong. Submenus behind it then show a plain `%s` or the text of another line, and opening one can stop the core with a fatal error.

## Who needs it

Every core with a menu text that ends with a `%`, for example a volume control.

## Does your core have it?

Run this in the root of your core:

```
grep -A 4 "'%', @R0" M2M/rom/menu.asm
```

The jump behind the line with `'s'` has to go to `_OPTM_HM_0`. If it goes to `_OPTM_HM_2`, you have the defect.

## Files

- `M2M/rom/menu.asm`
- `M2M/rom/tests/menu_nav_test.asm`, `menu_nav_test.py` and `menu_model.py` (the test)

## How to take it over

Change this one jump target. It works with every version of `menu.asm` since V2.0.0.

## Test

`python3 run_tests.py menu-nav`. Its menu has a volume control in front of a line with `%s`.

The suite tests the whole menu engine of the template. It passes only in a core that also has `feature-menu-nested.md`, `feature-osm-deps.md`, `feature-menu-512-items.md`, `feature-menu-first-last.md` and `fix-menu-set-idempotent.md`. Without the first two it does not assemble. Then leave it out and try the change by hand: a line that ends with a `%`, and behind it a submenu whose label has a `%s`.

## Origin

C64MEGA65, issue #230, commit `f2bb5e38` by sy2002. The Amiga core has the same fix (`28298bc`).
