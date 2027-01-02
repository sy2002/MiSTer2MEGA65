# The delay before a drive saves is the one of config.vhd

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

`VD_ANTI_THRASHING_DELAY` in `config.vhd` says how long a virtual drive has to be quiet before the Shell saves its data to the SD card. It has no effect: every core waits two seconds, whatever it says there. The Shell hands the value to `vdrives.vhd` at the start, when the core is still in reset. `vdrives.vhd` ignores everything during a reset, and each reset sets the delay to two seconds again.

## Who needs it

Every core with virtual drives that wants another delay than 2,000 ms. If your `config.vhd` says 2000, nothing changes.

## Does your core have it?

Run this in the root of your core:

```
grep -n "signal cache_flush_de_r_qnice.*2000" M2M/vhdl/vdrives.vhd; grep -c "cache_flush_de_r_qnice(i) *<= to_unsigned(2000" M2M/vhdl/vdrives.vhd
```

You have it if the first command finds the signal with its start value and the second one prints 0.

## Files

- `M2M/vhdl/vdrives.vhd`: the signal `cache_flush_de_r_qnice`, and in the process `write_qnice_registers` its first block, the reset branch and the case `x"F"`
- `M2M/vhdl/tests/vdrives_transfer_test.vhd`

## How to take it over

1. Give `cache_flush_de_r_qnice` the start value 2000 for all drives.
2. Take the assignment of 2000 out of the reset branch. The counter `cache_flush_de_cnt_qnice` gets the value of the register there and not two seconds.
3. Move the write access to register `0x000F` in front of `if reset_qnice = '1'`, so that it works during a reset as well.
4. **Look at the value in your `config.vhd`.** It counts from now on. A short delay means that a program that writes several files in a row makes the Shell start the write-back again and again.

## Test

`python3 run_tests.py vdrives`. The bench `vdrives_transfer_test.vhd` writes the delay before, during and after a reset, with another value for each drive, and measures when the drive may save.

The suite also tests other cards. It needs `fix-reset-waiting-block.md`: `vdrives_transfer_test.vhd` expects that a drive also counts as dirty while a block of it waits, and `vdrives_reset_test.vhd` is the test of that card. Without it both say FAIL, although your change is right. The section "Test" of `fix-reset-waiting-block.md` names what else the benches need. For a core without `feature-vdrives-keep-mounted.md` take only the script as it is in commit `62008311` of the template, and `vdrives_transfer_test.vhd` as it is today:

```
git -C ../MiSTer2MEGA65 archive 62008311 M2M/vhdl/tests/run_vdrives_test.sh | tar x
```

The suite `vdrives` uses nvc, and nvc cannot read the port maps that `vdrives.vhd` has in M2M V2.0.0 and V2.0.1 (`formal name must be locally static`). If your file still has them, start the script `M2M/vhdl/tests/run_vdrives_test.sh` with the argument `ghdl`, or take over the port maps as step 5 of `tool-fullsystem-sim.md` says.

## Origin

Found by reading while the chapter about the drives was written. The C64 core has the same defect. The repair was written for the template.
