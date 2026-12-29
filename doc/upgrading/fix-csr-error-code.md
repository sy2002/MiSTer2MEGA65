# A file parser can use all 16 error codes

- Kind: fix
- Area: firmware, tests
- Size: S

## What goes wrong without it

A core that parses a file after the Shell has loaded it (for example a cartridge) reports errors through `qnice_csr.vhd`: a code of 4 bits and a table of 16 texts, `G_ERROR_STRINGS`. Only the lower 3 bits of the code selected the text. So an error with one of the codes 8 to 15 showed the text of the codes 0 to 7. For code 8 this is the text of code 0, which is "OK" in the existing cores.

The code itself always arrived correctly: the Shell reads it from another register and shows it as a number above the text.

## Who needs it

Every core whose parser uses error codes above 7. The C64 core uses the codes up to 5 and the Amiga core uses only code 1, so both work without the fix.

## Does your core have it?

```
grep -n "range 0 to 7" M2M/vhdl/qnice_csr.vhd
```

A line of output means that the fix is missing.

## Files

- `M2M/vhdl/qnice_csr.vhd`, process `p_read`
- `M2M/vhdl/tests/qnice_devices/qnice_csr_test.vhd` (the test)

## How to take it over

In the process `p_read` of `qnice_csr.vhd` change the range of `error_index_v` to `0 to 15` and calculate it from all 4 bits of `qnice_resp_error_i`. The ports do not change, and the firmware does not change.

Do not use code 0 for an error: `HANDLE_CRTROM_M` of the Shell returns the code to its caller, and there 0 means that everything is fine.

## Test

`M2M/vhdl/tests/qnice_devices/run.sh` (GHDL and Python 3, a few seconds). It reads all registers and the whole text for each of the 16 codes.

## Origin

Found by reading the code during the work on V2.1.0. Nobody has reported it from a MEGA65.
