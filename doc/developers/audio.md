# Audio

Read this chapter when you connect the sound of your machine, or when the sound is wrong: too soft, dull, with clicks, or on one side only. It follows the sound from the sound chip of the core to its two ends, the HDMI cable and the 3.5 mm jack. It shows what the core has to deliver, what the template does with it, and which settings a core offers to its user.

## Words used in this chapter

| Word | Meaning |
| --- | --- |
| core side, `M2M/` | Your machine lives in `CORE/`. The code around it, which knows the board, lives in `M2M/`. The two meet in the entity `MEGA65_Core` in `CORE/vhdl/mega65.vhd` |
| demo core | the small ball game in `M2M/vhdl/democore/` that the template runs until your machine takes its place |
| board top | the outermost file of the FPGA, one per board revision: `M2M/vhdl/top_mega65-r3.vhd` (R3 and R3A) to `top_mega65-r6.vhd` |
| sample | one number that says where the sound wave is at one moment. A row of samples describes the wave. The template uses two samples of 16 bits at a time, one for the left and one for the right side |
| full scale | the largest value that a sample can have: 32767 upwards and -32768 downwards |
| dB | decibel, a comparison of two levels. -6 dB is half of the value, -20 dB is a tenth. To the ear, a sound with -10 dB is about half as loud |
| offset | a constant that is added to the wave, so that its middle is not at zero. You cannot hear an offset, but you hear a click when it changes at once |
| DAC | digital to analog converter, the circuit that turns samples into a voltage for headphones or an amplifier |
| clock domain | all registers that run on the same clock. A signal that goes from one domain to another needs a special circuit in between, see [Clocks and resets](clocks-and-resets.md) |
| Shell | the program that draws the on-screen menu. It runs on QNICE, a small processor in the FPGA next to your machine |

## The way of the sound

```
 CORE/vhdl/main.vhd        the sound chip of the machine
                           conversion to signed samples of 16 bits
        |
        |                  audio_left_o, audio_right_o        clock: main_clk of the core
        v
 CORE/vhdl/mega65.vhd      i_audio_volume: Stereo Mix, then volume
        |
        |                  main_audio_left_o, main_audio_right_o
        v
 M2M/vhdl/framework.vhd    i_main2audio takes the samples over
        |                                                     clock: audio_clk, 12.288 MHz
        v
 M2M/vhdl/av_pipeline/     i_audio_out: the filter stage behind "Audio improvements"
 av_pipeline.vhd           select_or_mute_audio: raw samples, filtered samples or silence
        |
        +---> HDMI         digital_pipeline.vhd: 48,000 samples per second
        |
        +---> 3.5 mm jack  board top of R3:        pcm_to_pdm.vhdl, single bits on two pins
                           board top of R4 to R6:  audio.vhd, the DAC chip AK4432VT
```

`mega65.vhd` sends the two outputs of `main.vhd` through the volume control, and the result goes to `M2M/` under the names `main_audio_left_o` and `main_audio_right_o`. The way forks at its very end. HDMI and the jack get the same samples, so everything that a core or the filter stage does to the sound acts on both. If the sound is wrong in the same way on both, look at the core side. If it is wrong on one of them only, look behind the fork.

## What the core delivers

The interface is two ports of `CORE/vhdl/main.vhd`, in the clock domain of the core:

```vhdl
      -- Audio output (Signed PCM)
      audio_left_o            : out signed(15 downto 0);
      audio_right_o           : out signed(15 downto 0);
```

PCM means that the wave is written down as a row of samples, one number after the other. `signed` means that zero is the middle of the wave: silence is 0, and the wave swings to positive and to negative numbers. The template takes every sample as a signed number. MiSTer has a signal, `AUDIO_S`, with which a core can say that its samples are not signed. The template has no such signal, so the core converts them itself.

There is no sample clock at this interface. The core puts its current values on the two ports and changes them whenever the machine does. The sound chip of a PAL C64 calculates a new value 985,248 times per second, and other chips have other rates. `M2M/` looks at the ports when it needs a sample.

### From the format of the machine to signed 16 bits

Open the top file of the MiSTer core (`c64.sv`, `Minimig.sv`, `Gameboy.sv`) and search for `AUDIO_S`, `AUDIO_L` and `AUDIO_R`. `AUDIO_S` is `1` if the samples are signed and `0` if they are not. The assignments of `AUDIO_L` and `AUDIO_R` show how the core gets from the sound chip to 16 bits. If the samples are signed, do the same in `main.vhd`, and your core has the level that it has on MiSTer.

The cores for the C64, the Amiga and the Game Boy needed three different conversions:

