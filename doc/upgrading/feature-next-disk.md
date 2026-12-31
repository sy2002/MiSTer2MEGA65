# Next disk: mount the image that follows in the folder

- Kind: feature
- Area: drives
- Size: L

## What you get

Many games come on several disks, one image per side, in one folder. With one key press the Shell mounts the image that comes next, in the order of the file browser. After the last one it starts again with the first one. Folders, empty files and images that the core refuses are skipped. A message shows the name of the new image, and the core keeps running.

It works like a mount in the file browser. When the user opens the browser afterwards, it is in this folder with the cursor on the new image. If the drive is empty or the SD card was changed, the core can open the browser instead.

In the demo core, F10 (Shift and F9) does this for drive X.

## Who needs it

Every core with disk drives, once it has the keyboard shortcuts.

## Does your core have it?

Run this in the root of your core:

```
grep -n '^VD_NEXT_DISK' M2M/rom/vdrives.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/vdrives.asm`: `VD_NEXT_DISK`, and new variables in `VD_INIT`
- `M2M/rom/dirbrowse.asm`: `DIRBROWSE_NEXT`; `DIRBROWSE_READ` can list the current folder (`R9` = 0) and stores the start cluster of every entry
- `M2M/rom/selectfile.asm`: `_ELEMENT_FOUND`, because the entries have two more words
- `M2M/rom/shell.asm`: `HM_PRESELECT`, `VD_SDGEN` and `VD_NXT_INFO` in `HANDLE_MOUNTING`
- `M2M/rom/shell_vars.asm`: these variables; `VD_INIT` clears them in one go, so keep their order
- `CORE/m2m-rom/shortcut_keys.asm`: `_SCK_NEXT_X` and `SC_NEXT_IN`
- `M2M/rom/tests/bankdepth_test.py`: `SC_NEXT_IN` in the table `INDIRECT`. Without it the test does not follow this routine and reports a depth that is too small

## How to take it over

**Without the guard of the SD card.** `VD_NEXT_DISK` and `HANDLE_MOUNTING` of the template also have the changes of `fix-sd-slot-guard.md`, `fix-unsaved-data-while-browsing.md` and `fix-picked-file-read-error.md`. They call routines whose names begin with `SDG$`, and one of them counts `VD_SDGEN`. If your core does not take these cards in the same step, take the pieces of `vdrives.asm`, `shell.asm` and `selectfile.asm` from commit `62008311` of the template, the last one without them, for example with `git -C ../MiSTer2MEGA65 show 62008311:M2M/rom/vdrives.asm`.

1. Take over `feature-browser-sort.md` and `feature-keyboard-shortcuts.md` first.
2. Take all pieces of the firmware together. An old `selectfile.asm` with the new `dirbrowse.asm` mixes up files and folders. The firmware grows by about 290 words. Behind `_VDNX_READ`, `VD_NEXT_DISK` calls `RMB$NXT_DIR`, which belongs to `feature-remember-files.md`, a card that comes after this one. Until you take it, leave out the two lines `MOVE R7, R8` and `RSUB RMB$NXT_DIR, 1` there, and in `selectfile.asm` and `shell.asm` every call of `RMB$...`. Otherwise the firmware does not assemble.
3. Call `VD_NEXT_DISK` only inside of `SC$SESSION`, as `shortcut_keys.asm` shows it. The name that it returns is only valid until the next file operation, so make the message in there.
4. If your core has more than one drive, use one action per drive, and check whether the drive is switched on. `VD_NEXT_DISK` does not look at the other drives. If the next image is already mounted in another drive, for example side 2 of a game in the second drive, both drives have a copy of their own and write it back to the same file: the last one wins. The file browser allows this as well, but with one key it happens more easily.
5. If `FILTER_FILES` or `PREP_LOAD_IMAGE` of your core look at the menu group: they get the one of the drive, as in the file browser. `VD_NEXT_DISK` calls `PREP_LOAD_IMAGE` for each file that comes into question, also for files that are not mounted afterwards. `LOAD_IMAGE` calls it again for the one that is mounted, with `fix-mount-reject.md` twice. So `PREP_LOAD_IMAGE` must not remember anything that is only true for a file that is loaded.
6. Take `fix-saving-text.md` with it. Otherwise the menu line of a drive can lose its label after the next image has been mounted.

## Test

`python3 run_tests.py next-disk mounting shortcut-actions dirbrowse`

`shortcut-actions` checks the keys of the demo core. Two of the others also need more cards. Without them they do not assemble, or they say FAIL although your change is right:

- Both need the question at `_HM_MOUNTED` of `fix-load-wait.md`, which calls `VD_DIRTY`.
- The suite of this card needs `fix-image-type.md`, because it looks at the type of each image.
- `mounting` needs `fix-rom-string-sharing.md`, `fix-mount-reject.md` and `feature-unload-crtrom.md`.
- Both test the Shell with `fix-sd-slot-guard.md` and `fix-unsaved-data-while-browsing.md`. For a core without them take the two suites as they are in commit `62008311`. There `mounting` also needs `fix-sdchange-r0.md`:

```
git -C ../MiSTer2MEGA65 archive 62008311 M2M/rom/tests/next_disk_test.asm M2M/rom/tests/next_disk_test.py M2M/rom/tests/mounting_test.asm M2M/rom/tests/mounting_test.py | tar x
```

## Origin

C64MEGA65, issue #142, commit `05db0444` by sy2002, with a repair for empty files from `a2b5c710`. New in the template: the callbacks get the menu group, and the test uses the real file browser and the real mounting code.
