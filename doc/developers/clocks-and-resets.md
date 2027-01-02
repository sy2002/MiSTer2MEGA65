# Clocks and resets

This chapter is for everybody who gives a core its clock, moves a signal from one clock to another, or adds something that resets the machine. It shows which clocks the design has and who makes them, how a signal crosses between two clocks, which way a reset takes from the button to the core, and which parts have to be reset together. Mistakes here have the worst symptoms of all: a dead picture, a menu that no longer reacts, a lost disk image. And they come now and then, not at every start, so they are hard to find afterwards.

## The clocks and who makes them

A flip-flop stores one bit. It takes over a new value at the moment when its *clock* rises from 0 to 1. All flip-flops that share a clock work in step, and the frequency of the clock says how often they do it.

The board of the MEGA65 has one oscillator with 100 MHz. All other clocks of the design are made from it by clock generators inside the FPGA. Such a generator is called *MMCM*, and a simpler kind is called *PLL*. It multiplies the frequency and divides the result again. After the start it needs a short time until its output is stable. Then it reports that it has *locked*. Three places of the design contain such generators:

```
                        +--> CORE/vhdl/clk.vhd         MMCM   main_clk, the clock of your core
                        |                              MMCM   the same clock, a little faster
                        |
100 MHz oscillator -----+--> M2M/vhdl/clk_m2m.vhd      PLL    qnice_clk, hr_clk and its two helpers
(port clk_i)            |                              MMCM   audio_clk
                        |
                        +--> video_out_clock.vhd       MMCM   hdmi_clk, tmds_clk
                             (in M2M/vhdl/controllers/HDMI, programmed again for each HDMI mode)
```

The first one belongs to the core, and you write it. The other two belong to `M2M/`, and no core has to touch them. The numbers in this table are those of the demo core, the small game that the template contains so that it runs before your machine is in it.

| Clock | Frequency | What runs on it |
| --- | --- | --- |
| `clk` | 100 MHz | the reset manager and the control of the HDMI clock generator |
| `main_clk` | 54 MHz, and 54.128 MHz while the core has to catch up with HDMI | your core, the keyboard scanner, the filter of the joystick lines |
| `video_clk` | the same clock as `main_clk` | the analog video output and the input side of the scaler, which turns the picture of the core into an HDMI picture |
| `qnice_clk` | 50 MHz | QNICE, the helper CPU that runs the menu and reads the SD card, and everything that QNICE reads and writes |
| `hr_clk` | 100 MHz | the controller of the HyperRAM (the 8 MB memory chip of the MEGA65), the memory side of the scaler, and on the boards R4, R5 and R6 the controller of a second memory chip, the SDRAM |
| `hr_clk_del` | 100 MHz, a quarter of a period later | only the clock pin of the HyperRAM chip: its edge has to fall into the middle of the data |
| `hr_delay_refclk` | 200 MHz | only the reference for the delay elements that read the HyperRAM |
| `audio_clk` | 12.288 MHz, which is 256 x 48 kHz | the audio filter and both audio outputs |
| `hdmi_clk` | the pixel clock of the HDMI mode, for example 74.25 MHz for 720p and 27 MHz for 576p | the output side of the scaler, the menu on HDMI, the HDMI encoder |
| `tmds_clk` | 5 x `hdmi_clk` | only the serializers that send the bits through the HDMI cable |

The SDRAM needs no clock of its own. The scaler keeps its picture there on R4, R5 and R6. R3 has no SDRAM, and the scaler uses a part of the HyperRAM.

A clock and all flip-flops that run on it are called a *clock domain*. The rest of this chapter uses this word a lot.

## The clock of your core

