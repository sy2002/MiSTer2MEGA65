# The Shell never writes to another SD card

- Kind: fix
- Area: drives
- Size: L

## What goes wrong without it

A mounted disk image and the settings file have a file handle that says where on the SD card the file is. When the user exchanges the card, the handle still points to this place. The next time the drive saves, the Shell writes the disk image over whatever the new card has there. Nobody notices it until a file of this card is broken.

This happens when a card is put into the slot at the back while the one under the trapdoor is in use, when the user switches the slot in the file browser with F1 or F3, and when the user exchanges the card in the same slot. The SD card controller does not help: it starts a new card by itself and repeats the write.

Now each write goes through a guard. A card that is not the one of the file is never written to, not even one byte, also when the write-back is already running.

The same happens on a smaller scale when the slot changes for a moment and comes back, for example because somebody touches a card. Nobody sees this change, but it resets the SD card controller. Until the card has started again, writes into the sector buffer are lost, a command to read does nothing, and all bytes of the buffer read as the first one. There is no error. A disk image that is copied in this moment gets up to 512 wrong bytes, and the next save writes them to the card. And with wrong bytes of the FAT a save lands in another file. And if it happens while the settings are read at the start, all of them are off, no file is remembered any more, and the next change of a setting saves this. Now the Shell notices it (`SDG$BEGIN` in `sdguard.asm`): it reads the sector again, copies the image again, reads the settings again, or starts the write-back again.

One moment is left: the few microseconds between the read of an entry of the FAT and its use. The wrong entry mostly names a cluster that the card does not have. Then the read fails, and for the guard the card is gone. If this happens while a drive saves, its unsaved data is lost, and a window says so. If it happens while a disk image is copied, the core stops with a fatal error. What the other drives have not saved yet is lost then, and if one of them is in the middle of a save, its file stays half new and half old.

### What the guard does not notice

The guard recognizes a card by three sectors: the volume id with the serial number, the amount of free space, and the beginning of the root folder. So it tells two cards apart, and it notices when a computer has added, deleted or enlarged a file. It does not notice everything that a computer can do with the same card. If a file in a folder is edited in place, or replaced by another one of the same size, all three sectors can stay as they were. All D64 images have the same size. If a drive still has such a file, its next save writes the old image over the new content. So tell your users: after a card was in a computer, mount the disks again.

### What the user sees when the card is gone

- **A drive without unsaved data** is unmounted as soon as its card is gone. The machine sees an empty drive, and the menu shows `<Mount Drive>`. This is also true after F1 and F3: a drive cannot stay mounted from the other slot.
- **A drive with unsaved data**: a window says that the data is lost and names the drive. After Space the drive is empty. If the menu is open, its line shows `<Saving>`, and the window comes when the menu closes or when the user selects a line that mounts or loads something.
- **F1 or F3 while a drive has unsaved data**: the browser waits with a window until everything is saved, and then it switches. The user can leave the window and keep the card.
- **The settings** are not saved any more until the next start, also when the first card is back. The same happened before when the slot changed.
- **The same card again in the same slot** goes on as if nothing had happened, if the Shell did not need it while it was out and no computer has changed it. If a drive wanted to save in this time, or if the user has opened the file browser, the card counts as gone for all drives, although it is back, and unsaved data is lost. A drive that has been unmounted stays empty.
- **A card that is exchanged, taken out or fails while the Shell opens or copies a file** stops the core with a fatal error, for example `File selected in the browser not found.` with the error code `EE40`. What the drives have not saved yet is lost, and if another drive is in the middle of a save, its file stays half new and half old. See "What stays" in `fix-picked-file-read-error.md`.
- **The file browser finds no file**, for example because the card has no cartridges: the slot stays as it is while a drive has a disk image or a ROM from the menu is loaded. Before, the browser went back to the slot that the hardware chooses, and the drives lost their card although nobody had touched it. To get to the other card, the user opens the browser for a drive and presses F1 or F3 there.
- **Space on a drive that has lost its card** empties the drive, and the menu stays open.

