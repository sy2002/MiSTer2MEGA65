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

If it finds nothing, you do not have it.

## Files

- `M2M/rom/shell.asm`: in `HANDLE_MOUNTING`, from the comment "A cartridge or ROM resets the machine" to `_HM_SDMOUNTED3L`
- `M2M/rom/warnings.asm`: the text `WRN_WAIT_LOAD`
- `M2M/rom/crts-and-roms.asm`: a comment
- `M2M/rom/tests/load_wait_test.py`

## How to take it over

1. Take over `feature-warning-windows.md` first: the window is `WARN$WAIT`, and `VD_ANY_DIRTY` comes with it. Without the windows, take only the branch for the firmware in RAM (`#else`): it waits without telling the user.
2. The first `HANDLE_IO` in front of `VD_ANY_DIRTY` is important: a drive may have handed in a block that the Shell has not seen yet.
3. **Reset the machine at the right moment.** After the wait nobody may call `HANDLE_IO` until the machine is reset, and this holds only until the file is loaded. So the reset belongs into the device, when it has parsed the file, or into `PREP_LOAD_IMAGE`, if `R9` is `CTX_LOAD_ROM`. Not into `OSM_SEL_POST`: this callback also runs when the user has left the file browser or the window without loading, and then the drive may still have unsaved data. If your core has remembered files (`feature-remember-files.md`), `PREP_LOAD_IMAGE` runs twice when one of them is loaded at the start, and the first time before the wait. So a reset in `PREP_LOAD_IMAGE` also comes twice then. It does no harm if the cartridges and ROMs come before the drives, as that card says.
4. If your core unloads a cartridge with Space (`UNLOAD_CRTROM`) and resets the machine, it needs the same care: look at `VD_ANY_DIRTY` there, and do not unload while it returns Carry = 1.
5. If loading a file does not reset your machine, leave the block out. Loading waits for nothing then.
6. If the screen of your core is smaller than 45 x 33 characters, see step 4 of `feature-warning-windows.md`.

## Test

`python3 run_tests.py load-wait mounting`

## Origin

C64MEGA65, issue #275, commit `c42ded7d` by sy2002, 2026-12-20. The test is new and shorter than the one of the C64 core.
