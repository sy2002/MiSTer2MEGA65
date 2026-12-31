# A drive can transfer 64 blocks in one request

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

A MiSTer drive tells `vdrives.vhd` how many blocks it wants as "blocks minus one" in 6 bits. The highest value 63 means 64 blocks, but the result was kept in 6 bits as well, so the Shell read 0 blocks and 0 bytes.

For a read request the Shell then acknowledges without sending anything, and the drive works with old data. For a write request it is worse: the copy loop of the Shell counts up to the number of bytes, and with 0 it runs through all 65,536 values. It writes 64 kB over the disk image.

## Who needs it

Every core with a drive that asks for 64 blocks at once. MiSTer allows at most 16 kB per request, so this can only happen when the generic `BLKSZ` of `vdrives` is 0 or 1, which means blocks of 128 or 256 bytes. With the default of 512 bytes a drive never asks for more than 32 blocks.

## Does your core have it?

```
grep -n "signal sd_blk_cnt_i_corrected" M2M/vhdl/vdrives.vhd
```

The line has to end with `(6 downto 0);`. If it ends with `(5 downto 0);`, your core does not have it.

## Files

- `M2M/vhdl/vdrives.vhd`
- `M2M/vhdl/tests/run_vdrives_test.sh`, `vdrives_test.vhd`, `vdrives_transfer_test.vhd`, `globals_stub.vhd` and `xpm_cdc_array_single_stub.vhd` (the test)

## How to take it over

Search `vdrives.vhd` for `sd_blk_cnt_i_corrected` and `sd_blk_cnt_bytes` and take these lines: the signal, the calculation, the number of bytes with its unused upper bits, and register `0x0002`. The ports do not change, and the firmware does not change.

## Test

`M2M/vhdl/tests/run_vdrives_test.sh` (GHDL and nvc, whichever is installed; about 20 seconds with nvc and one and a half minutes with GHDL). It reads both registers for all 64 counts and all 8 block sizes.

The script tests three more cards, so it needs them: `fix-vdrives-reset-unmount-strobe.md`, the port `img_mounted_toggle_o` of `feature-vdrives-mount-toggle.md`, and `fix-reset-waiting-block.md` with its bench `vdrives_reset_test.vhd`. This bench also needs the reset manager of `fix-reset-hold-unsaved.md`. In a core without it, delete the line `"run_reset_${tool}"` in the script. The script also tests `fix-vdrives-delay.md` and `feature-vdrives-keep-mounted.md`. For a core without these two take the script and one bench as they are in commit `62008311` of the template:

```
git -C ../MiSTer2MEGA65 archive 62008311 M2M/vhdl/tests/run_vdrives_test.sh M2M/vhdl/tests/vdrives_transfer_test.vhd | tar x
```

nvc cannot read the port maps that `vdrives.vhd` has in M2M V2.0.0 and V2.0.1 (`formal name must be locally static`). If your file still has them, start the script with the argument `ghdl`, or take over the port maps as step 5 of `tool-fullsystem-sim.md` says.

## Origin

Reported by muse5150, issue #73 of MiSTer2MEGA65. Fixed in C64MEGA65, commit `ba886b4`.