A card that is exchanged in the same slot is noticed when the Shell uses it the next time: when a drive saves, when the user opens the file browser or picks a file, or when the settings are saved. Until then the machine works with the disk image in the memory, and the menu still shows its name.

### What a core gets that reads a file through `CONFIG_DEVH`

`CONFIG_DEVH` is the device handle of the settings file. A core must not open files of its own with it, also not files that it only reads. The right handle is `HANDLE_DEV`, and step 9 below has the steps. If your core has such code already, change it. The Amiga core has it: it reads its screen file this way in `PREP_START`. There are three reasons:

- **A read can destroy a sector of a disk image.** There is one sector buffer for all files, and the FAT32 library only knows for each device handle whose data is in it. A read through `CONFIG_DEVH` does not notice that a drive has filled a part of the buffer through `HANDLE_DEV`. It overwrites these bytes, and then the Shell writes the mixture into the disk image of the user. There is no error and no window. Through `HANDLE_DEV` the library first writes what is in the buffer. It also goes wrong in the other direction: if the Shell uses the SD card between two calls of `f32_fread` through `CONFIG_DEVH`, the second one can return a byte of a disk image.
- **After a change of the card the handle is of no use any more.** `f32_fopen`, `f32_fseek` and `f32_fread` end with an error, see below. The user can exchange the card also while the welcome screen is open, so this can happen in `PREP_START` already. Through `HANDLE_DEV` the core can mount the new card and look for its file there.
- **A second mount can destroy a file.** Never call `f32_mnt_sd` for `CONFIG_DEVH`. It takes the guard out of the handle, and the next save of the settings can destroy a file on the new card. The Amiga core does this for its menu item `Reload Screen Config`, because the user may have changed the card.

This is what such code gets until you have changed it:

- When the card of the settings is gone, each read of a sector ends with an error, mostly `SDG_ERR_CARD` (`0xEE40`). Stop at the first one. If the core reads on with `f32_fread`, it gets wrong bytes, and not always another error.
- The card counts as gone not only when the user has exchanged it. The same happens after F1 or F3 in the file browser, also when the user comes back to the first card. It happens when the Shell sees that the slot has changed for a moment, because somebody has touched a card. It also happens after a read error, and when the core writes through `CONFIG_DEVH` more than a quarter of a second after its last access to the card.
- The error mostly stays until the next start of the core, also when the card is back in its slot. There is one exception: if the Shell has to mount the card again after an error, and it is still the card of the settings, then `CONFIG_DEVH` works again. The settings can stay off all the same.
- A sector that the core writes is dropped without an error, like the one of the settings. Only if `f32_fwrite` or `f32_fseek` has to read a sector from the card first, the core gets the error of this read. So the core cannot know whether its data is on the card. Use `HANDLE_DEV` and step 8 below.
- If the card has no settings file, or if the core does not save its settings, nobody guards `CONFIG_DEVH`. After a change of the card the core reads whatever the other card has at this place, or a file of the other card with the same name.

## Who needs it