- **C64: 18 bits, signed.** The core takes the upper 16 bits and drops the lower two (`audio_processing_proc` in `C64MEGA65: CORE/vhdl/main.vhd`).
- **Amiga: 15 bits, signed.** The core appends a `'0'` at the lower end, which doubles the value: `ldata_i & '0'` in `AExp: CORE/vhdl/audio_filters.vhd`.
- **Game Boy: 16 bits, not signed.** The sound chip adds up four voices. A silent voice adds 0, and a playing voice adds numbers from 0 upwards. So silence is 0, and the middle of the wave rises with every voice that plays. The core divides the value by two and keeps the sign bit at `'0'`: `signed("0" & main_audio_l(15 downto 1))` (`audio_volume_proc` in `gbc4mega65: CORE/vhdl/main.vhd`).

The Game Boy shows the trap. The usual way from unsigned to signed is to subtract `0x8000`, half of the range. It is right for a chip that rests at `0x8000`. This chip rests at 0, and the subtraction turns its silence into -32768, the lowest value there is. The same goes for an arithmetic shift, which copies the uppermost bit and so makes a negative number of every value above `0x7FFF`. Both were tried in the Game Boy core, and both crackled loudly in "Dig Dug" and in "Super Mario Land". So find out two things about an unsigned chip: its range, and the value of silence.

Look at `AUDIO_S` in the version of the MiSTer core that you port, not in the newest one. MiSTer's Game Boy core had `0` until November 2022, and the Game Boy core for the MEGA65 uses the sound chip of that time. Since then MiSTer has `1` there, because its sound chip delivers signed samples.

### The level

Nothing behind the core makes the sound louder. The volume of the menu and the filter stage can only make it quieter. A core that uses the lower 14 of the 16 bits is 12 dB quieter than it could be, and the user who turns up the amplifier hears more of its noise. So choose the bits in such a way that the loudest sound of the machine comes near the full scale. Leave a little room if the machine makes square waves: the filter stage rounds their edges, and behind each edge the wave overshoots by about 16 percent of its height above the middle. What does not fit into 16 bits then is cut off.

The other limit is the overflow. If a sum does not fit into 16 bits, its sign flips, and a loud passage turns into loud noise. This happens when a core adds several sources, for example a sound chip and the noise of a tape drive. Add them with 17 bits. If the two upper bits of the sum differ, it does not fit into 16 bits, and the core delivers 32767 or -32768 in its place. MiSTer does the same: look for a comparison of bits 16 and 15 in front of `AUDIO_L`. `audio_processing_proc` of the C64 core shows the comparison and the replacement in VHDL.

### Machines with one channel

A mono machine drives both outputs with the same samples. An output that stays at 0 is a silent loudspeaker. Some machines have two channels that are strictly separate. The Amiga plays two of its four voices on the left side and two on the right side, and nothing in between. This is right for the machine and tiring with headphones. The Stereo Mix, described below, helps here.

## Into the audio clock

HDMI and the DAC chip take 48,000 samples per second. The clock for this comes from `M2M/vhdl/clk_m2m.vhd`. It is called `audio_clk` and runs at 12.288 MHz, which is exactly 256 times 48,000. So a sample is due with every 256th clock, and no remainder is left that would have to be corrected from time to time. The DAC chip wants this very clock as well.

The clock of the core has nothing to do with `audio_clk`. If the 16 bits of a sample went from one clock to the other without any care, some of them would arrive one clock later than the rest, and for this moment the sample would be a wrong number. You would hear it as a crackle. The block `cdc_stable`, the instance `i_main2audio` in `framework.vhd`, prevents this. It looks at both channels, 32 bits, with every audio clock, and it takes a value only if it saw the same value twice in a row:

```vhdl
        dst_data_d  <= src_data;   -- CDC
        dst_data_dd <= dst_data_d;

        -- Propagate, when sampling is stable
        if dst_data_d = dst_data_dd then
          dst_data_o <= dst_data_dd;
        end if;
```

A value that stays the same for two audio clocks, 163 ns, gets through for certain. A shorter one can be skipped. This does no harm to a sound chip that changes its output a few million times per second, because the next value is nearly the same. An output that changes with every clock of the core is different: two looks in a row almost never see the same number, and the audio path keeps an old one. Hold such a value in a register that is loaded less often.

Never connect the output of a converter that turns samples into a fast stream of single bits, like MiSTer's `sys/sigma_delta_dac.v`. In such a stream the sound is the average of many bits. The audio path only sees a bit now and then, and what comes out is noise. Take the samples in front of the converter.

The registers behind `audio_clk` have a reset of their own, `audio_rst`. It is active after power-on and during a long press of the reset button. A short press resets the core and leaves the audio path alone.

## Audio improvements

"Audio improvements" is a menu line of the demo core. It sends the sound through the output stage of MiSTer: `M2M/vhdl/av_pipeline/audio_out.v` with the filters of `M2M/vhdl/controllers/MiSTer/iir_filter.v`. On MiSTer, every core goes through this stage. The user cannot switch it off there, only load other numbers for its low-pass.

