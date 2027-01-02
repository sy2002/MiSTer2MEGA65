# Space unloads a cartridge or ROM

- Kind: feature
- Area: menu
- Size: M

## What you get

Space on the menu line of a loaded cartridge or ROM can unload it, and the line shows `<Load>` again. The Shell asks the core in the callback `UNLOAD_CRTROM`, because only the core knows what else is necessary. The C64 core, for example, holds the C64 in reset while the cartridge disappears. Without an own `UNLOAD_CRTROM`, Space opens the file browser like Return.

There is a repair in it as well: a file that the core refuses does not touch the cartridge that is loaded. For this the order of a load had to change, see "The new order of a load" below. Without the repair the Shell sets the device to "loading" too early, and the menu shows `<Load>` although the old cartridge is still running.

## Who needs it

Cores with a line in the menu that loads a cartridge or a ROM (`OPTM_G_LOAD_ROM`).

## Does your core have it?

Run this in the root of your core:

```
grep -rn '^UNLOAD_CRTROM' CORE/m2m-rom
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/shell.asm`: the beginning of `HANDLE_MOUNTING`, and in `LOAD_IMAGE` the part in front of `_LI_PROGRESS`
- `M2M/rom/crts-and-roms.asm`: `CRTROM_M_UNLD` and `CRTROM_G_ID`
- `M2M/rom/strings.asm`: `LOG_STR_ROMUNL`, `LOG_STR_ROMUNLT`, `ERR_FATAL_INSTC` and `ERR_FATAL_INSTD`
- `CORE/m2m-rom/m2m-rom.asm`: the callback

## How to take it over

1. Take the pieces of the firmware, and write the empty callback into your `CORE/m2m-rom/m2m-rom.asm`: the label `UNLOAD_CRTROM` with the two instructions `AND 0xFFFB, SR` (Carry=0: Space opens the file browser) and `RET`. Do not copy the callback of the template: it belongs to the demo core and unloads at once, because nothing in the demo depends on its ROM. In a real core a cartridge would disappear while the machine runs. Read the next section before you build: **the order of a load has changed**, and a core that writes back through the file handle of a ROM line can lose data. Some lines in these pieces belong to other cards. Leave them out as long as your core does not have the card, otherwise the firmware does not assemble:
   - behind `_HM_UNLOADED` the line `RSUB _HM_FORGET, 1`: `feature-remember-files.md`
   - behind it the three lines that ask for `OPTM_DIRECT`: `feature-keyboard-shortcuts.md`
   - behind `_LI_ACCEPTED` the two lines with `LOAD_IMAGE_TYPE`: `fix-image-type.md`
   - behind `_LI_ANSWER` the lines from `RBRA _LI_ACCEPTED, Z` to the jump in front of the label `_LI_ACCEPTED`: `fix-picked-file-read-error.md`. Write `RBRA _LI_FREAD_RET, !Z` in their place
   - at the beginning of `HANDLE_MOUNTING` the lines from `RSUB SDG$TELL, 1` to the jump in front of the label `_HM_TOLD`, and in `LOAD_IMAGE` every call of `SDG$BEGIN`, and every call of `SDG$WAS_RESET` and `SDG$CHECK` with the jump behind it: `fix-sd-slot-guard.md`. A label in front of such a line moves to the next instruction
   - in `CRTROM_M_UNLD` the call of `CRTROM_HAS_CSR` with the line in front of it and the jump behind it: `feature-rom-without-csr.md`. In front of `_LI_PROGRESS` write the four instructions `MOVE R0, R8`, `MOVE CRTROM_CSR_STATUS, R9`, `MOVE CRTROM_CSR_ST_LDNG, R10` and `RSUB CRTROM_CSR_W, 1` in the place of the two lines that call `_LI_CSR_STATUS`
