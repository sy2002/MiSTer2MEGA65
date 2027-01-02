# Building: tools, firmware, bitstreams, releases

This chapter is for everyone who has to get from a fresh clone to a running core or to a release: an agent that has changed something, and the user who starts the build. Most agents work on a computer without Vivado, the program that makes the bitstream. So the chapter also shows how to split the work: what you can do without Vivado, what you ask your user to run, which lines you need back, and what these lines prove.

## The way from the sources to the MEGA65

A *bitstream* is the file that configures the FPGA, the programmable chip that is the heart of the MEGA65. It contains the whole machine: the core, the video and audio path, and QNICE, a small 16-bit CPU inside the FPGA that draws the on-screen menu and reads the SD card. QNICE runs a program of its own, the *Shell*, which is written in QNICE assembler and sits in a ROM of the bitstream. This program is the *firmware*. It has to be built first, because the bitstream contains it:

```
 firmware sources (.asm)          hardware sources (VHDL, Verilog)
          |                                      |
     make_rom.sh                                 |
          |                                      |
     m2m-rom.rom  ------------------------->  Vivado, started by build_all.sh
                                                 |
                                           mega65_r6.bit
                                            |         |
                  m65, over a JTAG adapter  |         |  coretool, called by make_release.py
                                            |         |
                          runs until power-off       M2M-DEMO-V1.0-R6.cor, a file for the
                                                     core selection menu of the MEGA65
```

There are four boards, R3, R4, R5 and R6, and each has its own Vivado project and its own bitstream:

| MEGA65 | Vivado project | Bitstream |
| --- | --- | --- |
| R3, R3A | `CORE/CORE-R3.xpr` | `CORE/CORE-R3.runs/impl_1/mega65_r3.bit` |
| R4 | `CORE/CORE-R4.xpr` | `CORE/CORE-R4.runs/impl_1/mega65_r4.bit` |
| R5 | `CORE/CORE-R5.xpr` | `CORE/CORE-R5.runs/impl_1/mega65_r5.bit` |
| R6, R6A | `CORE/CORE-R6.xpr` | `CORE/CORE-R6.runs/impl_1/mega65_r6.bit` |

Take only the bitstream of your own board, because the boards differ in their pins and in some of their chips. R5 and R6 have the same pins and the same chips as far as the template uses them, but each of the two has its own project.

## What you need

| | For everything except the bitstream | For the bitstream |
| --- | --- | --- |
| Computer | Linux, macOS, or Windows with WSL 2, the Linux inside Windows | Linux or Windows. There is no Vivado for the Mac, so a Mac needs a virtual machine with Linux |
| Programs | `bash`, `git`, a C compiler (`cc` or `gcc`), Perl, Python 3.9 or newer. For all quick tests also the VHDL simulators GHDL and nvc, Icarus Verilog, and `tclsh` | the same without the programs for the tests, and Vivado 2022.2 or newer |
| Time | seconds for the firmware, minutes for the tests | hours: four boards take a night |
| What you get | the firmware, the settings file, the results of the tests | `mega65_r3.bit` to `mega65_r6.bit` |

Vivado 2022.2 has written the four projects, as the second line of each `.xpr` file says. The free edition supports the FPGA of the MEGA65, an Artix-7 with the part number `xc7a200tfbg484-2`. The scripts of the template are `bash` scripts, and Vivado starts one of them itself. Linux has everything for this. On Windows, Vivado has to find a `bash`, and this is not tested.

