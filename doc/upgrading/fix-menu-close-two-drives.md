# The Shell hangs when the menu closes and the core has two or more virtual drives

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

The user closes the menu for the first time, and the core does not react to the keyboard any more. The menu does not open again either.

When the menu closes, the Shell saves the settings. Before that it asks each virtual drive whether it still has unsaved data. The routine `ROSM_SAVE` counts the drives in the register R8, but `VD_DRV_READ`, which asks a drive, returns its answer in R8 as well. So the counter is lost after each drive, and with two or more drives the loop never ends.

## Who needs it

Every core with two or more virtual drives (`C_VDNUM` in `CORE/vhdl/globals.vhd`) that saves its settings. The hang needs `SAVE_SETTINGS` set to `true` in `CORE/vhdl/config.vhd` and the file with the settings on the SD card.

The demo core of M2M V2.0.1 has three virtual drives (`C_VDNUM` is 3). A core that still has them can hang, too, even if it uses no drive at all.

With one drive or none the loop ends correctly.

## Does your core have it?

Run this in the root of your core:

```
grep "^_ROSMS_0 " M2M/rom/options.asm
```

You have it if the line loads the number of the drive from another register: `MOVE    R1, R8`. If it says `MOVE    VD_CACHE_DIRTY, R9`, as in M2M V2.0.1, you do not have it. No output means that your core has another name for this place. Then look at the loop over the drives in the routine `ROSM_SAVE`: the number of the drive must not stay in R8.

## Files

- `M2M/rom/options.asm`, the routine `ROSM_SAVE`
- `M2M/rom/vdrives.asm`, a warning in the comment above `VD_DRV_READ`
- `M2M/rom/tests/rosm_save_test.asm` and `rosm_save_test.py` (the test)

## How to take it over

Keep the number of the drive in R1. The loop in `ROSM_SAVE` then looks like this:

```
                XOR     R1, R1                  ; R1: vdrive id
_ROSMS_0        MOVE    R1, R8                  ; VD_DRV_READ destroys R8, so
                                                ; the id is kept in R1
                MOVE    VD_CACHE_DIRTY, R9
                RSUB    VD_DRV_READ, 1          ; get dirty flag for curr. drv
                CMP     0, R8                   ; dirty?
                RBRA    _ROSMS_NOWR, !Z         ; yes: do not save
                ADD     1, R1                   ; no: check next vdrive
                CMP     R0, R1                  ; done?
                RBRA    _ROSMS_0, !Z            ; no: next iteration
```

If your own firmware in `CORE/m2m-rom/m2m-rom.asm` calls `VD_DRV_READ` in a loop, look at that loop as well: R8 has to be loaded again before each call. `VD_DRV_WRITE` leaves R8 as it is.

Then build the firmware.

## Test

`python3 run_tests.py rosm-save` runs the loop in the QNICE emulator for 0 to 15 drives. It is the program `M2M/rom/tests/rosm_save_test.asm` with its checker `rosm_save_test.py`. It needs the card `tool-test-runner.md`.

The suite of the template also tests `ROSM_FORCE` of `feature-keyboard-shortcuts.md`. In a core without that card it says FAIL, although the loop is right: the expected lines with `FORCED` and `WAIT 0002` are missing. For such a core take the test as it is in commit `9f575351` of the template, which tests this card only. Run this in the root of your core:

```
git -C ../MiSTer2MEGA65 archive 9f575351 M2M/rom/tests/rosm_save_test.asm M2M/rom/tests/rosm_save_test.py | tar x
```

When your core takes `feature-keyboard-shortcuts.md` later, it needs the test of the template again.

On the hardware, use an SD card with the file for the settings, open and close the menu, and open it again.

## Origin

Reported, explained and fixed by Rhialto, issue #58. MiSTer2MEGA65, commit `bcb34f4` (2026-08-05). C64MEGA65 has the same change in `ba886b45`.
