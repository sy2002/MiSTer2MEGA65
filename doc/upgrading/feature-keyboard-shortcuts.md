# Keyboard shortcuts run menu actions without opening the menu

- Kind: feature
- Area: inputs
- Size: L

## What you get

While the menu is closed, the keys F9 to F14 do what the core wants: open the file browser for a drive, load a cartridge, switch a setting, change the volume. F10, F12 and F14 are F9, F11 and F13 together with Shift.

The Shell offers these building blocks:

- `SC$PRESS` selects a line of the main menu. The real menu engine runs, but nobody sees it, so all callbacks and safety checks work as if the user had selected the line. It does nothing if the line is hidden by a dependency or if it is in a submenu.
- `SC$SESSION` runs a routine of the core that needs the data of the menu, without a menu line.
- `SC$TOAST` and `SC$TOAST2` show one line of text for a second while the core keeps running.
- `SC$SAVE_LATER` saves the settings three seconds after the last change, so a key that repeats leads to one write access.
- An action can repeat while its key is held down.

The core decides what each key does, in the callback `SC_KEY`. The demo core opens the file browser of drive X with F9, switches the zoom with F11, and changes the volume with F13 and F14.

## Who needs it

Cores whose users change disks or settings while they play.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/rom/shortcuts.asm
```

If the file is missing, you do not have it.

## Files

- `M2M/rom/shortcuts.asm` and `M2M/rom/shortcuts_vars.asm`, new
- `M2M/rom/options.asm`: the parts at `_HLP_HEAP2_OK`, `_HLP_DIRECT`, `_ROSMS_NOWR`, `_ROSMS_1` and `_OPTM_GK_MNT_S`. Without the question for `OPTM_DIRECT` at `_HLP_HEAP2_OK` everything assembles, but a shortcut opens the visible menu. Also the routine `OPTM_READ_BITS`, which `shortcuts.asm` calls, see step 1 of `fix-menu-change-in-session.md`
- `M2M/rom/whs.asm`: `OPTM_DIRECT` in `HANDLE_HELP` and `HM_KEYREAD` in `WHS_SHOW_PAGES`, for a shortcut that opens a help page
- `M2M/rom/menu.asm`: `OPTM_SET` works while the menu is closed (`_OPTM_SET_S`)
- `M2M/rom/shell.asm`: `SC$INIT`, `SC$MAIN` in the main loop, and `OPTM_DIRECT` and `HM_KEYREAD` in `HANDLE_MOUNTING`
- `M2M/rom/shell_vars.asm`, `M2M/rom/vdrives.asm` (`VD_INIT`), `M2M/rom/sysdef.asm` (`M2M$KEY_F9` and the next three)
- `M2M/vhdl/m2m_keyb.vhd`: the bits 10 to 13 of `qnice_keys_n_o`
- `CORE/m2m-rom/shortcut_keys.asm`: the keys of the demo core, included by `m2m-rom.asm`
- `M2M/rom/tests/`: `shortcuts_test`, `shortcut_keys_test`, `main_loop_test` and `menu_update_test`, each with a file `.asm` and a file `.py`
- `M2M/rom/tests/bankdepth_test.py`: the shortcuts in the table `INDIRECT` and in the scenarios
- `M2M/vhdl/tests/shortcut_keys/`

## How to take it over

1. Take over the 64 register banks first, see `fix-register-banks-64.md`. A shortcut that opens the file browser does not fit into 32 banks, and the emulator does not show it.
2. Take over the menu engine, see `feature-menu-nested.md`.
3. Take the files and the pieces. The firmware grows by about 650 words. Some of these places also have lines of `feature-remember-files.md` and `fix-sd-slot-guard.md`, two cards that come after this one. Until you take them, leave these lines out, otherwise the firmware does not assemble:
   - at `_ROSMS_NOWR` the two lines `RSUB RMB$DIRTY, 1` and `RSUB SC$SAVE_LATER, C`
   - at `_ROSMS_1` the two lines `RBRA _ROSMS_1F, C` and `RSUB RMB$DIRTY, 1` behind the call of `ROSM_CHANGES`
   - in `shell.asm` every call of `RMB$...`
   - at `_ROSMS_1F` the line `RSUB SDG$BEGIN, 1` and the two lines behind it that set `SDG_F_SAVE`, and in `shell.asm` every call of `SDG$...`. The label `_ROSMS_1F` moves to the next instruction. If you take `ROSM_SAVE` as a whole, also leave out the two lines at `_ROSMS_8` that delete `SDG_F_SAVE`, in the same way
4. Write your own `SC_KEY`. The names of the menu lines and groups come from `osm_const.asm`, see `tool-osm-const-export.md`. If you copy `shortcut_keys.asm`, take out the actions whose lines your menu does not have, with their code: the firmware does not assemble while it names `OPTM_G_Drive_X`, `OSM_HDMI_ZOOM`, `OSM_VOLUME_100` or `OSM_VOLUME_0` without such a constant. If your core opens the menu with F9, F11 or F13 (see `feature-osm-hotkey.md`), give this key no action.
5. The core sees the function keys and Shift as well. If it uses them, hide them in your `keyboard.vhd` while F9, F11 or F13 is held. The C64 core has an example.
6. An action that changes a setting without the menu calls `M2M$SET_SETTING`. Of a radio group, set the new item first and then clear the old one, so that the hardware never sees a group without an item.
7. If your core has virtual drives, take `fix-saving-text.md` with it. Otherwise the menu line of a drive can lose its label after a shortcut has mounted an image.

## Test

`python3 run_tests.py shortcuts shortcut-keys shortcut-actions main-loop mounting menu-update rosm-save bank-depth`

`shortcut-actions` checks the keys of the demo core. Change it together with your keys.

Some of these suites test more than this card. In a core without the other cards they stop, or they say FAIL although your change is right. So leave out a suite until your core has what it needs:

- `shortcuts`: `feature-osm-deps.md`, `feature-menu-first-last.md` and `fix-menu-close-drive-service.md`.
- `mounting`: `fix-rom-string-sharing.md`, `fix-mount-reject.md`, `feature-unload-crtrom.md`, `feature-next-disk.md`, `fix-load-wait.md`, `fix-unsaved-data-while-browsing.md` and `fix-sd-slot-guard.md`. The section "Test" of `feature-next-disk.md` says how to run it without the last two.
- `rosm-save`: `fix-menu-close-two-drives.md`.
- `bank-depth`: remove the entries of features that your core does not have, see step 2 of `fix-register-banks-64.md`.
- `shortcut-keys`: its bench connects ports of `feature-capslock-to-core.md`, `feature-amiga-mouse.md` and `feature-osm-hotkey.md`. If your `m2m_keyb.vhd` does not have them, take the lines with `capslock_n_o`, `mega_key_n_o`, `osm_key_a_i`, `osm_key_b_i` and `osm_combo_i` out of `shortcut_keys_test.vhd`.

## Origin

C64MEGA65, issue #142, commits `f47ddf8e`, `df2e6b11` and `a2b5c710`, with the repairs `2836cb0b`, `cad409fd` and `c81361c7`, all by sy2002. The tests are new.
