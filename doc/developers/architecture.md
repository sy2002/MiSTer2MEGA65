# Architecture

Read this chapter first if you work in a core that was made from this template, or on the template itself, and have not read the code yet. It shows the parts of the design, what each of them does, what travels between them, and which files to open for which task. Every subject has a chapter of its own that goes deeper. This one gives the others their place.

## The idea in one picture

A MiSTer core is the description of an old machine for an *FPGA*, a chip that becomes the circuit that a file describes. MiSTer is a computer for such cores, and on its board an ARM processor with Linux sits next to the FPGA. The cores rely on it. Linux draws the menu, reads the SD card, hands disk images to the simulated drives, loads ROMs and remembers the settings.

The MEGA65 has the FPGA and no such computer next to it. So this template brings the services of Linux into the FPGA, next to your machine, in two forms. One part is hardware, written in VHDL and Verilog, the two common languages for it: the way of the picture to HDMI and VGA, the sound, the keyboard, the controllers of the memory chips. The other part is a program. It runs on *QNICE*, a small 16-bit CPU that the template puts into the FPGA as well, and it is called the *Shell*. The Shell draws the menu, reads the SD card, mounts disks and loads ROMs.

The MEGA65 exists in several board revisions: R3, R3A, R4, R5, R6 and R6A. Four files, the *board tops*, are the outermost VHDL files of the design and own the pins of the FPGA: one each for R3, R4, R5 and R6. R3A uses the one of R3, and R6A the one of R6. A board top contains two large blocks side by side, and this is the hierarchy below it, with the names of the entities:

```
M2M/vhdl/top_mega65-r3.vhd to -r6.vhd    the board top: the pins of one board
 |
 +-- framework                           M2M/vhdl/framework.vhd: the services
 |    |
 |    +-- clk_m2m, video_out_clock       the clocks of QNICE, memory, sound and HDMI
 |    +-- reset_manager                  short and long press of the reset button
 |    +-- m2m_keyb, debouncer            keyboard, joystick ports
 |    +-- qnice_wrapper                  QNICE with the Shell, SD cards, serial port,
 |    |    |                             paddles
 |    |    +-- config                    CORE/vhdl/config.vhd: menu and help pages
 |    +-- rtc_wrapper                    date and time from the clock chip of the board
 |    +-- av_pipeline                    picture and sound: HDMI with its scaler, VGA,
 |    |                                  the menu on top of the picture, audio filter
 |    +-- avm_arbit_general, hyperram    HyperRAM: who gets it, and its controller
 |    +-- sdram                          controller of the SDRAM (R4, R5, R6)
 |
 +-- MEGA65_Core                         CORE/vhdl/mega65.vhd: the core
      |
      +-- clk                            the clock of the machine, in two speeds
      +-- demo_rom                       CORE/vhdl/demo_rom.vhd: a ROM from the SD card
      +-- dualport_2clk_ram              M2M/vhdl/2port2clk_ram.vhd: a RAM for another one
      +-- vdrives                        M2M/vhdl/vdrives.vhd: virtual disk drives
      +-- audio_volume                   M2M/vhdl/audio_volume.vhd: volume, stereo mix
      +-- main                           CORE/vhdl/main.vhd: all that runs on this clock
           |
           +-- keyboard                  MEGA65 keys to the keyboard of the machine
           +-- democore                  the demo: here the MiSTer core goes in
```

Two words of the diagram come up in every chapter. The *scaler* turns the picture of the machine, which has a size and a speed of its own, into one of the standard formats of HDMI. *HyperRAM* and *SDRAM* are memory chips next to the FPGA, much larger than the memory inside it, and slower to answer.

`mega65.vhd` itself is mostly glue. It turns the lines of the menu into settings, connects the memories of the machine with QNICE, and passes the signals of `main.vhd` on. A board top also holds the few parts that only its board needs, such as the driver of the audio chip.

Two files of `CORE/` are used on the other side as well. The entity `config` sits inside `qnice_wrapper`, because the Shell reads the menu and the help pages from it. And the package `CORE/vhdl/globals.vhd` with the constants of the core (its clock speed, the size of its picture, its drives, its ROMs) is used by `framework.vhd`, `qnice_wrapper.vhd`, `av_pipeline.vhd` and `vdrives.vhd`. This is how a core sets up the services without touching them: it changes data in these two files.

## The two sides

The two folders of the source follow the two blocks:

- **`M2M/` knows the board and no machine.** It has the pins, the memory chips and the services, and it could serve a C64, an Amiga or a Game Boy without a difference.
- **`CORE/` knows the machine and no board.** It has the MiSTer core, its clock, its memories and its menu. It never names a pin, so one source runs on all boards.

When you do not know where a change belongs, ask whether a core for another machine would need the same change. If yes, it belongs in `M2M/`. If it would look different there, or make no sense, it belongs in `CORE/`.

