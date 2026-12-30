# Timing closure and the re-roll

A board can miss timing although nothing is wrong with the design: one hold check in the HyperRAM read path misses by a few hundredths of a nanosecond. This chapter explains that path, how `CORE/build_all.sh` builds such a board again with other settings (the *re-roll*), and what the sign-off gates check.

## How to recognize it

The summary of `build_all.sh` shows a positive setup slack (WNS) and a slightly negative hold slack (WHS):

```
RESULT R3 TIMING-FAILED WNS=0.345 WHS=-0.055
```

In the timing report of the run (in `CORE/CORE-R3.runs/impl_1`) the failing path is a hold path from the port `hr_d_io[n]` to the D input of `hyperram_rx_inst/iddr_dq_gen[n].iddr_dq_inst`, clocked by `hr_rwds`. Its requirement of 0.000 ns is normal for a hold check. Any other failing path is a different story, see the last section.

## Why it happens

The HyperRAM sends its data together with a strobe, RWDS, and both change at the same moment. The FPGA delays the strobe, so that its edges fall into the valid window of the data, and clocks the input flip-flops (IDDR) of the eight data lines with it (`M2M/vhdl/controllers/hyperram/hyperram_rx.vhd`):

```
hr_d_io[n]  --> IBUF ----------------------------------------> IDDR D  (hard-wired)
hr_rwds_io  --> IBUF --> IDELAYE2 (FIXED, 20 taps) --> fabric --> IDDR C
                                                       route   \-> receive FIFO
```

Everything in this picture is fixed silicon on fixed sites, except the route of the strobe through the fabric. It depends on where the placer puts the receive FIFO, so it changes by a few tenths of a nanosecond from build to build. The longer it is, the closer the sampling edge comes to the end of the data window, and that end is the hold check. In the C64 core a route of 1.60 ns missed by 0.055 ns, and one of 1.31 ns passed with 0.24 ns to spare.

**The tools cannot repair it.** The router fixes a hold violation by making the data path longer. Here the data path is a hard-wired connection from the pad to the IDDR. And Vivado is deterministic: building the same design again gives the same miss again.

**The delay must stay as it is.** Single MEGA65 machines differ a little in their HyperRAM timing, and the value 20 (`IDELAY_VALUE`) works on all that we know of. Another value moves the sampling point of every machine and needs a new test in the field. Looser input delays in `M2M/common.xdc` would only hide the missing margin.

What is left is another placement. It gives the strobe a new route from the same range that every released bitstream got its route from.

## How the re-roll works

`build_all.sh` first builds all boards that you asked for. Then it re-rolls every board that ended with `TIMING-FAILED`, if

- neither WNS nor WHS is below -0.3 ns (`REROLL_MAX_MISS` changes this limit), and
- the checkpoints of the build are there and belong to this build.

A failed synthesis, a failed sign-off gate and a bigger miss are real problems and are never re-rolled. `--no-reroll` switches the re-roll off.

`CORE/reroll_bitstream.tcl` starts every attempt from a checkpoint of the failed build, so the netlist and the constraints stay the same:

```
checkpoint of the build              what an attempt does
mega65_r3_opt.dcp                --> place_design <directive>, phys_opt, route, phys_opt
mega65_r3_physopt.dcp            --> route_design <directive>, phys_opt
mega65_r3_postroute_physopt.dcp  --> phys_opt_design AggressiveExplore
```

After a hold miss it tries new placements first and then new routes. After a setup miss alone the order is the last line of the picture, the routes, the placements. The directives that the project itself uses are left out, because the failed build had them. An attempt with a new placement takes about as long as the implementation part of a normal build.

The first attempt that meets timing decides. If it fails a sign-off gate, the re-roll ends with `SIGNOFF-FAILED` and tries no other attempt. If it passes, its bitstream replaces `mega65_r3.bit` in `CORE/CORE-R3.runs/impl_1`, where `make_release.py` expects it, and `mega65_r3_reroll.txt` next to it records the directives. The other reports in that folder belong to the failed first pass, except the ones with `_reroll` in their name. The summary lists every attempt:

```
RESULT R3 OK after re-roll 2/15 (place_design ExtraTimingOpt, ...) WNS=0.312 WHS=0.036 bit=...
    first pass: TIMING-FAILED WNS=0.345 WHS=-0.055
    REROLL R3 1/15 place_design ExtraPostPlacementOpt, ...: fail WNS=0.301 WHS=-0.012 (10 min)
    REROLL R3 2/15 place_design ExtraTimingOpt, ...: PASS WNS=0.312 WHS=0.036 (10 min)
```

A re-rolled bitstream is as good as any other. It went through the full timing analysis, the design rule check of `write_bitstream` and the same gates as a first pass.

The third checkpoint exists only if the implementation strategy runs the physical optimization after routing. All four projects use `Performance_ExplorePostRoutePhysOpt` for this reason. Keep it, or choose another strategy that has this step.

## The sign-off gates

A constraint that names a renamed object constrains nothing, and Vivado only warns about it somewhere in a long log. The design meets timing and fails on the hardware, maybe only now and then. So `CORE/signoff_gates.tcl` looks up the important objects in the finished design:

| Gate | Why |
| --- | --- |
| the clocks of `M2M/common.xdc` exist | constraints between clock domains name them |
| `main_clk` exists and has the period of `CORE_CLK_SPEED` | the core has to be timed at the clock that it is made for |
| the select pin of the HDMI clock multiplexer exists | `set_case_analysis` tells Vivado which of the two clocks counts |
| the HyperRAM controller, its flip-flops and its I/O primitives exist | they hold the placement block, the I/O flip-flops and the delay limits of the read path |
| the two clock-crossing buffers of the HDMI scaler are in LUTRAM, and their 128 output registers exist | the delay limits of these paths start and end there |
| the bits of the date and time (`main_rtc_i`) cross to the clock of the core under the names that the delay limit for `cdc_stable` looks for | without the limit the bits can arrive too far apart, and the core gets a wrong date. If your core does not use `main_rtc_i`, Vivado may remove the crossing, and then this gate has nothing to check |
| the SDRAM controller exists (R4 to R6) | its placement block keeps it next to its pins, which no timing constraint watches |
| the bus skew report can be read, and no constraint in it is violated | a bus skew violation shows neither in WNS nor in WHS |

A failed gate ends the board with `SIGNOFF-FAILED` and one line `GATE R3: ...` per problem. If you rename something that a constraint names, change the constraint and `signoff_gates.tcl` in the same commit. `python3 run_tests.py build-tcl` tells you in seconds whether you have found all places: it looks for the names of the constraints and gates in the VHDL files, and it counts the cells of a vector there. If it cannot read a number, for example the width of a register in a Verilog module, write it into the list `SIZES` in `CORE/tests/build_scripts/test_build_tcl.py`. What Vivado has merged or removed, only the gates can see. The header of `signoff_gates.tcl` says how to add the constraints of your own core, and what a core with several clocks does.

## After a build in the IDE

The IDE runs neither the gates nor the re-roll. To check the gates, open the implemented design and type in the Tcl console:

```
cd <your clone>/CORE
source signoff_gates.tcl
signoff_gates
signoff_bus_skew BUS-SKEW
```

Each of the two commands returns a list of problems, and the second one also prints how many constraints it has read. Two empty lists mean that all gates passed. `make_release.py` cannot see this result, so it packs such a bitstream only with a warning.

To re-roll a board that missed timing in the IDE, call the script in the folder `CORE` with the board, the number of jobs, and WNS and WHS of the failed build:

```bash
vivado -mode batch -source reroll_bitstream.tcl -tclargs R3 4 0.345 -0.055
```

## When a board misses timing for another reason

The re-roll also takes a small setup miss, because one more physical optimization or another placement often closes it. But a bigger miss, a hold miss outside of `hyperram_rx`, or a setup miss that comes back with every build is not placement luck. A re-roll might hide it once, and the next change brings it back. Do not raise `REROLL_MAX_MISS`; look at the failing path:

- **Between two unrelated clocks**, with a big negative slack: a clock domain crossing without a synchronizer or without its constraint. Add the synchronizer, then constrain the path like its neighbors in the `.xdc` files. Vivado's `report_cdc` lists all crossings.
- **Inside `main_clk`:** too much logic between two registers. The report shows the logic levels. Break the chain with a register where the timing of the machine allows it.