### Why a filter in front of 48,000 samples

With 48,000 samples per second only tones up to 24 kHz can be described, half of the rate. A higher tone does not disappear. It comes out as a false tone, mirrored at 24 kHz: 38 kHz comes back as 10 kHz. You cannot hear 38 kHz, but you hear 10 kHz.

Old sound chips make square and sawtooth waves, which contain many such overtones far above the audible range. In the original machine they did no harm, because the sound left it as a voltage and nothing took samples of it. Here, something has to make the high tones quieter before the 48,000 samples are taken. A filter that does this and lets the low tones pass is called a low-pass.

### What the stage does

The sound goes through three parts, in this order:

1. **A low-pass** with its corner at about 18 kHz. The corner is the frequency at which a tone has lost 3 dB. A tone of 30 kHz comes out with a fifth of its strength, one of 38 kHz with a tenth.
2. **A DC blocker**, which removes an offset. The sound of many chips sits on one, for example that of the SID in the C64, where it grows with the volume register.
3. **A mixer and an attenuator** of MiSTer. The template leaves both in their neutral position.

After a reset of the audio clock domain the stage is silent for a third of a second, until its filters have settled. What you hear of it later is small. This is the level of a tone behind the stage, compared with the raw signal:

| Tone | 1 kHz | 5 kHz | 10 kHz | 11 kHz | 15 kHz | 20 kHz |
| --- | --- | --- | --- | --- | --- | --- |
| Level | -0.24 dB | -0.20 dB | -0.21 dB | -0.29 dB | -1.36 dB | -5.02 dB |

### The constants

The numbers of the stage are the `audio_*` constants at the end of `CORE/vhdl/globals.vhd`:

| Constant | Value | Meaning |
| --- | --- | --- |
| `audio_flt_rate` | 7056000 | how many samples per second the low-pass should calculate for each channel. With the audio clock of the template it reaches 6.14 million, see the next section |
| `audio_cx`, `audio_cx0` to `audio_cx2` | 4258969; 3, 3, 1 | the weights of the input samples: `audio_cx` for the newest one, and `audio_cx0` to `audio_cx2` for the three before it, as sixteenths of `audio_cx` |
| `audio_cy0` to `audio_cy2` | -6216759, 6143386, -2023767 | the weights of the last three output samples, which are subtracted. 2097152, that is 2 to the power of 21, stands for 1.0 |
| `audio_att` | `"00000"` | attenuator: the lower four bits say how many times the sound is halved, the upper bit mutes it |
| `audio_mix` | `"00"` | mixes left and right: 0, 25, 50 or 100 percent |

They come from `sys/sys_top.v` of MiSTer, where they are called `aflt_rate`, `acx`, `acx0` and so on. The values above are MiSTer's defaults, and the MiSTer cores for the C64, the Amiga and the Game Boy all have the same ones. Compare them with the `sys_top.v` of your MiSTer core. If it has others, take over all of them, because the weights are made for each other and for the rate.

Leave `audio_att` and `audio_mix` at zero. They act only while "Audio improvements" is on, so the sound would become louder and change its stereo image when the user switches the line off. Volume and Stereo Mix have a place of their own, see below.

