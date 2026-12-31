# No stray memory write when the SD card changes in the file browser

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

When the user changes the SD card while the file browser is open, the Shell writes a zero to a random address in memory. It wants to reset the variable `SD_CHANGED`, but on one of the two ways to this line the register with its address was never set. This happens, for example, when the card is changed in the first file browser after the start. What it does depends on the address: nothing, a wrong character on the screen, or a core that behaves strangely later.

## Who needs it

Every core with a file browser, so every core that mounts disks or loads files.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/rom/sdguard.asm; grep -n -A 8 '^_HM_SDCHANGED' M2M/rom/shell.asm
```

If the file `sdguard.asm` is there, your core has the guard of the SD card (`fix-sd-slot-guard.md`), and you do not need this card: both lines are gone, because only `SDG$MOUNT` clears `SD_CHANGED`. Without this file look at the rest of the output. If it does not contain a line `MOVE SD_CHANGED, R0` in front of `MOVE 0, @R0`, you do not have it.

## Files

- `M2M/rom/shell.asm`: `_HM_SDCHANGED` in `HANDLE_MOUNTING`
- `M2M/rom/tests/mounting_test.asm`, `mounting_test.py` and `menu_model.py` (the test)

## How to take it over

If your core takes `fix-sd-slot-guard.md`, leave this card out. Otherwise add this line in front of `MOVE 0, @R0`:

```
                MOVE    SD_CHANGED, R0
```

## Test

`python3 run_tests.py mounting`

The suite tests all of `HANDLE_MOUNTING` as it is in the template, with the guard of the SD card. Take it as it was before the guard, from commit `62008311`:

```
git -C ../MiSTer2MEGA65 archive 62008311 M2M/rom/tests/mounting_test.asm M2M/rom/tests/mounting_test.py | tar x
```

It passes only in a core that also has `fix-load-wait.md`, `fix-mount-reject.md`, `fix-rom-string-sharing.md`, `feature-keyboard-shortcuts.md`, `feature-next-disk.md` and `feature-unload-crtrom.md`. In another core leave it out: the check above shows the line.

## Origin

C64MEGA65, inside of commit `05db0444` by sy2002.
