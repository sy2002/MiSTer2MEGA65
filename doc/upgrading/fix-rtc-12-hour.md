# R3: right hours from a clock chip in 12-hour mode

- Kind: fix
- Area: boards
- Size: S

## What goes wrong without it

The clock chip of the R3 and R3A boards can count the hours from 0 to 23, or from 1 to 12 with a flag for PM. `rtc_master.vhd` converts the second form, but it makes a mistake for four hours of the day:

| Time | Hours that the core gets | Right |
| --- | --- | --- |
| 12 AM (midnight) | 12 | 00 |
| 12 PM (noon) | 24 | 12 |
| 8 PM | 10 | 20 |
| 9 PM | 11 | 21 |

The chip keeps the mode in which its clock was set. When M2M sets the clock, it selects the hours from 0 to 23, and then everything is right. So the error only shows when another program has set the clock in 12-hour mode.

## Who needs it

Every core that runs on R3 or R3A and uses `main_rtc_i` or reads the RTC device `0x0006`. The boards R4 to R6 have another clock chip, whose hours `rtc_master.vhd` takes as they are.

## Does your core have it?

```
grep -n "12 AM" M2M/vhdl/i2c/rtc_master.vhd
```

A line of output: your core has the fix. No output: it does not.

## Files

- `M2M/vhdl/i2c/rtc_master.vhd`
- `M2M/vhdl/tests/rtc_controller/` (the test)

## How to take it over

Replace the function `post_read` in `rtc_master.vhd`. Only the part for `MEGA65_R3` is different: it converts the hours in the variable `hours`. The ports and the firmware do not change.

## Test

`M2M/vhdl/tests/rtc_controller/run.sh` (GHDL, less than a minute). It reads each hour of the day from the chip, for R3 in both modes. The test belongs to `fix-rtc-day-rollover.md` and `fix-rtc-reset-after-write.md` as well: take the three fixes together, or it fails.

## Origin

Found by reading the code during the work on V2.1.0. Nobody has reported it from a MEGA65.
