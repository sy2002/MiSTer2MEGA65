# Board tops: is every signal connected on every board?

A new signal between the framework and the core touches six files: `framework.vhd`, `CORE/vhdl/mega65.vhd` and the four board tops `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd`. One forgotten line in one of them is the most frequent mistake in this work. Vivado reports it late and only for the board that is built. If the port is an output or has a default value, VHDL allows to leave it out, and Vivado builds a core with a dead signal.

`check.py` finds these mistakes for all four boards in about 15 seconds. Run it after every change of a port:

```
python3 M2M/vhdl/tests/board_tops/check.py
```

It needs Python 3 and GHDL (`$GHDL`, or `ghdl` on the path). `--without-ghdl` leaves out the last part and answers in a second.

## What it checks

1. **Port maps.** Every instance of an entity in the tops and in `framework.vhd` names every port. Write `=> open` for an output that a board does not use, and a constant for such an input. So the file shows that nobody forgot the port. The generic `G_BOARD` has to name the board of the top. The name of every port of the tops, `framework` and `MEGA65_Core` ends with its direction: `_i`, `_o` or `_io`. The floppy ports `f_*` of `MEGA65_Core` go to the pins of the same name, because a swapped line can make the drive write.
2. **Drivers and readers.** In the tops and in `framework.vhd` every signal has a driver and a reader, and `framework.vhd` reads all its inputs. The tops, `framework.vhd`, `mega65.vhd` and `main.vhd` drive all their outputs, unless the port has a default value: many of these signals are low active, and a forgotten one can start the internal floppy drive or hold a disk drive in reset. Nothing has two drivers. A driver for some of the bits is not enough, and neither is a driver inside of an `if ... generate` that leaves out another branch: a signal that only the branch of R6 drives is dead on R3. If a board has no use for an output, tie it off in its branch. A signal with an initial value needs a driver as well, but one for some of its bits or in some of the branches is enough.
3. **Pins.** Every bit of every port of a top has one pin and an I/O standard in `M2M/MEGA65-R*.xdc`, no pin is used twice, and every port that the constraints name exists, in upper and lower case as written. `M2M/common.xdc` and `CORE/CORE.xdc` belong to the check.
4. **GHDL.** The script cuts the entity declarations out of the real files with `M2M/tools/cut_entity.py`, gives them empty bodies, and lets GHDL analyze the four tops. Then it takes the real `framework.vhd`, with empty bodies for the entities inside of it, and GHDL elaborates the four tops with it. This finds wrong names, types and widths, also the widths of assignments.

The exceptions, for example pins that no board uses, are in the lists at the beginning of the script. `test_check.py` tests the script itself with a small design; add a case there when you change the script.

## What it does not check

- **The right signal at the wrong place.** Two swapped ports of the same type (apart from the floppy ports), a wrong level, a missing term in a reset, a missing `not`, or a vector that runs the other way (`0 to 7` instead of `7 downto 0`) look correct to the script.
- **`=> open` on one board only.** The script takes it as your decision.
- **Input pins that no top reads.** There are 10 to 15 on each board, for example the unused lines of the SD cards. If you add an input pin and forget to use it, nothing complains.
- **Pins and cells that do not exist.** The script does not know the package of the FPGA, and it does not check the names of cells and nets in the constraints. The build does (`CORE/signoff_gates.tcl`).
- **What it cannot read.** Statements and modules that the script does not know, for example a Verilog module without a component declaration, count as a driver and as a reader.
- **Conditions of generate statements.** Two drivers in different generate statements are not compared, and a signal with drivers in several of them counts as driven, because the script does not evaluate the conditions. So it does not notice a driver in one statement whose reader is in another one for the other boards. An `if ... generate` inside of another branch or of a `for ... generate` counts as if it were always on.
- **Bits and branches together.** The script looks for bits that nothing drives in any branch, and for branches in which nothing drives the signal at all. It does not find bits that only one branch drives, if the other bits have a driver outside of the statement or in the other branch.
- **Indices that are no plain numbers.** With `(i)` or `(C_BIT)` the script finds neither a bit without a driver nor a second driver. The same is true for the fields of a record. A `for ... generate` that drives a whole signal in each of its steps counts as one driver.
- **A signal that only reads itself,** for example a counter that nothing else looks at.
- **A component declaration of `MEGA65_Core` or `framework`.** Write `entity work.<name>`: behind a component declaration the script does not see a forgotten port.
- **The rest of `mega65.vhd` and `main.vhd`.** Only their outputs and second drivers are checked here. The types and widths are checked by `CORE/vhdl/tests/static`.
- **The entities below `framework.vhd`.** They are only declarations here. The suite `project-vhdl` reads their bodies.
- **Timing.** The script does not replace a synthesis.
