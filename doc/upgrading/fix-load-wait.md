# Loading a cartridge or ROM waits until the drives have saved their data

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

A virtual drive keeps what the machine has written in memory for about two seconds, and then the Shell writes it to the SD card. When the user loads a cartridge or ROM in this time, most cores reset the machine. The reset clears the drive, and the data is lost. A core that ignores a reset while a drive has unsaved data has the opposite problem: the new cartridge does not start.

Now the Shell looks before each load whether a drive has unsaved data. If so, a window asks the user to wait, and the load starts as soon as everything is saved. Space, Run/Stop and Enter leave the window without loading.

## Who needs it

Every core that has virtual drives and also loads cartridges or ROMs.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'WRN_WAIT_LOAD' M2M/rom/shell.asm
```

If it finds nothing, you do not have it. If it finds something, run this as well:

```
grep -n 'VD_WR' M2M/rom/vdrives.asm
```

If this one finds nothing, you have an older version that can still lose a block. Take the steps 2 and 5.

## Files

- `M2M/rom/shell.asm`: in `HANDLE_MOUNTING`, from the comment "The machine has been running while the user was browsing" to `_HM_SDMOUNTED3L`. It also has the wait for a disk image, see `fix-unsaved-data-while-browsing.md`
- `M2M/rom/shell.asm`: the question at `_HM_MOUNTED`, in front of an unmount
- `M2M/rom/vdrives.asm`: from `VD_ANY_DIRTY` to `_VDAD_DRV_C1`
- `M2M/rom/warnings.asm`: the text `WRN_WAIT_LOAD`
- `M2M/rom/crts-and-roms.asm`: a comment
- `M2M/rom/tests/load_wait_test.py`, and the last part of `M2M/vhdl/tests/vdrives_transfer_test.vhd`
- `M2M/rom/tests/mounting_test.asm` and `M2M/rom/tests/next_disk_test.asm`: their stand-in for `VD_DIRTY`, which `_HM_MOUNTED` calls

## How to take it over

**Without the guard of the SD card.** The block in `HANDLE_MOUNTING` also has the changes of `fix-unsaved-data-while-browsing.md` and `fix-sd-slot-guard.md`, and it does not assemble without them. If your core does not take these two in the same step, take the block and the routines in `vdrives.asm` from commit `62008311` of the template, the last one without them. There the block begins with the comment "A cartridge or ROM resets the machine". This prints the file:

```
git -C ../MiSTer2MEGA65 show 62008311:M2M/rom/shell.asm
```

1. Take over `feature-warning-windows.md` first: the window is `WARN$WAIT`, and `VD_ANY_DIRTY` comes with it. Without the windows, take only the branch for the firmware in RAM (`#else`): it waits without telling the user.
2. `VD_ANY_DIRTY` has to see a block that a drive has handed in and that `HANDLE_IO` has not taken yet: it looks at `VD_CACHE_DIRTY` and at `VD_WR` of each drive. An older version looks only at the first one, and then a block is lost that comes while `HANDLE_IO` writes the last bytes of a drive to the SD card. Take the branch back to `_HM_SDMOUNTED3Q`, too: drawing the window for the progress bar takes time, and a drive can write meanwhile.
3. **Reset the machine at the right moment.** After the wait nobody may call `HANDLE_IO` until the machine is reset, and this holds only until the file is loaded. So the reset belongs into the device, when it has parsed the file, or into `PREP_LOAD_IMAGE`, if `R9` is `CTX_LOAD_ROM`. Not into `OSM_SEL_POST`: this callback also runs when the user has left the file browser or the window without loading, and then the drive may still have unsaved data. If your core has remembered files (`feature-remember-files.md`), `PREP_LOAD_IMAGE` runs twice when one of them is loaded at the start, and the first time before the wait. So a reset in `PREP_LOAD_IMAGE` also comes twice then. It does no harm if the cartridges and ROMs come before the drives, as that card says. One case remains: a drive can hand in a block while the file is opened and loaded. Without `fix-reset-waiting-block.md` this block is lost in the reset. With it the drive is dirty from this moment on, and a gate that throws a soft reset away while `cache_dirty_o` is not zero throws this one away as well: the machine runs on with the new cartridge and without a reset. So your core has to remember this reset and to do it as soon as all bits of `cache_dirty_o` are `'0'`, see step 3 of that card.
4. If your core unloads a cartridge with Space (`UNLOAD_CRTROM`) and resets the machine, it needs the same care: call `VD_ANY_DIRTY` there right before the reset, and do not unload while it returns Carry = 1.
5. Space on the line of a drive switches the drive off, which takes away a waiting block as well. So `_HM_MOUNTED` asks `VD_DIRTY`, the same question for one drive. This card covers everything that switches a drive off: Space, a load that resets the machine, also the load of a remembered file at the start, and a setting that resets it after a warning window. It does not cover a disk that is replaced by another one, with Return on the line of a drive or with "Next disk". There the file browser and the load of the new image come after the question and take time, and the question cannot see a block that the drive hands in meanwhile. This gap is closed by `fix-unsaved-data-while-browsing.md`.
6. If loading a file does not reset your machine, do without the wait: write `_HM_SDMOUNTED3S` in place of `_HM_SDMOUNTED3D` in the line `RBRA _HM_SDMOUNTED3D, Z`, the one for a cartridge or ROM. The rest of the block stays, because a new disk image waits there as well (`fix-unsaved-data-while-browsing.md`). In the block of commit `62008311` nobody else waits: leave it out there, from its first comment to the label `_HM_SDMOUNTED3L`, which stays with its instruction. Then the entry `load-wait` has to go out of `M2M/rom/tests/suite.json`, too: this suite tests the wait and fails without it. The suite `sd-guard` of `fix-sd-slot-guard.md` has sessions that need the wait as well. If your core has it, take `waits` out of the list `PARTS` in `M2M/rom/tests/sd_guard_test.py`, and in the function `firmware_in_ram` the entry that begins with `"a load"`; leave a comma behind the entry that remains there. The suite `warnings` still tests step 5.
7. If the screen of your core is smaller than 45 x 33 characters, see step 4 of `feature-warning-windows.md`.

## Test

`python3 run_tests.py load-wait mounting warnings`

`load-wait` also plays sessions with another SD card, so it needs `fix-sd-slot-guard.md` and `fix-unsaved-data-while-browsing.md`, and so does `mounting`. For a core without them take the two suites as they are in commit `62008311`:

```
git -C ../MiSTer2MEGA65 archive 62008311 M2M/rom/tests/load_wait_test.py M2M/rom/tests/mounting_test.asm M2M/rom/tests/mounting_test.py | tar x
```

`mounting` tests all of `HANDLE_MOUNTING` and needs more cards, see the section "Test" of `feature-next-disk.md`.

## Origin

C64MEGA65, issue #275, commit `c42ded7d` by sy2002, 2026-12-20. The test is new and shorter than the one of the C64 core.
