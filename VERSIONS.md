Version 2.1.0 - MONTH DAY, YEAR
===============================

M2M is now a template: a core copies it once and changes its copy as that core
needs it. This version brings in the fixes and features that grew in the cores
built on it (the Commodore 64, the Amiga 500 and the Game Boy Color), repairs
what was found on the way, and adds tests and documentation from which a
coding agent can work.

`UPGRADING.md` is for a core that exists, `doc/starting-a-core.md` for a new
one, `AGENTS.md` for a coding agent, and `doc/developers/` has one chapter per
subject. The names in parentheses are cards in `doc/upgrading/`. Each card
says who needs the change, how to take it over and how it is tested. The last
part of this entry lists what a core meets that copies whole files of `M2M/`.

<!-- TODO sy2002: how the release was tested on hardware -->
This version was checked with the tests of the template: simulations, runs of
the firmware in the QNICE emulator and checks of the sources
(`doc/developers/testing.md`). In one of the simulations the complete firmware
runs with the menu of the demo core, while a script presses the keys and a
model takes the place of the SD card; in others the demo core runs, and its
picture is checked up to the pins of the VGA connector. All this cannot show
whether a bitstream meets its timing or how real monitors, SD cards and disk
drives behave: that needs a build with Vivado and a MEGA65.

Improvements
------------

### Menu and Shell

* The menu of the demo core has the settings for picture and sound that a user
  of the MEGA65 knows from other cores: display modes, sync, filters, zoom,
  VGA modes, volume, stereo mix and the size of the menu. A card says which
  lines every core should offer, and which wire belongs to which line (card
  `feature-standard-menu`).

* Added submenus inside submenus (card `feature-menu-nested`), and menu lines
  that are only visible while an item of another group is selected, for
  example the HDMI modes for NTSC (card `feature-osm-deps`).

* Added warning windows, which explain the side effects of a setting before it
  is switched on (card `feature-warning-windows`). `OSM_SEL_PRE` of the core
  can refuse a selection (card `feature-select-cancel`), and `config.vhd` can
  have settings that are saved but have no line in the menu (card
  `feature-settings-flags`).

* Added menu lines that start an action, for example "Format disk", instead of
  holding a setting. The flag `OPTM_G_ACTION` marks them, and the settings
  file never remembers them (card `feature-menu-action-items`).
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/77)

* Several switches can share one menu group. The Shell has always worked like
  this; now `config.vhd` has the rules, and a test checks them (card
  `feature-menu-shared-ids`).
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/40)

* The menu can have 512 lines instead of 254 (card `feature-menu-512-items`),
  cursor left and right jump to its first and last line (card
  `feature-menu-first-last`), and the Shell checks the height of all submenus
  when it starts (card `feature-menu-height-boot`).

* On HDMI and in VGA Standard, the letters of the menu are complete and smooth
  in all nine sizes; before, they lost strokes below 100%. On a 15 kHz screen
  this holds for 100, 88, 75, 63 and 50%. The font needs no block RAM any more
  (card `feature-osm-scale`).

* In the demo core, the user chooses the size of the menu in a submenu, from
  100 to 50% (card `feature-osm-scaling-menu`).
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/4)

* A help page can have a title in the color of the headlines: its first line
  with two equals signs in a row (card `feature-help-page-titles`).

* The Shell calls `HANDLE_CORE_IO` of the core all the time, also while the
  menu is open (card `feature-core-io-hook`), and `OPTM_LIVE_TEXT` changes a
  menu line without drawing the menu again (card `feature-live-text`). With
  both, the demo core shows the time in its menu.

* Added the routine `M2M$RESET_CORE`, with which the firmware resets the
  machine like a short press of the reset button, for example for a menu line
  "Reset" (card `feature-reset-core-routine`).

* Space on the menu line of a cartridge or ROM unloads it, if the callback
  `UNLOAD_CRTROM` of the core does so (card `feature-unload-crtrom`).

* Moved the messages of the Shell, nearly a third of the firmware (card
  `feature-string-rom`), and the tables of the HDMI filters (card
  `feature-filter-rom-device`) out of the firmware ROM into block RAMs of
  their own.

### Drives and files

* Large folders open much faster in the file browser: 1.5 instead of 18.8
  seconds for 3,546 files in the C64 core (card `feature-browser-sort`).

* Cursor up and down, when held, repeat 20 times per second, and up to 76
  times in the file browser (card `feature-key-repeat-realtime`), which now
  scrolls by a line without drawing the page again (card
  `feature-browser-scroll`).

* Added "next disk": one key press mounts the disk image that follows in the
  folder. F10 does this in the demo core (card `feature-next-disk`).

* The core can remember its disk images, cartridges and ROMs, and mounts and
  loads them again at its next start (card `feature-remember-files`). The user
  switches this on in the menu, for each drive, cartridge or ROM. `RMB_FILES`
  in `CORE/vhdl/config.vhd` is their number, and 0 leaves the feature out.
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/67)

* In the demo core, the user can load two small ROMs, a picture for the ball
  and colors for the paddle, and unload them with Space. The first one goes
  into `CORE/vhdl/demo_rom.vhd`, the example for a device that takes a file
  and says what is wrong with it, the second one into a plain RAM (no card).

* Added the optional `img_mounted_toggle_o` output to `vdrives`. Each drive's
  bit changes exactly once per image event, including replacement and unmount
  (card `feature-vdrives-mount-toggle`). Thanks to Muse (Shoestring) from the
  Apple II core for proposing the persistent disk-change token.

* A virtual drive can keep its disk image and the unsaved data in it during a
  reset (card `feature-vdrives-keep-mounted`). A block that the Shell has not
  taken from the drive yet is lost. `unmount_on_reset_i` of `vdrives.vhd` has
  one bit per drive, and the demo core has a menu line for each. Then also
  connect `reset_hard_core_i`, so that a long press of the reset button still
  unmounts all drives. Without these two inputs, every reset does.

* A menu line can load a ROM into a memory that has no logic of its own: a
  block RAM, with the new type `C_CRTROMTYPE_PLAIN`, or the HyperRAM (card
  `feature-rom-without-csr`). Before, the Shell wrote into this block RAM or a
  register of the HyperRAM at each start, and waited forever after a load. The
  core checks the size in `PREP_LOAD_IMAGE`. Thanks to Rhialto for the report.
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/56)