These constants describe the output stage of MiSTer and not your machine. If the original machine has a filter that belongs to its sound, such as the 4.4 kHz low-pass of the Amiga 500, it goes into the core, in front of the volume. [The audio filters of the machine](recipes.md#the-audio-filters-of-the-machine) shows how the Amiga core does it.

### The sample rate of the stage

`audio_out.v` makes its sample rate from its clock with a fixed divider: 512 if its input `sample_rate` is `'0'`, 256 if it is `'1'`. MiSTer runs the stage at 24.576 MHz, where this gives 48 kHz and 96 kHz. The template runs it at 12.288 MHz and needs the divider 256 to get 48,000 samples per second. So the instance `i_audio_out` in `av_pipeline.vhd` has `sample_rate => '1'`.

With `'0'` the stage delivers 24,000 samples per second, and HDMI and the DAC take each of them twice. Everything builds without a complaint. Only the suite `audio_out` finds it, or your ear: the sound is dull, and a tone of 15 kHz comes back as a tone of 9 kHz. The generic `CLK_RATE` of the stage does not help here. It only sets the pace of the low-pass.

So the frequency of the audio clock is not free. The clock itself comes from `i_clk_audio` in `clk_m2m.vhd`, and three other places rely on its 12.288 MHz:

| Place | What it does with the frequency |
| --- | --- |
| `sample_rate` of `i_audio_out` in `av_pipeline.vhd` | selects the divider of the filter stage |
| `G_AUDIO_CLOCK_RATE => 12_288_000` in `framework.vhd` | the same frequency as a number, written by hand. It sets `CLK_RATE` of the stage, and how often HDMI takes a sample |
| `M2M/vhdl/controllers/M65/audio.vhd` | the driver of the DAC chip counts 256 clocks for each sample. It works with 12.288 MHz only |

If you change the clock generator and forget `G_AUDIO_CLOCK_RATE`, no build complains. The suite `audio_out` does: it calculates the frequency from the numbers of `i_clk_audio`, compares it with `G_AUDIO_CLOCK_RATE`, and compares the other two places with that. It is in the group `long`, so start it yourself.

The slower clock leaves one difference to MiSTer. The low-pass works on both channels in turns and would like to get 2 x 7,056,000 steps per second, more than the audio clock has. It gets almost every clock, which is 6.14 million steps per channel instead of 7.06. This is why its corner is at 18 kHz and not at 20.6 kHz as on MiSTer.

### The switch

The menu line drives `qnice_audio_filter_o` in `mega65.vhd`, and `select_or_mute_audio` in `av_pipeline.vhd` selects the raw samples (`'0'`) or the output of the stage (`'1'`). A second signal, `qnice_audio_mute_o`, makes both outputs silent. The demo core keeps it at `'0'`. The stage runs all the time, also while it is not selected, so its filters are always settled and the switch acts at once. A click is normal if the sound of the machine has an offset: the raw samples have it, and the output of the stage does not.

Whether the line is on by default is a choice of the core. The C64 core has it on. The Game Boy core has it off, so its user hears the sharper raw sound first. The Amiga core has no such line and keeps `qnice_audio_filter_o` at `'0'`, because it has the filters of the real machine. In the demo core the line is off. To have it on, add `OPTM_G_STDSEL`, the mark of a default, to its entry in `OPTM_GROUPS`, the list in `config.vhd` that says what each menu line is.

## Stereo Mix and volume

The MEGA65 has no volume knob, and machines with strictly separate channels are tiring with headphones. The entity `audio_volume` in `M2M/vhdl/audio_volume.vhd` is the answer to both. Its instance `i_audio_volume` stands in `mega65.vhd`, between the outputs of `main.vhd` and the ports `main_audio_left_o` and `main_audio_right_o`, and it runs on the clock of the core. There, one place serves HDMI and the jack, and nothing depends on "Audio improvements". The volume comes last. It is the knob of the amplifier and not a part of the machine: the sound chip and its own volume registers do not know about it.

The entity takes the bits of the menu lines as they are, one bit for each line:

```vhdl
      volume_menu_i : in  std_logic_vector(20 downto 0) := (0 => '1', others => '0');
      stereo_menu_i : in  std_logic_vector( 3 downto 0) := (0 => '1', others => '0');
```

Bit 0 of `volume_menu_i` is the line of 100% and bit 20 the line of 0%. Bit 0 of `stereo_menu_i` is "Full Stereo" and bit 3 is "Mono". So the default values mean 100% and Full Stereo, and with them a sample comes out exactly as it went in, two clocks later. A mono machine gives `stereo_menu_i` this value as a constant and leaves the four lines for the Stereo Mix out of its menu.

### Stereo Mix

A part of each channel is mixed into the other one:

| Menu line | Bit of `stereo_menu_i` | Own side | Other side |
| --- | --- | --- | --- |
| Full Stereo (default) | 0 | 100% | 0% |
| Wide Stereo | 1 | 87.5% | 12.5% |
| Narrow Stereo | 2 | 75% | 25% |
| Mono | 3 | 50% | 50% |

These are the four steps of MiSTer's `AUDIO_MIX` (there "None", "25%", "50%" and "100%"), and `stereo_mix_proc` calculates them as MiSTer does. The two parts of each line add up to 100%, so the result always fits into 16 bits. With a mono machine all four lines sound the same.

### Volume

The volume has 21 steps from 100% down to 0%, 5% apart. The steps follow the ear and not the numbers: 50% sounds half as loud as 100%, and for this the samples have to be multiplied by 0.32 and not by 0.5. The factor of a step with p percent is `(p / 100) ^ (log2(10) / 2)`. The exponent, about 1.661, is the one with which half of the percentage is exactly -10 dB. The table `C_VOL_LUT` in `audio_volume.vhd` holds the factors of all 21 steps. `x"8000"` stands for 1.0. The step of 50% has `x"287A"`, which is 0.32 or -10 dB, and the step of 25% has `x"0CCD"`, which is 0.10 or -20 dB. The step of 0% is silent.

`volume_proc` multiplies every sample with the factor. At 100% the samples come out exactly as they went in. No factor is above 1.0, so the volume cannot overflow. The process is clocked, so that Vivado can put each multiplication into a DSP slice, a multiplier that is built into the FPGA.

### The menu lines

Each setting is one *choice*: a group of lines of which exactly one is selected. The demo core has both in one submenu of `config.vhd`. On the left are the lines of `OPTM_ITEMS`, and the comments are their entries in `OPTM_GROUPS`:

```
   " Volume: %s\n"          &    -- OPTM_G_SUBMENU
   " Volume Control\n"      &    -- OPTM_G_TEXT + OPTM_G_HEADLINE
   "\n"                     &    -- OPTM_G_LINE
   " 100%\n"                &    -- OPTM_G_Volume + OPTM_G_STDSEL
   " 95%\n"                 &    -- OPTM_G_Volume
   ...                           -- all steps of 5%
   " 0%\n"                  &    -- OPTM_G_Volume
   "\n"                     &    -- OPTM_G_LINE
   " Full Stereo\n"         &    -- OPTM_G_Stereo + OPTM_G_STDSEL
   " Wide Stereo\n"         &    -- OPTM_G_Stereo
   " Narrow Stereo\n"       &    -- OPTM_G_Stereo
   " Mono\n"                &    -- OPTM_G_Stereo
   "\n"                     &    -- OPTM_G_LINE
   " Back to main menu\n"   &    -- OPTM_G_CLOSE + OPTM_G_SUBMENU
```

`OPTM_G_Volume` and `OPTM_G_Stereo` are the group numbers, and `OPTM_G_STDSEL` marks the default. The Shell puts the selected line of the first choice in the place of `%s`: "Volume: 80%". This needs no code in the firmware. Only for 0% the demo core has its own text, "Volume: Mute", which comes from the callback `SUBMENU_SUMMARY` ([The on-screen menu](menu.md#the-text-behind-s)). While the menu is closed, the keys F13 and F14 go one step down and up: the routine `SC_VOLUME` in `CORE/m2m-rom/shortcut_keys.asm`.

These lines of `mega65.vhd` connect the bits:

```vhdl
subtype  C_MENU_VOLUME            is natural range  87 downto 67;     -- menu: "Volume: %s" > "0%" .. "100%"
subtype  C_MENU_STEREO            is natural range  92 downto 89;     -- menu: "Mono" .. "Full Stereo"
```

```vhdl
         volume_menu_i        => main_osm_control_i(C_MENU_VOLUME),
         stereo_menu_i        => main_osm_control_i(C_MENU_STEREO),
```

The comments have the texts of the two ends, in the order of the numbers. With them, [the menu checker](menu.md#the-menu-checker) finds a range that points to the wrong lines, for example after you have added a line above ([Adding a line, step by step](menu.md#adding-a-line-step-by-step)). "100%" is also a size of the menu, so the line that opens the submenu stands in front of it.

Take `main_osm_control_i` and not `qnice_osm_control_i`, because the entity runs on the clock of the core.

The submenu is high: 21 steps, the four lines of the Stereo Mix, a headline, three separator lines and the line that leads back are 30 lines. `OPTM_DY` in `config.vhd`, the height of the menu, has to be at least as large as the largest view, which is the main menu or one of the submenus. In the demo core this is the submenu of the volume, so `OPTM_DY` is 30. If it is too small, the Shell stops with a fatal error when it starts, or, in a menu with [lines that depend on another item](menu.md#lines-that-depend-on-another-item), when somebody opens the view that is too high. `python3 M2M/tools/check_menu.py`, the menu checker, counts the lines for you and finds this before a build.

There is an upper limit as well: 30 lines and the two of the frame are 32 rows of 16 pixels, so `VGA_DY` in `globals.vhd` has to be at least 512. This is the height behind the scandoubler, which shows each line of a 15 kHz machine twice: a machine with 224 visible lines has 448, enough for 26 lines. If `VGA_DY` is too small, the Shell stops with another fatal error. For such a machine give the Stereo Mix a submenu of its own. Then the volume takes 25 lines, and the main menu grows by one. Or use steps of 10%: connect the even bits of `volume_menu_i` to your 11 lines and the odd bits to `'0'`.

The submenu takes about 380 words of the memory of the menu. If `MENU_HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm` is too small for a menu, everything builds, and the Shell stops when the user opens the menu for the first time. The menu checker finds this before as well, and it says how many words the menu needs. [The on-screen menu](menu.md#things-that-break-easily) has the rule for this size and says what to change together with it.

### Why the decoder is a register

`menu_proc` in `audio_volume.vhd` turns the menu bits of the volume into a number from 20 (100%) to 0. The obvious way is a chain of conditions that ends with "otherwise 100%". The entity does not do this, and you should not do it either when you decode a choice of your own.

The Shell writes the bits of the menu one at a time, from the first line of the menu to the last. If the user goes from 30% to 25%, it clears the bit of 30% and sets the bit of 25% after it. On the way back it sets the bit of 30% first and clears the bit of 25% after it. In addition, every bit crosses into the clock domain of the core on its own. So for a moment the core sees no bit of the group, or two. A decoder that answers "no bit" with 100% can let a sample through at full volume. At 25% this sample is ten times too large, and you hear a click.

So the decoder is a register that keeps its value while no bit is set:

```vhdl
         for i in volume_menu_i'low to volume_menu_i'high loop
            if volume_menu_i(i) = '1' then
               volume <= 20 - i;
            end if;
         end loop;
```

The loop stands behind `if rising_edge(clk_i) then`. If two bits are set, the last assignment in the loop wins, which is the quieter one of the two. So the core only ever uses the old and the new value. The start value of the register is the default of the menu, 20. A second loop does the same for the Stereo Mix.

**This holds for every choice of the menu that the core decodes, not only for the sound.** Ask for each of them what the machine does if the setting is wrong for a moment. A color that is wrong for so short a time does not matter. A chip that is exchanged, a disk drive that is switched off or a machine that is reset is a defect. For those, use a register that keeps its value, as above. The function `selected_line` in `mega65.vhd` does this for any group of lines. [The on-screen menu](menu.md#the-moment-without-a-bit) explains the groups and the way of their bits.

## HDMI and the 3.5 mm jack

You do not have to change anything here to port a core. This section helps to read the code when one of the two outputs is silent or sounds different.

**HDMI.** `digital_pipeline.vhd` takes a sample with every 256th audio clock and gives it to `vga_to_hdmi.vhd`, which hides the sound in the pauses between the picture lines. The format is always the same: two channels, 16 bits, 48,000 samples per second.

The cable has no audio clock. The display rebuilds it from the pixel clock with two numbers, N and CTS, which it gets 1,000 times per second:

```
   sample rate = pixel clock x N / (128 x CTS)
```

N is always 6144, and CTS is the pixel clock in kHz, the field `CLK_KHZ` of the video mode. This gives 48,000 in every mode with a pixel clock of whole kHz.

CTS has to be exact on average. The mode 720p with 59.94 Hz (`C_VIDEO_HDMI_16_9_5994`) has a pixel clock of 74,166 2/3 kHz, and CTS can only be a whole number. With 74167 the display would play 47,999.78 samples per second, but it gets 48,000. About every five seconds it would have one sample too many, and if it drops this sample, you can hear a short click. So a video mode also has the rest as a fraction, in the fields `CTS_FRAC_N` and `CTS_FRAC_D`: 2 and 3 in this mode, 0 and 1 in all others. The process `p_pcm_acr` in `digital_pipeline.vhd` sends 74166 once and 74167 twice, in turns, and this is exact on average. A mode that you add needs the right fraction too, see [Adding a mode](video.md#adding-a-mode).

In DVI mode (`qnice_dvi_o` is `'1'`) the HDMI output sends only the picture. There is no sound on HDMI then, and this is correct: the mode is for displays that cannot handle anything but a picture. In the demo core the user selects it with the menu line "DVI (no sound)".

**The jack on R3 and R3A.** The FPGA makes the analog signal itself. `pcm_to_pdm.vhdl` turns the samples of each channel into a stream of single bits, 12.288 million per second, on the pins `pwm_l_o` and `pwm_r_o`. The higher the sample, the more ones are in the stream. An analog filter on the board makes the average of the stream, and this is the voltage for the headphones. The method is called pulse density modulation, PDM. The board also has an audio chip, SSM2518. The template keeps it switched off.

**The jack on R4 to R6.** These boards have the DAC chip AK4432VT. `M2M/vhdl/controllers/M65/audio.vhd` sends it the samples one bit at a time, with three clocks: 12.288 MHz as the clock of the chip, 3.072 MHz for the bits, and 48 kHz to tell left from right. Each channel has 32 bits, and the sample is in the upper 16 of them. This is the format that the chip expects after power-on, so the template sends it no settings. During a reset of the audio clock domain the chip is switched off.

One difference between the boards can be heard, with "Audio improvements" off. HDMI and the DAC chip take 48,000 samples per second straight from the sound chip of the core, and the false tones described above appear. The converter of R3 looks at the raw samples with every audio clock, so the jack of an R3 does not have them. `analog_pipeline.vhd`, the path of the VGA picture, has audio inputs too. Nothing in it reads them.

## The demo core as a known-good source

The demo core makes a tone, and you can calculate what it has to sound like. Use it before you connect your sound chip: if the demo is right on HDMI and on the jack of your board, the whole path behind the core is right, and every error that comes later is on the core side.

The tone is a sine wave from `M2M/vhdl/democore/democore_audio.vhd`. The ball of the game controls it:

| Ball | Tone |
| --- | --- |
| in the middle, before the game starts | a steady tone of about 443 Hz, close to the A of a tuning fork, equally loud on both sides |
| lower on the screen | higher, up to about 580 Hz |
| higher on the screen | lower, down to about 300 Hz |
| on the left or on the right | louder on this side and softer on the other one |

So one bounce through the picture tests both channels, and whether they are exchanged. The tone is quiet: its largest value is about 5,550 of 32,767, which is 15 dB below the full scale. A core that uses the whole range is much louder. Turn the amplifier down before you change from the demo to your own core.

The tone also helps when your core is in place and you hear nothing. A port usually takes the files of the demo core out of the four Vivado projects and out of `CORE/vhdl/tests/static/files.txt`, so first put `M2M/vhdl/democore/democore_audio.vhd` back into both. [Porting](porting.md#phase-7-the-four-vivado-projects) has a script for the projects. Then instantiate `democore_audio` in `main.vhd` next to your machine and connect it to `audio_left_o` and `audio_right_o`. The frequency of the tone is `freq_i` x clock / 105.4 MHz, so with a clock of 54 MHz it is about half of `freq_i`. A volume of 4096 gives nearly the full scale, and one above 4224 overflows.

## When something sounds wrong

Listen on HDMI and on the jack, and in both positions of "Audio improvements". This tells you in a minute which half of the way to search.

| What you hear | Where to look first |
| --- | --- |
| nothing on both outputs | the volume in the menu, `qnice_audio_mute_o`, then the two outputs of `main.vhd`. A machine that is stopped or in reset is silent as well |
| nothing on HDMI, but the jack works | DVI mode: the menu line "DVI (no sound)", `qnice_dvi_o`. Then the volume and the input of the display |
| nothing on the jack, but HDMI works | the board top and its driver, see the section above. Try the demo core on the same board |
| one side only | both outputs connected in `main.vhd` and `mega65.vhd`? With a mono machine: the same samples on both? Some music for the Amiga or for a C64 with two SIDs really uses one side only |
| loud crackling or a rough noise, also in quiet passages | the conversion to signed samples: `AUDIO_S`, and the value of silence |
| noise in loud passages only | a sum that overflows. Add with 17 bits and cut off |
| too soft on both outputs | the volume in the menu, which comes back after a restart if the core saves its settings. Then the bits that you take from the sound chip. Nothing behind them makes the sound louder |
| dull, bright instruments are too soft | with "Audio improvements" on: `sample_rate` of `i_audio_out`, and the constants in `globals.vhd`. With it off: a filter in the core |
| soft whistling tones that do not belong to the music, on HDMI or on R4 to R6 | false tones. They have to become quieter with "Audio improvements" on |
| a click with every step of the volume | a decoder of your own that falls back to 100%, see [Why the decoder is a register](#why-the-decoder-is-a-register) |
| the volume or the Stereo Mix stays as it is, or other menu lines change it | `volume_menu_i` and `stereo_menu_i` in `mega65.vhd`: line numbers that do not fit the menu, or constants in the place of the menu bits |
| a short click every few seconds, on HDMI only | a video mode that you added, with a pixel clock that is not a whole number of kHz: `CLK_KHZ`, `CTS_FRAC_N` and `CTS_FRAC_D` do not give the clock that the FPGA makes, see the section above. If this is the cause, the click is gone in 720p with 60 Hz |
| one click when "Audio improvements" is switched | the offset of the raw sound. This is normal |
| the right tune in the wrong pitch or at the wrong speed | not the audio path, which never changes the pitch. Look at the clock and the clock enables of the sound chip, see [Clocks and resets](clocks-and-resets.md) |

## Things that break easily

- Samples are signed, and silence is 0. The template cannot see that a core delivers something else, and nothing reports it.
- `audio_left_o` and `audio_right_o` are samples and not a stream of single bits, and a sample has to stay the same for at least 163 ns. The crossing into the audio clock skips shorter values, and single bits that are looked at now and then are noise.
- The audio clock stays at 12.288 MHz. `sample_rate` of `i_audio_out`, `G_AUDIO_CLOCK_RATE` in `framework.vhd` and the driver of the DAC chip belong to this frequency: the clock divided by 256 is 48,000. The suite `audio_out` compares all of them with the clock generator in `clk_m2m.vhd`, but the gate does not run it.
- The `audio_*` constants of `globals.vhd` are one set. Take over all of them from one `sys_top.v`, or none.
- `audio_att` and `audio_mix` stay at zero. They act only while "Audio improvements" is on, and together with the Stereo Mix of the menu the channels would be mixed twice.
- The decoder of a choice is a register that keeps its value while no bit of the group is set. Otherwise every change of the setting passes through the fallback value.
- `C_MENU_VOLUME`, `C_MENU_STEREO` and `C_MENU_IMPROVE_AUDIO` in `mega65.vhd` are positions in the menu. A line that you insert above them moves them, and the volume then reacts to the wrong lines. The menu checker sees it if the comments behind them have the texts of their lines.

## How to test a change

`python3 run_tests.py <name>` in the root of the repository runs a suite, and [Testing](testing.md) explains the runner. `python3 run_tests.py gate` runs all quick suites, but not `audio_out` and `audio_out_mutants`, which take longer. Start these two yourself after a change of the filter stage or of the `audio_*` constants.

| You changed | Run | What it checks |
| --- | --- | --- |
| `audio_out.v`, `iir_filter.v`, the instance `i_audio_out`, `G_AUDIO_CLOCK_RATE`, the `audio_*` constants | `python3 run_tests.py audio_out` | the real stage with the values from your sources: 48,000 new samples per second, the levels of 1, 11 and 15 kHz in the table above, no mirrored tones, the DC blocker, the silent start. It also calculates the audio clock from the clock generator in `clk_m2m.vhd` and compares it with `G_AUDIO_CLOCK_RATE`. Icarus Verilog, one to three minutes |
| the same, at the end of a bigger change | `python3 run_tests.py audio_out_mutants` | whether the bench above finds 21 errors that are built in on purpose. About 45 minutes with one job |
| `cdc_stable.vhd`, the block of the crossing `i_main2audio` | `python3 run_tests.py cdc-stable` | no mix of two values gets through, although each of the 32 bits has a delay of its own. It needs GHDL and takes seconds |
| `audio_volume.vhd` | `python3 run_tests.py audio-volume` | the output in every clock cycle against a model in Python that follows MiSTer's arithmetic: the largest and smallest samples, all steps, and thousands of moves in the menu with no bit or two bits in between. It needs GHDL and takes seconds |
| a video mode, `p_pcm_acr` | `python3 run_tests.py hdmi-audio-clock` | in every HDMI mode, and after each change of the mode, the average of CTS is exactly the pixel clock that the registers of the clock generator make. It needs nvc and takes seconds |
| `main.vhd`, `mega65.vhd` | `python3 run_tests.py core-vhdl board-tops` | types and port maps of the core side, and that `mega65.vhd` and `main.vhd` drive each of their outputs, so a forgotten `audio_right_o` is found. They do not show how it sounds. Less than a minute each |
| the menu lines "Audio improvements" and "DVI (no sound)" | `python3 run_tests.py menu-wiring` | each line switches its port, `qnice_audio_filter_o` or `qnice_dvi_o`, and nothing else. It needs nvc and takes about ten seconds |
| the menu lines for volume and Stereo Mix | `python3 run_tests.py menu-rules menu-wiring` | `menu-rules` is the menu checker: the height of the submenu, the memory of the menu, and whether `C_MENU_VOLUME` and `C_MENU_STEREO` point to their lines. `menu-wiring` goes from each line to each other one and looks at the two registers in `audio_volume.vhd`: they never have a third value in between |
| the keys F13 and F14 | `python3 run_tests.py shortcut-actions demo-menu` | the first one runs the code of the keys at each of the 21 steps, in less than a second. The second one presses the keys while the complete firmware runs, and looks at the message on the screen and at the menu bits, also at both ends of the list. Less than a minute |

`menu-wiring` knows the lines of the volume by the line that opens their submenu, `Volume: %s`, because "100%", "75%" and "50%" are also sizes of the menu. If you give the submenu another name or take larger steps, change the table `MEANING` in `CORE/vhdl/tests/menu_wiring/test_menu_wiring.py`.

If your core has its own `audio_*` constants, the levels of the first suite change and its check `response` fails, while the check `formula` has to pass. Enter your levels in `RESPONSE_DB` in `M2M/vhdl/tests/audio_out/stage.py` and in the table of the `README.md` next to it. The bench prints them.

The conversion in your `main.vhd` has no suite, because it is different in every core. It is worth a small bench: feed it the lowest value, the highest value and silence, and look at the three results. The suite `audio-volume` in `M2M/vhdl/tests/audio_volume/` is a pattern for it: a script calculates the right answers with a model in Python, and a short bench compares them with what comes out.

No suite covers the connection of `i_main2audio`, the switch `select_or_mute_audio`, the samples on their way through HDMI, the driver of the DAC chip or the bit stream of R3. For these, and for the question whether it sounds right, listen on the hardware, on both outputs.

## Where to read next

- [Clocks and resets](clocks-and-resets.md): the audio clock among the other clocks, the blocks for crossings, and what each reset reaches.
- [The on-screen menu](menu.md): choices, submenus, default settings, and the way of a menu bit into the core.
- [Video](video.md): the other half of `av_pipeline.vhd`, with the HDMI modes, DVI, and modes with a pixel clock of their own.
- [Recipes](recipes.md): filters of the machine in the core.
- The files to open first: `CORE/vhdl/main.vhd` and `CORE/vhdl/mega65.vhd` (your side), `M2M/vhdl/audio_volume.vhd` (volume and Stereo Mix), `M2M/vhdl/av_pipeline/av_pipeline.vhd` (the filter stage and the switch), `CORE/vhdl/globals.vhd` (the constants).
