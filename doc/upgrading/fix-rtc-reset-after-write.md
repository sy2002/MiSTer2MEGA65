# A reset no longer overwrites the clock chip after the clock was set

- Kind: fix
- Area: boards
- Size: S

## What goes wrong without it

After each reset `rtc_master.vhd` reads the date and time from the clock chip. When the last command before the reset was a write to the chip, it writes a second time instead, and by then the data for the chip are all zero. So a long press of the reset button after the clock was set destroys the date and time in the chip. The core gets 2000-01-01.

The register `write` decides between the two lists of I2C commands, and the reset did not clear it.

## Who needs it

Every core whose firmware sets the clock chip, which means that it writes `0x0004` or `0x000C` to register 8 of the RTC device `0x0006`. The C64, Amiga and Game Boy cores never do that, so nothing happens there.

## Does your core have it?

```
grep -n "write  *<= '0';" M2M/vhdl/i2c/rtc_master.vhd
```

Three lines of output: your core has the fix. Two lines: the one in the reset branch is missing.

## Files

- `M2M/vhdl/i2c/rtc_master.vhd`
- `M2M/vhdl/tests/rtc_controller/` (the test)

## How to take it over

Add `write <= '0';` to the reset branch at the end of the process `fsm_proc` in `rtc_master.vhd`. Nothing else changes.

## Test

`M2M/vhdl/tests/rtc_controller/run.sh` (GHDL, less than a minute). It writes to the clock chip and checks that the chip gets the time that was set. Then it presses reset and checks that the chip is read and not written again. The bench plays the I2C controller, so it sees the commands and not the wires of the bus. It belongs to `fix-rtc-day-rollover.md` and `fix-rtc-12-hour.md` as well: take the three fixes together, or the test fails.

## Origin

Found with the bench of `fix-rtc-day-rollover.md` during the work on V2.1.0. Nobody has reported it from a MEGA65.
