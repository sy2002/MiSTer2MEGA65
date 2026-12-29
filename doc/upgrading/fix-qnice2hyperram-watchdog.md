# QNICE no longer freezes when the reset button is pressed during a HyperRAM read

- Kind: fix
- Area: memory
- Size: S

## What goes wrong without it

The reset button resets the HyperRAM and everything in its clock domain, but QNICE keeps running. When QNICE waits for data from the HyperRAM at this moment, the answer never comes. QNICE stands still: no menu, no keyboard, until a long press of the button or a power cycle.

## Who needs it

Every core whose firmware reads from the HyperRAM through `qnice2hyperram.vhd`: disk images or ROMs in the HyperRAM, or device `0x0004` of the template.

## Does your core have it?

```
grep -c G_TIMEOUT_CYCLES M2M/vhdl/qnice2hyperram.vhd
```

`0`: your core has the old file.

## Files

- `M2M/vhdl/qnice2hyperram.vhd`
- `M2M/vhdl/tests/qnice2hyperram/`, `M2M/vhdl/tests/hyperram/hyperram_device.vhd` (the test)
- `avm_test_pkg.vhd` and `avm_test_memory.vhd` in `M2M/vhdl/tests/memory/`, `xpm_vcomponents.vhd` in `M2M/vhdl/tests/stubs/` (the test needs them)

## How to take it over

Do not stop here. The watchdog repeats a read that got no answer, but it does not know whether the answer is lost or only late. An answer that comes twice can be taken for the data of a later read. The card `fix-qnice2hyperram-exactly-once.md` solves this, too, in the same file. Take both together.

## Test

`cd M2M/vhdl/tests/qnice2hyperram && ./run.sh` (GHDL, less than a minute).

## Origin

Found on the MEGA65 in C64MEGA65 with two drives in the HyperRAM (issue #93 there, commit `c18c6d7`). The version here is the one of AExp (commit `9699af7`), which takes an answer only while a read is waiting. Issue #82 of MiSTer2MEGA65.
