# A callback for background tasks of the core

- Kind: feature
- Area: firmware
- Size: S

## What you get

The Shell calls the routine `HANDLE_CORE_IO` of your core all the time: in its main loop, and also while it waits for a key in the menu, in the file browser and on a help screen. There are no calls during two kinds of waiting: during the fixed pauses of up to two seconds (`WAIT1SEC`, `WAIT333MS` and `WAIT_FOR_SD` in `tools.asm`), and while the Shell waits for the answer of the device after it has copied a ROM or a cartridge from the menu. In `HANDLE_CORE_IO` your firmware can do work that must not stop while the menu is open. The Amiga core uses it to write changed floppy tracks back to the SD card, the C64 core to show in the menu what its internal disk drive is doing.

## Who needs it

Cores with storage that does not use `vdrives.vhd`, or with something else to do in the background.

## Does your core have it?

Run this in the root of your core:

```
grep -rn HANDLE_CORE_IO M2M/rom/shell.asm CORE/m2m-rom/m2m-rom.asm
```

You need a line with `RSUB` in `shell.asm` and a routine in `m2m-rom.asm`.

## Files

- `M2M/rom/shell.asm`, the call in `HANDLE_IO`
- `CORE/m2m-rom/m2m-rom.asm`, the routine, with the rules in the comment above it
- `M2M/rom/tests/handle_io_test.asm` and `handle_io_test.py`

## How to take it over

1. Add the call in `HANDLE_IO`, behind the part that notices a change of the SD card. Move the label `_HANDLE_IO_0` to this line.
2. Add the routine with its comment to `m2m-rom.asm`. A core without a background task needs it as well, with a single `RET`. Without it the firmware does not assemble. The code of the template belongs to its demo core: `CLOCK_SHOW` shows the time in the first line of the menu. It needs the constant `CLOCK_COLUMN` above it, the variable `CLOCK_SECOND`, `C_MENU_CLOCK` in `mega65.vhd`, the text `00:00:00` at this column of the line in `OPTM_ITEMS`, and `feature-live-text.md`. Take it only if you want this.

The rules in the comment matter: return quickly, keep all registers, and initialize your variables in `START_FIRMWARE`. The first call can come before `PREP_START`.

If your code writes to the SD card, it must never write to another card than the one from which you opened the file. How you check this in every call depends on one other change:

- **If you have `fix-sd-slot-guard.md`**: remember the variable `VD_SDGEN` when you open the file. Any other value means that the card is gone. This variable does not notice a card that was exchanged in the same slot, but `SDG$CHECK` does: call it at the beginning of each call in which you write. The comment of `HANDLE_CORE_IO` has the complete rule, with the two errors that are not fatal.
- **If you do not have it**: check that `SD_CHANGED` is 0, and that the bit `M2M$CSR_SD_ACTIVE` of the register `M2M$CSR` is the one from when you opened the file. `SD_CHANGED` alone is not enough: it stays 0 when the user switches the card with F1 or F3 in the file browser, and the browser sets it back to 0. A card that was exchanged in the same slot is not noticed.

After one difference give up the file handle for good, together with the device handle. The next call may see the old slot again, but with another card in it.

## Test

`python3 run_tests.py handle-io`

The suite tests all of `HANDLE_IO`, so it also needs `fix-flush-one-drive.md`: take both cards. Without that one it says FAIL although this change is right, because it expects that only one drive at a time saves its data.

## Origin

The Amiga core (AExp), commit `2dece73`, and C64MEGA65, commit `92c5f742`, both by sy2002. In the Amiga core it is marked with `M2M-UPSTREAM core-io-hook`.
