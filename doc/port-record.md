# Port record

This is the skeleton of `PORT.md`, the memory of a port. [Starting a new core](starting-a-core.md) explains how it is used: copy this file to `PORT.md` in the root of the repository on the first day, delete this paragraph, and keep the file current from then on.

Every session reads this file first and updates it before it ends. Nothing counts as decided or proven that is not written here. If two parts say something different, the table "Decisions" is right, and the other part has to be corrected.

## Status

- Core:
- Machine:
- Started from: MiSTer2MEGA65, version and commit as in `M2M/TEMPLATE.md`
- The first milestone, as one sentence that somebody can check on a screen:
- Milestone reached last:
- Next step:
- Blocked by:

## Open questions

Everything that waits for the porter, the most urgent question first. When he has answered, the answer goes into the part where it belongs, and the row goes away. The number is the one of the guide: Q1 to Q5 for the questions before step 1, S1 to S8 for those of step 3, D1 to D33 for the decisions. A question of your own gets an X, from X1 on.

| No. | Question | What you propose | What waits for it | Asked on |
| --- | --- | --- | --- | --- |

## The untouched template

What ran on the first day, with the last line of each and the date. "Not run" with the reason is a valid entry.

| Step | Result |
| --- | --- |
| QNICE tools (`CORE/make_qasm.sh`, emulator) | |
| Firmware (`CORE/m2m-rom/make_rom.sh`) | |
| Tests (`python3 run_tests.py gate`) | |
| One board in Vivado (`CORE/build_all.sh`) | |
| The demo on a MEGA65 | |

## What the porter brings

The answers to the five questions before step 1 and to the questions of step 3, each with its date.

| No. | Question | Answer |
| --- | --- | --- |
| Q1 | The machine, and what the porter wants to see first | |
| Q2 | The MiSTer core (link) | |
| Q3 | Repository; may the agent commit, may it push? | |
| Q4 | MEGA65 board of the porter; JTAG adapter | |
| Q5 | Vivado: where, which version, who starts a build | |
| S1 | The program or game that has to run at the end | |
| S2 | Does the porter know the original well enough to judge "right"? | |
| S3 | ROM files: which, who has them, may the core include them? | |
| S4 | Displays that can be checked | |
| S5 | Name of the core, folder on the SD card, name for `AUTHORS` | |
| S6 | Address of the fork of the MiSTer core | |
| S7 | Who tests the other boards, and a version before its release | |
| S8 | How often the porter can answer | |

## The MiSTer core

What step 2 found. Repository, commit, and where the clone for reading is:

### Licenses

One row per license, with all files that have it. The files that say nothing get one row together, with the license file of the repository that covers them. Files that are left out because of their license get a row as well.

| Files | What the header says | Fits? |
| --- | --- | --- |

### Clocks

| Clock in the top file | Frequency from the PLL | What runs on it |
| --- | --- | --- |

Other frequencies that `pll_cfg` sets while the core runs, and when:

### Picture and sound

- Visible pixels and lines, and all pixels and lines with the blanking, for each video standard:
- Lines per second and frames per second:
- Sync and blank signals: active high or active low:
- Pixel clock enable:
- Shape of the picture, from `VIDEO_ARX` and `VIDEO_ARY`:
- Sound: signed or unsigned, how many bits, mono or stereo:

### Memories

"Tiles" are block RAM tiles of 4 KB, counted for each memory alone and rounded up.

| Memory | Size x width | Fast or slow | Tiles | In the first milestone? |
| --- | --- | --- | --- | --- |

### What only Quartus knows

| File | What it uses | What replaces it | Done |
| --- | --- | --- | --- |

### What `hps_io` does for the core

| Signals | What they do in this machine | What takes their place |
| --- | --- | --- |

### The lines of `CONF_STR`

| Line | Meaning | In the port |
| --- | --- | --- |

### Features

| Feature | In the first milestone? |
| --- | --- |

## Decisions

One row per decision of step 4, with its number. The state is one of three words: "proposed" (the agent answered from the sources, and the porter has not agreed yet), "confirmed" (the porter has agreed), "open" (nobody has an answer).

| # | Decision | Answer | State | Date | Where it is in the code |
| --- | --- | --- | --- | --- | --- |

### The factors of the clocks

For decisions 6 and 20. The clock is 100 MHz times `CLKFBOUT_MULT_F`, divided by `DIVCLK_DIVIDE` and by `CLKOUT0_DIVIDE_F`.

| Clock | `CLKFBOUT_MULT_F` | `DIVCLK_DIVIDE` | `CLKOUT0_DIVIDE_F` | Frequency in Hz | Difference to the original | Frames per second |
| --- | --- | --- | --- | --- | --- | --- |

### The map of the HyperRAM

For decisions 5 and 17, in units of 8 KB. The core has the units `0x0200` to `0x03FF`.

| Region | First unit | Units | Constant in `globals.vhd` |
| --- | --- | --- | --- |

### The keys

For decision 14. The porter confirms each row.

| Key of the machine | Key of the MEGA65 | Confirmed |
| --- | --- | --- |

## Left out on purpose

Every feature of the machine that this core does not have, the constant or the code that leaves it out, and what bringing it back would need.

| Feature | Left out by | To bring it back |
| --- | --- | --- |

## Milestones

| # | Milestone | Proof | Date | Commit |
| --- | --- | --- | --- | --- |

### What the first picture proves, and what it does not

Fill this in on the day of milestone 5. The right column is the list of what to test next.

| Proven by the picture | Still open |
| --- | --- |

## Proven, and how

For each part of the core that works, the strongest proof that exists, in these words: "simulated", "built for R3, timing met", "seen on hardware by the porter (R6, HDMI)", "not synthesized", "not tested on hardware". Add a row with every milestone. Update it when a proof gets stronger, and when a change makes an old proof worthless.

| Part | Proof | Date |
| --- | --- | --- |

## Places still marked `@PORT-TODO`

The count of `git grep -n "@PORT-TODO" -- CORE AUTHORS | wc -l`, with the date. The first entry is from the first day. It has to reach zero.

## Notes for the next session

What the next session has to know and cannot see in the code: a build that is running, a trap that was found, a file that is half done.
