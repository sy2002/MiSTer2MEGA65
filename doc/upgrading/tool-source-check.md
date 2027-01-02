# Every source file of the Vivado projects is read by a simulator

- Kind: tool
- Area: build
- Size: S

## What you get

A script that takes the file lists of `CORE/CORE-R3.xpr` to `CORE-R6.xpr` and lets a simulator read every VHDL, Verilog and SystemVerilog file in them, also those in `M2M/`:

- nvc analyzes all VHDL files of each board and elaborates the complete design, from the board top down to the last FIFO. It finds wrong syntax, names, types and widths in about five seconds for all boards.
- GHDL analyzes the VHDL files, but it does not elaborate them. It takes about half a minute.
- Icarus Verilog reads and elaborates the Verilog files. It also notices when a file that only Verilog files use is missing in the projects.
- Where VHDL uses a Verilog module or the other way round, the names of the ports are compared.
- A Verilog signal at the port of an instance in a generate block is reported if its declaration stands further down in the module, whether the block has the word `generate` around it or not. Vivado makes a new signal out of it, which nothing drives. In the C64 core this kept the D81 drive from working. The same name on the right side of an `assign` is harmless and passes, and so does an element of a vector at a port, such as `late[i]`. Icarus Verilog 12.0, which some Linux systems bring along, does not see such a signal. The script tries it out first. A version like this counts as a missing tool: the script reads no file, and its last line is `RESULT: SKIP` with the version that it has found. Version 14.0 (devel), as in the OSS CAD Suite of December 2026, is tested. A program that does not work at all is a failure and no old version.

Vivado can read a few files that a simulator cannot. Their names are in a list, with the reason. The check fails when a file is not readable and not in the list, and also when a file in the list has become readable. So the list always says what nobody checks.

## Who needs it

Every core. The other checks look at ports and at the files of your core. Without this one, a typing mistake inside of a file of `M2M/` shows up in the synthesis.

## Does your core have it?

```
ls M2M/tools/check_sources.py CORE/tests/projects/unchecked.txt
```

Your core has the check if both files are there.

## Files

- `M2M/tools/check_sources.py`, `M2M/tools/check_xpr.py`, `M2M/tools/cut_entity.py` and `M2M/tools/vhdl_reader.py`
- `M2M/vhdl/tests/stubs/` (stubs of the Xilinx libraries)
- `CORE/tests/projects/unchecked.txt` (the list of exceptions), and the entries `project-vhdl`, `project-vhdl-ghdl` and `project-verilog` in `suite.json`
- `M2M/tools/tests/check_sources/` (the test of the script)

## How to take it over

1. Take `check_xpr.py` first, see `tool-xpr-sync-check.md`. Check out the submodules.
2. Copy the files and run the script once for each tool that you have. The option `--tool` is `nvc`, `ghdl` or `iverilog`.
3. The runner `run_tests.py` has to know the line `RESULT: SKIP` (`grep -c "RESULT: SKIP" run_tests.py`, 0 means no). If yours is older, take the class `Skipped` and the lines that use it, and the option `--no-skip`. An older runner says FAIL in the place of SKIP.
4. The script prints the files with errors. Repair what is a mistake. Put a file that Vivado reads and the simulator does not into `unchecked.txt`: the tool, the path and the reason. A new round can show more files, because the ones that use a broken file could not be read before.

Typical entries: VHDL-87 syntax in old files of a MiSTer core, and `sorry: Unpacked structs not supported` of Icarus Verilog in SystemVerilog files such as the 68000 CPU `fx68k.sv`. If nvc says `formal name must be locally static` about the clock domain crossings in `M2M/vhdl/vdrives.vhd`, do not make an exception: take their port maps from the template, which connect whole vectors.

A Verilog module that VHDL uses with `entity work.<name>` gets integer generics for its parameters. If yours needs another type, declare a component for the module.

Icarus Verilog elaborates a module with the default values of its parameters. So it may report a mistake in a branch that your core never switches on. Put the file into `unchecked.txt` then: in the C64 core this is `c1541_multi.sv`.

If your design opens a file that a build step makes, for example a ROM of your own, add its path to `BUILD_PRODUCTS` in the script. The path starts at the root of the repository, whether the VHDL names the file relative to the working folder of Vivado or relative to the source file. Every other file that the design opens has to exist.

The script refuses a project with a kind of file that it does not know, for example `.xci`, `.coe` or `.mem`, because nobody would check it. An entry in `unchecked.txt` does not help there. If it is right that no simulator reads this kind, add the ending to `NO_SOURCE` in the script.

## Test

```
python3 M2M/tools/check_sources.py CORE/tests/projects/unchecked.txt --tool nvc
```

`test_check_sources.py` tests the script itself with a small repository.

## Origin

New in the template.
