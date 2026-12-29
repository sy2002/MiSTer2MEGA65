# A reset by the firmware is a soft reset of the core

- Kind: fix
- Area: boards
- Size: S

## What goes wrong without it

When the firmware resets the core with the bit `M2M$CSR_RESET`, for example after a menu item changed the machine, the core gets its soft and its hard reset (`main_reset_core_i` and `main_reset_m2m_i`) at the same time. So the core cannot tell a menu item from a long press of the reset button. In the C64 core every such reset ended a simulated cartridge and unmounted the disk images.

Now the firmware only triggers the soft reset. The hard reset has two sources left: the long press of the reset button, and the clock of the core until it is stable.

## Who needs it

Every core that does more in its hard reset than in its soft reset, and whose firmware resets the core. If your core treats both resets the same, as the demo core does, nothing changes for you.

## Does your core have it?

Run this in the root of your core:

```
grep -n "main_reset_m2m_i *=>" M2M/vhdl/top_mega65-r*.vhd
```

If the lines contain `main_qnice_reset`, you do not have it.

## Files

- `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd`: one term in the port map of `CORE`
- `CORE/vhdl/mega65.vhd`: the comment at the two resets
- `M2M/vhdl/tests/resets/tops_test.py`

## How to take it over

Before you change the four lines, look at what your core does with the two resets:

- **Is your soft reset weaker than your hard reset?** Then a reset by the firmware now leaves alone what only the hard reset clears: a mounted disk, a loaded cartridge, a register that survives. This is normally what a menu item wants. If one of your menu items needs the stronger reset, give it a signal of its own from its menu bit.
- **Do you rely on the hard reset after power-on?** The firmware holds its reset until the Shell is ready. This used to include the hard reset. Now the hard reset ends as soon as the clocks are stable, and only the soft reset waits for the Shell. A part of your core that only listens to the hard reset therefore starts before the Shell has loaded ROMs and settings. Connect such a part to both resets.
- **The power LED.** The template shows the hard reset in blue, so the LED is no longer blue while the Shell starts.
- **The length of the pulse.** A soft reset in your core may need a number of clock cycles. If your firmware sets and clears the bit directly one after the other, keep it set a little longer.

## Test

`python3 M2M/vhdl/tests/resets/tops_test.py` reads the terms of all four tops and checks every combination of the resets. It needs only Python 3.

## Origin

C64MEGA65 (`8112fa6a`, issues #225 and #226 of that core) by sy2002. It is in all alpha versions of that core since WIP-V6-A16.
