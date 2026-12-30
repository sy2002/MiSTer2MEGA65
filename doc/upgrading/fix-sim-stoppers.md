# Simulations of the QNICE system no longer stop at an index error

- Kind: fix
- Area: tests
- Size: S

## What goes wrong without it

A simulation that contains `qnice_wrapper.vhd` or `qnice_csr.vhd` stops with an index or range error. The hardware works, because synthesis cuts the index down to the bits that it needs.

QNICE has an address on its bus all the time, also while it reads nothing. The system info device in `qnice_wrapper.vhd` used this address to index the arrays of `globals.vhd` (virtual drives, cartridges, ROMs) without a check. The index into the names of the automatically loaded ROMs was even wrong for valid addresses. In `qnice_csr.vhd` the range of the character index is off by one, so it stops at the first character of an error text.

## Who needs it

Every core that simulates its QNICE firmware together with the wrapper, or a file loader that uses `qnice_csr.vhd`. A core without such simulations gains nothing: the bitstream answers the CPU as before.

## Does your core have it?

```
grep -n "16#7300#" M2M/vhdl/qnice_wrapper.vhd
grep -n "range 1 to 32" M2M/vhdl/qnice_csr.vhd
```

A line of output means that the fix for this file is missing.

## Files

- `M2M/vhdl/qnice_wrapper.vhd`, process `qnice_ramrom_devices`
- `M2M/vhdl/qnice_csr.vhd`, process `p_read`
- `M2M/vhdl/tests/qnice_devices/`, and `M2M/tools/cut_entity.py` and `M2M/tools/vhdl_reader.py`, which it uses (the test)

## How to take it over

Copy the branches for `C_SYS_DRIVES` and `C_SYS_CRTSANDROMS` of the process `qnice_ramrom_devices` and change the declaration of `strpos` from `natural` to `integer`. In `qnice_csr.vhd` change the range of `char_index_v` to `0 to 31`. There are no new ports and no new files.

## Test

`M2M/vhdl/tests/qnice_devices/run.sh` needs GHDL and Python 3 and runs for a few seconds. It puts every address of both devices on the bus and compares the answers with the constants of `globals.vhd`.

The script of the template looks at all devices of QNICE at once. It passes only in a core that also has `fix-csr-error-code.md`, `fix-sysdef-device-names.md`, `feature-string-rom.md` and `feature-filter-rom-device.md`. For a core without them take the test as it is in commit `5ceaaf48` of the template, which tests this card only. Run this in the root of your core:

```
git -C ../MiSTer2MEGA65 archive 5ceaaf48 M2M/vhdl/tests/qnice_devices | tar x
```

## Origin

C64MEGA65: `4e3bb3fb` (sy2002, `qnice_wrapper.vhd`) and `b82e6b0` (MJoergen, `qnice_csr.vhd`).