For a release you also need `coretool`, and to load a bitstream over a cable `m65`. Both belong to the [MEGA65 tools](https://github.com/MEGA65/mega65-tools).

You need no MEGA65 to change, build and test the core in simulation. A MEGA65 shows what no simulation can show. With a *JTAG adapter*, a small board that connects the programming port of the FPGA with a USB port of your computer, a new bitstream runs a few seconds after it was built. Without the adapter you make a `.cor` file, carry it to the MEGA65 on an SD card and write it into the flash memory there.

A clone needs its *submodules*, other repositories that git puts into a folder of this one, each at a fixed commit. The only one in the template is `M2M/QNICE`, and your core adds the repository of the MiSTer core that it is made from. (The MiSTer is another computer with an FPGA, and many old machines exist as cores for it.) These lines load all of them:

```
git clone <address of your repository>
cd <name of your repository>
git submodule update --init --recursive
```

## The tools of QNICE

QNICE has its own repository, and the template contains it as the submodule `M2M/QNICE`: the VHDL of the CPU, an assembler, an emulator, and the *Monitor*, a small operating system with functions for text output, strings and the SD card. The firmware of the template is assembled together with these functions.

The assembler and the emulator are C programs. git holds only their sources, because a compiled program runs on one operating system: a file that a Mac has compiled does not start in a Linux machine. So every clone builds its own programs, in seconds:

```
CORE/make_qasm.sh
( cd M2M/QNICE/emulator && bash make.bash )
```

The first line builds everything that the firmware needs. The second one builds the emulator, which only the tests need. The order matters, because the emulator is compiled with a header file that `make_qasm.sh` makes.

| File below `M2M/QNICE` | What it is | Who needs it | Built by |
| --- | --- | --- | --- |
| `assembler/qasm` | the assembler | firmware, tests | `make_qasm.sh` |
| `assembler/qasm2rom` | turns the output of the assembler into the text file that Vivado reads into a ROM | firmware, tests | `make_qasm.sh` |
| `dist_kit/sysdef.asm`, `dist_kit/monitor.def` | addresses of the registers and of the Monitor functions, included by the firmware | firmware, tests | `make_qasm.sh` |
| `monitor/monitor.out` | the Monitor in the format that the emulator loads | tests that call Monitor functions | `make_qasm.sh` |
| `emulator/qnice` | runs QNICE programs on your computer | tests | `make.bash` |

`M2M/QNICE/tools/make-toolchain.sh` builds all of this and also a C compiler for QNICE. The template has no C code for QNICE, so you do not need this script.

Run the two lines again after an update of the submodule, and whenever another operating system has built its programs into the same folder. This happens when a Mac and its virtual machine share one clone: `build_all.sh` calls `make_qasm.sh` in the virtual machine, and afterwards the Mac finds Linux programs. `file M2M/QNICE/assembler/qasm` tells you for which system the assembler was built.

`make_qasm.sh` stops with an explanation if the submodule is empty, if there is no C compiler or no Perl, or if the path of the clone contains a space, which the scripts of QNICE cannot handle.

## The firmware

```
cd CORE/m2m-rom
./make_rom.sh
```

This takes a few seconds. You can also start the script from any other folder, for example with `CORE/m2m-rom/make_rom.sh` in the root of the repository. The last lines of the output are the ones that count:

```
qasm2rom: 24040 ROM lines written.
String ROM: 12109/16384 characters in 208 strings.
Shell ROM: 22873/28672 words.
Shell RAM: 103 words are free.
```

In this output the firmware of the demo core has 22,873 words, and there is room for 28,672. The messages of the firmware are not in this number: the line above it counts them, see [Files that the script writes](#files-that-the-script-writes). The limit comes from the address space of QNICE. The ROM starts at `0x0000`, and at `0x7000`, which is 28,672, the CPU does not see memory any more but a window of 4,096 words into the devices: the memory of the menu, the texts of `CORE/vhdl/config.vhd`, the RAMs of the core. The RAM with the variables starts at `0x8000`. A firmware that reaches into the window assembles without a complaint, and on the MEGA65 the CPU reads the content of a device instead of the code. So `make_rom.sh` counts the words and refuses a firmware that is too large.

The last line is about the RAM of QNICE, which the variables share with the memory of the menu, the list of the file browser and two stacks. A new variable, one more virtual drive or one more [remembered file](menu.md#files-that-the-core-remembers) takes some of the free words. If they do not suffice, the script stops with `the RAM is too small`, says how many words are missing, and names the constant that you lower by this number: `HEAP_SIZE` in `m2m-rom.asm`, the second one in the file, behind `#else`. The first one is for a firmware in the RAM. The script also prints the new line for this constant. Take it with the calculation in its comment, because the suite `menu-rules` compares the two. [The firmware](firmware.md#the-layout-of-the-ram) explains what this costs.

The script ends with status 0 if `m2m-rom.rom` is complete, and with status 1 after any problem: no assembler, a mistake in the assembler source, a constant in the VHDL that it cannot read, a missing table of an HDMI filter, a text that the string ROM cannot hold, too many words for the ROM or for the RAM, code in the RAM, or a variable in the ROM. After a problem there is neither `m2m-rom.rom` nor `m2m-strings.rom`, so nobody can build a bitstream with the firmware of yesterday by accident. If the assembler is missing, the message says what to do:

```
ERROR: QNICE assembler not found: M2M/QNICE/assembler/qasm and qasm2rom.
```

The last two problems are about the order in `m2m-rom.asm`: code and texts first, then the label `END_OF_ROM`, then the line `.ORG 0x8000`, with which the RAM begins, and behind it the variables. An `#include` at the wrong place breaks this order, and the assembler accepts it. But code in the RAM is not in the ROM file, so the firmware does not find it on the MEGA65, and every write to a variable in the ROM is lost. The message names the line in the listing of the assembler, here for a variable that somebody has put in front of `END_OF_ROM`:

```
ERROR: a variable stands in the ROM, where every write to it is lost:
       MY_VAR .BLOCK 1 (0x5948, line 24697 of m2m-rom.lis)
       Move it behind the line .ORG 0x8000 in m2m-rom.asm.
```

Look for the line `Shell ROM`, and not only at the status, because there is a second good ending. If the line `#define RELEASE` is missing in `CORE/m2m-rom/m2m-rom.asm`, the firmware is built for the RAM of QNICE, for a try without a new bitstream. The status is 0 as well, but the last line is `Firmware for RAM: N words including the variables; load m2m-rom.out via the QNICE Monitor.`, and the `m2m-rom.rom` of such a build does not belong in a bitstream.

### Files that the script writes

Hardware and firmware have to agree on some numbers, for example on the number of virtual drives, whose disks are image files on the SD card. These numbers stand in one place, the VHDL files in `CORE/vhdl`, and `make_rom.sh` carries them over into five assembler files in `CORE/m2m-rom`:

| File | Content |
| --- | --- |
| `osm_const.asm` | names for the lines of the menu (`C_MENU_*` in `mega65.vhd`), for the menu groups (`OPTM_G_*` in `config.vhd`), for the settings without a menu line (`OPTM_FLAG_*` in `config.vhd`) and for the devices of the core (`C_DEV_*` in `globals.vhd`) |
| `globals.asm` | from `globals.vhd`: `C_VDNUM` (virtual drives), `C_CRTROMS_MAN_NUM` (files that the user loads from the menu) and `C_CRTROMS_AUTO_NUM` (files that are loaded at the start), under the names that the firmware uses; from `config.vhd`: `OPTM_FLAGS` (settings without a menu line), `RMB_FILES` and `RMB_PATH_SIZE` (files that the core remembers, and the bytes for each of them), and `RMB_CFG_BYTES`, the product of the last two |
| `shell_fhandles.asm` | the memory for one open file per drive and per loadable file |
| `shell_fh_ptrs.asm` | a table with the addresses of these blocks |
| `shell_switches.asm` | the switch `REMEMBER_FILES` for the preprocessor, if `RMB_FILES` is not 0. Without it the firmware contains no code for remembered files |

For the demo core, which has three drives, two files that the user can load, no file that is loaded at the start, one setting without a menu line and one remembered file, `globals.asm` contains:

```
VDRIVES_MAX                 .EQU 3
CRTROM_MAN_MAX              .EQU 2
CRTROM_AUT_MAX              .EQU 1
OPTM_FLAGS                  .EQU 1
RMB_FILES                   .EQU 1
RMB_PATH_SIZE               .EQU 256
RMB_CFG_BYTES               .EQU 256
```

The third line shows a rule: in the first three lines a 0 becomes a 1, because the firmware reserves memory for at least one of each kind.

These are four lines of its `osm_const.asm`, one of each kind. The constants in the VHDL are `C_MENU_HDMI_ZOOM`, `OPTM_G_Drive_X`, `OPTM_FLAG_WARN_RAW` and `C_DEV_DEMO_VD`:

```
OSM_HDMI_ZOOM                   .EQU 47
OPTM_G_Drive_X                  .EQU 1
OPTM_FLAG_WARN_RAW              .EQU 0
DEV_DEMO_VD                     .EQU 0x0101
```

The firmware uses the names, so it follows by itself when a new menu line moves the ones behind it. The flags of the menu, for example `OPTM_G_HELP`, are not in the file: the script leaves out `OPTM_G_TEXT`, `OPTM_G_CLOSE` and all values above `16#FF#`.

Never edit these files, because the next run overwrites them. Change the constant in the VHDL and run the script.

The script reads the VHDL files line by line and does not understand VHDL. So write each of these constants on a line of its own, with a plain number: `constant C_VDNUM : natural := 3;`. Otherwise the build stops and names the constant:

- **Menu lines, menu groups and devices:** the message looks like this one: `ERROR: cannot read the constant C_MENU_HDMI_ZOOM in line 337 of ../vhdl/mega65.vhd.` The build also stops if there is no constant `C_MENU_*` or no `OPTM_G_*` at all. So keep at least one of each when you replace the menu of the demo core.
- **The numbers in `globals.asm`:** the message begins with `ERROR: cannot read the constant C_VDNUM from ../vhdl/globals.vhd.` It comes for `2 + 1` and for the name of another constant, which are both correct VHDL, and also if the constant is missing. A core without drives, without files to load or without such settings keeps the lines and writes 0.

The assembler leaves three more files, which help when you look for a mistake: `m2m-rom.lis` is the listing with the address of every line and a list of all labels at the end, `m2m-rom.def` has only the names and addresses of the Monitor functions, so look up a label of the firmware in `m2m-rom.lis`, and `m2m-rom.out` is the program with its addresses, in the format of the emulator and of the Monitor. `m2m-rom.rom` is a text file as well, with one word of 16 binary digits per line.

Two more files go into the bitstream, because the firmware keeps a part of its data in *block RAMs* of their own, memories inside the FPGA.

`m2m-strings.rom` holds the messages of the firmware, one character per line, written as two hexadecimal digits. `make_rom.sh` calls `M2M/tools/asm_strrom.sh`, which takes the messages out of the sources and prints `String ROM: 12109/16384 characters in 208 strings.` The build stops if they are too many, or if one of them breaks the rules for such texts. `m2m-strings.lis` is the listing of these messages as they stand in the sources. [The firmware](firmware.md#the-string-rom) explains the string ROM.

`video_filters.rom`, in the format of `m2m-rom.rom`, holds the tables of the HDMI filters. `make_rom.sh` calls `M2M/tools/make_filter_rom.sh`, which collects the tables from `M2M/video_filters` and prints `HDMI filter tables: 5/8 slots.` The other three slots are for tables of your core: write their files into the list `CORE_FILTERS` in `make_rom.sh`, see [Video](video.md#the-filters). The build stops if a table is missing, if it does not have exactly 256 numbers, or if there are more than eight.

Git ignores both files like `m2m-rom.rom`, and they are not in the Vivado projects: `M2M/vhdl/qnice_wrapper.vhd` names them.

### Vivado builds the firmware again

The four projects tell Vivado to run `CORE/m2m-rom/synth_pre.tcl` before every synthesis, and this file calls `make_rom.sh`. Three things follow from it:

- The bitstream always contains the firmware of the sources as they are at that moment, also the ones that you have not committed. A change of an `.asm` file needs a new bitstream, because the firmware is a part of it.
- A firmware that does not build stops the synthesis. It is quicker to find that out before, so run `make_rom.sh` after every change of an `.asm` file or of one of the constants above, and before you ask somebody for a build.
- The computer with Vivado needs an assembler for its own operating system. With an assembler of the Mac in a shared folder, the build ends with `cannot execute binary file` and `ERROR: assembling m2m-rom.asm failed.`

`synth_pre.tcl` also hides four groups of harmless warnings, because Vivado prints each message number only about 100 times and is silent afterwards. [From Quartus to Vivado](quartus-to-vivado.md#the-rule-that-saves-the-most-time) has the four and shows how to add a rule for the sources of your machine.

[The chapter on the firmware](firmware.md) explains the Shell itself, and how to try a new firmware on the MEGA65 without a new bitstream.

## The bitstreams of all boards with one command

Vivado needs two long steps for a bitstream. The *synthesis* turns the VHDL and Verilog into a network of the elements that the FPGA has, and the *implementation* gives each element a place on the chip and connects them. Afterwards Vivado computes whether every signal arrives in time. Two numbers tell the result: *WNS*, the worst setup slack, says how much time the slowest path has left before the next clock edge, and *WHS*, the worst hold slack, does the same for the path that is too fast. Both are in nanoseconds, and a negative number means that the board has missed timing: the core may work on one MEGA65 and fail on another, or fail when the machine is warm.

`build_all.sh` does all of this for one board after the other, without the windows of Vivado:

```
cd CORE
source /tools/Xilinx/Vivado/2025.1/settings64.sh
nohup ./build_all.sh > build_all.out 2>&1 &
```

The second line puts Vivado on the path; the folder depends on your installation. `nohup` and the `&` let the build run on when you log out, and `tail -f build_all.out` shows how far it is. `build_all.out` is a name that git ignores.

| Call | Effect |
| --- | --- |
| `./build_all.sh` | builds R3, R4, R5 and R6 |
| `./build_all.sh R3 R6` | builds only these boards, in this order |
| `./build_all.sh --no-reroll` | a board that has missed timing stays failed, see below |
| `./build_all.sh --help` | prints the description from the head of the script |
| `JOBS=8 ./build_all.sh` | tells Vivado to use up to 8 parallel jobs instead of 4, and in a re-roll 8 threads, which is the maximum there |
| `REROLL_MAX_MISS=0.1 ./build_all.sh` | only boards that miss by at most 0.1 ns get another try; the default is 0.3 |
| `STOP_WAIT=60 ./build_all.sh` | when you stop the run, Vivado gets 60 seconds to end by itself instead of 10 |

**To stop a run,** press Ctrl-C at the terminal. If it runs in the background, call `kill` with the number of `build_all.sh`, which the shell has printed at the start. Vivado starts processes of its own for the synthesis and the implementation, and they would go on for hours. So the script ends all of them, by force if they are still there after ten seconds. It starts no other board and no re-roll, it prints no summary, and its exit status is 130 after Ctrl-C and 143 after `kill`. This was tried with a program that acts like Vivado and not with Vivado itself, so look once with `ps -A | grep -i vivado` whether something is left.

### What happens in which order

1. The script checks the names of the boards and that `vivado` is on the path.
2. It runs `make_qasm.sh` and `make_rom.sh`. If one of them fails, the whole run stops here, before the first hour is spent.
3. For each board, Vivado runs `build_bitstream.tcl`, a script in Tcl, the script language of Vivado: synthesis, implementation and bitstream with the settings of the `.xpr` project, always from the start. Then this script checks WNS and WHS, and after that the *sign-off gates*. They have to do with the *constraints*, the lines in the `.xdc` files that tell Vivado how fast a clock is and which paths need special treatment. A constraint names a clock, a cell or a pin, and if somebody renames that object, the constraint has no effect any more and Vivado only warns. The gates look up the important objects in the finished design. They also read two results of Vivado that are neither in WNS nor in WHS: whether the bits of a word arrive close enough together when it changes to another clock (*bus skew*), and whether each part of the FPGA is made for the speed of its clock (*pulse width*). A board that fails does not stop the others.
4. When all boards are done, each board that has missed timing by a little is placed and routed again with other settings until it fits. This is the *re-roll*. [Timing closure](timing-closure.md) explains why a board can miss although nothing is wrong with the design, and what the gates check.
5. A summary closes the output. The exit status is 0 only if every board is OK.

`build_all.sh` reads the sources of a board when the build of that board starts, so do not change files in this clone while it runs. Otherwise R3 and R6 contain different versions of your core.

### Which files it leaves

| File in `CORE` | Content |
| --- | --- |
| `build_all.out` | the output of the whole run, if you started it as above; the summary is at the end |
| `build_R6.log` | the complete Vivado log of the board R6 |
| `build_R6_reroll.log` | the log of its re-roll, if there was one |
| `CORE-R6.runs/impl_1/mega65_r6.bit` | the bitstream |
| `CORE-R6.runs/impl_1/mega65_r6_reroll.txt` | which settings of the re-roll have won, if the bitstream comes from one |
| `CORE-R6.runs/synth_1`, `CORE-R6.runs/impl_1` | the folders of the two steps, with all reports of Vivado |

git ignores all of them.

### The RESULT line

The summary has one `RESULT` line per board, and more lines below it, indented, where there is something to explain. This is a summary of the Amiga core, in which the board R6 needed a re-roll:

```
RESULT R3 OK WNS=0.133346 WHS=0.031509 bit=CORE-R3.runs/impl_1/mega65_r3.bit
RESULT R6 OK after re-roll 2/15 (place_design ExtraTimingOpt, route_design Explore) WNS=0.093 WHS=0.055 bit=CORE-R6.runs/impl_1/mega65_r6.bit
    first pass: TIMING-FAILED WNS=0.201746 WHS=-0.008183
    REROLL R6 1/15 place_design ExtraPostPlacementOpt, route_design Explore: fail WNS=0.161 WHS=-0.017 (12 min)
    REROLL R6 2/15 place_design ExtraTimingOpt, route_design Explore: PASS WNS=0.093 WHS=0.055 (14 min)
```

These are all forms of the line in the summary of `build_all.sh`:

| Line | Meaning | What to do |
| --- | --- | --- |
| `RESULT R3 OK WNS=.. WHS=.. bit=..` | timing met, gates passed | use the bitstream |
| `RESULT R3 OK after re-roll 2/15 (..) WNS=.. WHS=.. bit=..` | the same, with the settings in the brackets | use the bitstream, it is as good as any other |
| `RESULT R3 FAILED synth_1: ..` | the synthesis failed; the text comes from Vivado | look for the first error in `build_R3.log`. It can also be the text of an assertion in the VHDL, a condition that has to be true, for example that the picture is not too large for the memory, see below |
| `RESULT R3 FAILED impl_1: ..` | the implementation failed, for example because the design does not fit into the FPGA | the same |
| `RESULT R3 FAILED - see build_R3.log` | Vivado ended without a result: it did not start, or it was killed | look at the end of `build_R3.log`, and search `build_all.out` for `Killed`: if the system has stopped Vivado, only this file says so |
| `RESULT R3 TIMING-FAILED WNS=.. WHS=..` | timing missed, and no re-roll; a line below says why not | see [Timing closure](timing-closure.md), the last section |
| `RESULT R3 TIMING-FAILED WNS=.. WHS=.. BUS-SKEW=..` | WNS and WHS are fine, but the bits of one word arrive too far apart, and there was no re-roll; the lines below name the constraint and say why not | the same |
| `RESULT R3 REROLL-FAILED none of 16 attempts met timing (..)` | timing missed in the first build and in every attempt | the same |
| `RESULT R3 REROLL-FAILED - see build_R3_reroll.log` | Vivado ended during the re-roll without a result | look at the end of that log |
| `RESULT R3 SIGNOFF-FAILED ..` | a constraint does not find its object, `main_clk` does not have the period that `signoff_gates.tcl` expects, or a clock is too fast for a part of the FPGA, for example for a block RAM; each problem has a `GATE` line below | read the `GATE` lines, see below, and never ignore them |

Vivado evaluates the assertions because the four projects switch on its option `-assert`. That a false one stops the synthesis rests on the documentation of Vivado and was not tried with a build of the template. You do not have to wait for a build, though: the suite `core-vhdl` finds a false assertion with `severity failure` in the VHDL of your core in a second. An assertion about a signal is a check for the simulator, and VHDL files of a MiSTer core can have some of these. Hide them from the synthesis, with `-- synthesis translate_off` in front and `-- synthesis translate_on` behind. The suite `build-tcl` names the files and lines, and [Memory](memory.md#the-frame-buffer-of-the-hdmi-scaler) explains the difference.

Most `GATE` lines name an object that is missing and the file with the constraint. Then repair the constraint, or the name in `CORE/signoff_gates.tcl`:

```
RESULT R4 SIGNOFF-FAILED WNS=0.312 WHS=0.036
    GATE R4: clock hr_clk missing (common.xdc)
```

The list of the template was written from the constraint files. If the first build of a core ends with such a line, check the name in the list before you suspect the design.

One gate compares two numbers, and you meet it as soon as your core gets a clock of its own. `main_clk` is the clock of the core, and `CORE/vhdl/clk.vhd` makes it. The template has two versions of this clock, the original one and one that is a little faster, so that the machine can [keep step with HDMI](clocks-and-resets.md#two-clocks-that-are-close-together). Vivado checks the timing with the faster one, and `CORE/signoff_gates.tcl` has the period of this clock in nanoseconds. Here somebody has changed `clk.vhd` to 32 MHz and forgotten the period, which is still the one of the demo core:

```
    GATE R6: main_clk has a period of 31.250 ns (clk.vhd, CORE.xdc), but signoff_main_clk_period says 18.475 ns, see signoff_gates.tcl
```

- If your core switches between two or more clocks, to follow HDMI or for PAL and NTSC, write the period of the fastest of them into `signoff_main_clk_period` at the top of `CORE/signoff_gates.tcl`: 1000 divided by the frequency in MHz. For the clocks of the C64 core this is `set signoff_main_clk_period 30.497`.
- If your core has one clock, write `set signoff_main_clk_period ""`, and delete the gate of the pin `CORE/hr_core_speed_reg/Q` in the same file. Without these two changes every build of such a core ends with `SIGNOFF-FAILED`. The gate then compares `main_clk` with the frequency in Hz in `CORE_CLK_SPEED` in `CORE/vhdl/globals.vhd`, and this has to be a plain number like `32_000_000`. The gate cannot read anything else, and then it says `CORE_CLK_SPEED of globals.vhd is not a plain number, so set signoff_main_clk_period in signoff_gates.tcl`. [A core with one clock](clocks-and-resets.md#a-core-with-one-clock) has the other places that change.

`python3 run_tests.py build-tcl` compares the same numbers in a few seconds and without Vivado. It is stricter than the gate: `CORE_CLK_SPEED` has to be right to the Hertz, and two clocks may be at most 1 percent apart, so it also finds a second clock that still has the numbers of the demo core. If your two clocks are farther apart on purpose, for example for PAL and NTSC, write a larger number of percent into `CLOCK_DISTANCE` at the top of `CORE/tests/build_scripts/test_build_tcl.py`. Run the suite after each change of a clock, and you do not lose a night.

A line that begins with `GATE R6: pulse width: cannot read the output of report_timing_summary` can be a mistake of the gate and not of your design. [Timing closure](timing-closure.md#the-sign-off-gates) says how you find out, and what you do then.

The other lines below a `RESULT` line are the reasons for a missing re-roll:

- `not re-rolled: --no-reroll`: you switched it off.
- `not re-rolled: the miss is larger than REROLL_MAX_MISS=0.3 ns`: this is a real timing problem, and another placement does not cure it.
- `not re-rolled: .. is missing or older than this build`: a *checkpoint* is missing, the state of the design that Vivado saves after a step. Usually somebody has changed the *implementation strategy* in the project, a named set of options for Vivado. It has to be `Performance_ExplorePostRoutePhysOpt` or another one that optimizes after the routing.

The line `BUS-SKEW R3: no constraints in this design, nothing was checked` is no failure. It tells you that one of the gates had nothing to look at.

**A bitstream file does not prove that the build was good.** Vivado writes `mega65_r3.bit` before the script looks at the timing and the gates, so the file is there after `TIMING-FAILED` and `SIGNOFF-FAILED`, too. And after a `FAILED` the file of an earlier build can still be in the folder. Only the `RESULT` line tells you whether you may use it. `make_release.py` reads it before it packs [a release](#a-release).

## A build in the Vivado IDE

The IDE is the program with windows, and it uses the same `.xpr` projects. It is the better tool when you want to look at a failing path or at the placement. Start it in the folder `CORE`, because it puts its own log files into the folder where it was started, and git ignores them only there. Then open the project of your board and choose "Generate Bitstream". The bitstream lands in the same place as with `build_all.sh`.

Three things are different:

- The IDE builds the firmware, but not the QNICE assembler. Run `CORE/make_qasm.sh` once before.
- It checks no sign-off gates and prints no `RESULT` line. Look at WNS and WHS of the run `impl_1` yourself, neither may be negative, and then check the gates with the five lines that [Timing closure](timing-closure.md) shows in its section about the IDE.
- It does no re-roll. The same section has the command that starts one for a board which has missed timing in the IDE. Started by hand, the script can also end with `RESULT R3 REROLL-FAILED CORE-R3.runs/impl_1/mega65_r3_opt.dcp not found`: a checkpoint of the build is missing, and there is nothing to continue from.

What you give to other people should come from `build_all.sh`, because nobody forgets the gates there. `make_release.py` warns about a bitstream from the IDE, unless it comes from a re-roll that you have started by hand, because the re-roll checks the gates itself.

Vivado writes into a project file when it saves it, also things that you did not change. Look at `git diff CORE/CORE-R6.xpr` before you commit a project, and take over only what you wanted to change. A source file that you add in the IDE is in one project only. It has to be in all four, and `python3 run_tests.py vivado-projects` tells you in less than a second whether it is. If only some of the boards need the file, as with `sdram.vhd`, which R3 does not have, write it with the names of these boards into `CORE/tests/projects/boards.txt`.

## A build on another machine

The usual case: an agent works on a computer without Vivado, and its user starts the build on another one. One round takes hours, often a night. So the agent finds everything that can be found without Vivado first, and sends all commands of this section in one message, also the ones for a failed build, with the condition for each. A failed build then costs one answer and not two.

### Before you ask for a build

1. Run the quick tests: `python3 run_tests.py gate`. This takes about three quarters of an hour on a computer that does other work at the same time, so start it in the background ([Testing](testing.md#the-short-answer)). The tests find, without Vivado, a VHDL or Verilog file with a mistake that a simulator notices, a source file that is missing in a project, and a forgotten port in one of the four *board tops*, the VHDL files `M2M/vhdl/top_mega65-r3.vhd` to `top_mega65-r6.vhd` that connect the core with the pins of a board. Read the last line of the output, `<n> passed, 0 failed, <m> skipped`, and not only the exit status: a suite whose tool is missing on your computer is skipped, and that is no failure. If your core has kept `.github/workflows/gate.yml`, GitHub runs the gate once more after the push of point 4, with all tools, and shows the result in the tab "Actions" of the repository ([Testing](testing.md#the-short-answer)). If something was skipped on your computer, wait for this result before you ask for the build.
2. Build the firmware with `make_rom.sh` and write down the number of words. You compare it later.
3. Commit everything. `git status --short` has to print nothing, because a file that is not in git does not exist on the other machine.
4. Push the commit, if your user has allowed it, or hand it over in another way that suits both of you. If you changed a submodule, its commit has to be pushed as well, and before yours. Otherwise the other machine finds the number of a commit that it cannot load.
5. Decide which boards you need. While you develop, the board of your user is enough. After a change of a board top, a constraint file or a project, ask for every board that it touches. If you want to know whether a bigger change fits everywhere, R3 and R6 are a good pair: R3 differs most from the others, with files of its own for the audio output and for the helper chip MAX10. A release needs all four.

If both machines share one folder, for example a Mac and its virtual machine, you do not have to push. Commit nevertheless, otherwise nobody can say later which version was built. Nobody may change a file in this folder during the build, and the QNICE programs belong to the machine that has compiled them last.

### What you ask your user to do

Before the first build on a machine, ask three questions: in which folder is the clone, in which folder is Vivado, and are there a C compiler and Perl? If there is no clone yet, the three lines in [What you need](#what-you-need) make one. `build_all.sh` builds the QNICE assembler first and stops without the compiler or without Perl.

Write the commands ready to copy, with the real names of the folders and of your branch. The first two lines look whether the clone is clean:

```
cd <clone>
git status --short
```

The second line has to print nothing. If it prints a file, somebody has changed this file or git does not know it, and the build would contain something that you have never seen. The usual reason is Vivado, which writes into the `.xpr` files when somebody works with the IDE. `git pull` does not complain about it as long as your commit has not changed the same file. `git checkout CORE/CORE-R6.xpr` throws such a change away, so ask your user first whether it was made on purpose.

With a clean clone, these lines start the build:

```
cd <clone>
git fetch
git checkout <branch>
git pull
git submodule update --init --recursive
cd CORE
source <Vivado folder>/settings64.sh
( git rev-parse --short HEAD; git status --short ) > build_version.log
nohup ./build_all.sh R3 R6 > build_all.out 2>&1 &
```

`git pull` alone does not change the content of a submodule, so the line with `git submodule update` is necessary. The line with `build_version.log` writes down the commit and the state of the clone at the start of the build. Afterwards it is too late for that, because Vivado may have written into a project file during the build. git ignores this file, like all files with the name `CORE/build_*.log`.

When the build has ended, ask for the output of these lines:

```
cd <clone>/CORE
cat build_version.log
grep "Shell ROM" build_all.out
sed -n '/^=== Summary/,$p' build_all.out
```

This is the commit, the size of the firmware, and the summary with the `RESULT` lines and everything below them, the `GATE` lines included. It is short enough to be typed off a screen or sent as a picture.

If a board has `FAILED`, you also need the errors, the serious warnings, and the end of the log:

```
grep -n -m 10 -E "^ERROR|Killed|bad_alloc" build_R6.log
grep -n -m 20 "^CRITICAL WARNING" build_R6.log
tail -n 30 build_R6.log
grep -n "Killed" build_all.out
```

The errors and the warnings are two commands, because twenty warnings in front of the first error would hide it. `Killed` and `bad_alloc` mean that the computer had not enough memory, and then the log may have no line with `ERROR` at all. If the system has stopped Vivado itself, the word `Killed` is only in `build_all.out`. Give the machine more memory, if it is a virtual one, and look at your last change: in the C64 core, a VHDL generic with a default value as large as a whole memory made Vivado run out of memory.

If a board has missed timing and the re-roll did not help, ask for the failing path. The report is in the folder of the run:

```
grep -n -m 3 -A 40 "Slack (VIOLATED)" CORE-R6.runs/impl_1/mega65_r6_timing_summary_postroute_physopted.rpt
```

If your core fills most of the FPGA, ask for the two numbers that show how full it is:

```
grep -E "Slice LUTs|Block RAM Tile" CORE-R6.runs/impl_1/mega65_r6_utilization_placed.rpt
```

A *block RAM tile* is one of the 365 memory blocks inside the FPGA, and *LUTs* are the small tables that all logic is made of. The Amiga core uses 364 or 365 of the block RAM tiles, depending on the build.

### How you judge the answer

First make sure that the answer is about your version. `build_version.log` has to contain one line, your commit. Every further line is a file that was changed on the other machine, and then you do not know what was built. The number in `Shell ROM: N/28672 words.` has to be the one that you wrote down, because the same sources give the same number. The line can appear more than once, because Vivado builds the firmware again for each board. Then look for one `RESULT` line for each board that you asked for. A missing board is not a good board.

Each kind of result proves something, and leaves something open:

| What you have | What it proves | What stays open |
| --- | --- | --- |
| the firmware builds | the assembler accepts the code, and it fits into the ROM | whether it does the right thing |
| `run_tests.py gate` passes | what the suites check, in simulation | whether Vivado accepts the design |
| `RESULT R6 OK ..` | the design fits into the FPGA, every timed path is fast enough, and the constraints that the gates know find their objects | whether the core works |
| somebody has used the core on a MEGA65 R6 | what was tried there | everything that was not tried, and the other boards |

"Gate" means two things in this repository. `run_tests.py gate` is a group of quick tests without Vivado, and the workflow `gate` on GitHub runs the same group. A `GATE` line comes from the sign-off gates, which look at a design that Vivado has finished.

Check one more thing if your core fills a ROM from a file with the Verilog command `$readmemh` or `$readmemb`, as the Amiga core does with the microcode of its CPU. Vivado only warns if it does not find such a file, and the memory is then empty: the bitstream is built, meets timing, and the CPU in it does nothing. `grep "readmem" build_R6.log` shows what happened, and each of your files needs a line that contains `is read successfully`. The name of the source file with the command may stand behind it, in square brackets.

### How you report it

Say which boards were built, from which commit, and what has not happened. For example:

> Built for R3 and R6 from commit `1a2b3c4`: timing met on both, sign-off gates passed, R6 after a re-roll. R4 and R5 are not built. Not tested on hardware.

"It works" is a sentence for something that somebody has seen on a MEGA65. Before that, "simulated", "not synthesized" and "not tested on hardware" are the right words, because your user needs them to decide whether other people can get this version.

## From the bitstream to the MEGA65

There are two ways. Your user takes one of them, because it needs the machine.

**Over JTAG.** The program `m65` of the [MEGA65 tools](https://github.com/MEGA65/mega65-tools) sends a bitstream over the JTAG adapter into the FPGA, and the core starts at once:

```
m65 -q CORE/CORE-R6.runs/impl_1/mega65_r6.bit
```

`-q` means: load this file and quit, for cores that are not the MEGA65 itself. The hardware manager of Vivado can load the file as well. The FPGA forgets the bitstream when the power goes off, so nothing on the machine is overwritten. This is the way for development.

**As a `.cor` file.** The MEGA65 has a flash memory with several slots for cores, and a menu for them, which appears when you hold the <kbd>No Scroll</kbd> key while you switch the machine on. The menu does not read `.bit` files. It wants a `.cor` file: the bitstream, and in front of it a header with the name and the version of the core and the board that it is for. `make_release.py`, described below, makes the `.cor` files of a release. For a single file, call `coretool` from the same MEGA65 tools yourself, here in the root of the repository:

```
coretool -B ~/Desktop/demo-r6.cor --bit CORE/CORE-R6.runs/impl_1/mega65_r6.bit --target mega65r6 --bit-name "MiSTer2MEGA65 Demo Core" --bit-version "V1.0"
```

`--target` is `mega65r3`, `mega65r4`, `mega65r5` or `mega65r6`. A core that can start a cartridge by itself, as the C64 core does, also needs `--flags` and `--caps`; `CORE/release.toml` has a place for them.

## The settings file on the SD card

The core remembers what the user has selected in the menu, and on his wish also the disk images and cartridges that he uses, in a file on the SD card. The constant `CFG_FILE` in `CORE/vhdl/config.vhd` has its name, `/m2m/m2m-demo-V1.0.cfg` in the demo core, and `SAVE_SETTINGS` switches the feature on or off.

The firmware can change the bytes of an existing file, but it cannot create a file or change its length. So the file has to be on the card before the core starts, and it needs the right size from the beginning. The size follows from constants in `config.vhd`: one byte per line of the menu (`OPTM_SIZE`), one byte per setting that has no line in the menu (`OPTM_FLAGS`), and 256 bytes for each file that the core can remember (`RMB_FILES`). For the demo core these are 114 + 1 + 256 = 371 bytes. `make_config.sh` makes the file:

```
M2M/tools/make_config.sh ~/Desktop/m2m-demo-V1.0.cfg auto
```

Copy the file to the SD card, for the demo core into the folder `/m2m`: folder and name have to be the ones in `CFG_FILE`. Let the script write into a folder outside of the clone, as here, or at once onto the card. In the clone, git ignores a file with the ending `.cfg` only in the root and in `M2M/tools`, and in every other folder `git status` shows it from then on. A `.cor` file is not ignored anywhere.

`auto` reads the constants from `config.vhd` and calculates the size. You can start the script in any folder. With a wrong argument, or if it cannot read one of the constants, it says so and ends with status 1. All bytes of the new file have the value `0xFF`. The Shell takes a file that starts with `0xFF` as new: it uses the default settings of `config.vhd`, and writes the settings of the user into the file later. In a used file, each byte of a menu line is 0 or 1, for a line that is not selected or selected. [The on-screen menu](menu.md#the-settings-file) explains the rest of the file.

A file with another size is ignored, and the core starts with its defaults and saves nothing. The log of the firmware, which you can read over the JTAG adapter, then says `Corrupt config file:` and the name. Nothing on the screen tells the user, so make a new file whenever one of these constants has changed.

A file with the right size can be wrong as well. If you replace a menu line with another one, the size stays the same, but a byte now means something else. This is why the version is a part of the file name, in the demo core as in the C64, the Amiga and the Game Boy core. Every version then starts with a file of its own, and two versions can live on one SD card.

## A release

A release is a folder with everything that a user needs: a `.bit` and a `.cor` file for each board, the settings file, and the release notes. `make_release.py` in the root of the repository puts it together from bitstreams that already exist. It does not start Vivado.

```
python3 make_release.py V1.0 ~/Desktop
```

For the demo core this makes the folder `~/Desktop/M2M-DEMO-V1.0` with these files:

```
M2M-DEMO-V1.0-R3.bit   M2M-DEMO-V1.0-R3.cor
M2M-DEMO-V1.0-R4.bit   M2M-DEMO-V1.0-R4.cor
M2M-DEMO-V1.0-R5.bit   M2M-DEMO-V1.0-R5.cor
M2M-DEMO-V1.0-R6.bit   M2M-DEMO-V1.0-R6.cor
m2m-demo-V1.0.cfg      VERSIONS.md
```

A third argument such as `R3,R6` takes only these boards, and `--verbatim` prints every step. `--help` explains the rest.

`--force` writes into a release folder that already has files. It deletes the `.bit` and `.cor` files of the boards that it packs before it makes the new ones, so a run that ends with an error leaves no old core file next to a new bitstream. The files of other boards from an earlier run stay there, and the script names them in a warning, because nobody has checked them in this run. Delete the folder first if you want to be sure that a release does not contain boards from two different builds.

### What the script checks

It stops, with a sentence that names the reason, if

- the name of the version does not follow the rules: `V1` or `V1.1` for a release, `WIP-V1-A6` for the sixth alpha version on the way to V1, `WIP-V1-B1` for a beta version, and an `X` with a number behind them for a test build in between, `WIP-V1-A13X1`. `--ignore` allows other names;
- neither `coretool` nor the older `bit2core` is installed, the programs that make a `.cor` file;
- the version is not the one in `CORE/vhdl/config.vhd`, which the core shows to the user;
- the core opens another settings file (`CFG_FILE` in `config.vhd`) than the one that the release contains (`filename` in `CORE/release.toml`), because the core would not find its file and would not save the settings of anybody;
- an alpha or a beta version has no line in the table of `doc/inofficial.md`, or the commit in this line does not exist. This check is off in the template, and `inofficial_md` in `release.toml` switches it on;
- a bitstream is missing, or the release folder exists and is not empty;
- the build of a board failed. It then writes nothing and shows the lines that say why:

```
[FAIL] Failed build: R4. Nothing was written.
  RESULT R4 SIGNOFF-FAILED WNS=0.312 WHS=0.036
      GATE R4: clock hr_clk missing (common.xdc)
```

The result of a board is the last `RESULT` line in `CORE/build_R4_reroll.log`, or in `CORE/build_R4.log` if there was no re-roll. It counts only if the log belongs to the bitstream, and the script finds this out from the times of the two files and the times inside of them. A log that ends in the middle comes from a build that was stopped, and counts as failed. If you want to give a failed build to one person as a test, `--allow-failed-build` packages it, with a warning in the summary.

A bitstream from the Vivado IDE has no result, unless a re-roll by hand has made it and left the file `mega65_r4_reroll.txt` next to it. Without a result the script packages the bitstream with a warning that names the board and says what to check, but it stops if the timing report of Vivado shows a violation. The same warning comes after you have copied the folders to another computer and the copy has lost the times of the files.

It does **not** check whether the bitstreams belong to this version. It takes the file that is in `CORE/CORE-R3.runs/impl_1`, also one that was built from an older commit. If you package all boards, it warns about files that were not built today, and that is all. So the order matters:

1. Write the new version into `config.vhd` and the release notes into `VERSIONS.md`, and commit. The version has to be there before the build, because the build puts it into the bitstream. The `VERSIONS.md` that comes with the template is the changelog of the template, so replace it with one for your core.
2. Build all four boards from this commit with `build_all.sh`, and go on only if all four `RESULT` lines say `OK`.
3. Run `make_release.py` in the same clone, because it reads the logs of the build there.

The script publishes nothing. Tagging the commit, a release on GitHub and the upload to the [MEGA65 Filehost](https://files.mega65.org), where the users look for cores, are steps of your user.

### The settings: `CORE/release.toml`

The script is the same for every core. What belongs to your core is in `CORE/release.toml`:

| Section and key | Meaning |
| --- | --- |
| `[core]` `file_base` | the beginning of all file names, and of the name of the folder |
| `[core]` `display_name` | the name of the core in the core selection menu of the MEGA65 |
| `[core]` `boards` | the boards that you release |
| `[version]` `check`, `file` | how and in which file the script finds the version of the core: `core_version_constant`, `regex` or `none` |
| `[version]` `constant` or `pattern` | the name of the VHDL constant, or the regular expression |
| `[cor]` | additional options for `coretool` and `bit2core`, empty for most cores |
| `[shell_config]` `enabled`, `filename` | whether a settings file is part of the release, and its name; `{version}` stands for the version |
| `[release_notes]` `versions_md` | `VERSIONS.md` is `required`, `optional`, or not packaged (`skip`) |
| `[alpha]` `inofficial_md` | the same for `doc/inofficial.md`, for alpha and beta versions |
| `[cleanup]` `stale_files` | old files that `--force` removes from the folder |

The version of the core stands in one constant of `CORE/vhdl/config.vhd`, and all other texts are made from it:

```vhdl
constant CORE_VERSION : string := "V1.0";
constant CFG_FILE          : string := "/m2m/m2m-demo-" & CORE_VERSION & ".cfg";
constant CORENAME          : string := "M2M DEMO CORE " & CORE_VERSION;
```

So the `release.toml` of the demo core has `check = "core_version_constant"` with `constant = "CORE_VERSION"`, and `filename = "m2m-demo-{version}.cfg"`. `CORE_VERSION` has to be a plain text on one line, because the script reads it. The name of the settings file is in two places, `CFG_FILE` and `filename`. The script reads both and compares them. For this, `CFG_FILE` has to consist of texts and string constants of `config.vhd`, joined by `&`; with anything else the script stops and says so. A core with its version in another place takes `regex`.

### Steps of your own: `CORE/release_hooks.py`

If your core needs more than `release.toml` can say, write the file `CORE/release_hooks.py`. The template has none. `make_release.py` calls two functions of it, if they exist:

- `validate(ctx)` runs before anything is written. Check here what only your core knows, for example whether a file that belongs to the release is there.
- `after_package(ctx)` runs when the folder is complete, and returns a list of the files that it has added. The Amiga core adds its manual with the pictures.

`ctx` knows the root of the repository (`ctx.repo`), the release folder (`ctx.out`), the version (`ctx.version`) and the boards (`ctx.targets`), and `ctx.die("..")` stops the release with a message. An error in one of the two functions stops the release as well. Do not change `make_release.py` for your core: with the hooks you can still take over a newer version of the script.

## Things that break easily

- Judge a build by its `RESULT` line and never by the bitstream file, because the file is also there after a build that has missed timing.
- Change nothing in the clone while `build_all.sh` runs, because each board reads the sources when its own build starts.
- Change the numbers for the firmware in the VHDL files of `CORE/vhdl` and never in the generated `.asm` files, because the next build writes those again. Write them as plain numbers on a line of their own, because `make_rom.sh` does not understand VHDL.
- Build the QNICE programs again when another operating system has used the clone, because a compiled program runs on one system only.
- Add, rename and remove a source file in all four projects in the same commit, because the forgotten board fails only when somebody builds it, maybe months later. A file for some of the boards only goes into the projects of these boards and into `CORE/tests/projects/boards.txt`.
- When you rename something that a timing constraint names, change the constraint and `CORE/signoff_gates.tcl` in the same commit. The constraint has no effect otherwise, and the gate stops the build. The suite `build-tcl` finds the forgotten place before the build.
- When you change a clock in `clk.vhd`, change `CORE_CLK_SPEED` and `signoff_main_clk_period` with it, and run `build-tcl`, which compares both with `clk.vhd`. The sign-off gate at the end of a build looks only at the period, so in a core with two clocks it does not notice a wrong `CORE_CLK_SPEED`.
- Set the version in `config.vhd` before the build of a release, because `make_release.py` reads the source file and cannot look into the bitstream.
- Make a new settings file when the number of menu lines, of settings without a line or of remembered files changes, because the core ignores a file with another size and then saves nothing. And give the core a new version when lines have changed their places, because a file with the right size can be wrong as well.

## How to test a change

The build scripts have tests that need no Vivado. They run with `python3 run_tests.py <name>`:

| You changed | Suite | Time | What it does |
| --- | --- | --- | --- |
| `CORE/build_all.sh` | `build-all` | 12 seconds | runs the script with a program that only acts like Vivado, compares every form of the summary, and stops the script in the middle of a build in every way that a user has |
| `build_bitstream.tcl`, `reroll_bitstream.tcl`, `signoff_gates.tcl`, `synth_pre.tcl`, a clock, a constraint file, the name of an instance or a register, an assertion about a signal | `build-tcl` | 10 seconds, needs `tclsh` | runs the Tcl scripts with stand-ins for the Vivado commands, compares the gates with the constraint files and with `CORE/vhdl/clk.vhd`, looks for every name of a constraint in the VHDL files, and finds assertions about signals, which must not reach the synthesis. It does not evaluate any assertion |
| `make_release.py`, `CORE/release.toml` | `make-release` | 20 seconds | packs a release in a temporary folder, with small files as bitstreams and a stand-in for `coretool`, and tries every result of a build that the script has to refuse. It uses your `release.toml` and your `config.vhd`, but not your `release_hooks.py` |
| `CORE_VERSION`, `CFG_FILE`, `[shell_config]` in `release.toml` | `release-names` | 3 seconds | packs small releases with names of the settings file that fit and with names that differ, and compares the two names of your core |
| the menu, or `M2M/tools/check_menu.py` | `menu-rules`, `check-menu` | a second | the first one is [the menu checker](menu.md#the-menu-checker) with your menu and the option `--strict`, the second one tries it with small menus that have one mistake each |
| a file list in a `.xpr` project | `vivado-projects` | less than a second | compares the four projects with each other and with the files on the disk |
| a VHDL file of the core, an assertion in it | `core-vhdl` | 1 second, needs `nvc` | reads the VHDL files of the core and *elaborates* the core for R3 and R6: it puts all parts together from the top down and checks whether they fit. Then it evaluates the assertions, so it finds a false one with `severity failure` before the build |
| a VHDL file, or a file list | `project-vhdl` | 5 seconds, needs `nvc` | reads every VHDL file of the four projects and elaborates the complete design of each board, without evaluating assertions |
| a Verilog file, or a file list | `project-verilog` | less than a second, needs `iverilog` | reads every Verilog file of the projects |
| `CORE/m2m-rom/make_rom.sh` | `make-rom` | one to two minutes, needs the QNICE tools | builds the firmware and compares the names in `osm_const.asm` with the VHDL files, builds one with a filter table of a core, and then builds broken ones that the script has to refuse, among them one that is too large for the ROM, one that is too large for the RAM, one with code in the RAM and one with a variable in the ROM |
| `M2M/tools/make_config.sh` | `make-config`, `settings-file` | a second, and 45 seconds with GHDL and the QNICE tools | the first one calls the script from several folders, with right and with wrong arguments. In the second one the complete firmware loads and saves its settings with a file that the script has made |
| `M2M/tools/asm_strrom.sh` | `strrom-tool` | 15 seconds, needs the QNICE tools | gives the script many small programs, good ones and broken ones, and looks at the ROM files and the messages |
| `M2M/tools/make_filter_rom.sh`, `M2M/video_filters/convert.py`, a filter table | `video-filters` | 2 seconds | makes the tables of the folder again and compares them, collects them for the block RAM, and tries wrong tables that both tools have to refuse |

None of them starts Vivado. An option or a command that Vivado does not know, and a name in the gates that is different in the finished design, show only in a real build. So after a change of one of the Tcl scripts, ask for a build of one board before you rely on it.

The logs and reports in the suite `make-release` are written after public ones, and `make_release.py` was not tried with the files of a real build. So read its summary at your first release.

`make_qasm.sh` has no suite. After a change, rename `M2M/QNICE/assembler/qasm`, run the script and build the firmware. On GitHub the workflow `.github/workflows/gate.yml` starts the script with every push, before [the gate](testing.md#the-short-answer), so a mistake that only shows on Linux stops the run there.

## Where to read next

- [Timing closure and the re-roll](timing-closure.md): when a board misses timing or a gate fails.
- [Testing](testing.md): the test runner, all kinds of tests, and how to write one.
- [The firmware](firmware.md): what the Shell does, and how to debug it on the MEGA65.
- [Architecture](architecture.md): what is in the four board tops and in the files that they share.
- For a core that has no such scripts yet: the cards on [the build with one command](../upgrading/tool-build-one-command.md), [the end of a build with Ctrl-C](../upgrading/tool-build-ctrl-c.md), [the assertions in the synthesis](../upgrading/tool-synth-assertions.md), [the QNICE assembler of a fresh clone](../upgrading/fix-qasm-bootstrap.md), [the size check of the firmware](../upgrading/fix-rom-ceiling-guard.md), [the release script](../upgrading/tool-release-packager.md) and [its check of the build results](../upgrading/fix-release-build-result.md).
- The files to open first: `CORE/build_all.sh`, `CORE/build_bitstream.tcl`, `CORE/m2m-rom/make_rom.sh` and `CORE/release.toml`. Each one starts with a description of what it does.
