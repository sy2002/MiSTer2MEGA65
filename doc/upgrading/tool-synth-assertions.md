# The synthesis evaluates the assertions of the VHDL

- Kind: tool
- Area: build
- Size: S

## What goes wrong without it

Some mistakes are found only by an assertion in the VHDL: a frame buffer that grows into the memory of the core, HDMI modes in the wrong order, a crop window that ends outside of the picture, sync pulses without a width, bus widths that do not fit together. The template has assertions with `severity failure` for all of them. But Vivado ignores every assertion unless the synthesis runs with the option `-assert`, and builds a bitstream that cannot work.

With this change all four projects have the option, and `CORE/build_bitstream.tcl` switches it on if a project does not. The synthesis then stops with the message of the assertion.

## Who needs it

Every core that has taken over one of these assertions, for example with `feature-framebuffer-budget-assert.md`, `feature-crop-window.md` or `feature-hdmi-mode-table.md`.

## Does your core have it?

```
grep -c '<Option Id="Assert">1</Option>' CORE/CORE-R3.xpr CORE/CORE-R4.xpr CORE/CORE-R5.xpr CORE/CORE-R6.xpr
grep -n "ARGS.ASSERT" CORE/build_bitstream.tcl
```

You have it if the first command prints a 1 for each project and the second one finds a line. With only one of the two, a part of your builds ignores the assertions.

## Files

- `CORE/CORE-R3.xpr` to `CORE/CORE-R6.xpr`: one line each
- `CORE/build_bitstream.tcl`: the part that reads `STEPS.SYNTH_DESIGN.ARGS.ASSERT`
- `M2M/vhdl/controllers/SDRAM/sdram.vhd` and `avm_arbit.vhd`, `avm_decrease.vhd`, `avm_cache.vhd`, `avm_increase.vhd` and `avm_pause.vhd` in `M2M/vhdl/memory/`: assertions over signals, now hidden from the synthesis
- `CORE/tests/build_scripts/test_build_tcl.py` and `CORE/tests/build_scripts/vivado_stub.tcl`

## How to take it over

1. In each project, find the step `synth_design` of the run `synth_1` and add the line with `Assert`. Copy it exactly, because Vivado can crash when it opens a project with a word that it does not know:

```
        <Step Id="synth_design" PreStepTclHook="$PPRDIR/m2m-rom/synth_pre.tcl">
          <Option Id="FlattenHierarchy">1</Option>
          <Option Id="Assert">1</Option>
        </Step>
```

2. Copy the part with `ARGS.ASSERT` into your `build_bitstream.tcl`, between `open_project` and `reset_run`. It is for a project that has lost the option. It does nothing if the option is on, because Vivado writes a property into the project file at once.
3. Vivado promises to evaluate assertions about constants only. An assertion over signals is a check for the simulator, and the synthesis must not see it. In the files of the template there are 19, in the six VHDL files named above. A core without `feature-avm-decrease-rewrite.md`, `feature-sdram-framebuffer.md` and `fix-avm-increase-rewrite.md` has only four of them: two in `avm_arbit.vhd` and one each in `avm_cache.vhd` and `avm_pause.vhd`. No project of the template lists `avm_cache.vhd`, `avm_increase.vhd` and `avm_pause.vhd`, but a core with a cache in front of the HyperRAM does. Put `-- synthesis translate_off` in front of each and `-- synthesis translate_on` behind it. In `avm_arbit.vhd` one of them is the only statement of a `when others` branch, so a `null;` follows it. The last two in `avm_increase.vhd` are in two processes that do nothing else, so the processes are hidden as a whole. The simulators go on checking all of them.
4. Do the same in the VHDL files of your own core and of its MiSTer sources. The test finds the places. If a file belongs to a submodule and you cannot change it, look at the assertion, and write the path of the file into `REVIEWED_ASSERTIONS` in `test_build_tcl.py`.
5. The first build may stop at an assertion that nobody has ever seen. Read its message before you switch the option off again.

Nobody has built the template with this option yet. The line in the project comes from public projects that Vivado 2021.2, 2022.2, 2024.1 and 2025.1 have written, and the property from a public build script. To try it, set `C_HMAP_DEMO` in `CORE/vhdl/globals.vhd` to `x"00FF"`: the synthesis for R3 has to stop with the message about the frame buffer, and the one for R6 has to go on.

## Test

`python3 run_tests.py build-tcl`. It runs `build_bitstream.tcl` with a project that has the option and with one that does not, looks for the line in the four projects, and searches all VHDL files of the projects and of `M2M/vhdl` for assertions over signals that are not hidden.

`test_build_tcl.py` looks at all build scripts, projects and constraint files together. It ends with `RESULT: PASS` only in a core that also has `tool-build-one-command.md`, `tool-signoff-gates.md`, `tool-timing-reroll.md`, `tool-xpr-strategy.md`, `tool-synth-warning-filter.md`, `fix-ascal-lutram-cdc.md`, `fix-hyperram-rx-timing.md`, `fix-paddle-sync.md`, `fix-rtc-cdc.md`, `feature-avm-decrease-rewrite.md` and `feature-sdram-framebuffer.md`. Without one of them it says FAIL, although this change is right. Then look at the cases of this card, `build_assertions`, `projects_evaluate_assertions` and `assertions_over_signals`. The output has the name of each case on a line of its own, and a line with `FAIL` below it for each mistake. The first one also fails when a gate in your `CORE/signoff_gates.tcl` finds nothing, see step 3 of `tool-signoff-gates.md`. The last one also counts the hidden assertions in `avm_decrease.vhd` and `sdram.vhd` of the template: its messages about these two files belong to the two feature cards.

## Origin

New in the template. The assertion about the frame buffer, which needs the option first, comes from C64MEGA65 (`ba886b45`).