The MMCM `i_clk_main` in `CORE/vhdl/clk.vhd` makes the clock of your core. (The second one in this file, `i_clk_fast`, makes the same clock a little faster, see [Two clocks that are close together](#two-clocks-that-are-close-together).) Three settings of an MMCM decide the frequency:

```
f = 100 MHz x CLKFBOUT_MULT_F / DIVCLK_DIVIDE / CLKOUT0_DIVIDE_F
  = 100 MHz x 6.75 / 1 / 12.5 = 54 MHz
```

The frequency before the last division is called the *VCO frequency*, here 675 MHz. In the FPGA of the MEGA65 it has to be between 600 and 1440 MHz. `CLKFBOUT_MULT_F` goes from 2 to 64 and `CLKOUT0_DIVIDE_F` from 2 to 128, both in steps of 1/8. `DIVCLK_DIVIDE` is an integer from 1 to 10, because 100 MHz divided by it must not be below 10 MHz. So an MMCM cannot make every frequency, but it comes close to every one.

How close is close enough? A real machine took its clock from a crystal, and such a crystal could be wrong by 50 ppm. One *ppm* is one millionth. A clock within a few ppm is better than the original. An error of 0.1 percent (1000 ppm) is a mistake in the numbers and no compromise: the clock of the machine would be wrong by more than a minute per day. These are the clocks that real cores use:

| Core | Wanted | Multiply / divide / divide | Generated | Error |
| --- | --- | --- | --- | --- |
| C64, PAL | 31.527954 MHz | 56.75 / 6 / 30 | 31.527778 MHz | -5.6 ppm |
| C64, NTSC | 32.727273 MHz | 36 / 5 / 22 | 32.727273 MHz | 0 |
| Amiga 500, PAL | 28.37516 MHz | 56.75 / 5 / 40 | 28.375000 MHz | -5.6 ppm |
| Game Boy Color | 33.554432 MHz | 56.375 / 6 / 28 | 33.556548 MHz | +63 ppm |

The wanted number is in the MiSTer core that you port, usually in `rtl/pll/pll_0002.v` in the lines `output_clock_frequency0`, `output_clock_frequency1` and so on. Check it against the machine: the C64 core runs at 32 times the 985,248 Hz of the CPU, the Game Boy core at 8 times the 4.194304 MHz of the original. This script finds the three numbers for it:

```python
target = 28.37516                                 # MHz
found = []
for d in range(1, 11):                            # DIVCLK_DIVIDE
    for m8 in range(16, 513):                     # CLKFBOUT_MULT_F in steps of 1/8
        vco = 100 * m8 / 8 / d
        o8 = round(8 * vco / target)              # CLKOUT0_DIVIDE_F in steps of 1/8
        if 600 <= vco <= 1440 and 16 <= o8 <= 1024:
            clock = vco * 8 / o8
            found.append((abs(clock / target - 1) * 1e6, m8 / 8, d, o8 / 8, clock))
for ppm, m, d, o, clock in sorted(found)[:5]:
    print(f"M={m} D={d} O={o}: {clock:.6f} MHz, {ppm:.1f} ppm off")
```

### One clock, and enables for everything slower

A machine has many rates: the CPU, the pixels, the sound chip. In the FPGA they are not clocks. The whole core runs on `main_clk`, and a part that has to be slower gets a *clock enable*: a signal that is 1 for one period of the clock and tells the flip-flops to take over a new value at the next edge.

```
main_clk    _-_-_-_-_-_-_-_-_-_-_-_-
enable      _--______--______--_____      1 in 4: a quarter of the frequency
```

A clock that is made by dividing in normal logic would travel through the normal wiring of the FPGA and reach every flip-flop at another moment. Every path between it and `main_clk` would then be a crossing between two clocks, with all the problems of the section "From one clock to another".

The template expects this style. The core does not deliver a pixel clock with its picture, it delivers `video_ce_o`, which is 1 for one period of `video_clk` for each pixel. The C64 core sets it in every fourth period of its 31.5 MHz clock, and the Game Boy core gets enables for its CPU from the MiSTer core.

### The same number in `globals.vhd`

The rest of the design cannot see which frequency `clk.vhd` makes. So the number stands a second time in `CORE/vhdl/globals.vhd`, in Hertz:

```vhdl
constant CORE_CLK_SPEED       : natural := 54_000_000;   -- the demo core expects 54 MHz
```

The keyboard scanner and the filter of the joystick lines calculate their times from it, `mega65.vhd` hands it to the core as `clk_main_speed_i`, and the suite `build-tcl` compares it with the numbers in `clk.vhd`. Write the frequency that `i_clk_main` really makes, down to the last Hertz, and not the one that you wanted.

### Counters that measure time

Some parts of a machine measure real time: a time-of-day clock, a serial port, the clock of a disk drive. They must not count a fixed number of clocks, because the frequency of the core can rarely be divided by their rate without a remainder, and it can change. Let them count with `clk_main_speed_i`. In a process on `clk_main_i`, these lines make an enable that is 1 exactly `target_hz` times per second:

```vhdl
         ce <= '0';
         if sum + target_hz >= clk_main_speed_i then
            sum <= sum + target_hz - clk_main_speed_i;
            ce  <= '1';
         else
            sum <= sum + target_hz;
         end if;
```

What is left over after an enable stays in `sum`, so nothing is lost in the long run. But the counter is only as exact as the number. The MiSTer core of the C64 has the frequency of MiSTer in the counter of its clock (31,527,954 Hz). On the 31,527,778 Hz of the MEGA65 this clock would lose half a second per day, so the C64 core feeds its own speed into the counter.

## Changing the core clock

Four files know the clock of the core:

1. **`CORE/vhdl/clk.vhd`:** the three numbers of the MMCM `i_clk_main`, the three of its faster twin `i_clk_fast`, and the comments next to them.
2. **`CORE/vhdl/globals.vhd`:** `CORE_CLK_SPEED`, the frequency of `i_clk_main` in Hertz.
3. **`CORE/signoff_gates.tcl`:** `signoff_main_clk_period`, the period of the faster one of the two clocks in nanoseconds. This is 1000 divided by its frequency in MHz, 18.475 for the 54.128 MHz of the demo core.
4. **`CORE/CORE.xdc`:** the two lines below. The file holds *constraints*, the instructions for Vivado, the tool that builds the design. Vivado calculates the period from the MMCM, so new numbers need no change here, as long as `i_clk_fast` is the faster one:

```
set_case_analysis 1 [get_pins CORE/hr_core_speed_reg/Q]
create_generated_clock -name main_clk      [get_pins CORE/clk_gen/i_clk_fast/CLKOUT0]
```

The first line says that the register that selects the clock is always 1, so Vivado checks the core with the faster clock. The second line gives this clock its name. The paths in the brackets are made of instance names: `CORE` in the *board top* (the outermost file of the design, one for each board: `M2M/vhdl/top_mega65-r3.vhd` to `top_mega65-r6.vhd`), `clk_gen` in `mega65.vhd` and `i_clk_fast` in `clk.vhd`. If you rename one of them, or the register, change the line too. A constraint that names something that does not exist does nothing, and Vivado only warns about it in a long log. Keep the name `main_clk` and keep the command `create_generated_clock`: a rule in `M2M/common.xdc` for the crossings between clocks applies to all generated clocks.

**Do not leave `i_clk_fast` at the numbers of the demo core.** The menu line "Sync: Flicker-free" is selected by default, and in the HDMI modes with 50 Hz your machine would then jump between its own clock and 54.128 MHz. The suite `build-tcl` finds this: if `clk.vhd` makes exactly two clocks, they may be at most 1 percent apart, and otherwise the suite fails and names both frequencies. If you do not know the second clock yet, give `i_clk_fast` the three numbers of `i_clk_main`: the switch then goes between two equal clocks and changes nothing. The suite `core-flicker-free` fails until the pair is right and the numbers at the top of its script are those of your machine.

Two checks compare the numbers. `build-tcl` calculates both clocks from `clk.vhd`, in seconds and without Vivado. `CORE_CLK_SPEED` has to be the clock that runs while the select signal is 0, to the Hertz. `main_clk` has to be the faster clock, `set_case_analysis` has to select it, and `signoff_main_clk_period` has to be its period. The *sign-off gates* in `CORE/signoff_gates.tcl` look at the finished design after each build with `CORE/build_all.sh` that has met its timing, and they compare the period of `main_clk` with `signoff_main_clk_period`. [Timing closure](timing-closure.md#the-sign-off-gates) describes them. For the period both checks accept a difference of up to 0.1 percent. None of them knows which clock your machine had, so calculate it yourself: 100 MHz times the multiplier, divided by both dividers.

Two rules come from the way in which `build-tcl` reads `clk.vhd`. It follows the clock from the port `main_clk_o` back to the MMCMs, through the multiplexers and buffers that are connected directly. A signal assignment in between is a failure with the message `this test cannot follow ..`, because otherwise nobody would check the lines of `CORE.xdc`. And if your core has exactly two clocks that are far apart on purpose, for example for PAL and NTSC, write a larger number of percent into `CLOCK_DISTANCE` at the top of `CORE/tests/build_scripts/test_build_tcl.py`. With more than two clocks, as in the C64 core, the suite does not compare their distance.

### A core with one clock

Some machines have no use for the second clock. If the programs of a machine change its frame rate, two fixed clocks cannot follow HDMI. And a machine with exactly the frame rate of HDMI does not need it. Take the second clock out of these places, all in one commit:

- **`CORE/vhdl/clk.vhd`:** `i_clk_fast` with its buffer `fast_fb_bufg` and its signals, and the input `core_speed_i`. The `BUFGMUX_CTRL` becomes a `BUFG`, and the reset waits for `main_locked` only.
- **`CORE/vhdl/mega65.vhd`:** `core_speed_i` at the instance `clk_gen`, the process `p_core_speed`, the instance `i_cdc_flicker_free`, the three assignments to `qnice_flicker_free` in `p_menu_qnice`, the signals of all these, and `C_MENU_SYNC_FLICKER_FREE`.
- **`CORE/vhdl/config.vhd`:** the line "Sync: Flicker-free" with its entry in `OPTM_GROUPS`, and the parts about it in `HELP_2` and in `HELP_3` ("If the VGA picture flickers"). Give `OPTM_G_STDSEL` to "Sync: Off". This moves all lines behind it: `OPTM_SIZE` and the constants `C_MENU_*` become smaller by one ([The on-screen menu](menu.md#adding-a-line-step-by-step)).
- **`CORE/m2m-rom/warning_windows.asm`:** "Sync: Raw" is the item 1 of its group then and not the item 2, so correct the comparison in `WARN_PRE`. The text `WRN_RAW` names Flicker-free as the way back: write "Off" there.
- **The tests of the menu:** the line has to go from the tables of `CORE/vhdl/tests/menu_wiring/test_menu_wiring.py` and from the walk in `CORE/tests/demo_menu/demo_menu_test.py` as well, if you still have it. The bench of the first one, `tb_menu_wiring.vhd`, looks at the signal `qnice_flicker_free`, and it does not start when that signal is gone. So take `flicker` out of its process `p_watch`, and in the script out of `MEANING`, `WAITS_FOR_THE_SETTINGS` and `hdmi_modes`.
- **`CORE/CORE.xdc`:** the line `set_case_analysis` goes, and the other one names `i_clk_main`.
- **`CORE/signoff_gates.tcl`:** write `set signoff_main_clk_period ""`, and delete the gate of the pin `CORE/hr_core_speed_reg/Q`. If you forget one of the two, every build ends with `SIGNOFF-FAILED`.
- **`CORE/vhdl/tests/flicker_free/`:** the folder with the suites `core-flicker-free` and `core-flicker-free-long`.

With `""` the gate and `build-tcl` compare `main_clk` with `CORE_CLK_SPEED`. The gate accepts a difference of up to 0.1 percent, because Vivado rounds the period. `build-tcl` calculates the frequency from the numbers in `clk.vhd` and compares it to the Hertz, because the core counts milliseconds and the time of day with this constant. So a number that is a few thousand Hertz wrong passes the build and fails in the suite.

### A second clock for the core

Make a second clock only if an enable cannot do the job. The Game Boy core has one: its module for the LCD needs exactly twice the clock of the machine. Both come from the same MMCM: the frequency before the last division is 939.583 MHz, `CLKOUT0` divides it by 14 and `CLKOUT1` by 28. Only `CLKOUT0` can divide by fractions, all other outputs need an integer.

A second clock needs four things:

- a `BUFG`, the buffer that brings the clock into the wires of the FPGA that reach all flip-flops at the same time,
- a reset of its own, made with `xpm_cdc_async_rst` like `main_rst_o`, because a reset has to end in step with the clock that it belongs to,
- a line `create_generated_clock` in `CORE/CORE.xdc`,
- a gate in `CORE/signoff_gates.tcl` that checks that this clock exists.

Two clocks from the same MMCM with a fixed ratio such as 2 to 1 keep their phase, and Vivado checks the paths between them like all others. Clocks from two different generators have no fixed phase, and each signal between them needs a crossing block. If the core also changes its speed to follow HDMI, as the next section shows, each of its clocks needs a switch of its own, and all switches get the same select signal.

### Two clocks that are close together

An HDMI mode has a fixed number of pictures per second, for example exactly 50. A real machine almost never has the same number: the Amiga shows 49.92, and so does the demo core. The two drift against each other, and now and then the scaler reads its picture memory in the place where it is written, which shows as a tear in the picture. *Flicker-free* cures this: the core gets two clocks, one that makes it a little too slow for HDMI and one that makes it a little too fast, and switches between them so that the average is right. [Video](video.md#flicker-free-the-machine-follows-hdmi) explains how the design decides which clock is needed. In a [raw HDMI mode](video.md#hdmi-follows-the-machine) it is the other way round: HDMI follows the machine, and the core stays on its original clock. These are the clocks of the cores for flicker-free:

| Core | HDMI | Slower clock | Pictures per second | Faster clock | Pictures per second |
| --- | --- | --- | --- | --- | --- |
| Demo core | 50 Hz | 54.000000 MHz (original) | 49.920 | 54.128440 MHz | 50.039 |
| C64, PAL | 50 Hz | 31.448993 MHz | 49.999 | 31.527778 MHz (original) | 50.124 |
| C64, NTSC | 59.94 Hz | 32.727273 MHz (original) | 59.826 | 32.789700 MHz | 59.940 |
| Amiga 500, PAL | 50 Hz | 28.375000 MHz (original) | 49.920 | 28.437500 MHz | 50.030 |
| Game Boy Color | 60 Hz | 33.556548 MHz (original) | 59.731 | 33.733974 MHz | 60.047 |

The switch is a `BUFGMUX_CTRL`, a part of the FPGA that changes between two clocks without a shortened pulse. It waits until the old clock is low, then until the new one is low, and then hands over. `CORE/vhdl/clk.vhd` is a complete example with two MMCMs. In all five pairs of the table the second clock is between 0.1 and 0.6 percent away from the original one, and the suite `core-flicker-free` expects the same of yours. Four rules come with it:

- **Each clock has an MMCM of its own, and both run all the time.** The multiplexer waits for an edge of the clock that it leaves and of the clock that it goes to. If one of them stands still, the core stops. For the same reason `main_rst_o` ends only when both MMCMs have locked.
- **Vivado checks the timing with the faster clock.** Otherwise it would also look for paths between the two clocks, which never run at the same time. The two lines of `CORE.xdc` [above](#changing-the-core-clock) take care of it. If the original clock of your machine is the faster one, as in the C64 in PAL, the value of `set_case_analysis` is 0 and `main_clk` is at `i_clk_main`. In the process `p_core_speed` of `mega65.vhd` the two values change their places as well ([Video](video.md#flicker-free-the-machine-follows-hdmi) has a table). Vivado does not notice a wrong value, but `build-tcl` does.
- **`CORE_CLK_SPEED` is the clock of the original machine**, also when that is the slower one of the two. Connect this clock to `I0` of the multiplexer, so that it runs while nobody asks for the other one. `signoff_main_clk_period` always belongs to the faster clock: 35.165 for the 28.4375 MHz of the Amiga core.
- **The counters that measure time keep the original number too.** While the core runs a little faster or slower than the original, its disk drives and its clocks have to follow it. The fast loaders of the C64, programs that speed up the disk drive, count clock cycles on both sides. They fail if the C64 changes its speed and the drive does not.

The C64 core also switches between PAL and NTSC. It has four MMCMs, two for each standard, and a tree of three such multiplexers. MiSTer programs one clock generator again instead, and holds the core in reset meanwhile. For flicker-free this way is closed, because the switch happens while the machine runs.

## From one clock to another

### What goes wrong without a crossing block

A signal comes out of a flip-flop of one clock domain and goes into a flip-flop of another one. The two clocks have nothing to do with each other, so sooner or later the second one rises exactly while the signal changes. Three things can happen:

- **The flip-flop cannot decide.** For a short time its output is neither 0 nor 1, and different parts of the logic behind it can read it differently. This is called *metastability*. It ends by itself, but nobody can say when.
- **A word arrives torn.** The bits of a number do not travel equally fast. When 7 (`0111`) changes to 8 (`1000`), the other side can see `1111` or `0000` for one clock, a number that never existed.
- **A short pulse gets lost.** A signal that is 1 for one period of a fast clock can rise and fall between two edges of a slow one.

All of this is rare. A machine can run for hours without it, and the next build of the same source can behave differently, because the wires got another length. A simulation does not show it: the models of the crossing blocks in `M2M/vhdl/tests/stubs/` deliver every word in one piece. So the rule is strict: **no signal goes from one clock domain into another without a block that is made for it.**

### The name of a signal tells its clock

To make a missing block visible, the name of a signal begins with its clock domain:

| Prefix | Clock domain |
| --- | --- |
| `main_` | `main_clk`, the core |
| `video_` | `video_clk` |
| `qnice_` | `qnice_clk` |
| `hr_` | `hr_clk`, the HyperRAM |
| `audio_` | `audio_clk` |
| `hdmi_` | `hdmi_clk` |
| `sys_` | `clk`, the 100 MHz of the board |

A line that assigns a `qnice_` signal to a `main_` signal is a mistake, unless a crossing block stands between them. Keep this up in your own code: it is the only way to see a crossing without knowing the whole design.

The ports of the entity `MEGA65_Core` in `CORE/vhdl/mega65.vhd` have these prefixes too, and they arrive in the domain that the name says. `M2M/vhdl/framework.vhd` has crossed them already: the state of the menu, the resets, the pause signal, the keys, the joysticks, the paddles, and the date and time come in with `main_`, ready to use. One port needs care, because it crosses bit by bit: `main_qnice_gp_reg_i`, 256 bits that the firmware of a core can use as it likes. A number in it can arrive torn (see above), so take it only when it was the same in two clocks in a row.

Signals without a prefix come from a plug and belong to no clock: `iec_*` (the serial port), `cart_*` (the expansion port) and the pins of the floppy drive. They change whenever they want. A core that reads them begins with two flip-flops in a row, on its own clock.

### Which block for which signal

| What has to cross | Block | How it works |
| --- | --- | --- |
| a word that changes rarely and whose bits belong together | `cdc_stable` | takes a new word only when two samples in a row are equal |
| a word that comes with a strobe, "this one is new" | `cdc_slow` | the same, and it makes a strobe on the other side |
| a pulse of one clock | `cdc_pulse` | turns each pulse into a change of level, which cannot get lost, and back into a pulse |
| one bit, or many bits that have nothing to do with each other | `xpm_cdc_single`, `xpm_cdc_array_single` | a chain of flip-flops for each bit, which gives an undecided one the time to settle |
| a reset | `xpm_cdc_async_rst` | begins at once, even without a clock, and ends in step with the new clock |
| requests to a memory and their answers | `avm_fifo` | two queues, one in each direction |
| a table, a picture, a disk block | a block RAM with two clocks, `dualport_2clk_ram` | one side writes, the other side reads |

The first three are in `M2M/vhdl/`, `avm_fifo` is in `M2M/vhdl/memory/` and explained in [Memory](memory.md), and the RAM is in `M2M/vhdl/2port2clk_ram.vhd`. The names with `xpm_` belong to a library that comes with Vivado.

This is the part of `cdc_stable.vhd` that does the work:

```vhdl
        dst_data_d  <= src_data;   -- CDC
        dst_data_dd <= dst_data_d;

        -- Propagate, when sampling is stable
        if dst_data_d = dst_data_dd then
          dst_data_o <= dst_data_dd;
        end if;
```

A torn word differs from the sample before it and from the sample after it, so it is never the same twice in a row and does not get to the output. The price is that a word which stays for only one or two clocks of the receiver may be left out. The last word always arrives.

Four points decide whether a crossing really works:

- **The signal has to come out of a flip-flop of the first clock.** The output of logic can jump back and forth for a moment before it settles, and the other side can catch such a moment. The generic `G_REGISTER_SRC` of `cdc_stable` and `SRC_INPUT_REG` of the `xpm` blocks add this flip-flop. The instance `i_cdc_demo_rom_loaded` in `mega65.vhd` uses it, because "a ROM is loaded" is the result of a comparison.
- **Never cross a number with `xpm_cdc_array_single`.** Each bit has its own chain, and the word can arrive torn. The position of a mouse that crosses like this makes the mouse jump. A core that takes over the date at the moment in which it arrives can keep a wrong one: if two bits of December 2026 come one clock too late, it may read February 2006. So the paddle values, which carry the position of the mouse, and the date and time (`main_rtc_i`) go through `cdc_stable`. The general purpose register does cross bit by bit, see above.
- **The state of the menu crosses bit by bit**, and this is right, because each line of the menu is a setting of its own. But when the user picks another line of a group, two bits change, and the core sees a moment with no bit or with two bits set. A decoder has to keep its old value in these moments. The function `selected_line` in `mega65.vhd` does that, with a register for each group of lines ([The on-screen menu](menu.md#the-moment-without-a-bit)).
- **Two pulses into `cdc_pulse` need a distance** of at least four periods of the slower clock, otherwise two changes of level cancel each other out.

### The constraint of a crossing

A block alone is not enough. Vivado does not know that two clocks are unrelated. It looks for the smallest distance that their edges can ever have, which can be a few picoseconds, and tries to make the signal fast enough for that. It fails, reports a large violation, and spoils good paths while it tries. A constraint in an `.xdc` file tells it what the path really needs. `M2M/common.xdc` has this one for `cdc_stable`:

```
set_max_delay 8 -datapath_only -from [get_generated_clocks] -to [get_pins -hierarchical "*cdc_stable_gen.dst_*_d_reg[*]/D"]
set_max_delay 8 -datapath_only -from [get_clocks clk] -to [get_pins -hierarchical "*cdc_stable_gen.dst_*_d_reg[*]/D"]
```

It says: forget the edges, the way through the wires may take 8 ns. The number is a little less than 10 ns, the period of the fastest clocks that receive words this way. So all bits of a word arrive within one period, and at most one sample can be torn. In a domain with a faster clock than that, a word needs a smaller limit of its own.

The rule finds the blocks by the names inside them and holds for every `cdc_stable` of the design, also for yours. `cdc_pulse` and `cdc_slow` contain a `cdc_stable`, so they are covered. The `xpm` blocks bring their constraints along. You write a line into `CORE/CORE.xdc` only for a crossing that you build by hand.

A path between two clocks that has no block shows up in the timing report of Vivado with a large negative *slack*, the time by which a signal comes too late. This is a help. Do not silence it with `set_false_path`, which tells Vivado not to look at a path at all, before you have found the missing block. In four places this help does not exist, because `M2M/common.xdc` declares false paths there: from `qnice_clk` to `hdmi_clk`, between `hdmi_clk` and `audio_clk`, inside of the scaler, and from the two reset lines of the reset manager to everything. So a reset line that goes into another clock domain without a block shows up nowhere in the timing report. The command `report_cdc` of Vivado lists all crossings, also these.

### Memories that QNICE shares with the core

QNICE puts an address on its bus when its clock rises, and it takes the answer when the clock rises again. A block RAM needs a clock edge to work. If it waited for the next rising edge, the answer would come one period late. So everything that QNICE reads or writes works on the *falling* edge, in the middle of the period:

```
qnice_clk      ____----____----____----____
address        ____<addr 1><addr 2><addr 3>
memory output  ________<data 1><data 2><dat
```

For a RAM with two clocks this is a generic. The menu text is an example from the template: QNICE writes it at port A, and the video output reads it at port B on its own clock (`M2M/vhdl/av_pipeline/av_pipeline.vhd`):

```vhdl
   i_osm_vram_vga : entity work.dualport_2clk_ram_byteenable
      generic map (
         G_ADDR_WIDTH   => VRAM_ADDR_WIDTH,
         G_DATA_WIDTH   => 16,
         G_FALLING_A    => true  -- QNICE expects read/write to happen at the falling clock edge
      )
```

The C64 core shares the 64 KB of the C64 with QNICE in the same way, with the ports the other way round: the C64 has port A, and QNICE has port B with `FALLING_B => true`. The generics are called `FALLING_A` and `FALLING_B` in `dualport_2clk_ram`, and `G_FALLING_A` and `G_FALLING_B` in the variant `dualport_2clk_ram_byteenable`, which can write single bytes of a word.

Three things follow from the falling edge:

- **There are only 10 ns for the way to the memory, and 10 ns for the way back.** Give a QNICE port only to a memory that needs one. A memory made of hundreds of block RAMs is spread over the whole FPGA, and QNICE does not reach it in time.
- **A small memory has to be a real block RAM.** Vivado builds small memories from normal logic, and then the read side works without a clock: the path goes from the QNICE clock right into the core. In the Game Boy core this happened to a ROM of 4 KB, and the path missed its time by more than 9 ns. A line with `set_property RAM_STYLE BLOCK` in `gbc4mega65: CORE/CORE.xdc` prevents it.
- **The falling edge does not replace a crossing.** In a block RAM with two clocks the RAM itself is the crossing. A register that QNICE writes and the core reads still needs one of the blocks above.

### A crossing inside the MiSTer core

A module of a MiSTer core can have two clock inputs and no crossing block inside. On MiSTer both inputs often get the same clock, so nobody noticed. If you connect two different clocks, you create a crossing that no one has protected. The simulated disk drives of the C64 are such a case: one half runs with the core, the other half with QNICE, and the C64 core had to add the synchronizers between them. For each module with two clock inputs, look up which clocks you connect.

## A reset on its way to the core

The core gets two resets. The *soft reset* restarts the machine, like the reset button of the original. The *hard reset* also ends what a soft reset leaves alone: the C64 core uses it to leave a cartridge. What each of them does is the decision of the core. This is the way to them:

```
reset button ---> reset_manager.vhd <--- main_prevent_reset_o of the core:
                   |             |       1 = ignore a short press
        long press |             | short or long press
                   v             v
              reset_m2m_n   reset_core_n        control register of QNICE, bit 0
                   |             |                             |
  main_clk is not  |             |                             |
  stable yet ----->+             +<----------------------------+     board top
                   |             |
                   v             v
          main_reset_m2m_i  main_reset_core_i                        mega65.vhd
                   |             |
                   v             v
             reset_hard_i   reset_soft_i                             main.vhd
```

### The reset button

On R4, R5 and R6 the button is connected to the FPGA. On R3 it is connected to a second, small chip on the board, the MAX10, and `M2M/vhdl/controllers/M65/max10.vhdl` asks this chip for its state. Both ways end at the same input of `framework.vhd`.

`M2M/vhdl/reset_manager.vhd` runs on the 100 MHz of the board, because this clock runs always. A button *bounces*: its contact opens and closes several times within a few milliseconds. So the reset manager believes a new state only when it has been the same for 20 ms. Then these rules hold, with the times in the constants `M2M_RST_TRIGGER` and `RST_DURATION`:

- A press pulls the line `reset_core_n` low at once. There is one exception: if the core reports unsaved data when the press begins, the line stays high until the press has lasted 1.5 seconds. So a short press does nothing then (see "A short press waits for unsaved data").
- A press of 1.5 seconds or more also pulls `reset_m2m_n` low.
- What is low stays low for another 50 ms after the release.

So a long press normally begins as a short one, and from 1.5 seconds on the core sees both resets. While the hard reset is active, `mega65.vhd` turns the power LED from green to blue, so the user sees when the press was long enough.

### The reset bit of the firmware

The Shell, the program that runs on QNICE, can reset the core too. QNICE has a control register, `M2M$CSR` at address `0xFFE0`, and its bit 0 (`M2M$CSR_RESET`) holds the core in reset as long as it is 1. The register does not start at zero: the constant `CSR_DEFAULT` in `M2M/vhdl/QNICE/qnice.vhd` is `0x0839`, and this number has bit 0 set. So the core is in reset from the moment when QNICE exists, and it stays there until the Shell clears the bit.

If the register started at zero, the core would start as soon as its clock is stable, with the wrong settings and without its ROMs. A firmware that resets it a moment later makes things worse: the reset goes off, on and off again within a short time, and some cores do not survive such a flickering reset. The comment above the constant names the ZX Uno core.

When the Shell clears the bit is a setting of the core, `RESET_KEEP` in `CORE/vhdl/config.vhd`:

- True is the default. The core stays in reset until the user has left the welcome screen and the function `PREP_START` of the core has run.
- False lets the core start earlier, as soon as the settings and the ROMs are loaded. The machine then runs behind the welcome screen.

The default has a price. While the welcome screen waits, the machine is in reset. If the video chip of the machine stands still in the reset, there is no signal on VGA, and the welcome screen is visible on HDMI only. A core for such a machine sets `RESET_KEEP` to false or has no welcome screen. The demo core shows its welcome screen on both outputs, because only its game is held in reset and not its picture.

### The board top puts them together

In all four files `M2M/vhdl/top_mega65-r3.vhd` to `top_mega65-r6.vhd` the core gets its two resets with these lines:

```vhdl
         main_reset_m2m_i        => main_reset_m2m  or main_rst,
         main_reset_core_i       => main_reset_core or main_qnice_reset,
```

`main_reset_m2m` and `main_reset_core` are the two lines of the reset manager, now active high and in the domain of the core. `main_rst` comes from `clk.vhd` and is 1 until the clock of the core is stable. `main_qnice_reset` is the bit of the firmware.

The bit of the firmware is part of the soft reset only, and it has to stay like this. A menu line that restarts the machine, such as "Kernal" in the C64 core, wants the effect of a short press. If the bit were part of the hard reset as well, the core could not tell this menu line from a long press, and every such setting would end a loaded cartridge and everything else that the core clears only in its hard reset.

For the disks your core decides whether there is a difference. `M2M/vhdl/vdrives.vhd`, the part that connects the drives of a machine to the Shell, has an input for it, `unmount_on_reset_i`, with one bit per drive. As long as this bit is `'1'`, which is the default, every reset of the core unmounts the disk, also a short press and a reset by the firmware, and the user mounts it again in the menu. With `'0'` the drive keeps its disk in a soft reset. In the demo core the user decides, with the menu lines "Unmount X on reset" to "Unmount Z on reset". The hard reset goes to a second input, `reset_hard_core_i`, and unmounts every disk ([Drives and loading](drives.md#a-drive-that-keeps-its-image-over-a-reset)).

### What each reset reaches

| | Short press | Long press | Firmware, bit 0 | Power-on |
| --- | --- | --- | --- | --- |
| Soft reset of the core, `main_reset_core_i` | yes, see below | yes | yes | yes, until the Shell clears bit 0 |
| Hard reset of the core, `main_reset_m2m_i` | no | yes | no | yes |
| Disks in the virtual drives (`vdrives.vhd`) | unmounted where `unmount_on_reset_i` is `'1'`, see below | all unmounted; the Shell mounts the remembered ones again | unmounted where `unmount_on_reset_i` is `'1'` | none mounted; the remembered ones come at the end of the start |
| HyperRAM, SDRAM and the HDMI scaler (`hr_rst`) | yes, see below | yes | no | yes |
| QNICE, the Shell and the menu (`qnice_rst`) | no | they start again | no | they start |
| Clock generator of HDMI | no | programmed again | no | programmed |
| Audio (`audio_rst`) | no | yes | no | yes |
| Clock generator of the core | no | no | no | starts |

A short press does nothing at all while a drive holds unsaved data. The next section explains why.

The line for the HyperRAM means the controller, not only the memory: during the press nobody can read or write it. The menu survives a short press, because QNICE goes on. The scaler stops while the button is down: the HDMI monitor keeps its signal and an open menu stays, but the picture of the core is not updated.

This is a long press with everything that belongs to it (not to scale):

```
                    press   1.5 s         release + 50 ms       Shell clears bit 0
                    |       |             |       |             |
button              [=====================]
reset_core_n = 0    [=============================]
reset_m2m_n = 0             [=====================]  the power LED is blue
QNICE in reset              [=====================]
bit 0 of M2M$CSR            [===================================]
main_reset_core_i   [===========================================]
main_reset_m2m_i            [=====================]
core                in reset                                    | runs
```

## What is reset together, and why

A reset is dangerous where two parts talk to each other and only one of them is reset. Five places of the design are built around this. A core that breaks one of them ends with a dead picture or a dead menu after a reset, usually not at every press, and the reason is hard to see from the outside. A new core gets all five with the template, and it can lose them by a small change. In the table, a *burst* is a number of words that are transferred in a row. The sections below explain each line.

| What belongs together | What happens without it | Where | Suite |
| --- | --- | --- | --- |
| HyperRAM and core | the HyperRAM waits for a burst that nobody finishes: dead menu, on R3 also no HDMI picture | `hr_rst` in `M2M/vhdl/clk_m2m.vhd` | `reset-tops` |
| scaler and its write burst | now and then after a short press the HDMI picture stays black or shows stripes, on R3 also a dead menu | `avl_write_i` and `i_wr` in `M2M/vhdl/av_pipeline/ascal.vhd` | `ascal_reset`, `sdram` |
| a read of QNICE and its answer | the menu is dead after a press while the machine loads from a disk, or the machine gets a wrong word | the counter that asks again (the *watchdog*) in `M2M/vhdl/qnice2hyperram.vhd` and its input `m_avm_rst_i` | `qnice2hyperram` |
| the button and unsaved data | a saved game or a document is lost | `main_prevent_reset_o` of the core, `M2M/vhdl/reset_manager.vhd` | `reset-manager` |
| HDMI clock and scaler | black or frozen HDMI picture after a long press, while VGA is fine | `mmcm_rst` in `M2M/vhdl/controllers/HDMI/video_out_clock.vhd` | `video_out_clock` |

### The HyperRAM is reset with the core

The parts of the design talk to the HyperRAM over a bus called *Avalon*. A part asks for a burst, and then both sides count the words. If one side is reset in the middle of a burst, it forgets the count. The other side goes on waiting for words that never come, and because all parts share the memory, everybody waits behind it.

So the controller of the HyperRAM is reset by every press of the button, short or long. This is the line in `M2M/vhdl/clk_m2m.vhd`:

```vhdl
         src_arst  => not (qnice_locked and sys_rstn_i and core_rstn_i),
```

`core_rstn_i` is the line `reset_core_n`. The result, `hr_rst`, goes to the controller, to the arbiter that distributes the memory, to the SDRAM, to the whole scaler, and as `hr_rst_i` to the core.

Do not take `core_rstn_i` out of this line because "a short press should not disturb the memory". The suite `reset-tops` fails when it is gone. And do not invent a reset of your own for one side of a connection to the HyperRAM.

A core with its own connection to the HyperRAM has an `avm_fifo` between its clock and `hr_clk`. Its two sides get the resets of their clock domains: `main_reset_m2m_i` on the side of the core and `hr_rst_i` on the side of the memory. The soft reset does not belong there, because it also comes from the firmware, and then it would empty one queue while the memory goes on with the burst. The part of the core that asks for the data is reset with the machine, and it has to live with two situations: after a short press an answer never comes, and after a reset by the firmware an answer comes that it no longer expects. The simulated floppy drives of the Amiga core solve this with two rules: data that nobody has asked for is thrown away, and after a reset the first request waits for more than a millisecond.

### The scaler forgets its write burst

The scaler (`M2M/vhdl/av_pipeline/ascal.vhd`) writes the picture of the core into the memory in bursts of 64 words, all the time. So a press of the button often comes in the middle of a burst. The scaler and the memory are reset together, but they do not leave the reset in the same clock: the memory is one clock earlier. If the scaler still showed its old write request in this one clock, the memory would take it for a new burst and get only 8 words of it. The HyperRAM of R3 waits for the other 56 forever. The SDRAM of the other boards does not wait, but there the picture does not come back either. So the reset of `ascal.vhd` clears the request (`avl_write_i<='0';`) and the write enable of the line buffer (`i_wr<='0';`).

Without these two lines the HDMI picture can stay black or show stripes after a short press. On R3 the scaler shares the HyperRAM with the core and QNICE, so there the menu can hang as well. It depends on the moment of the press: one core had it at every tenth press, another one at every second. Keep both lines when you replace `ascal.vhd` with a newer version from MiSTer.

There is a second way to cut a burst. The scaler also takes the signal `video_rst_o` of the core as a reset, but the memory does not. So this signal may only follow the lock of the clock, as in the demo core, where it is `main_rst`. A core that pulses it on its own, for example to restart its picture, leaves the memory waiting.

### QNICE asks again when an answer is lost

QNICE is not reset by a short press, but the HyperRAM is. If QNICE reads a word at this moment, the answer is lost. The CPU stands still while it waits for data. Without help it would wait forever, with no menu and no keyboard, until somebody holds the button for 1.5 seconds. This happens when the user presses reset while the machine loads from a disk: the Shell then reads the disk image from the HyperRAM, piece by piece, and hands it to the drive.

`M2M/vhdl/qnice2hyperram.vhd`, the bridge between QNICE and the HyperRAM, has a *watchdog* for this. It counts the clocks while a read has no answer. After 32,768 of them (`G_TIMEOUT_CYCLES`, about 0.65 ms, far more than the slowest normal read needs) it sends the same read again.

Asking again has a danger of its own. The read can still wait in the queue in front of the memory, and then the memory answers it after the reset. A copy of this read would bring a second answer, which could be taken for the answer to the next read, and QNICE would work with wrong data without any sign. The bridge cannot see whether a read is lost or only waits, but time tells: after a reset the memory needs 0.15 ms to start, and then a read in the queue gets its answer long before the watchdog ends. So two more things belong to the watchdog. It is held at zero while the HyperRAM is in reset, so after the reset it counts the full 0.65 ms. And the bridge takes an answer only while a read is open.

The bridge learns about the reset at its input `m_avm_rst_i`. The bridge runs on the clock of QNICE, so `framework.vhd` brings `hr_rst` there with an `xpm_cdc_single` (`i_hr_rst2qnice`). A core that uses a bridge of its own does the same with `hr_rst_i`. The ready buffer for disk images, `M2M/vhdl/hyperram_mount_buffer.vhd`, has this connection inside. Do not forget it in a block of your own: the input has the default value `'0'`, so everything compiles without it and nothing warns you. The watchdog then asks again and again while the button is down, and the queue fills with copies of the read that are all answered later.

The queue between QNICE and the memory is not emptied by a short press: the QNICE side of the `avm_fifo` gets `qnice_rst` and not the reset of the HyperRAM. This is on purpose. The queue can hold words that QNICE has written, for example a part of a disk image, and they reach the memory after the reset. Only the command that the memory is working on at the moment of the press can be lost. If this is a write, the mount buffer repeats it after the reset (`p_repeat` in `hyperram_mount_buffer.vhd`), because a wrong byte in a disk image would go to the SD card with the next save. Device `0x0004`, through which QNICE reaches the whole HyperRAM, does not repeat it.

### A short press waits for unsaved data

A virtual drive works on a copy of the disk image in the memory. When the machine writes to the disk, only the copy changes. The Shell writes it back to the SD card later: it waits until the drive has been quiet for two seconds (`VD_ANTI_THRASHING_DELAY` in `CORE/vhdl/config.vhd`), and then it saves the image in small pieces. A drive is *dirty* from the moment in which it hands in a block until this block is on the card, and `M2M/vhdl/vdrives.vhd` shows this with `cache_dirty_o`, one bit per drive. A block can wait for seconds before the Shell takes it into the copy, for example while the Shell loads a file, and in this time the drive is dirty as well.

A reset while a drive is dirty destroys the data in two ways. `vdrives.vhd` unmounts the disk in a reset and forgets that something was dirty, unless your core lets the drive keep its disk, and a block that was waiting is lost in both cases, because the drive takes it back. And while the HyperRAM is in reset, the Shell cannot read the image that it has to save. So the core reports unsaved data with the output `main_prevent_reset_o`, and the reset manager then ignores a short press as a whole. The demo core shows the wiring in `CORE/vhdl/mega65.vhd`:

```vhdl
   main_prevent_reset_o <= '0' when main_demo_cache_dirty = (main_demo_cache_dirty'range => '0') else '1';
```

The signal crosses from `main_clk` to the 100 MHz of the reset manager in `framework.vhd`. The reset manager looks at it once per press, at the moment when the press begins:

- Nothing is dirty: the press works, also if a drive becomes dirty while the button is down.
- A drive is dirty: the press does nothing, also if the drive gets clean while the button is down. The user has to press again.
- A long press always works. It is the emergency exit, and it loses the data that is not saved yet. The user needs it when the Shell stops with a fatal error while it saves, for example because the SD card does not take the data. The drive stays dirty then, and every short press is ignored.

Every core with write access to disk images drives `main_prevent_reset_o`. A core without it sets the output to `'0'`. Show the state to the user as well, because otherwise the button seems to be broken: the C64 core lights the drive LED yellow as long as something is not saved.

This protects only against the button. A reset by the firmware or by the core itself does not pass the reset manager. The section "Resets inside the core" shows what the core has to do.

### The HDMI clock never stops

`video_out_clock.vhd` makes the pixel clock of HDMI. The HDMI modes have different pixel clocks, so its MMCM is programmed again at run time when the next mode needs another one. While it is programmed, its output is garbage. So a multiplexer first switches the pixel clock to a backup of 50 MHz, then the MMCM is reset and programmed, and when it has locked, the multiplexer switches back.

A long press takes exactly the same way: backup clock first, reset of the MMCM afterwards. The scaler is the reason. It leaves its reset long before the MMCM has locked again, and it cannot recover from a pixel clock that stops or runs wild meanwhile.

This is the only way in which the pixel clock changes. The raw modes, in which HDMI follows the frame rate of the machine, leave it alone: they make some lines of the HDMI frame longer.

Do not connect a reset directly to the MMCM in `video_out_clock.vhd`. The HDMI picture would be black after a long press, or it would show the same lines again and again, until the next short press or until the power is switched off. Keep the names of the registers `clki_div` and `clk_mux` as well, because `M2M/common.xdc` uses them.

## Resets inside the core

The game of the demo core knows no disks and no cartridge, so both resets do the same: `CORE/vhdl/main.vhd` connects `reset_soft_i or reset_hard_i` to it. For many machines this is enough. The Amiga core does the same and has a third source, a combination of keys that restarts the machine. The Game Boy core adds two reasons of its own, because a Game Boy cannot run without a game. When a new cartridge is loaded, the end of this reset starts it:

```vhdl
   main_gb_reset <= reset_soft_i or reset_hard_i or cart_loading_i or (not cart_loaded_i);
```

Both show the rule for all cores: **make one reset signal for the machine, in one place, and use only this signal in the rest of `main.vhd`.** A module that takes `reset_soft_i` directly does not know about the conditions that you add later, and one day a part of the machine is reset while the rest goes on. A module that takes only `reset_hard_i` starts too early after power-on: this reset ends after less than a tenth of a second, long before the Shell has loaded the settings and the ROMs. Only the soft reset waits for the Shell.

### How long a reset has to be

The modules of a machine often look at their reset only when their clock enable is 1. The C64 looks once in 32 clocks, the Amiga once in 4. A shorter reset can fall between two looks and gets lost.

A press of the button lasts 50 ms or more, so it is always long enough. The bit of the firmware is as long as the firmware makes it. Two instructions in a row, one that sets the bit and one that clears it, are too close together. So the template has a routine for it, `M2M$RESET_CORE` in `M2M/rom/tools.asm`:

```
M2M$RESET_CORE  INCRB
                MOVE    M2M$CSR, R0             ; do not touch the other bits
                OR      M2M$CSR_RESET, @R0
                RSUB    WAIT_PULSE, 1           ; a few cycles of QNICE could
                                                ; get lost in a slow core clock
                AND     M2M$CSR_UN_RESET, @R0
                DECRB
                RET
```

`WAIT_PULSE` measures the time with the cycle counter of QNICE, so the reset lasts between 1.3 and 2.6 ms. The Shell keeps running, and the settings stay as they are. Call the routine when a menu line or a [keyboard shortcut](menu.md#keyboard-shortcuts) restarts the machine, and after a setting that the machine reads only when it starts. Two rules come with it:

- **Serve the drives, ask them, and then reset at once.** After the reset all virtual drives are empty, except the ones whose bit in `unmount_on_reset_i` is `'0'`, and what the empty ones have not saved is lost. A drive that keeps its disk loses a block that the Shell has not taken yet. The bit of the firmware does not pass the reset manager, which protects them when the user presses the button. These four lines do it:

  ```
                  RSUB    HANDLE_IO, 1            ; a block that a drive has..
                  RSUB    VD_ANY_DIRTY, 1         ; ..handed in counts, too
                  RBRA    <not now>, C
                  RSUB    M2M$RESET_CORE, 1
  ```

  `<not now>` is a label of yours, where the firmware goes on without a reset. A drive can hand in a block at any time, so do nothing that takes time between the question and the reset. To let the user wait until everything is saved, call `WARN$CONFIRM` in `OSM_SEL_PRE`, as [Unsaved data](#unsaved-data) says.
- **For a setting, the place is `OSM_SEL_POST`,** the function that the Shell calls after the user has selected a line. After a line that loads a cartridge or a ROM, this is the wrong place, because the Shell calls the function also when the user has left the file browser without a file. The machine has to be reset earlier then: [Drives and loading](drives.md#a-load-that-resets-the-machine) says where.

If your firmware changes `M2M$CSR` itself, use `OR` and `AND` with the constants from `M2M/rom/sysdef.asm`, as the routine does. A plain write replaces the whole register, and the other bits of it switch the menu, the keyboard and the joysticks.

### Unsaved data

`main_prevent_reset_o` protects the disks against the button only. The bit of the firmware and every reset of the core itself still reach the machine. The C64 core has the same guard a second time inside `main.vhd`. Its signal `prevent_reset` is 1 while a drive is dirty, and its reset signal is low active, so this line drops a soft reset and lets a hard one through:

```vhdl
        reset_core_int_n <= prevent_reset and (not reset_hard_i);
```

Give the same guarded reset to `reset_core_i` of `vdrives.vhd`, because this input unmounts the disks and forgets the unsaved data. And if a menu line restarts the machine, let the firmware wait first until the drives have saved. Otherwise the core drops the reset, and the user sees a setting that does nothing. `WARN$CONFIRM` does this in `OSM_SEL_PRE`, before the selection takes effect, if its input `R10` is 1 ([Warning windows](menu.md#warning-windows)). [Drives and loading](drives.md) describes how the Shell saves, and which reset your core has to remember instead of dropping it ([A load that resets the machine](drives.md#a-load-that-resets-the-machine)).

### A reset that the core makes itself

Some settings are read by the machine only when it starts. The C64 finds out once, in its start routine, whether it runs with PAL or NTSC. The Amiga counts its disk drives only at the start. When the user changes such a setting, the machine has to restart. The firmware can do it with `M2M$RESET_CORE`, [see above](#how-long-a-reset-has-to-be). If the hardware does it, this reset must not get lost while a drive is saving. The C64 core remembers the wish and waits (`C64MEGA65: CORE/vhdl/main.vhd`, process `mode_change_reset_proc`, shortened):

```vhdl
      ntsc_d <= c64_ntsc_i;
      if ntsc_d /= c64_ntsc_i then
        mode_rst_pending <= '1';
      end if;

      if mode_rst_counter /= 0 then
        mode_rst_counter <= mode_rst_counter - 1;
      elsif mode_rst_pending = '1' and prevent_reset = '0' then
        mode_rst_counter <= C_MODE_RST_LEN;
        mode_rst_pending <= '0';
      end if;
```

The machine is in reset while the counter runs, here for 1024 clocks. The real process also starts over when a drive begins to save in the middle of these clocks. The Amiga core has another way with the same effect, in `AExp: CORE/vhdl/amiga_cold_boot.vhd`: it compares the wanted setting with the one that the machine has started with, and restarts the machine as long as they differ. A second change during the reset is then not lost either.

At power-on the Shell reads the saved settings while it still holds the core in reset. A setting that differs from the default changes at this moment, and the extra reset disappears in the long one.

Resets of this kind do not touch the HyperRAM. A part of the core that is waiting for data from it when the reset comes gets the data afterwards and has to throw it away, as described above in "The HyperRAM is reset with the core".

## From power-on to the first picture

This is what happens in the demo core after the FPGA has been configured:

1. **The clocks start.** The PLL and the MMCMs lock. `main_rst` is 1 until both clocks of the core are stable, and it goes into the hard reset of the core. The pixel clock of HDMI is the backup clock for now.
2. **The reset manager acts as if the button was pressed.** Its registers start at 0, and for the button this means "pressed". So both lines are low for about 70 ms: 20 ms until the button counts as released, and 50 ms more. QNICE, the HyperRAM and the audio output are in reset for this time. Then `video_out_clock.vhd` programs its MMCM for the first HDMI mode.
3. **QNICE starts**, with bit 0 of `M2M$CSR` set. The core stays in reset. The Shell begins at `START_SHELL` in `M2M/rom/shell.asm` and prepares its libraries.
4. **The Shell reads the saved settings.** If `SAVE_SETTINGS` in `CORE/vhdl/config.vhd` is true, `HELP_MENU_INIT` first waits until two seconds have passed since the start of the Shell. Many SD cards need this time before they answer. Then it reads the settings file and writes the state of the menu. Everything that depends on the menu changes now, for example the HDMI mode.
5. **`CRTROM_AUTOLOAD` loads the ROMs** that `CORE/vhdl/globals.vhd` lists for the start. The demo core has none.
6. **`RP_SYSTEM_START`** in `M2M/rom/gencfg.asm` looks at `RESET_KEEP`. If it is true, as in the demo core, the core stays in reset, and the keyboard and the joysticks stay connected to it. If it is false, the core starts here: the routine takes away each input device whose constant `KEYBOARD_AT_RESET`, `JOY_1_AT_RESET` or `JOY_2_AT_RESET` in `config.vhd` is false, waits for `RESET_COUNTER` rounds of a loop, and clears bit 0.
7. **The welcome screen** appears, if `config.vhd` switches it on, and the Shell waits for a key.
8. **`PREP_START`**, a function that the core can fill in `CORE/m2m-rom/m2m-rom.asm`, is called.
9. **The core starts.** A third of a second later, at `START_CONNECT` in `shell.asm`, the Shell clears bit 0. The wait keeps the key that closed the welcome screen away from the machine. (With `RESET_KEEP` at false the core has been running since step 6, and at this moment it gets back the input devices that step 6 has taken away.) A moment later the core draws its first picture.
10. **The remembered files come back.** If the user has switched this on, `RMB$RESTORE` mounts the disk images and loads the cartridges and ROMs of the last time ([The on-screen menu](menu.md#files-that-the-core-remembers)). It has to wait for step 9, because `vdrives.vhd` ignores a mount during a reset that unmounts the disks. Then the Shell enters its main loop.

So a machine that shows nothing for more than two seconds is normal, and with a welcome screen it waits for the user. `RESET_KEEP` also decides how late a core may prepare its machine. With true, `PREP_START` runs before the first clock of the machine and may still load a ROM or change a setting. With false the machine is already running then, and everything that it needs at its first clock has to be there in step 5.

After a long press the same list begins at step 2. All clocks except the one of HDMI go on meanwhile.

## Things that break easily

- Change both MMCMs in `clk.vhd`, `CORE_CLK_SPEED` and `signoff_main_clk_period` together. Everything that measures time calculates with the constant and not with the real clock, and with a second clock from another machine your core jumps between two speeds.
- When you rename a clock or an instance, search for the old name in `CORE/CORE.xdc`, `M2M/common.xdc` and `CORE/signoff_gates.tcl`, and run the suite `build-tcl`, which looks for the names of the constraints in the VHDL files. A constraint without its object does nothing, and the core fails on the machine now and then.
- Put a crossing block wherever a signal changes its prefix. A missing one works in every simulation and on most days.
- Never cross a number with `xpm_cdc_array_single`. Each bit crosses on its own, so the number can arrive torn.
- Give every memory of QNICE the falling edge. Otherwise QNICE reads the word of the address before.
- Keep the reset bit of the firmware out of `main_reset_m2m_i`. A menu line would otherwise end what only a long press should end, for example a loaded cartridge.
- Never reset only one side of a connection to the memory. The other side waits for words that never come.
- Let `video_rst_o` only follow the lock of the clock. It resets the scaler without the memory.
- Expect that a reset unmounts the disks. `vdrives.vhd` does it for every drive whose bit in `unmount_on_reset_i` is `'1'`, and in a hard reset for all of them, and the machine has to live without them.
- Read `reset_soft_i` and `reset_hard_i` in one place of `main.vhd` only. The protection of unsaved data sits there.
- Before the firmware resets the machine, call `HANDLE_IO` and `VD_ANY_DIRTY`, and then `M2M$RESET_CORE` at once. This reset does not pass the reset manager, so it takes away what a drive has not saved.
- Change `M2M$CSR` only with `OR` and `AND`. A plain write changes the menu, the keyboard and the joysticks as well.

## How to test a change

Each suite runs alone with `python3 run_tests.py <name>` in the root of the repository, without Vivado:

| You changed | Suite | Time | What it checks |
| --- | --- | --- | --- |
| `clk.vhd`, `CORE_CLK_SPEED`, `CORE.xdc`, a constraint, a gate, the name of an instance or a register | `build-tcl` | 10 s | the MMCMs, the constant and the constraints fit together, two clocks are close together, and the constraints and gates name only what is in the VHDL files |
| the two clocks in `clk.vhd`, the process `p_core_speed` in `mega65.vhd` | `core-flicker-free` | 45 s | the core makes exactly as many pictures as HDMI, without a tear line, and keeps its original clock with "Sync: Off" and "Sync: Raw" and while HDMI has 60 Hz. The reset waits for both clocks. The numbers of the demo core stand at the top of the script and of the bench: write the ones of your machine there |
| `cdc_stable.vhd`, or one of its instances in `framework.vhd` | `cdc-stable`, `input-path`, `rtc-crossing` | 10 s, 40 s, 40 s | no torn word gets through, with another delay for each bit; the paddle values, and the date and time, on their way through the real `framework.vhd` |
| `reset_manager.vhd` and its wires in `framework.vhd` | `reset-manager`, `input-path` | 10 s, 40 s | short and long presses, unsaved data, power-on; a press in front of the real `framework.vhd` |
| `RESET_KEEP`, `gencfg.asm`, `START_SHELL` in `shell.asm` | `system-start`, `config-menu`, `sim-boot` | 1 s, 3 s, 1 min | the Shell ends the reset at the right moment, and the core sees keyboard and joysticks as `config.vhd` says, in all combinations of the switches. `sim-boot` starts the complete Shell on a simulated QNICE, with `RESET_KEEP` at `true` and at `false` |
| the reset lines in the board tops | `reset-tops`, `board-tops` | 1 s, 15 s | the firmware reaches only the soft reset on all four boards; all ports are connected |
| `ascal.vhd`, the arbiter, the controllers of HyperRAM and SDRAM | `ascal_reset`, `sdram` | a minute each | the scaler with the HyperRAM: 128 resets, one at each clock from the start of a write request on, and 32 in read requests: memory, QNICE and picture survive. The scaler with the SDRAM: the picture comes back after each of 16 resets |
| the reset lines in `clk_m2m.vhd` | `reset-tops` | 1 s | each of the three resets follows its signals, and `hr_rst` contains `core_rstn_i` |
| `M2M$RESET_CORE` or `WAIT_PULSE` in `tools.asm`, or a call of the routine | `reset-core` | half a minute | the reset is long enough, the other bits of `M2M$CSR` keep their values, and the four lines above do not reset the machine while a drive has unsaved data. A call in your own callback needs a test of its own |
| `qnice2hyperram.vhd`, `hyperram_mount_buffer.vhd` | `qnice2hyperram`, `hyperram-mount-buffer` | more than a minute, 40 s | resets of the HyperRAM at many moments of reads and writes, short and long ones: each read gets one answer with the right data, no write in the queue is lost, and the mount buffer also repeats the write that the reset has hit |
| `video_out_clock.vhd` | `video_out_clock`, `mmcm-tables`, `pixel-clock-tables` | half a minute, 3 s, half a minute | the pixel clock never pauses; the numbers for each HDMI mode are right; each code of `sel` loads its own table, also when its bits arrive one after the other |
| `vdrives.vhd` | `vdrives`, and `sim-unmount` from the group `long` | 20 s, 3 min | a reset unmounts the disks and tells the drives, or a drive keeps its disk and the unsaved data that the Shell has taken. A short press of the button does nothing while a drive is dirty, also with a block that the Shell has not taken yet. In `sim-unmount` the Shell is there as well, and its open menu shows the empty drives |
| `HANDLE_IO` or `FLUSH_CACHE` in `shell.asm`, if a drive of your core keeps its disk | `keep-mounted` from the group `long` | 1.5 min | the machine resets itself, and the Shell goes on: the menu still shows the disk, and the unsaved data that the Shell has taken arrives in the right file. A model plays `vdrives.vhd` here |
| any VHDL file of the core | `core-vhdl` | 1 s | all files compile and fit together, and no *assertion* with `severity failure` is false. An assertion is a condition in the VHDL that has to be true |

`python3 run_tests.py gate` runs all quick suites, and `python3 run_tests.py --list` shows what exists.

No suite checks the whole way from the button to the machine, and none can show a crossing that has no block. For the crossings, run `report_cdc` in Vivado on the finished design and look for new lines. Then do these four things on a MEGA65:

1. Press the reset button briefly 30 times, and open the menu after each press.
2. Hold the button for two seconds, release it, and look at the HDMI picture. Repeat this ten times.
3. If the core writes to disk images: save something, press the button at once, and check that nothing happens. Wait a few seconds, reset, mount the disk again, and load what you have saved.
4. If a menu line restarts the machine: select it while a disk is mounted. The disk has to be gone in the menu and in the machine, and mounting it again has to work. A drive that keeps its disk still has it in both, and the machine can read it.

## Where to read next

- [Architecture](architecture.md): the two sides `M2M/` and `CORE/`, and what travels between them.
- [Memory](memory.md): the HyperRAM, the Avalon bus, `avm_fifo` and `avm_cache`.
- [Drives and loading](drives.md): mounting, the copy of the disk image, and how it is saved.
- [Video](video.md): the scaler, the HDMI modes and flicker-free.
- [Timing closure](timing-closure.md): the sign-off gates, and what to do when a build misses its timing.
- Files to open first: `CORE/vhdl/clk.vhd`, `M2M/vhdl/clk_m2m.vhd`, `M2M/vhdl/reset_manager.vhd`, the part "Clock Domain Crossing" in `M2M/vhdl/framework.vhd`, and the lines with `main_reset_m2m_i` in `M2M/vhdl/top_mega65-r6.vhd`.
