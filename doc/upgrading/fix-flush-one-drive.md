# Two virtual drives that save at the same time do not slow each other down

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

The Shell saves a changed disk image in small steps of about 100 bytes, so that it can answer the core in between. If two drives have something to save, it takes turns after each step. But all drives share one buffer of 512 bytes for a sector of the SD card. Each change of the drive costs a write and a read of a complete sector. This is about five times the traffic of one drive, it takes much longer, and the core waits longer for its data.

Now one drive saves until it is done, and then the next one starts.

## Who needs it

Every core with more than one virtual drive.

## Does your core have it?

Run this in the root of your core:

```
grep -c _HANDLE_IO_FLSH M2M/rom/shell.asm
```

A 0 means that you do not have it.

## Files

- `M2M/rom/shell.asm`, the last part of `HANDLE_IO`, from `_HANDLE_IO_3` to `_HANDLE_IO_RET`
- `M2M/rom/tests/handle_io_test.asm`, `handle_io_test.py` and `menu_model.py`, which the test uses

## How to take it over

Replace this part of `HANDLE_IO`. `FLUSH_CACHE` and the hardware stay as they are.

## Test

`python3 run_tests.py handle-io`

The suite also tests the callback `HANDLE_CORE_IO` of `feature-core-io-hook.md`: it expects a call of it in every case. So take both cards. In a core that has only this one, every case says FAIL, although the change is right.

## Origin

C64MEGA65, commit `5673e57a` by sy2002.