### Video

* An HDMI mode is now one row in the table `C_VIDEO_MODES` and not nine places
  in three files (card `feature-hdmi-mode-table`), and there are two more with
  59.94 Hz for machines with an NTSC picture (card `feature-ntsc-hdmi-modes`).
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/60)

* The demo core has flicker-free: it switches between two clocks, one a little
  too slow for HDMI and one a little too fast, and so keeps step with HDMI
  without a tear line (card `feature-flicker-free`). V2.0.1 already measured
  which side is ahead, but the demo core ignored it. This works in the HDMI
  modes with 50 Hz, and the line "Sync: Off" in the menu switches it off.

* Added six raw HDMI modes: the machine keeps its exact speed, HDMI follows
  its frame rate, and no tear line wanders through the picture (card
  `feature-hdmi-genlock`). Not every display accepts such a frame rate, so in
  the demo core "Sync: Raw" is a line of the menu with a warning window, and
  not the default.

* Added optional, core-configurable HDMI output fitting: `HDMI_VIEW` in
  `CORE/vhdl/globals.vhd` sets the physical aspect ratio of the uncropped and
  of the cropped view, and four sizes of the cropped view can be selected at
  runtime (card `feature-hdmi-view`). The demo core takes 4:3, and for its
  "Zoom-in" 16:9 with three sizes. `C_HDMI_VIEW_LEGACY` keeps the old picture,
  apart from one row less in 576p 5:4.

* "Zoom-in" shows the part of the picture that `HDMI_ZOOM_WINDOWS` sets. It
  was fixed to that of a PAL C64 (card `feature-crop-window`).

* Added eight HDMI filters, among them two with the look of a CRT (card
  `feature-hdmi-filters`), and a routine that loads any other pair of filters
  while the core runs (card `feature-hdmi-filter-loader`). The demo core has
  all eight in its menu, with Lanczos as the default. The tables come from
  MiSTer, and KiDra chose the pair of the filter Scanlines.

* HDMI shows interlaced pictures without flicker, if the core tells the two
  fields apart with the new output `video_fl_o` (card `feature-interlace`).

* The demo core sends a 15 kHz picture, like a PAL machine, and has a submenu
  for the three VGA modes: Standard for PC monitors, and 15 kHz with HS/VS or
  with CSYNC for old monitors and television sets. A help page says which mode
  fits which display, and that 31 kHz can damage a tube display for 15 kHz
  (card `feature-vga-modes-menu`).

* Added an optional, core-configurable sync-pulse reshaper for analog VGA
  Standard mode, for monitors that show wrong colors, with VESA DMT presets
  (card `feature-vga-sync-reshaper`). The stock profile is an exact
  wire-through; `VGA_STD_SYNC` in `CORE/vhdl/globals.vhd` changes it.

* VGA Standard has a plain line doubler, which needs only two clocks per pixel
  and no block RAM (card `feature-line-doubler`). MiSTer's Hq2x, which needs
  four, is still there: `VGA_LINEDOUBLER` in `CORE/vhdl/globals.vhd` chooses.

* The core can move its analog VGA picture and each of its four edges, for
  example to center it on a CRT, if `VGA_ADJUST` in `CORE/vhdl/globals.vhd` is
  `true` (card `feature-screen-center`).

### Audio

* Added a volume and a stereo mix, for HDMI and for the analog jack (card
  `feature-volume-stereo`). The demo core has a submenu for both, and F13 and
  F14 change the volume.

### Memory

* The HDMI frame buffer is in the SDRAM on R4, R5 and R6, so that the core has
  the HyperRAM nearly for itself there. On R3 nothing changes (card
  `feature-sdram-framebuffer`).
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/31)

* The build stops when the frame buffer grows into the HyperRAM of the core on
  R3 (card `feature-framebuffer-budget-assert`).

* Added `hyperram_mount_buffer.vhd`, a ready buffer for disk images in the
  HyperRAM (card `feature-hyperram-mount-buffer`), and rewrote
  `avm_decrease.vhd`, which now has a free burst width and takes 32-bit
  addresses (card `feature-avm-decrease-rewrite`).

### Inputs

* Added keyboard shortcuts: while the menu is closed, F9 to F14 do what the
  core wants, for example open the file browser (card
  `feature-keyboard-shortcuts`).

* The core chooses the key that opens the menu, which was always Help (card
  `feature-osm-hotkey`), and gets a Caps Lock signal that stays valid while
  the menu is open (card `feature-capslock-to-core`).

* Added settings per joystick port for an Amiga mouse, which looked like held
  joystick directions before (card `feature-amiga-mouse`), and for Atari
  paddles, of whose range less than half worked (card
  `feature-atari-paddles`).
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/48)

* A core that pulls joystick lines low, for example to read a SNES pad, no
  longer reads its own signal back, and "flip joystick ports" moves the
  outputs as well. `JOY_FILTER` in `CORE/vhdl/globals.vhd` switches the filter
  of the lines off (card `feature-joy-lines`).

### Boards

* The pins of the internal floppy drive reach the core on all boards. The disk
  controller is the job of the core (card `feature-floppy-pins`).

### Build, release and tests

* Added `CORE/build_all.sh`, which builds the bitstreams of all boards with
  one command (card `tool-build-one-command`). It places and routes a board
  again that misses its timing by a little (card `tool-timing-reroll`), for
  which the projects have a new strategy (card `tool-xpr-strategy`). Ctrl-C
  ends the build with everything that Vivado has started (card
  `tool-build-ctrl-c`).

* A build with this script fails when an important timing constraint does not
  find its object, or when a clock is too fast for a part of the FPGA (card
  `tool-signoff-gates`). This second gate, for the pulse width, has not read
  the report of a real Vivado build yet. If it cannot read one, the build ends
  with `SIGNOFF-FAILED`: look at the pulse width in the timing summary. If it
  is fine, write 0 into `signoff_check_pulse_width` in `signoff_gates.tcl`.

* The synthesis now stops at a false assertion in the VHDL, which Vivado
  ignores without the option `-assert` (card `tool-synth-assertions`), and its
  log leaves out four groups of harmless warnings (card
  `tool-synth-warning-filter`).

