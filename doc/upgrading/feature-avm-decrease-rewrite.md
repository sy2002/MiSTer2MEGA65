# `avm_decrease.vhd`: free burst width, 32-bit addresses, explained in full

- Kind: feature
- Area: memory
- Size: S

## What you get

`avm_decrease` turns the 128-bit accesses of the HDMI scaler into 16-bit accesses to the HyperRAM, so it is in the picture path of every core. The new file does the same as the old one: every output is the same in every clock cycle in which it means something. What is new:

- The generic `G_BURST_SIZE` sets the width of both burst counters. The default is 8, as before.
- The check of the generics no longer overflows when the addresses are wide, for example 32 bits.
- A reset also clears `s_avm_readdatavalid_o`.
- The comments explain how the block works.

## Who needs it

Nobody has to take it. Take it when you use the block for something of your own, with a wide address or with longer bursts, or when you want to understand it.

## Does your core have it?

```
grep -c G_BURST_SIZE M2M/vhdl/memory/avm_decrease.vhd
```

`0`: your core has the older version.

## Files

- `M2M/vhdl/memory/avm_decrease.vhd`
- `M2M/vhdl/tests/memory/` (the test)

## How to take it over

Copy the file. All ports have the same names as before, but `s_avm_waitrequest_o` and `m_avm_waitrequest_i` moved to the top of their groups. The instance in `M2M/vhdl/av_pipeline/digital_pipeline.vhd` names its ports, so it does not change. An instance that lists its ports by position has to be adapted.

The file needs the file type VHDL 2008 in the Vivado project, which it already has.

## Test

`cd M2M/vhdl/tests/memory && ./run.sh avm_decrease` (GHDL, about 10 seconds). One bench gives the file and the one of M2M V2.0.1 the same random inputs and resets and compares all outputs in every clock cycle in which they mean something. A second bench sends random reads and writes through it to a memory with random timing.

## Origin

C64MEGA65, commits `85ebf36`, `d042ddf`, `7973ff3` and `80f66a3` by Michael Jørgensen. The block is maintained in `MJoergen/fpga_utilities`.
