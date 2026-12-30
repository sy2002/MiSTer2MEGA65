# Timing closure and the re-roll

A board can miss timing although nothing is wrong with the design: one check in the HyperRAM read path misses by a few hundredths of a nanosecond. This chapter explains that path, how `CORE/build_all.sh` builds such a board again with other settings (the *re-roll*), and what the sign-off gates check.

Two checks decide about the timing. The *setup* check asks whether a signal arrives early enough before the clock edge that takes it over, and the *hold* check whether it stays long enough after this edge. The *slack* is the time that is left, and it is negative if the check fails. *WNS* is the worst setup slack of the whole design and *WHS* the worst hold slack, both in nanoseconds.

The synthesis makes a *netlist* from the sources, the list of all elements of the design and of the connections between them. Then the *placer* gives each element a place on the chip, and the *router* connects them with real wires. A *directive* is a word that tells one of the two how to search, for example `ExtraTimingOpt`.

## How to recognize it

The summary of `build_all.sh` shows a positive WNS and a slightly negative WHS ([The RESULT line](building.md#the-result-line) explains all forms of this line):

```
RESULT R3 TIMING-FAILED WNS=0.345 WHS=-0.055
```

The timing report of the run is `CORE/CORE-R3.runs/impl_1/mega65_r3_timing_summary_postroute_physopted.rpt`. Search it for `Slack (VIOLATED)`, or, if the build ran on another machine, ask for these lines as [Building](building.md#what-you-ask-your-user-to-do) shows. The failing path is a hold path from the port `hr_d_io[n]` to the D input of `hyperram_rx_inst/iddr_dq_gen[n].iddr_dq_inst`, clocked by `hr_rwds`. Its *requirement*, the time between the two clock edges of the check, is 0.000 ns, and this is normal for a hold check. Any other failing path is a different story, see the last section.

## Why it happens

The HyperRAM sends its data together with a *strobe*, RWDS, a signal that changes with each new byte. Both change at the same moment. The FPGA delays the strobe, so that its edges fall into the valid window of the data, and clocks the input flip-flops (IDDR) of the eight data lines with it (`M2M/vhdl/controllers/hyperram/hyperram_rx.vhd`):

```
hr_d_io[n]  --> IBUF ----------------------------------------> IDDR D  (hard-wired)
hr_rwds_io  --> IBUF --> IDELAYE2 (FIXED, 20 taps) --> fabric --> IDDR C
                                                       route   \-> receive FIFO
```

`IBUF` is the input buffer of a pin. `IDELAYE2` is a delay element next to it, and a *tap* is one step of its delay, about 0.08 ns. The *fabric* is the general wiring of the FPGA, and the receive FIFO is a small queue that hands the data over to the clock of the HyperRAM controller.

Everything in this picture is fixed silicon on fixed sites, except the receive FIFO and the route of the strobe through the fabric. The placer chooses the place of the FIFO, so the route changes by a few tenths of a nanosecond from build to build. The longer it is, the closer the sampling edge comes to the end of the data window, and that end is the hold check. In the C64 core a route of 1.60 ns missed by 0.055 ns, and one of 1.31 ns passed with 0.24 ns to spare.

**The tools cannot repair it.** The router fixes a hold violation by making the data path longer. Here the data path is a hard-wired connection from the pad to the IDDR. And Vivado is deterministic: building the same design again gives the same miss again.

**The delay must stay as it is.** Single MEGA65 machines differ a little in their HyperRAM timing, and the value 20 (`IDELAY_VALUE`) works on all that we know of. Another value moves the sampling point of every machine and needs a new test in the field. Looser input delays in `M2M/common.xdc` would only hide the missing margin.

What is left is another placement. It gives the strobe a new route from the same range that every released bitstream got its route from.

## How the re-roll works

`build_all.sh` first builds all boards that you asked for. Then it re-rolls every board that ended with `TIMING-FAILED`, if

- neither WNS nor WHS misses by more than 0.3 ns (`REROLL_MAX_MISS=0.1 ./build_all.sh` sets another limit, without a minus sign), and
- the *checkpoints* of the build are there and belong to this build. A checkpoint is the state of the design that Vivado saves after a step.

A failed synthesis, a failed sign-off gate and a bigger miss are real problems and are never re-rolled. `--no-reroll` switches the re-roll off.

`CORE/reroll_bitstream.tcl` starts every attempt from a checkpoint of the failed build, so the netlist and the constraints stay the same:

```
checkpoint of the build              what an attempt does
mega65_r3_opt.dcp                --> place_design <directive>, phys_opt, route, phys_opt
mega65_r3_physopt.dcp            --> route_design <directive>, phys_opt
mega65_r3_postroute_physopt.dcp  --> phys_opt_design AggressiveExplore
```

`phys_opt` in the picture is the command `phys_opt_design`, the *physical optimization*: it improves the slow paths of a design that is already placed or routed.

Before the first attempt the script checks the sign-off gates (next section) on the first of these checkpoints, all except the one for the bus skew, which needs a routed design. No new placement can repair a constraint that has lost its object. If a gate fails, the board ends with `SIGNOFF-FAILED before the first re-roll attempt`. The summary shows no attempt then, but the line `first pass` still shows the miss.

After a hold miss the script tries new placements first and then new routes. After a setup miss alone the order is the last line of the picture, the routes, the placements. If a new placement or a new route meets the hold check and misses only setup, the attempt gets one more, harder `phys_opt_design`. The directives that the project itself uses are left out, because the failed build had them. With the settings of the four projects this makes 15 attempts after a hold miss and 16 after a setup miss. An attempt with a new placement takes about as long as the implementation part of a normal build, so a board that never fits costs several hours.

The first attempt that meets timing decides. If it fails a sign-off gate, the re-roll ends with `SIGNOFF-FAILED` and tries no other attempt. If it passes, its bitstream replaces `mega65_r3.bit` in `CORE/CORE-R3.runs/impl_1`, where `make_release.py` expects it, and `mega65_r3_reroll.txt` next to it records the directives. The other reports in that folder belong to the failed first pass, except the ones with `_reroll` in their name.

If no attempt meets timing, the board ends with `REROLL-FAILED none of 15 attempts met timing`, and `mega65_r3.bit` is still the bitstream of the failed first pass. The last section says what to do then.

The summary lists every attempt. This one is from the Amiga core:

```
RESULT R6 OK after re-roll 2/15 (place_design ExtraTimingOpt, route_design Explore) WNS=0.093 WHS=0.055 bit=CORE-R6.runs/impl_1/mega65_r6.bit
    first pass: TIMING-FAILED WNS=0.201746 WHS=-0.008183
    REROLL R6 1/15 place_design ExtraPostPlacementOpt, route_design Explore: fail WNS=0.161 WHS=-0.017 (12 min)
    REROLL R6 2/15 place_design ExtraTimingOpt, route_design Explore: PASS WNS=0.093 WHS=0.055 (14 min)
```

A re-rolled bitstream is as good as any other. It went through the same check of WNS and WHS, the same design rule check of `write_bitstream` and the same gates as a first pass.

The third checkpoint exists only if the *implementation strategy*, the named set of options in the project, runs the physical optimization after routing. All four projects use `Performance_ExplorePostRoutePhysOpt` for this reason. Keep it, or choose another strategy that has this step.

## The sign-off gates

A constraint that names a renamed object constrains nothing, and Vivado only warns about it somewhere in a long log. The design meets timing and fails on the hardware, maybe only now and then. So `CORE/signoff_gates.tcl` looks up the important objects in the finished design:

| Gate | Why |
| --- | --- |
| the clocks of `M2M/common.xdc` exist | all constraints that name a clock are lost with it |
| `main_clk` exists and has the right period: the one in `signoff_main_clk_period`, or the one of `CORE_CLK_SPEED` if a core with one clock writes `""` there | the core has to be timed at the clock that it is made for. With two clocks, as in the demo core, this is the faster one |
| the pin `CORE/hr_core_speed_reg/Q` exists, the register that selects one of the two clocks of the core | the `set_case_analysis` in `CORE/CORE.xdc` tells Vivado to check the core with the faster clock. A core with one clock removes this gate |
| the select pin of the HDMI clock multiplexer exists | `set_case_analysis` tells Vivado which of the two clocks counts |
| the HyperRAM controller, its flip-flops and its elements at the pins (`IDDR`, `IDELAYE2`) exist | they hold the placement block (an area of the chip to which a part of the design is bound), the flip-flops next to the pins and the delay limits of the read path |
| the two clock-crossing buffers of the HDMI scaler are in LUTRAM (small memories made of logic cells), and each has its 128 output registers | the delay limits of these paths start at a pin that only a LUTRAM has, and end at the registers |
| the bits of the date and time (`main_rtc_i`) cross to the clock of the core under the names that the delay limit for `cdc_stable` looks for | without the limit the bits can arrive too far apart, and the core gets a wrong date. If your core does not use `main_rtc_i`, Vivado may remove the crossing, and then this gate has nothing to check |
| the SDRAM controller exists (R4 to R6) | its placement block keeps it next to its pins, which no timing constraint watches |
| the bus skew report can be read, and no constraint in it is violated | *bus skew* means that the bits of one word arrive too far apart, and a violation shows neither in WNS nor in WHS |

A failed gate ends the board with `SIGNOFF-FAILED` and one line `GATE R3: ...` per problem. The gates run only when the timing is met, and before a re-roll. After the result `TIMING-FAILED` nobody has looked, so let the suite `build-tcl` pass before you load such a bitstream for a first look.

If you rename something that a constraint names, change the constraint and `signoff_gates.tcl` in the same commit. The constraints are in `M2M/common.xdc`, in the files `M2M/MEGA65-R3.xdc` to `MEGA65-R6.xdc` of the boards, and in `CORE/CORE.xdc`, where the ones of your core belong. `python3 run_tests.py build-tcl` finds most forgotten places in seconds: it looks for the names of the constraints and gates in the VHDL files, and it counts the cells of a vector there. Three things it cannot see:

- It does not look into Verilog modules. A path that leads into one of them counts as found, whether the object exists or not.
- A name with a wildcard counts as found if it still finds something else.
- It does not know what Vivado merges or removes.

There only a gate notices the loss. So give each constraint that names something in your Verilog sources a gate. If the suite then says that it cannot count the cells of a name, for example of a register in a Verilog module, add the name with its number to `SIZES` in `CORE/tests/build_scripts/test_build_tcl.py`, for example `{"CORE/i_main/i_x/word_reg[*]": 16}`. [Constraints that match nothing](quartus-to-vivado.md#constraints-that-match-nothing) lists the usual reasons why a constraint finds no object.

The header of `signoff_gates.tcl` says how to add the constraints of your own core, and what to write for a core with one clock and for a core with several. [Changing the core clock](clocks-and-resets.md#changing-the-core-clock) names the other files that have to follow.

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

The two slacks decide the order of the attempts. If an attempt succeeds, `make_release.py` accepts the bitstream without a warning, because it finds `mega65_r3_reroll.txt` next to it.

## When a board misses timing for another reason

After `REROLL-FAILED`, look at the failing path first. If it is the one of this chapter, the design is still right. The next change of the sources usually leads to another placement, so go on working and build again. For every other path, read on.

The re-roll also takes a small setup miss, because one more physical optimization or another placement often closes it. But a bigger miss, a hold miss outside of `hyperram_rx`, or a setup miss that comes back with every build is not placement luck. A re-roll might hide it once, and the next change brings it back. Do not raise `REROLL_MAX_MISS`; look at the failing path. [Phase 9: timing](porting.md#phase-9-timing) has a table of the paths that fail in a port, and what to do about each. These are two of them:

- **Between two unrelated clocks**, with a big negative slack: a clock domain crossing without a synchronizer or without its constraint. Put one of the blocks of the template between the two clocks ([Which block for which signal](clocks-and-resets.md#which-block-for-which-signal)). These blocks have their constraints already. Only a crossing that you have built by hand needs a line in `CORE/CORE.xdc`, a `set_max_delay -datapath_only` for exactly this path ([The constraint of a crossing](clocks-and-resets.md#the-constraint-of-a-crossing)). Do not write a `set_false_path` between two whole clocks: it also switches off the limits of all blocks between them. Vivado's `report_cdc` lists all crossings. Repair them before all other paths, because Vivado makes good paths next to them slower while it tries to satisfy them.
- **Inside `main_clk`:** too much logic between two registers. The report shows the logic levels. Break the chain with a register where the timing of the machine allows it.