Your core owns both folders. It copied the template once, nothing updates its `M2M/` from outside, and it changes files there whenever that makes the better core. The C64 core did so for its network cartridge: the network chip has its controller in `C64MEGA65: M2M/vhdl/controllers/ethernet/`, and the received and sent bytes go through ports of their own into the machine. (In all chapters a path with the name of a core in front of it is a file in the repository of that core. [Recipes](recipes.md#how-to-use-a-recipe) names the repositories and the commits to read.)

The split is still worth keeping, for a practical reason. Later changes of the template reach a core one at a time, and an agent carries them over by hand. For each change there is a *card* in the [repository of the template](https://github.com/sy2002/MiSTer2MEGA65), a file in `doc/upgrading/` that says what the change is good for, which files it touches and how to take it over. `UPGRADING.md` in the root of that repository lists them all. A card is quickly done if a file in your `M2M/` is still the one of the template, or if you know what your core changed in it. If nobody knows, the same card means comparing two files line by line and guessing the reason for each difference. So a core follows three rules:

1. What can be in `CORE/` goes into `CORE/`.
2. A changed place in `M2M/` gets a comment with `CORE-CHANGE` and a short name.
3. The same name gets a row in [`M2M/TEMPLATE.md`](../../M2M/TEMPLATE.md), in the commit that makes the change. This file also says which version of the template the core started from.

```vhdl
-- CORE-CHANGE network: the core can send and receive with the network chip
```

`grep -rn CORE-CHANGE M2M --exclude=TEMPLATE.md` finds all marked places.

### The demo core

The template is a complete core, although it contains no machine. In the place of the machine is a small game: a ball, a paddle and a few lives, with a sound that follows the ball. Its picture is like the one of a home computer for PAL televisions: 720 x 288 pixels, 15,625 lines per second and 49.92 pictures per second. Its files are in `M2M/vhdl/democore/`, and `CORE/vhdl/main.vhd` contains the instance. The demo has a welcome screen, a menu with all settings for picture and sound, three virtual drives that are connected to nothing and only show the file browser, and two small ROMs that the user can load from the SD card: another picture for the ball, and colors for the paddle.

It exists so that the template builds and runs on a MEGA65 before your machine is in it. When something does not work later, you can go back to a design that is known to work and see whether your change, your tools or your board is the reason. The examples of all chapters come from the demo first, because you can look at them in your own copy.

A new core replaces the demo piece by piece. [Starting a new core](../starting-a-core.md) leads through it.

## What travels between the two sides

`framework` and `MEGA65_Core` do not know each other. The board top connects them, signal by signal, and a small number of interfaces carries nearly everything. Only the plugs that the machine uses directly, such as the serial port, the expansion port and the internal floppy drive, go from the board top straight to the core.

```
      framework                                        MEGA65_Core
 +------------------+                             +---------------------+
 | QNICE, Shell     |--- menu bits -------------->| settings            |
 |                  |--- device bus ------------->| ROMs, RAMs, drives  |
 |                  |<-- data, wait --------------|                     |
 | keyboard scanner |--- key number, pressed ---->| keyboard.vhd        |
 | joystick ports   |<-- lines, both ways ------->| the machine         |
 | reset manager    |--- soft and hard reset ---->|                     |
 |                  |<-- unsaved data ------------|                     |
 | clock chip       |--- date and time ---------->|                     |
 | av_pipeline      |<-- picture -----------------|                     |
 |                  |<-- sound -------------------|                     |
 |                  |<-- HDMI and VGA modes ------| decoded menu bits   |
 | HyperRAM         |<-- requests ----------------| large memories      |
 |                  |--- data ------------------->|                     |
 | LEDs             |<-- power, drive ------------|                     |
 | keyboard, sticks |<-- clock of the machine ----| clk.vhd             |
 +------------------+                             +---------------------+
```

The last line is easy to miss. The core makes its own clock and hands it to the other side. The keyboard scanner and the joystick inputs run on the clock of your machine, so their signals arrive ready to use.

One setting shows how these parts work together. The user opens the menu and switches "Audio improvements" on, a filter for the sound:

1. `m2m_keyb` scans the keyboard and gives QNICE a second, small set of keys, which the Shell uses for the menu.
2. The Shell moves the cursor to the line and sees Return. Each line of the menu has one bit in a long vector, and the position of the line in `CORE/vhdl/config.vhd` is the number of the bit. The Shell changes the bit of this line. It does not know what the line means.
3. The vector arrives at `MEGA65_Core` as `qnice_osm_control_i`. The core knows what its lines mean, so `mega65.vhd` turns the bit into a setting:

```vhdl
   qnice_audio_filter_o       <= qnice_osm_control_i(C_MENU_IMPROVE_AUDIO);   -- 0 = raw audio, 1 = use filters from globals.vhd
```

4. The setting goes back to `framework`, and `av_pipeline` sends the filtered sound to HDMI and to the jack.

The way from `M2M/` into the core and back looks like a detour. It is the reason why the menu of a core can look as it likes. Neither the Shell nor the hardware of `M2M/` knows what a setting means, and the only place that connects a line with its effect is `mega65.vhd`. A setting for the machine itself, such as the model of its sound chip, takes the first half of this way and stays in the core.

## The entity `MEGA65_Core`

The port list of this entity in `CORE/vhdl/mega65.vhd` is the complete list of what a core gets and what it has to deliver. The ports are grouped by *clock domain*, which means all registers that run on the same clock, and the first word of a name tells the domain. The exceptions are `clk_i` and the three `osm_*` outputs, which stand in the table of the machine. In the tables "in" is what the core receives and "out" is what it delivers. The only generic, `G_BOARD`, is the name of the board, for example `"MEGA65_R6"`.

**The domain of QNICE** (`qnice_*`). The core gets the menu and the bus to its devices, and it answers with all settings of picture and sound:

| Ports | Direction | What they are for |
| --- | --- | --- |
| `qnice_clk_i`, `qnice_rst_i` | in | clock and reset for everything that QNICE reads or writes in the core |
| `qnice_osm_control_i` | in | the bits of the menu, one for each line, and behind them those of the settings that have no line, 512 in all |
| `qnice_gp_reg_i` | in | 256 bits that the firmware of your core can set as it likes. The Shell does not use them |
| `qnice_dev_id_i`, `qnice_dev_addr_i`, `qnice_dev_data_i`, `qnice_dev_ce_i`, `qnice_dev_we_i` | in | the device bus: QNICE selects a memory of the core and an address in it, see [below](#devices-and-windows) |
| `qnice_dev_data_o`, `qnice_dev_wait_o` | out | the answer of the device, and "wait, I am not ready" |
| `qnice_video_mode_o`, `qnice_dvi_o` | out | the HDMI mode, and HDMI with sound or DVI without |
| `qnice_zoom_crop_o`, `qnice_zoom_window_o`, `qnice_hdmi_view_size_o` | out | which part of the picture HDMI shows, and how large |
| `qnice_ascal_mode_o`, `qnice_ascal_polyphase_o`, `qnice_ascal_triplebuf_o` | out | how the HDMI scaler filters and buffers the picture |
| `qnice_scandoubler_o`, `qnice_retro15kHz_o`, `qnice_csync_o`, `qnice_vga_adjust_o` | out | the VGA mode, and the position and the edges of the VGA picture |
| `qnice_osm_cfg_scaling_o` | out | the size of the menu on the screen |
| `qnice_audio_filter_o`, `qnice_audio_mute_o` | out | "Audio improvements", and silence |
| `qnice_flip_joyports_o`, `qnice_paddle_atari_o` | out | exchange the joystick ports; the kind of paddles in each socket of the MEGA65, whether the ports are exchanged or not |

**The domain of the HyperRAM** (`hr_*`). The HyperRAM is a memory chip of 8 MB next to the FPGA, and the core talks to its controller over a bus:

| Ports | Direction | What they are for |
| --- | --- | --- |
| `hr_clk_i`, `hr_rst_i` | in | clock and reset of the memory side |
| `hr_core_write_o`, `hr_core_read_o`, `hr_core_address_o`, `hr_core_writedata_o`, `hr_core_byteenable_o`, `hr_core_burstcount_o` | out | the requests of the core |
| `hr_core_readdata_i`, `hr_core_readdatavalid_i`, `hr_core_waitrequest_i` | in | the answers |
| `hr_high_i`, `hr_low_i` | in | the core runs too fast or too slow for the HDMI mode. Only a core with two clocks uses them, to avoid a tear in the picture |

**The domain of the picture** (`video_*`). Everything here comes from the core, the clock included. Most cores use the clock of the machine:

| Ports | Direction | What they are for |
| --- | --- | --- |
| `video_clk_o`, `video_rst_o` | out | clock and reset of the picture |
| `video_ce_o`, `video_ce_ovl_o` | out | one pulse for each pixel, before and after the doubling of the lines for VGA |
| `video_red_o`, `video_green_o`, `video_blue_o` | out | the color, 8 bits each |
| `video_hs_o`, `video_vs_o`, `video_hblank_o`, `video_vblank_o` | out | sync and blanking. `'1'` is the pulse, and `'1'` is outside of the visible picture |
| `video_fl_o` | out | which half of an interlaced picture is on its way |

**The domain of the machine** (`main_*`). This is where your machine lives:

| Ports | Direction | What they are for |
| --- | --- | --- |
| `clk_i` | in | the 100 MHz of the board, from which `clk.vhd` makes the clock of the machine |
| `main_clk_o`, `main_rst_o` | out | this clock, and a reset that lasts until it is stable |
| `main_reset_core_i`, `main_reset_m2m_i` | in | the soft reset restarts the machine, for example after a short press of the reset button. The hard reset comes after power-on and after a press of 1.5 seconds, which resets QNICE and the other services as well |
| `main_prevent_reset_o` | out | a disk has unsaved data: ignore a short press of the reset button |
| `main_pause_core_i` | in | stop the machine while the menu is open, if `config.vhd` asks for it |
| `main_osm_control_i`, `main_qnice_gp_reg_i` | in | the menu bits and the free bits once more, in this domain |
| `main_audio_left_o`, `main_audio_right_o` | out | the sound, signed samples of 16 bits |
| `main_kb_key_num_i`, `main_kb_key_pressed_n_i`, `main_kb_capslock_n_i` | in | the number of a key from 0 to 79, always running through all of them, and whether this key is pressed; Caps Lock |
| `osm_key_a_o`, `osm_key_b_o`, `osm_combo_o` | out | the key, or the pair of keys, that opens the menu |
| `main_power_led_o`, `main_power_led_col_o`, `main_drive_led_o`, `main_drive_led_col_o` | out | the two LEDs, on or off and their color |
| `main_joy_1_up_n_i` to `main_joy_2_fire_n_i` | in | five lines for each joystick port. `'0'` means that the switch is closed |
| `main_joy_1_up_n_o` to `main_joy_2_fire_n_o` | out | pull the same lines low, for machines that talk to the port |
| `main_pot1_x_i`, `main_pot1_y_i`, `main_pot2_x_i`, `main_pot2_y_i` | in | paddles, or the position of a mouse |
| `main_mouse_amiga_o`, `main_mouse_rclick_o` | out | there is an Amiga mouse in this socket of the MEGA65, whether the ports are exchanged or not; right click with the MEGA key |
| `main_rtc_i` | in | date and time from the clock chip, with the seconds in bits 7 to 0. The format is described at the top of `M2M/vhdl/i2c/rtc_controller.vhd`, under "RTC output format to CORE". The format at the top of `rtc_master.vhd` is another one |

**Plugs of the MEGA65.** These signals go directly from the pins to the core and back. The inputs belong to no clock, because a device outside changes them. A register that reads one needs a crossing block first (see [Clock domains](#clock-domains)):

| Ports | Direction | What they are for |
| --- | --- | --- |
| `iec_*` | both | the serial port for disk drives and printers of Commodore |
| `cart_*` | both | the expansion port for cartridges of the C64 |
| `f_*` | both | the floppy drive inside the MEGA65 |

The list is the same for all cores and all boards. Most machines need only a part of it, and a core has to say so for the rest: **every output gets a value, also the unused ones.** The demo core shows the resting level for each. An output that nothing drives can become `'0'` in the finished FPGA, and `'0'` often means something. On the line `iec_reset_n_o` it would hold every disk drive at the serial port in reset. On the outputs `f_*_o` it would select the floppy drive inside the MEGA65, start its motor and switch on writing, and the drive could erase the disk in it.

## Clock domains

The design runs on several clocks, because no single frequency suits a home computer, an HDMI display and a memory chip. These are the domains that you meet when you read the code:

| Domain | Prefix | Frequency | Made in | What runs on it |
| --- | --- | --- | --- | --- |
| board | `sys_` | 100 MHz, from the oscillator of the board | no generator, it is the pin `clk_i` | the reset manager, the inputs of all clock generators |
| machine | `main_` | 54 MHz in the demo core (and 54.128 MHz for a part of the time, to keep step with HDMI), your choice | `CORE/vhdl/clk.vhd` | your core, the keyboard scanner, the joystick inputs |
| picture of the machine | `video_` | the clock of the machine in most cores | the core | the analog picture for VGA, the input of the scaler |
| QNICE | `qnice_` | 50 MHz | `M2M/vhdl/clk_m2m.vhd` | QNICE and all its devices |
| HyperRAM | `hr_` | 100 MHz | `M2M/vhdl/clk_m2m.vhd` | the controllers of HyperRAM and SDRAM, the memory side of the scaler |
| sound | `audio_` | 12.288 MHz, 256 times 48 kHz | `M2M/vhdl/clk_m2m.vhd` | the audio filter, the two sound outputs |
| HDMI | `hdmi_` | the pixel clock of the HDMI mode, 25.2 to 74.25 MHz, or up to 74.444 MHz in a mode of your own | `M2M/vhdl/controllers/HDMI/video_out_clock.vhd` | the output of the scaler, the menu on HDMI, the HDMI encoder |

Real cores run at 28.375 MHz (Amiga 500), 31.528 MHz (C64, PAL) and 33.557 MHz (Game Boy Color). A machine that needs slower rhythms inside, such as 1 MHz for a CPU, does not get more clocks. It gets *clock enables*, signals that are `'1'` for one tick of the one clock and tell a register when it is its turn.

**A signal that leaves its domain needs a crossing block.** Two clocks have no fixed relation, so a register on the second clock sometimes looks at the signal in the very moment in which it changes. Then it reads nonsense, or a number of which half the bits are old. This does not happen in a simulation, and on the MEGA65 it happens once in a while, which makes it the hardest kind of bug to find. The template has blocks for each case: `cdc_stable`, `cdc_slow` and `cdc_pulse` in `M2M/vhdl/`, `avm_fifo` in `M2M/vhdl/memory/` for memory requests, RAMs with two ports on two clocks, and the `xpm_cdc_*` blocks that come with Vivado, the program of the maker of the FPGA that turns the VHDL into its configuration.

The prefix is there to make a missing block visible. An assignment from a `qnice_` signal to a `main_` signal, without a block between them, is a bug that you can see. The ports of `MEGA65_Core` are already in the domain that their names say, so a core that stays in its own domain needs few crossings of its own. This is also why the menu bits arrive twice, as `qnice_osm_control_i` and as `main_osm_control_i`: take the one that matches the clock of your register.

[Clocks and resets](clocks-and-resets.md) explains the clock of your core, each block, what you have to tell Vivado about a crossing, and the way of a reset through the domains.

## QNICE and the Shell

QNICE is a complete small computer: a 16-bit CPU at 50 MHz, a ROM with the firmware, RAM, a serial port, an SD card controller and a set of registers through which it controls the rest of the design. `M2M/vhdl/QNICE/qnice.vhd` puts it together, and `M2M/vhdl/qnice_wrapper.vhd` connects it with the other parts of `M2M/`. Your machine does not notice it. It sees a reset line, a setting that changes, or a ROM that has been filled.

The most important of its registers is `M2M$CSR` at `0xFFE0`. Its bits reset and pause the core, show the menu, and connect the keyboard and the joysticks with the core or take them away while the menu is open. After power-on the reset bit is set, so your machine stays in reset while the Shell reads the settings and loads the ROMs. When the Shell clears the bit is a setting of the core, `RESET_KEEP` in `CORE/vhdl/config.vhd`. With true, the default, the machine starts when the user has left the welcome screen and the routine `PREP_START` of the core has run. With false it starts as soon as the settings and the ROMs are loaded, and then it runs behind the welcome screen. [Clocks and resets](clocks-and-resets.md) lists every step from power-on to the first picture.

The Shell is written in QNICE assembler. Its source is in `M2M/rom/` and is the same for every machine. The part of your core is `CORE/m2m-rom/m2m-rom.asm` and three files next to it that it includes: `warning_windows.asm`, `remembered_files.asm` and `shortcut_keys.asm`. They contain the *callbacks*, short routines that the Shell calls at fixed places so that the core can have its say, for example to refuse a file that is no disk image. `m2m-rom.asm` includes the Shell as well, and `CORE/m2m-rom/make_rom.sh` assembles everything into one ROM file. The script writes two more, for block RAMs of their own: the messages ([The string ROM](firmware.md#the-string-rom)) and the tables of the HDMI filters ([Video](video.md#the-filters)). Vivado builds all three files into the FPGA. So a changed firmware reaches the MEGA65 with a new build. While you work on it there are two faster ways: the emulator of QNICE on your computer, and a firmware that runs in the RAM of QNICE.

A core shapes the Shell in two ways: with data (the menu in `config.vhd`, the lists of drives and ROMs in `globals.vhd`) and, where data is not enough, with callbacks. [The firmware](firmware.md) explains the CPU, the way from power-on to the main loop, the callbacks and the limits.

### Two folders with the VHDL of QNICE

QNICE is a project of its own and is included as the git submodule `M2M/QNICE`. The CPU, the serial port and the SD card controller come from there, and so do the assembler and the emulator. The template does not use all of its VHDL. Two files are replaced by files in `M2M/vhdl/QNICE/`, because QNICE inside of a core needs other sizes and another start than the stand-alone computer:

| File in the submodule | Replaced by | What it contains |
| --- | --- | --- |
| `M2M/QNICE/vhdl/env1_globals.vhd` | `M2M/vhdl/QNICE/qnice_globals.vhd` | the package `env1_globals`: size of the RAM, number of register banks, speed of the serial port |
| `M2M/QNICE/vhdl/mmio_mux.vhd` | `M2M/vhdl/QNICE/qnice_mmio.vhd` | the entity `mmio_mux`: which address belongs to which part of QNICE |

Both files of a pair define the same name, and only the one of the template is in the Vivado projects. If you edit the other one, nothing happens, and no tool tells you.

The firmware has the same trap. It contains the *Monitor*, the small operating system of QNICE, and three files of the Monitor have a changed version in `M2M/rom/monitor/`, for example so that QNICE starts the Shell after power-on and not the command line of the Monitor. `qmon_m2m.asm` takes the place of `qmon.asm`, `io_library_m2m.asm` that of `io_library.asm`, and `qmon_vars.asm` that of `variables.asm`. The libraries that have no version there come from `M2M/QNICE/monitor/`.

### QNICE works on the falling edge

QNICE puts an address on its bus when its clock rises and takes the answer when the clock rises the next time. A memory needs a clock edge of its own to find the answer, so everything that QNICE reads or writes works on the *falling* edge, in the middle between the two:

```
qnice_clk        --__--__--__--__
address          <a1><a2><a3><a4>
memory answers   __<d1><d2><d3><d
```

For a core this means one line for each memory that it shares with QNICE. The RAM blocks of the template have a generic for it, `FALLING_A` or `FALLING_B` in `M2M/vhdl/2port2clk_ram.vhd` and `G_FALLING_A` or `G_FALLING_B` in `M2M/vhdl/2port2clk_ram_byteenable.vhd`. The core has to set it to `true` for the port on the side of QNICE. Without it QNICE reads the word of the address before. It also means that such a memory has half a period, 10 ns, to answer. One that needs longer uses `qnice_dev_wait_o`, and QNICE waits. [Memory](memory.md) shows a complete example.

### Devices and windows

QNICE has 65,536 addresses, and its ROM and RAM take most of them. A core has much more to show: ROMs, RAMs, disk images of several hundred kilobytes. So QNICE looks at one *device* at a time, through a window of 4,096 words of 16 bits. Two registers select what is in the window:

| Address | Name in `M2M/rom/sysdef.asm` | Meaning |
| --- | --- | --- |
| `0xFFF4` | `M2M$RAMROM_DEV` | the number of the device |
| `0xFFF5` | `M2M$RAMROM_4KWIN` | the number of the window, which means the block of 4,096 words in this device |
| `0x7000` to `0x7FFF` | `M2M$RAMROM_DATA` (the first address) | the window itself |

The hardware forms one address of 28 bits from the window and the position in it (`qnice.vhd`):

```vhdl
   ramrom_addr_o     <= std_logic_vector(to_unsigned(reg_ramrom_4kwin * 4096 + to_integer(unsigned(cpu_addr(11 downto 0))), 28));
```

An example from the C64 core: its main memory is the device `0x0100`. To change the byte at the C64 address `0xC000`, the firmware selects device `0x0100` and window 12, and writes to `0x7000`. 12 x 4,096 is `0xC000`, and this is the address that the core sees. Each word of this device carries one byte, and its upper half is 0. So the address in the device is the address in the C64, although QNICE counts words.

The numbers are divided between the two sides. **Numbers below `0x0100` belong to `M2M/`, and numbers from `0x0100` on belong to the core.** The process `qnice_ramrom_devices` in `qnice_wrapper.vhd` makes this decision for every access. It answers the low numbers itself and passes all others to the core:

| Device | Name | What it is |
| --- | --- | --- |
| `0x0000` | `M2M$VRAM_DATA` | the characters of the menu screen |
| `0x0001` | `M2M$VRAM_ATTR` | the colors of the menu screen |
| `0x0002` | `M2M$CONFIG` | everything in `CORE/vhdl/config.vhd`; the window selects what |
| `0x0003` | `M2M$ASCAL_PPHASE` | the filter coefficients of the HDMI scaler, only for writing |
| `0x0004` | `M2M$HYPERRAM` | the HyperRAM, word by word |
| `0x0005` | `M2M$I2C` | the small chips of the board that speak I2C, a slow bus of two wires |
| `0x0006` | `M2M$RTC` | the clock chip |
| `0x0007` | `M2M$STRROM` | the string ROM with the messages of the firmware, only for reading |
| `0x0008` | `M2M$VFILTERS` | the tables of the HDMI filters, only for reading |
| `0x00FF` | `M2M$SYS_INFO` | facts about the design, only for reading: drives and ROMs from `globals.vhd`, size of the screen, video timing of the core, name of the board |
| from `0x0100` | `C_DEV_...` in `CORE/vhdl/globals.vhd` | the devices of your core |

The names with `M2M$` are those of the firmware in `sysdef.asm`. The names with `C_DEV_` are constants in VHDL, and `make_rom.sh` gives those of the core to the firmware as `DEV_<name>`. The devices of `M2M/` have both: `M2M$I2C` is `C_DEV_I2C` in `qnice_wrapper.vhd`. Only the device `0x0002` has two different names, `M2M$CONFIG` and `C_DEV_OSM_CONFIG`. The *suite* `qnice-devices`, a small test program that needs no Vivado ([Testing](testing.md#what-a-suite-is)), compares the two lists.

On the side of the core the process `core_specific_devices` in `mega65.vhd` does the same job. The demo core has three devices: the registers of its virtual drives with the number `0x0101`, the ROM with the picture of the ball with the number `0x0102`, and a plain RAM with the colors of the paddle with the number `0x0103`:

```vhdl
         when C_DEV_DEMO_VD =>
            qnice_demo_vd_ce     <= qnice_dev_ce_i;
            qnice_demo_vd_we     <= qnice_dev_we_i;
            qnice_dev_data_o     <= qnice_demo_vd_data_o;

         when C_DEV_DEMO_ROM =>
            qnice_demo_rom_ce    <= qnice_dev_ce_i;
            qnice_demo_rom_we    <= qnice_dev_we_i;
            qnice_dev_data_o     <= qnice_demo_rom_data_o;
            qnice_dev_wait_o     <= qnice_demo_rom_wait_o;

         when C_DEV_DEMO_PADDLE =>
            qnice_demo_paddle_we <= qnice_dev_ce_i and qnice_dev_we_i;
            qnice_dev_data_o     <= x"00" & qnice_demo_paddle_data;
```

A device that nobody has connected answers `0xEEEE`. So do the windows of the device `0x00FF` that have no content, and the device `0x0003`, which can only be written. If you see this number in the log of the firmware, the number of the device or of the window is wrong, or the device cannot be read. The C64 core has twelve devices of its own, the Amiga core five, the Game Boy core two: its cartridge and its boot ROM.

## One paragraph for each subject

**Memory.** There are three kinds. *Block RAM* is inside the FPGA, answers one clock after the question and is scarce: about 1.4 MB for everything, the template included. Whatever your machine reads in its own rhythm has to be there. The *HyperRAM* has 8 MB, but it is shared, and an answer can take a microsecond or two. The core uses it for large things that can wait, such as disk images and cartridges. The other users are QNICE and, on R3, the HDMI scaler, which keeps the current picture there. The *SDRAM* with 64 MB exists on R4, R5 and R6. There the scaler has it for itself and leaves the HyperRAM to the core and QNICE. The core has no port to the SDRAM. The question where each RAM and ROM of a machine lives decides whether a port is possible at all, so read [Memory](memory.md) early.

**Picture.** The core delivers one picture, and it goes to two outputs at the same time. VGA gets the lines of the machine as they come, on request doubled, so that a PC monitor can show them. HDMI needs the timing of a standard mode, which no old machine has. So the scaler (`ascal.vhd`) writes each picture into a memory and reads it out again in the size and at the speed of the HDMI mode. The menu is drawn into both outputs, behind the core, which never sees it. [Video](video.md) has the modes, the filters, the shape of the picture and the cure for tears in it.

**Sound.** The core delivers signed samples of 16 bits, left and right. In `mega65.vhd` they pass the volume and the stereo mix, which the user sets in the menu. Then they cross into the clock of the sound, go through a filter that the user can switch on, and leave the MEGA65 through HDMI and through the 3.5 mm jack. [Audio](audio.md) follows them.

**Inputs.** The keyboard scanner runs through the numbers of all keys and says for each whether it is pressed. The file `CORE/vhdl/keyboard.vhd` turns this into what your machine expects: a matrix for a C64, key codes for an Amiga, buttons for a Game Boy. The joystick lines arrive filtered or raw, as `JOY_FILTER` in `CORE/vhdl/globals.vhd` says, and on R4 to R6 a core can also pull them low. Paddles, mice, Caps Lock, the key that opens the menu and the internal floppy drive are in [Inputs](inputs.md) as well.

**Drives and loading.** The disk drives of a MiSTer core ask Linux for blocks of a disk image. `M2M/vhdl/vdrives.vhd` offers them the same signals, and the Shell answers: it copies the whole image into a memory when the user mounts it, serves the blocks from there, and writes changed ones back to the SD card a little later. ROMs and cartridges are copied into a memory of the core once, at the start or from the menu. If the user wishes, the core remembers his disks and cartridges and brings them back at its next start. [Drives and loading](drives.md) also explains how the disks of your users are protected while such a write is still on its way.

**The menu.** A core writes its menu as a list of lines with flags in `CORE/vhdl/config.vhd`: submenus, choices, switches, lines that mount a disk or load a file, help pages, and lines that depend on other lines. The Shell draws it, keeps what the user selected, and saves it to the SD card. A core can refuse a selection, or show a warning before it takes effect. [The on-screen menu](menu.md) leads through a new line step by step.

## The four boards

The FPGA is the same chip on every board (`xc7a200tfbg484-2`), and so is the size of the HyperRAM. The parts around them differ:

| | R3, R3A | R4 | R5, R6, R6A |
| --- | --- | --- | --- |
| Reset button | read through the MAX10, a second small chip (`max10.vhdl`) | pin `reset_button_i` | pin `reset_button_i` |
| Sound at the 3.5 mm jack | made in the FPGA, single bits on two pins (`pcm_to_pdm.vhdl`) | sound chip AK4432VT (`audio.vhd`) | sound chip AK4432VT (`audio.vhd`) |
| SDRAM | none | 64 MB | 64 MB |
| HDMI scaler keeps its picture in | HyperRAM | SDRAM | SDRAM |
| Core can pull joystick lines low | no | yes | yes |
| Expansion port, `/RESET` | output only | output only | both directions |
| Expansion port, `/GAME`, `/EXROM`, `/NMI`, `/IRQ` | input only | input only | both directions |
| Clock chip | ISL12020MIRZ | RV-3032-C7 | RV-3032-C7 |

R3A runs the same bitstream as R3, and R6A the same as R6 (the *bitstream* is the file that configures the FPGA). A difference between R3 and R3A that you may meet is the SD card in the tray at the bottom: R3 cannot detect whether a card is in it, and R3A can.

A core does not see these differences in its port list. Where a board lacks something, its top leaves the output of the core open and gives the input a constant, for example `cart_reset_i => '1'` on R3 and R4. So a feature of a core can be silent on one board without any error, and a core that needs one of these lines has to tell its users which boards it supports.

The differences live in three places:

- **The board top,** `M2M/vhdl/top_mega65-r3.vhd` to `top_mega65-r6.vhd`. It has the pins and the drivers for the chips of the board. The tops of R5 and R6 differ only in their names.
- **The constraint file,** `M2M/MEGA65-R3.xdc` to `M2M/MEGA65-R6.xdc`. It tells Vivado which pin is which signal, and where in the FPGA some parts have to be placed. What is the same on all boards, the clocks and the rules for crossings, is in `M2M/common.xdc`. The constraints of your core go into `CORE/CORE.xdc`.
- **The generic `G_BOARD`.** Files that all boards share use it to decide: `M2M/vhdl/i2c/rtc_master.vhd` speaks to the right clock chip, `framework.vhd` builds the SDRAM controller or gives the scaler its place at the HyperRAM, and the firmware can read the name of the board from the device `0x00FF`, window `0x0040` (`M2M$SYS_BOARD`). `MEGA65_Core` gets the generic too, for a core that has to decide something itself.

**There is one Vivado project for each board,** `CORE/CORE-R3.xpr` to `CORE/CORE-R6.xpr`, and Vivado builds what is listed there and nothing else. The four lists have to agree, apart from the files that belong to a board:

| Files | In the projects of |
| --- | --- |
| the board top and the constraint file | one board each |
| `max10.vhdl`, `pcm_to_pdm.vhdl` | R3 |
| `audio.vhd` | R4, R5, R6 |
| `sdram.vhd`, `axi_fifo_small.vhd` | R4, R5, R6 |

These exceptions are written down in `CORE/tests/projects/boards.txt`, and the suite `vivado-projects` compares the four lists with it ([How to test a change](#how-to-test-a-change)). Without this check a forgotten file is found by the first person who builds that board.

### `cart_en_o` looks useless and is not

The demo core has no cartridge, and still there is this line in `mega65.vhd`:

```vhdl
   -- Due to a bug in the R5/R6 boards, the cartridge port needs to be enabled for joystick port 2 to work
   cart_en_o            <= '1';
```

On R5 and R6 the joystick in port 2 is dead while the expansion port is switched off. Keep the line in every core, also in one that never uses a cartridge. As long as the `cart_*_oe_o` outputs are `'0'`, the core only listens on the address, data and control lines of the port, so it does not fight with a cartridge that somebody has plugged in.

## Adding a signal between the two sides

Sooner or later a core needs something that is not in the port list, for example a pin of the board that the template leaves unused. A signal between the core and `framework.vhd` passes through six files, and a setting for the picture or the sound through a seventh, `av_pipeline.vhd` (step 2). A pin that the core uses directly passes through five, because step 2 falls away:

1. **`CORE/vhdl/mega65.vhd`:** add the port to `MEGA65_Core`, in the group of its clock domain. The name begins with the prefix of the domain and ends with `_i` or `_o`. Drive a new output in the architecture. If most cores do not need the signal, give the output a default value in the port list that means "off", as `qnice_hdmi_view_size_o` has. Then a core does not have to drive it, and the check below accepts that.
2. **`M2M/vhdl/framework.vhd`:** add the opposite port and connect it. Give a new input no default value, so that the build stops if a board top does not connect it. If the signal changes its clock domain, it needs a crossing block. The blocks for signals of the machine, such as the resets, the menu bits and the paddles, are in this file. A setting for the picture or for the sound goes on to `M2M/vhdl/av_pipeline/av_pipeline.vhd`, which then needs the port as well. The setting stays in the domain of QNICE up to there and crosses next to the others. The core gets the signal in the domain that the name says.
3. **The four board tops:** declare a signal, and name the port in both port maps, `i_framework` and `CORE`. On a board that does not have the pin, write `open` for an output and a constant for an input. A top gives each unused output pin a constant level. When the core takes such a pin over, remove that line, because a signal with two drivers is an error.
4. **`M2M/TEMPLATE.md`:** in a core, add the row for this change, because you changed files in `M2M/`.

Then let the check look at all four boards at once:

```
python3 M2M/vhdl/tests/board_tops/check.py --without-ghdl
```

It takes a second and finds ports that an instance does not name, signals without a driver or a reader, and pins that are missing in a constraint file. The suite `board-tops` does the same and also compares all types and widths, which takes about 15 seconds.

## Where is what

| Task or subject | Files to open first | Chapter |
| --- | --- | --- |
| Start a new core | `CORE/vhdl/main.vhd`, `CORE/vhdl/mega65.vhd` | [Starting a new core](../starting-a-core.md), [Porting](porting.md) |
| MiSTer sources that Vivado does not accept | the MiSTer core | [From Quartus to Vivado](quartus-to-vivado.md) |
| Clock of the machine, resets, crossings | `CORE/vhdl/clk.vhd`, `CORE/CORE.xdc`, `M2M/vhdl/clk_m2m.vhd`, `M2M/vhdl/reset_manager.vhd`, `M2M/vhdl/cdc_stable.vhd` | [Clocks and resets](clocks-and-resets.md) |
| A RAM or ROM that the Shell fills | `CORE/vhdl/globals.vhd`, the process `core_specific_devices` in `mega65.vhd`, `M2M/vhdl/2port2clk_ram.vhd` | [Memory](memory.md) |
| HyperRAM, SDRAM | the constants `C_HMAP_*` in `globals.vhd`, `M2M/vhdl/memory/`, `M2M/vhdl/qnice2hyperram.vhd`, `M2M/vhdl/framework.vhd` | [Memory](memory.md) |
| Menu lines, settings, help pages | `CORE/vhdl/config.vhd`, the constants `C_MENU_*` in `mega65.vhd` | [The on-screen menu](menu.md) |
| Behavior of the Shell, callbacks | `CORE/m2m-rom/m2m-rom.asm`, `M2M/rom/shell.asm` | [The firmware](firmware.md) |
| Messages of the firmware | `M2M/rom/strings.asm`, `M2M/rom/strrom.asm`, `M2M/tools/asm_strrom.sh` | [The firmware](firmware.md#the-string-rom) |
| Keyboard shortcuts F9 to F14 | `CORE/m2m-rom/shortcut_keys.asm`, `M2M/rom/shortcuts.asm` | [The on-screen menu](menu.md#keyboard-shortcuts) |
| Warning windows | `CORE/m2m-rom/warning_windows.asm`, `M2M/rom/warnings.asm` | [The on-screen menu](menu.md#warning-windows) |
| Files that come back at the next start | `CORE/m2m-rom/remembered_files.asm`, `M2M/rom/remember.asm` | [The on-screen menu](menu.md#files-that-the-core-remembers) |
| Registers and devices of QNICE | `M2M/rom/sysdef.asm`, `M2M/vhdl/QNICE/qnice.vhd`, `M2M/vhdl/qnice_wrapper.vhd` | this chapter, [The firmware](firmware.md) |
| Disk drives, mounting, saving, the guard of the SD card | `M2M/vhdl/vdrives.vhd`, `M2M/vhdl/hyperram_mount_buffer.vhd`, `M2M/rom/vdrives.asm`, `M2M/rom/shell.asm`, `M2M/rom/sdguard.asm` | [Drives and loading](drives.md) |
| Loading ROMs and cartridges | the constants `C_CRTROMS_*` in `globals.vhd`, `CORE/vhdl/demo_rom.vhd` as an example, `M2M/rom/crts-and-roms.asm`, `M2M/vhdl/qnice_csr.vhd` | [Drives and loading](drives.md) |
| HDMI modes, scaler, filters | `M2M/vhdl/av_pipeline/video_modes_pkg.vhd`, `M2M/vhdl/av_pipeline/digital_pipeline.vhd`, `M2M/rom/filters.asm`, `M2M/video_filters/` | [Video](video.md) |
| The frame rate of HDMI and of the machine | the process `p_core_speed` in `mega65.vhd`, `CORE/vhdl/clk.vhd`, `M2M/vhdl/hdmi_flicker_free.vhd`, `M2M/vhdl/av_pipeline/hdmi_genlock.vhd` and `M2M/vhdl/av_pipeline/hdmi_genlock_ref.vhd` | [Video](video.md#a-frame-rate-that-does-not-fit) |
| VGA | `M2M/vhdl/av_pipeline/analog_pipeline.vhd` with `analog_positioner.vhd` and `analog_overscan.vhd` next to it, `M2M/vhdl/controllers/MiSTer/scandoubler.v` | [Video](video.md) |
| How the menu is drawn, its size and its font | `M2M/vhdl/av_pipeline/video_overlay.vhd`, `M2M/vhdl/av_pipeline/vga_osm.vhd`, `M2M/font/README.md` | [Video](video.md#the-size) |
| Sound, volume, stereo mix | `M2M/vhdl/audio_volume.vhd`, `M2M/vhdl/av_pipeline/audio_out.v`, the constants `audio_*` in `globals.vhd` | [Audio](audio.md) |
| Keyboard | `CORE/vhdl/keyboard.vhd`, `M2M/vhdl/m2m_keyb.vhd` | [Inputs](inputs.md) |
| Joysticks, paddles, mice | `M2M/vhdl/debouncer.vhd` (the lines), `M2M/vhdl/controllers/M65/mouse_input.vhdl` (paddles and the 1351 mouse), `M2M/vhdl/amiga_mouse.vhd` (Amiga mice) | [Inputs](inputs.md) |
| Pins and differences of the boards | `M2M/vhdl/top_mega65-r3.vhd` to `top_mega65-r6.vhd`, `M2M/MEGA65-R3.xdc` to `M2M/MEGA65-R6.xdc` | this chapter |
| Building firmware and bitstreams, releases | `CORE/m2m-rom/make_rom.sh`, `CORE/build_all.sh`, `make_release.py`, `CORE/release.toml` | [Building](building.md) |
| A build that misses its timing | `CORE/signoff_gates.tcl`, `M2M/common.xdc` | [Timing closure](timing-closure.md) |
| Tests | `run_tests.py`, `M2M/rom/tests/`, `M2M/vhdl/tests/` | [Testing](testing.md) |
| Black screen, dead menu, other first-day problems | | [Debugging](debugging.md) |
| Something that another core has | | [Recipes](recipes.md) |
| A fix or a feature of a newer template | `M2M/TEMPLATE.md` | `UPGRADING.md` in the [repository of the template](https://github.com/sy2002/MiSTer2MEGA65) |

## Things that break easily

- **Name every port in every instance.** VHDL allows an instance that leaves out an output, or an input with a default value, so the build goes on. The feature is then dead on one board, and nobody sees why.
- **A new source file goes into all four Vivado projects, in the same commit.** Vivado does not look for files. The board that was left out stops with an error weeks later, on the computer of somebody else. A new file in `CORE/vhdl/` also gets a line in `CORE/vhdl/tests/static/files.txt`, and the quick check of the VHDL fails until it is there.
- **Device numbers below `0x0100` belong to the template.** A device of a core at `0x0009` gets what the firmware writes, but every read answers `0xEEEE` and its wait signal is ignored, because `qnice_ramrom_devices` answers all low numbers itself.
- **The number of a device of the template stands in three files,** in `M2M/rom/sysdef.asm` for the firmware, in `M2M/vhdl/qnice_wrapper.vhd` for the hardware, and in `M2M/vhdl/tests/qnice_devices/qnice_bus_test.vhd`, the test design (*bench*) of the suite `qnice-devices`. The suite compares the first two by their names, `M2M$<name>` with `C_DEV_<name>`, and fails if one of them has a device that the other one does not have. A new device in the wrapper needs its number and its data in the bench as well. If the wrapper gets a new port for it, the port also goes into the port map in `M2M/rom/tests/fullsystem/tb/qsys_tb.vhd`, the bench of the [simulation of the whole Shell](testing.md#the-whole-shell-in-a-simulation). If you change a number, look into `M2M/rom/tests/shell_emu.c` as well: this model of the devices for the tests of the firmware has some of the numbers once more.
- **Do not rename the instances `CORE`, `i_framework` and `clk_gen` or those below them without a search in the constraint files.** Constraints find parts of the design by these names. One that finds nothing does nothing, and Vivado only writes a warning into a long log. The suite `build-tcl` compares the names in the constraints with the VHDL files, so run it after you have renamed something.
- **Edit the QNICE files that are really used.** `mmio_mux.vhd` and `env1_globals.vhd` in the submodule are not in the projects. The same holds for `qmon.asm`, `io_library.asm` and `variables.asm` in `M2M/QNICE/monitor/`: the firmware contains the versions in `M2M/rom/monitor/`.

## How to test a change

These suites check the structure. They need no Vivado and no MEGA65:

| Command | What it checks | Time |
| --- | --- | --- |
| `python3 run_tests.py board-tops` | the wiring of the four board tops, `framework.vhd` and `MEGA65_Core`: every port named, every signal driven and read, types and widths, pins. Also every output of `main.vhd` has a driver | 15 seconds |
| `python3 run_tests.py vivado-projects` | the four projects list the same files, all files exist, and no VHDL file that is used is missing | 1 second |
| `python3 run_tests.py project-vhdl` | every VHDL file of the projects compiles, and the complete design of each board fits together, from the board top down | 5 seconds |
| `python3 run_tests.py project-verilog` | Icarus Verilog reads every Verilog file of the projects and finds one that is missing in them | 1 second |
| `python3 run_tests.py build-tcl` | every instance, register and port that a constraint or a [sign-off gate](timing-closure.md#the-sign-off-gates) names is there | 10 seconds |
| `python3 run_tests.py core-vhdl` | the VHDL of `CORE/` compiles, `OPTM_GROUPS` in `config.vhd` has as many entries as `OPTM_SIZE` says, and no assertion stops the build, for example because the picture is too large for its place in the HyperRAM. It does not count the lines of the menu text `OPTM_ITEMS` | 1 second |
| `python3 run_tests.py menu-rules` | the parts of the menu fit together: texts, groups, the numbers of drives and ROMs, the size of the window. Each constant `C_MENU_*` needs the text of its menu line in a comment behind it, and the number has to be the one of this line ([the menu checker](menu.md#the-menu-checker)) | less than a second |
| `python3 run_tests.py menu-wiring` | each line of the menu does at the ports of `MEGA65_Core` what its text says, and nothing else, and every constant `C_MENU_*` that `mega65.vhd` uses is the number of a line that the test knows. What "Sync: Flicker-free" does to the clock of the machine is in the suite `core-flicker-free` | 10 seconds |

Six of them need a tool that your computer may not have: `board-tops` needs GHDL, `project-vhdl`, `core-vhdl` and `menu-wiring` need nvc, `project-verilog` needs Icarus Verilog (version 12.0 is too old), and `build-tcl` needs `tclsh`. A suite whose tool is missing or too old is skipped, and the run still ends with status 0 if the others pass. So read the last line of the output, which counts the skipped ones. [Testing](testing.md#the-tools) lists the tools.

Only `menu-wiring` runs a part of the design, and it looks at nothing but the menu. A missing crossing block, a signal that is connected to the wrong partner of the same type (only the pins of the floppy drive are compared by name), or a path that is too slow passes all of them. The timing shows only in a build with Vivado, and the function shows in the suites of the single subjects or on the MEGA65. `python3 run_tests.py gate` runs every quick suite, and [Testing](testing.md) says which one belongs to which part.

## Where to read next

- [Starting a new core](../starting-a-core.md) if your copy of the template still contains the demo.
- [Clocks and resets](clocks-and-resets.md) and [Memory](memory.md) before you write VHDL. Most bugs that are hard to find come from these two subjects.
- [The firmware](firmware.md) and [The on-screen menu](menu.md) before you change what the user sees.
- In the code: `CORE/vhdl/mega65.vhd` from the top to the bottom, then the part of one board top that begins with `i_framework`. Together they show every connection of this chapter.
