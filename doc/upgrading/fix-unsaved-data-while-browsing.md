# Mounting another disk image does not destroy unsaved data

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

A disk image is mounted, and the user opens the file browser to choose another one. The machine goes on meanwhile, and it may write to the old disk, for example because a program is still saving. When the user picks a file, the Shell loads the new image over the old one, and the data that the drive has not saved yet is gone. If the Shell is in the middle of saving at this moment, it is worse: it goes on with the new image and the old position, the old file stays half new and half old, and the Shell stops with "Write disk: Writing failed."

Now the Shell looks at the drive once more when the user has picked a file. If there is unsaved data, a window asks the user to wait, and the new image is mounted as soon as everything is saved. Space, Run/Stop and Enter leave the window, and the old image stays.

The machine also goes on while the Shell copies the new image, which takes some seconds. A simulated disk drive that saves track by track can hand in the next block in exactly this time. Without this change the Shell takes the block after the mount, puts it into the new image, and saves it there: the new file on the SD card is damaged for good, without a message. Now the block goes into the old file, where it belongs. On a real machine, too, what was written before the disk was changed is on the old disk.

This closes the gap that step 5 of `fix-load-wait.md` names.

"Next disk" (`VD_NEXT_DISK`) has both gaps as well, and a third one: a block that the drive hands in while the Shell reads the folder. It answers "saving is pending" now.

## Who needs it

Every core with virtual drives that can write.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'SAVE_OLD_DISK' M2M/rom/shell.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/shell.asm`: in `HANDLE_MOUNTING` from `_HM_SDMOUNTED3` to `_HM_SDMOUNTED3L`, and `R4` at the call of `SELECT_FILE` and at `_HM_PRESEL`; the routine `SAVE_OLD_DISK`, its two calls around `VD_STROBE_IM`, `RSUB _HM_NAME, !C` behind the second one, and in `LOAD_IMAGE` the copy of the old file handle
- `M2M/rom/vdrives.asm`: `VD_ALL` and the two lines for it in `VD_DIRTY`, and `_VDNX_LOAD` in `VD_NEXT_DISK`
- `M2M/rom/warnings.asm`: `WARN$WAIT_FOR` and the text `WRN_WAIT_MOUNT`
- `M2M/rom/tests/mount_wait_test.py`, `mounting_test.asm`, `next_disk_test.asm`, `warnings_test.py`

## How to take it over

1. Take `fix-load-wait.md` and `fix-mount-reject.md` first. The first one has the same wait for cartridges and ROMs, and this change makes one piece of code of both: a ROM waits for all drives (`VD_ALL`), a disk image only for its own drive. The second one makes the subroutine `_HM_NAME` and asks the core with the spare file handle `_DIRBR_FH`, and step 5 uses both. Take `fix-sd-slot-guard.md` in the same step as this card. `SAVE_OLD_DISK` and `WARN$WAIT_FOR` call routines of the guard (`SDG$...`), and the firmware does not assemble without them.
2. `VD_DIRTY` comes with `fix-load-wait.md`. Take `VD_ALL` with its two lines there, and `WARN$WAIT_FOR`. `WARN$WAIT` stays as it is for your own calls.
3. Take the lines with `R4`. A file that "Next disk" or a remembered file has chosen does not wait here: `HANDLE_MOUNTING` has looked at the drive at `_HM_MOUNTED`, and nobody has called `HANDLE_IO` since then.
4. The rule of `fix-load-wait.md` counts for drives as well: from the last look at the drive to the end of `LOAD_IMAGE` nobody may call `HANDLE_IO`, also not your `PREP_LOAD_IMAGE`.
5. Take `SAVE_OLD_DISK` with all three places that belong to it:
   - `LOAD_IMAGE` copies the file handle of the drive into the scratch handle `_DIRBR_FH`, and clears the flags in the copy. The place for these lines is behind the question to the core with the scratch handle, when the core has accepted the file, and before `LOAD_IMAGE` opens the file with the handle of the drive. So nobody may use `_DIRBR_FH` between `LOAD_IMAGE` and the mount.
   - The first call is right before `VD_STROBE_IM`. `R9` says whether the drive had a disk image. If it was empty, a waiting block belongs to no file and is dropped.
   - The second call is right behind `VD_STROBE_IM`, for a block that has come between the last question and the strobe.

   `SAVE_OLD_DISK` answers the drive with `VD_ACK_WR`, a constant of `feature-vdrives-keep-mounted.md`. If your core does not have that card, add the line `VD_ACK_WR .EQU 0x0003` to `M2M/rom/sysdef.asm`, otherwise the firmware does not assemble. The value also fits to a `vdrives.vhd` without that card, which looks only at the lowest bit.

   If the user picks the file again that is mounted already, the block stays where it is, and `HANDLE_IO` puts it into the new image as always. A block that is bigger than the rest of the old file is cut off at the end of the file, as in `FLUSH_CACHE`. If the SD card fails in this moment, or somebody exchanges it, the block cannot be saved. Then the new image counts as one without its card: nothing is written to it, and the window "Unsaved data is lost" of `fix-sd-slot-guard.md` tells the user. The window names the old disk image, because this file is not complete. That is why the menu line of a drive gets the new name only behind the second call, with `RSUB _HM_NAME, !C`, and the call of `_HM_NAME` at `_HM_SDMOUNTED6A` is only for a cartridge or ROM (`CMP 1, R5` and `RSUB _HM_NAME, Z`). All of this needs the `SUB` behind `VD_SDGEN` in the lines that fill `VD_NXT_INFO`.
6. The window needs a screen of 45 x 33 characters, see step 4 of `feature-warning-windows.md`. With this change every core with a drive can show it.

## Test

`python3 run_tests.py mount-wait load-wait mounting next-disk warnings`, and `sim-new-disk` if you have the full-system simulation (`tool-fullsystem-sim.md`): there the real `vdrives.vhd` hands in the block.

All of these suites test this card together with `fix-sd-slot-guard.md`. Three of them need more cards:

- `mounting` and the suite of `feature-next-disk.md`: see the section "Test" of that card.
- `mount-wait`: `fix-picked-file-read-error.md` for the sessions in its function `asked`, and `feature-remember-files.md` for the ones in `restore`. Until you take these cards, delete `+ asked()` or `+ restore()` in the last line of the function `test` in `mount_wait_test.py`. Without the second card also copy `M2M/rom/tests/remember_test.py` along, from which the test takes a piece of code.

## Origin

Found by reading while the chapter about the drives was written. The C64 core has the same defect. The repair was written for the template.
