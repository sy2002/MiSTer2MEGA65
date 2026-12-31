# The core remembers its disk images, cartridges and ROMs

- Kind: feature
- Area: drives
- Size: XL

## What you get

As on a real machine, a disk stays in the drive and a cartridge stays in the slot until somebody takes it out. The user switches this on in the menu, for each drive and for each cartridge or ROM. When the core starts again, the Shell mounts and loads the same files.

- The settings file keeps the complete path, for example `/m2m/games/disk1.d64`, with up to 255 characters.
- A new image replaces the old one, also when it comes with "Next disk". Space on the menu line forgets the file.
- If a file cannot be opened any more, a window shows its path and offers four answers: try again, select another file, not now, forget it.
- Run/Stop, held down while the core starts, skips everything. So a file that crashes the machine cannot lock the user out.

In the demo core, "Remember Drive X" is such a switch.

## Who needs it

Every core with virtual drives, cartridges or ROMs that the user loads.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/rom/remember.asm
```

If the file is not there, you do not have it.

## Files

- `M2M/rom/remember.asm`, `M2M/rom/remember_vars.asm`: the machinery
- `M2M/rom/shell.asm`: `RMB$INIT` and `RMB$RESTORE` in `START_SHELL`, the hooks in `HANDLE_MOUNTING`, two `#include` lines
- `M2M/rom/options.asm`: the records in the settings file
- `M2M/rom/selectfile.asm`, `M2M/rom/vdrives.asm`: they tell `remember.asm` in which folder they are
- `M2M/rom/warnings.asm`: no warning during the restore
- `M2M/rom/shell_vars.asm`: includes `remember_vars.asm`
- `CORE/m2m-rom/remembered_files.asm`: the callbacks `RMB_SLOT` and `RMB_SLOT_TEXT`, and `RMB_POST` for `OSM_SEL_POST`. With `RMB_FILES` at 0 only an empty `RMB_POST` is left of it (`#ifdef REMEMBER_FILES`)
- `CORE/m2m-rom/make_rom.sh`, `M2M/tools/make_config.sh`, `.gitignore` (`shell_switches.asm`)
- `CORE/vhdl/config.vhd`: `RMB_FILES`, `RMB_PATH_SIZE` and the menu line of the switch, `CORE/vhdl/mega65.vhd`: its number
- `M2M/rom/tests/remember_test.py`, the entry `_RMB_SESSION` in `bankdepth_test.py`, the scenario `remembered` of the full-system simulation (`tool-fullsystem-sim.md`)

## How to take it over

1. Take over these cards first: `feature-next-disk.md`, `feature-unload-crtrom.md`, `fix-mount-reject.md`, `fix-save-after-remount.md`, `feature-warning-windows.md` and everything that they need. `remember.asm` also calls the guard of the SD card (`fix-sd-slot-guard.md`) and `CRTROM_HAS_CSR` (`feature-rom-without-csr.md`). Take these two cards first as well, or take `remember.asm` as it is in commit `62008311` of the template, the last one without them: `git -C ../MiSTer2MEGA65 show 62008311:M2M/rom/remember.asm`.
2. Take all hooks. They are the calls of `RMB$...` in the five files of the Shell and `_HM_FORGET` in `shell.asm`. A missing one fails silently: without `RMB$CD_PATH`, for example, the path in the settings file is wrong. Two more lines of `options.asm` belong to them, although a search for `RMB$` does not find them:
   - `ADD RMB_CFG_BYTES, R2` in the size check behind `_HLP_CA_5`. Without it the Shell takes the longer settings file for a wrong one. It uses the default settings and saves nothing.
   - `RSUB SC$SAVE_LATER, C` behind `RMB$DIRTY` at `_ROSMS_NOWR`. Without it the core forgets a new file if another drive is still saving when the menu closes.

   The call of `RMB$NOTE`, with the three lines that set its registers, belongs behind the first line of `_HM_SDMOUNTED6A`, in front of the call of `_HM_NAME`. If your core has `fix-unsaved-data-while-browsing.md`, a `CMP 1, R5` decides about this call: then the lines belong in front of the `CMP`. Behind the jump that follows there, it would never run. It does not belong into `_HM_NAME`, because a file that the parser of a cartridge or ROM device refuses is not remembered.