* Added the generic `make_release.py` packager and a stock-demo
  `CORE/release.toml` for the core identity, the file names, the `.cor`
  metadata and the release-document policies (card `tool-release-packager`).
  Core-specific checks can go into an optional `CORE/release_hooks.py`.

* The version of the core stands in one place, `CORE_VERSION` in
  `CORE/vhdl/config.vhd`. The texts for the user and the name of the settings
  file are built from it, and `make_release.py` compares it with the release
  (card `feature-core-version-constant`).

* Added `python3 run_tests.py gate`, which runs all quick tests, without
  Vivado and without a MEGA65 (card `tool-test-runner`).

* Added `.github/workflows/gate.yml`: GitHub runs the same quick tests for
  every push and for every pull request, also in a core that is made from the
  template (card `tool-ci-gate`). This is free in a public repository. A core
  that does not want it deletes the file.

* Added a simulation of the whole Shell: the real firmware runs with the menu
  of the core, and a script presses the keys and inserts an SD card (card
  `tool-fullsystem-sim`).

* Added four checks of the sources that need no Vivado: the VHDL of the core
  (card `tool-static-vhdl-chain`), every source file of the Vivado projects
  (card `tool-source-check`), the file lists of the four projects (card
  `tool-xpr-sync-check`) and the wiring of the four board tops (card
  `tool-board-top-lint`).

* Added `M2M/tools/check_menu.py`, which finds parts of the menu that do not
  fit together, for example a `C_MENU_*` constant with the number of a wrong
  line (card `tool-menu-checker`). The gate also fails for a constant without
  the text of its line in a comment, because nobody can check its number.

* The firmware can use the names of menu lines, menu groups and devices in the
  VHDL files (card `tool-osm-const-export`).

* Added a tool that makes and checks the tables of the HDMI pixel clock (card
  `tool-mmcm-tables`), and a checker for 32-bit additions in the firmware that
  lose their carry (card `tool-firmware-carry-checker`).

### Documentation

* Heavily improved documentation: Wiki and "The Ultimate Porting Guide", and
  in the repository `UPGRADING.md` with its cards, `doc/starting-a-core.md`,
  one chapter per subject in `doc/developers/`, and `M2M/TEMPLATE.md`, in
  which a core notes its version of M2M and its own changes.

* Added cards for three fixes of V2.0.1, for cores that started from V2.0.0:
  the "jail bars" (card `fix-hyperram-jail-bars`), joystick port 2 on R5 and
  R6 (card `fix-joystick-port-2`) and a Pmod pin of R3 (card
  `fix-r3-pmod-pin`). Thanks to AnttiLukats and rjaremczak for two of them.
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/54)

* Support for AI coding assistants: Added AGENTS.md and CLAUDE.md

Bug fixes
---------

### Menu and Shell

* The firmware now stops with a clear fatal error message instead of silently
  corrupting the on-screen display when the menu does not fit on the screen or
  into its window (card `fix-osm-size-checks`). The maximum height is
  `VGA_DY/16 - 2` lines; the testbed is `M2M/rom/tests/menu_test.asm`. Thanks
  to Muse (Shoestring) from the Apple II core for reporting the corrupted
  rendering that led to this find.

* The menu gets smaller by itself when it does not fit into the picture. In
  the HDMI modes with 480 lines the last lines of the file browser and of the
  help pages were missing (card `fix-osm-rows-fit`).

* Fixed the core stopping when its firmware selects a menu item that is
  already selected (card `fix-menu-set-idempotent`). Thanks to Rhialto for the
  report, the analysis and the test of a first fix.
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/70)

* The Shell no longer switches a menu line back that the core has just changed
  by itself. This could happen while the Shell mounted a remembered file or
  the next disk, or while it carried out a keyboard shortcut (card
  `fix-menu-change-in-session`).

* Fixed submenus that showed wrong texts or stopped the core, behind a menu
  text that ends with a percent sign (card `fix-osm-percent-fix`).

* Fixed `SCR$PRINTSTR`, with which a core prints texts on the screen of the
  menu. If a text ended with a backslash, what follows in the memory appeared
  as well. If it had one inside, the next text overwrote its last two
  characters (card `fix-printstr-backslash`).

* `OSM_SEL_POST` gets the key of the user, Return or Space, in `R10` for every
  menu line. For a line that mounts a drive or loads a ROM it got another
  number (card `fix-select-post-key`).

* Fixed `RESET_COUNTER` and the `*_AT_RESET` switches in `config.vhd`, which
  had no effect since V2.0.0. The new switch `RESET_KEEP` decides whether the
  core waits for the welcome screen and `PREP_START`; its default `true` is
  the behavior of V2.0.1 (card `fix-gencfg-r7`).

* Fixed messages that ask twice for the Space key, as seen in a live stream by
  Phaze101. The Shell adds this line itself, now also for `CUSTOM_MSG` (card
  `fix-rom-string-sharing`), and `CORE/m2m-rom/m2m-rom.asm` documents the
  `PREP_LOAD_IMAGE` error-message contract (card
  `fix-prep-load-image-message`).

* QNICE has 64 register banks instead of 32. With 32, calls that nest too deep
  overwrite registers without an error (card `fix-register-banks-64`).

* Fixed the Shell starting again after a visit to a folder whose name has 255
  characters: its stacks were too small (card `fix-shell-stack-sizes`).

* The serial console no longer warns about two different picture sizes when
  the core sends no picture at all (card `fix-core-info-warning`).

* `sysdef.asm` had the name `M2M$SDRAM` for the I2C bus of the board. The name
  is `M2M$I2C` now, and the real-time clock has one as well, `M2M$RTC` (card
  `fix-sysdef-device-names`).

### Drives and files

* Fixed the file browser stopping the core with "Error code: 2704" on folders
  whose directory exactly fills its clusters on the SD card, or crashing on a
  broken long file name, and an error when seeking to exactly the end of some
  files (card `fix-qnice-fat32`). Thanks to Mikey351AU for the analysis and
  the first fix.
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/84)

* Fixed silent data corruption when writing to disk images: opening a file or
  a directory stole QNICE's single 512-byte sector buffer from a handle that
  was in the middle of writing (the same card).

* Fixed QNICE's FAT32 sector-address overflow check, which let a truncated
  address through to the disk device (the same card).
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/51)

