# A drive can keep its disk image during a reset

- Kind: feature
- Area: drives
- Size: M

## What you get

A reset of the core unmounts all virtual drives. With this change your core decides it for each drive: `unmount_on_reset_i` of `vdrives.vhd` has one bit per drive. A drive whose bit is `'0'` keeps its image and the unsaved data that the Shell has already taken from it, and the Shell goes on saving this data. A block that the drive has handed in and that the Shell has not taken yet is lost, because the drive takes it back in the reset. The user sees it as a menu line "Unmount on reset" that he can switch off, for example to boot a machine from the same disk again and again.

A hard reset always unmounts (`reset_hard_core_i`). Without the two ports nothing changes: every reset unmounts every drive.

## Who needs it

Cores with virtual drives whose users reset the machine without wanting to mount the disk again.

## Does your core have it?

Run this in the root of your core:

```
grep -n "unmount_on_reset_i" M2M/vhdl/vdrives.vhd
```

If it finds nothing, you do not have it. A core that has this port from the C64 core should compare `write_qnice_registers`, see below.

## Files

- `M2M/vhdl/vdrives.vhd`
- `M2M/rom/shell.asm` (`HANDLE_DRV_WR`) and `M2M/rom/sysdef.asm` (`VD_ACK_WR`)
- `CORE/vhdl/mega65.vhd`: the two ports of `i_vdrives`, and `C_MENU_UNMOUNT`
- `CORE/vhdl/config.vhd`: the lines "Unmount X on reset" to "Unmount Z on reset" of the demo core, with the group `OPTM_G_Unmount`
- `M2M/vhdl/tests/vdrives_keep_test.vhd` and `run_vdrives_test.sh`
- `M2M/rom/tests/keep_mounted_test.py`, and the commands `reset` and `keep` in `shell_emu.c`

## How to take it over

1. Take `fix-vdrives-delay.md` and `fix-vdrives-reset-unmount-strobe.md` first. They change the same two processes.
2. Take the ports and the signals `reset_drive`, `reset_drive_qnice` and `reset_all_qnice`: the reset is split into one bit per drive, and each bit goes into the clock domain of QNICE on its own.
3. In `handle_drive_mounted` the loop over the drives now stands behind the block for the unmount strobe, and `reset_drive(i)` decides for each drive.
4. In `write_qnice_registers` the shared registers are only cleared when the reset unmounts all drives, and everything that belongs to one drive is cleared at the end of the process. Take the start values of the registers with it: with your switch off, no reset ever clears them.
5. Take `VD_ACK_WR` in the firmware and the line for register `0x000A` in `vdrives.vhd` together. When a reset hits a block that the Shell is copying, the drive starts anew and asks for another block. The acknowledge for the old block would look like the answer to this request, and the drive would work with the wrong data.
6. Connect the two ports. `reset_hard_core_i` gets the reset of the framework (`main_reset_m2m_i`), which is high after a long press of the reset button. Connect `unmount_on_reset_i` to a menu line, inverted if the line says "Keep the disk":

```vhdl
unmount_on_reset_i(0) => main_osm_control_i(C_MENU_UNMOUNT_X),
```

   The demo core has a line for each of its three drives. The lines follow each other in the menu, so one range of bits is enough: `unmount_on_reset_i => main_osm_control_i(C_MENU_UNMOUNT)`. They are on by default.

7. **The same reset has to reset the drive.** A block that is on its way to the drive when the reset comes is cut off, and only a drive that was reset asks for it again.
   If the drive waits with a block to be written when the reset comes, it must take back `sd_wr_i` no later than it changes `sd_lba_i`. `HANDLE_DRV_WR` reads the address and then asks for `VD_WR` again: take these lines, too. Without them, the block of a drive that clears its address in the reset goes to the beginning of the disk image.
8. **The memory with the disk image must survive the reset.** Block RAM and the HyperRAM keep their content. If your image is in the HyperRAM, take `fix-reset-during-image-copy.md` as well.
9. A short press of the reset button does nothing while a drive has unsaved data (`fix-reset-hold-unsaved.md`). Your own resets do not know this rule. With the switch off they cost this drive only a block that still waits for the Shell, which can take seconds while the Shell copies a file. To lose nothing, do such a reset when all bits of `cache_dirty_o` are `'0'`; `fix-reset-waiting-block.md` makes these bits count a waiting block, too.
10. The settings file gets one byte longer for each new menu line.

### If you have the ports from the C64 core

The C64 core clears the registers for the transfer of a block (`sd_buff_addr_o`, `sd_buff_wr_o`) in every reset, also when a drive keeps its image. When the reset comes while the Shell copies a block from the drive, the rest of the block is read from address 0 of the drive's buffer, and the damaged block arrives on the SD card. It also ignores a mount during the reset, although the Shell has already overwritten the old image. Take both processes from here.

## Test

`python3 run_tests.py vdrives keep-mounted drive-block`. The bench of `vdrives.vhd` lets a reset come at 1,500 random moments of a write and a write-back, soft and hard, from one clock cycle to 2,000, and with all combinations for two drives. In some of the runs, a second reset hits the block that a drive reads after the first one. (1,500 moments with GHDL in the suite `vdrives-ghdl`, 400 with nvc in `vdrives`.)

All three suites need more than this card:

- `vdrives` also tests `fix-vdrives-blkcnt-7bit.md`, `feature-vdrives-mount-toggle.md` and `fix-reset-waiting-block.md`, so it needs these cards, too. The bench of the last one also needs the reset manager of `fix-reset-hold-unsaved.md`. In a core without it, delete the line `"run_reset_${tool}"` in `M2M/vhdl/tests/run_vdrives_test.sh`. The suite `vdrives` uses nvc, and nvc cannot read the port maps that `vdrives.vhd` has in M2M V2.0.0 and V2.0.1 (`formal name must be locally static`). If your file still has them, run `vdrives-ghdl` in its place, or take over the port maps as step 5 of `tool-fullsystem-sim.md` says.
- `drive-block` also tests `fix-drive-read-wren.md`, a change of one instruction. Without that card its first line says FAIL, although this change is right: take it as well.
- `keep-mounted` builds the complete firmware and runs it in the QNICE emulator. So it needs `feature-string-rom.md`, `feature-settings-flags.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. Without them it stops with a message like `config.vhd: the constant OPTM_FLAGS is there 0 times`.

## Origin

C64MEGA65, issue #93, commits `ba886b45` and `c18c6d79` by sy2002. New here: a reset in the middle of a block or of a mount.
