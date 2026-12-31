# 64 register banks for QNICE, and a test of the call depth

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

QNICE has a window of eight registers that moves through a number of banks. Every routine of the firmware takes one or two banks. With 32 banks there are only four left when the user opens the file browser out of the menu. If your core nests deeper, the hardware reports no error: the bank number starts again at zero, and the firmware overwrites its own registers. The Shell then behaves strangely, much later and somewhere else. The emulator has 256 banks and does not show it.

This change doubles the number of banks. `bankdepth_test.py` reads the sources, computes the deepest call chain and fails when fewer than eight banks are left.

## Who needs it

Every core that adds firmware of its own. The keyboard shortcuts do not work without it: they need about 40 banks.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'SHADOW_REGFILE_SIZE' M2M/vhdl/QNICE/qnice_globals.vhd
```

If the number is 32, you do not have it.

## Files

- `M2M/vhdl/QNICE/qnice_globals.vhd`: `SHADOW_REGFILE_SIZE`
- `M2M/rom/tests/bankdepth_test.py`, new

The file with the same constant in `M2M/QNICE/vhdl/` is not used by the cores.

## How to take it over

1. Change the constant.
2. Copy the test and run it. It stops at every call through a register that it does not know. Add the targets of your calls to the table `INDIRECT`, and remove the entries of features that your core does not have. In a core without `fix-sd-slot-guard.md` these are the names `_SDG_SESSION`, `_SDG_READ` and `SDG_BLOCK`.
3. If it reports too few free banks, `--report` shows the deepest call chains.

**What it costs.** No block RAM: the registers are read without a clock (`M2M/QNICE/vhdl/register_file.vhd`), so Vivado builds them out of logic. 32 more banks are 256 more words with two read ports. By calculation this takes about 300 LUTs, and it adds one more step to the selection of a register. Nobody has measured it for this template.

## Test

`python3 run_tests.py bank-depth`

## Origin

C64MEGA65, issue #142, commits `e46bc752` and `403bbff5` by sy2002. All builds of the C64 core since WIP-V6-A22X3 have 64 banks.
