# Re-roll: another try for a board that just misses timing

- Kind: tool
- Area: build
- Size: M

## What goes wrong without it

Now and then a board misses the hold check of the HyperRAM read path by a few hundredths of a nanosecond, although nothing is wrong with the design. The route of the read strobe depends on the placement, the router cannot repair it, and building again gives exactly the same result.

With the re-roll, `CORE/build_all.sh` places and routes such a board again with other settings, up to 16 times, until it meets timing. It does the same for a board that meets setup and hold and only violates a bus skew constraint. `doc/developers/timing-closure.md` explains the path and why the result is as good as any other bitstream.

## Who needs it

Every core: the path is in `M2M/vhdl/controllers/hyperram/`, and every core has it.

## Does your core have it?

```
ls CORE/reroll_bitstream.tcl
```

C64MEGA65 and AExp have it, gbc4mega65 does not. If the file is there, run this as well:

```
grep -c "BUS-SKEW=" CORE/build_all.sh
```

`0`: you have only the older part. A board that misses nothing but a bus skew constraint is not re-rolled. See step 1.

## Files

- `CORE/reroll_bitstream.tcl`
- `CORE/build_all.sh`, the part from `# Second pass` on
- `doc/developers/timing-closure.md`
- `CORE/tests/build_scripts/`

## How to take it over

1. Take over the build scripts (`tool-build-one-command.md`) and the sign-off gates (`tool-signoff-gates.md`) first. The re-roll calls the gates. If you have the scripts already, compare the lines with `skew` in all three: without them a violated bus skew constraint ends a board for good, although another placement can repair it. Compare the lines with `signoff_pulse_width` as well: they stop a board before the first attempt if its clock is too fast for a part of the FPGA, because no attempt can repair this.
2. Your projects need a strategy that runs the physical optimization after routing (`tool-xpr-strategy.md`). Without its checkpoint, `build_all.sh` answers `not re-rolled: ... is missing or older than this build`.
3. Copy `CORE/reroll_bitstream.tcl`. It contains nothing that belongs to one core: it reads the settings of the first pass from the project.

A miss of more than 0.3 ns, also of a bus skew, is a real timing problem and is not re-rolled. Do not raise this limit to get a bitstream.

## Test

`CORE/tests/build_scripts/test_build_all.py` checks which boards are re-rolled and what the summary says. `CORE/tests/build_scripts/test_build_tcl.py` runs `reroll_bitstream.tcl` in `tclsh` with stubs for the Vivado commands.

`test_build_tcl.py` looks at all build scripts, projects and constraint files together. It ends with `RESULT: PASS` only in a core that also has `tool-build-one-command.md`, `tool-signoff-gates.md`, `tool-xpr-strategy.md`, `tool-synth-assertions.md`, `tool-synth-warning-filter.md`, `fix-ascal-lutram-cdc.md`, `fix-hyperram-rx-timing.md`, `fix-paddle-sync.md`, `fix-rtc-cdc.md`, `feature-avm-decrease-rewrite.md` and `feature-sdram-framebuffer.md`. Without one of them it says FAIL, although this change is right. Then look at the cases of this card, `projects_write_the_checkpoints` and those that begin with `reroll_`. The output has the name of each case on a line of its own, and a line with `FAIL` below it for each mistake. The ones with `reroll_` also fail when a gate in your `CORE/signoff_gates.tcl` finds nothing, see step 3 of `tool-signoff-gates.md`.

## Origin

AExp (`dabdb89`), developed further in C64MEGA65 (`735841fd`, issue 224 there).