Every core with virtual drives that can write, and every core that saves its settings.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/rom/sdguard.asm; grep -c 'SDG[$]' M2M/rom/shell.asm
```

If the file is missing, you do not have it. If the file is there and the second command prints 0, the Shell never calls the guard, and your core is not protected.

## Files

- `M2M/rom/sdguard.asm`: the guard. Its header explains how it works
- `M2M/rom/shell.asm`: `HANDLE_IO`, `FLUSH_CACHE`, `HANDLE_MOUNTING`, `LOAD_IMAGE`, `SAVE_OLD_DISK`, `START_SHELL`, the main loop
- `M2M/rom/options.asm`: how the settings file is opened and read (`_HLP_CA_MNT`, `_HLP_CA_OFF`, `_HLP_CA_15`), and `SDG$BEGIN` and `SDG_F_SAVE` in `ROSM_SAVE`
- `M2M/rom/selectfile.asm`: F1 and F3, a folder that cannot be read
- `M2M/rom/vdrives.asm` (`VD_NEXT_DISK`, `VD_MNT_ST_OTH`), `M2M/rom/remember.asm` (`_RMB_AUTO`: `_RMBA_MNT` and `_RMBA_SD`), `M2M/rom/warnings.asm` (`WARN$WAIT` and three texts), `M2M/rom/shell_vars.asm` (`SDG_FLAGS`, `SDG_TIME` and `LOAD_IMAGE_NAME`)
- `CORE/m2m-rom/m2m-rom.asm`: the comments of `HANDLE_CORE_IO` and `PREP_START`
- `M2M/rom/tests/`: `sd_guard_test.py`, the commands `swap`, `row`, `fill`, `pause`, `bounce`, `hit` and `stuck` in `shell_emu.c`, the serial number and the free space in `mkfat32.py`, `bankdepth_test.py`, and stand-ins in `handle_io_test.asm`, `mounting_test.asm`, `next_disk_test.asm`, `system_start_test.asm`, `browser_scroll_test.asm`, `load_image_test.asm`, `help_menu_test.asm`, `menu_bits_test.asm`, `rosm_save_test.asm`, and the pins in `strrom_test.py`

## How to take it over

1. Take `fix-flush-one-drive.md`, `feature-warning-windows.md`, `feature-next-disk.md` (for `VD_SDGEN` and `VD_NXT_INFO`), `fix-load-wait.md` and `fix-save-after-remount.md` first. The first one is necessary because the guard has one flag for all drives, `SDG_F_DROP`: it says that a sector was not written, and `FLUSH_CACHE` starts the write-back again when it finds it. So only one drive may save at a time. The `HANDLE_IO` of M2M V2.0.1 saves all drives in turns. There another drive can take the flag and start again, while the drive that lost its sector goes on, and this sector is missing on the card. Take `fix-unsaved-data-while-browsing.md` in the same step as this card, because each of the two calls routines of the other one, and the firmware assembles only with both.
2. Copy `sdguard.asm`, include it in `shell.asm` and take the three variables `SDG_FLAGS`, `SDG_TIME` and `LOAD_IMAGE_NAME`. Set `SDG_FLAGS` to 0 in `START_SHELL`. `SDG$MOUNT` calls `RMB$ROOT`, which belongs to `feature-remember-files.md`. Until you take that card, leave out this line, otherwise the firmware does not assemble.
3. **All mounts of `HANDLE_DEV` go through `SDG$MOUNT`.** Search for `f32_mnt_sd`: it puts its own functions into the device handle, and then the guard is gone without a message. In the template these mounts are `_HM_SDUNMOUNTED` and `_RMBA_MNT`. If you have the remembered files, `_RMBA_SD` mounts the same card again after an error, because only this resets the controller. There use `SDG$AGAIN`: if it is still the same card, the drives keep their disks, also if the card needs a while until it is ready. The three instructions of `fix-save-after-remount.md` stay in front of it. The mounts of `CONFIG_DEVH` in `HELP_MENU_INIT` and `CRTROM_AUTOLOAD` stay as they are, and `START_SHELL` calls `SDG$INSTALL` for this handle when there is a settings file. If your core mounts `CONFIG_DEVH` a second time, remove this mount, see step 9.
4. `SD_CHANGED` means more now: it is 1 from the moment when the card is gone until the next one is mounted. Only `SDG$LOST` sets it and only `SDG$MOUNT` clears it. Remove all other places that write to it, also the two in `selectfile.asm`.
5. Take the changes in `HANDLE_IO`, `FLUSH_CACHE` and the main loop. In `FLUSH_CACHE` the question `SDG$HAS_CARD` has to come first, in front of `_FC_CONT`: there a write-back starts again when its bytes in the sector buffer are gone, and on another card it would write the whole disk image over the files of this card. This closes the gap that step 3 of `fix-save-after-remount.md` names. After an error while saving, `FLUSH_CACHE` only stops the core if the card is still there. If the Shell was busy with something else for more than a quarter of a second, a sector is not written, and the write-back starts again. From then on `FLUSH_CACHE` writes a complete sector in each call (`SDG_F_SLOW`). Without this, a write-back would never end in a core whose `HANDLE_CORE_IO` takes 50 ms. In `ROSM_SAVE` take the two places that set and delete `SDG_F_SAVE`. Only between them, a read of the settings file ends without an error when its card is gone. Without the first one, the core stops with a fatal error when it saves the settings after a change of the card. Without the second one, a core that opens a file through `CONFIG_DEVH` can hang after a change of the card.
6. **Every loop of your core that waits until the drives have saved has to call `SDG$TELL`**, or it waits forever: the data of a drive without a card is never saved. In the template these are `WARN$WAIT_FOR` and, for the firmware that runs in RAM, `_HM_SDMOUNTED3W` and `_IL_SD_ASK`.
7. **Every place that switches the slot takes the card away from all drives.** So first wait until they have saved, as `_IL_KEY_F1_F3` does, or do not switch while a drive has a disk image or a ROM is loaded, as `_HM_SDMOUNTED2C`: a core can write to the file of a ROM. Search for `M2M$CSR_SD_MODE` and `M2M$CSR_UN_SD_MODE`.
8. **If your core writes files of its own in `HANDLE_CORE_IO`, follow the comment there.** This holds for every file handle that was opened through `HANDLE_DEV`, also if you have copied a file handle of the Shell, as the Amiga core does.
   - Remember `VD_SDGEN` when you open the file, compare it in every call, and give up the file for good after one difference.
   - Call `SDG$CHECK` at the beginning of each call in which you write, and `f32_fflush` at its end.
   - Call `f32_fseek` and `f32_fwrite` in the same call.
   - Without `SDG$CHECK`, a sector that is written more than a quarter of a second after the last access to the card ends with the error `SDG_ERR_LATE`. With `SDG$CHECK` this error still comes once after a reset of the controller, because somebody has touched a card. The sector is not on the card, and nobody but you has its data: go back with `f32_fseek` and write it again. Do not stop the core. The Amiga core seeks in one call and writes the first sector of a track in the next one, and it stops at every error of the FAT32 library, so it needs both changes.
9. If your core has its own routines that read the SD card and can wait for a long time before that, call `SDG$CHECK` first. Let them open their files through `HANDLE_DEV` and not through `CONFIG_DEVH`, the device handle of the settings file, also if they only read. Do this in `PREP_START`, `OSM_SEL_PRE`, `OSM_SEL_POST` or `SC_KEY`, because the file browser is closed there. These are the steps:
   - Call `SDG$CHECK`. If it returns Carry = 0, call `WAIT_FOR_SD`, `FB_RE_INIT` and `SDG$MOUNT`, in this order, and go on only if `SDG$MOUNT` returns 0 in `R9`. `FB_RE_INIT` is necessary because the list of the file browser belongs to the old card: if the user picks a file from it, the core stops with a fatal error.
   - Call `SDG$BEGIN`, and open the file with `f32_fopen` and `HANDLE_DEV`. Give `f32_fopen` the complete path, beginning with `/`. Without it the library looks in the folder that the user has opened last.
   - Read the file to its end in the same call. If you keep it open for a later call, compare `VD_SDGEN` and call `SDG$CHECK` there first, as in step 8. Otherwise the core can read from another card.
   - What the core has read can be wrong if somebody has touched a card, and there is no error. So call `SDG$WAS_RESET` behind the last byte. If it returns Carry = 1, begin again with `SDG$BEGIN` and `f32_fopen`.
   - Stop at the first error, and go on without the file or show a message.

   In all other callbacks never call `SDG$MOUNT` or `FB_RE_INIT`. `HANDLE_CORE_IO` and `FILTER_FILES` also run while the file browser is open, and `PREP_LOAD_IMAGE` runs while the Shell loads a file. After `SDG$MOUNT` the Shell does not notice that the list on the screen belongs to the old card, and the next file that the user picks stops the core with a fatal error. `FB_RE_INIT` deletes the context, and `PREP_LOAD_IMAGE` gets a 0 in `R9` in place of `CTX_MOUNT_DISKIMG`. So only call `SDG$CHECK` there. If it returns Carry = 0, give up, and open the file later in one of the four callbacks above. In `PREP_LOAD_IMAGE` also leave out `SDG$BEGIN` and `SDG$WAS_RESET`: the Shell has called `SDG$BEGIN` before, and it asks `PREP_LOAD_IMAGE` again after a reset.

   A read through `CONFIG_DEVH` ends with an error when the card of the settings is gone, mostly until the next start, and a read while a drive saves destroys a sector of its disk image. The section "What a core gets that reads a file through `CONFIG_DEVH`" above says more. The Amiga core opens its screen file this way (`LOAD_SCREEN_OFFSETS`), and it mounts `CONFIG_DEVH` a second time (`_OSP_SCR_RM`). In a core with a welcome screen the error can come at the start already, in `PREP_START`, because the user can change the card while the welcome screen is open.
10. Take `SDG$BEGIN` and `SDG$WAS_RESET` with all their calls. They belong around everything that must be right as a whole: the copy in `LOAD_IMAGE`, the write-back, the block in `SAVE_OLD_DISK`, the mount, the settings file up to its last value. They also belong around the first call of `PREP_LOAD_IMAGE` in `LOAD_IMAGE` and around the one in `VD_NEXT_DISK`, or a good file is refused. In `LOAD_IMAGE` take the call of `SDG$CHECK` with it: if the card is gone, the file cannot be opened again, and the core would stop. In `HELP_MENU_INIT` take the jump to `_HLP_CA_OFF` with it: if the card cannot be mounted a second time, the core has its factory settings, and they must not be saved into the file that is still open from the first time. If your core copies a file by itself and writes it back later, do the same there: call `SDG$BEGIN` before `f32_fopen` and `SDG$WAS_RESET` behind the last byte, and start again if it returns Carry = 1.
11. Take the limit in `SAVE_OLD_DISK` (`SOD_ROUNDS`). It ends the routine if a drive hands in the same block 256 times, because it does not take back its request. Then all drives lose their card. It must only count the same block: a drive can have many different blocks one after the other.

Together with `fix-unsaved-data-while-browsing.md` the guard needs about 1,500 words of ROM and three words of RAM.

## Test

`python3 run_tests.py sd-guard mount-wait load-wait handle-io mounting next-disk remember bank-depth stack-room`

Some of these suites need more than the cards of step 1. Without the other cards they stop, or they say FAIL although your change is right. Leave out a suite until your core has what it needs:

- `handle-io`: `feature-core-io-hook.md`. It expects a call of `HANDLE_CORE_IO` in every case, and that one drive at a time saves (`fix-flush-one-drive.md`).
- `remember`: `feature-remember-files.md` and `fix-picked-file-read-error.md`, and the other cards that the section "Test" of the first one names.
- `mount-wait` and `stack-room`: `feature-remember-files.md`, because both build a firmware with remembered files. `mount-wait` also needs `fix-picked-file-read-error.md`. The section "Test" of `fix-unsaved-data-while-browsing.md` says how to run it without these two cards.
- `mounting` and the suite of `feature-next-disk.md`: the cards that the section "Test" of that card names.
- `bank-depth` stops at the entries of features that your core does not have, see step 2 of `fix-register-banks-64.md`.

`sd-guard` works with two images of SD cards and compares them byte by byte. It takes more than ten minutes, so it is in the group `long`, and the suite of `fix-load-wait.md` has a few of its sessions. The emulator does not have the SD card controller of the hardware. That the controller starts a new card by itself is read from its source (`M2M/QNICE/vhdl/sd_spi.vhd`, state `SEND_CMD_5`). A real exchange of cards in both slots, on R3 and on R6, has not been tried.

## Origin

Known from reading the C64 core, which has the same defect, and shown in the emulator. The Amiga core has a guard for its floppy images that compares the slot (`HANDLE_CORE_IO` in its `m2m-rom.asm`). This one was written for the template. The wrong message for a drive without an image ("Write disk: Seek failed.") was found in issue #76.
