# Testing without hardware

You changed something in a core that was made from this template, or in the template itself, and you want to know whether it still works. A real answer needs two things that you may not have: Vivado, the software of Xilinx that turns the design into a bitstream, the file that configures the FPGA, and a MEGA65. This chapter shows how far you get without them: the one command that runs all tests, the kinds of tests that exist, how to choose the right one for a change, what a pass proves and what it does not, and how to write a new test.

## The short answer

Run this in the root of the repository:

```
python3 run_tests.py gate
```

A *suite* is a test program that ends with one result. The *gate* is the group of suites that every change should pass. The command runs them one after the other and prints one line for each:

```
make-rom              PASS   77.7 s
bank-depth            PASS   24.6 s
stack-room            PASS   46.1 s
...
framebuffer_budget    PASS    3.3 s
core-vhdl             PASS    1.0 s
119 passed, 0 failed, 0 skipped
```

This takes a quarter of an hour or more. Many tools that run commands for an agent stop a command after ten minutes. So start the gate in the background and look at the log later:

```
( nohup python3 run_tests.py gate > /tmp/gate.log 2>&1 & )
```

You can also run less, or more:

| Command | What it does |
| --- | --- |
| `python3 run_tests.py --list` | runs nothing and shows every suite: its name, its groups, what it checks, its folder, and the tools that are missing on this computer |
| `python3 run_tests.py vdrives board-tops` | runs single suites |
| `python3 run_tests.py long` | runs the group of the suites that take longer than about a minute each, that repeat a suite of the gate with a second simulator, or that belong to the [simulation of the whole Shell](#the-whole-shell-in-a-simulation), and of a few short ones about special cases; an error with status 2 if no suite is in this group |
| `python3 run_tests.py all` | runs everything |
| `python3 run_tests.py --no-skip gate` | a suite that cannot run on this computer counts as failed and not as skipped |

The list grows with the template and with your core, so `--list` is the place to look up what exists, and not this chapter.

When a suite fails, you see the reason and the last lines of its output. The MEGA65 exists in four board revisions, R3 to R6, and each has a Vivado project of its own. Here the file `vdrives.vhd` was removed from the project of R5:

```
firmware-carry  PASS    0.2 s
vivado-projects FAIL    0.9 s  1 error, the first one: M2M/vhdl/vdrives.vhd is missing in CORE-R5.xpr
    | CORE-R3.xpr: 110 files
    | CORE-R4.xpr: 111 files
    | CORE-R5.xpr: 110 files
    | CORE-R6.xpr: 111 files
    |    M2M/vhdl/vdrives.vhd is missing in CORE-R5.xpr
    | RESULT: FAIL 1 error, the first one: M2M/vhdl/vdrives.vhd is missing in CORE-R5.xpr
    full output: /tmp/m2m-tests-1erfi63f/vivado-projects.log
1 passed, 1 failed, 0 skipped
```

The file behind `full output:` holds everything that the suite printed. The runner keeps these files only if something failed.

A script or an agent reads the exit status of the command:

| Status | Meaning |
| --- | --- |
| 0 | at least one suite passed, and none failed |
| 1 | a suite failed |
| 2 | nothing ran: a name is wrong, a `suite.json` is wrong, or every selected suite was skipped because a tool is missing or too old |

**Status 0 does not mean that every suite ran.** A suite whose tools are missing is skipped, and the run still ends with status 0 if the others passed. Read the number in front of `skipped` before you write "the gate passed" anywhere. On a computer that has to run everything, start the gate with `--no-skip`: then the status is 1 if a tool is missing.

**A green gate does not mean that every file was tested.** The simulators read every VHDL and Verilog file of the Vivado projects, but the suites do not execute all of them, and of some files they execute only a part. The first table shows what is executed, with a check of the result. Look for the name of your file; what the parts are is in [Architecture](architecture.md).

| Part | What is executed, and the result is checked |
| --- | --- |
| the firmware in `M2M/rom/` | the complete firmware with your `config.vhd` on the VHDL of QNICE, together with `qnice_wrapper.vhd` and `vdrives.vhd`, but with a model of the SD card: its start in the gate, and in the group `long` the menu, the file browser, the drives and the settings. The complete firmware once more in the QNICE emulator, with models of the devices that the menu, the drives and the loader use, also warning windows, remembered files and help pages. Many single routines |
| QNICE | its CPU with the memories, and `qnice.vhd`, `qnice_mmio.vhd` and `sdmux.vhd` around it, with three small programs: one for the bits of the menu, one for the HDMI filters, and one that prints texts of the string ROM. In `qnice_wrapper.vhd` the selection of the devices, the device with the facts about drives and ROMs, the string ROM, and the way of the filter tables to the port of the scaler. `qnice_csr.vhd` |
| the virtual drives | `vdrives.vhd`: the mount events, the transfer of the blocks and the write-back cache, and with `reset_manager.vhd` behind it a press of the reset button while a drive has unsaved data |
| the memory | the blocks `avm_cache.vhd`, `avm_decrease.vhd`, `avm_increase.vhd` with `axi_fifo_small.vhd`, `avm_fifo.vhd` with `axi_fifo.vhd`, `avm_arbit.vhd` and `avm_arbit_general.vhd`. The RAMs with two ports, `2port2clk_ram.vhd`, `2port2clk_ram_byteenable.vhd` and `tdp_ram.vhd`, as parts of other benches. The way of QNICE to the HyperRAM with resets at many moments, in `qnice2hyperram.vhd` also with random instructions on the real CPU, and in `hyperram_mount_buffer.vhd`. The HyperRAM controller `hyperram_ctrl.vhd` with `hyperram_config.vhd` and `hyperram_errata.vhd`, in front of a model of the chip. The SDRAM controller `sdram.vhd`, also in front of a model of its chip, alone and behind the scaler. In `framework.vhd` and the four board tops, who gets which memory |
| the picture on HDMI | its way from the ports of `framework.vhd` through `av_pipeline.vhd`, `crop.vhd` and `digital_pipeline.vhd` to the scaler: the timing of each mode, the place of the picture, the zoom window, the audio clock, and the genlock of the raw modes in `hdmi_genlock.vhd` and `hdmi_genlock_ref.vhd`. The measurement for flicker-free, `hdmi_flicker_free.vhd`, in a loop with a core that has two clocks. The scaler `ascal.vhd` with small pictures, with and without interlace, and with a reset in the middle of a write, but not its filters. The reset of `video_out_clock.vhd` and the choice of its tables |
| the picture on VGA | `analog_pipeline.vhd` with the position (`analog_positioner.vhd`), the edges (`analog_overscan.vhd`) and the sync reshaper (`vga_sync_reshaper.vhd`), and `scandoubler.v` with `video_mixer.sv`, `hq2x.sv` and `video_freezer.sv` |
| the menu on the screen | `video_overlay.vhd`, `vga_osm.vhd` and `vga_recover_counters.vhd` |
| the inputs and the resets | `m2m_keyb.vhd` with the three files behind it that read the keyboard (`mega65kbd_to_matrix.vhdl`, `matrix_to_keynum.vhdl` and `kb_matrix_ram.vhdl`), `mouse_input.vhdl`, `debouncer.vhd`, `amiga_mouse.vhd`, `cdc_stable.vhd` and `reset_manager.vhd` with `debounce.vhd`, and the way of the joystick lines and the paddle values through `framework.vhd` |
| the real-time clock | `rtc_controller.vhd` and `rtc_master.vhd` with a model of the clock chips, and the way of the date and time through `framework.vhd` |
| the sound | `audio_volume.vhd` with volume and stereo mix, and in the group `long` `audio_out.v` with `iir_filter.v` |
| your core and the scripts | in `CORE/vhdl/config.vhd` the menu tables and `RESET_KEEP`, as the firmware reads them. In `mega65.vhd` what its outputs do for each line of the menu, and with `clk.vhd` the two clocks that follow HDMI. As long as the demo core is there, its picture through `main.vhd`, and its ROM in `demo_rom.vhd`. `CORE/build_all.sh`, the Tcl scripts next to it and `make_release.py` |

The gate looks less closely at everything else:

| Depth | Which files |
| --- | --- |
| compiled, but not executed | all other VHDL and Verilog files of the Vivado projects: the composite sync `csync.sv`, the HDMI encoder, the parts of the HyperRAM controller at the pins, the SD card controller of QNICE, the I2C bus, the rest of `framework.vhd` and of the four board tops, and the machine that you put in the place of the demo core. The suite `project-vhdl` even puts the complete design of each board together |
| only compared with the VHDL | the names in the constraint files, and the pins |

If you change a file that is only compiled, the gate finds a wrong name, type or width in it, but it says nothing about what your change does. Only a build and a MEGA65 can judge that, or a test that you write.

Before every commit that changes code, run the suites that cover your change; the table "You changed X, run Y" below names them. Run the whole gate before you hand work over: before a push, before somebody starts Vivado, and before you say that something is done. A change can break something that you did not think of, and a build takes much longer than the gate and finds the same mistake later. The Amiga core works the same way with a script of its own, `AExp: CORE/sim/run_all.sh`: it takes about 6 minutes and has to pass before every synthesis.

## What each stage can tell you

A change passes four stages on its way to the user, and each one finds mistakes that the stage before it cannot see:

| Stage | What it needs | What a pass means |
| --- | --- | --- |
| Read the sources | Python | names, lists, numbers and connections fit together |
| Run the code | a simulator for the VHDL, an emulator for the firmware | the code does what its author meant |
| Build the bitstream | Vivado | the design fits into the FPGA and is fast enough |
| Use it | a MEGA65 | it works |

The test runner covers the first two stages. In the files that they reach, they find a forgotten connection, a wrong name or a wrong idea about a corner case within seconds or minutes. But a design that passed them all has not been built yet, and a design that was built has not run yet.

So say in every report and every commit message which stage a change has reached: "simulated, not synthesized", "built for R3 and R6, timing met, not tested on hardware", "tested on an R6". Synthesis is the first part of a Vivado build, in which Vivado translates the VHDL into the logic cells of the FPGA. "Timing met" means that Vivado found no path in the design that is too slow for its clock. The reader of your report decides with these words whether to rely on the change.

## The tools

A *bench*, short for test bench, is a program around a piece of a hardware design. It takes the place of the world outside: it drives the inputs, lets the clock run and checks the outputs. A *simulator* is the program that executes the design together with its bench.

| Tool | What the tests use it for | Known to work | Name in `needs` |
| --- | --- | --- | --- |
| Python 3 | the test runner and all checkers; the standard library is enough | 3.9 | none, it is always needed |
| [GHDL](https://github.com/ghdl/ghdl) | simulator for VHDL, runs most benches | 5.1.1 | `ghdl` |
| [nvc](https://github.com/nickg/nvc) | a second simulator for VHDL, faster and in some points stricter. The simulation of the whole Shell, the benches of the SDRAM and nearly all benches of the picture run only with nvc | 1.21.0 | `nvc` |
| [Icarus Verilog](https://github.com/steveicarus/iverilog) (`iverilog` and `vvp`) | simulator for Verilog, the other hardware language, which many MiSTer cores use. The suites `scandoubler`, `analog-pins`, `demo-vga-pins`, `project-verilog`, `check-sources-verilog` and `audio_out` need it, and so do the benches that you write for the Verilog files of your core | 14.0 (devel) | `iverilog` |
| QNICE assembler and emulator | tests of the firmware | the ones in `M2M/QNICE` | `qnice` |
| a C compiler, `cc` or `gcc` | builds the QNICE tools; its preprocessor also handles the `#include` lines of the firmware | any | `cc` |
| `tclsh` | runs the build scripts of Vivado without Vivado | 8.5 | `tclsh` |

GHDL has release archives for Linux, macOS and Windows. For nvc, look at its release page and into the package manager of your system. Icarus Verilog is part of the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build). Do not take version 12.0, the package of Ubuntu 24.04: it does not notice that a signal is used above its declaration. `project-verilog` and `check-sources-verilog` try this out first, and with such a version they are skipped. If a bench fails in a strange way with another version of a tool, suspect the version first. The suites are written for macOS and Linux: they are `bash` and Python scripts that avoid commands whose options differ between the two. On Windows they need a Linux environment such as WSL, because the runner stops a suite with functions that Python has only on Unix systems.

QNICE is the small processor system inside of the template that runs the menu; the section about the firmware tests below says more. Its tools are not in git, because a program that was compiled on one computer does not run on every other. Build them once per clone (you need a C compiler and Perl):

```
CORE/make_qasm.sh
( cd M2M/QNICE/emulator && bash make.bash )
```

The runner looks for `ghdl` and `nvc` in the `PATH`. If yours are somewhere else, or if you have several versions, put the full names of the programs into the environment variables `GHDL` and `NVC`. The runner hands both to the suites.

The runner skips a suite whose tool is missing, and both the run and `--list` say why:

```
qnice-devices SKIP         missing: ghdl
```

A suite can also find out by itself that a tool is too old for it. This shows only in a run and not in `--list`, and the reason stands in the same place: `found Icarus Verilog version 12.0 (stable) (v12_0), but the check needs one that warns about a signal above its declaration.`

Some tests are there twice, once for each simulator: `core-vhdl` runs with nvc and belongs to the gate, and `core-vhdl-ghdl` does the same with GHDL. The versions for GHDL are in the group `long`, because they repeat the work and some of them find less. So install both simulators if you want the full check. On a computer with GHDL alone the gate skips the suites for nvc, and you see it. Then run the other versions by name: `python3 run_tests.py core-vhdl-ghdl project-vhdl-ghdl vdrives-ghdl vhdl-stubs-ghdl check-vhdl-ghdl check-sources-ghdl`. The other suites for nvc have no such version. These are the `sim-...` suites, the ones for the SDRAM, nearly all for the picture on HDMI and VGA and for the menu on the screen, and the ones in `CORE/vhdl/tests/` except `core-vhdl`, for example `framebuffer_budget`. So without nvc no suite executes the scaler, the SDRAM controller or the drawing of the menu.

## What a suite is

A suite is a folder with a test in it and a file `suite.json` that describes the test. This is the first entry of `CORE/tests/projects/suite.json`:

```json
{
  "name": "vivado-projects",
  "about": "The Vivado projects of all boards list the same files, and nothing is missing in them",
  "groups": ["gate"],
  "needs": [],
  "run": "python3 ../../../M2M/tools/check_xpr.py boards.txt",
  "timeout": 60
}
```

| Key | Meaning |
| --- | --- |
| `name` | what you type to run it: letters, digits, `-`, `_` and `.`, and unique in the repository |
| `about` | one line for `--list` |
| `groups` | `gate` for a suite of up to about a minute that every change should pass, `long` for the rest. A few suites of the gate take longer, `scandoubler` up to four minutes |
| `needs` | the tools from the table above without which the suite is skipped |
| `run` | a shell command, started in the folder of this file |
| `timeout` | seconds after which the runner stops the suite and counts it as failed |

All six keys are required. If one is missing or misspelled, the whole run stops with status 2, because a suite that silently does not run is worse than no suite. A folder with several suites holds a list of such objects in brackets, as this file does.

The runner searches the folders `M2M/` and `CORE/` for these files. A new suite is found without any change elsewhere, and a suite that you delete is gone.

A suite and the runner have a contract:

- The last line of the output is exactly `RESULT: PASS`, and the exit status is 0. Everything else is a failure, except the `SKIP` of the next point: another last line, `RESULT: PASS` with another status, no answer before the timeout. A suite that finds a mistake ends with `RESULT: FAIL` and the reason, which the runner repeats in its own line. The rule is strict because a test program that crashes in the middle often leaves a friendly text behind.
- A suite that cannot do its work on this computer, for example because a tool is too old, ends with `RESULT: SKIP`, a reason and the status 2. It must not pass, because a suite that has checked nothing would look like one that has found nothing.
- It works in a temporary folder and leaves no tracked file changed, so you can run it with uncommitted work in your tree.
- It starts no program that stays behind. The runner stops whatever is left.
- It needs no desktop, and it leaves the clipboard of the user alone. `CORE/m2m-rom/make_rom.sh`, which builds the firmware, copies its result into the clipboard if there is one. So the runner puts two scripts that do nothing in the place of the clipboard programs.

For a failed suite the runner prints only the last lines, and for a passed one nothing. To see everything, go into the folder of the suite and start the command behind `run` yourself.

## The kinds of tests

The following sections show one example of each kind. When you write a test of your own, take the cheapest kind that can see the mistake: a script that reads the sources before a bench, a test of one routine before a scenario of the whole Shell, and a bench of one entity before a bench of the whole core.

A few words of VHDL are needed from here on. An *entity* is a block of hardware with a name and a list of *ports*, its inputs and outputs. A design uses an entity by making an *instance* of it, and the *port map* of the instance connects the ports with the signals around it.

### Checks that only read the sources

Many mistakes are visible in the text of the files. A script finds them in a second, and it needs neither a simulator nor an emulator. Three examples:

**The Vivado projects** (`vivado-projects`). Each of the four projects, `CORE/CORE-R3.xpr` to `CORE/CORE-R6.xpr`, has its own list of files. If you add a file to one project and forget the others, your own board builds and the others do not, and nobody notices before somebody builds them. `M2M/tools/check_xpr.py` compares the four lists. It also reports a file that does not exist, a file type that Vivado does not know, and an entity that the design uses although no listed file contains it. The few files that belong to some boards only are in `CORE/tests/projects/boards.txt`.

**The carry of 32-bit additions in the firmware** (`firmware-carry`). QNICE calculates with 16-bit numbers. A 32-bit addition takes two instructions, `ADD` for the low words and `ADDC` for the high words, and the carry flag connects them. Another `ADD` between the two overwrites the flag:

```
                ADD     512, @R0                ; low word of the position
                MOVE    HIGH_WORDS, R1
                ADD     R7, R1                  ; address of the high word
                ADDC    0, @R1                  ; high word
```

The third line calculates an address and destroys the carry of the first one. The code works until a file is larger than 64 KB, so an ordinary test with a small file passes. `M2M/tools/check_firmware.py` finds it in the text:

```
carry.asm:4: ADDC 0, @R1
    The carry comes from line 3: ADD R7, R1
1 files, 1 instructions that use the carry
RESULT: FAIL 1 of them do not get the right carry
```

**The pixel clocks of HDMI** (`mmcm-tables`). The clock generator for HDMI is an MMCM, a block of the FPGA whose output frequency is set with registers. `M2M/vhdl/controllers/HDMI/video_out_clock.vhd` holds one table of 23 register values for each pixel clock. Nobody sees a wrong digit in such a table by reading it. `python3 M2M/tools/mmcm_tables.py check` calculates every table again from the parameters in the comment above it, and it calculates from the table which clock comes out:

```
table  M        D  O0      O1  pixel clock
000    31.500   5  5.000   25  25.200000 MHz   ok
001    47.250   5  7.000   35  27.000000 MHz   ok
...
```

The three have one thing in common: the script knows the rule from somewhere else than the file that it checks. It compares four lists with each other, it knows how the carry works, it calculates a table. A script that only searches for a line of text proves that the line is there, and no more.

The suite `menu-rules` belongs to this kind as well. It compares the lines of your menu with everything that depends on their number, their order and their width: the constants `C_MENU_*` that have the text of their line in a comment, the settings file, the drives, the window and the memory ([The menu checker](menu.md#the-menu-checker)).

### The static chain: does the VHDL of the core fit together?

A simulator reads VHDL in two steps before it executes anything. It *analyzes* each file: is the syntax right, does every name exist, do the types fit? Then it *elaborates* the design: it puts all instances together from the top down, and now the width of every vector is a number that can be checked. Both steps together take a few seconds for all files of a core, while Vivado needs minutes to report the first wrong name.

The suite `core-vhdl` does this for your core. Without the runner the command is:

```
python3 M2M/tools/check_vhdl.py CORE/vhdl/tests/static/files.txt
```

`files.txt` names the files in the order of their dependencies, because a simulator has to know a package or an entity before a file that uses it. It ends with the units to elaborate:

```
# The demo core: delete these lines together with the instance of democore in main.vhd
M2M/vhdl/democore/vga_controller.vhd
...
# The core
CORE/vhdl/config.vhd
CORE/vhdl/keyboard.vhd
CORE/vhdl/clk.vhd
CORE/vhdl/demo_rom.vhd
CORE/vhdl/main.vhd
CORE/vhdl/mega65.vhd

# Units to elaborate. This checks widths, that OPTM_GROUPS in config.vhd has OPTM_SIZE entries, and the
# assertions. R3 is here as well, because the frame buffer of the scaler is in the HyperRAM there.
elaborate config
elaborate MEGA65_Core G_BOARD=MEGA65_R3
elaborate MEGA65_Core G_BOARD=MEGA65_R6
```

`CORE/vhdl/config.vhd` describes the menu of the core. Its table `OPTM_GROUPS` needs one entry for each menu line, and `OPTM_SIZE` is the number of lines. A table that is too short or too long is an error, so this check finds a frequent mistake of a menu edit. It does not count the lines of the menu text `OPTM_ITEMS`, which is one long string for VHDL. The suite `menu-rules` does.

After the elaboration the check starts each unit for a moment, without letting any time pass. This evaluates the *assertions*, conditions in the VHDL that have to be true. One with `severity failure` stops a build with Vivado, so it fails the check, with its message, its file and its line. An example is a picture that is so large that the frame buffer of the HDMI scaler reaches into the memory of the core on R3.

**This is the first test that a new core needs.** The start of a port is the time in which `main.vhd`, `clk.vhd`, `keyboard.vhd` and `mega65.vhd` change every hour and nothing runs yet, so there is no behavior to test, but there are many names, types and widths to get wrong. Keep `files.txt` in step with your files from the first day. The check fails when a VHDL file below `CORE/vhdl` is not in the list, so you cannot forget one.

Two limits:

- **Verilog is invisible here.** GHDL and nvc read VHDL only. If your VHDL uses a Verilog module of a MiSTer core, declare a VHDL `component` for it and instantiate the component. The simulator then checks your port map against this declaration, but not the declaration against the Verilog file. Vivado also accepts `entity work.<name>` for a Verilog module. The check does not: it looks for a VHDL entity with this name and stops with `not found in library`.
- **GHDL checks less than nvc.** The suite `core-vhdl-ghdl` notices neither a wrong width in an assignment nor a false assertion.

### Every file of the Vivado projects

`core-vhdl` answers in a second, but it only knows the files in its list. `M2M/tools/check_sources.py` takes the lists of the Vivado projects, so it reads every file that Vivado gets, also those of `M2M/`:

| Suite | What it does |
| --- | --- |
| `project-vhdl` | nvc analyzes all VHDL files of each board and elaborates the complete design, from the board top down. It does not evaluate assertions. Five seconds |
| `project-vhdl-ghdl` | GHDL analyzes the same files. It finds less and takes half a minute, so it is not in the gate |
| `project-verilog` | Icarus Verilog reads all Verilog files. It also notices a file that is missing in the projects, and a signal at the port of an instance in a `generate` block that is declared further down in the module. Vivado loses such a signal, see [From Quartus to Vivado](quartus-to-vivado.md#a-name-used-in-an-instance-before-its-declaration). With a version of Icarus Verilog that does not see it, the suite is skipped |

Where VHDL uses a Verilog module or the other way round, the names of the ports are compared, and `entity work.<name>` works for a Verilog module as well.

Vivado reads a few files that a simulator does not accept. They are in `CORE/tests/projects/unchecked.txt`, with the reason. So is a Verilog file with a mistake in a part that the core has switched off, because Icarus Verilog reads each module with the default values of its parameters. The check fails if such a file is missing in the list, and also if a file in the list has become readable. So the list always says exactly which files nobody checks. A MiSTer core often has some of them.

### The wiring of the four board tops

There is one top file for each board, `M2M/vhdl/top_mega65-r3.vhd` to `M2M/vhdl/top_mega65-r6.vhd`. It describes the pins of that board and connects two blocks: `framework.vhd` from `M2M/vhdl`, with everything that belongs to the board, and your core, the entity `MEGA65_Core` in `CORE/vhdl/mega65.vhd`. A new signal between the two therefore has to be written into six files.

One forgotten line is easy to make and expensive to find. If the port is an output, or an input with a default value, VHDL allows you to leave it out. Vivado then builds a bitstream in which the signal is dead. At best it prints a warning somewhere in a long log, and only for the board that you build.

The suite `board-tops` finds it for all four boards. In this example the line `main_drive_led_o => main_drive_led` was removed from the top of R4:

```
port maps, drivers and readers
   top_mega65-r4.vhd: CORE does not connect main_drive_led_o of mega65_core (write "=> open" if that is right)
   top_mega65-r4.vhd: nothing drives the signal main_drive_led
   184 ports of framework, 165 ports of MEGA65_Core
...
RESULT: FAIL 2 errors, the first one: top_mega65-r4.vhd: CORE does not connect main_drive_led_o of mega65_core (write "=> open" if that is right)
```

The check demands more than VHDL does: every instance in the tops and in `framework.vhd` names every port, and a port that is not used is connected to `open`. So the file itself shows whether somebody decided to leave a port unused or forgot it. The check also compares the ports of each top with the pins in the constraint files, the `.xdc` files that tell Vivado which signal belongs to which pin.

The part that only reads the files answers in a second. The complete check also lets GHDL elaborate the four tops, which finds wrong types and widths and takes about 15 seconds:

```
python3 M2M/vhdl/tests/board_tops/check.py --without-ghdl
python3 M2M/vhdl/tests/board_tops/check.py
```

[Its README](../../M2M/vhdl/tests/board_tops/README.md) lists all rules and what the check cannot see. The check also finds a single bit of a vector that nothing drives, and a signal that only one branch of an `if ... generate` drives, for example the one for R6: on the other boards this signal is dead. Two gaps matter most: two swapped ports of the same type look correct, and the check does not look at the connections below `framework.vhd`, for example inside of the video pipeline. There the suite `project-vhdl` finds at least the wrong names, types and widths.

### A firmware test in the emulator

The menu, the file browser and the loading of disk images are software. This software is the *Shell*, written in QNICE assembler in `M2M/rom/`, and it runs on QNICE, a 16-bit processor system in the FPGA next to your core. The QNICE emulator is a program for your computer that executes the same machine code. So a firmware test runs the real Shell code, instruction by instruction, without an FPGA.

The Shell as a whole wants to talk to the hardware of the template, and the emulator does not have it. So most tests pick one part of the Shell. The suite `menu-size` is an example. The menu has to fit into its window and the window onto the screen, and `M2M/rom/menu.asm` stops with an error message when the menu is larger than its window or the window larger than the screen. The test program `menu_test.asm` includes this file as it is, calls it with a table of cases, and prints what happens. Two of the cases:

```
TB_CASES        ; window equals screen: fits: expect PASS
                .DW     0, 12, 12, 12, 12, 0, 0, 0
                ; window one char wider than screen: expect WINX code 0x000A
                .DW     0, 12, 12, 13, 12, 0, 0, 0
...
#include "../menu_vars.asm"
#include "../menu.asm"
```

The first number selects the check. The next four are the width and height of the screen and the width and height of the window, in characters. The menu code gets its functions for drawing and for error messages from its caller. Here the caller is the test, so it passes functions of its own, which count their calls and print the error. The expected output is in `menu_test.exp`:

```
CASE 0001: PASS CALLS 0000
CASE 0002: FATAL WINX 000A CALLS 0000
```

The suite assembles the program, runs it in the emulator and compares the output with this file, line by line. `FATAL` is the right answer of case 2: the code has to refuse a window that is one character too wide. The cases sit at the borders, exactly full and one too many, because that is where such code goes wrong.

The expected output was written from what the code should do. If you copy it from a run of today, the test proves only that nothing changed, including today's mistakes. Where there is too much output for this, a Python script calculates it: `llist_test.py` sorts the same 500 strings as the assembler code and compares the two orders.

What such a test cannot see:

- **The devices of the template.** The emulator knows the processor, its memory, the serial terminal and an SD card. It has no menu screen, no keyboard of the MEGA65, no virtual drives and no HyperRAM, the big memory chip next to the FPGA. The test replaces what the code needs of them, and a wrong idea about a device is then in the test, too. The next two sections show tests that need no such replacements: [the first one](#the-complete-firmware-in-the-emulator) with models of the devices, [the second one](#the-whole-shell-in-a-simulation) with the real registers and the real virtual drives.
- **Calls that nest too deep.** Most functions of the Shell switch to a fresh set of the registers R0 to R7 when they start, a *register bank*, and back when they end. The emulator has 256 banks. The hardware has far fewer (`SHADOW_REGFILE_SIZE` in `M2M/vhdl/QNICE/qnice_globals.vhd`). A chain of calls that needs more banks than that works in the emulator, and on the MEGA65 it overwrites the registers of the function that started it. The suite `bank-depth` closes this gap: it reads the sources, calculates the deepest chain, and fails when fewer than 8 banks stay free ([The firmware](firmware.md#register-banks)). The simulation of the whole Shell measures the banks that a scenario really uses.
- **A text that goes to the wrong routine.** In the firmware for the ROM most messages are in the string ROM, and their labels do not point to characters ([The firmware](firmware.md#the-string-rom)). A test program has no string ROM. There a label points to its text, so a routine that must not get such a label works in the test and prints garbage on the MEGA65. The suite `strrom` closes this gap: it reads the sources and follows each label.
- **Time.** The emulator does not run at the speed of the hardware.

[The README of the firmware tests](../../M2M/rom/tests/README.md) shows how to run a test program by hand and how to write a new one, with a complete small example.

### The complete firmware in the emulator

Some behavior shows only when menu, file browser, drives and settings file work together: a warning window, a disk that comes back at the next start, a load that waits for a drive. For these cases `M2M/rom/tests/shell_emu.py` runs the complete firmware in the emulator, from power-on on. It builds the firmware with `make_rom.sh`, and GHDL prints what `config.vhd` and `globals.vhd` offer to it. `shell_emu.c` adds models of the devices that the emulator lacks: the registers, the screen of the menu, the string ROM, the virtual drives, the devices of cartridges and ROMs, and two slots for SD cards. A test is a Python script that presses keys and looks at the result:

```python
with Shell() as shell:
    user = User()
    user.press("SPACE")             # leave the welcome screen
    user.press("HELP")              # open the menu
    user.screen()
    trace = shell.run(user, card=card)
    print(trace.screens[0])
```

`trace` has the screens as text, the menu bits, the events of the drives and the text of the serial console, and `card` has the files as the firmware has left them. `Shell()` takes the core in `CORE/`. A test that needs a certain menu, drives or callbacks describes a small core of its own, `Shell(Core(menu=...))`, and so it still works when `CORE/` is a real core. A session takes less than a second, and building the firmware for it some seconds.

These suites work like this. They are in the gate, unless the table names the group `long`:

| Suite | What it does |
| --- | --- |
| `shell-session` | starts the core in `CORE/`, opens and closes its menu, and prints how many words of both stacks stay free. If the example "Remember Drive X" is still there, its disk has to come back. Then a user walks through a small core: submenu, help page, file browser, mount, save |
| `select-cancel` | the core refuses selections, and nothing changes |
| `select-post` | what `OSM_SEL_PRE` and `OSM_SEL_POST` get for each kind of menu line, with both keys and by a keyboard shortcut |
| `menu-action` | a [line that starts an action](menu.md#lines-that-start-an-action): its bit is long enough for a slow clock, and neither the settings file nor the default settings can start the action |
| `menu-shared` | switches that share a menu group keep their own mark, bit and byte in the settings file |
| `menu-close` | the drives get their blocks while the menu closes, and the core does not see the key. The menu closes in three ways: with the menu key (Help, and also F9 in the core of this test), with Run/Stop, and with the line "Close Menu" |
| `reset-core` | `M2M$RESET_CORE` resets the machine for long enough and changes no other bit of the control register `M2M$CSR`. The four lines that a core writes around the call ([Clocks and resets](clocks-and-resets.md#how-long-a-reset-has-to-be)) do not reset the machine while a drive has unsaved data |
| `warnings` | the warning windows: the picture, the keys, the box, the wait for the drives. It also measures the texts and the screen of your core |
| `remember` | disks and a ROM come back at the next start, a file that Space has taken out does not, and an error of the SD card costs no data of another drive. A menu line that the core switches on while the window for a missing file waits stays on. `remember-full` in the group `long` has files that are gone, refused or unreadable, long paths, and another SD card. It takes about two minutes |
| `load-wait` | the load of a cartridge or ROM waits until the drives have saved, and Space takes no disk out while a block of the drive waits |
| `help-titles` | the pages of the welcome screen and of a help topic, and the color of their titles |
| `settings-file` | the settings are saved and found again, also the ones without a menu line, and files of a wrong size stay as they are |
| `stack-room` | the deepest chains of calls, measured and calculated, and the layout of the RAM |
| `menu-key`, `core-info` | two suites of the group `long`, each less than a minute: a function key that opens and closes the menu does not run its shortcut, and the report about the picture on the serial console warns only when two measurements differ |

Each session also fails when the firmware uses more register banks than the hardware has, when the general stack runs into the heap, or when the firmware writes into a device that can only be read.

The models are the limit of these tests. Their author wrote the registers and the drives a second time, in C, so a wrong idea about them is in the model, too. Their drives read and write only the first block of an image, there is no short press of the reset button, and time is counted in instructions.

### The whole Shell in a simulation

Both kinds of tests in the emulator know the hardware only as a model or as a replacement. The *full-system simulation* in [`M2M/rom/tests/fullsystem/`](../../M2M/rom/tests/fullsystem/README.md) uses the hardware description itself: the complete firmware runs with the `config.vhd` and the `globals.vhd` of your core on the VHDL of the QNICE system. A script presses the keys and inserts an SD card, and a check looks at the screens, at the menu bits that the core gets, at the blocks that the virtual drives read and write, and at the blocks that arrive on the card. A script with its check is a *scenario*. The template has 17 of them. Each is one file in `scenarios/`, and each is a suite of the test runner with `sim-` in front of its name. In the folder of the simulation you can also run one by hand and look at what the user would have seen:

```
cd M2M/rom/tests/fullsystem
python3 sim.py run boot
python3 results.py screens boot
```

The simulator is nvc. GHDL cannot run the testbench, because it looks into the CPU in a way that GHDL 5.1.1 does not support. A scenario takes between half a minute and seven minutes, all of them one after the other about 50 minutes. So only `sim-boot` is in the gate, and the others are in the group `long`. Run them after a change of the Shell or of your callbacks, while you write your menu, and before a release that nobody can try on a MEGA65.

This is real in the simulation, and this is not:

| Real | A model, or changed |
| --- | --- |
| the firmware with its string ROM, built from your files; the CPU of QNICE with its memories; `qnice_wrapper.vhd`; `vdrives.vhd`; the menu, the switches and the lists of drives in `config.vhd` and `globals.vhd` | the SD card and its controller; the keyboard, whose keys the script writes into the register that the firmware reads; the drive of the core behind `vdrives.vhd`; a simple memory behind each device of the core and behind the HyperRAM; the resets; and the time: the clocks of the firmware run 128 times faster than its work, so that a pause of two seconds does not cost an hour |

**Each run checks more than its scenario asks for.** The script has to see everything that it waits for, the Shell must not stop with a fatal error or start again by itself, and the simulator must not complain, for example about an undefined value. The run also watches the CPU in every clock cycle and compares the deepest register bank and the deepest points of both stacks with the limits of the firmware. An overflow destroys data without a message on the MEGA65, and here it is a failure. This holds for the paths that a scenario takes. `bank-depth` calculates the banks for all paths.

| Suite | What a pass shows | What it leaves out, for example |
| --- | --- | --- |
| `sim-boot` | the welcome screen appears, and Space closes it. With `RESET_KEEP` at `true` the core is in reset behind it and is connected to the keyboard and the joysticks from the start. With `false`, and the three switches `..._AT_RESET` at `false`, it runs behind the screen and gets keys and joysticks only when the screen is closed | an SD card, saved settings and ROMs that are loaded at the start. `system-start` has the other positions of the switches |
| `sim-menu` | the cursor starts on the right line, and an item, a switch and a line of a submenu can be selected. Each selection changes its own bits and no others. The main menu shows the choice of the submenu, and two of the bits are compared with their constants `C_MENU_*` | the lines that the script does not select |
| `sim-browser` | the file browser starts in `DIR_START` with the folders first and everything in order. Long names, a folder with 45 files, the way into a folder and back, and Run/Stop, which mounts nothing. Later it opens again where the user left it | the keys F1 and F3, which change the slot of the SD card, and a folder that is too large for the memory |
| `sim-drive` | an image is mounted, and the core sees its size. It reads a block as it is in the file and writes two. The menu shows `<Saving>`, the two blocks arrive in the file on the card, and no other block of the card changes | the mount buffer in the HyperRAM, a large image, and the behavior of a real MiSTer drive |
| `sim-rom` | the user loads a file with the line "ROM", and the line shows its name. Space unloads it again, and after that another file can be loaded. The core gets the bit of the line and loses it again | the device behind the line: a memory takes its place and finds every file good. `demo-rom` tests the real one |
| `sim-save-delay` | a drive begins to save after the time that `VD_ANTI_THRASHING_DELAY` in `config.vhd` sets. **This scenario has a mark, see below** | whether this time is right for your machine |
| `sim-unmount` | with images in two drives, Space empties one, and a reset of the core empties the other. The core sees both, and the open menu follows | the way of the reset from the button to the core, and a drive with unsaved data |
| `sim-settings` | a warning window opens for "Item A.4", and nothing changes before the user has pressed its four keys. Closing the menu writes the file with the settings and nothing else. The next start gives the core the same bits before the menu opens, and it writes nothing by itself | a file of the wrong length |
| `sim-remembered` | the user switches "Remember Drive X" on and mounts an image. The next start mounts it again, behind the reset of the core, and the core reads a block of it | a file that is gone, a cartridge, a second drive: `remember` and `remember-full` have them |
| `sim-together` | two drives and the settings save to the same card in turns. Afterwards both images and the settings are right, and the folders and the file allocation table are untouched | more than two drives |
| `sim-long-names` | a folder and an image with names of 255 characters. These are deep points of both stacks, and both stay within their limits | several such folders inside of each other |
| `sim-no-card` | without an SD card the Shell says so. When the user has inserted one into the slot at the back, Return opens the file browser | a slow card, a bad one, or one with another file system: the model answers at once and without errors |
| `sim-other-card` | the user inserts another card: the settings are written to neither of the two, and the file browser shows the files of the new one | a card that is changed while an image is mounted |
| `sim-shortcuts` | the menu stays closed while F11 switches the zoom, shows a message and saves the setting, F9 opens the file browser and mounts an image, and F10 mounts the next one of the folder | the keys of your core: this scenario changes together with `shortcut_keys.asm` |
| `sim-monitor` | Run/Stop, Cursor Up and Help lead into the QNICE Monitor, it obeys a command, and `C` `R` with the right address leads back into the Shell | the real speed of the serial line |
| `sim-fatal-lines` | the main menu has more lines than `OPTM_DY`: the Shell stops at the start, the screen and the serial line say why, the error code is the number of lines, and the core stays in reset | a submenu that is too high, which `menu-start` has |
| `sim-fatal-window` | `OPTM_DY` is too large for the screen: the same, and the error code is the largest value that fits | a window that is too wide, which `menu-size` has |

**A scenario can carry the mark of a known defect.** In its file, `KNOWN_DEFECT` describes the defect, and `FAILS` names each expectation that fails because of it, with a pattern for what the failure looks like. The suite passes as long as exactly these expectations fail in exactly this way. If something else fails, the suite fails. It also fails when a marked expectation works again, so nobody can repair the defect and forget the mark. One scenario has one, `sim-save-delay`: the Shell writes the delay of `config.vhd` into its register at the start, while the core is in reset, and `vdrives.vhd` ignores this write. The scenario sets 4 seconds, and the drive uses the 2 seconds that stand in `vdrives.vhd` ([The write-back cache](drives.md#following-a-write-the-write-back-cache)).

So a pass of this suite means that the defect is there and looks as described. `python3 sim.py run save-delay` prints the word `known` in front of each expectation that the mark covers.

What the scenarios do not show:

- **The core, the picture and the board.** There is no `main.vhd`, no video path, no `framework.vhd` and no board top. You see that the right menu bit is set. What `mega65.vhd` makes of it is in the suite `menu-wiring`, and what the machine makes of it is another question.
- **Speed.** The clocks of the firmware are faster than its work, so a pass does not say that the Shell answers a drive in time.
- **Wait states.** No device lets QNICE wait, and the HyperRAM is never busy. The suites `qnice2hyperram` and `hyperram-mount-buffer` test this part.
- **Clock crossings.** Everything runs on one clock.
- **What no script does.** No scenario of the template opens a help page, or has submenus inside of submenus, dependent lines or texts that change while the menu is open. (Help pages are in `shell-session` and `help-titles`, with the models of the emulator.) If your core uses one of them, write a scenario for it.

**The first scenario to write is one for your own menu.** The bit of a menu item is the number of its line, and `mega65.vhd` has these numbers in the constants `C_MENU_*`. A line that somebody adds to the menu without changing the constants makes the core react to the wrong items, and it builds without a message. [The menu checker](menu.md#the-menu-checker) finds a wrong number by reading, if the constant has the text of its line in a comment behind it, for example `-- menu: "NTSC"`. Without the comment it only prints a note, and you see it when you start `python3 M2M/tools/check_menu.py` yourself. The suite `menu-wiring` finds it without a comment, for the lines that are in its tables. A scenario takes the text from `config.vhd` and the number from `mega65.vhd` as well, and it shows that the Shell really sets this bit when the user selects the line. This one is for a core with a line "NTSC" in its menu:

```python
"""The user can switch to NTSC, and the core gets the bit."""

from results import menu_bit

SESSIONS = ["""
reset
ready 100
press SPACE
press HELP
goto NTSC
press RETURN
screen ntsc
"""]


def check(run):
    run.expect("NTSC" in run.screen("ntsc").selected(), "the menu shows the selection")
    run.expect(menu_bit("C_MENU_NTSC") in run.menu_bits("ntsc"), "mega65.vhd gets its bit")
```

[The README of the simulation](../../M2M/rom/tests/fullsystem/README.md) explains the commands of a script, how to make the SD card, what a check can ask, and the complete list of what is not real.

### A bench of one entity

`M2M/vhdl/vdrives.vhd` connects the virtual drives of a core, for example a floppy drive that reads a disk image, with the Shell that loads the image from the SD card. When the user inserts, replaces or removes an image, the entity sends a short pulse to the core, a *strobe*. Some cores need a signal that stays instead of a pulse, so there is a second output, `img_mounted_toggle_o`: one bit per drive, which changes its value exactly once for each of these events.

The bench `M2M/vhdl/tests/vdrives_test.vhd` tests this through the ports of the entity, as a core would use it. It makes the two clocks, plays the Shell with a procedure that writes registers, counts every change of the output, and compares:

```vhdl
      -- A one-cycle strobe must toggle exactly once.
      image_event("01", x"00002000", 1);
      check_state("01", "01", 1, 0, "single-cycle mount");

      -- An even-width strobe catches the naive implementation: toggling on every
      -- high cycle would cancel itself and leave the token unchanged.
      image_event("01", x"00004000", 8);
      check_state("01", "00", 2, 0, "eight-cycle replacement");
```

`image_event` takes the drives, the size of the image and the length of the pulse in clock cycles. `check_state` takes what has to be true afterwards: which drives have an image, the value of the output, and how often each bit has changed. If something differs, an `assert` with `severity failure` stops the simulation and names the case.

The second case shows what makes a bench good. Its author asked which wrong version of the code would pass the simple test. A version that changes the output in every cycle of the pulse passes a pulse of one cycle, and it fails a pulse of eight, because eight changes cancel each other. `python3 run_tests.py vdrives` runs the bench alone.

It also shows how easily a pass is taken for more than it is. This bench tests the events, the unmounting after a reset, the register with the block count, and the default values of the ports. It never lets the core read or write a block, so a mistake in the transfer of the data or in the write-back cache passes it, although it can cost the user a saved game. That is why the suite has a second bench, `vdrives_transfer_test.vhd`, with two drives that read and write. A third one, `vdrives_reset_test.vhd`, puts the real `reset_manager.vhd` behind the entity and presses the reset button while a drive has a block that is not saved. Before you trust a bench, look at the inputs that it never changes.

Sometimes the interesting code sits in the middle of a big file and has no entity of its own. There are two ways to test the real code anyway:

- **Take the big file as it is, and empty the entities below it.** `M2M/tools/cut_entity.py` cuts the declaration of an entity out of a source file and gives it an empty body, so the simulator accepts the instance without the files behind it. The suite `qnice-devices` tests `qnice_wrapper.vhd` this way, and it goes one step further: the entity `QNICE` inside of the wrapper gets a body that is the test. The test then sits where the processor sits. It selects every device by its number and looks who answers. Then it takes the device that tells the firmware about drives and ROMs, and puts every address of it on the bus.
- **Copy the lines out of the file on every run.** A process in `main.vhd` between Verilog modules cannot be simulated in its place. The C64 core has a script that copies such pieces out of `main.vhd` into a bench before each simulation, so the bench never tests an old copy. Its folder [`C64MEGA65: CORE/vhdl/test/tb_drive_led/`](https://github.com/MJoergen/C64MEGA65/tree/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/test/tb_drive_led) is a small example. Copy the part `wiring` without its comparison with an earlier commit, which a new core does not have.

**A bench can also have the complete core inside.** `CORE/vhdl/tests/core_box.py` compiles `MEGA65_Core` with all files of `files.txt`, puts a model of the clock generators below it, and connects each port to a signal of the same name. A bench forces the inputs that it needs and looks at the outputs. An entity that the bench does not need gets an empty body, which makes the run quicker. Three suites work like this, and each is a pattern for a bench of your own: `menu-wiring` writes the bits of the menu and reads the settings, `demo-rom` plays the firmware that fills a device, and `core-flicker-free` closes the loop between the clocks of the core and a model of the scaler.

### Random traffic, and an old version as the judge

Some blocks have too many states for a list of cases. The memory blocks in `M2M/vhdl/memory/` are like that. One side, the *master*, asks for a word or for a row of words. The memory answers some clocks later, and it may let the master wait at any time. Whether something goes wrong depends on the order of these events.

The benches in `M2M/vhdl/tests/memory/` send thousands of random requests through the block under test, and two models judge the result. The master in `avm_test_master.vhd` has its own copy of the memory and compares every word that comes back. The memory in `avm_test_memory.vhd` answers at random times and counts the requests that break the rules of the bus. All requests go to a small region, so they get in each other's way often. You can use both models for a block of your own core that has the same bus.

Random does not mean that every run is different. Each run has a number, the *seed* (`G_SEED`), and the same seed makes the same requests. So you can repeat a run that failed until you have found the cause.

The suite `avm_decrease` has one more judge: `avm_decrease_reference.vhd`, an older version of the same block that has worked in many cores. Both versions get the same random inputs, and their outputs have to agree in every clock cycle in which they mean something. This is the strongest test for a rewrite that is not supposed to change the behavior. Keep such an old version as a file in the test folder. A repository that was made from the template does not have the old commits.

### Stubs of the Xilinx libraries

Many files use parts that Xilinx delivers with Vivado: the clock generators and I/O cells of the library `unisim`, and the FIFOs and clock crossings of the library `xpm`. A *clock crossing* is a small circuit that carries a signal from one clock to another. A *FIFO* is a queue between a writer and a reader, which can have different clocks. GHDL and nvc do not have these libraries.

A *stub* takes the place of such a part. In the simplest case it is only a declaration: the simulator knows the ports, accepts the instance, and nothing comes out of it. That is enough for the static chain and the board tops. A bench that needs an answer from the part needs a *model*, a stub with a behavior. `M2M/vhdl/tests/stubs/` has both: declarations for `unisim`, and models for three clock crossings and the FIFO `xpm_fifo_axis` of `xpm`. [Its README](../../M2M/vhdl/tests/stubs/README.md) shows how a bench compiles them.

A model is somebody's idea of the real part, so a bench that passes proves your code only against this idea. The model of the FIFO has the clock cycles of the Xilinx macro: it was compared in a simulation with a public translation of the macro into VHDL, which is not Xilinx's own code. It holds one or two words more than `FIFO_DEPTH`. And it shows the behavior that a design has to survive: during and shortly after a reset the FIFO still accepts words and loses them, the reading side still delivers old ones, and then a FIFO with two clocks accepts nothing for about 20 to 60 clocks of the writer. Write your design so that it does not depend on the exact numbers. The models of the clock crossings have a limit, too: a bus that crosses in them always arrives in one piece, and real hardware does not promise that.

### Build scripts with a fake Vivado

`CORE/build_all.sh` builds the bitstreams of all boards, which takes a night. A mistake in this script costs the night, so it has tests that need no Vivado.

The suite `build-all` puts a small program with the name `vivado` in front of the `PATH`. It writes down how it was called and prints the lines that the test case tells it to print. The case then looks at the calls and at the summary of the script. Other cases stop the script in the middle of a build, with Ctrl-C or with `kill`, and check that nothing of the fake Vivado is left.

The suite `make-release` does the same with `make_release.py`. It writes small files in the place of the bitstreams, the logs and the reports of Vivado, packs a release from them, and checks that the script stops when the build of a board has failed.

The suite `build-tcl` goes one level deeper. The scripts that run inside Vivado are written in Tcl, and `tclsh` executes Tcl without Vivado. The commands of Vivado are replaced by stubs, which answer from a description of a build. Each case changes the description. In this one the synthesis stops at 40 percent:

```python
    box.run("build_bitstream.tcl", "R3", scenario='''
        set prop(run:synth_1,PROGRESS) 40%
        set prop(run:synth_1,STATUS) "synth_design ERROR"''')
    expect(name, box, "synthesis failed", 1,
           "RESULT R3 FAILED synth_1: synth_design ERROR")
```

The same suite checks an agreement between files that is easy to break. After a build, `CORE/signoff_gates.tcl` looks up the clocks and cells that the constraint files name, because a constraint for an object that does not exist has no effect ([Timing closure](timing-closure.md) explains these *sign-off gates*). The suite reads the constraint files, `clk.vhd` and `CORE_CLK_SPEED` in `globals.vhd`, and fails if they do not agree with the list in the script. So it is also the test for a new clock frequency. It also walks through the VHDL files from the board top down and looks for every name of a constraint. An instance or a register with a new name shows up in seconds and not after the build. A search that the suite cannot check is a failure as well, until somebody has looked at it and written it into a list of the test. Other cases look at the option of the projects that makes Vivado evaluate the assertions, at assertions about signals, which must not reach the synthesis, and at `synth_pre.tcl`, which builds the firmware and hides harmless messages.

These tests show that the scripts take the right way through their own code. They do not show that Vivado accepts the commands.

### Tests of the tests

A test that cannot fail is worth nothing, and you cannot see that from the outside. A condition with a typing mistake, an input that never reaches the interesting case, a file name that matches nothing: all of them say `PASS`. The remedy is to break something on purpose and see whether the test notices. The broken copy is called a *mutant*. A mutant that the test does not notice has *survived*, and it points to a gap in the test.

The checkers of the template have suites that do this on every run:

| Suite | What it tests | How |
| --- | --- | --- |
| `run-tests` | `run_tests.py` | suites that fail, hang, crash, skip themselves, print the wrong last line or leave a program behind |
| `check-firmware` | `M2M/tools/check_firmware.py` | short pieces of assembler, right ones and wrong ones |
| `check-menu` | `M2M/tools/check_menu.py` | a small core with one menu line of each kind, and a changed copy for each mistake |
| `check-xpr-test` | `M2M/tools/check_xpr.py` | four small projects, and a broken copy for each mistake |
| `check-sources`, `check-sources-verilog`, `check-sources-ghdl` | `M2M/tools/check_sources.py` | a small repository with two projects, and a broken copy for each mistake |
| `check-vhdl`, `check-vhdl-ghdl` | `M2M/tools/check_vhdl.py` | a small core, and a broken copy for each mistake |
| `board-tops-test` | `M2M/vhdl/tests/board_tops/check.py` | a small design with four tops, and a broken copy for each mistake |
| `mmcm-tables` | `M2M/tools/mmcm_tables.py`, and the real tables | copies of the table file, each with a typical copying mistake |
| `upgrading-tool` | `M2M/tools/upgrading.py` | small sets of cards, right ones and wrong ones |
| `test-tools` | `testbed.py`, `shell_emu.py` and one rule of `keyrepeat_test.py`, all in `M2M/rom/tests/` | tests that end in every possible way, also with a Python error; a small core that does what the hardware does not forgive: it writes into a read-only device, uses too many register banks, and runs with its stack into the heap; and a copy of the Shell that calls `KEYB$SCAN_ACC` at a second place |

A mutant is a text replacement in a copy. This is one from the test of the board tops: name, file, old text, new text, and a part of the message that has to appear.

```python
    ("input left out", R4, "         main_data_i   => main_data,\n", "", "CORE does not connect main_data_i"),
```

The message belongs to the test. A checker that rejects the broken copy for another reason would otherwise count as right. For the same reason the unchanged design is always the first case and has to pass, because a checker that rejects everything finds every mutant.

For a bench of your own you do not need a program for this. Make the change by hand in the code under test, one small and typical mistake at a time: a comparison that is off by one, a flag that is never cleared, a missing `not`. Run the bench, see it fail, and take the change back. If the bench has many cases and will live long, write the mutants down in a script as the examples do. The C64 core does that for many of its benches, for example in [`C64MEGA65: CORE/vhdl/test/tb_cartport/mutants.py`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/test/tb_cartport/mutants.py).

## You changed X, run Y

Find your change on the left. The third column is as important as the second: it says what can still be wrong when the suites pass.

| You changed | Run | What a pass does not tell you |
| --- | --- | --- |
| any `.asm` file in `M2M/rom/` or `CORE/m2m-rom/` | `make-rom` (the firmware assembles and fits into its ROM and its RAM), `bank-depth` (its calls do not nest too deep), `firmware-carry`, `shell-session` (the firmware starts, and your menu opens) and `sim-boot` (the same start on the simulated hardware) | whether it does the right thing; that needs a test of the routine, [a session in the emulator](#the-complete-firmware-in-the-emulator) or [a scenario](#the-whole-shell-in-a-simulation) |
| `menu.asm`, `menu_struct.asm`, `optm_deps.asm` or `options.asm` in `M2M/rom/` | also `menu-size menu-struct menu-nav menu-keys menu-start menu-update menu-bits help-menu drive-lines optm-deps optm-live rosm-save shortcuts select-cancel select-post menu-action menu-shared menu-close settings-file`, and `menu-key` from the group `long`. [The on-screen menu](menu.md#how-to-test-a-change) says which of them belong to which file. These use small menus of their own; `sim-menu` in the group `long` opens the real one | how the menu looks on a display, and what the core does with its bits |
| `shortcuts.asm` in `M2M/rom/`, or `CORE/m2m-rom/shortcut_keys.asm` | also `shortcuts main-loop` for the first file and `shortcut-actions` for the second. `shortcut-actions` names what the keys of the demo core do, so change it together with your keys. `sim-shortcuts` presses them in the whole Shell | whether your machine does something with the same keys |
| `llist.asm`, `dirbrowse.asm` or `selectfile.asm` in `M2M/rom/` | also `llist`, `dirbrowse`, `browser-scroll` and `next-disk`, and `sim-browser sim-long-names` for the keys and the windows | the keys F1 and F3 of the file browser; the order in a folder that mixes names that are numbers with other names, because there is no fixed rule for it |
| `keyboard.asm` in `M2M/rom/` | also `key-repeat`. When you change the speed, change the numbers `SPEC_...` in `keyrepeat_test.py`, too | how the speed feels |
| `warnings.asm` in `M2M/rom/`, or `CORE/m2m-rom/warning_windows.asm` | also `warnings load-wait strrom`, and `sim-settings` for the window of the demo core | whether your warning says the right thing, and whether it comes for the right line: write a session for it |
| `remember.asm` in `M2M/rom/`, a place that calls it, or `CORE/m2m-rom/remembered_files.asm` | also `remember settings-file next-disk mounting strrom`, and from the group `long` `remember-full sim-remembered` | the real SD card, and whether your machine notices a disk that appears after its start |
| `whs.asm` in `M2M/rom/` | also `help-titles shortcuts` | whether the text of your pages fits onto the screen |
| `shell.asm`, `vdrives.asm`, `crts-and-roms.asm`, `gencfg.asm`, `tools.asm` or `strings.asm` in `M2M/rom/` | also `system-start main-loop handle-io mounting load-image load-wait next-disk crt-unload drive-block fatal polyphase hdmi-filters`, and for `tools.asm` `chk-ext reset-core menu-close menu-action`. [The firmware](firmware.md#how-to-test-a-change) and [Drives and loading](drives.md#how-to-test-a-change) say which of them belong to which routine; `polyphase` and `hdmi-filters` test the loader of the HDMI filters. For the real registers, `sim-drive sim-unmount sim-settings sim-together sim-no-card sim-other-card` from the group `long` | the HyperRAM behind the devices, and how fast the Shell answers a drive |
| `coreinfo.asm` in `M2M/rom/` | also `core-info` from the group `long` | whether the numbers are those of your picture: they come from the hardware |
| `screen.asm` in `M2M/rom/` | also `printstr browser-scroll help-menu help-titles strrom-sim` | how the characters look on a display |
| a message in an `.asm` file, or the way of a message to the routine that prints it | also `strrom` | whether the text says the right thing, and whether it fits onto the screen |
| `strrom.asm` in `M2M/rom/`, or `M2M/tools/asm_strrom.sh` | also `strrom strrom-tool strrom-sim` | whether Vivado finds the file `m2m-strings.rom` and makes a block RAM of it |
| `MENU_HEAP_SIZE`, `HEAP_SIZE`, `STACK_SIZE` or `B_STACK_SIZE` in `CORE/m2m-rom/m2m-rom.asm`, a new variable, or a callback that needs much of the stack | also `menu-rules stack-room` | whether a large folder still fits into the heap of the file browser, and how much of the stack your own callbacks need, unless you add them to `stack_room_test.py` |
| `filters.asm` in `M2M/rom/`, a table or `convert.py` in `M2M/video_filters/`, `M2M/tools/make_filter_rom.sh` | `hdmi-filters video-filters polyphase make-rom` | how the picture looks with a filter: the tests end at the port of the scaler |
| the submodule `M2M/QNICE` | build the QNICE tools again, then `make-rom bank-depth menu-size menu-bits llist dirbrowse shell-session vivado-projects project-vhdl sim-boot` | whether all of the QNICE hardware works: `menu-bits` and `sim-boot` run programs on its CPU, and the SD card controller is only compiled |
| `qnice.vhd` or `qnice_globals.vhd` in `M2M/vhdl/QNICE/` | `menu-bits`, `hdmi-filters`, `strrom-sim`, `sim-boot`, `bank-depth`, `board-tops`, `project-vhdl` | the registers that the Shell does not need for its start, the SD card controller, and the timing: Vivado |
| `CORE/vhdl/config.vhd` (the menu) | `menu-rules menu-wiring core-vhdl config-menu stack-room make-rom shell-session sim-boot`. `menu-rules` is [the menu checker](menu.md#the-menu-checker): it compares the texts, the groups and the constants `C_MENU_*`, and it finds most mistakes in less than a second. `stack-room` calculates whether the stack has room for all lines. `menu-wiring` compares the outputs of `mega65.vhd` with the texts of the lines in its tables. `shell-session` and `sim-boot` start the Shell with your menu, and `shell-session` also opens it | whether the texts say the right thing, what the machine does with a bit, and everything about a line that is not in the tables of `menu-wiring`: a scenario for your own menu shows that the Shell sets its bit |
| `main.vhd`, `keyboard.vhd` or another VHDL file of the core | `core-vhdl`, and `menu-wiring` for the distance between two pulses of `video_ce_ovl_o` | the behavior; that needs a bench of its own |
| the demo core in `M2M/vhdl/democore/`, or `demo_rom.vhd` | `demo-vga demo-rom core-vhdl project-vhdl`, and from the group `long` `demo-vga-pins` and `demo-rom-full` | the sound of the demo core |
| a Verilog file | `project-verilog`, and `project-vhdl` if its ports changed; `vivado-projects`, if the file is new or has a new name | the behavior. Only the scandoubler (next row) and `audio_out.v` with `iir_filter.v` (suite `audio_out`) have a bench |
| `scandoubler.v`, `hq2x.sv` or `video_mixer.sv` in `M2M/vhdl/controllers/MiSTer/` | `scandoubler analog-pins`; from the group `long` `scandoubler-full` for the full height of a PAL picture, and `demo-vga-pins` for the picture of the demo core | the smoothing filter of Hq2x, which is switched off, and what a monitor makes of the signal |
| `CORE/vhdl/globals.vhd` | `core-vhdl`, `make-rom`, `qnice-devices`, `build-tcl`, `menu-rules` for the number of drives and ROMs and the size of the screen, `framebuffer_budget` for the size of the picture and the map of the HyperRAM, `zoom-window` for `HDMI_ZOOM_WINDOWS`, and `audio_out` from the group `long` for the constants `audio_...` | whether the values are right for your machine, for example the size of the screen, the audio filter or the ids of the devices |
| a clock: `clk.vhd`, `CORE_CLK_SPEED`, `signoff_main_clk_period` | `core-vhdl`, `build-tcl`, and `core-flicker-free` for the two clocks that follow HDMI | whether these are the clocks of your machine. Further clocks of your own need an entry in `CORE/signoff_gates.tcl` |
| `mega65.vhd`, or a port between it, `framework.vhd` and the tops | `board-tops`, `core-vhdl`, `menu-wiring` for everything that a line of the menu decides, `menu-rules make-rom` for a constant `C_MENU_*`, and `core-flicker-free` for the process `p_core_speed` | whether the signal arrives at the right place: two swapped ports of the same type pass, except for the pins of the floppy drive, which `board-tops` compares by name, and the settings that `menu-wiring` watches |
| `framework.vhd` or a board top | `board-tops project-vhdl input-path rtc-crossing reset-tops sdram`, and `av-wiring hdmi-modes zoom-window` for the settings of the picture | the same: `input-path` follows the joystick lines, the paddle values and the reset button through `framework.vhd`, and `rtc-crossing` does the same with the date and time. `sdram` follows the requests of the scaler, the core and QNICE to the two memories, also through the tops. No suite follows another signal through the tops, and `reset-tops` looks at nothing but the resets. Also what the other blocks inside of `framework.vhd` do |
| `m2m_keyb.vhd`, or a file of the keyboard in `M2M/vhdl/controllers/M65/` | `keyboard shortcut-keys` | the wires between the keyboard and the core, and what your `keyboard.vhd` makes of the keys |
| `debouncer.vhd`, `amiga_mouse.vhd` or `mouse_input.vhdl` | `joyports amiga-mouse paddles input-path`. [Inputs](inputs.md#how-to-test-a-change) says which of them belong to which file, and what the long versions are for | how fast a real line rises, and whether a real mouse or paddle behaves like the model |
| `reset_manager.vhd` | `reset-manager input-path` | what the core does with its two resets |
| `clk_m2m.vhd` | `reset-tops` for its three resets, `audio_out` from the group `long` for the clock of the sound | the frequencies of the other clocks: the timing report of Vivado lists them |
| `cdc_stable.vhd` | `cdc-stable input-path rtc-crossing` | the constraint that each crossing needs: Vivado |
| `rtc_controller.vhd` or `rtc_master.vhd` in `M2M/vhdl/i2c/` | `rtc_controller` | the I2C bus and the real clock chips, because the bench plays both; whether day 0 of the week is a Monday in a real machine |
| `audio_volume.vhd` | `audio-volume`, `core-vhdl` | whether `mega65.vhd` connects the right menu lines, and how it sounds |
| `vdrives.vhd` | `vdrives`, `core-vhdl`, and with the firmware on the other side `sim-boot` and, from the group `long`, `sim-drive sim-unmount sim-together sim-save-delay` | the real SD card, and the real drive of your core |
| `avm_cache.vhd`, `avm_decrease.vhd` or `avm_increase.vhd` in `M2M/vhdl/memory/` | the suite with the same name | the timing of the real HyperRAM |
| `qnice2hyperram.vhd` or `hyperram_mount_buffer.vhd`, or `avm_fifo.vhd` or `axi_fifo.vhd` in `M2M/vhdl/memory/` | `qnice2hyperram hyperram-mount-buffer`; for `qnice2hyperram.vhd` also `qnice2hyperram-long`, which takes about five minutes | the FIFO of Xilinx, because a model takes its place; whether every instance of the bridge gets the reset of the HyperRAM at `m_avm_rst_i`: no suite looks at this in `qnice_wrapper.vhd` or in your core |
| `hyperram_ctrl.vhd`, `hyperram_config.vhd` or `hyperram_errata.vhd` in `M2M/vhdl/controllers/hyperram/`, or `avm_arbit.vhd` or `avm_arbit_general.vhd` in `M2M/vhdl/memory/` | `hyperram-ctrl qnice2hyperram ascal_reset sdram` | the parts at the pins, `hyperram_rx.vhd` and `hyperram_tx.vhd`, and the timing of the real chip |
| `sdram.vhd` in `M2M/vhdl/controllers/SDRAM/` | `sdram`, and from the group `long` `sdram_full` (about 25 minutes) and `sdram_mutants` (two to three minutes) | the times at the pins, which no constraint watches; the model was compared with the data sheet and not with a chip |
| `qnice_wrapper.vhd` or `qnice_csr.vhd` | `qnice-devices`, `demo-rom` for `qnice_csr.vhd` in a device, `board-tops`, `hdmi-filters` for the tables of the HDMI filters and their way to the scaler, `strrom-sim` for the string ROM, `input-path` for the paddles, and `sim-boot` for the wrapper as a whole. A new port needs a line in `M2M/rom/tests/fullsystem/tb/qsys_tb.vhd` | what the other devices behind the wrapper do: HyperRAM, I2C, the clock. Of the system info device only the drives and the ROMs are compared, and not, for example, the size of the screen and the clock of HDMI |
| `video_modes_pkg.vhd`, `av_pipeline.vhd`, `digital_pipeline.vhd` or `crop.vhd` | `hdmi-modes hdmi-audio-clock zoom-window interlace av-wiring genlock-picture`, and `flicker-free` for a new timing; also `board-tops`, if a port changes, and for `av_pipeline.vhd` `audio_out` from the group `long`, which reads the instance of the filter stage there | the filters, and whether a display accepts the mode |
| `hdmi_flicker_free.vhd`, or its thresholds in `av_pipeline.vhd` | `flicker-free core-flicker-free`, and from the group `long` `flicker-free-picture` (about an hour) with the real scaler | the timing at the clock of the HyperRAM |
| `hdmi_genlock.vhd` or `hdmi_genlock_ref.vhd` | `hdmi-genlock genlock-picture`, and from the group `long` `hdmi-genlock-full` (more than three hours), `hdmi-genlock-mutants` (about a quarter of an hour), `genlock-picture-real` (half an hour) and `genlock-picture-defects` (a minute) | whether a display accepts a frame rate that no standard names, and the timing at the clock of HDMI |
| `analog_pipeline.vhd`, `analog_positioner.vhd`, `analog_overscan.vhd` or `vga_sync_reshaper.vhd` | `analog-adjust analog-overscan analog-pins`, `av-wiring` for a new input, and `demo-vga-pins` from the group `long` for the picture of the demo core in all three modes | the composite sync, because the benches have a simple model of it, and what a monitor or a tube makes of the signal |
| `video_overlay.vhd`, `vga_osm.vhd` or `vga_recover_counters.vhd`, or the font in `M2M/font/` | `osm`, and `analog-adjust` for the VGA path | how well the letters can be read on a real screen, and the timing at the clock of HDMI |
| `video_out_clock.vhd` | `mmcm-tables hdmi-modes hdmi-audio-clock pixel-clock-tables` for the tables, `video_out_clock pixel-clock-tables` for the code around them | whether a display accepts the picture |
| `ascal.vhd` | `ascal_reset interlace sdram genlock-picture`, and `flicker-free-picture` from the group `long` | the filters: the pictures of `interlace` are small and use none |
| any other VHDL file in `M2M/vhdl/` | `project-vhdl`; `board-tops`, if its ports changed | the behavior. A file that no Vivado project lists is not read at all |
| a new, renamed or deleted source file | `vivado-projects`, `project-vhdl` or `project-verilog`, and `core-vhdl` for a file in `CORE/vhdl` | whether a constraint file is missing in all four projects |
| a constraint file (`.xdc`) | `board-tops` (pins), `build-tcl` (clocks, instances, registers) | whether Vivado keeps the registers, and timing. The test does not look into Verilog modules |
| the name of an instance or a register | `build-tcl` | names inside of Verilog modules, and a constraint with a wildcard that still finds something else, but not your object |
| a file that uses a new part of `unisim` or `xpm` | add the part to the stubs, then `vhdl-stubs` and `vhdl-stubs-ghdl` | whether Vivado accepts its settings |
| `CORE/build_all.sh`, `CORE/m2m-rom/make_rom.sh`, `M2M/tools/make_config.sh`, or a `.tcl` file in `CORE/` or `CORE/m2m-rom/` | `build-all`, `make-rom`, `make-config settings-file`, `build-tcl` | whether Vivado accepts the commands, and which messages it really hides. `CORE/make_qasm.sh` has no test |
| `make_release.py`, `CORE/release.toml`, or `CORE_VERSION` or `CFG_FILE` in `config.vhd` | `make-release release-names` | whether the script understands the files of a real build, and what your `CORE/release_hooks.py` does |
| a card in `doc/upgrading/` | `upgrade-cards` | whether its steps are complete, and whether its check gives the right answer in every core |
| `run_tests.py`, a checker or a bench | its own test (table above), and a mutant | whether the rule in the checker is the right one |

The table names kinds of changes, and your core has files of its own. This command prints the test files that mention a file, here `vdrives.vhd`:

```
$ git grep -l "vdrives.vhd" -- '*/tests/*'
CORE/vhdl/tests/static/files.txt
M2M/rom/tests/fullsystem/README.md
M2M/rom/tests/fullsystem/scenarios/save-delay.py
M2M/rom/tests/fullsystem/sim.py
M2M/rom/tests/fullsystem/tb/qsys_tb.vhd
M2M/rom/tests/help_menu_test.asm
M2M/rom/tests/remember_test.py
M2M/rom/tests/shell_emu.c
M2M/vhdl/tests/run_vdrives_test.sh
M2M/vhdl/tests/stubs/run.sh
M2M/vhdl/tests/suite.json
M2M/vhdl/tests/vdrives_reset_test.vhd
M2M/vhdl/tests/vdrives_test.vhd
M2M/vhdl/tests/vdrives_transfer_test.vhd
```

A hit in `fullsystem/sim.py` means that all suites `sim-...` run with this file. A hit can also be only a comment, as in `remember_test.py` and `shell_emu.c`, whose drives are models. The search misses the suites that take whole folders or lists: `make-rom`, `bank-depth`, `firmware-carry`, `shell-session` with the other suites that run the complete firmware, and `sim-...` (the firmware), `board-tops` (the ports), `vivado-projects` (the lists of files), `project-vhdl` and `project-verilog` (the files themselves). It also misses the suites in `M2M/vhdl/tests/hdmi/`, which find their files by the names of the entities: they execute `av_pipeline.vhd`, `crop.vhd`, `digital_pipeline.vhd`, the two files of the genlock and `ascal.vhd`. And it misses `menu-wiring`, `demo-rom` and `core-flicker-free`, which take the files of the core from `files.txt` and execute them. For all other files: if the search prints nothing, or only `stubs/run.sh`, the suites named first are the only ones that can notice your change, and none of them executes the file. Then the gate says nothing about the behavior of your change. Write a test, or say in your report that the behavior is not tested.

## What simulation cannot tell

A bench proves that the VHDL means what you think. It does not prove that Vivado builds what the bench simulated, and it knows nothing about the world behind the pins of the FPGA.

**What only a Vivado build shows:**

- **Timing.** A signal needs time to travel through the FPGA, and it has to arrive before the next clock edge. In a simulation every path takes no time at all. Only the timing report of the build knows the slowest path.
- **Constraints that hit nothing.** Constraints tell Vivado about clocks, pins and paths that need special care. If you rename an instance, a constraint with the old name applies to nothing, and Vivado prints a warning and goes on. The design meets timing on paper and fails on the machine, maybe only now and then. `build-tcl` compares the names with the VHDL files, but it cannot know whether Vivado merges or removes a register. The sign-off gates look for the important ones after a build ([Timing closure](timing-closure.md)).
- **Code that Vivado understands in another way.** The C64 core had a one-bit signal in a Verilog file that was declared below the `generate` block that used it at the port of an instance. Vivado accepted the file, made a new signal with the same name inside of the block, which nothing drives, and warned: `Net fdd[0].fd_any does not have driver`. Because of this, D81 files, the disk images of the 1581 drive, did not work on the machine. The suite `project-verilog` finds a signal like this one, but not every difference between Vivado and a simulator: [From Quartus to Vivado](quartus-to-vivado.md) lists them. When a MiSTer file is right in the simulation and wrong on the hardware, search the synthesis log for `does not have driver` first.
- **The border between VHDL and Verilog.** GHDL and nvc read VHDL, Icarus Verilog reads Verilog, and none of them simulates both together. The suite `analog-pins` runs them one after the other: nvc writes the signals in front of the scandoubler into a file, Icarus Verilog runs the scandoubler with them and writes a second file, and nvc runs the same bench again with the outputs from there. This works only where the outputs of the Verilog module have no influence on its inputs. The C64 core has two drives and hands an array with one entry for each drive from VHDL to SystemVerilog. The array counts down on one side (`downto`) and up on the other, and Vivado matched the elements from the left: drive 8 got the requests of drive 9. Look at such a place with two different values, on the machine.
- **Memories.** Vivado puts an array into the memory blocks of the FPGA only if the VHDL follows a pattern that it knows. Otherwise it builds the memory from thousands of flip-flops, or fails. The simulator is happy with both. Look at the RAM tables of the synthesis report and compare the size of the design with the last build.
- **Pins and cells that do not exist.** The `board-tops` check knows the names of the ports, and not which pins the package of the FPGA has.
- **The files that a simulator cannot read.** `CORE/tests/projects/unchecked.txt` names them for each tool. If all tools have the same file in the list, Vivado is the first program that reads it after your change.

So read the log of a build after a change: the `RESULT` line of `CORE/build_all.sh`, the critical warnings compared with the last build, `does not have driver`, signals with several drivers, and the size of the design. The chapter [Building](building.md) says how to get these lines when the build runs on another machine.

**What only a MEGA65 shows:**

- which HDMI modes a monitor or a television accepts, and how the picture looks,
- SD cards: slow ones, old ones, and cards with a file system that another device has written,
- the time that a signal needs outside of the FPGA, for example at the cartridge port, on the joystick lines and at the two memory chips, and how much one machine differs from the next,
- real cartridges, disk drives, mice and joysticks: a bench has only a model of them, usually written by the person who wrote the design,
- how the machine sounds, and whether its games and programs run as they do on the original.

A pass in the simulator is worth the word "simulated", and the word "works" belongs to the hardware. This holds for the tests of the template, too. They are simulations, emulations and checks of the sources, and they need neither Vivado nor a MEGA65. If a part of the template does not behave on your machine, do not conclude from the passing tests that the mistake has to be in your core.

## Writing a new test

### Where it lives

A test lives next to the code that it tests:

| Code | Folder of the test |
| --- | --- |
| the firmware, also `CORE/m2m-rom/m2m-rom.asm` | `M2M/rom/tests/` |
| the menu of your core, and the Shell as a whole | `M2M/rom/tests/fullsystem/scenarios/`, one file for each scenario |
| VHDL or Verilog in `M2M/vhdl/` | `M2M/vhdl/tests/<name>/` |
| VHDL or Verilog of your core | `CORE/vhdl/tests/<name>/` |
| a tool in `M2M/tools/` | `M2M/tools/tests/` |
| a script or a project file in `CORE/` | `CORE/tests/<name>/` |

Write a `suite.json` with the six keys, and `python3 run_tests.py --list` shows the new suite. Give it the group `gate` if it takes less than about a minute, and `long` if not. A bench with many cases can be two suites in one folder: a quick set for the gate and the complete set in `long`.

### The script around a bench

A bench needs a script that compiles the files, starts the simulator and judges the result. `M2M/vhdl/tests/qnice_devices/run.sh` is a good one to copy. It begins like this:

```
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
ghdl=${GHDL:-ghdl}
flags="--std=08 -frelaxed"
work=$(mktemp -d "${TMPDIR:-/tmp}/m2m-qnice-devices.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT

fail() {
   echo "RESULT: FAIL $1"
   exit 1
}
```

The script finds the repository from its own place, so it runs from any folder. It uses the GHDL that the runner names and falls back to the one in the `PATH`. Everything that the simulator writes goes into a temporary folder, which disappears at the end, and every check that goes wrong ends the script through `fail`.

A simulation that ends without an error has not necessarily finished its test. It also ends quietly when the stop time is reached, for example because the bench waits for an answer that never comes. So the bench reports a last line such as `qnice_csr_test: done`, and the script accepts the run only if this line is there.

### What makes a test worth having

- **It tests the real code.** Include the file, instantiate the entity, or cut the piece out on every run. A copy of the code in the test folder is right on the first day and drifts away from then on, and the test goes on saying `PASS`.
- **It knows the rule from somewhere else.** The expected result comes from the documentation, a formula, a model in another language or the original machine, and never from the output of the code. The C64 core, for example, compares its graphics chip cycle by cycle with the timing tables of the emulator VICE ([`C64MEGA65: CORE/vhdl/test/tb_vic_timing/`](https://github.com/MJoergen/C64MEGA65/tree/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/test/tb_vic_timing)). A bench that prints values for somebody to look at catches nothing, because nobody looks.
- **It reaches the interesting case, and it proves that it did.** The bench of the FIFO stub resets the FIFO at many different moments, because words get lost only if the reset hits a short window. At the end it demands that this really happened at least once: `assert gaps > 0 report "FIFO: no reset has cost a word"`. Without this line a change of the timing could make the bench pass without testing anything.
- **It was seen failing.** When you repair a defect, write the test first, run it against the defective code and see it fail. For a new feature, break the code on purpose, as the section about mutants shows.
- **It says what it leaves out.** A few lines in the head of the script or in a `README.md`: what is real, what is a model, what is not covered. The next reader decides with them whether a pass answers the question at hand.
- **It depends on nothing outside of the repository:** no other clone, no earlier commit, no file in your home folder. Otherwise it fails on the next computer.

### Tests in a core that changes the template

Your core is a copy of the template, and you change it as you need. The tests follow the code:

- **You remove a part: remove its test in the same commit.** If your core does not need `audio_volume.vhd`, for example, connect the sound of the core directly in `mega65.vhd` and delete the file, its test in `M2M/vhdl/tests/audio_volume/`, its line in `files.txt` and its entry in the four Vivado projects. First look with the command below the table "You changed X, run Y" which other tests name the file. Do not leave a failing suite behind: everybody learns to ignore it, and then overlooks the next failure, which matters.
- **You use no virtual drives: keep `vdrives.vhd` all the same.** Take the drives out of the menu ([The on-screen menu](menu.md#a-small-menu-complete) lists what else belongs to its lines), delete the instance in `mega65.vhd`, and set the constants that the comment above `C_VDNUM` in `globals.vhd` names. But leave the file and its entries where they are, because the simulation of the whole Shell and the suite `vhdl-stubs` read it, and without it the gate fails. A file that no other file instantiates takes no room in the FPGA.
- **You change a part: change its test with it.** Decide first whether the test is wrong or the code. If you adapt the expected output until the test passes, you have deleted the test.
- **You replace the demo core: clean up `CORE/vhdl/tests/`.** In `static/files.txt` the lines of the demo core are marked. The folders `demo_vga/` and `demo_rom/` test nothing but the demo, so they go with it. `menu_wiring/` and `flicker_free/` test your core and stay: write the lines of your menu into the tables of the first one, and the clocks and the raster of your machine into the head of the second one ([Porting](porting.md#phase-3-the-clock)).
- **You replace the menu of the demo core: change the scenarios with it.** They find a line by its text, so the ones that name a line of the demo fail. Put your texts in their place, and remove a scenario of a feature that your core does not have, its file and its entry in `suite.json`. `sim-fatal-lines` has the number of lines of the main menu in `LINES`.
- **You remove the examples of the demo core for a warning window or a remembered file: the suites notice it.** `shell-session`, `warnings` and `bank-depth` look for these examples and leave out what is not there. `sim-settings` and `sim-remembered` use them by name, so these two follow your menu like the other scenarios.
- **You change what the core needs at the start: look at `sim-boot`.** It is in the gate, and it starts your firmware with your `config.vhd`. It expects the line `Press Space to continue.` on the welcome screen, so change the text in its `check` if yours says something else. It switches the screen on in a copy of `config.vhd`, so a core with `WELCOME_ACTIVE` at `false` passes as well. If your core needs a ROM from the SD card (`C_CRTROMTYPE_MANDATORY`), every scenario needs a card with a short file of this name.
- **You add a port to `qnice_wrapper.vhd` or `vdrives.vhd`: add it to the port map in `M2M/rom/tests/fullsystem/tb/qsys_tb.vhd`.** If an input without a default value is missing there, the simulation does not start. A new file below one of the two goes into the list `VHDL` in `sim.py`.
- **You add an input with a record type to `framework.vhd`: tell the benches of `input-path` and `rtc-crossing` which value it gets.** Both connect the inputs that they do not use to a constant. They find one for bits, vectors and numbers by themselves, but not for a record. Add yours next to `C_VGA_ADJUST_OFF`, the constant for `qnice_vga_adjust_i`, in `M2M/vhdl/tests/input_path/run.py` and `M2M/vhdl/tests/rtc_crossing/run.py`.

## Things that break easily

- **The `RESULT` line has to be the last one.** A script that prints anything after it counts as failed, because the runner cannot know whether the text behind it is the report of a crash.
- **Some suites read VHDL as text.** `mmcm-tables` calculates each table from the parameters in the comment above it. `build-tcl` and `qnice-devices` look for constants in `globals.vhd`, and `CORE/m2m-rom/make_rom.sh` takes the numbers of drives and ROMs and the devices from there, the menu lines from `mega65.vhd`, and from `config.vhd` the menu groups, the settings without a line and the number of remembered files. `config-menu` reads `OPTM_GROUPS` and `RESET_KEEP` out of `config.vhd`. The suites that run the complete firmware in the emulator replace constants in copies of `config.vhd` and `globals.vhd`, and they stop with the name of a constant that is not there exactly once. If such a suite fails after you only renamed something or tidied up a comment, look there first. The simulation of the whole Shell replaces a few lines in copies of `config.vhd`, `vdrives.vhd` and some files of QNICE. If it does not find one of them, it stops and names it: adapt the function `changes` in `M2M/rom/tests/fullsystem/sim.py`.
- **The lists of exceptions are decisions.** `M2M/vhdl/tests/board_tops/check.py` begins with lists of pins and signals that may stay unused, and `boards.txt` names the files that some boards do not have. Each entry carries its reason. An entry that only silences a message hides the mistake that the check was made for.
- **The QNICE tools belong to one computer.** After you have copied a clone to another machine, or built it in a container, build them again. Otherwise the firmware suites fail with messages that have nothing to do with your change.
- **Two firmware test programs by hand at the same time destroy each other's result.** The assembler script `asm` writes a temporary file with a fixed name into the current folder. The suites do not use this script and are safe.
- **Leave the repository alone while a scenario runs.** `sim.py` compares the files below `M2M/`, `CORE/vhdl/` and `CORE/m2m-rom/`, without the tests, before and after the run and fails if one has changed, because a run must not write into them. It cannot know that you did it. And do not run one scenario twice at the same time, because both runs would use the same folder.

## How to test a change

This section is about the test tools themselves. For a change of anything else, the table "You changed X, run Y" above has the answer.

| You changed | Run | Time |
| --- | --- | --- |
| `run_tests.py` | `python3 run_tests.py run-tests` | 6 s |
| `check_firmware.py` in `M2M/tools/` | `python3 run_tests.py check-firmware firmware-carry` | 2 s |
| `check_xpr.py` in `M2M/tools/` | `python3 run_tests.py check-xpr-test vivado-projects check-sources check-sources-verilog project-vhdl project-verilog` | 30 s |
| `mmcm_tables.py` in `M2M/tools/` | `python3 run_tests.py mmcm-tables hdmi-modes hdmi-audio-clock pixel-clock-tables` | 45 s |
| `check_menu.py` in `M2M/tools/` | `python3 run_tests.py check-menu menu-rules make-config` | 2 s |
| `upgrading.py` in `M2M/tools/` | `python3 run_tests.py upgrade-cards upgrading-tool` | 30 s |
| `M2M/vhdl/tests/board_tops/check.py` | `python3 run_tests.py board-tops board-tops-test rtc-crossing` | 70 s |
| `check_sources.py` or `check_vhdl.py` in `M2M/tools/` | `python3 run_tests.py check-sources check-sources-verilog check-sources-ghdl project-vhdl project-vhdl-ghdl project-verilog check-vhdl check-vhdl-ghdl core-vhdl core-vhdl-ghdl framebuffer_budget menu-wiring` | 2 min |
| `CORE/tests/build_scripts/design_names.py` | `python3 run_tests.py build-tcl` | 10 s |
| `vhdl_reader.py` or `cut_entity.py` in `M2M/tools/` | all suites above, and `python3 run_tests.py qnice-devices input-path sdram hdmi-modes hdmi-audio-clock zoom-window interlace av-wiring genlock-picture flicker-free menu-wiring demo-rom core-flicker-free` | 10 min |
| `shell_emu.py`, `shell_emu.c` or `shell_devices.vhd` in `M2M/rom/tests/` | `python3 run_tests.py test-tools shell-session select-cancel select-post menu-action menu-shared menu-close reset-core warnings remember load-wait help-titles settings-file stack-room`, then `menu-key core-info remember-full` | 10 min |
| `testbed.py`, `mkfat32.py` or `menu_model.py` in `M2M/rom/tests/` | all suites with the folder `M2M/rom/tests` in the output of `--list`, because nearly all of them import one of these files, and `sim-drive` for the SD card of the simulation. `test-tools`, one of them, tests what `testbed.py` does when a test goes wrong | 20 min |
| `sim.py`, `results.py`, `cards.py` or `tb/` in `M2M/rom/tests/fullsystem/` | `python3 run_tests.py sim-boot`, then the scenarios that use what you changed | 1 min, and about 50 min for all 17 |
| a stub in `M2M/vhdl/tests/stubs/` | the complete gate, because other suites compile the stubs as well | a quarter of an hour or more |

## Where to read next

- [The README of the firmware tests](../../M2M/rom/tests/README.md): run and write a test of the Shell. [The README of the full-system simulation](../../M2M/rom/tests/fullsystem/README.md) does the same for a scenario.
- [The README of the board top check](../../M2M/vhdl/tests/board_tops/README.md) and [the README of the stubs](../../M2M/vhdl/tests/stubs/README.md): the rules, and what both cannot see.
- [Building](building.md) and [Timing closure](timing-closure.md): the stage after the tests.
- [The firmware](firmware.md), [The on-screen menu](menu.md), [Drives and loading](drives.md), [Memory](memory.md), [Video](video.md): each chapter has a section "How to test a change" for its subject.
- The head of `run_tests.py`: the format of `suite.json` in its shortest form.
- [`C64MEGA65: doc/developers/testing.md`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/doc/developers/testing.md): how a large core tests itself, with recordings of an emulator, benches made of pieces of `main.vhd`, and the original ROM of a disk drive that runs against the hardware description.
