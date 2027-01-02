# The right pin for the Pmod header of the R3

- Kind: fix
- Area: boards
- Size: S

## What goes wrong without it

The MEGA65 has two Pmod headers on its board, small connectors for extra hardware. On the R3, the signal `p1hi_io[0]` of the first header is assigned to the pin `A18` of the FPGA. This pin has no connection on the R3. The right one is `G1`.

So this one line of the header is dead on the R3. Vivado does not notice it, because `A18` exists.

## Who needs it

Every core that uses the first Pmod header on the R3. M2M itself does not use the headers, so for all other cores this is only a correction for later.

## Does your core have it?

Run this in the root of your core:

```
grep -F "p1hi_io[0]" M2M/MEGA65-R3.xdc
```

You have it if the line says `PACKAGE_PIN G1`. If it says `PACKAGE_PIN A18`, you do not have it. A core that started from V2.0.0 and never took V2.0.1 has `A18` here.

## Files

`M2M/MEGA65-R3.xdc`

## How to take it over

Replace the line in `M2M/MEGA65-R3.xdc`:

```
set_property -dict {PACKAGE_PIN G1   IOSTANDARD LVCMOS33} [get_ports {p1hi_io[0]}];             # B35_L5_P
```

Do not change the other three boards. There `A18` is right, and `G1` is a line of the SDRAM.

## Test

No test can find this, only a look at the schematic of the board. The check of `tool-board-top-lint.md` does not find it either.

## Origin

MiSTer2MEGA65 V2.0.1, commits `ee7c235` (2024-07-08) by sy2002 and `4d46e0a` (2024-08-06) by MJoergen.
