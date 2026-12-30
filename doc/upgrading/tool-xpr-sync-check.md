# Check that the four Vivado projects list the same files

- Kind: tool
- Area: build
- Size: S

## What you get

A script that compares `CORE/CORE-R3.xpr` to `CORE-R6.xpr` in less than a second. It finds:

- a file that was added to one project and forgotten in the others,
- a file that is missing in all of them although a VHDL file uses its package, entity or component,
- a path that does not exist, or that is written with other capital letters than the file, which works on macOS and Windows but not on Linux,
- a file type that makes Vivado crash when it opens the project, and a VHDL file of M2M without the type `VHDL2008`,
- a design source that synthesis does not use, or that somebody has disabled,
- a wrong top unit.

It does not find a file that only Verilog files use and that is missing in all projects. `check_sources.py` does, see `tool-source-check.md`.

## Who needs it

Every core that builds for more than one board, each time a file joins or leaves the design.

## Does your core have it?

```
ls M2M/tools/check_xpr.py CORE/tests/projects/boards.txt
```

## Files

- `M2M/tools/check_xpr.py`, `M2M/tools/cut_entity.py` and `M2M/tools/vhdl_reader.py`
- `M2M/vhdl/tests/stubs/` (the names of the Xilinx components)
- `CORE/tests/projects/boards.txt` (the files that only some boards have), and the entry `vivado-projects` in `suite.json`

## How to take it over

Copy the files. The last two lines of `boards.txt`, below "R3 has no SDRAM", name the files of the SDRAM controller. Remove them if your core does not have `feature-sdram-framebuffer.md`: otherwise the script reports six mistakes, the two files as missing in the projects of R4, R5 and R6, although your core does not need them. If your core has more files that belong to some of the boards only, add a line for each. The submodules have to be checked out, because the script reads every listed file.

A component that comes from an IP core has no source file, and the script reports it. Then add its name to the function `xilinx_components`.

## Test

`python3 M2M/tools/check_xpr.py CORE/tests/projects/boards.txt` needs Python 3 only.

## Origin

New in the template. The Amiga 500 core once needed a commit only to bring its projects of R4 to R6 in line with R3 (`0ca916d`).
