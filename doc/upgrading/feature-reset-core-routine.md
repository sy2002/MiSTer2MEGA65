# A routine that resets the machine

- Kind: feature
- Area: firmware
- Size: S

## What you get

`M2M$RESET_CORE` resets the machine from the firmware, like a short press of the reset button. The Shell keeps running, and the settings stay as they are. But all virtual drives are empty afterwards, because `vdrives.vhd` unmounts them in a reset, and the menu shows this. The exception is a drive that your core lets keep its disk image (`unmount_on_reset_i`, see `feature-vdrives-keep-mounted.md`). A core uses the routine for a menu line or a keyboard shortcut "Reset", and after a setting that the machine reads only at its start.

The routine sets the reset bit in `M2M$CSR`, waits for 1.3 to 2.6 ms and clears the bit. The wait is needed: two instructions in a row are only a few cycles of QNICE apart, and such a short pulse can get lost on its way into a slow core clock. The other bits of `M2M$CSR`, which switch the menu, the keyboard and the joysticks, do not change.

## Who needs it

Every core whose firmware resets the machine. The C64 and Game Boy cores have the same routine with the name `RESET_CORE`, with a shorter wait of about 10 microseconds.

## Does your core have it?

Run this in the root of your core:

```
grep -rn 'RESET_CORE ' M2M/rom CORE/m2m-rom --include='*.asm'
```

A line that begins with the label `M2M$RESET_CORE` or `RESET_CORE` means that you have it.

## Files

- `M2M/rom/tools.asm`: `M2M$RESET_CORE` and `WAIT_PULSE`
- `M2M/rom/tests/reset_core_test.py` and its entry in `M2M/rom/tests/suite.json`, `shell_emu.c` (the command `stamp`), `polyphase_test.asm`. The other tools of the test come with `feature-settings-flags.md`, and `menu_action_test.py` with `feature-menu-action-items.md`

## How to take it over

1. Take both routines. `sysdef.asm` has the constants `M2M$CSR_RESET` and `M2M$CSR_UN_RESET` since the first version.
2. If your core has its own `RESET_CORE`, delete it and call the new one. If your core needs the shorter time, keep yours.
3. Look at each call. A reset throws away the data that a virtual drive has not yet saved, also a block that it has just handed in. So call `HANDLE_IO` first, then `VD_ANY_DIRTY` (in `vdrives.asm`, it belongs to `feature-warning-windows.md`), and the routine right behind it if the answer is Carry = 0. Do nothing between the question and the reset that takes time: a drive can hand in the next block at any moment. The comment of the routine has the lines to copy. `WARN$CONFIRM` with `R10` = 1 lets the user wait before a setting takes effect, see `feature-warning-windows.md`.
4. Do not call it in `OSM_SEL_POST` after a line that loads a cartridge or ROM, see step 3 of `fix-load-wait.md`.
5. If your core has the suite `polyphase`, take the change in `polyphase_test.asm`, too: the test includes the whole `tools.asm`, and the new routine needs three more names there.
6. In the board tops of older versions, a reset by the firmware also goes to `main_reset_m2m_i`, so the core cannot tell it from a hard reset. Take `fix-qnice-reset-soft-only.md` first if your core unmounts disks or drops a cartridge there.

## Test

`python3 run_tests.py reset-core` measures the pulse in the complete firmware, looks at the other bits, and tries to reset the machine while a drive has unsaved data, also with a block that comes at the last moment.

The test builds the firmware with a small core of its own that has all of this in it: a shortcut, a line that starts an action, and the question for unsaved data. So it needs `feature-string-rom.md`, `feature-settings-flags.md`, `feature-keyboard-shortcuts.md`, `feature-warning-windows.md`, `feature-menu-action-items.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. Without them it stops at once. Then leave it out and try the change by hand: each call has to reset the machine, and the menu has to show empty drives afterwards.

## Origin

C64MEGA65 and gbc4mega65 (`RESET_CORE` in their `m2m-rom.asm`) by sy2002. New in the template: the name, and the length of the reset, which is measured with the cycle counter.
