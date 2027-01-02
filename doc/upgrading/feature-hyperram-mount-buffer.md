# A ready buffer for disk images in the HyperRAM

- Kind: feature
- Area: memory
- Size: S

## What you get

The Shell copies a disk image into a buffer when the user mounts it, and serves the drive from there. `hyperram_mount_buffer.vhd` is such a buffer in the HyperRAM: one instance per drive, a base address, a QNICE device on one side and an Avalon master on the other. The Shell needs no change, it sees one byte per address as with a buffer in block RAM.

## Who needs it

Cores with virtual drives whose images are too large for the block RAM. A D81 of the C64 (819,200 bytes) would need 200 of the 365 block RAMs.

## Does your core have it?

```
grep -rln "entity hyperram_mount_buffer\|entity mount_buf_wrapper" CORE M2M --include="*.vhd"
```

No output: your core has none of these two. `mount_buf_wrapper.vhd` is the older one of the C64 core, see below. The Amiga core AExp has one of its own with another name, `CORE/vhdl/adf_mount_wrapper.vhd`, which the command does not find.

## Files

- `M2M/vhdl/hyperram_mount_buffer.vhd`
- `M2M/vhdl/tests/hyperram_mount_buffer/` (the test)
- `avm_test_pkg.vhd` and `avm_test_memory.vhd` in `M2M/vhdl/tests/memory/`, `xpm_vcomponents.vhd` in `M2M/vhdl/tests/stubs/`, `hyperram_device.vhd` in `M2M/vhdl/tests/hyperram/`, and of your core `hyperram_errata.vhd` and `hyperram_ctrl.vhd` in `M2M/vhdl/controllers/hyperram/` (the test needs them)

## How to take it over

1. Take `fix-qnice2hyperram-watchdog.md` and `fix-qnice2hyperram-exactly-once.md` first. This buffer reads the HyperRAM all the time, so it meets a reset more often than anything else.
2. Copy the file and add it to all four `CORE/CORE-R*.xpr` with the file type VHDL 2008. It is in none of the projects of the template: the demo core has no disk images and does not use it. If you check your VHDL with `M2M/tools/check_vhdl.py`, add it to `CORE/vhdl/tests/static/files.txt` as well, together with the files that it uses and in this order: `M2M/vhdl/memory/axi_fifo.vhd`, `M2M/vhdl/memory/avm_fifo.vhd`, `M2M/vhdl/qnice2hyperram.vhd`, `M2M/vhdl/hyperram_mount_buffer.vhd`. Otherwise the check does not find the entity.
3. The header of the file shows the four places in your core: the region and the device number in `globals.vhd`, the instance and the device in `mega65.vhd`, and the way to the `hr_core_*` ports.
4. Choose the region for the largest image that the drive takes. The buffer does not check the size, so your `PREP_LOAD_IMAGE` in `m2m-rom.asm` has to refuse larger files.

If your core has `mount_buf_wrapper.vhd`: the ports and the generic have the same names, so only the name of the entity changes. New inside are the reset of the HyperRAM for `qnice2hyperram` and the repeat of the last write after a reset (`fix-reset-during-image-copy.md`). You can also add these few lines to your file.

## Test

`cd M2M/vhdl/tests/hyperram_mount_buffer && ./run.sh` (GHDL, about 40 seconds).

## Origin

C64MEGA65, commit `d232525` (`CORE/vhdl/mount_buf_wrapper.vhd`), where it holds the images of the drives 8 and 9 on the hardware. AExp and MegaPET built the same for themselves.
