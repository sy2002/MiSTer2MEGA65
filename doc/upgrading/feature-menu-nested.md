# Submenus can contain other submenus

- Kind: feature
- Area: menu
- Size: L

## What you get

A menu with as many levels as you like. "Back" and Run/Stop go up one level, and the cursor returns to the line that opened the submenu. This helps when a menu grows out of its window.

The firmware also checks the menu when it starts. If a submenu is not closed, is closed twice, or if the start line is hidden in a submenu, it stops with a message that names the line. Without this check such a menu looks scrambled or stops later.

## Who needs it

Cores with a long menu. All other menu features of V2.1.0 are built on this version of the menu engine.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/rom/menu_struct.asm
```

If the file is missing, you do not have it.

## Files

- `M2M/rom/menu_struct.asm`, new
- `M2M/rom/optm_deps.asm`, new: it belongs to `feature-osm-deps.md`, and `menu.asm` includes it
- `M2M/rom/menu.asm`, `M2M/rom/menu_vars.asm`, `M2M/rom/options.asm`, `M2M/rom/strings.asm`
- `M2M/rom/tests/`: `menu_struct_test`, `menu_nav_test` and `menu_model.py`

## How to take it over

1. Take this card together with `feature-osm-deps.md`, in one commit. `menu.asm` and `menu_struct.asm` of the template call routines of that card, so the firmware does not assemble with only one of the two. A menu without dependent lines works as before. Take `fix-rom-string-sharing.md` before both: it brings the routine `FATAL_IDX`, which reports a wrong menu.
2. Copy the new files `menu_struct.asm` and `optm_deps.asm`. If your core has not changed `menu.asm` and `menu_vars.asm`, copy them as well. Do not copy `options.asm` and `strings.asm`: they contain changes of many other cards. Take only the pieces from them.
3. The pieces of this card are: in `menu.asm`, if you do not copy it, the routine `_OPTM_STRUCT`, the parts behind `_OPTM_RUN_SM` and `OPTM_SELECT`, and the include at the end; in `options.asm` the parts behind `_HLP_S3`, the search for the summary in `OPTM_CB_SHOW` and the search for the submenu behind `_OPTM_CBS_I2`; in `strings.asm` the messages `ERR_F_MENUSUB` and `ERR_F_MENUSTRT2`.
4. A submenu in `config.vhd` starts with a line `OPTM_G_SUBMENU` and ends with a line `OPTM_G_SUBMENU + OPTM_G_CLOSE`. To nest it, put the complete block into another one. A menu with one level needs no change.

The variable `OPTM_MAINSEL` is gone. Every new line moves the bits of all lines behind it, so adjust the constants `C_MENU_*` in `mega65.vhd` and make a new config file.

## Test

`python3 run_tests.py menu-struct menu-nav menu-size`

`menu-nav` and `menu-size` test the whole `menu.asm`. If you have copied the file, nothing is missing. If you have taken only the pieces, `menu-nav` also needs `feature-menu-first-last.md`, `fix-menu-set-idempotent.md` and `fix-osm-percent-fix.md`, and `menu-size` needs `fix-osm-size-checks.md`.

## Origin

C64MEGA65, issue #230, commit `747fdddd` by sy2002. The tests and the model behind them are based on the ones of the C64 core.
