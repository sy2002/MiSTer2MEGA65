# All VHDL of the core is checked in seconds, without Vivado

- Kind: tool
- Area: build
- Size: S

## What you get

A script that analyzes every VHDL file of your core in the right order with nvc or GHDL and elaborates `config.vhd` and `MEGA65_Core`. It takes seconds. It finds wrong names, types and widths, forgotten inputs, a table `OPTM_GROUPS` that does not have `OPTM_SIZE` entries, and an assertion that stops the build, for example because the frame buffer of the HDMI scaler is too big. It does not count the lines of `OPTM_ITEMS`. Vivado needs minutes for the same answer.

Use nvc if you can. With GHDL the check finds neither a wrong width in an assignment nor an assertion, and it says so.

## Who needs it

Every core. Run it before each synthesis.

Some old files of MiSTer cores are not standard VHDL, for example `T65` and a few memories of the C64. Vivado reads them and the simulators do not. A core with such files can only list the files that do not depend on them, or elaborate only `config`.

## Does your core have it?

```
ls M2M/tools/check_vhdl.py CORE/vhdl/tests/static/files.txt CORE/sim/run_nvc_chain.sh
```

The first two files are this tool. The third one is the script of the Amiga 500 core from which the tool comes: it does the same with nvc, and its list of files is inside of the script. A core with this script has the check. The tool adds GHDL and the elaboration of `MEGA65_Core`.

## Files

- `M2M/tools/check_vhdl.py`
- `CORE/vhdl/tests/static/files.txt` (the list of files) and `suite.json`
- `M2M/vhdl/tests/stubs/` (stubs of the Xilinx libraries)

## How to take it over

Copy the files. Then write the list for your core into `files.txt`: first the packages, then the files of M2M that your core instantiates, then the files below `CORE/vhdl`, each one after the files that it uses. The script tells you which file of `CORE/vhdl` is missing in the list.

A core with virtual drives has `M2M/vhdl/vdrives.vhd` in its list. nvc cannot read the version of M2M V2.0.0 and V2.0.1: `formal name must be locally static`. Take its port maps from the template, which connect whole vectors (step 5 of `tool-fullsystem-sim.md`), or run the script with `--tool ghdl`.

Verilog modules are not in the list. An instance through a VHDL component needs no source. If a file instantiates a Verilog module with `entity work.<name>`, declare a component for it. The line `elaborate MEGA65_Core` can stay: the simulators elaborate a component without an entity as an empty box.

## Test

`python3 M2M/tools/check_vhdl.py CORE/vhdl/tests/static/files.txt` needs Python 3 and nvc or GHDL. `--tool ghdl` or `--tool nvc` selects one of them.

## Origin

The Amiga 500 core (AExp), `CORE/sim/run_nvc_chain.sh` (sy2002), with the stubs of C64MEGA65.