* Fixed a hang of the Shell that froze QNICE as soon as the on-screen-menu was
  closed, in cores with two or more virtual drives and with settings
  persistence switched on (card `fix-menu-close-two-drives`). Many thanks to
  Rhialto for the thorough analysis and the fix.
  (Github issue https://github.com/sy2002/MiSTer2MEGA65/issues/58)

* Fixed lost changes and a damaged file when the core refuses a disk image:
  the Shell saved the mounted image into that file (card `fix-mount-reject`).

* Fixed lost disk data when the user loads a cartridge or ROM right after the
  machine has written to a disk, and the core resets the machine for it: the
  Shell now waits until the drives have saved everything (card
  `fix-load-wait`).

* Fixed lost disk data when the user mounts another disk image while the
  machine writes to the old one. The file of the old or of the new image could
  be damaged as well. The Shell now waits until the old image is saved, and
  what the drive hands in after that still goes into the old file (card
  `fix-unsaved-data-while-browsing`).

* Fixed a drive that saved its disk image over the files of another SD card,
  after the user had exchanged the card or had switched to the other slot
  (card `fix-sd-slot-guard`). The Shell now writes only to the card that a
  file came from. A drive that has lost its card is empty, and a window says
  when data is lost. After an SD card was in a computer, mount the disks
  again: the Shell does not notice every change that was made there.

* Fixed up to 512 wrong bytes in a disk image when somebody touches an SD card
  while the Shell copies the image, and settings that were all off when it
  happened at the start. Now the Shell copies the image again and reads the
  settings again. The card of the fix above describes this one, too.

* Fixed the core stopping when the user picks a file that the SD card cannot
  read and `PREP_LOAD_IMAGE` refuses it: if the SD card is still the same, all
  drives keep their disks (card `fix-picked-file-read-error`). A read error
  that the core does not see still stops it, and a disk that another drive is
  saving at this moment stays half new and half old.

* Fixed disk images that were saved only in part, without a message: up to 512
  bytes were lost when the Shell mounted the SD card again during the save,
  because another slot became active or a remembered file could not be opened.
  Now it saves the image again from the beginning, if it is still the same
  card (card `fix-save-after-remount`).

* Fixed a wrong byte in the buffer of a virtual drive, which the next write
  could save into the disk image (card `fix-drive-read-wren`). Thanks to
  Rhialto for proving the damage with his PET core and for offering a fix.
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/52)

* A short press of the reset button no longer destroys unsaved disk data: it
  does nothing until the data is saved, if the core sets
  `main_prevent_reset_o`; a press of 1.5 seconds always resets (card
  `fix-reset-hold-unsaved`). A block that the Shell has not taken from the
  drive yet counts as unsaved, too (card `fix-reset-waiting-block`).

* Two drives that save at the same time no longer slow each other down (card
  `fix-flush-one-drive`), and their menu lines get the right names back (card
  `fix-saving-text`).

* The virtual drives keep working while the menu closes. Before, they stood
  still for a third of a second each time, and a drive or a loader could give
  up (card `fix-menu-close-drive-service`).

* Fixed `VD_ANTI_THRASHING_DELAY` in `CORE/vhdl/config.vhd`, the time that a
  drive has to be quiet before the Shell saves its data. It had no effect: it
  was always two seconds (card `fix-vdrives-delay`).

* Fixed the fatal error "Illegal type" in cores that load a ROM into the
  HyperRAM at the start (card `fix-autoload-hyperram`). Thanks to Samuel
  (sho3string) for the report and the fix.
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/85)

* The file browser no longer hides files with the extension twice in their
  name, such as `X.CRT.CRT`, in cores that use `M2M$CHK_EXT` (card
  `fix-extension-check`).

* Fixed the file browser writing up to three words behind the memory for its
  list, in folders with more entries than fit into it. In a core that uses all
  of its RAM, the end of the stack is there (card `fix-browser-heap-end`).

* The image type that the core returns in `PREP_LOAD_IMAGE` now reaches the
  drive (card `fix-image-type`), and a change of the SD card in the file
  browser no longer writes to a random address (card `fix-sdchange-r0`).

* When a reset unmounts a drive, `vdrives` tells the drive that its disk is
  gone. Some went on reading the old image (card
  `fix-vdrives-reset-unmount-strobe`).

* A drive can request 64 blocks at once, which `vdrives` took for 0 (card
  `fix-vdrives-blkcnt-7bit`). Thanks to muse5150 for the report.
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/73)

### Video

* Fixed a hang of QNICE, or a black or striped HDMI picture, after a press of
  the reset button, which could block the HyperRAM in the middle of a write of
  the scaler (card `fix-ascal-reset-burst`). Thanks to Rhialto and 0xa000 for
  finding it on hardware, and to MJoergen for finding the two lines.
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/59)

* Fixed a black HDMI picture, or one with repeated lines, after a long press
  of the reset button (card `fix-hdmi-clock-reset`).

* Fixed the choice of the HDMI mode in `CORE/vhdl/mega65.vhd`: on the way from
  one mode to another it could select 720p with 50 Hz for some microseconds,
  and the picture came back later than necessary (card
  `fix-video-mode-decoder`).

* Fixed a tear line that never went away, in cores with flicker-free and an
  HDMI mode that needs a smaller part of a frame for the picture than the
  machine, for example 576p 5:4 with a PAL machine (card
  `fix-flicker-free-thresholds`).

* Fixed the three NTSC-family HDMI pixel-clock tables (25.175, 27.027 and
  74.176 MHz). The TMDS serializer clock would have run at 35x, 40x and 10x
  instead of 5x the pixel clock: no picture on any monitor. No HDMI mode of
  V2.0.1 uses these tables (card `fix-pixel-clock-tables`).

* Fixed builds that missed their timing by nanoseconds or needed four block
  RAMs more, because the two buffers of the HDMI scaler had no timing
  constraints (card `fix-ascal-lutram-cdc`).

### Audio

* Fixed "Audio improvements", which ran with 24,000 instead of 48,000 samples
  per second: less treble, and false tones (card `fix-audio-48khz`).
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/86)

### Memory

