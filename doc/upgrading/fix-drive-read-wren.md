# Writing to a virtual drive no longer damages a byte in its buffer

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

When a virtual drive reads a block, the Shell writes the bytes into the buffer of the drive. It has to release the write enable signal after each byte, but the instruction for that, `XOR 0, R9`, does nothing. The signal stays active.

Later, the drive writes a block. The Shell copies it to the disk image and acknowledges it. Because the write enable is still active, the acknowledge signal writes an old byte to the last address of the buffer. If the drive goes on working with this buffer, the byte reaches the disk image with the next write. The PET core got write errors in its 8250 drive this way.

## Who needs it

Every core with virtual drives.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'XOR *0, R9' M2M/rom/shell.asm
```

A line in the output means that you have the defect.

## Files

- `M2M/rom/shell.asm`, one instruction in `HANDLE_DRV_RD`
- `M2M/rom/tests/drive_block_test.asm` and `drive_block_test.py`

## How to take it over

Replace `XOR 0, R9` by `XOR R9, R9`.

## Test

`python3 run_tests.py drive-block`

The suite also tests how `HANDLE_DRV_WR` acknowledges a block and what it does when a reset ends the request. This belongs to `feature-vdrives-keep-mounted.md`. For a core without that card take the test as it is in commit `62008311` of the template:

```
git -C ../MiSTer2MEGA65 archive 62008311 M2M/rom/tests/drive_block_test.asm M2M/rom/tests/drive_block_test.py | tar x
```

## Origin

Issue #52. MJoergen found the instruction. Rhialto proved the damage with his PET core and offered a fix in pull request #61. The version here is the one of C64MEGA65, commit `ba886b45`.
