# Bitstreams of all boards with one command

- Kind: tool
- Area: build
- Size: M

## What you get

`cd CORE && ./build_all.sh` builds the firmware and then the bitstreams of R3, R4, R5 and R6 one after another, without the Vivado IDE. `./build_all.sh R3 R6` builds only these boards. The output ends with one line per board, which a person or an agent can judge without reading a Vivado log:

```
RESULT R3 OK WNS=0.345 WHS=0.021 bit=CORE-R3.runs/impl_1/mega65_r3.bit
RESULT R6 TIMING-FAILED WNS=-0.412 WHS=0.018
```

The exit status is 0 only if every board is OK. The script uses the `.xpr` projects as they are, so it builds the same bitstream as the IDE.

## Who needs it

Every core. Four boards take a night, and nobody has to click between them.

## Does your core have it?

```
ls CORE/build_all.sh CORE/build_bitstream.tcl
```

Both files are there if your core has it. C64MEGA65, AExp and gbc4mega65 have their own versions.

## Files

- `CORE/build_all.sh`
- `CORE/build_bitstream.tcl`
- `CORE/signoff_gates.tcl`, which `build_bitstream.tcl` reads in its first lines: see `tool-signoff-gates.md`
- `CORE/reroll_bitstream.tcl`, which `build_all.sh` calls for a board that just misses timing: see `tool-timing-reroll.md`
- `CORE/tests/build_scripts/`

## How to take it over

1. If your core has no build scripts yet, copy `build_all.sh` and `build_bitstream.tcl`. They are new files and contain nothing that belongs to one core. If it has scripts of its own, as the three cores above, keep them and take only the parts that you miss.
2. Take over `tool-signoff-gates.md` in the same step. Without `CORE/signoff_gates.tcl` every build ends at once with `couldn't read file "signoff_gates.tcl"`. The list in that file names objects of the template, and the card says how to fit it to your constraints. If it does not fit, every board ends with `SIGNOFF-FAILED`. In a core without `feature-sdram-framebuffer.md` this happens on R4, R5 and R6 until you remove the block "SDRAM" from the list.
3. Take over `tool-timing-reroll.md` as well, or start the script with `./build_all.sh --no-reroll`. Otherwise a board that just misses timing asks for a script that you do not have.
4. `build_bitstream.tcl` switches on the option `-assert` of the synthesis when a project does not have it, and Vivado then evaluates the assertions of your VHDL files. Some of them are checks for a simulator only and have to be hidden from the synthesis. So take step 3 of `tool-synth-assertions.md` as well, or leave out the part with `ARGS.ASSERT`.
5. `build_all.sh` calls `CORE/make_qasm.sh` and `CORE/m2m-rom/make_rom.sh` and stops if one of them ends with an error. An old `make_rom.sh` ends with status 0 when the assembler is missing, and Vivado then uses the old firmware. Do not replace your `make_rom.sh` by the one of the template, because it may generate files for your core. The cards `fix-qasm-bootstrap.md` and `fix-rom-ceiling-guard.md` say which parts to take.
6. The projects have to be named `CORE/CORE-R3.xpr` and so on, their runs `synth_1` and `impl_1`, and the top entities `mega65_r3` and so on.
7. Add `CORE/build_*.log`, `CORE/build_*.jou` and `CORE/build_all.out` to `.gitignore`.

Vivado has to be on the path (`source <Vivado folder>/settings64.sh`), version 2022.2 or newer.

## Test

`CORE/tests/build_scripts/test_build_all.py` runs the script with a fake Vivado. `CORE/tests/build_scripts/test_build_tcl.py` runs `build_bitstream.tcl` in `tclsh` with stubs for the Vivado commands.

`test_build_tcl.py` looks at all build scripts, projects and constraint files together. It ends with `RESULT: PASS` only in a core that also has `tool-signoff-gates.md`, `tool-timing-reroll.md`, `tool-xpr-strategy.md`, `tool-synth-assertions.md`, `tool-synth-warning-filter.md`, `fix-ascal-lutram-cdc.md`, `fix-hyperram-rx-timing.md`, `fix-paddle-sync.md`, `fix-rtc-cdc.md`, `feature-avm-decrease-rewrite.md` and `feature-sdram-framebuffer.md`. Without one of them it says FAIL, although this change is right. Then look at the cases of this card, `build_ok`, `build_failed` and `build_timing`. The output has the name of each case on a line of its own, and a line with `FAIL` below it for each mistake. They also fail when a gate in your `CORE/signoff_gates.tcl` finds nothing, see step 3 of `tool-signoff-gates.md`.

## Origin

C64MEGA65 (`ded91f58`, `f168da2e`). AExp (`31cb282`) and gbc4mega65 (`5ca090c`) use scripts of the same origin.
