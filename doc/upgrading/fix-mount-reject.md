# A file that the core refuses does not damage the mounted disk image

- Kind: fix
- Area: drives
- Size: M

## What goes wrong without it

Your core can refuse a file in `PREP_LOAD_IMAGE`, for example a disk image of the wrong size. The Shell shows the error message, and the user leaves the file browser with Run/Stop. The image that was mounted before stays in the drive. But the Shell has already changed two things:

- The file handle of the drive points to the refused file. The next time the drive writes, the Shell saves the mounted image into the refused file. That file is damaged, and the mounted image never gets the new data. The user sees nothing of it.
- The menu line of the drive shows the name of the refused file. The same happens to the line of a cartridge or ROM.

## Who needs it

Every core with virtual drives whose `PREP_LOAD_IMAGE` can return an error. A core that only loads cartridges or ROMs gets the right name in the menu.

## Does your core have it?

Run this in the root of your core:

```
grep -c 'RSUB  *PREP_LOAD_IMAGE' M2M/rom/shell.asm
```

A 1 means that you do not have it. With the fix there are two calls.

## Files

- `M2M/rom/shell.asm`: `LOAD_IMAGE` and `HANDLE_MOUNTING`
- `M2M/rom/vdrives.asm`: a comment in `VD_NEXT_DISK`
- `CORE/m2m-rom/m2m-rom.asm`: the comment of `PREP_LOAD_IMAGE`
- `M2M/rom/tests/`: `mounting_test.asm`, `mounting_test.py`, `load_image_test.asm`, `load_image_test.py`, `strrom_test.py`

## How to take it over

1. In `LOAD_IMAGE`, take the block that starts with "Check the file with PREP_LOAD_IMAGE". It opens a disk image with the spare file handle of the file browser, `_DIRBR_FH`, and asks the core. Only if the core accepts the file, the Shell opens it with the file handle of the drive. The core can still refuse it then, if the SD card fails at this moment: `fix-picked-file-read-error.md` has the lines for this case. Two pieces of this block belong to other cards. Leave them out until you take these cards, otherwise the firmware does not assemble, or it copies a handle that nobody uses: the calls of `SDG$BEGIN`, `SDG$WAS_RESET` and `SDG$CHECK` with the jumps behind them (`fix-sd-slot-guard.md`; the label `_LI_ASK` moves to the next instruction), and behind the question to the core the lines from the comment "From now on the scratch handle keeps the old file" to `MOVE 0, @R9` (`fix-unsaved-data-while-browsing.md`).
2. In `HANDLE_MOUNTING`, move the block that copies the name for the menu line. It stood in front of the call of `LOAD_IMAGE` and now follows the label `_HM_SDMOUNTED6A`, behind the line that saves the image type in `R6`. The line `MOVE R8, R2` in front of the block stays where it is: `R2` holds the file name for `LOAD_IMAGE` and for the block.
3. Make a subroutine of this block: the label `_HM_NAME`, the `RET` at its end, the `RSUB` and the `RBRA` to `_HM_SDMOUNTED6N` in front of it. In the template this `RSUB` is only for a cartridge or ROM (`RSUB _HM_NAME, Z`), and a drive gets its name behind the mount strobe, because of `fix-unsaved-data-while-browsing.md`. Without that card write `RSUB _HM_NAME, 1` for both. Take the second call of `_HM_NAME`, in front of `SAVE_DEVSEL` in the part that prints the error message. A device with a parser, for example for cartridges, finds an error only after it has got the file. The old cartridge is gone then, and the menu line has to show the new file. Take the two lines around this call as well, `MOVE R1, @--SP` and `MOVE @SP++, R1`: `R1` holds the address of the message, and `_HM_NAME` changes it. Without them the Shell prints machine code as the message.
4. Take the comparison with `CRTROM_CSR_ERR_STRT` in front of this call, also if you do not have the string ROM. Only the message of a device has this address. A message of `PREP_LOAD_IMAGE` can be anywhere else, also in the RAM if your core builds it there, and then the old file is still loaded and its name stays in the menu line.
5. Look at your `PREP_LOAD_IMAGE`. For a disk image it runs more than once now, first to ask and then to load, each time with a file handle that starts at the first byte. If it changes something in your core, for example a mode of the drive, this happens while the old image is still mounted. Do such things later.
6. If you have the string ROM, take the pin `load_image_check` of `strrom_test.py` and add its name to your entries in `ALLOWLIST`. The pin is a copy of the lines around the first question to the core, so take the calls and jumps that you have left out in step 1 out of the pin as well.

## Test

`python3 run_tests.py mounting load-image strrom`. `load-image` looks at the file handle of the drive after a refused file, `mounting` at the menu line, also after an error of the device. Both fail without the fix.

These suites test other cards as well, and they fail in a core that does not have them, although this change is right:

- `load-image` needs `fix-image-type.md`, `feature-unload-crtrom.md` and `feature-rom-without-csr.md`. Its case for this card is `the core refuses the file`.
- `mounting` needs `fix-load-wait.md`, `fix-rom-string-sharing.md`, `feature-keyboard-shortcuts.md`, `feature-next-disk.md`, `feature-unload-crtrom.md`, `fix-unsaved-data-while-browsing.md` and `fix-sd-slot-guard.md`. The section "Test" of `feature-next-disk.md` says how to run it without the last two. That older suite does not look at a message in the RAM (step 4).
- `strrom` needs `feature-string-rom.md`. A core without the string ROM leaves it out.

## Origin

C64MEGA65, commit `06cda884` by sy2002, 2026-11-12. The defect is as old as the virtual drives.
