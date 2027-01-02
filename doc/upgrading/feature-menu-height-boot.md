# The Shell checks the height of all submenus when it starts

- Kind: feature
- Area: menu
- Size: S

## What you get

A menu must not have more lines than its window (`OPTM_DY` in `config.vhd`). The Shell of the template stops with a message when you open a submenu that is too high. This check at the start looks at all submenus, so that you do not have to open each of them after a change. The error code is the number of lines.

Lines that depend on other lines count only as often as they can be visible at the same time.

## Who needs it

Everybody who changes the menu of a core.

## Does your core have it?

Run this in the root of your core:

```
grep -n -e ERR_F_MENUHGT -e LOG_STR_MENUHGT M2M/rom/options.asm
```

`ERR_F_MENUHGT` means that you have it. `LOG_STR_MENUHGT` means that your core only writes a line to the serial log.

## Files

- `M2M/rom/options.asm`, everything from `_HLP_HEIGHT0` to `_HLP_S_RET`, and `OPTM_MAXHT` behind `_HLP_S4`
- `M2M/rom/optm_deps.asm`, the routine `OPTM_DEPS_MINHID`
- `M2M/rom/strings.asm`, the message `ERR_F_MENUHGT`
- `M2M/rom/shell_vars.asm`, the variable `OPTM_MAXHT`

## How to take it over

Take it together with `feature-osm-deps.md`, because the check uses the same data.

The check can miss a view that is too high if the menu has lines with a dependency, also in another view: it subtracts the number of lines that are always hidden in the whole menu from the height of the largest view. So keep the check at the beginning of `OPTM_SHOW` in `menu.asm`, which counts exactly what it draws. It is not in the C64, Amiga and Game Boy cores.

The size of the window itself is checked by `OPTM_CHK_WIN`, see `fix-osm-size-checks.md`.

If your core stops after you have added this check, then one of your submenus has never fit. Make `OPTM_DY` larger, or move lines into another submenu.

## Test

`python3 run_tests.py menu-start menu-size`

`menu-start` tests all checks of the menu at the start. Besides `feature-osm-deps.md` and the cards that it needs, it needs `feature-menu-512-items.md` and `feature-settings-flags.md`: it expects that a menu with three flags can have 509 lines. Without them it says FAIL although this change is right. `menu-size` needs `fix-osm-size-checks.md`.

## Origin

C64MEGA65, commit `c18c6d79` by sy2002. There it writes a line to the log. In the template it stops the core.
