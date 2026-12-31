# A drive saves its complete image, also if the SD card is mounted again meanwhile

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

The Shell saves a changed disk image in small steps. In between, up to 512 bytes wait in the sector buffer of the FAT32 library, which all files share. When the SD card is mounted again in this moment, the library drops them. The Shell mounts the card again when it could not open a remembered file at the start, and when it has seen another slot become active. `FLUSH_CACHE` did not notice it. It went on behind the lost bytes and reported that everything is saved, so a part of a sector on the card kept its old content.

Now `FLUSH_CACHE` notices it and saves the image again from the beginning. Nothing is lost, because the complete image is still in the RAM. This also works if that mount fails because the card needs longer than the library waits (1.5 seconds). If the card does not take the data the second time, the core stops with a fatal error ("Write disk: ..."), as after every other failed write.

## Who needs it

Every core with virtual drives that write. It matters most together with `feature-remember-files.md`: there the Shell mounts the card again when a file cannot be read at the start.

## Does your core have it?

Run this in the root of your core:

```
grep -c _FC_CONT_1 M2M/rom/shell.asm
```

A 0 means that you do not have it.

## Files

- `M2M/rom/shell.asm`: in `FLUSH_CACHE`, from `_FC_CONT` to `_FC_CONT_1`
- `M2M/rom/remember.asm`: the first three instructions at `_RMBA_SD`
- `M2M/rom/tests/remember_test.py` and the commands `sd` and `slow` of `shell_emu.c`

## How to take it over

1. Take the lines from `_FC_CONT` to `_FC_CONT_1`. The first four instructions, from `MOVE SDG_FLAGS, R8` to the jump to `_FC_BEGIN`, belong to `fix-sd-slot-guard.md`: leave them out until you take that card, and put the label `_FC_CONT` in front of the next instruction. The other lines need the FAT32 library of the QNICE version that comes with this template: it writes back the data of a file before another file gets the buffer (`FAT32$FLUSH_OWNER`), and only a mount drops it. With an older library, take `fix-qnice-fat32.md` first.
2. `FLUSH_CACHE` finds out that its bytes are gone by `FAT32$DEV_BUFFERED_FDH`: the drive does not own the sector buffer any more. Only a mount that works clears this word. So take the three instructions at `_RMBA_SD` as well: they clear it before the mount. If your core serves the drives after a failed mount at another place, clear it there, too. Otherwise the write-back goes on while the card is still busy, and the drive counts as saved with old bytes or with the partition table in its image.
3. The write-back starts again on the card that is mounted now, and `FLUSH_CACHE` cannot tell whether this is still the card of the image. On another card, going on would write only the rest of the image, and starting again writes all of it. What keeps a drive from writing to another card is the guard of `fix-sd-slot-guard.md`. Its question `SDG$HAS_CARD` has to come before this restart, as it does in the template.

## Test

`python3 run_tests.py remember`

This is the suite of `feature-remember-files.md`. It runs the complete firmware with remembered files, so it needs that card with everything that it names, `feature-string-rom.md` and `feature-settings-flags.md`. In a core without them leave it out.

## Origin

New in the template, 2026-12-30, by sy2002.
