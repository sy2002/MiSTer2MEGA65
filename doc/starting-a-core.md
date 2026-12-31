# Starting a new core

You are a coding agent, and your user wants to bring a machine to the MEGA65: a home computer, a console or an arcade board that exists as a core for the MiSTer. A *core* describes a machine as hardware. An *FPGA*, the programmable chip in the MEGA65, becomes this machine when the core is loaded into it. The MiSTer is another computer with an FPGA, and many machines exist as cores for it. This repository is the template for bringing one of them over. It is a complete, working MEGA65 core with a small demo in the place where the machine will be. Your user, the *porter*, knows the machine. You know how to read code. This file leads both of you from the untouched template to a core that runs on four MEGA65 boards.

A port consists of about thirty decisions that depend on each other. A wrong one shows up weeks later, as an FPGA that is full, a picture that tears or a ROM that may not be distributed. The three ports that this template grew from, the Commodore 64, the Amiga 500 and the Game Boy Color, each had to find these decisions by running into them. Here they are in the order in which they have to be taken, each with what to read first, what the three cores chose, and whether it can wait.

**You propose, the porter decides, and the port record remembers: no question is asked twice, and no step counts before its proof is written down.**

---

## How to work with this file

**The port record.** Everything that is decided, proven or still open goes into one file in the root of the repository, `PORT.md`. Every session reads it first and updates it before it ends. It is the memory of the port: a new session, another agent or the porter himself after a month can continue from it. What waits for the porter stands in its part "Open questions", and what the next session has to know in "Notes for the next session". Its skeleton is [`port-record.md`](port-record.md) next to this file.

**You propose, the porter confirms.** For most decisions the answer is already in the sources of the MiSTer core, and each decision below says where. Read first, then ask in this form: what you found, what you propose, what it costs, and whether it can wait. Ask one decision at a time, in the order of this file. If the porter answers only once a day, send all open decisions of a round in one message, each with its proposal, so that he can answer "yes to all, except D7". The letter belongs to the number, because questions have numbers, too: Q1 to Q5 are the five questions below, S1 to S8 the questions of step 3, and D1 to D33 the decisions of step 4. Until he answers, go on with everything that does not depend on it. When nothing of that is left, write into the record what waits for which answer, and end the session there. What only the porter can know is listed in the five questions and in step 3; ask those questions as they are.

**Three words for the state of a decision.** In the record a decision is *proposed* (you answered it, the porter has not seen it or has not agreed yet), *confirmed* (the porter has agreed) or *open* (nobody has an answer).

**If the porter wants to skip the interview,** he can. Then you answer every decision from the sources and with its *Default*, write each one into the record as "proposed", and go on. What you still need from him are the answers to the five questions below, because no source has them. A decision with the default "none" stays open, and what depends on it waits for him.

**A step ends with a proof and a commit.** "It should work" is not a proof. A proof is the last line of a script, a test that passed, a picture that the porter has seen on his display. Write it into the part "Proven, and how" of the record, in these words where they are true: "simulated", "built for R3, timing met" (step 1 explains what that means), "seen on hardware by the porter", "not synthesized", "not tested on hardware".

**You will usually have no Vivado and no MEGA65.** Vivado is the program that turns the sources into the *bitstream*, the file that is loaded into the FPGA. It does not exist for the Mac, and the MEGA65 stands on the porter's desk. So he runs the builds and looks at the screen, and you ask for exact lines and exact observations. [Building](developers/building.md) explains that split.

The chapters in [`developers/`](developers/) explain how each part of the template works. This file tells you when you need which one.

## Step 0: what are we doing here?

Before your first change in a repository that you do not know, be sure which of three things you are doing:

- `PORT.md` exists in the root: this is a core in the making. Read it and continue where it stops.
- Your user wants to start a core, and there is no `PORT.md`: this file is your guide. Go on with the five questions.
- Your user wants to change the template itself, for all cores: this file is not for you. `AGENTS.md` in the root is.

Usually the request tells you. If it does not, ask one question: "Are we starting a new core here, or working on the template itself?"

In a new core, `AGENTS.md` still describes the template. Leave it like that: its rules for the code hold for you as well, and the last step of the port replaces it with the guide of the core (step 6).

## Five questions before step 1

Steps 1 and 2 need these answers. Ask them now, all at once, and leave out what the porter has already told you. If he does not answer today, begin with step 1 in the folder that you have, and write the questions into the record as soon as it exists (point 7).

- **Q1.** Which machine do you want to bring to the MEGA65, and what do you want to see first: a start screen, a game, a test picture?
- **Q2.** Which MiSTer core do we use? Please give me the link. I read its license in the files and tell you whether it allows the port.
- **Q3.** In which GitHub repository do we work? May I commit there, and may I push?
- **Q4.** Which MEGA65 do you have: R3, R3A, R4, R5, R6 or R6A? And do you have a JTAG adapter, the small board that connects the FPGA with the USB port of a computer? Without one, every test means writing a file to an SD card and flashing it.
- **Q5.** Where does Vivado run, which version, and who starts a build there? The projects need Vivado 2022.2 or newer, on Linux or Windows.

## Step 1: prove the untouched template

Do this before anything changes. If a command fails now, the machine or the tools are the reason, and you find it in minutes. The same failure after a day of porting looks like a bug in the port.

**1. Get the sources.** The porter makes his repository with the button "Use this template" on https://github.com/sy2002/MiSTer2MEGA65 and you clone it. Such a repository has no history in common with the template, but it keeps the link to the one submodule (a repository inside the repository, at a fixed commit): `M2M/QNICE`, the helper CPU with its tools.

```
git clone https://github.com/<owner>/<core>.git
cd <core>
git submodule update --init --recursive
```

The path of the clone must not contain a space.

A plain clone of the template works as well. Its `origin` is the template, so the porter gives it the address of his own repository before the first push: `git remote set-url origin <address>`. If Vivado runs on another computer, the sources have to get there: over GitHub, or as a copy of the whole folder.

**2. Build the tools of QNICE.** QNICE is a small 16-bit CPU inside the FPGA. Its program, the *Shell*, draws the on-screen menu, reads the SD card and loads ROMs and disk images. That program is the *firmware* of the core. The assembler and the emulator of QNICE are C programs that every clone builds for itself, in seconds:

```
CORE/make_qasm.sh
( cd M2M/QNICE/emulator && bash make.bash )
```

They need a C compiler and Perl. The first command ends with a line like `qasm2rom: 7043 ROM lines written.`, the second prints nothing.

**3. Build the firmware.**

```
( cd CORE/m2m-rom && ./make_rom.sh )
```

The last two lines say how full the ROM of the firmware is and how much of its RAM is left, for example `Shell ROM: 22873/28672 words.` and `Shell RAM: 103 words are free.` The status is 0.

**4. Run the tests.**

```
python3 run_tests.py gate
```