2. Teach your device that the status "idle" (`CRTROM_CSR_ST_IDLE`) means "nothing is loaded". In the C64 core, `sw_cartridge_csr.vhd` and `crt_parser.vhd` do this. The other states, "loading" and "error", leave the cartridge as it is in the C64 core. The floppy device of the Amiga core drops its disk when it sees "loading".
3. Write `UNLOAD_CRTROM`: call `CRTROM_M_UNLD` and return with Carry set. The C64 core has an example with a reset around it. If the unload resets the machine, look at the drives first, as the example does: a drive loses its unsaved data in a reset. Call `VD_ANY_DIRTY` for this, see step 4 of `fix-load-wait.md`.
4. If your `OSM_SEL_PRE` or `OSM_SEL_POST` does something when a cartridge is loaded, check whether the key in `R10` is Space.
5. Take `fix-mount-reject.md` with it. A file that the core refuses no longer changes the cartridge that is loaded, but without that fix the menu line shows the name of the refused file.

### The new order of a load

Until now `LOAD_IMAGE` set the status of the device to "loading" (`CRTROM_CSR_ST_LDNG`), opened the file, and then called `PREP_LOAD_IMAGE`. Now it opens the file, calls `PREP_LOAD_IMAGE`, and sets "loading" only when the core has accepted the file. For the core this means:

- While `PREP_LOAD_IMAGE` runs, the old file is still loaded and its status is still `CRTROM_CSR_ST_OK`. After a refused file it stays like this.
- But the file handle of the line (`HNDL_RM_FILES`) already belongs to the new file, also after the core has refused it.

A cartridge that is only read does not care. **A core that writes changes back into the file does.** The Amiga core loads its floppy images with such lines. Its `PREP_LOAD_IMAGE` switches the write-back off, and the next mount, which it recognizes by the answer "good" of the device, takes a new copy of the file handle and switches the write-back on. With the new order the old disk is still there after a refused file, the core takes this for a new mount, copies the handle of the refused file, and writes the changes of the old disk into the wrong file.

If your core works like this, let `PREP_LOAD_IMAGE` set the status itself when its context (`R9`) is `CTX_LOAD_ROM`, before it does anything else. Then the order is the old one: the device drops the old disk first, and after a refused file the drive is empty.

```
                MOVE    <device id>, R8         ; save R8 to R10 before this
                MOVE    CRTROM_CSR_STATUS, R9
                MOVE    CRTROM_CSR_ST_LDNG, R10
                RSUB    CRTROM_CSR_W, 1
```

The other way is to keep the old disk: work with a copy of the file handle that you make when a file has been loaded, and when you refuse a file, undo what `PREP_LOAD_IMAGE` has switched off, without a new copy of the handle.

The template cannot keep the old order for everybody: "loading" is the very signal on which such a device drops its disk, so a refused file would always cost the user what was loaded before.

## Test

`python3 run_tests.py crt-unload mounting load-image`

`crt-unload` also unloads a ROM without registers, so it needs `feature-rom-without-csr.md`. The other two test the complete way of a mount and of a load. In a core without the other cards they do not assemble, or they say FAIL although your change is right:

- `mounting`: `fix-rom-string-sharing.md`, `fix-mount-reject.md`, `feature-keyboard-shortcuts.md`, `feature-next-disk.md`, `fix-load-wait.md`, `fix-unsaved-data-while-browsing.md` and `fix-sd-slot-guard.md`. The section "Test" of `feature-next-disk.md` says how to run it without the last two.
- `load-image`: `fix-image-type.md`, `fix-mount-reject.md` and `feature-rom-without-csr.md`.

For a core without `feature-rom-without-csr.md` take `crt-unload` and `load-image` as they are in commit `62008311` of the template:

```
git -C ../MiSTer2MEGA65 archive 62008311 M2M/rom/tests/crt_unload_test.asm M2M/rom/tests/crt_unload_test.py M2M/rom/tests/load_image_test.asm M2M/rom/tests/load_image_test.py | tar x
```

## Origin

C64MEGA65, issue #153, commit `27944b43` by sy2002. The tests are new.
