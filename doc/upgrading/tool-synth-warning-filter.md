# The synthesis log without the warnings that are known to be harmless

- Kind: tool
- Area: build
- Size: S

## What goes wrong without it

Vivado prints each message number about 100 times and is silent afterwards. The FIFO macros of Xilinx alone produce more than 100 warnings with the number `Synth 8-7129`, "unconnected port". If your own code has a port that somebody forgot to connect, its warning has the same number, comes later, and never reaches the log.

Four rules in `CORE/m2m-rom/synth_pre.tcl`, the script that Vivado runs before every synthesis, hide groups of harmless messages. Each rule names a number and a text, so the number stays visible for the rest of the design. The rules change what the log shows and not the netlist.

| Message | Only if it contains | Cause |
| --- | --- | --- |
| `Synth 8-7129` | `xpm_memory_base` | the FIFO macro in `M2M/vhdl/memory/axi_fifo.vhd` ties off what it does not use |
| `Synth 8-6014` | `av_pipeline` | the pipelines of the menu overlay copy whole records, and the synthesis removes unused fields |
| `Constraints 18-4570` | `i_hyperram` | 11 registers have `IOB TRUE` and are in a placement block; the `IOB` wins, as it should |
| `Designutils 20-1567` | `common.xdc` | the synthesis ignores a `set_multicycle_path -hold`, and the implementation applies it |

## Who needs it

Every core. The four causes are in the files of M2M.

## Does your core have it?

```
grep -n "set_msg_config" CORE/m2m-rom/synth_pre.tcl
```

No output means no. C64MEGA65 has these rules and one group for its own MiSTer sources.

## Files

- `CORE/m2m-rom/synth_pre.tcl`
- `CORE/tests/build_scripts/test_build_tcl.py` and `CORE/tests/build_scripts/vivado_stub.tcl`

## How to take it over

1. Check that your projects run the script: `grep -c "PreStepTclHook=.*synth_pre.tcl" CORE/CORE-R3.xpr` has to print 1, and the same for the other boards.
2. Copy the rules behind the lines that build the firmware. The firmware has to stay first, and a `make_rom.sh` that fails has to stop the script. If your `make_rom.sh` ends with status 0 after an error, see `fix-rom-ceiling-guard.md` and `fix-qasm-bootstrap.md`.
3. Look for the cause of each rule in your core, and leave out a rule without a cause. For example, the rule for `Constraints 18-4570` needs the lines with `IOB TRUE` in `M2M/common.xdc` and the placement block of the HyperRAM in `M2M/MEGA65-R3.xdc`.
4. Your MiSTer sources probably have warnings of their own about their coding style. Read them once. If they are harmless, add a rule that names the folder of these sources and nothing else; the end of the script shows an example.
5. Compare the log of a build with the rules and one without them. Nothing else than these messages may be missing.

The messages were read in the logs of the C64 core. The four causes are in the template as well, but nobody has seen a log of the template with these rules yet.

## Test

`python3 run_tests.py build-tcl` runs the script in `tclsh` with a stand-in for `set_msg_config`. It checks that a firmware that fails stops the script, that every rule has a number, a text and `-suppress`, and that the script ends in the folder where it started. It does not show what Vivado hides.

`test_build_tcl.py` looks at all build scripts, projects and constraint files together. It ends with `RESULT: PASS` only in a core that also has `tool-build-one-command.md`, `tool-signoff-gates.md`, `tool-timing-reroll.md`, `tool-xpr-strategy.md`, `tool-synth-assertions.md`, `fix-ascal-lutram-cdc.md`, `fix-hyperram-rx-timing.md`, `fix-paddle-sync.md`, `fix-rtc-cdc.md`, `feature-avm-decrease-rewrite.md` and `feature-sdram-framebuffer.md`. Without one of them it says FAIL, although this change is right. Then look at the case of this card, `before_the_synthesis`. The output has the name of each case on a line of its own, and a line with `FAIL` below it for each mistake. It needs nothing but `synth_pre.tcl`.

## Origin

C64MEGA65 (`d96b3dd7`, `8a49a6cf`) by sy2002.