3. **The place of `RMB$RESTORE` matters.** It has to come behind `START_CONNECT`, when the core has left its reset: `vdrives.vhd` ignores a mount while the core is in reset. This holds for both values of `RESET_KEEP` in `config.vhd`:
   - `true`: the machine has just started when the first file is mounted. If your core makes its reset longer than the Shell does, for example with a counter of its own, the mount is lost, and the window says that the file could not be used. Then wait for the end of your reset in `START_SHELL`, right in front of `RSUB RMB$RESTORE, 1`, or do not feed the longer reset into `vdrives.vhd`. A drive that keeps its image during a reset (`unmount_on_reset_i`, see `feature-vdrives-keep-mounted.md`) also accepts the mount during the reset. Do not wait in `RMB_SLOT`: the Shell calls it for the first time when it reads the settings, and at that time the Shell itself still holds the reset. The core would wait for ever.
   - `false`: the machine has been running since `RP_SYSTEM_START`, also behind the welcome screen. It sees the disk appear later.
   In both cases a machine that looks for a disk only once when it starts can be faster than the Shell. If it matters, reset the machine again, right behind `RSUB RMB$RESTORE, 1`, for example with `M2M$RESET_CORE` (`feature-reset-core-routine.md`). The drives must not lose their disks in this reset: let them keep their images (`unmount_on_reset_i`), or do not feed this reset into `vdrives.vhd`.
4. In `config.vhd`, set `RMB_FILES` to the number of drives, cartridges and ROMs that can be remembered. Give each one a single-select menu line as its switch. With 0 the firmware contains none of this, and you need neither the callbacks nor the menu line. If you have copied `remembered_files.asm` in this case, it can stay, with its `#include` and the call of `RMB_POST` in `m2m-rom.asm`. An older copy without the line `#ifdef REMEMBER_FILES` cannot: it names the menu line `OSM_REMEMBER_X` of the demo core, and without this line the firmware does not assemble.
5. Write `RMB_SLOT` and `RMB_SLOT_TEXT` in `remembered_files.asm`, and call `RMB$SWITCH` in `OSM_SEL_POST` when the user uses a switch. The menu line that mounts the drive or loads the cartridge or ROM has to be in the main menu: the restore does not open a submenu. If the line is in one, the path is saved, but at every start a window says that the file could not be used.
6. **The order at the start** is `R12` of `RMB_SLOT`. If loading a cartridge or ROM resets the machine, the reset unmounts the drives. So give the cartridge a smaller number than the drives.
7. The settings file grows by `RMB_FILES` x 256 bytes. Make a new one with `M2M/tools/make_config.sh`, and give it a new name with each version of your core.
8. The feature needs about 1,650 words of ROM, and 264 words of RAM plus 257 for each file. Take them from `HEAP_SIZE` in `m2m-rom.asm` (the second one, behind `#else`), and correct the calculation in the comment behind it: its first number and its result get smaller by the same amount. The suite `menu-rules` of `tool-menu-checker.md` fails if the comment is old. The file browser then shows a few files less of a very large folder. The hardware does not say when the RAM is too small. The stack then runs into the list of the files, and the Shell stops or crashes in a large folder. So take the check at the end of `make_rom.sh`, too: it stops with the number of words that are missing and prints the new line for `HEAP_SIZE`.
9. Opening a file at the start needs up to 933 words of the general stack. See `fix-shell-stack-sizes.md`.

## Test

`python3 run_tests.py remember remember-full settings-file next-disk mounting make-rom bank-depth strrom`, and `sim-remembered` if you have the full-system simulation

Some of these suites need more than the cards of step 1. Without the other cards they stop, or they say FAIL although your change is right:

- `remember`, `remember-full` and the suite of `feature-next-disk.md`: `fix-image-type.md`, because they look at the type of each image. `remember-full` also mounts files with very long paths and needs `fix-shell-stack-sizes.md`.
- `remember` and `remember-full`: `feature-core-io-hook.md` and `fix-menu-change-in-session.md`. In one session the machine switches a menu line on in the callback `HANDLE_CORE_IO` while a window is open, and the line has to stay on.
- `remember` and `remember-full`: `fix-sd-slot-guard.md` and `fix-picked-file-read-error.md`. For a core without them take `M2M/rom/tests/remember_test.py` from commit `62008311`.
- `mounting` and the suite of `feature-next-disk.md`: the cards that the section "Test" of that card names. It also says how to run the two without the guard of the SD card.
- `make-rom`: `feature-filter-rom-device.md`.

## Origin

C64MEGA65, issue #32, commits `1def1637` to `8bb50960` by sy2002, 2026-12-20, and issue #67 of the template. New in the template: `RMB_FILES` can be 0, and a shorter test that runs the complete firmware.