* Fixed QNICE freezing (card `fix-qnice2hyperram-watchdog`) or getting wrong
  data (card `fix-qnice2hyperram-exactly-once`) when the reset button is
  pressed while it uses the HyperRAM. Thanks to Rhialto for finding another
  flaw there. (GitHub issues https://github.com/sy2002/MiSTer2MEGA65/issues/82
  and https://github.com/sy2002/MiSTer2MEGA65/issues/71)

* Fixed old or misplaced data from the read-ahead cache `avm_cache.vhd` (card
  `fix-avm-cache-rewrite`). Thanks to Rhialto for his findings.

* `avm_increase.vhd` now waits for late read data and survives an abandoned
  write burst (card `fix-avm-increase-rewrite`). Thanks to 0xa000, who found
  both defects on a board with DDR3 memory and whose pull request showed how
  to complete the burst.
  (GitHub pull request https://github.com/sy2002/MiSTer2MEGA65/pull/74)

* Fixed a wrong byte in a disk image when the user presses the reset button
  while the Shell copies the image into the HyperRAM (card
  `fix-reset-during-image-copy`). `hyperram_mount_buffer.vhd` now repeats its
  last write after a reset. A core with the older `mount_buf_wrapper.vhd` of
  the C64 core needs this as well.

* Restored the HyperRAM controller placement pblock on R3, R4, R5 and R6, so
  that the IDDR-to-FIFO paths meet their 2 ns maximum delay (card
  `fix-hyperram-rx-timing`).

### Inputs

* Fixed paddle and mouse values that reached the core half old and half new: a
  1351 mouse could jump by up to 32 steps (card `fix-paddle-sync`).

* The key that closes the menu no longer runs its keyboard shortcut as well,
  in cores that open the menu with F9, F11 or F13 (card
  `fix-menu-key-shortcut`).

### Boards

* A reset by the firmware no longer triggers the hard reset of the core as
  well, only the soft one (card `fix-qnice-reset-soft-only`).

* Fixed the real-time clock: single bits that reached the core too late (card
  `fix-rtc-cdc`), months without their right length (card
  `fix-rtc-day-rollover`), wrong hours on R3 from a chip in 12-hour mode (card
  `fix-rtc-12-hour`), and a chip that lost its time in a reset after it was
  set (card `fix-rtc-reset-after-write`).

* The outputs of the unused CBM serial port have a defined level, so that they
  do not hold a disk drive at the port in reset (card `fix-core-output-ties`).

### Build, release and tests

* The build now stops when the QNICE assembler is missing, which
  `CORE/make_qasm.sh` builds (card `fix-qasm-bootstrap`), when the firmware
  does not fit into its ROM, and when code stands in the RAM or a variable in
  the ROM (card `fix-rom-ceiling-guard`).
  (GitHub issue https://github.com/sy2002/MiSTer2MEGA65/issues/81)

* Fixed `make_release.py` packing a bitstream that missed its timing or failed
  a sign-off gate, without a word: it stops when the build of a board failed
  (card `fix-release-build-result`).

* `make_config.sh`, which makes the settings file of the menu, works from
  every folder and ends with an error after wrong arguments (card
  `fix-make-config-status`).

* Fixed two index errors: the error codes 8 to 15 of a file parser showed the
  texts of 0 to 7 (card `fix-csr-error-code`), and simulations with QNICE
  stopped (card `fix-sim-stoppers`).

What an existing core has to know
---------------------------------

A core that has changed its copy of `M2M/` cannot replace the folder. It takes
over one card at a time: `UPGRADING.md` is the guide, and
`M2M/tools/upgrading.py` finds the version it started from.

A core that copies a whole file of `M2M/` has to act in these places, or its
build stops:

* `CORE/vhdl/globals.vhd` needs six new constants: `HDMI_VIEW` (card
  `feature-hdmi-view`), `HDMI_ZOOM_WINDOWS` (card `feature-crop-window`),
  `JOY_FILTER` (card `feature-joy-lines`), `VGA_STD_SYNC` (card
  `feature-vga-sync-reshaper`), `VGA_LINEDOUBLER` (card
  `feature-line-doubler`) and `VGA_ADJUST` (card `feature-screen-center`).

* `FONT_FILE` in the same file has to name the new font of the menu,
  `../font/Anikki-8x8-m2m.rom`. The old file is gone (card
  `feature-osm-scale`).

* `CORE/vhdl/config.vhd` needs `OPTM_FLAGS` (card `feature-settings-flags`),
  `RMB_FILES` and `RMB_PATH_SIZE` (card `feature-remember-files`), and
  `make_rom.sh` has to pass them on: the Shell does not assemble without them.
  A core that uses neither feature writes 0, 0 and 256.

* `MEGA65_Core` in `CORE/vhdl/mega65.vhd` needs new ports for the keyboard,
  mice and paddles: `main_kb_capslock_n_i` (card `feature-capslock-to-core`),
  `osm_key_a_o`, `osm_key_b_o` and `osm_combo_o` (card `feature-osm-hotkey`),
  `main_mouse_amiga_o` and `main_mouse_rclick_o` (card `feature-amiga-mouse`),
  and `qnice_paddle_atari_o` (card `feature-atari-paddles`).

* `MEGA65_Core` also needs `main_prevent_reset_o` (card
  `fix-reset-hold-unsaved`), `qnice_hdmi_view_size_o` (card
  `feature-hdmi-view`), `qnice_zoom_window_o` (card `feature-crop-window`),
  `qnice_vga_adjust_o` (card `feature-screen-center`), `video_fl_o` (card
  `feature-interlace`) and the 13 pins of the floppy drive, `f_rdata_i` to
  `f_wgate_o` (card `feature-floppy-pins`).

* The ports `main_osm_control_i` and `qnice_osm_control_i` of `MEGA65_Core`
  have 512 bits instead of 256 (card `feature-menu-512-items`).

* `CORE/m2m-rom/m2m-rom.asm` needs three routines that the Shell calls:
  `HANDLE_CORE_IO` (card `feature-core-io-hook`), `UNLOAD_CRTROM` (card
  `feature-unload-crtrom`) and `SC_KEY` (card `feature-keyboard-shortcuts`).
  With `RMB_FILES` above 0 it also needs `RMB_SLOT` and `RMB_SLOT_TEXT` (card
  `feature-remember-files`).

* `CORE/m2m-rom/make_rom.sh` has to write `m2m-strings.rom` (card
  `feature-string-rom`) and `video_filters.rom` (card
  `feature-filter-rom-device`), which `qnice_wrapper.vhd` loads, and
  `shell_switches.asm` (card `feature-remember-files`), which `shell.asm`
  includes.

* The `make_rom.sh` of the template wants plain numbers for `C_VDNUM`,
  `C_CRTROMS_MAN_NUM` and `C_CRTROMS_AUTO_NUM` in `globals.vhd`. In
  `m2m-rom.asm`, code and texts belong in front of `END_OF_ROM`, and variables
  behind `.ORG 0x8000` (card `fix-rom-ceiling-guard`).

* The Vivado projects need `vga_sync_reshaper.vhd` (card
  `feature-vga-sync-reshaper`) and `amiga_mouse.vhd` (card
  `feature-amiga-mouse`), those of R4, R5 and R6 also `sdram.vhd` and
  `axi_fifo_small.vhd` (card `feature-sdram-framebuffer`).

* All projects also need `hdmi_genlock.vhd` and `hdmi_genlock_ref.vhd` (card
  `feature-hdmi-genlock`), and `analog_overscan.vhd` and
  `analog_positioner.vhd` (card `feature-screen-center`).

* `CORE/signoff_gates.tcl`, which the build scripts need, has the numbers of
  the demo core with its two clocks. A core with one clock writes `""` into
  `signoff_main_clk_period` and deletes the gate of `hr_core_speed`, and a
  core with several clocks writes its own names and numbers. Otherwise every
  build ends with `SIGNOFF-FAILED` (card `tool-signoff-gates`).

* A core that has a `signoff_gates.tcl` of its own, as the C64 core has, adds
  `signoff_pulse_width` and `signoff_bus_skew_miss` to it when it takes the
  new build scripts. Without them the build of each board stops at its end
  with `invalid command name` (card `tool-signoff-gates`).

* A core with board tops of its own connects eight new inputs of
  `framework.vhd`: `main_prevent_reset_i` (card `fix-reset-hold-unsaved`),
  `osm_key_a_i`, `osm_key_b_i` and `osm_combo_i` (card `feature-osm-hotkey`),
  `main_mouse_amiga_i` and `main_mouse_rclick_i` (card `feature-amiga-mouse`),
  `qnice_paddle_atari_i` (card `feature-atari-paddles`) and
  `qnice_vga_adjust_i` (card `feature-screen-center`).

* A core with a `framework.vhd` of its own connects new inputs or generics of
  `debouncer.vhd` (card `feature-joy-lines`), `m2m_keyb.vhd` (card
  `feature-osm-hotkey`), `reset_manager.vhd` (card `fix-reset-hold-unsaved`)
  and `qnice_wrapper.vhd` (cards `feature-atari-paddles`,
  `fix-qnice2hyperram-exactly-once`).

* The same core connects those of `av_pipeline.vhd` (cards
  `feature-crop-window`, `feature-line-doubler`, `feature-screen-center`), and
  the port `sel` of `video_out_clock.vhd` has 4 bits instead of 3 (card
  `feature-hdmi-genlock`).

* A core with HDMI modes of its own: `G_VIDEO_MODE_VECTOR` and the type
  `video_modes_vector` are gone (card `feature-hdmi-mode-table`), and
  `video_modes_t` has two new fields, `CTS_FRAC_N` and `CTS_FRAC_D` (card
  `feature-ntsc-hdmi-modes`). Its field `CLK_SEL` has 4 bits (card
  `feature-hdmi-genlock`).

* `avm_decrease.vhd` (card `feature-avm-decrease-rewrite`) and
  `avm_increase.vhd` (card `fix-avm-increase-rewrite`) have the new generic
  `G_BURST_SIZE`, and `s_avm_waitrequest_o` and `m_avm_waitrequest_i` moved to
  the top of their groups, which breaks a port map by position.

* Gone from the Shell are `SLL$S_INSERT` (card `feature-browser-sort`),
  `OPTM_MAINSEL` (card `feature-menu-nested`), `WRN_ERROR_CODE`, which is
  `ERR_CODE` now (card `fix-rom-string-sharing`), and the filter tables
  `LANCZOS2_12` and `SCAN_BR_110_80` (card `feature-filter-rom-device`).

* Gone from `sysdef.asm` are `M2M$TYPEMATIC_DLY` and `M2M$TYPEMATIC_SPD`, the
  speed of the cursor keys (card `feature-key-repeat-realtime`), and
  `M2M$SDRAM` (card `fix-sysdef-device-names`).

* Gone are also `video_sync.vhd`, `frame_buffer.vhd` and the
  `vga_controller.vhd` in `M2M/vhdl/av_pipeline/`, unused by M2M, and
  `C_PAL_720_576_50` in `video_modes_pkg.vhd`, which only the demo core used
  (no card).

* `ram_init.vhd` is gone as well. The Vivado projects of V2.0.1 list it, so
  take it out there (card `feature-osm-scale`).

These changes give no message:

* The pins of the internal floppy drive are ports of `MEGA65_Core` and no
  longer tied in the board tops. A core that takes the new tops sets each of
  the eight outputs to `'1'` or drives it. Outputs without a driver can end up
  at `'0'`: then the drive is selected with its write gate open and can erase
  the disk in it (card `feature-floppy-pins`).

* A reset by the firmware only reaches `main_reset_core_i`. A part of the core
  that listens to `main_reset_m2m_i` alone starts before the Shell has loaded
  ROMs and settings (card `fix-qnice-reset-soft-only`).

* A core that had repaired `gencfg.asm` itself starts later again, after the
  welcome screen and `PREP_START`, unless its `config.vhd` has `RESET_KEEP`
  with the value `false` (card `fix-gencfg-r7`).

* `vdrives.vhd` sends an unmount to each drive that a reset has unmounted.
  `img_mounted_toggle_o` flips for it, and only power-on sets this output to 0
  (card `fix-vdrives-reset-unmount-strobe`).

* `VD_ANTI_THRASHING_DELAY` in `config.vhd` has an effect now. Look at your
  value: if it is short, a program that writes several files in a row makes
  the Shell start to save the image again and again (card
  `fix-vdrives-delay`).

* `cache_dirty_o` of `vdrives.vhd` is `'1'` as soon as a drive hands in a
  block. A core that drops its own resets meanwhile can lose the one after a
  cartridge load: it has to remember this reset and do it when all bits are
  `'0'`. A drive that does not take back `sd_wr_i` in a reset can block the
  short press of the reset button from then on (card
  `fix-reset-waiting-block`).

* The Shell calls `PREP_LOAD_IMAGE` at least twice for a disk image, the first
  time while the old image is still mounted (card `fix-mount-reject`), and
  twice for a cartridge or ROM that it loads again at the start (card
  `feature-remember-files`). When somebody touches an SD card at this moment,
  the Shell calls it once more (card `fix-sd-slot-guard`).

* After a refused ROM the old one stays loaded, but the file handle is the one
  of the refused file: a core that writes changes back damages that file (card
  `feature-unload-crtrom`).

* `UNLOAD_CRTROM` in the `m2m-rom.asm` of the template belongs to the demo
  core and unloads at once. A core with cartridges does not copy it, or Space
  takes the cartridge away while the machine runs (card
  `feature-unload-crtrom`).

* Before it loads a cartridge or ROM, the Shell waits until the drives have
  saved their data. A core that resets the machine in `OSM_SEL_POST` can still
  lose data, because this callback also runs when the user leaves without
  loading (card `fix-load-wait`).

* Before it mounts another disk image, the Shell waits for this drive as well
  (card `fix-unsaved-data-while-browsing`). So every core with a drive that
  writes can show the window that asks the user to wait. It needs a screen of
  45 x 33 characters, and on a smaller one the core stops (card
  `feature-warning-windows`).

* A drive loses its disk image when its SD card is gone, and also when the
  user switches to the other slot with F1 or F3 in the file browser. After
  that, the settings are not saved until the next start, also when the user
  goes back to the first SD card (card `fix-sd-slot-guard`).

* A core that writes files of its own in `HANDLE_CORE_IO`, as the Amiga core
  does, remembers `VD_SDGEN`, the number of the SD card, when it opens a file.
  It compares the number in each call and stops writing after a difference,
  and it calls `SDG$CHECK` in each call in which it writes (card
  `fix-sd-slot-guard`).

* Without `SDG$CHECK`, a sector that comes more than a quarter of a second
  after the last access to the SD card is not written. After the error
  `SDG_ERR_LATE` the core has to write it again and must not stop (card
  `fix-sd-slot-guard`).

* A core that opens a file of its own through `CONFIG_DEVH`, the device handle
  of the settings file, has to use `HANDLE_DEV` in its place, also if it only
  reads the file. A read through `CONFIG_DEVH` while a drive saves destroys a
  sector of the disk image. After a change of the SD card it ends with an
  error, mostly until the next start. The Amiga core opens its screen file
  this way (card `fix-sd-slot-guard`).

* A file that a core keeps open through `HANDLE_DEV` can read from another SD
  card without an error. So the core reads it to its end in one call, or it
  first compares `VD_SDGEN` and calls `SDG$CHECK` (card `fix-sd-slot-guard`).

* No core may call `f32_mnt_sd` for `CONFIG_DEVH`, as the Amiga core does for
  "Reload Screen Config". This takes the guard out of the handle, and the next
  save of the settings can destroy a file on the new SD card (card
  `fix-sd-slot-guard`).

* Firmware of the core that mounts `HANDLE_DEV` with `f32_mnt_sd` switches the
  guard off: it calls `FB_RE_INIT` and `SDG$MOUNT`, and only in `PREP_START`,
  `OSM_SEL_PRE`, `OSM_SEL_POST` or `SC_KEY`. A loop that waits until the
  drives have saved has to call `SDG$TELL`, or it waits forever when the card
  is gone. Only the guard writes to `SD_CHANGED` (card `fix-sd-slot-guard`).

* `shell.asm` counts on the FAT32 library in the new commit of the submodule
  `M2M/QNICE`. With the old commit the firmware assembles without a message
  (cards `fix-qnice-fat32`, `fix-save-after-remount`).

* `qnice2hyperram.vhd` repeats a read that got no answer. While its input
  `m_avm_rst_i` is not connected, a late answer can be taken for the data of
  the next read (card `fix-qnice2hyperram-exactly-once`).

* On R4, R5 and R6 `framework.vhd` keeps the HDMI frame buffer in the SDRAM. A
  board top has to connect its 11 ports `sdram_*` and drop the old tie-offs.
  An open port does not stop the build (card `feature-sdram-framebuffer`).

* The labels of the messages of the Shell are no pointers any more: code that
  copies or compares such a message gets garbage (card `feature-string-rom`).
  `OPTM_HEAP_LAST` points to the text of drive 0 (card `fix-saving-text`).

* The Shell adds "Press SPACE to continue." to the messages of `CUSTOM_MSG`,
  so a message must not have such a line itself (card
  `fix-rom-string-sharing`).

* `av_pipeline.vhd` doubles the sample rate of `audio_out.v`. A core that has
  shortened the divider there itself gets 96,000 samples per second (card
  `fix-audio-48khz`).

* `VGA_LINEDOUBLER` is `true` in the template. The value `false` is the
  scandoubler of V2.0.1, and a core whose `video_ce_o` is not regular needs it
  (card `feature-line-doubler`).

* `hdmi_flicker_free.vhd` looks for the smallest distance between the core and
  HDMI in the whole frame, and no longer at its first line only. A core that
  raised the thresholds in `av_pipeline.vhd` because of a tear line takes the
  old ones again (card `fix-flicker-free-thresholds`).

* The bits of `qnice_osm_cfg_scaling_o` select other sizes: 100, 94 and 88%
  and so on instead of 100, 89 and 80%. A menu that offers them needs new
  texts (card `feature-osm-scale`).

* The menu gets smaller by itself when the picture has fewer lines or columns
  than `VGA_DY` and `VGA_DX`. On VGA it counts the columns with
  `video_ce_ovl_o`. `video_overlay.vhd` and `digital_pipeline.vhd` belong
  together for this, or the menu stands too far to the left in HDMI 640x480
  (card `fix-osm-rows-fit`).

* The first line of a help page with two equals signs in a row gets the color
  of a headline (card `feature-help-page-titles`).

* Each flag and each remembered file makes the settings file longer. With a
  file of the old size the Shell uses the default settings and saves nothing:
  make a new one with `M2M/tools/make_config.sh` (cards
  `feature-settings-flags`, `feature-remember-files`).

* "Flip joystick ports" also moves the outputs of the ports, and the core does
  not see its own pull at the inputs (card `feature-joy-lines`).

* The new firmware needs the new `M2M/vhdl/`. With the old one, the upper half
  of the menu bits overwrites the lower half (card `feature-menu-512-items`),
  the HDMI filters get no tables (card `feature-filter-rom-device`), and a
  shortcut can overwrite registers (card `fix-register-banks-64`).

* `dirbrowse.asm` and `selectfile.asm` belong together, or the browser mixes
  up files and folders (card `feature-next-disk`), and so do `ascal.vhd` and
  `common.xdc`, or the timing constraints of the scaler have no effect (card
  `fix-ascal-lutram-cdc`).

* The Shell is larger, and the `make_rom.sh` of V2.0.1 does not notice a
  firmware of more than 28,672 words, which fails on the machine (card
  `fix-rom-ceiling-guard`). It does not notice either when the variables, the
  heap and the stacks need more RAM than there is. The script of the template
  stops in both cases.

* The stacks in `CORE/m2m-rom/m2m-rom.asm` have to grow: `B_STACK_SIZE` to
  1024 and `STACK_SIZE` to at least 2048. `HEAP_SIZE` shrinks by the words
  that `STACK_SIZE` gets. Nothing on the machine reports a stack that is too
  small (card `fix-shell-stack-sizes`).

* `avm_cache.vhd` needs an even `G_CACHE_SIZE` (card `fix-avm-cache-rewrite`),
  but Vivado reports an odd one only with the option `-assert`. The projects
  and `CORE/build_bitstream.tcl` of the template switch it on (card
  `tool-synth-assertions`).

* With `.github/workflows/gate.yml` in the core, each push starts the quick
  tests on GitHub, from the first push on. In a private repository they count
  against the free minutes of the account. In a fork nothing starts until its
  owner has switched Actions on (card `tool-ci-gate`).

Version 2.0.1 - February 22, 2025
=================================

Bug fixes
---------

* Fixed the "jail bar" aka "bar code" HDMI issue that is technically a
  HyperRAM issue. All cores based on V2.0.0 were affected; mostly on R6
  devices but there is at least one known R3 occurance.

  If you want to learn more about the phenomenon and the fix, then look at
  this issue for the R6: https://github.com/MJoergen/C64MEGA65/issues/145
  And at this for the R3: https://github.com/MJoergen/C64MEGA65/issues/166

* R6 only: Joysticks in port #2 did not work. Due to a bug in the R5/R6
  boards, the cartridge port needs to be enabled for joystick port 2 to work.
  Special thanks to rjaremczak for this fix.

* R3 only: Corrected constraint for p1hi_io[0] (cartridge port)


Version 2.0.0 - June 28, 2024
=============================

Improvements
------------

* Added support for multiple MEGA65 models including the 2024 batches aka R6;
  currently we support R3/R3A, R4, R5, R6

* Added support for additional bi-directional Expansion Port signals

* Increased robustness of HyperRAM

* Support for the MEGA65's I2C architecture

* Support for the MEGA65's real-time-clock

* Two more 60Hz screen resolutions: 4:3 480p and 4:3 800x600 and one 59.94Hz
  screen resolution: 3:2 480p. Implemented by a more elegant aka dynamic video
  clock reprogramming.

* Better HDMI compatibilty due to switching to the Tyto2 framework and due
  to fixing an audio bug

* More robust reset handling: Cores start in reset state and the firmware
  is un-resetting the core when time is ripe

* The power led indicates a long reset by switching to blue

* Run/Stop now has a global "go back" semantic: It either closes an open
  window (including help screens or file selectors) or it goes back one menu
  level when the user is in a sub-menu.

Bug fixes
---------

* The "Audio improvements" feature only worked with analog audio (3.5mm jack)
  but not with digital audio via HDMI

* Fixed a crash in the file browser

* Fixed missing ".." in folders created with certain macOS versions

* Fixed Run/Stop propagation bug when closing the OSM

* MEGA65's internal floppy drive kepts spinning when a floppy was inserted.

Version 1.0.0 - June 21, 2023
=============================

Commodore 64 for MEGA65 version 5 is based on this version 1.0.0 of the
MiSTer2MEGA65 framework.

Version 0.9.1 - January 28, 2023
================================

Works with more HDMI monitors, frame grabbers, HDMI switches, etc.

MiSTer2MEGA65 was not compliant to section 4.2.7 of the HDMI specification
version 1.4b: It did not assert the +5V power signal. Now it does assert the
+5 power signal via the FPGA pin `ct_hpd`.

Version 0.9.0 - January 9, 2023
===============================

After being in development since April 5, 2021 while being in a constant
"alpha state" with continuous changes and refactorings, Version 0.9.0 is the
**first stable version of the MiSTer2MEGA65 (M2M) framework**.

The first production quality core that is based on M2M is the
[Commodore 64 for MEGA65](https://github.com/MJoergen/C64MEGA65/tree/M2M-V0.9).
Additionally there is a work-in-progress
[Apple II core](https://github.com/lydon42/Apple-II_MEGA65/tree/progress)
based on M2M. The main reason why we are currently using "Version 0.9"
(0.9.x) for the M2M framework instead of "Version 1.0" is that there is not
enough documentation available, yet. If you have a look at the
[MiSTer2MEGA65 Wiki](https://github.com/sy2002/MiSTer2MEGA65/wiki)
then you will notice, that there are many gaps in the documentation.

This should not discourage you from using the MiSTer2MEGA65 framework right
now to port MiSTer cores and other cores to the MEGA65. You can use the
source code of the
[Commodore 64 for MEGA65](https://github.com/MJoergen/C64MEGA65/tree/M2M-V0.9)
as your "user's manual" and "reference handbook" for the M2M framework;
additionally to the existing
[Wiki pages](https://github.com/sy2002/MiSTer2MEGA65/wiki).
For being able to actually use the C64 core's source code as your
documentation of how to use the M2M framework, we added a tag called
`M2M-V0.9` to the GitHub repository of the
[Commodore 64 for MEGA65](https://github.com/MJoergen/C64MEGA65/tree/M2M-V0.9).
The tag is necessary, because Version 4 of the C64 core was based on an
earlier version of the M2M framwork and only from the tag `M2M-V0.9` on the
C64 core is aligned with Version 0.9 of M2M.
