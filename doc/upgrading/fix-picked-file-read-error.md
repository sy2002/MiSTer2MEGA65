# A file that cannot be read does not take the disks out of all drives

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

The user picks a file in the file browser, and the SD card cannot read it. `PREP_LOAD_IMAGE` of the core notices it and refuses the file. But the SD card controller stays in its error state, in which it ignores all commands, and only a mount ends it.

Without the guard of the SD card, the next access to the card stops the core with a fatal error. With the guard (`fix-sd-slot-guard.md`) the core goes on, but the guard takes the card for gone: all drives are empty afterwards, and what they had not saved yet is lost, because of one bad file. "Next disk" (`VD_NEXT_DISK`) has the same defect.

Now the Shell asks the controller when the core has refused a file. After an error it mounts the card again. If it is still the same card, all drives keep their disks and go on saving. The user sees the error message as before, and then the file browser starts again in its first folder. "Next disk" ends with the status 4 and leaves the drive as it is.

There is a second defect in the same place. For a disk image, `LOAD_IMAGE` calls `PREP_LOAD_IMAGE` twice (`fix-mount-reject.md`), the second time with the file handle of the drive. If the card fails only at this moment, the drive keeps its old disk, but its handle belongs to the new file. The next time the drive saves, the whole old disk goes into the new file, without a message, and the old file does not get the new data. Now the drive gets the handle of the old file back.

### What stays

This card only helps with an error that `PREP_LOAD_IMAGE` meets before the copy begins, and answers with a refusal. The Shell opens the file before it asks the core, which reads the folder and the first sector of the file, and it copies the file afterwards. An error in one of these steps, up to the last byte of the copy, still stops the core with a fatal error. It can be a sector that cannot be read, or a card that is exchanged, taken out or fails.

What the drives have not saved yet is lost then. And if another drive is in the middle of a save at this moment, its file stays half new and half old: only `HANDLE_IO` goes on with a save, and after a fatal error nobody calls it any more. Before a disk image is mounted, the Shell waits only for the drive that gets it (`fix-unsaved-data-while-browsing.md`), and before a cartridge or a ROM for all drives (`fix-load-wait.md`).

So tell your users to pick a disk only when no drive shows `<Saving>`. The chapter `doc/developers/drives.md` of the template, "An error while a file is loaded", also shows how the Shell waits for all drives before a disk image.

## Who needs it

Every core with virtual drives whose `PREP_LOAD_IMAGE` reads the file.

## Does your core have it?

Run this in the root of your core:

```
grep -c 'SDG.REFUSED' M2M/rom/shell.asm
```

A 0 means that you do not have it.

## Files

- `M2M/rom/sdguard.asm`: `SDG$REFUSED`, and `SDG$AGAIN` is there without the remembered files, too
- `M2M/rom/shell.asm`: one line in `HANDLE_MOUNTING`, behind the call of `LOAD_IMAGE`; in `LOAD_IMAGE` the lines from the second call of `PREP_LOAD_IMAGE` to `_LI_ACCEPTED`, `R3` at the beginning, and the label `_LI_COPYFATAL`
- `M2M/rom/vdrives.asm`: `_VDNX_SKIP` in `VD_NEXT_DISK`
- `M2M/rom/tests/`: `remember_test.py` (`picked_file`), `mount_wait_test.py` (`asked`), the pin `load_image` in `strrom_test.py`, and stand-ins in `mounting_test.asm` and `next_disk_test.asm`

## How to take it over

1. Take `fix-sd-slot-guard.md` first: the routine is a part of the guard.
2. Take `SDG$REFUSED`. `SDG$AGAIN` stands in front of it: it must not depend on `REMEMBER_FILES` any more.
3. Call it right behind the refusal, before anything calls `HANDLE_IO`: `HANDLE_IO` empties the drives that have lost their card. So it stands in front of the error message, which waits for a key.
4. If your core reads files at another place with a routine like `PREP_LOAD_IMAGE`, do the same there. After an error the active folder is the root folder. `SDG$REFUSED` sets the file browser back for that, and your code must not use an old list of files or an old folder.
5. `PREP_LOAD_IMAGE` has to refuse a file that it cannot read. If it accepts the file, the Shell reads it itself, and an error there stops the core, with the damage that "What stays" describes.
6. In `LOAD_IMAGE`, take the lines behind the second call of `PREP_LOAD_IMAGE`. They need the copy of the old file handle in `_DIRBR_FH` that `SAVE_OLD_DISK` uses (`fix-unsaved-data-while-browsing.md`). Take `R3` with them: it is 0 until the copy begins. If the slot has changed for a moment in the middle of the copy, `LOAD_IMAGE` opens the file again, and then the buffer of the drive has the new image already. With the old handle this image would go into the old file. So a refusal at this moment is a fatal error, like every other read error in the middle of the copy.

One limit: "Next disk" does not skip a file that cannot be read. It answers with the status 4 each time, and the user needs the file browser to get past this file.

## Test

`python3 run_tests.py remember next-disk mounting mount-wait strrom`

Most of these suites need more cards. Leave out a suite until your core has what it needs:

- `remember` is the suite of `feature-remember-files.md`, because its core reads the file in `PREP_LOAD_IMAGE`. The section "Test" of that card names what else it needs.
- `mounting` and the suite of `feature-next-disk.md`: see the section "Test" of that card.
- `mount-wait` looks at step 6, in its function `asked`. What it needs is in the section "Test" of `fix-unsaved-data-while-browsing.md`.
- `strrom` needs `feature-string-rom.md`.

## Origin

New in the template, 2026-12-30, by sy2002. Found by reading.
