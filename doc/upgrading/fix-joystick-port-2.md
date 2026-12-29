# Joystick port 2 works on R5 and R6

- Kind: fix
- Area: inputs
- Size: S

## What goes wrong without it

A joystick in port 2 does nothing on the boards R5 and R6. Port 1 works.

These boards have a mistake in their hardware: port 2 only works while the cartridge port is switched on. The demo core of M2M V2.0.0 switches it off, because it does not use cartridges, and so does every core that has kept this line.

## Who needs it

Every core that is based on M2M V2.0.0 and uses joystick port 2, also when it has no use for cartridges.

## Does your core have it?

Run this in the root of your core:

```
grep -rn "cart_en_o *<=" CORE/vhdl
```

Every line has to set `'1'`. If a line sets `'0'`, you do not have it. A core that started from V2.0.0 and never took V2.0.1 has `'0'` here. No output means that no file of `CORE/vhdl` sets the signal in this form. Then follow the port `cart_en_o` of `mega65.vhd` to the place that drives it. If `mega65.vhd` has no such port, your core has an M2M that is older than V2.0.0, and this card is not about it.

## Files

`CORE/vhdl/mega65.vhd`

## How to take it over

Change the line in `mega65.vhd`:

```vhdl
   -- Due to a bug in the R5/R6 boards, the cartridge port needs to be enabled for joystick port 2 to work
   cart_en_o            <= '1';
```

Leave `cart_ctrl_oe_o`, `cart_addr_oe_o` and `cart_data_oe_o` at `'0'` if your core does not use cartridges. Then these lines of the cartridge port stay inputs, although the port is switched on.

If your core uses the cartridge port and switches it off in some modes, joystick port 2 is dead in these modes. Leave the port on and set the directions instead.

## Test

No simulation shows this. Try a joystick in port 2 of an R5 or R6.

## Origin

Found and fixed by rjaremczak on an R6, issue #54. MiSTer2MEGA65 V2.0.1, commit `c697e96` (2024-11-13).
