# A reset during the copy of a disk image leaves no wrong byte

- Kind: fix
- Area: memory
- Size: S

## What goes wrong without it

The Shell copies a disk image into a buffer in the HyperRAM when the user mounts it. If the user presses the reset button in this moment, the HyperRAM is reset in the middle of a write, and this byte is lost. The Shell does not notice it. The image has one wrong byte, and because the Shell always saves the complete image, the next write-back takes the wrong byte to the SD card. The same can happen while the Shell copies a block that the machine has written.

Now the buffer remembers the last write that the HyperRAM has taken, and repeats it after a reset.

## Who needs it

Every core whose disk images lie in the HyperRAM behind `qnice2hyperram.vhd` and `avm_fifo.vhd`:

- with `hyperram_mount_buffer.vhd`, or with the older `mount_buf_wrapper.vhd` of the C64 core.
- with a buffer of its own, for example `AExp: CORE/vhdl/adf_mount_wrapper.vhd`, which the Amiga core has made from the older file of the C64 core. In that core the track engine writes into the same region, too, so step 4 matters there.

## Does your core have it?

Run this in the root of your core:

```
grep -rln "last_is_write" M2M CORE --include="*.vhd"
```

If it finds no buffer of yours, you do not have it.

## Files

- `M2M/vhdl/hyperram_mount_buffer.vhd`: the signals `fifo_*`, `last_*` and `repeat`, and the end of the file
- `M2M/vhdl/tests/hyperram_mount_buffer/`: `tb_mount_buffer_resets.vhd`, `tb_hyperram_mount_buffer.vhd`, `run.sh`

## How to take it over

1. Take `feature-hyperram-mount-buffer.md` and the cards that it names first. If you have it, copy the file: ports and generic are the same.
2. In a buffer of your own, put the block between the `avm_fifo` and the `hr_*` ports. `avm_fifo` has to wait while `repeat` is `'1'`. The registers must have start values and no reset.
3. It repeats one write, and this is enough only if the memory takes one command at a time, as the controller of the HyperRAM does. If you have an `avm_cache` in this path, the cache loses more than one.
4. Nobody else may write into the region of the buffer: a repeated write would undo a newer write of another user.

The bridge of the framework (device `M2M$HYPERRAM`, for ROMs of the type `C_CRTROMTYPE_HYPERRAM`) does not have it. After a reset during the load of such a ROM, load the ROM again.

## Test

`python3 run_tests.py hyperram-mount-buffer`. A small image is copied again and again, with the real controller of the HyperRAM, and the reset comes one clock cycle later each time.

## Origin

Found by reading: the header of `qnice2hyperram.vhd` said that nobody repeats a write. The C64 core has the same gap. Written for the template.