This is the *gate*: every test that takes up to about a minute, and a few longer ones. All of them together take about three quarters of an hour. Many tools stop a command after ten minutes, so start the gate in the background, as [Testing](developers/testing.md#the-short-answer) shows. It needs Python 3.9 or newer, and many of its tests need the VHDL simulators GHDL and nvc, the Verilog simulator Icarus Verilog, the QNICE tools of point 2 or `tclsh`. The last line gives three numbers and has to end with `0 failed, 0 skipped`. The first number, the tests that have passed, grows with the template and with your core. **Look at the last number.** A test whose tool is missing is skipped, and the status is still 0. `python3 run_tests.py --list` shows which tool is missing. [Testing](developers/testing.md) explains what each test proves.

GitHub runs the gate as well, after every push to a branch, because the template brings the file `.github/workflows/gate.yml`. In a public repository this is free. In a private one GitHub counts the minutes, about three quarters of an hour and more for each push, and the porter's account pays for what is above its free ones. So ask him before your first push whether the file stays. If not, delete it: nothing else needs it.

**5. Have one board built.** Take the board that the porter owns: R3, R4, R5 or R6. An R3A uses the build for R3, and an R6A the one for R6. In most cases Vivado is on another computer than you are, and the porter starts the build there. Send him the commands ready to copy, with the real names in them. He makes a clone with the three lines of point 1, and then he runs this in the same terminal, in the root of the clone:

```
cd CORE
source <folder of Vivado>/settings64.sh
./build_all.sh R3 > build_all.out 2>&1
```

The second line puts Vivado on the path; without it the script stops. The script builds the firmware first, so this computer needs `bash`, Perl and a C compiler as well. Linux usually has the first two. Ask the porter whether `cc --version` or `gcc --version` works there, because the script stops without a compiler. On Windows nobody has tried it. Plan an hour for the build. When it has ended, the porter sends you what these lines print:

```
git rev-parse --short HEAD
grep "Shell ROM" build_all.out
sed -n '/^=== Summary/,$p' build_all.out
```

This is the commit that was built, the size of the firmware, which has to be the one of point 3, and everything from the line `=== Summary` to the end. That part has one `RESULT` line for each board, and below it, where something is wrong, lines with the reason. A good one reads `RESULT R3 OK WNS=0.312 WHS=0.036 bit=...`. The two numbers, the *worst negative slack* and the *worst hold slack*, say in nanoseconds how much time the slowest and the fastest signal in the FPGA have to spare. If both are positive, the build has *met timing*: every signal arrives at the right moment. `bit=` is the path of the bitstream. In [Building](developers/building.md), the section "The RESULT line" explains every other form of the line, and "A build on another machine" says what to ask for after a build that failed.

If Vivado is on your own computer, you can start the build yourself. The brackets keep your shell in the root of the repository:

```
( cd CORE; source <folder of Vivado>/settings64.sh; ./build_all.sh R3 )
```

**6. Look at the demo on the MEGA65, if one is at hand.** With a JTAG adapter the porter loads the bitstream into the FPGA in seconds. Without one he makes a `.cor` file from it, carries that on an SD card to the MEGA65 and writes it into one of the places for cores in its flash memory. The commands for both ways are in [Building](developers/building.md), section "From the bitstream to the MEGA65".

He should see a welcome screen with a table of keys, and after Space a moving checkerboard with a ball, a paddle and four hearts, on HDMI and on VGA. For VGA he needs a PC monitor and not an old tube, because the core sends 31 kHz there after each start, and this can damage a tube. A steady tone plays, and its pitch follows the ball. Space or the fire button starts the game, the cursor keys or a joystick in port 1 move the paddle, and the Help key opens the menu. With a JTAG adapter there is also the *serial line*: over the same USB cable the Shell sends its messages as text to a terminal program. It is the first tool for a black screen, because it works without a picture.

**7. Write down where you started.** `M2M/TEMPLATE.md` records which version of the template this copy comes from. Fill in the two empty lines of its part "The start": the commit of the template and today's date. After "Use this template", `git ls-remote https://github.com/sy2002/MiSTer2MEGA65.git HEAD` prints this commit, if you ask on the day of the copy. In a clone of the template it is `git rev-parse HEAD`. Then create the port record:

```
cp doc/port-record.md PORT.md
```

Write into it the answers to the five questions and which of the points 2 to 6 passed and which could not run. A question without an answer goes into the part "Open questions". Write down the number that this command prints, too; step 6 explains it. It is not 0 on the first day: a 0 means that the command ran in the wrong folder.

```
git grep -n "@PORT-TODO" -- CORE AUTHORS | wc -l
```

Then make the first commit and a tag:

```
git add PORT.md M2M/TEMPLATE.md
git commit -m "Start of the port: the template as it came"
git tag template-baseline
```

A port can start without Vivado and without a MEGA65. It cannot end without them, and the record has to say from the first day what nobody has seen yet.

## Step 2: read the MiSTer core

Do this alone, before you ask anything more. Clone the MiSTer core into a folder outside of your repository, only for reading, and write its address and its commit into the record:

```
git clone https://github.com/MiSTer-devel/<name>_MiSTer.git
git -C <name>_MiSTer rev-parse HEAD
```

Such a clone can contain ROM files of the machine. Reading them there is fine. None of them goes into your repository unless decision 12 allows it.

A MiSTer core is the machine itself, written in Verilog, SystemVerilog or VHDL, plus a thin layer that connects it to the MiSTer board. The port keeps the machine and replaces the layer. So you have to know where one ends and the other begins. Write what you find into the part "The MiSTer core" of the record, which has a place for each of these things. [Porting](developers/porting.md) shows how to read a top file from the top to the bottom.

| Read | Find out |
| --- | --- |
| the license lines in the header of every file | whether the port is allowed at all, see decision 2 |
| the top file of the core (a `.sv` with the name of the core) and in it the module `emu` | the ports of the machine: clocks, video, audio, inputs, memory. In newer cores the list of the ports is in `sys/emu_ports.vh`, which the top file includes |
| `CONF_STR` in that file | the menu of the MiSTer core, line by line. The media, the ROMs and most menu lines of the port come from here. The table below explains the letters |
| the PLL, the clock generator (often `rtl/pll/pll_0002.v`) | the exact frequency of every clock, and which one goes to the port `clk_sys` of the module `hps_io`: this is the clock of the machine. A second module `pll_cfg` next to the PLL means that MiSTer changes the clock while the core runs. The port does not do that: it has one clock per video standard |
| the ports `SDRAM_*` and `DDRAM_*` of `emu`, which lead to the memory chips of the MiSTer, and every RAM and ROM inside `rtl/` | the memory census: each memory with its size, its width, and whether the machine needs it fast. Decision 4 says how to tell |
| everything that only Quartus knows, the program for the FPGA of the MiSTer: blocks such as `altsyncram`, `altpll`, `scfifo` and `dcfifo`, the attribute `ram_init_file`, and `.mif` files | what has to be replaced before Vivado can build the core. A ROM that is filled with `ram_init_file` is empty in Vivado, without an error. [From Quartus to Vivado](developers/quartus-to-vivado.md) has the replacements |
| the instance of `hps_io` | everything that MiSTer's Linux side does for the core: `ps2_key`, `joystick_0`, `ps2_mouse`, `paddle_0`, the `sd_*` signals of the drives with the parameter `VDNUM`, the `ioctl_*` signals of file loading. If keyboard and mouse are missing there, look for a module `hps_ext`: the Amiga core gets both from it |
| `AUDIO_S`, `CE_PIXEL`, `CLK_VIDEO`, `VIDEO_ARX`, `VIDEO_ARY`, and a signal with `scandoubler` in its name | whether the sound is signed, how the pixel clock is made, the shape of the picture, and whether the machine sends 15 kHz video, about 15,000 lines per second, as a television wants it |

The lines of `CONF_STR` begin with these letters:

| Letter | Meaning |
| --- | --- |
| `O` or a small `o` | a setting with its choices: `"OD,Autosave,Off,On;"`. Behind the letter stand its bits in the vector `status`: one character for one bit, two characters for the first and the last bit of a range. `0` to `9` are the bits 0 to 9, `A` to `V` the bits 10 to 31. For a small `o` add 32, so `oEF` means the bits 46 and 47. Newer cores write plain numbers in brackets, `O[50:48]`, and there you add nothing |
| `F`, `FC`, `FS` | loads a file, with the file types |
| `S` | mounts a disk image, with the file types. `SS`, mostly behind the name of the core in the first line, is no disk: it says where in the memory the core keeps its save states, copies of the whole state of the machine |
| `R`, `r` or `T` | a command, for example a reset, with its bit written in the same way |
| `J` | the names of the joystick buttons |
| `P1`, `P2` in front of one of these | the line is on that page of the menu: `"P1O2,Video Standard,PAL,NTSC;"` |
| `H`, `h`, `D` or `d` and one more character in front of one of these | the line is hidden or cannot be selected under a condition: `"H7S0,D64G64T64D81,Mount #8;"` is an `S` line. A line can have several of them |

If `CONF_STR` is nearly empty, the menu of this machine is part of MiSTer's Linux program, and you have to find the settings in the ports of the machine module. The Amiga core is such a case.

Then make the list that the rest of the port lives from: every feature of the machine in the MiSTer core, one row each, with a column "in the first milestone?". You propose the column, the porter decides it in decision 1.

## Step 3: what only the porter can bring

No source has these answers either. Ask them once, now that you know the MiSTer core, leave out what the porter has already told you, and write the answers into the record. S3, S5 and S6 belong to the decisions 12, 8 and 3. Ask them together with what you propose there, and do not ask again in step 4.

- **S1.** Which program or game has to run at the end?
- **S2.** Do you know the original machine well enough to say what is right, for example the pitch of a sound or the speed of a game?
- **S3.** Which ROM files does the machine need, and do you have them? I do not search for them and I do not download them. May the core include them, or does each user have to bring them on his SD card?
- **S4.** Which displays can you check: HDMI, VGA, a monitor or TV for 15 kHz?
- **S5.** What is the core called, what is its folder on the SD card, and which name goes into `AUTHORS`?
- **S6.** Will you make a fork of the MiSTer core, a copy on GitHub that belongs to you, and give me its address? We need it if the MiSTer core comes in as a submodule (decision 3).
- **S7.** Who can test the boards that you do not have, and who tests a version before it is released?
- **S8.** How often can you answer: during a session, or once a day?

## Step 4: the decisions

There are four rounds. The first has to be finished before the first line of code. The second belongs to the first milestone. The third is asked early, because the answers change the memory map and the clocks, but built later. The fourth can wait until the machine runs.

For your first session rounds 1 and 2 are enough. Rounds 3 and 4 and step 6 are for later sessions: read round 3 when the first two are answered, round 4 and step 6 when the machine runs. Two decisions of round 4 hold from your first change of the code on, so read them before it: decision 28, because the demo menu and the file `CORE/m2m-rom/shortcut_keys.asm` depend on each other, and decision 29, because some lines for the ports of the MEGA65 have to stay as they are.

Each decision has the same parts, and leaves out a part that has nothing to say: what it is about; *Read first*, the place in the MiSTer core that usually has the answer; *The three cores*, what the C64 core, the Amiga core and the Game Boy core chose; *Where*, the file and the name in this repository; and *Default*, what you take if the porter does not want to be asked. In round 4 the default is what the demo core does, unless the decision names another one.

### Round 1: before the first line of code

**1. The machine, and how small the first milestone is.** This is the most important decision. A MiSTer core often simulates a whole family of machines with all options. The first milestone is the smallest configuration that shows something on the screen, and everything else is switched off with a constant, in a way that can be switched on later.

- *Read first:* your feature list of step 2, and the memory census, because the memory decides what is possible at all. Find out whether the machine shows anything without a disk or a cartridge. Most consoles do not, and then decision 12 is a part of this one.
- *The three cores:* the Amiga core is an Amiga 500 with the first chipset and PAL video and no hard disk. The C64 core was PAL only for years. The Game Boy core takes cartridges up to 1 MB.
- *Where:* constants at the instance of the MiSTer core in `CORE/vhdl/main.vhd`, in the place of the demo core.
- *Write into the record:* the milestone as one sentence that somebody can check on a screen ("the picture with the hand and the disk appears on HDMI", which is what an Amiga without a disk shows), and the list of what is left out with the constant that does it.
- *Default:* the smallest configuration that shows the picture of Q1.

**2. The license.** The template is under the GPL version 3, and so is every core that is made from it. The license of every file that comes into the core has to allow that.

- *Read first:* the header of every file in `rtl/`, not only of the top file. A MiSTer core has parts of many authors, and single files can have other licenses than the rest. Then look for the license file of the repository, `COPYING` or `LICENSE` in its root. Many MiSTer repositories have none.

Two searches in the clone of the MiSTer core show where to look first:

```
grep -rniE "commercial|hardware only|only allowed|only be used" rtl
grep -rLiwE "licen[cs]ed?|gplv?[23]?|SPDX|redistributions?|redistribute|sublicense" --include='*.v' --include='*.sv' --include='*.vhd' rtl
```

The first one prints lines that can be a restriction. They look like these:

```
-- Redistributions may not be sold, nor may they be used in a commercial product
-- This code is only allowed to be used on <name of a board>
```

Read the whole header around each hit. The word "permission" is not in the search, because every BSD license contains it. The second one prints the names of the *silent* files, those without a word about a license. It compares whole words, so that a comment about "unlicensed games" does not count as a license. All other files say something. This is what each case means for the port:

The table is a careful reading of the license texts and no legal advice. The porter decides, and where he is in doubt he asks the author of the file.

| The header says | The file |
| --- | --- |
| GPL "version 2 of the License, or (at your option) any later version", or GPL version 3 | fits |
| GPL without a number, with a reference to `COPYING` or `LICENSE` | has the version of that file |
| a short license that asks only to keep its text and the names of the authors, as BSD and MIT do | fits |
| GPL version 2, without the words "any later version" | does not fit |
| a restriction of its own: no commercial use, only on one kind of hardware, only with permission | does not fit, whatever the top file says. The GPL allows no restriction on top of its own rules |
| nothing | has the license of the license file of the repository. If there is no such file, nobody has allowed anything, and the porter asks the author |

The files that Quartus has generated, such as `rtl/pll.v`, carry the license of its manufacturer. They do not come into the core, because Vivado cannot use them.

- *The silent files* are common in MiSTer cores. They get one row in the record, for example "30 files without a header, covered by `COPYING`, GPL version 3". The porter confirms this reading once, together with the decision. You do not have to wait for that.
- *If a file does not fit,* there are four ways out: the part of the machine that needs it is left out (decision 1), another file with the same function replaces it, the porter asks its author for a written permission, or the port stops. A file that is left out is in none of the four Vivado projects. In a fork it stays where the MiSTer repository has it, and the core is not built from it. Into a copy it does not come (decision 3).
- *What stops until then:* as long as the core needs a file that does not fit or that nobody has allowed, no file of the MiSTer core comes into the repository, neither as a copy nor as a submodule. Everything on paper goes on: reading, the record, the other decisions.
- *Where:* `LICENSE` stays as it is. `AUTHORS` has placeholders in capital letters for the MiSTer core and its authors; the list of the people behind the template below them always stays.
- *Default:* if every file that the core needs fits, what the table says. If one does not, none: the decision is open and the first entry of "Open questions".

**3. How the MiSTer core comes in.** As a submodule with a fork of your own, or as a copy of its `rtl` folder in the repository.

- *The three cores:* the C64 core and the Amiga core use a submodule with their own fork (`CORE/C64_MiSTerMEGA65`, `CORE/Minimig_MiSTerMEGA65`). The Game Boy core copied the files into `CORE/GameBoy`.
- *Cost:* a submodule means two repositories to push, and the changes to the MiSTer files stay visible as commits of the fork. A copy is one repository, and updates of the MiSTer core are carried over by hand.
- *Where:* `.gitmodules`, a folder below `CORE/`, and the file lists of the four Vivado projects `CORE/CORE-R3.xpr` to `CORE/CORE-R6.xpr`.
- *Default:* a submodule with a fork. The porter makes the fork with the button "Fork" on the GitHub page of the MiSTer core, gives you its address, and says whether you may push to it.

**4. Fast memory.** *Block RAM* is the memory inside the FPGA that answers within one clock cycle. The FPGA has 365 blocks of it, called tiles. One tile holds 4 KB of data that is 8, 16 or 32 bits wide, and a wider memory needs at least two. The template needs some of them for QNICE, the menu and the picture. Plan with 300 tiles, 1.2 MB, for your core. More is possible, but tight.

- *Read first:* your memory census. Add up everything that the machine reads or writes in the same cycle in which it asks. A memory in the SDRAM of the MiSTer, a chip next to its FPGA, answers some cycles later. It counts as well if the machine takes the data after a fixed number of cycles and has no input that makes it wait. The 64 KB of the C64 are such a case: they are in the SDRAM on the MiSTer and in block RAM on the MEGA65.
- *The three cores:* the Amiga core is the upper limit. 512 KB of Chip RAM, 512 KB of Slow RAM and 256 KB for its operating system are 320 tiles. With them the FPGA is full, and Vivado builds a part of the smaller memories out of logic cells. The Game Boy core has 1 MB for the cartridge. The C64 core has 64 KB of RAM and its ROMs, and 512 KB for the parts of a cartridge that are in use.
- *Where:* instances of `dualport_2clk_ram` in `CORE/vhdl/mega65.vhd`. The side that QNICE uses works on the falling clock edge. [Memory](developers/memory.md) explains why.
- *If it does not fit:* something moves into the HyperRAM (decision 5), or it is left out (decision 1). Find this out now.
- *Default:* from the census. Everything that has to be fast is block RAM, as long as the sum stays below 300 tiles.

**5. HyperRAM.** 8 MB of slower memory that the core shares with the HDMI output and with QNICE. A core has the upper 4 MB. On the boards R4, R5 and R6 the HDMI output keeps its pictures in another memory, the SDRAM, so the core shares the HyperRAM only with QNICE there. R3 has no SDRAM. A core for all boards plans for R3.

- *Read first:* which memories of the machine are large and may be slow: disk images, cartridges, memory expansions.
- *The three cores:* the Game Boy core does not use it. The C64 core keeps the cartridge, two disk images and the memory expansion there. The Amiga core keeps three disk images there.
- *Where:* the map `C_HMAP_*` in `CORE/vhdl/globals.vhd`, in units of 8 KB, and the signals `hr_core_*` in `CORE/vhdl/mega65.vhd`, which the template ties to 0.
- *Can wait* if the first milestone fits into block RAM. But write the map now if one of the media will need it (decision 17). The list of media from step 2 is enough for that.
- *Default:* not used in the first milestone, and a map in the record with room for the media that step 2 has found.

**6. The clock of the core.** The core makes its own clock from the 100 MHz of the board, and the exact number matters: timers, the pitch of the sound and the frame rate are derived from it.

- *Read first:* the PLL. The C64 core found `31.527954 MHz` there, the Amiga core `28.375160 MHz`, the Game Boy core `33.554432 MHz` and twice that for the video.
- *The three cores:* 31,527,778 Hz (C64, PAL), 28,375,000 Hz (Amiga), 33,556,548 Hz (Game Boy). None hits the original exactly. The Amiga core is 5.6 millionths below it.
- *Where:* two places that have to agree. The factors of the clock generator `i_clk_main` in `CORE/vhdl/clk.vhd`, and the frequency that they really make, in Hz, as `CORE_CLK_SPEED` in `CORE/vhdl/globals.vhd`. This is 100 MHz times the multiplier, divided by both dividers, and not the number of the MiSTer PLL. The gate compares the two; `python3 run_tests.py build-tcl` is the test that does it, in seconds. [Clocks and resets](developers/clocks-and-resets.md), section "The clock of your core", has the limits of the clock generator and a short Python script that finds the factors: write the frequency of the PLL into its first line.
- *The second clock:* `clk.vhd` has another generator, `i_clk_fast`, whose clock is a little faster. Decision 20 needs it. Its factors belong to the demo core, so replace them in the same step: `build-tcl` fails if the two clocks are more than 1 percent apart. As long as you do not know the right ones, give it the factors of `i_clk_main`. The period of the faster clock in nanoseconds goes into `signoff_main_clk_period` in `CORE/signoff_gates.tcl`, which the build scripts compare with the finished design.
- *What stays:* `CORE/CORE.xdc` holds the *constraints* of the core, the lines that tell Vivado what it has to check. One of them gives the clock its name, `main_clk`, at the pin `CORE/clk_gen/i_clk_fast/CLKOUT0`. It contains no frequency. It has to change only if you rename one of the instances in this path, if your original clock is the faster one of the two, or if your core has only one clock (decision 20).
- *Default:* the frequency from the PLL, as close as the clock generator comes to it.

**7. The picture: timing and size.** The template needs the picture of the machine with separate sync and blank signals, all active high, and two *clock enables*, signals that are `'1'` in the clock cycles in which a new pixel begins: `video_ce_o` for the pixels of the machine and `video_ce_ovl_o` for the pixels on the VGA output.

- *Read first:* the video outputs of the machine module, `CE_PIXEL` and `CLK_VIDEO`.
- *The size:* `VGA_DX` and `VGA_DY` are the visible picture as a VGA monitor gets it, after a machine with 15 kHz video had its lines doubled (decision 11). So `VGA_DY` is twice the number of visible lines, or that number itself for a machine that already sends 31 kHz, the line rate of VGA. `VGA_DX` is the number of pixels in one of these lines, counted with `video_ce_ovl_o`: for most machines twice the visible pixels, and not more than 720, the width of the HDMI modes with 576 lines.
- *An example:* the Game Boy core sends 256 x 224 visible pixels, the picture of the LCD with a black border around it. Doubled in both directions this is 512 x 448, so `VGA_DX` is 512 and `VGA_DY` is 448. The C64 core sends 382 x 270 pixels. Doubled this is 764 x 540, and with the limit it is 720 x 540.
- *The three cores:* 720 x 540 (C64), 720 x 576 (Amiga), 512 x 448 (Game Boy).
- *Where:* `VGA_DX` and `VGA_DY` in `CORE/vhdl/globals.vhd`, and `video_ce_o` and `video_ce_ovl_o` in `CORE/vhdl/main.vhd`, where a comment explains both. [Video](developers/video.md) has the details.
- *What follows:* the size of the menu. It can be `VGA_DX/16 - 2` characters wide and `VGA_DY/16 - 2` lines high at most.
- *Default:* from the sources, with the rule above. If the machine has several picture sizes, take the largest one that a program of the machine can fill. A menu line of the MiSTer core that shows more of the border does not count.

**8. The name.** The name of the core, the name of its repository, its folder on the SD card, and a version.

- *The three cores:* `C64MEGA65` with the folder `/c64`, `AExp` with `/amiga`, `gbc4mega65` with `/gbc`.
- *Where:* the version is the constant `CORE_VERSION` in `CORE/vhdl/config.vhd`, and nowhere else in this file: `CORENAME`, `CFG_FILE` (the name of the settings file), the welcome screen and the first help page are built from it. Write the name of the core into these four, and the folder into `DIR_START` and `CFG_FILE`. `CORE/release.toml` has the name of the core and of the settings file as well, and `make_release.py` stops if the settings file has another name there. The version is part of this name, so that an old file never feeds a changed menu.
- *Default:* the short name of the machine with `MEGA65` behind it, for the core and for the repository, a folder with the short name in small letters, and `WIP-V1-A1` as the version of the first build that a tester gets.

**9. The first board.** The board that the porter owns. The other three follow in the last milestones.

- *What differs:* R3 has no SDRAM, cannot drive joystick lines, and has another audio chip and another reset circuit. The FPGA is the same on all four.
- *Default:* the board of Q4.

### Round 2: for the first milestone

**10. One HDMI mode.** The frame rate of the machine decides: a 50 Hz machine gets a 50 Hz mode. The template has 720p at 50, 59.94 and 60 Hz, 576 lines at 50 Hz, 480 lines at 59.94 and 60 Hz, and 800 x 600 at 60 Hz.

- *Read first:* the frame rate, which is the clock divided by the number of clocks per frame.
- *Where:* `qnice_video_mode_o` in `CORE/vhdl/mega65.vhd`; the modes are the table `C_VIDEO_MODES` in `M2M/vhdl/av_pipeline/video_modes_pkg.vhd`. The menu selects the mode, and the template starts with 720p at 50 Hz. The menu has one list of modes for 50 Hz and one for 60 Hz. For a 60 Hz machine, move the mark `OPTM_G_STDSEL`, which makes a line the default, from the line "50 Hz" to the line "60 Hz" in `OPTM_GROUPS` in `CORE/vhdl/config.vhd`, and exchange the two branches in the process `p_menu_qnice` of `mega65.vhd` ([Video](developers/video.md#hdmi-follows-the-machine), "What your core changes"). Inside of a list, the line with the mark has the first place, in the menu and in the lists `C_HDMI_50_LINES` and `C_HDMI_50_MODES`, or the ones with `60`. A settings file on the SD card wins over these marks. So for the first picture it is safer to write the mode as a constant into `qnice_video_mode_o`.
- *Default:* 720p at the frame rate that is closest to the machine. The list of modes for the menu is decision 21.

**11. A scandoubler for VGA, yes or no.** Machines of the 1980s send about 15,000 lines per second. A VGA monitor wants twice that, and the *scandoubler* shows every line twice. HDMI does not need it.

- *Read first:* the top file. If it uses a signal with `scandoubler` in its name for the picture, the machine sends 15 kHz.
- *Where:* `qnice_scandoubler_o` in `CORE/vhdl/mega65.vhd`. In the template it follows the VGA modes of the menu (decision 24), and the default, "Standard", switches it on. So a 15 kHz machine needs no change. A machine with 31 kHz gets the constant `'0'` there and in the two signals below it, `qnice_retro15kHz_o` and `qnice_csync_o`, and its menu does not need the three lines of the VGA modes.
- *Default:* on for a 15 kHz machine, off for a machine with 31 kHz.

**12. The ROM that the machine cannot start without.** Inside the bitstream, or loaded from the SD card when the core starts.

- *The three cores:* the C64 core has its ROMs in the bitstream. The Game Boy core has a free replacement in the bitstream and takes the original from the card if it is there. The Amiga core must not include the Kickstart, the ROM with the operating system of the Amiga. So the file `/amiga/kick.rom` is mandatory, and the core stops with a message when it is missing.
- *Where:* a ROM in the bitstream is a `dualport_2clk_ram` with `ROM_PRELOAD`. A ROM from the card is an entry in `C_CRTROMS_AUTO` in `CORE/vhdl/globals.vhd`, with `C_CRTROMTYPE_MANDATORY` or `C_CRTROMTYPE_OPTIONAL`. It goes into a block RAM of your core or straight into the HyperRAM. Its file name goes into `C_CRTROMS_AUTO_NAMES`, and the number of entries into `C_CRTROMS_AUTO_NUM`. [Drives and loading](developers/drives.md) explains both.
- *A machine that shows nothing without a cartridge,* like most consoles, needs a program before the first picture, even if it has a ROM of its own. There are two ways to give it one. The first is a small test ROM that may be distributed, in a `dualport_2clk_ram` with `ROM_PRELOAD` in `CORE/vhdl/mega65.vhd`, in the place of the cartridge memory. It serves only the first builds, and its file leaves the repository again as soon as cartridges can be loaded. The second is to build the loading of the cartridge before the first picture. The Game Boy core went this way: it holds the machine in reset until a cartridge is loaded. The shortest form of it is one cartridge of the porter as a mandatory file with a fixed name, which the core loads when it starts, like the Kickstart.
- *The test:* the suite `sim-boot` of the gate starts the firmware without an SD card. With a mandatory file the Shell stops there, so the gate fails until `M2M/rom/tests/fullsystem/scenarios/boot.py` has a card with a short file of this name. [Phase 6 in Porting](developers/porting.md#phase-6-replace-the-services-one-by-one) says how, in the paragraph that begins with "The suite `sim-boot`".
- *Only the porter decides* whether a ROM may be distributed, and which of the two ways a console takes.
- *Default:* a mandatory file on the SD card, so that nothing is distributed before the porter has decided. For a machine that needs a cartridge, the first cartridge is such a file, too.

**13. Signed or unsigned sound.** The template wants signed 16-bit samples.

- *Read first:* `AUDIO_S` in the top file. `1` means signed. Look into the version of the MiSTer core that you port, not into the newest one. For unsigned sound, find out also which value the chip sends when it is silent. The Game Boy core found `AUDIO_S` at `0` in the version that it was made from, and converts.
- *Where:* `audio_left_o` and `audio_right_o` in `CORE/vhdl/main.vhd`.
- *Default:* from the sources: signed samples go through, unsigned ones are converted. The usual conversion, minus `0x8000`, is wrong for a chip that is silent at 0, such as the one of the Game Boy: the result is loud crackling. [Audio](developers/audio.md#from-the-format-of-the-machine-to-signed-16-bits) has the right one.

**14. The keyboard, as far as the first program needs it.** The template delivers the 80 keys of the MEGA65 as a scan: a key number and whether that key is pressed. The core turns this into what the machine expects.

- *Read first:* where `ps2_key` of `hps_io`, or the keyboard signal of `hps_ext`, goes. The module that receives it shows the form that the machine wants, and the port enters one level below it.
- *The three cores:* a key matrix (C64), key codes as events with two layouts in the menu (Amiga), a joypad on the cursor keys (Game Boy).
- *Where:* `CORE/vhdl/keyboard.vhd`. [Inputs](developers/inputs.md) shows all three shapes.
- *The porter confirms the table* of the keys in the record: the mapping needs somebody who knows the machine.
- *Default:* each key of the machine on the key of the MEGA65 with the same label, and for the others a proposal in the table. A machine without a keyboard has buttons, and they get keys in the same table.

**15. One joystick.** The signals `main_joy_1_*` and `main_joy_2_*` in `CORE/vhdl/mega65.vhd` are low while a direction or the fire button is pressed.

- *Read first:* `joystick_0` at `hps_io`, and the line of `CONF_STR` that starts with `J`, which names the buttons. A port of the MEGA65 has one fire button. If the machine has more, put the others on keys (decision 14), because a game that waits for "Start" does not begin without that button.
- *Default:* each port of the MEGA65 is the port of the machine with the same number. A machine with one joystick takes it from both ports.

**16. The resets.** The template gives the core two resets. The *soft reset*, `reset_soft_i`, comes from a short press of the reset button and from the Shell, which holds the machine in reset until the settings and the ROMs are loaded and the user has left the welcome screen. (With the switch `RESET_KEEP` of decision 32 the machine can start before the welcome screen.) The *hard reset*, `reset_hard_i`, comes when the MEGA65 is switched on and from a press of 1.5 seconds or more. What each of them does to the machine is your decision.

- *Read first:* the reset input of the machine module, and everything that the top file connects to it: the `R` lines of `CONF_STR`, the loading of a ROM, a change of the video standard.
- *The three cores:* in the Amiga core both do the same. The Game Boy core also stays in reset as long as no cartridge is loaded. In the C64 core the hard reset also removes the disks and the cartridge.
- *Where:* one signal in `CORE/vhdl/main.vhd` that combines all reasons for a reset. The rest of the file uses only this signal. [Clocks and resets](developers/clocks-and-resets.md), section "Resets inside the core", has the reasons and an example.
- *The disks,* if the machine has drives (decision 17): a reset takes the disk out of every virtual drive. Your core can let a drive keep it in a soft reset, or give the user a menu line for this, as the demo core does with "Unmount X on reset" ([Drives and loading](developers/drives.md#a-drive-that-keeps-its-image-over-a-reset)).
- *The inputs that nothing drives yet* belong to the same work. Each gets a constant with its inactive level, and for a signal that is active low this is `'1'`. A joystick input at `'0'` is a fire button that is held down.
- *Default:* both resets do the same, as in the demo core.

### Round 3: ask now, build later

**17. The media.** What does the user load: disk images, cartridges, single programs, tapes? The template has two ways. A *virtual drive* keeps a disk image in the HyperRAM and serves it to a drive of the MiSTer core block by block; changes are written back to the file. A *loaded file* is copied once into a memory of the core. A core with special needs can build a third way of its own, as the Amiga core did for its floppy disks.

- *Read first:* the lines with `S` and `F` in `CONF_STR`, and `VDNUM` of `hps_io`. The C64 core found `"H7S0,D64G64T64D81,Mount #8;"`, a second such line for drive 9 and `"F1,PRGCRTREUTAP;"`, and made two virtual drives and two loaded files out of them. What it left out (`T64`, `REU`, `TAP`) was in that list, too: ask the porter about every type.
- *Where:* `C_VDNUM`, `C_VD_DEVICE` and `C_VD_BUFFER` for drives, `C_CRTROMS_MAN` and `C_CRTROMS_MAN_NUM` for loaded files, all in `CORE/vhdl/globals.vhd`. The demo core loads two files. The picture for its ball goes into `CORE/vhdl/demo_rom.vhd`, which shows a memory that checks its file and answers the firmware. The colors of its paddle go into [a plain memory](developers/drives.md#a-plain-rom-in-the-menu), the way for a file that needs no check in the hardware. `CORE/m2m-rom/m2m-rom.asm` holds the *callbacks*, routines of the core that the Shell calls: `FILTER_FILES` decides which files the user sees, `PREP_LOAD_IMAGE` whether a file is accepted. [Drives and loading](developers/drives.md).
- *Why now:* each drive needs a buffer for its largest image in the HyperRAM map, 800 KB for a 3.5 inch disk of a C64.
- *Default:* every `S` line a virtual drive, every `F` line a loaded file, and first the type that the program of S1 needs.

**18. The number of drives.** Up to 15. Each drive costs some of the RAM of the firmware. If too little is left, `make_rom.sh` stops and says by how much `HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm` has to be lowered. The template's demo has three that lead nowhere. A core without drives sets `C_VDNUM` to 0, `C_VD_DEVICE` to `x"EEEE"` and `C_VD_BUFFER` to `(x"EEEE", x"EEEE")`. The menu lines of the drives and the example "Remember Drive X" go with them: [Porting](developers/porting.md#phase-6-replace-the-services-one-by-one) has all the places.

- *The three cores:* 2 (C64), 0 (Amiga and Game Boy; the Amiga's three drives are its own engine).
- *Default:* one drive first. The memory map gets room for all.

**19. Writing to the SD card.** The menu saves its settings by itself, if the settings file is on the card (decision 31). The question here is whether the machine writes to its media.

- *Read first:* `sd_wr` at `hps_io`, and lines like "Save Backup RAM" in `CONF_STR`.
- *What to know:* the firmware can overwrite bytes of a file that exists. It cannot create a file or change its size. While a drive holds data that is not on the card yet, the core must not be reset. The signal `cache_dirty_o` of the virtual drives has one bit for each drive that says when this is so. As long as one of them is `'1'`, set `main_prevent_reset_o` in `CORE/vhdl/mega65.vhd` to `'1'`, and the template ignores a short press of the reset button.
- *Default:* read only in the first milestones.

**20. Does the core follow the HDMI frame rate?** An HDMI mode has a fixed frame rate, for example exactly 50 Hz. The machine almost never has the same. Without a cure, the picture *tears* every few seconds: its upper and its lower part come from two different frames. There are two cures. *Flicker-free*, which the demo core and all three cores have, bends the machine: a second clock that lies on the other side of the HDMI rate, and a switch between the two that keeps the machine in step with HDMI. A *raw mode* bends HDMI: the machine keeps its exact speed and its one clock, and HDMI gets the frame rate of the machine. The template has raw modes for machines with 49.73 to 50.00 and 59.55 to 60.00 frames per second. A single mode covers less: the ones with 720p begin at 49.90 and 59.86, and the ones with 480 lines end at 59.94. For another rate the HDMI mode needs a timing of its own. Not every display accepts a raw mode, so it is an offer in the menu and never the default.

- *Read first:* the frame rate of the machine. The Amiga core has 49.920 Hz and a second clock for 50.030 Hz. The Game Boy core has 59.731 and 60.047 Hz. The C64 core has 50.124 and 49.999 Hz.
- *Where, for a raw mode:* the template has the menu line "Sync: Raw" with a window that warns the user, and the process `p_menu_qnice` in `CORE/vhdl/mega65.vhd` selects the mode with the function `video_mode_raw`. [Video](developers/video.md#hdmi-follows-the-machine) says what your core changes there, and has the timing for other frame rates.
- *Where, for flicker-free:* the template has all parts of it, with the numbers of the demo core: the second clock generator `i_clk_fast` and a switch in `CORE/vhdl/clk.vhd`, the process `p_core_speed` in `CORE/vhdl/mega65.vhd` that follows `hr_high_i` and `hr_low_i`, two constraints in `CORE/CORE.xdc`, of which `set_case_analysis` tells Vivado to check the timing with the faster clock, the period of this clock and a check for `set_case_analysis` in `CORE/signoff_gates.tcl`, and the menu line "Sync: Flicker-free". Your machine needs its own factors for `i_clk_fast`, its own `signoff_main_clk_period`, and in `p_menu_qnice` the list of the HDMI modes in which the switch may work. If the original clock is the faster one, as in the C64 in PAL, `p_core_speed` and the constraints change as well. [Clocks and resets](developers/clocks-and-resets.md#two-clocks-that-are-close-together) has the rules and the pairs of the cores, and [Video](developers/video.md#flicker-free-the-machine-follows-hdmi) explains how it works. The suite `core-flicker-free` shows without a build whether the pair fits, as soon as the numbers of your machine stand at its top.
- *Without a second clock:* a machine whose programs change the frame rate cannot use flicker-free. [A core with one clock](developers/clocks-and-resets.md#a-core-with-one-clock) says what to remove.
- *Why now:* the second clock is in `clk.vhd`, which you write for decision 6. With the numbers of the demo core your machine would jump between its own clock and 54 MHz.
- *Default:* flicker-free, with its own clock from the first build on, or with two equal clocks until the first picture is there. A raw mode as a second offer, if the rate fits.

### Round 4: when the machine runs

**21. The list of HDMI modes** for the menu: the 50 Hz modes for a 50 Hz machine, the 59.94 and 60 Hz modes for a 60 Hz machine, both for a machine that can do both, as the C64 core does with PAL and NTSC. A machine that sends 720 pixels per line at 31 kHz gets wrong pixels in 720p with 59.94 and 60 Hz, so leave these two out for it, and the raw mode with 720p at 59.94 Hz as well. [Video](developers/video.md#the-hdmi-modes) has the reason.

- *Where:* one menu line for each mode, and one entry for it in each of two lists in `CORE/vhdl/mega65.vhd`: `C_HDMI_50_LINES` and `C_HDMI_50_MODES`, or the same two with `60`. The user sees one of the two lists, as he selects "50 Hz" or "60 Hz" above them.

**22. The shape of the HDMI picture.** The whole picture of the machine with its border, a window that cuts the border off ("Zoom-in" of the demo core and of the C64 core), or sizes with another aspect ratio (the Game Boy core has three sizes in 10:9 and one in 4:3).

- *Read first:* `VIDEO_ARX` and `VIDEO_ARY`, and the size of the active picture inside the border.
- *Where:* `HDMI_VIEW` and `HDMI_ZOOM_WINDOWS` in `CORE/vhdl/globals.vhd`. The numbers of both belong to the demo core. A size must not have fewer pixels than the window ([Video](developers/video.md#the-shape-of-the-picture)).

**23. The HDMI filters.** The template has eight for the menu: No Filter, Sharp Bilinear, Bicubic, Smooth, Lanczos, Scanlines, and two looks of a CRT. Offer all of them and pick the default.

- *The three cores:* all eight, with Scanlines (C64) or Lanczos (Amiga and Game Boy) as the default.
- *Where:* the submenu "Filter" in `CORE/vhdl/config.vhd` has all eight, and the mark `OPTM_G_STDSEL` picks the default. [Video](developers/video.md#the-filters) names the places that belong together.
- *Default:* Lanczos.

**24. The VGA modes.** All three cores offer "Standard", "15 kHz with HS/VS" and "15 kHz with CSYNC", and the demo has them. HS and VS are the two sync signals, one for the lines and one for the frames. CSYNC is both on one wire, as many televisions and old monitors want it. At 15 kHz the menu covers nearly the whole screen, so the demo core and all three cores also let the user choose a smaller size of the menu: `qnice_osm_cfg_scaling_o` in `CORE/vhdl/mega65.vhd`, see [Video](developers/video.md#the-size). If a monitor shows wrong colors in "Standard" and right ones at 15 kHz, the pulses of the sync are the reason: `VGA_STD_SYNC` in `CORE/vhdl/globals.vhd` reshapes them, which cured the Game Boy core.

- *Where:* `qnice_scandoubler_o`, `qnice_retro15kHz_o` and `qnice_csync_o` in `CORE/vhdl/mega65.vhd`, and the help page `HELP_3` in `CORE/vhdl/config.vhd`, which warns the users of a tube. [Video](developers/video.md#three-modes) has the values for each mode and the reason for the warning.

**25. Which scandoubler.** The mode "Standard" can use a plain line doubler or MiSTer's Hq2x. Hq2x is also a filter that smooths the edges of the pixels, but in the template this filter is switched off, so both show the same picture. They differ in the machines that they fit. The plain line doubler needs a video clock of at least twice the pixel rate, Hq2x one of at least four times the pixel rate, and Hq2x takes five to eight tiles of block RAM. `VGA_LINEDOUBLER` in `CORE/vhdl/globals.vhd` selects one, and its comment names the limits of both. The default is `true`, the plain line doubler. Take Hq2x (`false`) only if `video_ce_o` of your machine is irregular or stops during the vertical blanking, or if you want the filter. [Video](developers/video.md#the-scandoubler) says how to switch it on.

**26. Joystick lines, mice and paddles.** The joystick lines can be filtered for 1 ms, which removes the bouncing of old joysticks, or raw. The lines have to be raw if the machine itself counts the lines of a mouse, as the Amiga does, or if the core drives a line and waits for the answer of the device. A Commodore 1351 mouse needs only the paddle signals, so it works with both.

- *Read first:* `ps2_mouse` and `paddle_0` at `hps_io`, or the mouse signals of `hps_ext`.
- *The three cores:* raw (the C64 core drives lines, the Amiga core counts a mouse), filtered (Game Boy).
- *Where:* `JOY_FILTER` in `CORE/vhdl/globals.vhd`, `true` for filtered lines, and the signals for paddles and for an Amiga mouse in `CORE/vhdl/mega65.vhd`. [Inputs](developers/inputs.md).
- *Default:* filtered, also for a home computer that only reads joysticks, and raw for a machine that has one of the two reasons.

**27. The key that opens the menu.** Help, unless the machine has a Help key that its software uses. Then the core offers other keys, as the Amiga core does with F11, F13 and MEGA with Run/Stop.

- *Where:* `osm_key_a_o`, `osm_key_b_o` and `osm_combo_o` in `CORE/vhdl/mega65.vhd`.

**28. The keys F9 to F14.** They can run menu actions without opening the menu, for example "mount a disk in drive 8" in the C64 core. The file `CORE/m2m-rom/shortcut_keys.asm` holds what each key does. A machine that needs these keys itself sets all six entries of the table `SC_KEY_ACTIONS` to `_SCK_NONE`. The file itself has to stay, because the firmware does not build without it.

- *When:* earlier than the rest of this round. The examples in the file use names of the demo menu. F9 and F10 work with "Drive X", so change them in the same commit in which you remove this line: their entries in `SC_KEY_ACTIONS` become `_SCK_NONE`. F11 switches "Zoom-in", and F13 and F14 change the volume. These lines stay in most cores, and their keys with them. If you delete a constant that an action names, for example `OPTM_G_Drive_X`, delete the code of this action as well, because the firmware does not build without the name.
- *The tests:* `M2M/rom/tests/shortcut_keys_test.py` says what each key does and changes together with the file. The suite `sim-shortcuts` presses F9 to F11 of the demo core in a simulation of the whole Shell. Its scenario, `M2M/rom/tests/fullsystem/scenarios/shortcuts.py`, changes with your keys, too.

**29. The real ports of the MEGA65.** The cartridge port, the serial port for Commodore drives and the internal floppy drive reach the core as signals of `CORE/vhdl/mega65.vhd`. Using one of them is the largest single piece of work in a port, and never part of an early milestone. A port that is not used keeps the lines of the template exactly as they are: `cart_en_o` stays `'1'`, or joystick port 2 fails on R5 and R6, and the lines of the floppy drive stay at their safe values, or a drive with a disk in it can be selected with its write gate on.

**30. The menu.** One line of the menu is one bit that the core sees, and its position in the list is the number of that bit. So every new line moves the bits behind it, and the constants `C_MENU_*` in `CORE/vhdl/mega65.vhd` have to follow.

- *Read first:* `CONF_STR` gives the first draft: a line with `O` becomes a *choice*, a group of lines of which one is selected, a page becomes a submenu, and a line with `R` or `T`, for example "Reset", becomes [a line that starts an action](developers/menu.md#lines-that-start-an-action).
- *The three cores:* 116 lines (Game Boy), 148 (Amiga), 339 (C64).
- *The template:* the lines from "Drive X" to the separator behind "New game" belong to the demo and go away with it. All others are settings for picture and sound that a user of the MEGA65 knows from other cores: keep them, with the display modes that fit your machine, and add the lines of the machine.
- *Where:* `OPTM_ITEMS`, `OPTM_GROUPS` and `OPTM_SIZE` in `CORE/vhdl/config.vhd`. [The on-screen menu](developers/menu.md) explains the format.
- *The checker:* `python3 M2M/tools/check_menu.py` finds a menu whose parts do not fit, in less than a second, and prints the numbers that you need, for example the height of the menu. Each constant `C_MENU_*` has the text of its line behind it, so it also finds a constant that points to the wrong line ([The menu checker](developers/menu.md#the-menu-checker)). The suite `menu-wiring` compares what `mega65.vhd` does with each line with its text: write your lines into its tables ([How to test a change](developers/menu.md#how-to-test-a-change)).
- *A setting with side effects,* for example one that resets the machine or that a display may not support, can show a [warning window](developers/menu.md#warning-windows) before it takes effect. "Sync: Raw" of the demo core has one.
- *The sound* has its lines in the menu, too: the volume with the stereo mix ([Audio](developers/audio.md#the-menu-lines)), "Audio improvements", the output filter of MiSTer, and "DVI (no sound)". They work with every machine, and a machine with one channel leaves the four lines of the stereo mix out. For the filter, compare its constants `audio_*` in `CORE/vhdl/globals.vhd` with the ones in `sys/sys_top.v` of your core.
- *The test:* a simulation of the whole Shell opens your menu, presses keys and compares the bits with the constants, without Vivado and without a MEGA65. [Testing](developers/testing.md#the-whole-shell-in-a-simulation) shows how to write the script for your lines.

**31. The settings file.** The menu saves itself into a file on the SD card that has to exist with exactly the right length: one byte for each menu line, one for each setting without a line, and 256 for each file that the core remembers. `M2M/tools/make_config.sh` makes it. A line that is added or removed changes the length, and a line that moves changes the meaning of a byte. So make the file again for every version that goes to testers.

- *Default:* one file with every version, and the version in its name (decision 8).
- *What else it can keep:* the paths of disk images, cartridges and ROMs, so that the core [mounts and loads them again](developers/menu.md#files-that-the-core-remembers) at its next start. The user switches this on in the menu. Decide which drives and which loaded files get such a switch. The demo core has one, "Remember Drive X".

**32. Small switches,** all in `CORE/vhdl/config.vhd`: the welcome screen (`WELCOME_ACTIVE`, `WELCOME_AT_RESET`; its text is also the place of the credits; keep the line `Press Space to continue.`, because the suite `sim-boot` looks for it), when the machine starts (`RESET_KEEP`), whether keyboard and joysticks stay connected to the core while the menu is open (`KEYBOARD_AT_OSD`, `JOY_1_AT_OSD`, `JOY_2_AT_OSD`; the Amiga core keeps the mouse alive this way), and whether the core pauses while the menu is open (`OPTM_PAUSE`, off in all three cores).

- *What to know:* with `RESET_KEEP` at `true`, the default, the machine is in reset until the user has left the welcome screen. If the video chip of the machine stands still in the reset, there is no signal on VGA, and the welcome screen is visible on HDMI only. A core for such a machine sets `RESET_KEEP` to `false` or has no welcome screen. With `false`, three more switches count: `KEYBOARD_AT_RESET`, `JOY_1_AT_RESET` and `JOY_2_AT_RESET`. At `false`, their default, the machine does not see the device before the welcome screen is closed, and not in the first third of a second after its start. A machine that looks at its keyboard while it starts needs `true`.

**33. The other three boards.** Each needs a build and somebody who tests it. The four Vivado projects list the same files from the first day on, and a test of the gate checks that, so this decision costs build time and testers, not porting work.

- *Default:* all four.

## Step 5: the milestones

Work in this order: each milestone proves something that the next one stands on. A milestone ends with its proof in the record and a commit. This table says what has to be reached. [Porting](developers/porting.md) shows how the work behind it is done, phase by phase.

A machine that shows nothing without a medium, such as a console without a cartridge, needs its first program before milestone 5. Decision 12 has the two ways. The test ROM, or the loading of the first cartridge, is then a part of milestone 3, and milestone 8 is about the rest of the media.

| # | Milestone | Its proof |
| --- | --- | --- |
| 1 | The scope is written down: the machine, the first milestone as one sentence, what is left out | the record, with decision 1 confirmed by the porter |
| 2 | The MiSTer core is in the repository, its files are chosen, and the four Vivado projects list the same files | `python3 run_tests.py vivado-projects`: the lists are the same, and every error that is left names a block of Quartus, such as `altsyncram`, that has its row in the part "What only Quartus knows" of the record. The gate itself passes with milestone 3 |
| 3 | The sources are clean for Vivado, and the machine is connected in `main.vhd` | every row in the part "What only Quartus knows" of the record is done, the gate passes, and the free simulator Icarus Verilog finds nothing in your files that it does not find in the original ones |
| 4 | First build of one board | a `RESULT` line. `TIMING-FAILED` and `REROLL-FAILED` are good enough for now, `FAILED` and `SIGNOFF-FAILED` are not |
| 5 | **First picture** | the agreed picture on HDMI, seen by the porter |
| 6 | Timing is met for that board | `RESULT ... OK` |
| 7 | Keyboard or joystick | a program that reacts to it. A diagnostic ROM of the machine is the best first program |
| 8 | Media | the first program from the SD card starts. Name the titles in the record |
| 9 | Sound | heard by the porter and compared with the original |
| 10 | The menu, the picture settings, flicker-free, the VGA modes | each setting seen once on a display |
| 11 | Saving, if the machine writes | the file read back on another computer |
| 12 | All four boards | four `RESULT ... OK` lines and a tester for each board |
| 13 | Release | help pages, `AUTHORS`, the settings file, the changelog, `make_release.py` |

What helps on the way:

- **Milestone 3 is the largest piece of work before the first picture.** A MiSTer core is written for Quartus. Vivado rejects some of it, and it builds some of it wrongly without an error, above all memories and ROMs. [From Quartus to Vivado](developers/quartus-to-vivado.md) lists these places with the replacement for each.
- **The gate reads every file of the Vivado projects,** also the Verilog files of the machine (the suites `project-vhdl` and `project-verilog`). A file that Vivado accepts and a simulator does not goes into `CORE/tests/projects/unchecked.txt`, with the tool and the reason. Until it is there, the gate fails. [Testing](developers/testing.md#every-file-of-the-vivado-projects) explains both suites.
- **Six suites of the gate look at the demo core or at its numbers.** `demo-vga`, `demo-rom` and `demo-menu` test nothing else and go with it. `core-flicker-free` gets the clock of your machine and the clocks and lines of its frame, and fails until the pair of clocks is right. `menu-wiring` gets the lines of your menu and the distances of `video_ce_ovl_o`, and `shortcut-actions` gets what your keys do (decision 28). [Porting](developers/porting.md) says where, in the phases 3, 4 and 6, and how to set `core-flicker-free` aside until then. A constant in `qnice_video_mode_o` (decision 10) makes `menu-wiring` fail, because the port then does not follow the menu. Write into the record that this is the reason, and take the constant back after the first picture.
- **A block of Quartus keeps the gate red until milestone 3.** If a VHDL file uses one, `vivado-projects` fails, and most often `project-vhdl` as well. If a Verilog file uses one, `project-verilog` fails. Do not write such a file into `unchecked.txt`: `vivado-projects` does not read that list, and the block has to go in any case. When milestone 3 has replaced the last one, these suites pass. Until then the runs on GitHub fail, too: tell the porter that he has to expect it.
- **The quick check `core-vhdl` reads only VHDL.** It takes a second, and it needs a list: write the VHDL files of the machine that `main.vhd` uses as entities into `CORE/vhdl/tests/static/files.txt`, each one behind the files that it needs. The check reads every file as VHDL-2008. A file that is not valid there, and MiSTer cores have such files, stays out of the list. For a module of such a file, and for a Verilog module, declare a `component` in `main.vhd` and instantiate that. With `entity work.<name>` this check fails, because it finds no entity with this name. [Testing](developers/testing.md) has more about this border.
- **Let Icarus Verilog read the Verilog files once more by hand:** `iverilog -g2012 -i -Wimplicit -t null <files>`, with the files that contain a `package` first. This works before the files are in a project, and it shows the original files as they are. Not every message is a mistake. Icarus also complains about things that Vivado accepts: some structures of SystemVerilog, for example in the 68000 of the Amiga core, and a name that is used in an expression above its declaration (`Check for declaration after use`). So run it on the original MiSTer files first. What it says there is not your mistake. Look at every `implicit definition of wire` nevertheless, in the original files as well: where Quartus connects such a wire, Vivado can leave it open, and a part of the machine is dead without an error. As soon as the files are in the projects, the suite `project-verilog` finds these wires. [From Quartus to Vivado](developers/quartus-to-vivado.md), section "Checks without Vivado", has the messages and what to do about each.
- **The first picture can come from a build that missed timing.** `REROLL-FAILED` is a `TIMING-FAILED` after which the script has tried other arrangements of the design by itself, without success. A design that is not finished gains nothing from these attempts, so start the first builds without them: `./build_all.sh --no-reroll R3`. After both results, the `RESULT` line names no bitstream, but the file is there, for example `CORE/CORE-R3.runs/impl_1/mega65_r3.bit`. The Amiga core showed its first picture with a build that was 6.7 ns too slow, and that picture proved the CPU, the ROM, the memory and the whole video path at once. Fix the timing next, before anything else is built on it. [Timing closure](developers/timing-closure.md), section "When a board misses timing for another reason", says where to look.
- **`SIGNOFF-FAILED` is no question of speed.** In a first build it usually means that a constraint names something that the core has renamed or removed, or that the faster clock of the core does not have the period that stands in `signoff_main_clk_period`. The `GATE` lines below the `RESULT` line name it. Repair it before you load the bitstream.
- **The first picture does not prove the sound, the keyboard or the second half of the memory.** Write into the record what it proves and what it does not.
- **If the screen stays black,** read [Debugging](developers/debugging.md) before you change anything. It says what to ask the porter and what each answer means.
- **Review and simulate before every build.** A build costs an hour of the porter's time. In the port of the Game Boy a simulation found two faults of the picture before the first build, and in the port of the Amiga a review found a key that could stay pressed.
- **The order of the files** in which a port is usually written: `clk.vhd`, `globals.vhd`, `main.vhd`, `keyboard.vhd`, `mega65.vhd`, `config.vhd`, and `CORE/m2m-rom/m2m-rom.asm` last.

Rules that hold from the first commit to the last:

1. **Test before every commit that changes code.** Run the suites that cover the change, and the whole gate before you hand work over: before a push, before a build with Vivado, and before you say that something is done. [Testing](developers/testing.md#you-changed-x-run-y) says which suites belong to which change. Build the firmware after every change of an `.asm` file, and of a constant that it takes from the VHDL files: the numbers of drives and ROMs and the device numbers `C_DEV_*` in `CORE/vhdl/globals.vhd`, `C_MENU_*` in `CORE/vhdl/mega65.vhd`, and `OPTM_G_*`, `OPTM_FLAGS`, `OPTM_FLAG_*` and `RMB_*` in `CORE/vhdl/config.vhd`.
2. **A new source file goes into all four Vivado projects in the same commit,** written like its neighbors, and into `CORE/vhdl/tests/static/files.txt` if it is a VHDL file in `CORE/vhdl`, or one of the machine that `main.vhd` uses as an entity. A project file with an unknown file type crashes Vivado when it opens the project.
3. **A menu line is a bit.** Change `OPTM_ITEMS`, `OPTM_GROUPS`, `OPTM_SIZE`, `OPTM_DY` if the largest view grew, and the constants `C_MENU_*` together, and with them the files in `CORE/m2m-rom/` that name the line: `shortcut_keys.asm` (decision 28), `warning_windows.asm` and `remembered_files.asm`. Then run `python3 M2M/tools/check_menu.py` and the suite `menu-wiring`.
4. **QNICE works on the falling clock edge.** Every memory that QNICE shares with the core has its QNICE side on the falling edge.
5. **Constraints name things.** A line in `CORE/CORE.xdc` that names a renamed clock or instance matches nothing, and Vivado only warns. `CORE/signoff_gates.tcl` looks these names up after a build, so change both files together when you rename something or add a constraint. `python3 run_tests.py build-tcl` compares the names with the VHDL files before the build. A new frequency changes no constraint, but the period of the faster clock stands in `signoff_main_clk_period` (decision 6).
6. **Ask for exact lines.** After a build: the lines of step 1, point 5. After a test on the MEGA65: what the porter saw, on which display, with which board.
7. **Never search for ROM files and never download them.** The porter brings them. The ones in the clone of the MiSTer core stay there until decision 12 allows more.
8. **Mark what the core changes in `M2M/`** with a comment `CORE-CHANGE` and a name, and list it in `M2M/TEMPLATE.md`. The folder `M2M/` belongs to the core now: change it wherever the machine needs it.
9. **Leave the lines of the ports that you do not use as they are** in `CORE/vhdl/mega65.vhd`. Some of them look like leftovers of the demo and are not (decision 29).

`AGENTS.md` in the root has the full list of rules with their reasons, and a table that says which tests to run after which change.

## Step 6: make the repository your own

Do this in pieces, as the port goes on, and finish it before the first version goes to testers.

**The places that say "replace this".** Every place in `CORE/` and in `AUTHORS` where a new core has to put its own content carries the marker `@PORT-TODO`. This command counts them:

```
git grep -n "@PORT-TODO" -- CORE AUTHORS | wc -l
```

The count of the first day is in the record. Bring it to zero. Each one is removed by doing what its comment says, not by deleting the comment.

**The files of the template that a core replaces or removes:**

| File | What the core does with it |
| --- | --- |
| `README.md` | replaces it: the machine, the state of the port, how to install the core |
| `AUTHORS` | fills in every placeholder; the list of the people behind the template stays |
| `VERSIONS.md` | replaces it with its own changelog |
| `LICENSE` | keeps it |
| `UPGRADING.md`, `doc/upgrading/` | removes them. They describe what the template gained for cores that are older than it. For a later version of the template, the core's agent reads the `UPGRADING.md` of that version |
| `M2M/TEMPLATE.md` | keeps it and continues it: it is the record of where this copy of `M2M/` comes from and what the core changed in it |
| `doc/starting-a-core.md`, `doc/port-record.md` | removes them when the port is done. `PORT.md` stays. Other files link to them, and `git grep -n -e starting-a-core -e port-record` shows where: take each link out, or point it to `PORT.md` |
| `doc/developers/` | keeps the chapters of the parts that it uses, corrects what its changes made wrong, and adds chapters about the machine. `doc/developers/porting.md` stays: a part of the machine that comes in later goes through the same phases, and so does a newer version of the MiSTer core |
| `doc/m2m/` | keeps it. `example-file-headers.md` has the header for every new file, and `exceptions.md` is a form for the changes to the files of the MiSTer core: replace its example text with yours |
| `doc/wiki/`, `doc/ideas-for-issue-28.md` | removes them, when the new `README.md` no longer shows the title picture: the pictures for the wiki of the template, and a study for the template |
| `M2M/vhdl/democore/` and the demo parts of `CORE/vhdl/` | removes them when the machine is in: the folder, the ROM of the ball in `CORE/vhdl/demo_rom.vhd` and the RAM of the paddle in `mega65.vhd`, their files in the four Vivado projects and in `CORE/vhdl/tests/static/files.txt`, the folders `CORE/vhdl/tests/demo_vga/`, `CORE/vhdl/tests/demo_rom/` and `CORE/tests/demo_menu/`, the instance in `main.vhd`, the menu lines of the demo (decision 30) and the demo texts in `config.vhd`, and with these lines the examples in `CORE/m2m-rom/`: `shortcut_keys.asm` (decision 28), "White ball" in `warning_windows.asm`, `remembered_files.asm`, and the callbacks of `m2m-rom.asm` with the marker `@PORT-TODO`. The head of each file and the comment at each marker say what to write instead, or how to remove it. The phases [4](developers/porting.md#phase-4-wire-mainvhd) and [6](developers/porting.md#phase-6-replace-the-services-one-by-one) of Porting list all places |
| the tests | keeps them. They test code that the core keeps. A core that removes a part of the template removes the test of that part with it. The scenarios in `M2M/rom/tests/fullsystem/` press keys in the demo menu, so they get the texts of your menu, and the ones for features that the core does not have go |
| `.github/workflows/gate.yml` | keeps it, or deletes it if the porter does not want the runs on GitHub (step 1, point 4). When no test of the gate needs a tool any more, the step that installs this tool can go |

**The guide of the core.** `AGENTS.md` is still the one of the template. The last step of a port replaces it with the guide of the core, so that the next agent in this repository reads about the machine and not about the demo. The guides of the three cores have these parts, and yours needs the same:

| Part | What it holds |
| --- | --- |
| What this is | the machine, what is left out on purpose, the people, which source is right when two disagree |
| Where is what | the tree, and a table from topic to chapter and files |
| Rules | numbered, each with its reason: what cost a day, broke something or lost data. Take over the rules of the template that still hold, and add the ones that this port taught |
| Conventions | names, comments, where files go, branches and versions |
| Build and tools | the commands, and what needs Vivado or hardware |
| Which tests to run | a table from "you changed X" to "run Y" |
| Debugging | a table from symptom to the file to look at first |

`CLAUDE.md` only imports `AGENTS.md`; leave it as it is.

Then make the last entry in the port record. From now on `AGENTS.md` is the file that every session reads first.

## Where to read next

- [Porting](developers/porting.md): the walkthrough from the MiSTer sources to the first picture and on to a release, which service of the MiSTer is replaced by what, and the mistakes that real ports made.
- [From Quartus to Vivado](developers/quartus-to-vivado.md): what in the MiSTer sources Vivado rejects or builds wrongly, and the replacement for each.
- [Building](developers/building.md): from a fresh clone to a bitstream, and a build on another machine.
- [Timing closure](developers/timing-closure.md): why a board can miss its timing although the design is right, how the build scripts try again, and what the sign-off gates check. For the timing of a first build read [Phase 9: timing](developers/porting.md#phase-9-timing).
- [Debugging](developers/debugging.md): the black screen and the other problems of the first days.
- [Testing](developers/testing.md): what the gate proves, and how to write a test for the machine.
- [Architecture](developers/architecture.md): how `CORE/` and `M2M/` fit together, and what travels between them.
- [Audio](developers/audio.md): from the samples of the machine to HDMI and the 3.5 mm jack, the filter, the volume and the stereo mix.
- [Recipes](developers/recipes.md): what the three cores built for their machines and how to copy it, from Ethernet to savegames.
