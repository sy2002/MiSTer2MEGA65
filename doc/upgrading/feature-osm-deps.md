# Menu lines that are only visible while another item is selected

- Kind: feature
- Area: menu
- Size: L

## What you get

A menu line can depend on an item of another group, its "mother". It is only visible while this item is selected. The demo core shows the HDMI modes with 50 Hz or the ones with 60 Hz. The C64 core shows the HDMI modes that fit to PAL or to NTSC, and each drive shows either a line for a disk image or a status line for the real drive.

The hardware does not notice this. A hidden line keeps its bit, its selection and its byte in the config file, and the numbers of the menu lines do not change while the core runs.

These things work together with it:

- The start line of the menu can be hidden. The cursor then starts on the next visible line.
- Lines for mounting a drive and for loading a ROM can depend on another line.
- The items of one group can depend on different items of the same mother. The Amiga core uses this: with one drive the second drive only offers "Off", with two drives it offers the other modes.
- A mother can have a mother.
- A mother can also change without a key of the user: your core selects another item with `M2M$FORCE_MENU`, or a reset unmounts the drive whose line is the mother. The menu then shows the right lines before the next key counts.
- The Shell checks all dependencies when it starts and stops with a message that names the wrong line.

## Who needs it

Cores with settings that only make sense together with another setting.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'class 3' M2M/rom/optm_deps.asm
grep -n '2DEF' CORE/vhdl/config.vhd
grep -c OPTM_RELIST M2M/rom/menu.asm
```

If the first command does not find the file, you do not have the feature. If it says that a line of a mother group must not be dependent, you have an older version with stricter rules. The second command tells whether your `config.vhd` offers the format that this firmware reads. The Game Boy core has an older one, `1DEF`. If the third command says 0, then your menu does not notice that a mother has changed without a key: it highlights one line, and Return acts on another one. The C64 and the Amiga core have the first two, but not the third.

## Files

- `M2M/rom/optm_deps.asm`, new
- `M2M/rom/menu.asm`, `M2M/rom/menu_vars.asm`, `M2M/rom/menu_struct.asm`, `M2M/rom/options.asm`, `M2M/rom/strings.asm`, `M2M/rom/sysdef.asm`
- `CORE/vhdl/config.vhd`: `SEL_OPTM_DEPS`, `OPTM_G_DEPENDENT`, `OPTM_GTC`, the functions `OPTM_DEP` and `OPTM_DEP2`, and the case `SEL_OPTM_DEPS` at the end of the file
- `M2M/rom/tests/`: `optm_deps_test`, `menu_nav_test`, `menu_start_test`, `help_menu_test`, `menu_model.py` and `testbed.py`
- `CORE/vhdl/tests/config/`

## How to take it over

1. Take this card together with `feature-menu-nested.md`, in one commit, and `fix-rom-string-sharing.md` before both. The steps of that card say how to take `menu.asm`, `menu_vars.asm`, `menu_struct.asm` and `optm_deps.asm`, and why the two cards belong together. If you do not copy `menu.asm`, the pieces of this card in it are the constants `OPTM_IR_DEPS` and `OPTM_STRUCTSIZE`, in `OPTM_RUN` the parts at `_OPTM_RUN_INI`, `_OPTM_RUN_SEL`, `_OPTM_RUN_6C`, `_OPTM_RUN_7`, `_OPTM_RUN_7A`, `_OPTM_RUN_SCHG` and `_OPTM_RUN_SM_2`, and `OPTM_SET` from `_OPTM_SET_1A` on.
2. Do not copy `options.asm` and `strings.asm`, because they contain changes of many other cards. The pieces of this card in `options.asm` are: the part of `HELP_MENU` in front of the label `_HLP_DEPS_OFF` that fills `OPTM_IR_DEPS`, everything from `_HLP_DEPVAL` to `_HLP_S_RET` (this includes the check of `feature-menu-height-boot.md`: take that card along), `OPTM_DEPS_PROBE`, the sixth zero at the end of `OPT_MENU_DATA`, and the question for `OPTM_RELIST` at `_OPTMGK_KEYSCAN`. In `strings.asm` they are `LOG_STR_DEPS`, the messages `ERR_F_DEP...` and `ERR_F_MENUHGT`. `OPTM_STRUCTSIZE` grows by one word and each menu line needs one more word on the heap of the menu. If the Shell stops with a message about `MENU_HEAP_SIZE`, make it larger in `m2m-rom.asm`, and make both values of `HEAP_SIZE` smaller by the same number, see step 5 of `feature-menu-512-items.md`.
3. Take the five places in `config.vhd`. `OPTM_GTC` has to be at least 30. The template has 31, because `feature-menu-action-items.md` uses one more bit. With 31 you also need the type `OPTM_GTYPE` of that card, see its step 2. The firmware also works with an old `config.vhd`: then all lines are visible.
4. Add `OPTM_DEP` or `OPTM_DEP2` to the entries of your lines in `OPTM_GROUPS`. The rules stand in the comment above these functions. Take the functions with the range `0 to 3` of their items: without it, item 4 silently turns the line into one that starts an action.

Your VHDL code has to look at the mother as well. When the user switches from PAL to NTSC, the bits of both lists of HDMI modes stay as they are.

If the items of one group depend on different items of the mother, a change of the mother can hide the selected item. The Shell does not select another one. Do it in `OSM_SEL_POST` with `M2M$FORCE_MENU`.

Your core has routines of its own that change the menu while it is open? `OPTM_SET` no longer stops the core when the old or the new item is not visible.

Your core changes a menu item in the background, in `HANDLE_CORE_IO`? Then two rules hold:

- Call `M2M$FORCE_MENU` only while the variable `OPTM_FOREGROUND` is 1, that is while the menu is open and waits for a key (the variable comes with `feature-live-text.md`). Otherwise remember the change and do it later. While the file browser is open, the call stops the Shell with a fatal error, and while a help page is open, it paints into the page. While the menu is closed (`OPTM_STRUCT` is 0), `M2M$SET_SETTING` is enough, but in a group you have to clear the old item yourself.
- Call it only when the state has really changed. If a mother changes in every call, the menu never reads a key again.

If your core already has dependent lines and you only want the part about mothers that change without a key: take the variable `OPTM_RELIST` in `menu_vars.asm` and every place that uses it. These are `OPTM_SET`, which sets it, three places in `OPTM_RUN` in `menu.asm`, and `OPT_MENU_GETKEY` in `options.asm`. A core with a function of its own for `OPTM_FP_GETKEY` has to return from it as soon as `OPTM_RELIST` is 1.

## Test

`python3 run_tests.py optm-deps menu-nav menu-start help-menu config-menu`

`optm-deps` needs only this card and `feature-menu-nested.md`. The other suites test more of the menu. In a core without the other cards they stop, or they say FAIL although your change is right:

- `menu-nav`, if you have not copied `menu.asm`: `feature-menu-first-last.md`, `fix-menu-set-idempotent.md` and `fix-osm-percent-fix.md`.
- `menu-start`: `feature-menu-512-items.md` and `feature-settings-flags.md`. It expects that a menu with three flags can have 509 lines.
- `config-menu`: `feature-menu-action-items.md`, `feature-menu-512-items.md`, and the switch `RESET_KEEP` of `fix-gencfg-r7.md`.
- `help-menu` contains whole files of the Shell: `fix-osm-size-checks.md`, `fix-menu-close-drive-service.md`, `feature-menu-action-items.md`, `feature-next-disk.md`, `feature-browser-scroll.md` and `feature-string-rom.md`.

## Origin

C64MEGA65, issues #229 and #93, commits `5084ad6a`, `ba886b45` and `c18c6d79`. The looser rules come from the Amiga core (AExp), commit `9699af7`. All of them are by sy2002. New in the template: `OPTM_SET` accepts hidden items, a submenu whose selected item is hidden still has a summary, and the menu notices when a mother changes without a key of the user (`OPTM_RELIST`).
