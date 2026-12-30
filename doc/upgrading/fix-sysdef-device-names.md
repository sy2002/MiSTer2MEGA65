# The firmware has the right names for the I2C bus and the clock chip

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

`sysdef.asm` has the name `M2M$SDRAM` for the device `0x0005`, with the remark that it is reserved. In the hardware (`qnice_wrapper.vhd`) this device is the I2C bus of the board. Firmware that believes the name writes into the I2C bus. And the I2C bus and the real-time clock (`0x0006`) have no name at all.

## Who needs it

Every core whose firmware talks to the I2C bus or to the clock chip, or that uses `M2M$SDRAM`.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'M2M.SDRAM\|M2M.I2C\|M2M.RTC' M2M/rom/sysdef.asm
```

You have it if there are lines for `M2M$I2C` and `M2M$RTC` and none for `M2M$SDRAM`. The C64, Amiga and Game Boy cores do not have it.

## Files

- `M2M/rom/sysdef.asm`: the list of the devices behind `M2M$RAMROM_DEV`
- `M2M/vhdl/tests/qnice_devices/run.sh`: the comparison of the two lists

## How to take it over

1. Take the list, which is in the order of the numbers. Leave out the names of devices that your `qnice_wrapper.vhd` does not have: `M2M$STRROM` belongs to `feature-string-rom.md` and `M2M$VFILTERS` to `feature-filter-rom-device.md`. If your core has devices of its own in this list, keep them.
2. Search your firmware for `M2M$SDRAM` (`grep -rnF 'M2M$SDRAM' M2M/rom CORE/m2m-rom`). There is no SDRAM behind this number. The firmware reaches the memory of the core with the devices of your `mega65.vhd`.
3. If your core has the suite `qnice-devices`, take the first Python part of its `run.sh`. It expects a constant `C_DEV_<name>` in `qnice_wrapper.vhd` for each `M2M$<name>`.

## Test

`python3 run_tests.py qnice-devices`. It fails when a device has different numbers in the firmware and in the hardware, or a name in one of them only.

This comparison is the first part of the suite. When the two lists are the same, it prints a line like `8 device ids, the same in the firmware`. The parts behind it select every device, so they need `fix-sim-stoppers.md`, `fix-csr-error-code.md`, `feature-string-rom.md` and `feature-filter-rom-device.md`. In a core without them the suite prints the line and then says FAIL, although this change is right.

## Origin

Found while the chapter about the architecture was written. The C64 core had corrected the comment before.
