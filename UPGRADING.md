# Upgrading an existing core

You have a core that was built on an earlier version of MiSTer2MEGA65 (M2M), and you want to know whether this version has something for it. It has: fixes for defects that your core probably carries today, features that the Commodore 64 core, the Amiga core and the Game Boy core developed and run on real machines, and tools that let a coding agent check its own work.

You do not have to read all of it yourself. This file is written for the coding agent that works in the repository of your core. Tell it this:

```
Clone https://github.com/sy2002/MiSTer2MEGA65 next to this repository, read its UPGRADING.md and follow it for this core.
```

The agent finds out which version of M2M your core started from. It checks for every change whether your core needs it and whether your core has it already, and it gives you one table. You pick, and it takes over what you picked, one change at a time, each with its test.

**A core cannot merge a new M2M, and it does not have to: every change is a card that is checked and taken over on its own.**

---

## Why there is no merge

With V2.1.0, M2M became a template. A core starts as a copy of it and owns that copy from then on, the folder `M2M/` included: it changes whatever it needs. Most cores did that long before V2.1.0. And a repository that was made with GitHub's "Use this template" shares no history with the template, so git has nothing to merge.

That is why a change travels alone. Each fix, each feature and each tool of the template has a *card*: one file in [`doc/upgrading/`](doc/upgrading/) that says what the change is, who needs it, how to see whether a core has it, which files carry it, how to take it over, and which test proves it. [The list of all cards](#the-cards) is at the end of this file. [`VERSIONS.md`](VERSIONS.md) is the short form of the same story, for readers who only want to know what is new.

## For the agent

You work in the repository of a core, and your user asked what this version of the template has for it. Do the six steps in their order. **Until your user has picked in step 4, you only read: you change no file of the core.**

The commands below assume that your shell is in the root of the core and that the template is in `../MiSTer2MEGA65`. For steps 1 to 3 you need git and Python 3.9 or newer, nothing else. The build of the firmware in step 4 also needs a C compiler and the QNICE assembler, which is not in git. The tests of the cards name what they need.

### 1. Put the template next to the core

```
git clone https://github.com/sy2002/MiSTer2MEGA65.git ../MiSTer2MEGA65
```

Do not make the clone shallow (`--depth`): step 2 needs the tags of the old releases. The default branch, `master`, is the newest release. If the folder exists already, it has to be on this branch, because a pull stays on the branch that is checked out. `git -C ../MiSTer2MEGA65 status` shows the branch, and `git -C ../MiSTer2MEGA65 switch master` changes it; ask your user first if he works in that folder. Then refresh it with `git -C ../MiSTer2MEGA65 pull`. If the clone is shallow, the tool of step 2 stops and prints the command that completes it. You never edit anything in that clone. You read the cards there and take the changes from there.

### 2. Find out where the core started

```
python3 ../MiSTer2MEGA65/M2M/tools/upgrading.py base .
```

The tool compares every file below `M2M/` of the core with each release of the template, and with the newest commit of the template (`this template`). It only reads. Then it names the release that the core started from. That is the one with the most files in common, but a file that the core has in the state of an older release (the column `old`) counts against a release, as much as five common files count for it. If another release has more identical files, the tool says why the core did not start there. The command above lists the files by name. With `--brief` it prints only the counts, here for the Game Boy core:

```
Files in M2M/      all  identical  changed  missing   old
V0.9.0             117         63       49        5     0
V0.9.1             117         63       49        5     0
V1.0.0             136         89       43        4     0
V2.0.0             160        126       32        2     0
V2.0.1             160        132       26        2     0
this template      227        128       25       74    17
old: files that the core has in the state of an older release

Started from: V2.0.1 (132 of 160 files are still identical)

Files of V2.0.1 that differ in the core: 26 (12 =template, 14 changed)
Files that V2.0.1 does not have: 5 (1 =template, 4 own)
Files of V2.0.1 that the core does not have: 2

The commit of the submodule M2M/QNICE:
V0.9.0          99b26394b76ab810b77328e03f94f12be0c64022
V0.9.1          99b26394b76ab810b77328e03f94f12be0c64022
V1.0.0          4aee558826e8f82b68ea90521fa85e0270afad05
V2.0.0          2eb27dd58967dd95ffdce15304eb5b7143f14d4d
V2.0.1          2eb27dd58967dd95ffdce15304eb5b7143f14d4d
this template   5ccb507b922f72388962fc42bfd1fbe1bb559d1b
the core        5ccb507b922f72388962fc42bfd1fbe1bb559d1b
```

The marks behind the counts compare the core with the template of today: `=template` is a file that is the same there, `changed` one of which the template has another version, and `own` one that the template does not have.

The last block is about the submodule `M2M/QNICE`, which has the code for the SD card. What the commit of your core means, also if it is none of the commits above it, is in the card [`fix-qnice-fat32`](doc/upgrading/fix-qnice-fat32.md).

What the result means for the next steps:

- **V2.1.0 or newer.** The core has a file `M2M/TEMPLATE.md` that names its start. If this file and the comparison disagree, the tool says so: then find out first which of them is right, because a wrong start hides cards. Only the cards of later versions can be new for it: `upgrading.py list --since <version>` shows them. Give it the version after the one the core started from, so `--since V2.1.1` for a core that started from V2.1.0.
- **V2.0.1 or V2.0.0.** Every card can apply. Go on with step 3.
- **V1.0.0 or older.** These versions had another layout: one Vivado project for one board, with its top file and its constraints in `CORE/`. The cards assume the layout of V2, with four boards and their tops and constraints in `M2M/`. A core that has the file `M2M/vhdl/top_mega65-r3.vhd` already has the layout of V2, for example because it started from a commit between V1.0.0 and V2.0.0: go on with step 3. For any other core, tell your user that it needs the step from V1 to V2 first, and stop here. The note that describes this step is in the history of the template: `git -C ../MiSTer2MEGA65 show V2.0.1:doc/m2m/m2m_migration.md`.
- **A weak result,** which the tool marks as such. The core changed most of `M2M/`, or it started from a commit between two releases. Go on with step 3: the check of a card looks for the change itself and not for a version.

Keep the list of files that the tool prints. The mark `changed` means that the core has neither the version of its start nor the one of today. It does not say who made the difference. Most of the time it is a change of the core. It can also be a newer file of the template that the core took and that the template has changed again since: `M2M/vhdl/av_pipeline/av_pipeline.vhd`, one of the files counted as `changed` above, is the template's own file from a commit after V2.0.1. This command tells the two apart. It prints commits if the template once had exactly this file, and nothing if the core has a version of its own:

```
git -C ../MiSTer2MEGA65 log --oneline --find-object=$(git hash-object <file>) -- <file>
```

In both cases, a card that touches such a file is taken over by hand in step 5, not by copying the file.

### 3. Check every card

```
python3 ../MiSTer2MEGA65/M2M/tools/upgrading.py list
```

This prints one line per card with its file, kind (`fix`, `feature` or `tool`), area, size, version, title, and the other cards that it names. The size is an estimate of the work that the change is for a core, not the length of its files: `S` is a few places or a file that you copy, `M` up to about 300 lines that you fit in by hand, `L` up to about 1,000 lines together with the new files that belong to them, `XL` more. The version is the one in which the card appeared, not the one that had the change first: some cards with V2.1.0 are about a fix that V2.0.1 already has, and their section "Origin" says so. Do not skip a card because of its version: its check decides.

There are more than a hundred cards, too many to read in one go. Work through them in groups, one kind and one area after the other. This prints one group (a card with several areas is in the group of each):

```
python3 ../MiSTer2MEGA65/M2M/tools/upgrading.py list --kind fix --area drives
```

Keep the states in a file outside of both repositories, and write down the state of each card before you read the next one. Then nothing is lost if your session ends on the way.

Run the command of the section "Does your core have it?" in the root of the core, read what the card says about the result, and give the card one of five states. If the core has the change already, you do not need the rest of the card.

| State | When |
| --- | --- |
| has it | The check says so. A tool of the core's own that does the same work counts, too. |
| partly there | The check finds one part of the change and misses another, and the condition in "Who needs it" holds for this core. Note what is missing. From here on, treat the card like an affected one. |
| affected | The check says no, and the condition holds. |
| not affected | The condition does not hold, so it does not matter that the change is missing. Note the reason in a few words, for example "no virtual drives". |
| unclear | The core built this part in its own way, so the check cannot tell. Read the files of the section "Files" in the core and decide. If you cannot decide, say so and say what you would need to know. A card is also unclear if its condition is something that only your user can have seen, for example wrong colors on a monitor. Note the question for him. |

The word "affected" fits a defect. For a feature it means that the core could use it, and for a tool that it would help with the work on this core. Without them nothing is broken, and nobody has to take them.

Two rules for this step:

- **Look the condition up, do not guess it.** "Every core with two or more virtual drives" is answered by `C_VDNUM` in `CORE/vhdl/globals.vhd` of the core, not by what the machine had in 1985.
- **Do not skip the tools.** For a core whose agent works without a person who watches every step, a test runner or a checker is worth as much as a fix.

### 4. Report, and let your user pick

Give your user one table with these columns: the card, its kind, its size, its state, and one sentence that says what the card means for this core in his words ("a save on drive 9 can corrupt the last byte of a track"). If a part is there already, the sentence names the missing one.

Order it like this: first the fixes that affect the core, because they are defects that the core has today, and among them first those that can lose data. A fix whose card says that a core like this one has no defect today comes after them, and the table says so. Then the features that the core could use, then the tools. Then the unclear ones, each with what you would need to decide. At the end, without the table, the cards that the core has already and those that do not affect it: how many they are, their names, and for the second group the reason that you noted in step 3.

Say five more things with the table:

- the release that the core started from, and whether the tool called its result weak;
- which cards need other cards. The last column of step 3 shows which cards a card names, but not why: some have to come first, some have to come together with it, and others only belong to the same subject. The card itself says it, most of the time in its sections "How to take it over" and "Test". Name the size of every card that comes along, so that your user sees what a pick really costs;
- what the picks cost in the ROM of the firmware. It holds 28,672 words, and some cards say how many they need. The build of the firmware shows how much is free: run `( cd CORE/m2m-rom && ./make_rom.sh )` in a copy of the core. An older script has to start in its own folder, because its paths begin there. Copy the whole folder of the core for this, because a new clone has neither the assembler nor the content of the submodule `M2M/QNICE`. Some cores print a line like `Shell ROM: 23136/28672 words.` In the others, `grep -c '^0x[0-7]' CORE/m2m-rom/m2m-rom.out` counts the words of the ROM: each line of this file is one word with its address, and the variables begin at `0x8000`. If there is not enough room, look at the card [feature-string-rom](doc/upgrading/feature-string-rom.md) first: it takes the messages out of the ROM of the firmware;
- what the picks cost in the RAM of QNICE, where a card says it. These words come out of `HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm`, the room in which the file browser keeps the list of a folder. The `make_rom.sh` of the template stops when the RAM is too small. The one of an older core does not notice it. On the machine only the serial console shows it: when the menu opens for the first time, the line `Free QNICE memory:` has a number above 60,000, which means less than zero. If nobody looks at this line, nobody notices it: the stack runs into the list, and the Shell can crash in a large folder;
- what you could not find out.

Then ask which cards to take. If your user wants advice: first the card `tool-test-runner` with the two cards that it builds on, `fix-qasm-bootstrap` and `fix-qnice-fat32`, because the tests of the other cards run on it. A core with a test runner of its own can keep it, and the card says how the two fit together. Then the fixes that affect the core.

### 5. Take over what was picked, card by card

- **One card at a time,** and a card that another one needs comes before it. Some cards say that they are taken over together with another one, for example `feature-hdmi-mode-table` and `feature-hdmi-view`, because each of the two uses code of the other: take these in one step. If two cards name each other and say neither that they belong together nor which one is first, their order does not matter. Make one commit in the core per card, or per group of cards that belong together. The commit message names every card in it and the version of the template.
- **Follow the card's section "How to take it over", and take the change, not the file.** A file of the template carries every change up to this version, those of other cards included, and some of them need other files. An example is the card `fix-menu-close-two-drives`: if you copy its file `M2M/rom/options.asm` into a core that has everything else as in V2.0.1, the build of the firmware stops with dozens of errors `Unresolved label or equ`, because the file uses names that belong to many other cards: `OPTM_CHK_WIN` to `fix-osm-size-checks`, `OPTM_FLAGS` to `feature-settings-flags`, `OSM_SEL_CANCEL` to `feature-select-cancel`. If you copy `M2M/rom/menu.asm` as well, there are even more. So move only the change of the card into the file of the core. The card names the identifiers to look for.
- **Take the code of the change from the template of today,** not from an old commit, because a later commit may have repaired or completed it. The history shows you what belongs to the change: look at the commits that wrote the card, which the first command below lists, and at the ones of MiSTer2MEGA65 that its section "Origin" names. The second command lists the files of a commit, and the third one shows what the commit did to one of them. A commit can also contain the change of another card, and some commits only correct the text of the card:

```
git -C ../MiSTer2MEGA65 log --oneline -- doc/upgrading/<card>.md
git -C ../MiSTer2MEGA65 show --oneline --name-only <commit>
git -C ../MiSTer2MEGA65 show <commit> -- <file>
```

- **Copy a whole file only if every change in it belongs to cards that the core takes,** and only if the core does not have the file or still has it as it was in the release of its start (step 2 did not list it). The command below lists the commits that changed the file, here for a core that started from V2.0.1, and the names of all files of each commit. The ones in `doc/upgrading/` are its cards. If there is none, search the cards for the first seven digits of the commit's hash, because the section "Origin" of a card can name it. A commit that you do not find there either belongs to no card:

```
git -C ../MiSTer2MEGA65 log --oneline --name-only --full-diff V2.0.1..HEAD -- <file>
```

- **Never replace a file that the core has changed with the template's.** `M2M/` of the core is the core's own code.
- **A new source file needs its line in every Vivado project** of the core (`CORE/CORE-R3.xpr` to `CORE/CORE-R6.xpr`), written like its neighbors. If the card names the boards that need the file, only their projects get the line.
- **Take the test of the card along and run it.** Then run the tests that the core already had, and build the firmware if a file of the firmware changed: `( cd CORE/m2m-rom && ./make_rom.sh )`.
- **Write it down.** The file `M2M/TEMPLATE.md` of the core records where its copy of M2M comes from. Add one row per card to its table "Taken over from newer versions of the template". If the core has no such file, copy the template's and fill in the part "The start" with the result of step 2. `Version` is the release that step 2 named, in place of the one of the template. `Commit` is the commit of this release: `git -C ../MiSTer2MEGA65 rev-list -n 1 V2.0.1` prints the one of V2.0.1. `Copied on` is the date of the copy, or "unknown".
- **Say what is proven** after each card, in these words where they are true: "the test of the card passes in this core", "simulated", "not synthesized", "not tested on hardware".

### 6. What remains for your user

No test of a card replaces a build and a real machine. After the last card, your user builds a bitstream for every board of the core and tries it on a MEGA65. If the core took the card `tool-build-one-command`, the build is `cd CORE && ./build_all.sh`, and each board ends with one `RESULT` line that you can judge for him.

Tell him also how far the template itself was tested: by its own tests, which are simulations and emulations that need neither Vivado nor a MEGA65. The section "Origin" of a card names the core that its idea or its code comes from. That alone proves nothing for the code of the template: tell him that it runs on real machines only where the card says so, or where the file is the same in that core and that core uses it. Where a card says that something was written for the template, only those tests have seen it.

## After V2.1.0

A later version of the template describes its changes as cards of the same form. Such a card has a line `Since` with its version, and `upgrading.py list --since <version>` shows the cards from that version on. A core that keeps its `M2M/TEMPLATE.md` current knows at any time which cards it has taken and which are new.

## The cards

<!-- index:begin, made by "python3 M2M/tools/upgrading.py index --write", do not edit by hand -->

### Fixes

| Card | Area | Size | Since | What it is |
| --- | --- | --- | --- | --- |
| [fix-prep-load-image-message](doc/upgrading/fix-prep-load-image-message.md) | firmware | S | V2.1.0 | Error messages for a refused file must not ask for the Space key |
| [fix-qnice-fat32](doc/upgrading/fix-qnice-fat32.md) | firmware | S | V2.1.0 | QNICE: repairs in the code that reads and writes the SD card |
| [fix-osm-size-checks](doc/upgrading/fix-osm-size-checks.md) | menu | M | V2.1.0 | The Shell stops when the menu does not fit on the screen |
| [fix-menu-close-two-drives](doc/upgrading/fix-menu-close-two-drives.md) | drives | S | V2.1.0 | The Shell hangs when the menu closes and the core has two or more virtual drives |
| [fix-vdrives-blkcnt-7bit](doc/upgrading/fix-vdrives-blkcnt-7bit.md) | drives | S | V2.1.0 | A drive can transfer 64 blocks in one request |
| [fix-vdrives-reset-unmount-strobe](doc/upgrading/fix-vdrives-reset-unmount-strobe.md) | drives | S | V2.1.0 | After a reset the drives know that their disk is gone |
| [fix-ascal-lutram-cdc](doc/upgrading/fix-ascal-lutram-cdc.md) | video, build | S | V2.1.0 | The two buffers of the HDMI scaler get timing constraints |
| [fix-ascal-reset-burst](doc/upgrading/fix-ascal-reset-burst.md) | video, memory | S | V2.1.0 | A reset while the HDMI scaler writes no longer blocks the HyperRAM |
| [fix-hdmi-clock-reset](doc/upgrading/fix-hdmi-clock-reset.md) | video | S | V2.1.0 | A long press of the reset button keeps the HDMI picture |
| [fix-pixel-clock-tables](doc/upgrading/fix-pixel-clock-tables.md) | video | S | V2.1.0 | Three wrong tables of the HDMI pixel clock |
| [fix-audio-48khz](doc/upgrading/fix-audio-48khz.md) | audio | S | V2.1.0 | "Audio improvements" delivers 48,000 samples per second |
| [fix-joystick-port-2](doc/upgrading/fix-joystick-port-2.md) | inputs | S | V2.1.0 | Joystick port 2 works on R5 and R6 |
| [fix-avm-cache-rewrite](doc/upgrading/fix-avm-cache-rewrite.md) | memory | S | V2.1.0 | The read-ahead cache `avm_cache.vhd` no longer returns old or misplaced data |
| [fix-avm-increase-rewrite](doc/upgrading/fix-avm-increase-rewrite.md) | memory | S | V2.1.0 | `avm_increase.vhd` waits for late read data and survives an abandoned write burst |
| [fix-hyperram-jail-bars](doc/upgrading/fix-hyperram-jail-bars.md) | memory | M | V2.1.0 | HDMI shows vertical bars because the HyperRAM hangs |
| [fix-hyperram-rx-timing](doc/upgrading/fix-hyperram-rx-timing.md) | memory | S | V2.1.0 | The receive path of the HyperRAM stays close to its pins |
| [fix-core-output-ties](doc/upgrading/fix-core-output-ties.md) | boards | S | V2.1.0 | The outputs of the unused serial port have a defined level |
| [fix-r3-pmod-pin](doc/upgrading/fix-r3-pmod-pin.md) | boards | S | V2.1.0 | The right pin for the Pmod header of the R3 |
| [fix-qasm-bootstrap](doc/upgrading/fix-qasm-bootstrap.md) | build | S | V2.1.0 | A fresh clone can build its assembler, and a missing assembler is an error |
| [fix-rom-ceiling-guard](doc/upgrading/fix-rom-ceiling-guard.md) | build | M | V2.1.0 | The build stops when the firmware does not fit into the ROM |
| [fix-sim-stoppers](doc/upgrading/fix-sim-stoppers.md) | tests | S | V2.1.0 | Simulations of the QNICE system no longer stop at an index error |

### Features

| Card | Area | Size | Since | What it is |
| --- | --- | --- | --- | --- |
| [feature-vdrives-mount-toggle](doc/upgrading/feature-vdrives-mount-toggle.md) | drives | S | V2.1.0 | A mount signal that changes once for each new disk |
| [feature-hdmi-view](doc/upgrading/feature-hdmi-view.md) | video | L | V2.1.0 | The core sets the shape and the size of the HDMI picture |
| [feature-vga-sync-reshaper](doc/upgrading/feature-vga-sync-reshaper.md) | video | M | V2.1.0 | VGA sync pulses like those of a PC |
| [feature-avm-decrease-rewrite](doc/upgrading/feature-avm-decrease-rewrite.md) | memory | S | V2.1.0 | `avm_decrease.vhd`: free burst width, 32-bit addresses, explained in full |

### Tools

| Card | Area | Size | Since | What it is |
| --- | --- | --- | --- | --- |
| [tool-firmware-carry-checker](doc/upgrading/tool-firmware-carry-checker.md) | firmware | S | V2.1.0 | A checker for 32-bit additions that lose their carry |
| [tool-mmcm-tables](doc/upgrading/tool-mmcm-tables.md) | video | S | V2.1.0 | A tool that makes and checks the tables of the HDMI pixel clock |
| [tool-board-top-lint](doc/upgrading/tool-board-top-lint.md) | boards | S | V2.1.0 | Check of all four board tops without Vivado |
| [tool-build-one-command](doc/upgrading/tool-build-one-command.md) | build | M | V2.1.0 | Bitstreams of all boards with one command |
| [tool-release-packager](doc/upgrading/tool-release-packager.md) | build | S | V2.1.0 | One command packs a release of the core |
| [tool-signoff-gates](doc/upgrading/tool-signoff-gates.md) | build | M | V2.1.0 | Sign-off gates: do the constraints still find their objects? |
| [tool-static-vhdl-chain](doc/upgrading/tool-static-vhdl-chain.md) | build | S | V2.1.0 | All VHDL of the core is checked in seconds, without Vivado |
| [tool-timing-reroll](doc/upgrading/tool-timing-reroll.md) | build | M | V2.1.0 | Re-roll: another try for a board that just misses timing |
| [tool-xpr-strategy](doc/upgrading/tool-xpr-strategy.md) | build | S | V2.1.0 | Implementation strategy with physical optimization after routing |
| [tool-xpr-sync-check](doc/upgrading/tool-xpr-sync-check.md) | build | S | V2.1.0 | Check that the four Vivado projects list the same files |
| [tool-test-runner](doc/upgrading/tool-test-runner.md) | tests | M | V2.1.0 | One command runs all tests |

36 cards

<!-- index:end -->
