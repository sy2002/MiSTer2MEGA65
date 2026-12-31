# A mount signal that changes once for each new disk

- Kind: feature
- Area: drives
- Size: S

## What you get

`vdrives.vhd` tells the drives of a core about a new disk with a pulse on `img_mounted_o`. In MiSTer this pulse is one clock cycle long. Here the firmware makes it, so it is many cycles long. Most drives do not care, but some cores flip a bit while the pulse is there. These are lines from the Apple II core of MiSTer (July 2025):

```
	if (img_mounted[0]) begin
		disk_mount[0] <= img_size != 0;
		DISK_CHANGE[0] <= ~DISK_CHANGE[0];
```

With a long pulse, `DISK_CHANGE` flips in every cycle. After an even number of cycles it has its old value, and the drive does not notice the new disk.

The output `img_mounted_toggle_o` of `vdrives.vhd` does the same job for a pulse of any length. It has one bit for each drive, and the bit changes exactly once for each mount and each unmount. It also changes when one image replaces another one.

## Who needs it

A core whose drive finds out about a new disk by a bit that changes. A drive that looks for the rising edge of `img_mounted_o`, or that `drive_mounted_o` holds in reset, does not need it.

## Does your core have it?

Run this in the root of your core:

```
grep -c img_mounted_toggle_o M2M/vhdl/vdrives.vhd
```

A 0 means that you do not have it.

## Files

- `M2M/vhdl/vdrives.vhd`
- the test: `M2M/vhdl/tests/run_vdrives_test.sh`, and in the same folder `vdrives_test.vhd`, `vdrives_transfer_test.vhd`, `globals_stub.vhd` and `xpm_cdc_array_single_stub.vhd`

## How to take it over

1. The file also has the changes of the cards `fix-vdrives-blkcnt-7bit.md` and `fix-vdrives-reset-unmount-strobe.md`. If your core takes these two as well and has no changes of its own in `vdrives.vhd`, copy the whole file. `git hash-object M2M/vhdl/vdrives.vhd` prints `7e06bedcc5f8a47f665658844a918b01071b8949` for the unchanged file of M2M V2.0.0 and V2.0.1. The new port is the last one and has a default, so all your port maps stay as they are.
2. Otherwise take the change by hand, and with it the one of the card `fix-vdrives-reset-unmount-strobe.md`, because both are in the process `handle_drive_mounted`. For the bit you need the port `img_mounted_toggle_o` and its assignment, and the signals `img_mounted_d` and `img_mounted_toggle_reg`, the second one with its start value. The signals that begin with `cdc_` only group the same bits in another way. The synthesis does not need them, but the simulator nvc refuses the file without them, so take them over if you want to run the simulation of `tool-fullsystem-sim.md`. The process keeps the old value of the pulse in `img_mounted_d` and acts only on the rising edge. If your core already sends an unmount of its own after a reset, as C64MEGA65 does, keep it, and let the bit change there as well. The test also checks the change of `fix-vdrives-blkcnt-7bit.md`: without it the test says FAIL although your change is right.
3. Add `img_mounted_toggle_o` to the port map of `vdrives` in your core. Without this line it stays unconnected, and nothing reports it. Connect the bit of the drive to the input that got the flipping bit before, and remove the code that made this bit.

The bit is 0 at power-on, and a reset does not set it back to 0, because the drive would take that for a new disk. A reset unmounts all drives. For a drive that had a disk this counts as one unmount, so its bit changes once. The other card explains this unmount.

## Test

`M2M/vhdl/tests/run_vdrives_test.sh` simulates mounts, replacements, unmounts and resets, and the transfer of blocks. It runs with every simulator that it finds, GHDL and nvc, and takes a few seconds. `run_vdrives_test.sh ghdl` takes only GHDL, for a core without the signals that begin with `cdc_` (step 2). With the runner of `tool-test-runner.md` it is the suite `vdrives` for nvc and `vdrives-ghdl` for GHDL. There is no record of a test on hardware.

The script tests the card `fix-reset-waiting-block.md` as well: with a part of `vdrives_transfer_test.vhd`, and with a third bench, `vdrives_reset_test.vhd`. If you copy the whole `vdrives.vhd`, its change is in the file. Otherwise take that card, too, or the script says FAIL although your change is right. The third bench also needs the reset manager of `fix-reset-hold-unsaved.md`. In a core without it, delete the line `"run_reset_${tool}"` in the script.

## Origin

Proposed by Muse (Shoestring) for the Apple II core. MiSTer2MEGA65, commit `6ee457e` (2026-08-15) by sy2002.
