# After a reset the drives know that their disk is gone

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

A reset unmounts all virtual drives: `drive_mounted_o` goes to 0 and the menu shows no image. But nobody tells the drive itself. MiSTer's drives remember their disk from the last strobe of `img_mounted_o`, and many cores do not hold the drive in reset while it is unmounted. Such a drive goes on reading the old image, a "ghost disk".

`vdrives.vhd` now sends an unmount to each drive that had an image: a few clock cycles after the reset, `img_mounted_o` is high for 8 cycles of the core clock while `img_size_o` is 0.

## Who needs it

Every core whose drive runs while no disk is mounted. If your core uses `drive_mounted_o` to hold the drive in reset, nothing changes for you.

If your core uses `img_mounted_toggle_o`, look at step 3 below: a reset no longer sets it to 0.

## Does your core have it?

```
grep -c rst_unmount_pulse M2M/vhdl/vdrives.vhd
```

`0`: your core does not have it.

## Files

- `M2M/vhdl/vdrives.vhd`
- `M2M/vhdl/tests/run_vdrives_test.sh`, `vdrives_test.vhd`, `vdrives_transfer_test.vhd`, `globals_stub.vhd` and `xpm_cdc_array_single_stub.vhd` (the test)

## How to take it over

1. If your core has no changes of its own in `vdrives.vhd`, copy the whole file. `git hash-object M2M/vhdl/vdrives.vhd` prints `7e06bedcc5f8a47f665658844a918b01071b8949` for the unchanged file of M2M V2.0.0 and V2.0.1. The new file has one more port, the output `img_mounted_toggle_o`. It is the last one and has a default, so your port map stays as it is. The file also brings the fix of `fix-vdrives-blkcnt-7bit.md`.
2. If your core has its own changes there, take these parts over by hand:
   - the four signals `rst_unmounted`, `rst_unmount_cnt`, `rst_unmount_pulse` and `rst_unmount_pulse_d`
   - the signals `img_mounted_d` and `img_mounted_toggle_reg`, which the process below needs and which files older than V2.1.0 do not have
   - the start value of the signal `img_mounted`, which only a simulation needs
   - the assignments of the outputs `img_mounted_o` and `img_size_o`
   - the whole process `handle_drive_mounted`, in place of the old one with the same name
   - only if your drive wants the toggle: the port `img_mounted_toggle_o` and its assignment. Without them nobody reads `img_mounted_toggle_reg`, which does no harm. The test below needs them.
3. `img_mounted_toggle_o` flips once for each mount and each unmount. The unmount after a reset is one of them. The reset itself does not touch it any more: it is 0 at power-on and never jumps back to 0, because a jump would look like a new disk. A core that compares the bit with an old value needs no change. If your core resets its copy of the bit to 0, let it copy the current value instead.
4. If your core has its own "unmount on reset" per drive, as C64MEGA65 has, then do not take this file. You have the strobe already.

## Test

`M2M/vhdl/tests/run_vdrives_test.sh` (GHDL and nvc, whichever is installed, a few seconds). It has three model drives that no reset stops: one follows the edge of `img_mounted_o`, one its level and one the toggle. It lets a second reset or a new image come at every moment around the strobe.

The script fits the complete file of the template. If you took the parts by hand, it also needs the port `img_mounted_toggle_o` with its assignment (`feature-vdrives-mount-toggle.md`), the fix of `fix-vdrives-blkcnt-7bit.md`, and `fix-reset-waiting-block.md` with its bench `vdrives_reset_test.vhd`. This bench also needs the reset manager of `fix-reset-hold-unsaved.md`. In a core without it, delete the line `"run_reset_${tool}"` in the script. nvc cannot read the port maps that `vdrives.vhd` has in M2M V2.0.0 and V2.0.1 (`formal name must be locally static`). If your file still has them, start the script with the argument `ghdl`, or take over the port maps as step 5 of `tool-fullsystem-sim.md` says.

## Origin

C64MEGA65, commit `c18c6d7`, issue #93 there. Users of MegaPET described the same effect.
