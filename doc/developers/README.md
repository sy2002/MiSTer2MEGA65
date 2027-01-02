# The chapters: which one to open

These chapters explain how the template works and why it is built this way. `AGENTS.md` in the root of the repository has the rules in short form, and here are the explanations behind them. Each subject is explained in exactly one chapter, and the others link to it. A core that is made from the template keeps the chapters of the parts that it uses, and corrects them in the same step when it changes the code that they describe.

If you have a task, look for it in the table or in the reading orders below it. If you have not read the code yet, begin with [Architecture](architecture.md), whatever the task is.

## All chapters

`CORE/` is the side of your machine, and `M2M/` is everything around it. *QNICE* is a small CPU next to the machine, and the *Shell* is its program, which draws the menu and reads the SD card.

| Chapter | The question that it answers | Read it when |
| --- | --- | --- |
| [Architecture](architecture.md) | Which parts does the design have, what does each of them do, and what travels between `CORE/` and `M2M/`? | you are new here, you add a signal between the two sides, you want to use the expansion port or the serial port for Commodore drives, or you look for the files that belong to a task |
| [Porting](porting.md) | How is each piece of a port done, from the sources of the MiSTer core to a release? | the decisions of [Starting a new core](../starting-a-core.md) are taken and the work on the files begins |
| [From Quartus to Vivado](quartus-to-vivado.md) | What in the sources of a MiSTer core does Vivado reject or turn into another circuit, and what do you write instead? | Vivado stops at a file, or a part of the machine is dead although the build went through. It is a catalog to look things up |
| [Clocks and resets](clocks-and-resets.md) | Which clocks are there and who makes them, how does a signal get from one to another, and what does each reset reach? | you change the clock of the core, connect parts with different clocks or add a reset, or a fault comes only now and then |
| [Memory](memory.md) | Where can each RAM and ROM of a machine live, what does an access cost there, and how does a file get into it? | you want to know whether a machine fits at all, or you add a RAM, a ROM or a buffer |
| [The firmware](firmware.md) | What does the Shell do from power-on to its main loop, where can your core hook in, and which of its limits give no warning? | the core needs something that the Shell does not do by itself: a check of a file, a text of its own, a job in the background |
| [The on-screen menu](menu.md) | How does a line in `config.vhd` become a line on the screen, a bit in the hardware and a byte in the settings file? | you add, move or remove a menu line, a help page, a warning window or a keyboard shortcut, the core shall remember the files of the user, or you use a setting in VHDL or in the firmware |
| [Drives and loading](drives.md) | How do disk images, ROMs and cartridges get from the SD card into the machine, and how does a changed disk get back to the card without damage? | the core mounts, loads or saves something, or one of these fails |
| [Video](video.md) | What does the core have to deliver, and what happens to the picture on its way to HDMI and VGA? | you connect the picture, choose the modes for HDMI and VGA, or see a wrong picture or a line that wanders through it |
| [Audio](audio.md) | In which form does the core deliver its sound, and what happens to it on its way to HDMI and the 3.5 mm jack? | you connect the sound, add a volume or a stereo mix, or hear something wrong |
| [Inputs](inputs.md) | How do the keyboard, joysticks, paddles, mice and the internal floppy drive reach the core, and what does the core make of them? | you connect one of them, choose the key that opens the menu, or an input does something that you do not expect |
| [Building](building.md) | How do you get from a fresh clone to a bitstream and to a release, and which part of this works without Vivado? | you build for the first time, ask your user for a build and have to judge the answer, or make a release |
| [Timing closure](timing-closure.md) | Why can a board miss its timing although the design is right, and what do the re-roll and the sign-off gates do? | a build ends with `TIMING-FAILED`, `REROLL-FAILED` or `SIGNOFF-FAILED` |
| [Testing](testing.md) | What can you prove without Vivado and without a MEGA65, which test belongs to which change, and how do you write a new one? | you have changed something, and before you say that it works |
| [Debugging](debugging.md) | The bitstream is on the MEGA65 and something is wrong: which part is it, and what do you ask your user to find out? | the screen is black, the machine hangs, or you have a symptom and need the file that belongs to it |
| [Recipes](recipes.md) | What have the C64, the Amiga and the Game Boy core built that is not in the template, and how do you copy it? | your user wants something that another core has, for example Ethernet, the real-time clock, a second fire button or a choice of keyboard layouts |

