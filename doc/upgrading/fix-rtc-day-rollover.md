# The running clock knows how many days a month has

- Kind: fix
- Area: boards
- Size: S

## What goes wrong without it

The internal timer in `rtc_controller.vhd` counts every month up to day 31 and then goes on with day 00. December 31st is followed by month 00, day 00. So a MEGA65 that runs over midnight at the end of a month shows a wrong date, until the date is read from the clock chip again, which happens on its own only after a reset. When the firmware copies the internal time to the clock chip in this state, the chip gets the wrong date, too.

The comment about bit 64 of the vector `main_rtc_i` was also wrong. The flag does not flip with every change of the time. It flips when the time was read from the clock chip, and only then.

## Who needs it

Every core that takes the date from bits 55 to 0 of `main_rtc_i` while it runs, or whose firmware reads the date from the registers of the RTC device `0x0006`.

A core that loads the vector only when bit 64 flips does not see the wrong date, because it gets the time of the clock chip then. The C64 core (clock for GEOS) and the Amiga core work like this.

## Does your core have it?

```
grep -n "last_day" M2M/vhdl/i2c/rtc_controller.vhd
```

Several lines of output: your core has the fix. No output: it does not.

## Files

- `M2M/vhdl/i2c/rtc_controller.vhd`
- `CORE/vhdl/mega65.vhd` (only a comment at the port `main_rtc_i`)
- `M2M/vhdl/tests/rtc_controller/` (the test)

## How to take it over

The file is the same in the C64, Amiga and Game Boy cores, so you can copy it as a whole. If your core has changed it, take these parts:

1. The constant `C_MIN`, which is the start value of each field: 01 for day and month, 00 for the rest.
2. The function `last_day` and the variable `highest` in the process `rtc_proc`.
3. In the loop of `rtc_proc`: the comparison with `highest` instead of `C_MAX`, and `C_MIN` instead of `X"00"` in the last line.
4. The comments at the beginning of the file: the length of the months, and what bit 64 does.
5. The comment at the port `main_rtc_i` in `CORE/vhdl/mega65.vhd`. It says that all bits of the vector change together, which is true only with the fix of `fix-rtc-cdc.md`. Without that fix the bits cross from the clock of QNICE to the clock of the core one by one, and a core has to take the others a few clocks after bit 64 has flipped.

The ports do not change, and the firmware does not change.

Do not let bit 64 flip with every second or at midnight, even if that looks like the missing part. For the cores that exist, a flip means that the clock chip was read. They load the time into a clock of their own then, and this overwrites a time that the software of the machine has set there: the C64 core takes over all fields of its clock for GEOS. The Amiga core also sets its seconds to 0 at each flip, so with a flip in every second they would stay at 0.

If your core needs a new time more often than after a reset, let the firmware read the clock chip: write `0x0000` and then `0x000A` to register 8 of the RTC device, as described at the beginning of the file. The clock of the Amiga core needs it, because it counts only the seconds up to 59. Its firmware reads the chip once a minute (`RTC_STEP` in its `m2m-rom.asm`).

## Test

`M2M/vhdl/tests/rtc_controller/run.sh` (GHDL, less than a minute). It runs the timer over midnight of every day from 2000 to 2099 and for two hours without a stop, and compares it with a model. It also checks that bit 64 flips once for each read of the clock chip and never for another reason. Broken copies of the file have to fail. The test also needs the fixes of `fix-rtc-reset-after-write.md` and `fix-rtc-12-hour.md`.

## Origin

Found by reading the code during the work on V2.1.0. Nobody has reported it from a MEGA65.