## Reading orders for common tasks

Each line names the chapters or single sections in the order in which to read them, and says why.

**A new port:** [Starting a new core](../starting-a-core.md), [Architecture](architecture.md), [Memory](memory.md), [Porting](porting.md), [Building](building.md), [Debugging](debugging.md). The first one is the door: it leads through the decisions and says at each step what to read. Memory comes early because it decides whether the machine fits. Keep [From Quartus to Vivado](quartus-to-vivado.md) open next to Porting.

**A change of the menu:** [The on-screen menu](menu.md), then the chapter of the part that the new line controls, for example [Video](video.md) or [Audio](audio.md), then [the callbacks of the core](firmware.md#the-callbacks-of-the-core). The line itself is quickly written, [the menu checker](menu.md#the-menu-checker) compares it with the rest of the menu, and most mistakes are made where its bit is used. You need the callbacks only if the firmware has to do something when the user selects the line.

**A new memory:** [Memory](memory.md), [From one clock to another](clocks-and-resets.md#from-one-clock-to-another), then [How the firmware loads a file into memory](memory.md#how-the-firmware-loads-a-file-into-memory) if a file goes into it. The place of the memory comes first, because everything else follows from it: who can reach it, on which clock, and how long an answer takes.

**A new drive:** [Drives and loading](drives.md), [The map](memory.md#the-map) of the HyperRAM, [The on-screen menu](menu.md), [Unsaved data](clocks-and-resets.md#unsaved-data). A drive needs a buffer for its disk image and a menu line, and the last link shows what a reset at the wrong moment does to the disks of your users.

**A picture or a sound that is wrong:** no picture at all is a case for [the decision tree](debugging.md#the-black-screen-a-decision-tree). For a wrong picture begin with [Which stage made the picture wrong](video.md#which-stage-made-the-picture-wrong), for a wrong sound with [When something sounds wrong](audio.md#when-something-sounds-wrong). These are tables from the symptom to the place, so you read the rest of the chapter with a suspect in mind. If the speed or the pitch is wrong, go on with [Clocks and resets](clocks-and-resets.md).

**A build that fails or misses its timing:** [The RESULT line](building.md#the-result-line), [Timing closure](timing-closure.md), [Phase 9: timing](porting.md#phase-9-timing), [From one clock to another](clocks-and-resets.md#from-one-clock-to-another). The line says which kind of failure it is. A small miss in the HyperRAM read path is bad luck and has a tool, a large one is usually a crossing between two clocks. If Vivado stops at a source file, go to [From Quartus to Vivado](quartus-to-vivado.md).

**Writing a test:** [You changed X, run Y](testing.md#you-changed-x-run-y), "How to test a change" in the chapter of the subject, [Writing a new test](testing.md#writing-a-new-test). First see what the existing suites cover and what they leave out, because extending one is less work than a new one. For the firmware there is also [the README of its tests](../../M2M/rom/tests/README.md), and for the menu and the Shell as a whole [the README of the full-system simulation](../../M2M/rom/tests/fullsystem/README.md).

## How a chapter is built

Most chapters begin with a paragraph that says who needs them, and then show the picture of the whole before they go into the parts. Near the end you find the same three sections: "Things that break easily" has the rules of the subject, each with its reason, "How to test a change" has the commands and what they do not cover, and "Where to read next" leads to other chapters and to the files of the code. If you know a part already, these three sections are enough for a small change. Three chapters are different: [From Quartus to Vivado](quartus-to-vivado.md) is a catalog without a picture of the whole, [Timing closure](timing-closure.md) begins with its one problem and has none of the three sections, and [Recipes](recipes.md) has the traps in the recipes and only "Where to read next" at the end.

In all chapters a path with the name of a core in front of it, such as `C64MEGA65: CORE/vhdl/main.vhd`, is a file in the repository of that core. [Recipes](recipes.md#how-to-use-a-recipe) names the commits to read.
