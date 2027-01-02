# Video: from the picture of the machine to HDMI and VGA

Read this chapter when you connect the video output of a machine to the template, when you choose HDMI and VGA modes for your core, or when the picture is wrong and you want to know which part made it wrong. It follows the picture from the core to the two connectors of the MEGA65, says what the core has to deliver, and explains the settings of every stage on the way. If you have a wrong picture in front of you, start with the table in [Which stage made the picture wrong](#which-stage-made-the-picture-wrong).

## A few words first

A machine of the 1980s sends its picture as a stream of pixels, line by line from top to bottom. The complete pattern of lines and pauses is called the *raster*, and one pass from top to bottom is a *frame*. A PAL C64 sends 312 lines per frame and a little more than 50 frames per second, which makes about 15,600 lines per second. This number, the *line rate*, is written as 15.6 kHz.

Between two lines and between two frames the stream carries no picture. This pause is the *blanking*. In the middle of each pause lies a *sync pulse*, the signal that tells the display to start a new line (*horizontal sync*, HS) or a new frame (*vertical sync*, VS). A display needs the sync to find the beginning of a line. The scaler of the template needs the blanking to know which pixels belong to the picture.

```
   one line of the raster

   picture  ################################################
   HBLANK   ________________________________________________------------------
   HS       _____________________________________________________------_______

   "-" is '1' and "_" is '0'. The frame looks the same, with lines in place of pixels.
```

An old television takes 15 kHz. A PC monitor on the VGA connector wants 31 kHz or more, and an HDMI display wants one of a small number of standard modes, for example 1280x720 pixels at exactly 50 frames per second. So the template has to change the picture, and it does this in two different ways at the same time. HDMI modes are named after the number of their visible lines: 720p, 576p and 480p have 720, 576 and 480 of them.

A *clock enable* is a signal that is `'1'` for one cycle of a fast clock and marks the moments that count. A core has one fast clock, and its pixels are marked by an enable. All video signals of this chapter work in this way.

## The picture of the whole

The MEGA65 has a VGA connector and an HDMI connector, and both are active all the time. They get the same picture in two ways:

- **VGA gets the raster of the machine.** The lines go to the connector as they come out of the core. For a PC monitor a *scandoubler* sends each line twice at double speed, which turns 15 kHz into 31 kHz. Nothing stores a whole frame, so the delay is about one line.
- **HDMI gets a new raster.** A *scaler* writes the picture of the core into a memory, the *frame buffer*, and reads it out again with the timing of the HDMI mode that is selected, enlarged to the size of that mode.

```
 CORE/           M2M/vhdl/av_pipeline/av_pipeline.vhd

                 analog_pipeline.vhd: runs on the video clock of the core
 +------+        +-------------+   +---------------+   +------------------+
 |      |     +->| scandoubler |-->| menu          |-->| position, sync   |--> VGA
 |      |     |  | video_mixer |   | video_overlay |   | output registers |
 |      |     |  +-------------+   +---------------+   +------------------+
 | core |-----+
 |      |     |
 |      |     |  digital_pipeline.vhd: from the scaler on it runs on the HDMI pixel clock
 |      |     |  +-------------+   +-----------+   +---------------+   +--------------+
 |      |     +->| zoom window |-->| scaler    |-->| menu          |-->| HDMI encoder |--> HDMI
 +------+        | crop.vhd    |   | ascal.vhd |   | video_overlay |   | vga_to_hdmi  |
                 +-------------+   +-----------+   +---------------+   +--------------+
                                      |   ^
                                      v   |
                             +-----------------------+
                             | frame buffer          |
                             | R3: HyperRAM          |
                             | R4, R5, R6: SDRAM     |
                             +-----------------------+
```

R3 to R6 are the revisions of the board. HyperRAM and SDRAM are memory chips next to the FPGA, see [Memory](memory.md#the-three-memories).

Both paths start from the same signals, and nothing that happens in one path changes the other. This helps when you search for a fault: a picture that is wrong on both connectors is usually wrong in the core already, and a picture that is wrong on one connector is wrong in the path that leads there, or in a signal or a setting that only this path uses.

The two paths have different clocks. The analog path runs on the video clock that the core delivers. The digital path takes the picture in with the video clock and sends it out with the pixel clock of the HDMI mode, which the template makes itself. The frame buffer lies between the two.

The core controls both paths. What never changes while the core runs is a constant in `CORE/vhdl/globals.vhd`:

| Constant | What it decides |
| --- | --- |
| `VGA_DX`, `VGA_DY` | the size of the analog picture after the scandoubler, and with it the size of the area on which the menu is drawn |
| `VGA_LINEDOUBLER` | which of the two scandoublers is built |
| `VGA_STD_SYNC` | the shape of the sync pulses for PC monitors |
| `VGA_ADJUST` | whether the analog picture and its edges can be moved |
| `HDMI_VIEW` | the shape and the size of the picture inside the HDMI frame |
| `HDMI_ZOOM_WINDOWS` | the part of the picture that is left when the user cuts the border away with ["Zoom-in"](#zoom-in-the-part-of-the-picture-that-is-shown) |

What the user can change is an output of `CORE/vhdl/mega65.vhd`, which the core normally connects to a line of the menu:

| Output of the core | Path | What it does |
| --- | --- | --- |
| `qnice_scandoubler_o`, `qnice_retro15kHz_o`, `qnice_csync_o` | VGA | the three VGA modes |
| `qnice_vga_adjust_o` | VGA | position and edges of the picture |
| `qnice_video_mode_o` | HDMI | the HDMI mode |
| `qnice_zoom_crop_o`, `qnice_zoom_window_o` | HDMI | "Zoom-in" on or off, and which of its two windows |
| `qnice_hdmi_view_size_o` | HDMI | one of four sizes of the zoomed picture |
| `qnice_ascal_mode_o`, `qnice_ascal_polyphase_o` | HDMI | the filter of the scaler, if `ASCAL_USAGE` in `config.vhd` is 2. Otherwise the firmware sets it, see [The filters](#the-filters) |
| `qnice_dvi_o` | HDMI | a signal without sound, for displays that do not understand HDMI |
| `qnice_osm_cfg_scaling_o` | both | the size of the menu |

All these outputs belong to the clock of QNICE, the small processor that runs the menu. `av_pipeline.vhd` carries them over into the clocks of the two paths, so you connect a bit of `qnice_osm_control_i` (the state of the menu, one bit per menu line) and nothing else.

## What your core delivers

The core drives the ports `video_*` of the entity `MEGA65_Core` in `CORE/vhdl/mega65.vhd`. Normally they come from `CORE/vhdl/main.vhd`, where the machine is.

| Port | What it is |
| --- | --- |
| `video_clk_o`, `video_rst_o` | the video clock and its reset. All other signals of this table belong to this clock. Most cores use the clock of the machine: `video_clk_o <= main_clk` |
| `video_red_o`, `video_green_o`, `video_blue_o` | the color of the pixel, 8 bits each |
| `video_hs_o`, `video_vs_o` | the two sync signals |
| `video_hblank_o`, `video_vblank_o` | the two blanking signals |
| `video_ce_o` | clock enable: one pulse for each pixel of the machine |
| `video_ce_ovl_o` | clock enable: one pulse for each pixel of the analog output |
| `video_fl_o` | only for a machine with an interlaced picture: which of the two half pictures the core sends. The default is `'0'` |

Sync and blanking are **active high**: a sync signal is `'1'` during the pulse, a blanking signal is `'1'` outside the visible picture. Many machines, and so many MiSTer cores, have sync signals that are active low. The Amiga core turns one of them around: `video_hs_o <= not vid_hsync_n`. You do not have to care about the polarity that a display wants: on HDMI the template sets the one that stands in the record of the mode (`H_POL` and `V_POL`, see [Adding a mode](#adding-a-mode)), and on VGA the [sync reshaper](#wrong-colors-on-a-pc-monitor-the-sync-pulses) can do it.

### The two clock enables

This is the point that costs a first-time porter a day, so take the time for it.

**`video_ce_o` marks the pixels of the machine.** The C64 has a clock of 31.5 MHz, and a pixel of its video chip lasts four cycles. So `video_ce_o` is `'1'` in every fourth cycle. The scaler, the scandoubler and the counters that measure the picture take a pixel at each pulse. If the enable is twice as fast as the pixels, the scaler stores every pixel twice, and everything that counts pixels counts double. HDMI still shows the same picture, as long as the doubled number of columns fits: the 382 columns that the C64 core shows become 764, and this fits in 720p, but in the modes with 720 columns the right edge is cut off.

**`video_ce_ovl_o` marks the pixels of the analog output, after the scandoubler.** "ovl" stands for *overlay*, the stage that draws the menu over the picture. This stage counts the pixels of a line with `video_ce_ovl_o` to find out where the menu begins, and it also passes the colors and the sync signals on at these pulses. So the enable decides two things: how wide the menu appears on VGA, and at which moments the picture is sampled again. It has to fit `VGA_DX`: between the beginning and the end of a visible line there have to be about `VGA_DX` pulses, and not fewer (4 are forgiven).

**How to calculate it.** Count the cycles of the video clock in the visible part of a line of the machine and divide them by `VGA_DX`. The result is the distance between two pulses in the 15 kHz modes. In the mode `Standard` a line lasts half as long, so there the distance is half of it. If the result is not a whole number, round it down. Then there are a few pulses too many, and the menu is a little smaller than it could be. With too few pulses the template would take the output for too small. If rounding costs too much, choose another `VGA_DX`: a machine with 320 pixels of 8 cycles has 2,560 cycles, and with `VGA_DX` at 640 the distances are 4 and 2.

| Core | Visible part of a line | `VGA_DX` | Distance at 15 kHz | Distance in `Standard` |
| --- | --- | --- | --- | --- |
| Demo core | 720 pixels of 4 cycles: 2,880 cycles | 720 | 4 | 2 |
| C64 | 382 pixels of 4 cycles: 1,528 cycles | 720 | 2.1, rounded to 2 | 1 |
| Game Boy | 256 pixels of 10 cycles: 2,560 cycles | 512 | 5 | 2.5: two pulses in every five cycles |

If the distance in `Standard` is 1, one line is enough. This is the one of the Amiga core, which has the same two distances as the C64 core:

```vhdl
video_ce_ovl_o <= '1' when video_retro15khz_i = '0' else vid_ce_ovl_half;
```

`vid_ce_ovl_half` is a register that changes in every clock cycle, so it is `'1'` in every second one. For the C64 this gives the same number of pulses in both modes:

| VGA mode | What a line on the connector is | Enable | Pulses per visible line |
| --- | --- | --- | --- |
| Standard, 31 kHz | half as long, because each line is sent twice: 764 cycles | every cycle | 764 |
| 15 kHz | the line of the machine: 1,528 cycles | every second cycle | 764 |

`VGA_DX` of the C64 core is 720, so the menu, which is 720 pixels wide at most, fits into the line in both modes. `main.vhd` needs the VGA mode for this, as an input of its own. In the template and in the three cores it is called `video_retro15khz_i`, and it comes from the two 15 kHz lines of the menu in `main_osm_control_i`, the copy of the menu state that belongs to the clock of the core.

`VGA_DX` and `VGA_DY` follow the same idea: they are the size of the picture on the analog output **after** the doubling of the lines. `VGA_DY` is twice the number of visible lines of the machine. The demo core shows 288 lines and has `VGA_DY` 576, the C64 core shows 270 and has 540, the Game Boy core shows 224 and has 448. `VGA_DX` may be a little smaller than the number of pulses, as in the C64 core. If a machine switches between several sizes, take the largest one.

**When the distance is larger than 1.** The enable also has to hit the pixels of the scandoubler always at the same place. The scandoubler starts its output lines at the end of the horizontal blanking and then counts clock cycles. An enable that is `'1'` in every cycle cannot miss anything. As soon as the distance in `Standard` is larger than 1, the enable has gaps, and it matters where they are. The rule: the length of a line on the output has to be a multiple of the distance. The demo core is the simple case. Its distances are 4 and 2, and it derives the enable from the one of its pixels, `video_ce`, which is `'1'` in every fourth cycle:

```vhdl
video_ce_ovl_o <= video_ce when video_retro15khz_i = '1' else video_ce or video_ce_d(1);
```

`video_ce_d(1)` is `video_ce` two cycles later, so in `Standard` there is a pulse in every second cycle. A line on the output has 1,728 cycles, a multiple of 2, so the enable hits each line at the same place.

The Game Boy core has a video clock of 67 MHz and ten cycles per pixel, and there this way is wrong: a line on the output is 2,128 cycles long, which is not a multiple of ten, so from line to line the enable hits the pixels at another place. The picture shows a comb pattern, the distance between two sync pulses jumps by 40 ns, and monitors lose the signal. The solution is a counter of its own that starts again at the same edge as the scandoubler: `p_ce_ovl` in [`gbc4mega65: CORE/vhdl/main.vhd`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/CORE/vhdl/main.vhd), with a long comment.

If the picture of a machine has 31 kHz by itself, nothing is doubled, and both enables are the same signal.

### Blanking

The scaler finds the picture by looking at the blanking: every pixel at which both blanking signals are `'0'` belongs to it. The output for VGA switches the colors to black during the blanking, because the *VDAC*, the chip that makes the analog voltages, needs black there. So the blanking has to be right to the pixel. Blanking that ends too early shows garbage at the edge, and HDMI makes the whole picture a little smaller to make room for it.

Three rules:

- Both signals are regular. The first visible pixel of each line comes at the same distance from the horizontal sync.
- The number of visible pixels and lines is what HDMI enlarges. If the machine has a wide border, show a part of it and blank the rest. The C64 core shows 382 x 270 of the pixels that the machine makes, with the screen of 320 x 200 in the middle.
- A line may have up to 1,322 visible pixels on its way into the scaler. The scaler moves a line in at most 31 blocks of 128 bytes, with 3 bytes per pixel (`i_hburst` in `ascal.vhd`). With more pixels the picture on HDMI is garbled.

Some MiSTer cores of old computers deliver only sync signals. [Recipes](recipes.md#a-blanking-generator-for-a-core-that-has-only-sync) shows how the C64 core makes the blanking itself. A handheld machine has not even a raster: the Game Boy sends pixels to an LCD. Its core writes them into a small memory and reads them out with a raster that it makes itself, 256 x 224 visible pixels with the 160 x 144 pixels of the LCD in the middle. The black border has a purpose: 160 x 144 pixels, doubled, would have room for a menu of 20 x 18 characters only.

### An interlaced picture

*Interlace* is a trick of television to show twice as many lines with the same line rate. The machine sends one *field* with the lines 0, 2, 4 and so on, and then a second field with the lines 1, 3, 5. A tube draws the second field into the gaps of the first one, and the eye sees one picture. The Amiga can do this, most other machines cannot.

Such a core tells the template with `video_fl_o` which field it is sending: `'0'` for the lines 0, 2, 4 and `'1'` for the lines 1, 3, 5. In MiSTer cores this signal is called `VGA_F1`. It changes in the vertical blanking between two fields. The scaler notices that the signal changes and puts the lines of both fields together in the frame buffer. HDMI then shows a steady picture with all lines. When the signal has been still for three fields, the scaler goes back to normal pictures. So a machine that can do both keeps the signal still while its picture is not interlaced. There is nothing to switch on, and for a core that leaves `video_fl_o` at `'0'` nothing changes. `VGA_DY` has to count the lines of both fields, because the frame buffer gets its size from it.

If the picture on HDMI has fewer lines than both fields together, there is no room for all of them. The scaler then shows the fields one after the other, and the picture flickers again. This happens with 576 interlaced lines in the HDMI modes with 480 lines, and also in the mode for 5:4 displays with 50 Hz, where the picture has 540 lines. In the mode for 5:4 displays with 59.94 Hz it has 450 lines, too few for the 480 interlaced lines of an NTSC machine (see [The shape of the picture](#the-shape-of-the-picture)). Things that move show a comb at their edges, because the two fields come from two moments.

On VGA nobody puts the fields together. In the 15 kHz modes the tube does it. In the mode Standard each field is doubled on its own, so an interlaced picture flickers there.

### What the template measures

The template measures the picture that it gets and writes the result to the serial console, about 2.5 seconds after the machine has started. If the core shows a welcome screen, as the demo core does, this is about 2.5 seconds after the user has pressed Space. If the core first mounts a [remembered file](menu.md#files-that-the-core-remembers), the report can come later. This is the fastest way to find out whether the signals above are right. The text begins with `Core's visible area in pixels:` and has the size as the scaler sees it (`ASCAL:`) and as separate counters see it (`M2M:`), then the lengths of the sync pulses and of the pauses before and after them, the line rate, the frame rate and the pixel rate.

Compare the numbers with what you expect from the machine. The frame rate is the line rate, which is counted at the horizontal sync, divided by the number of lines from the end of one vertical blanking to the end of the next. So half the frame rate that you expect means that every second vertical blanking is missing. If the line rate is half as high as well, every second horizontal sync is missing. Twice the pixel rate means that `video_ce_o` is too fast. The line `Warning: ASCAL and M2M measurements diverge.` means that the two measurements are not equal, for example because ["Zoom-in"](#zoom-in-the-part-of-the-picture-that-is-shown) is switched on (the scaler sees the part that is left) or because the size changes from frame to frame. [Debugging](debugging.md) says how to connect the console.

## VGA: the analog path

`M2M/vhdl/av_pipeline/analog_pipeline.vhd` contains the whole path. It runs on the video clock of the core, and it never changes the frame rate: what the machine sends is what the monitor gets.

### Three modes

A user of the VGA connector has a PC monitor or an old tube. So the demo core and all three cores offer the same three lines in the menu:

| Menu line | `qnice_scandoubler_o` | `qnice_retro15kHz_o` | `qnice_csync_o` | On the connector |
| --- | --- | --- | --- | --- |
| `Standard` | `'1'` | `'0'` | `'0'` | 31 kHz for a PC monitor. HS on pin 13, VS on pin 14 |
| `15 kHz with HS/VS` | `'0'` | `'1'` | `'0'` | the raster of the machine, for a tube with separate sync inputs. HS on pin 13, VS on pin 14 |
| `15 kHz with CSYNC` | `'0'` | `'1'` | `'1'` | the raster of the machine, for SCART televisions. *Composite sync*, both sync signals in one, on pin 13, and pin 14 is always `'1'` |

The three signals are independent, and the template does not check the combination. `qnice_retro15kHz_o` does not switch the line rate, the scandoubler does that. It tells the menu stage that a line of the picture stands for two lines of the menu. In `mega65.vhd` the three rows are the table `C_VGA_MODES`, and the function `selected_line` finds the row that the user has selected ([The on-screen menu](menu.md#which-vector-to-read)).

Tell your users three things. The help page `HELP_3` in `config.vhd` has an example for the first two.

- A tube of the 1980s must never get the mode `Standard`: 31 kHz can damage it.
- After each power-on VGA starts in the mode `Standard`, whatever the user has saved, because the firmware reads the settings from the SD card about two seconds later. Without the card, or with a settings file of another size, it stays like this. So a tube is switched on last.
- A normal PC monitor cannot show the 15 kHz modes, not even the menu, so somebody who has chosen one by mistake needs HDMI to go back.

### The scandoubler

The scandoubler stores a line of the core and sends it twice in the time of one line. `VGA_LINEDOUBLER` in `CORE/vhdl/globals.vhd` selects one of two:

| | Plain line doubler (`true`, the default) | MiSTer's Hq2x (`false`) |
| --- | --- | --- |
| Video clock | at least 2 cycles per pixel | at least 4 cycles per pixel |
| Visible pixels in a line | at most 1,023 | at most 768 |
| Memory | LUTs, the small memory cells of the logic | five to eight block RAMs, the large memory cells of the FPGA (see [Memory](memory.md)) |
| What it can do in addition | nothing | a filter that smooths edges. It is switched off (`hq2x => '0'` in `analog_pipeline.vhd`). A core that wants it changes this line as well |

As long as the filter is off, both show the same picture if the clock is fast enough for them. The difference matters for a machine with fast pixels. The Amiga has a clock of 28.4 MHz, and in its high resolution a pixel takes two cycles. Hq2x takes only every second pixel then and shows it twice. The sign of this fault is that every second column is missing in the mode `Standard`, while HDMI and the 15 kHz modes are perfect, because they do not use the scandoubler.

The plain line doubler has a rule of its own: `video_ce_o` has to be regular, and it must not stop during the vertical blanking, because the doubler measures the length of a pixel there. A core that cannot keep this rule sets `VGA_LINEDOUBLER` to `false`.

The scandoubler is a part of MiSTer's `video_mixer.sv`, which can also correct the gamma curve of the picture. The template does not use this: the parameter `GAMMA` keeps its default 0, `analog_pipeline.vhd` leaves the port `gamma_bus` open, and the file `gamma_corr.sv` is in none of the Vivado projects.

### Wrong colors on a PC monitor: the sync pulses

A PC monitor has to guess what kind of signal it gets, and it looks at the width and the direction of the sync pulses for this. The pulses of an old machine have some other width. Then a monitor can take the signal for television video with 480 lines: it treats the colors as television colors, or it cuts off the edges. The Game Boy core had a pink picture on one monitor for this reason, although every color on the connector was right.

The cure is the *sync reshaper*. It gives the pulses the width and the direction that belong to a PC mode, and it moves neither the picture nor the beginning of a pulse. It works in the mode `Standard` only. This is how the Game Boy core switches it on in `globals.vhd`:

```vhdl
constant VGA_STD_SYNC         : vga_sync_reshaper_cfg_t :=
   make_vga_sync_reshaper_cfg(C_VGA_SYNC_DMT_640X480_60, VIDEO_CLK_SPEED);
```

The first value is the PC mode whose pulses are copied, here 640x480 at 60 Hz: 96 pixels at 25.175 MHz, which is 3.8 microseconds, two lines for the vertical pulse, and both active low. The function converts the time into cycles of the clock that you give it. This has to be the frequency of `video_clk_o`. In a core that uses the clock of the machine for the video, this is `CORE_CLK_SPEED`. There are presets for 800x600 and 1024x768 as well (`C_VGA_SYNC_DMT_800X600_60`, `C_VGA_SYNC_DMT_1024X768_60`), and the default `C_VGA_SYNC_RESHAPER_OFF` leaves the pulses as they are.

Remember the symptom, because it looks like a fault in the colors: wrong colors or no picture in `Standard`, but a correct picture at 15 kHz and on HDMI. Try the reshaper before you search anywhere else. Take the preset whose number of lines is closest to your picture.

### The position of the picture

On a tube the picture of a machine can sit too far to one side, or it can show more of the border than the user wants. With `VGA_ADJUST` at `true` the template builds two small blocks that correct this, and the core gives them six numbers in the record `qnice_vga_adjust_o`:

| Field | What it moves | Unit |
| --- | --- | --- |
| `POS_X`, `POS_Y` | the whole picture together with the menu, positive is right and down | two cycles of the video clock, one line of the core |
| `EDGE_LEFT`, `EDGE_RIGHT`, `EDGE_TOP`, `EDGE_BOTTOM` | one edge of the visible part, positive is right and down. More or less of the picture is shown. The picture itself stays where it is, or moves by one pixel at most | one cycle of the video clock, one line |

The position works by moving the sync pulses against the picture (`analog_positioner.vhd`), the edges by making a new blanking in front of the scandoubler (`analog_overscan.vhd`). HDMI does not notice any of this. A flat monitor that finds the position of the picture by itself can cancel the movement again.

Both blocks know their limits, so no value can make the screen black:

- To the side, the position stops when 8 cycles of black are left between the sync pulse and the picture, and after an eighth of a line at the latest.
- Up and down, it stops after 64 lines. If the value is larger than the blanking next to the vertical sync, the pulse lies on the first or the last lines of the picture, and the monitor does not show these lines.
- An edge that moves outwards stops before the sync pulses as well, because a monitor takes its black level beside them: 8 cycles from the horizontal pulse, one line before the vertical one and two lines behind it, all counted in the raster of the core. The right edge stops earlier, because the picture can reach the connector later than the pulse: by three pixels and 9 cycles in `Standard`, by one pixel at 15 kHz. If the pixels of a line have different lengths, the longest one counts.
- At 15 kHz the black behind the horizontal pulse can be shorter than these 8 cycles, because the pulse and the picture change there only when the next pixel comes. With the left edge at its limit it can lose almost the length of one pixel, and in a core with more than 8 cycles per pixel nothing may be left of it. No color gets into the pulse, but a tube can take a wrong black level. So let the values that your core offers for the left edge end one pixel before the limit.
- If the edges would hide more than half of the columns, neither the left nor the right one moves, because then the user could not see the menu any more. The same holds for the lines and the other two edges.

The picture of the machine has to be regular for this:

- The new blanking is made from the measured values of the picture before, so every picture has the same number of lines. The two fields of an interlaced picture may differ, the field flag `video_fl_o` tells them apart.
- The edges need the horizontal blanking in every line, also between two pictures, and at most 4,094 cycles of the video clock from the end of one horizontal sync pulse to the start of the next. Otherwise they stay where they are.
- The position needs lines of at most 4,000 cycles on the connector. At 15 kHz that is a video clock of 62 MHz. In `Standard` the lines on the connector are half as long, and the length of the whole picture is the limit: at most 2,097,152 cycles from one vertical pulse to the next, which is a video clock of 104 MHz at 50 Hz. Above these limits the picture stays where it is. The Game Boy core has 4,256 cycles in a line, and 320 of them are the sync pulse. With such a line the edges work in all modes, and the position only in `Standard`.
- In the mode `Standard`, the position also needs lines that all have the same, even number of cycles. Otherwise the picture stays where it is.
- The pixels of a line may have different lengths. Only the plain line doubler needs a regular `video_ce_o`, with or without the edges, see [The scandoubler](#the-scandoubler).

`EDGE_LEFT` needs some care in the mode `Standard`, because the scandoubler starts its lines at this edge and works in whole pixels:

- Move it by whole pixels, for example by 4, 8 or -12 cycles in a core with four cycles per pixel. With other values the whole picture can move by one pixel.
- A new value moves the horizontal sync once. This lasts about two lines and happens during the vertical sync, where nothing is visible. After a large step one of these pulses can be much longer than the others, and one can be missing.
- If the position is not zero, the picture jumps with every new value. For about seven pictures, less than a fifth of a second, it is where it would be without the position. If it is moved up or down, two vertical pulses can also follow each other within a few lines at this moment. A user who moves the edge step by step sees the jump with every step.

The other three edges do none of this, and at 15 kHz the left one does not either.

Keep the order at the end of `analog_pipeline.vhd`: menu, position, sync reshaper. The block for the position needs sync pulses that are active high, and the reshaper can turn them around.

The position is in use in the Amiga core. The edges are only simulated, with many rasters and with the real scandoubler behind them. Nobody has seen them on a monitor.

The values can come from lines of the menu or be constants. The Amiga core reads them from a file on the SD card and has one set for each of its screen modes, see [Recipes](recipes.md#a-picture-that-the-user-can-move-and-crop). With `VGA_ADJUST` at `false`, the default, the logic is not built and the values do nothing.

### The last step to the VGA pins

Colors and sync signals leave the FPGA from registers that work on the falling edge of the video clock (the block `VGA_OUT_PHASE_SHIFTED`). The VDAC takes them at the rising edge, half a cycle later, when they are stable. A placement rule in the constraint files of the boards keeps these registers next to the pins. If you change this block, keep its name, or the rule finds nothing.

## HDMI: the digital path

The files of this path are `crop.vhd` and `digital_pipeline.vhd` in `M2M/vhdl/av_pipeline/`. The stages come in the order of the picture.

### "Zoom-in": the part of the picture that is shown

A machine with a wide border wastes space on a wide display. While `qnice_zoom_crop_o` is `'1'`, HDMI shows only a window of the picture, enlarged. The window is a constant in `CORE/vhdl/globals.vhd`:

```vhdl
constant HDMI_ZOOM_WINDOWS    : zoom_windows_t := (
   0 => (LEFT => 0, TOP => 72, WIDTH => 720, HEIGHT => 216),
   1 => (LEFT => 0, TOP => 72, WIDTH => 720, HEIGHT => 216));
```

`LEFT` and `TOP` say how many pixels and lines are cut off, `WIDTH` and `HEIGHT` how many are left. They count the pixels of the machine (`video_ce_o`), before any doubling. **These numbers belong to the demo core**, so every other core has to replace them. The demo has a picture of 720 x 288 pixels for a display of 4:3. If 216 of its 288 lines are left, the window has the shape of 16:9, because 288 x (4/3) / (16/9) is 216. So it fills a wide display, and nothing gets another shape. All 72 lines are cut off at the top, because the paddle of the game is at the bottom.

There are two windows because a machine can have its picture at another place in NTSC than in PAL. `qnice_zoom_window_o` selects one. A core with one window writes the same numbers twice, and then the switch is not built. Three examples from the cores:

| Core | `LEFT` | `TOP` | `WIDTH` | `HEIGHT` |
| --- | --- | --- | --- | --- |
| C64 in PAL, 320 x 200 pixels of screen with 14 pixels of border at the sides and 4 lines above and below | 19 | 31 | 348 | 208 |
| C64 in NTSC | 30 | 22 | 348 | 208 |
| Game Boy, the 160 x 144 pixels of the LCD without the border | 48 | 41 | 160 | 144 |

Mind the 41. The Game Boy core has 40 lines of border above the LCD. The counter for the lines starts at 1 and not at 0 if the core ends the vertical blanking earlier than the horizontal blanking of the first line, and then `TOP` has to be one more. Both orders exist. If you are not sure, compare the first line on the screen with the picture without zoom.

`crop.vhd` cuts nothing itself. It raises the two blanking signals outside the window. The scaler finds the picture by the blanking, so it sees a smaller one and enlarges it more. After switching, the scaler needs two or three frames to measure the new size, and these frames look wrong for a moment.

### The scaler and its frame buffer

`ascal.vhd` is the scaler of MiSTer, made by TEMLIB. It has two halves that work at the same time:

- **The writing side** runs on the video clock. It measures the picture by its blanking, packs the pixels of each line, three bytes per pixel, and writes them into the frame buffer in blocks of 128 bytes.
- **The reading side** runs on the pixel clock of HDMI. It makes the lines and the sync signals of the HDMI mode. Shortly before it needs a line it reads the lines of the machine around it, and calculates each pixel from up to four pixels in each direction. Inside a rectangle it shows the enlarged picture, outside of it black.

The frame buffer holds **one** frame, and both sides work in it at the same time: HDMI reads a line soon after the machine has written it. This is why the picture on HDMI can be as little as one to three milliseconds behind the VGA picture. The price is that both sides have to run at the same speed. The section [A frame rate that does not fit](#a-frame-rate-that-does-not-fit) is about this.

The size of the frame buffer is `VGA_DX` times `VGA_DY` times 3 bytes, rounded up to the next power of two. It has another place on the boards:

| Board | Frame buffer | Who else uses this memory |
| --- | --- | --- |
| R3, R3A | HyperRAM, from address 0 | the core and QNICE |
| R4, R5, R6 | SDRAM | nobody |

On R3 a large picture can grow into the memory of the core, because the rounding can double the size. An assertion in `CORE/vhdl/mega65.vhd` stops the build then, and the suites `core-vhdl` and `framebuffer_budget` find the mistake without Vivado. [Memory](memory.md#the-frame-buffer-of-the-hdmi-scaler) has the numbers.

Four things about the scaler that a core has to know:

- It only enlarges. The part for shrinking is not built (`DOWNSCALE => false`), so columns and lines that do not fit get lost: lines are left out all over the picture, columns are cut off at the right edge, and some of the other columns come twice. The picture of the machine must not have more columns or lines than the rectangle in which HDMI shows it. A machine with 576 lines does not fit into the modes with 480 lines.
- A line has at most 1,322 visible pixels, see [Blanking](#blanking). `IHRES` in `digital_pipeline.vhd` is 1,024 and no limit for this: it only sizes a buffer of the part that is not built.
- `qnice_ascal_triplebuf_o` stays at `'0'`. With three frame buffers the reading side would always take the last complete frame. This costs one to two frames of delay and three times the memory, and the measurement for flicker-free, which expects one frame buffer, would give wrong results.
- Do not change `ascal.vhd` without need. It is a file of about 2,900 lines from another project, and its settings come from the outside, from the instance `i_ascal` in `digital_pipeline.vhd`. If you replace it with a newer version from MiSTer, two repairs have to survive: the reset of the write request (see [Resets and the picture](#resets-and-the-picture)) and the attributes `ram_style` that keep the two buffers `i_dpram` and `o_dpram` in LUTs.

### The filters

The scale factor is almost never a whole number. In 720p the 382 columns of the C64 become 960, which is 2.51 times. If each pixel were repeated, some would be two columns wide and others three. The filter decides what happens instead. The scaler has four built-in filters and a fifth mode that works with tables. The template offers eight filters, three of the built-in ones and five with tables:

| Filter | Name in the firmware | Mode of the scaler | Horizontal table | Vertical table |
| --- | --- | --- | --- | --- |
| No Filter | `M2M$FLT_NONE` | `M2M$ASCAL_NEAREST` | | |
| Sharp Bilinear | `M2M$FLT_SHARP` | `M2M$ASCAL_SBILINEAR` | | |
| Bicubic | `M2M$FLT_BICUBIC` | `M2M$ASCAL_BICUBIC` | | |
| Smooth | `M2M$FLT_SMOOTH` | `M2M$ASCAL_POLYPHASE` | `GS_Sharpness_050` | the same |
| Lanczos (default) | `M2M$FLT_LANCZOS` | `M2M$ASCAL_POLYPHASE` | `lanczos2_12` | the same |
| Scanlines | `M2M$FLT_SCANLINES` | `M2M$ASCAL_POLYPHASE` | `lanczos2_12` | `Scan_Br_110_80` |
| CRT (S-Video) | `M2M$FLT_SVIDEO` | `M2M$ASCAL_POLYPHASE` | `CRT_Sim_SVideo_H` | `Scan_Br_110_80` |
| CRT (Composite) | `M2M$FLT_COMPOSITE` | `M2M$ASCAL_POLYPHASE` | `CRT_Sim_Composite_H` | `Scan_Br_110_80` |

No Filter repeats pixels, with the uneven widths of the example. Scanlines looks like a tube with dark lines between the lines of the picture, and the two CRT filters add the horizontal blur of an old video cable.

**How a table works.** An output pixel usually lies somewhere between two pixels of the machine. A *polyphase filter* takes the four pixels around it, multiplies each with a weight and adds them up. Which weights it takes depends on the place between the two pixels, in 64 steps:

```
   pixels of the machine   p0          p1          p2          p3
                           |-----------|----x------|-----------|
                                            ^
                           the output pixel lies 0.4 of the way from p1 to p2: step 25 of 64

   result = (c0 x p0 + c1 x p1 + c2 x p2 + c3 x p3) / 256        c0..c3 = row 25 of the table
```

So a table has 64 rows of four numbers, 256 words, and there is one table for each direction. A weight of 256 means 1. If the four weights of a row add up to 256, the brightness stays the same. The vertical table of Scanlines has rows with a smaller sum halfway between two lines, and there the picture gets darker. The sources of the tables are the filter files of MiSTer. `M2M/video_filters/convert.py` turns such a text file into a table for the firmware, and `M2M/video_filters/README.md` explains the conversion and says what each table of the folder does.

The two CRT filters use the vertical table of Scanlines and not the one that MiSTer has for them. MiSTer's table expects a correction of the brightness behind it that the template does not have, and the picture would be much too dark.

**Where the tables are.** The firmware only copies a table and never executes it, so the tables do not take room in its ROM. They have a block RAM of their own, `i_vfilters` in `M2M/vhdl/qnice_wrapper.vhd`, which QNICE reads as the device `0x0008` (`M2M$VFILTERS`). It has eight *slots* of 256 words. The first five hold the tables of the eight filters, and the other three are free for your core. `CORE/m2m-rom/make_rom.sh` writes the contents into the file `video_filters.rom`, together with the firmware.

**Who sets the filter.** This is the constant `ASCAL_USAGE` in `CORE/vhdl/config.vhd`:

| Value | Meaning |
| --- | --- |
| 0 | the firmware sets the mode `ASCAL_MODE` of the same file once, when it starts |
| 1 | the firmware leaves the mode alone, and the code of your core sets it. A menu of filters needs this value, so the demo core has it |
| 2 | the core sets the mode with `qnice_ascal_mode_o` and `qnice_ascal_polyphase_o`, all the time. The firmware cannot change it |

The mode is one half of a filter, the tables are the other one. In every case the firmware loads one pair of tables by itself when it starts (`LOAD_ASCAL_FLT` in `M2M/rom/filters.asm`): `lanczos2_12` and `Scan_Br_110_80`, the pair of Scanlines. So a core with the value 2 can offer the built-in filters and Scanlines without any code in the firmware: a menu line that is connected to `qnice_ascal_polyphase_o` switches between No Filter and Scanlines.

**A menu of filters.** For the complete choice the firmware has two routines in `M2M/rom/filters.asm`:

| Routine | Input | What it does |
| --- | --- | --- |
| `M2M$SET_FILTER` | `R8` number of a filter, `M2M$FLT_...` | copies the tables of the filter into the scaler, if it has some, and then sets the mode. In this order the scaler never shows the new mode with the old tables. A number that does not exist counts as Lanczos |
| `M2M$SET_FLT_MENU` | `R8` address of a list | looks for the selected line of the menu and calls `M2M$SET_FILTER` with its filter. If no line of the list is selected, it takes Lanczos |

The new filter is visible at once, and the machine keeps running. The demo core offers all eight filters in the submenu "Filter", which is a part of its HDMI menu. These are the places that belong together:

1. `ASCAL_USAGE` in `config.vhd` is 1. The two outputs `qnice_ascal_mode_o` and `qnice_ascal_polyphase_o` of `mega65.vhd` have no effect then. With another value, every line of the menu gives the same picture, and [the menu checker](menu.md#the-menu-checker) reports it as a mistake.
2. The submenu in `config.vhd` has one line for each filter. All eight lines are one group, `OPTM_G_Filter`, and the line of Lanczos has `OPTM_G_STDSEL`. The line that opens the submenu is `" Filter: %s\n"`, so it shows the selected one.
3. Each line has a constant `C_MENU_FLT_...` in `mega65.vhd`. No VHDL uses them: `make_rom.sh` hands them to the firmware under the names `OSM_FLT_...`.
4. A list in `CORE/m2m-rom/m2m-rom.asm` says which line is which filter:

   ```
   HDMI_FILTERS    .DW     OSM_FLT_NONE,      M2M$FLT_NONE
                   .DW     OSM_FLT_SHARP,     M2M$FLT_SHARP
                   .DW     OSM_FLT_BICUBIC,   M2M$FLT_BICUBIC
                   .DW     OSM_FLT_SMOOTH,    M2M$FLT_SMOOTH
                   .DW     OSM_FLT_LANCZOS,   M2M$FLT_LANCZOS
                   .DW     OSM_FLT_SCANLINES, M2M$FLT_SCANLINES
                   .DW     OSM_FLT_SVIDEO,    M2M$FLT_SVIDEO
                   .DW     OSM_FLT_COMPOSITE, M2M$FLT_COMPOSITE
                   .DW     M2M$FLT_END
   ```

5. The firmware uses the list at two moments, in two callbacks of the same file. (A *callback* is a routine that the firmware calls at a fixed moment and that the core can fill, see [The firmware](firmware.md#the-callbacks-of-the-core).) In `PREP_START` the settings have been read from the SD card:

   ```
                   MOVE    HDMI_FILTERS, R8        ; the filter from the settings
                   RSUB    M2M$SET_FLT_MENU, 1
   ```

   In `OSM_SEL_POST` the user has selected another line:

   ```
                   CMP     OPTM_G_Filter, R8       ; another filter for HDMI?
                   RBRA    _OSM_POST_OK, !Z
                   MOVE    HDMI_FILTERS, R8        ; its line is selected already
                   RSUB    M2M$SET_FLT_MENU, 1
   ```

Your core can leave filters out. Then the line goes with its constant and its row in the list. The lines behind it move, see [Adding a line, step by step](menu.md#adding-a-line-step-by-step).

**A table of your own.** `convert.py` makes it from a filter file of MiSTer. Write the `.asm` file into the list `CORE_FILTERS` in `CORE/m2m-rom/make_rom.sh`, with its path as seen from this folder:

```
CORE_FILTERS=(../../M2M/video_filters/SharpBilinear_080.asm)
```

The first table of the list gets the slot `M2M$VF_CORE`, and the next two get the numbers behind it. `M2M$LOAD_POLYPHASE` in `M2M/rom/tools.asm` loads a pair into the scaler: `R8` is the horizontal table and `R9` the vertical one, each as the number of a slot (`M2M$VF_...`). It also takes the address of a table that you have included in `m2m-rom.asm`, which costs 256 words of the firmware ROM. The routine does not change the mode, so write `M2M$ASCAL_POLYPHASE` into the register `M2M$ASCAL_MODE` afterwards. A slot without a table contains zeros, and with it the picture is black.

To make your pair a ninth filter of the menu, add a number for it and a row to the list `_M2M$FLT_TAB` in `filters.asm`, and change the comparison at the start of `M2M$SET_FILTER`: it sends every number behind the last filter to the default. The order of the slots is written down twice, in the constants `M2M$VF_...` of `filters.asm` and in `M2M/tools/make_filter_rom.sh`. Change both together.

### The shape of the picture

The scaler can stretch the picture to any rectangle. Which rectangle is right is not a question of pixels but of shapes, for two reasons. The pixels of old machines are almost never square: the C64 core shows 382 x 270 pixels, and this picture is 4 units wide and 3 units high on a television, so a pixel is a little narrower than it is high (0.94 to 1). And the pixels of some HDMI modes are not square either: 720x576 and 720x480 are two pixel grids of different height, and a television shows both as 4:3.

So you give the template a shape, and it calculates the rectangle for each HDMI mode. The constant is `HDMI_VIEW` in `CORE/vhdl/globals.vhd`. It has one shape for the normal picture and one for the zoomed picture, and sizes for the zoomed one. This is the constant of the demo core:

```vhdl
constant HDMI_VIEW            : hdmi_view_cfg_t :=
   make_hdmi_view_cfg(
      C_HDMI_FIT_4_3,
      C_HDMI_FIT_16_9,
      (0 => C_HDMI_SCALE_FULL,
       1 => make_hdmi_scale(9, 10),
       2 => make_hdmi_scale(4, 5),
       3 => C_HDMI_SCALE_FULL));
```

The first two values are the shapes:

| Shape | What HDMI shows |
| --- | --- |
| `C_HDMI_FIT_4_3`, `_5_4`, `_8_7`, `_10_9`, `_16_9`, `_1_1`, or `make_hdmi_fit(width, height)` | a picture with this shape, as large as it fits, in the middle. The rest of the screen is black |
| `C_HDMI_FIT_FULL_FRAME` | a picture that fills the whole screen, whatever shape this gives |

The shape is the one that the user sees on the wall, for example 4:3 for a machine that was made for televisions, and never the ratio of its pixels. A window without the border has a shape of its own: the 320 x 200 pixels in the middle of the C64 picture are about 3:2 and not 4:3. The window of the demo core is cut out for the shape 16:9. A core that needs nothing of this writes `C_HDMI_VIEW_LEGACY`: a normal picture in 4:3 and a zoomed picture that fills the screen. In 720p, where the screen is 16:9, a picture in 4:3 gets black bars at the sides:

```
   column 0       160                                    1119      1279
          +--------+---------------------------------------+--------+  row 0
          |        |                                       |        |
          | black  |        picture of the machine         | black  |
          |        |            960 x 720, 4:3             |        |
          |        |                                       |        |
          +--------+---------------------------------------+--------+  row 719
```

The zoomed picture can also have four sizes, and here the user may choose. Each size is a fraction of the largest picture that fits. The third value of `make_hdmi_view_cfg` has the four fractions, and `qnice_hdmi_view_size_o` selects one of them. If you leave the third value out, all four are the full size. The demo core uses three of them for the lines "Size: 100%", "Size: 90%" and "Size: 80%" of its menu, which the user sees while "Zoom-in" is on. The Game Boy core uses all of this for a menu with four lines:

```vhdl
constant HDMI_VIEW            : hdmi_view_cfg_t :=
   make_hdmi_view_cfg(
      C_HDMI_FIT_4_3,
      C_HDMI_FIT_10_9,
      (0 => C_HDMI_SCALE_FULL,
       1 => make_hdmi_scale(9, 14),
       2 => make_hdmi_scale(4, 5),
       3 => C_HDMI_SCALE_FULL));
```

| What the user selects | Picture | Shape | In 720p | One pixel of the Game Boy |
| --- | --- | --- | --- | --- |
| Handheld LCD Small (default) | zoomed, size 1 | 10:9 | 514 x 463 | 3.2 x 3.2 |
| Handheld LCD Medium | zoomed, size 2 | 10:9 | 640 x 576 | exactly 4 x 4 |
| Handheld LCD Full | zoomed, size 0 | 10:9 | 800 x 720 | exactly 5 x 5 |
| Super Game Boy Style | normal, with the black border | 4:3 | 960 x 720 | 3.75 x 3.21 |

The three handheld lines raise `qnice_zoom_crop_o`, so the window of `HDMI_ZOOM_WINDOWS` cuts the border away, and `HDMI_VIEW` gives the 160 x 144 pixels their shape. Small is not a multiple of the original pixels, and the filter has to make up for that. Medium and Full are.

**No size may have fewer pixels than the window of "Zoom-in".** The scaler only makes pictures larger. If the rectangle on HDMI has fewer columns or rows than the window, HDMI shows the left part of the window and drops the rest. The window of the demo core has 720 columns, and the picture in 576p and 480p has 720 as well, so only the full size is right there. In 800x600 the picture has 800 columns: 90% of them are exactly 720, and 80% are too few. In 720p all three sizes fit. The user can select a size that does not fit, because the menu knows nothing about pixels. So `mega65.vhd` has the table `C_ZOOM_FITS`, which says for each HDMI mode and each size whether the window has enough room. The process `p_menu_qnice` looks into it and takes the full size where the answer is no. A function calculates the table from `HDMI_VIEW` and from the first window of `HDMI_ZOOM_WINDOWS`, so it follows your numbers. If your core uses the second window as well, extend the function `make_zoom_fits`. The Game Boy core needs no such table: its window has 160 x 144 pixels, and its smallest size is more than twice as large in each mode.

All rectangles are calculated when the design is built. In the FPGA there is only a switch between finished numbers.

### The HDMI modes

An HDMI mode is one row in the table `C_VIDEO_MODES` in `M2M/vhdl/av_pipeline/video_modes_pkg.vhd`. The core selects a row by its name with `qnice_video_mode_o`:

| Name | Signal | Whole raster | Pixel clock | Frame rate | Made for a display of |
| --- | --- | --- | --- | --- | --- |
| `C_VIDEO_HDMI_16_9_50` | 1280x720 | 1980 x 750 | 74.25 MHz | 50.000 Hz | 16:9 |
| `C_VIDEO_HDMI_4_3_50` | 720x576 | 864 x 625 | 27.00 MHz | 50.000 Hz | 4:3 |
| `C_VIDEO_HDMI_5_4_50` | 720x576 | 864 x 625 | 27.00 MHz | 50.000 Hz | 5:4 |
| `C_VIDEO_HDMI_16_9_5994` | 1280x720 | 1650 x 750 | 74.1667 MHz | 59.933 Hz | 16:9 |
| `C_VIDEO_HDMI_720_5994` | 720x480 | 858 x 525 | 27.00 MHz | 59.940 Hz | 4:3 |
| `C_VIDEO_HDMI_5_4_5994` | 720x480 | 858 x 525 | 27.00 MHz | 59.940 Hz | 5:4 |
| `C_VIDEO_HDMI_16_9_60` | 1280x720 | 1650 x 750 | 74.25 MHz | 60.000 Hz | 16:9 |
| `C_VIDEO_HDMI_640_60` | 640x480 | 800 x 525 | 25.20 MHz | 60.000 Hz | 4:3 |
| `C_VIDEO_SVGA_800_60` | 800x600 | 1056 x 628 | 40.00 MHz | 60.317 Hz | 4:3 |

The frame rate is the pixel clock divided by the size of the whole raster, the blanking included. The official clock for 720p at 59.94 Hz is 74.176 MHz. The clock generator of the FPGA cannot make this exactly, and 74.1667 MHz is close enough for a display.

`C_VIDEO_MODES` has six more rows, the *raw modes*. Each has the name of a mode above with `_RAW` at its end, shows the same picture on the same display, and sends the frame rate of the machine instead of a fixed one. [HDMI follows the machine](#hdmi-follows-the-machine) has them in a table and says when a core may offer them.

**Offer the modes that fit the frame rate of your machine.** A PAL machine gets the modes with 50 Hz, an NTSC machine those with 59.94 or 60 Hz. The C64 core shows only the three modes of the standard that is selected. The reason is in the section [A frame rate that does not fit](#a-frame-rate-that-does-not-fit). The demo core has a second list with 60 Hz, for displays that cannot show 50 Hz, and its help page tells the user that the movement is not smooth in these modes.

**The size has to fit as well**, because the scaler only enlarges. A machine that sends more than 640 columns cannot use 640x480: the right side of its picture is missing there. The demo core sends 720 columns, so its menu does not have this mode. A picture with more lines than the mode shows loses some of them, see [The scaler and its frame buffer](#the-scaler-and-its-frame-buffer).

**720p with 59.94 or 60 Hz is too fast for a machine that sends 720 pixels per line at 31 kHz,** for example 720 x 576 pixels with 31,250 lines per second. In these two modes a line of HDMI lasts 22.2 microseconds, that is 2,222 clocks of the memory with the frame buffer, which runs at 100 MHz. In this time the scaler reads a line of the machine, 17 blocks of 64 words for 720 pixels, and it also stores up to 15 blocks of the new picture. With the SDRAM a block takes 76 clocks to read and 73 to write, because the memory has to open and close a row for each one. Together this can be almost 2,400 clocks. In the simulation about every fifth line comes too late, and up to 110 pixels at its right edge show what belongs four lines higher. These are about 7,900 of the 691,200 pixels of a picture, a little more than 1 percent, and about 10,000 with the HyperRAM of R3. In 720p with 50 Hz, in 576 lines with 50 Hz and in 800x600 no pixel is wrong. A machine with 15,625 lines per second, such as the demo core, the C64 or the Amiga, stores half as much in the same time and stays below the limit: in the simulation of the demo core no pixel is wrong in any mode. The raw mode `C_VIDEO_HDMI_16_9_5994_RAW` has lines of the same length as these two modes. If your machine is above the limit, leave all three out of the menu. The suite `sdram_full` counts the wrong pixels for both kinds of machines.

**4:3 and 5:4 send the same signal.** The last column says for which display a mode is made. HDMI has no code for a 5:4 display, so both modes announce 4:3. A television obeys and shows the frame as 4:3. Many monitors with 1280 x 1024 pixels are 5:4 and stretch the frame over their whole screen. For them the picture has to be drawn a little flatter: a 4:3 picture has 540 of the 576 lines in the 5:4 mode, with narrow bars above and below, and on this monitor a circle is round again. So the names tell the user which monitor he should have. They do not describe the picture grid.

**1920x1080 with 50 or 60 frames per second is not possible.** It needs 1,485 million bits per second on each pair of wires, and the outputs of the FPGA cannot send that fast.

### Adding a mode

1. Write a record of the type `video_modes_t` with the timing: the visible size, the lengths of the pauses and pulses, the polarity of the sync signals, and the number that the standard CTA-861 gives to the mode (`CEA_CTA_VIC`), which the display gets together with the picture. For 800x600 the comment at the record says that the standard does not have this mode. The template sends the number 65 for it, which works with some monitors. `CLK_KHZ` is the pixel clock that the FPGA really makes, not the one of the standard, because the display makes its audio clock from this number. Round it down to whole kHz and write the rest as a fraction into `CTS_FRAC_N` and `CTS_FRAC_D`: 2 and 3 for a clock of 74,166 2/3 kHz, 0 and 1 for a whole number. [Audio](audio.md#hdmi-and-the-35-mm-jack) says what happens without the fraction.
2. Add a name at the end of `video_mode_type`, and a row for it at the end of `C_VIDEO_MODES` with the name (`MODE`), the record (`TIMING`), the display (`DISPLAY`) and `GENLOCK`, which is `true` only for a [raw mode](#hdmi-follows-the-machine). The rows have the order of the names. A name without a row does not compile. A row at the wrong place stops the build, and the suite `hdmi-modes` finds it before. The table has 15 rows, and there is room for 16, because a mode crosses into the clock of HDMI as a code of 4 bits (`video_mode_code_t`, and the port `qnice_video_mode_i` of `av_pipeline.vhd`). If you need more, replace the modes that your core does not offer. A new raw mode also needs a line in the function `video_mode_raw` of the same file, which finds the raw mode for a normal one. Without this line a menu line "Raw" never selects the new mode, and the suite `hdmi-modes` fails. The function finds one raw mode for each normal one. So if the normal mode has a raw mode already, do not add a second one, but give the existing one another timing, see [HDMI follows the machine](#hdmi-follows-the-machine).
3. If the mode needs a pixel clock that is not there, make a table for the clock generator with `M2M/tools/mmcm_tables.py`: `find` shows what the FPGA can make, `gen` writes the table for `video_out_clock.vhd`, `check` tests all tables in the file. The field `CLK_SEL` of the record selects the table. Its codes `1011` to `1111` are free: write the new table behind the last one in the function `cfg_tbl_raw`, and raise the limit in the function `tbl_sel` by one. If you forget the limit, the core builds, and the mode runs at 74.25 MHz. The suite `pixel-clock-tables` finds this. The card [`tool-mmcm-tables.md`](../upgrading/tool-mmcm-tables.md) has the calls of the tool. A clock faster than 74.444 MHz needs two more changes. Vivado checks the timing with the setting that stands in the `generic map` of the clock generator (`MMCM`) at the end of `video_out_clock.vhd`. This is 74.25 MHz, and the line with `set_clock_uncertainty` in `M2M/common.xdc` covers the clocks up to 74.444 MHz. So a faster clock has to stand in the `generic map`. And the limit of 13.4 ns in `M2M/common.xdc`, which belongs to the second buffer of the scaler, has to become as short as a cycle of the new clock. If you forget this, the build ends without an error, but nobody has checked the faster clock.
4. Add a line to the menu with its constant `C_MENU_*`, and one entry to each of two lists in `CORE/vhdl/mega65.vhd`, at the same place in both: `C_HDMI_50_LINES` and `C_HDMI_50_MODES` for a mode with 50 Hz, `C_HDMI_60_LINES` and `C_HDMI_60_MODES` for one with 60 Hz. The two pairs differ in more than the number. The process `p_menu_qnice` offers [flicker-free](#flicker-free-the-machine-follows-hdmi) and the raw mode for every mode of the first pair and for none of the second. So the first pair is right only for a mode whose frame rate lies between the two clocks of your core. In the second one the tear line stays. The suite `menu-wiring` compares the lists with the menu, so write the text of the line and the name of the mode into its table `MEANING`, and for a mode with 60 Hz the text into `WHILE` as well. The test reads the signal, the frequency and the shape of the display out of the text, so write it like the others, for example "720p 50 Hz 16:9", and add a new signal to `PIXELS` ([The on-screen menu](menu.md#how-to-test-a-change)). Whether flicker-free works in the mode, no suite tells you by itself: add the text of the line at the end of the list `MODES` in `CORE/vhdl/tests/flicker_free/test_core_flicker_free.py`. The suite `core-flicker-free` tests the last mode of this list, and `core-flicker-free-long` all of them.
5. Add the display and the frame rate of the mode to the list `MODES` in `M2M/vhdl/tests/hdmi/test_modes.py` and run the suite `hdmi-modes`. For a raw mode this is the frame rate of the machine. It checks the frame rate, `CLK_KHZ` and the shape of the picture. It also compares each mode with two lists next to the script, `modes_default.txt` and `modes_aspect.txt`, and fails as long as the new mode is not in them. For each list it prints the missing line after the word `now:`. Look at the numbers, copy the two lines into the lists, and run the suite again. Then run `hdmi-audio-clock`, which checks the fraction, and `mmcm-tables` and `pixel-clock-tables` if you made a table for the clock.

Everything else follows from the row: the pixel clock, the timing of the scaler, the rectangle of the picture, the audio clock and the place of the menu.

The table is an array with whole numbers as its index, and the name of a mode is not a number. So VHDL of your own that needs a value of the selected mode goes through the function `video_mode_to_index`. This is how `framework.vhd` finds the pixel clock:

```vhdl
qnice_clk_sel <= C_VIDEO_MODES(video_mode_to_index(qnice_video_mode_i)).TIMING.CLK_SEL;
```

### The last step to the HDMI pins

`vga_to_hdmi.vhd` turns the picture and the sound into the code that HDMI uses on its wires, and four serializers send it with a clock of five times the pixel clock. It also gives the sync signals the polarity from the record of the mode. With `qnice_dvi_o` at `'1'` it leaves out the sound and all additional information. The result is a DVI signal, and some displays that stay black with HDMI show a picture then. The Amiga core has the menu line `DVI (no sound)` for it.

`video_out_clock.vhd` makes the pixel clock. When the user selects a mode with another clock, its clock generator is programmed again, and the display loses the signal for a moment. This is normal.

## A frame rate that does not fit

HDMI sends exactly 50 frames per second, or 59.94, or 60. An old machine almost never does. A PAL C64 makes 50.124 frames per second, an Amiga 49.920, a Game Boy 59.73, and the demo core 49.920 as well. A tube follows the machine, so nobody noticed. HDMI does not follow by itself. There are two cures: *flicker-free* makes the machine follow HDMI, and a *raw mode* makes HDMI follow the machine.

### The tear line

Both sides of the scaler work in one frame buffer. The machine writes line after line from the top, and HDMI reads line after line a little behind it:

```
   the frame buffer at one moment

   first line  +--------------------------------------+
               |  frame 8, written a moment ago       |
               |......................................| <-- HDMI reads here, 50.000 times per second
               |  frame 8, not yet shown              |
               |......................................| <-- the machine writes here, 50.124 times per second
               |  still frame 7                       |
   last line   +--------------------------------------+
```

As long as the reader stays behind the writer, each HDMI frame shows one frame of the machine. But the two do not have the same speed. The C64 makes 0.124 frames per second more than HDMI shows, so it gains a whole frame in 8 seconds. Once in this time one side passes the other in the middle of the picture. Then the upper part of the screen shows one frame and the lower part another one. The border between them is the *tear line*. It wanders through the picture for a moment, and a scrolling text jumps where it passes. With an Amiga this happens every 12.5 seconds.

### Flicker-free: the machine follows HDMI

If the machine ran at exactly 50 frames per second, the distance between writer and reader would stay the same. For most machines the clock generators of the FPGA cannot make the exact clock for this. But they can make two clocks close to it: with one the machine is a little too slow for HDMI, with the other a little too fast. *Flicker-free* switches between the two, so that the average is right.

The demo core shows it. With its 54 MHz it makes 49.920 frames per second, and every 12.5 seconds a tear line would wander through the picture in the modes with 50 Hz. Its second clock of 54.128 MHz makes 50.039. The line "Sync: Flicker-free" in its HDMI menu is selected by default. Select "Sync: Off" to see the tear line.

**The template measures.** `M2M/vhdl/hdmi_flicker_free.vhd` watches the memory accesses of the scaler. In each frame it looks for the moment in which HDMI comes closest to the machine, and measures how far the machine is ahead then. Two signals tell the core the result, in the clock of the HyperRAM (`hr_clk_i`, 100 MHz):

| Signal at `mega65.vhd` | When | Meaning |
| --- | --- | --- |
| `hr_low_i` | the writer is less than 8 KB ahead (`G_THRESHOLD_LOW`, `x"1000"` words) | the machine is too slow |
| `hr_high_i` | the writer is more than 16 KB ahead (`G_THRESHOLD_HIGH`, `x"2000"` words) | the machine is too fast |
| neither | the distance is right | keep the clock |

8 KB are seven lines of a C64 picture or four lines of a picture with 720 columns. In 720p the closest moment is at the top of the screen. There the picture on HDMI is less than a millisecond behind the VGA picture, and at the bottom one to three milliseconds.

**The core acts.** The clock belongs to the core, so `M2M/` cannot change the speed of the machine. If the core of a C64 ignored the two signals, it would have a tear line every eight seconds. These are the four parts, and the demo core has all of them. Your core keeps them and gets the numbers of your machine:

1. *Two clocks and a switch* in `CORE/vhdl/clk.vhd`. [Clocks and resets](clocks-and-resets.md#two-clocks-that-are-close-together) has the clocks of the demo core and of the three cores, the part of the FPGA that switches without a disturbance, and the rules that come with it.
2. *A process* in `CORE/vhdl/mega65.vhd` that selects the clock:

```vhdl
p_core_speed : process (hr_clk_i)
begin
   if rising_edge(hr_clk_i) then
      if hr_low_i = '1' then
         hr_core_speed <= '1';
      end if;
      if hr_high_i = '1' then
         hr_core_speed <= '0';
      end if;
      if hr_flicker_free = '0' then
         hr_core_speed <= '0';
      end if;
   end if;
end process p_core_speed;
```

3. *A menu line* that switches it on, "Sync: Flicker-free". The process `p_menu_qnice` makes `qnice_flicker_free` out of its bit, and `i_cdc_flicker_free`, a `cdc_stable`, carries this signal to `hr_clk_i`.
4. *A constraint* that tells Vivado to check the timing with the faster clock, the line `set_case_analysis 1 [get_pins CORE/hr_core_speed_reg/Q]` in `CORE/CORE.xdc`. It names the register `hr_core_speed`. If you rename the register, the constraint finds nothing, and Vivado only warns. A [sign-off gate](timing-closure.md#the-sign-off-gates) and the suite `build-tcl` look after it.

The rule is always the same: too slow selects the faster clock, too fast selects the slower one, and switched off selects the original clock. But the original clock is the slower one in some cores and the faster one in others, so do not copy the values from a core without thinking:

| Core | Original clock | Second clock | HDMI | `hr_low_i` selects | `hr_high_i` selects |
| --- | --- | --- | --- | --- | --- |
| Demo core | 49.920 Hz, too slow | 50.039 Hz | 50.000 Hz | the second clock | the original clock |
| Amiga | 49.920 Hz, too slow | 50.030 Hz | 50.000 Hz | the second clock | the original clock |
| Game Boy | 59.731 Hz, too slow | 60.047 Hz | 60.000 Hz | the second clock | the original clock |
| C64 in PAL | 50.124 Hz, too fast | 49.999 Hz | 50.000 Hz | the original clock | the second clock |

**What it costs.** The whole machine runs at the average speed: the C64 is 0.25 percent too slow, the Amiga and the demo core are 0.16 percent and the Game Boy 0.45 percent too fast. You cannot hear or see this, but every part that has to keep step with the machine needs the same clock, a simulated disk drive for example. And the VGA output has the frame rate of the machine, so it jumps between two rates. A tube does not care, but some monitors flicker at every switch. Therefore the demo core and all three cores have flicker-free on by default and tell users of VGA to switch it off.

**The HDMI mode has to lie between the two clocks.** The mode 800x600, for example, has 60.317 frames per second. A second clock that was chosen for 60.000 does not reach this. So the machine is always too slow in this mode, and a tear line stays. Before you offer a mode, compare its frame rate in the table above with your two clocks. In a mode that they cannot reach, the measurement means nothing, so the core has to stay on its original clock there. In the demo core `p_menu_qnice` keeps `qnice_flicker_free` at `'0'` while "60 Hz" is selected, so it works only in the three modes with 50 Hz. The menu shows the three lines "Sync" only with "50 Hz", too. In a core for a machine with 60 Hz, both belong to the other list, without a mode that the two clocks cannot reach.

**The bottom of the screen.** The distance is not the same everywhere in a frame. On the way down it grows or shrinks, because the two sides do not need the same time for the picture. What counts is the part of a frame that the picture takes, on each side:

```
   part of HDMI    = lines of the picture on HDMI / all lines of the HDMI raster
   part of machine = visible lines of the machine / all lines of its raster

   HDMI gains      = (part of machine - part of HDMI) x duration of a frame
```

If the result is negative, the machine is further ahead at the bottom than at the top, and the closest moment is at the first line. If it is positive, HDMI catches up by this time on the way down, and the closest moment comes when the machine has finished its picture. This is why the template looks at the whole frame. With a measurement at the first line alone, HDMI would overtake the machine somewhere in the picture, and everything below this place would come from the frame before, as a tear line that never leaves this part of the screen.

These are the parts of the HDMI modes for a picture in 4:3:

| HDMI mode | Lines of the picture | Part of a frame |
| --- | --- | --- |
| 720p, all three modes | 720 of 750 | 96.0% |
| 800x600 | 600 of 628 | 95.5% |
| 576p for 4:3 displays | 576 of 625 | 92.2% |
| 640x480, and 480p for 4:3 displays | 480 of 525 | 91.4% |
| 576p for 5:4 displays | 540 of 625 | 86.4% |
| 480p for 5:4 displays | 450 of 525 | 85.7% |

In the two modes for 5:4 displays HDMI catches up most, because their picture is flatter and HDMI is done with it earlier. The raster of the Game Boy core, 224 of 264 lines, takes 84.8 percent, which is less than HDMI needs in any of these modes. The demo core shows 288 of 313 lines, 92.0 percent of a frame of 20.0 milliseconds:

- In 720p the machine wins 0.8 milliseconds on the way down.
- In 576p for 4:3 displays the two need almost the same time.
- In 576p for 5:4 displays HDMI gains 1.1 milliseconds. This is the time of 18 lines of the machine, and 8 KB are less than four of its lines. So the machine has to be more than 20 lines ahead when the frame begins.

You do not have to set anything for this. Because the smallest distance counts, the machine gets the larger lead by itself. The calculation tells you the price: in such a mode the picture on HDMI comes later by the time that HDMI gains. For "Zoom-in" calculate with the lines of the window and the lines of its rectangle on HDMI. The machine needs a smaller part of a frame for the window than for the whole picture, but a small size in `HDMI_VIEW` also makes the part of HDMI smaller.

**It takes a while until the lead is right,** after the start and after each change of the HDMI mode, because it only grows by the difference between the faster clock and HDMI. With the 0.08 percent of the demo core this takes some seconds. If the faster clock of your core is less than about 0.05 percent above HDMI, it can take minutes, and a tear line stays in the picture for this time.

### HDMI follows the machine

The other way round is possible too: the machine keeps its exact speed, and HDMI sends as many frames per second as the machine makes. The HDMI modes that do this are the *raw modes*, and the part that does the work is the *genlock*, a word of the TV studios for a picture generator that follows another one. There is no tear line, the machine has the speed and the sound of the original, the VGA signal is steady, and the core needs only one clock. The price is a frame rate that no standard names, and a display may refuse it. So a raw mode is an offer in the menu and never the default.

**How it works.** The genlock does not touch the pixel clock. It changes the length of some lines of the HDMI frame. `hdmi_genlock_ref.vhd` notices when the machine sends the first visible pixel of a picture. Once per frame, `hdmi_genlock.vhd` counts how many pixel clocks later HDMI begins with its picture. This distance should be 2.0 milliseconds. If it is smaller, the genlock makes 16 lines longer, as much as HDMI has to fall back. They lie in the pause between the vertical sync and the picture, the *vertical back porch*, where nobody sees them:

```
   machine   |######## frame n ########|.....|####### frame n+1 #######|.....
             |<- 2.0 ms ->|                  |<- 2.0 ms ->|
   HDMI                   |##### frame n #####|...======|#### frame n+1 ####|..

             "=" are the 16 longer lines
```

So HDMI reads every line of the frame buffer a little after the machine has written it. The distance may also be up to 2.5 milliseconds larger, and then the genlock leaves the lines alone.

The genlock can only make a frame longer, by 4,080 pixel clocks at most. This gives the rule for the timing of a raw mode: **its frame is as long as a frame of the machine or a little shorter, by up to about 3,000 pixel clocks, and never longer.** What the genlock does not need for this difference is the speed at which the picture finds its place. The raw modes of the template have the rasters and the pixel clocks of its normal modes, which fit these machines:

| Name | Signal | Whole raster | Pixel clock | Frame rate of the machine |
| --- | --- | --- | --- | --- |
| `C_VIDEO_HDMI_16_9_50_RAW` | 1280x720 | 1980 x 750 | 74.25 MHz | 49.90 to 50.00 Hz |
| `C_VIDEO_HDMI_4_3_50_RAW`, `C_VIDEO_HDMI_5_4_50_RAW` | 720x576 | 864 x 625 | 27.00 MHz | 49.73 to 50.00 Hz |
| `C_VIDEO_HDMI_16_9_5994_RAW` | 1280x720 | 1650 x 750 | 74.25 MHz | 59.86 to 60.00 Hz |
| `C_VIDEO_HDMI_720_5994_RAW`, `C_VIDEO_HDMI_5_4_5994_RAW` | 720x480 | 858 x 525 | 27.00 MHz | 59.55 to 59.94 Hz |

**Offer a raw mode only for a frame rate that your machine really has.** Nothing refuses the others. If a machine with 50 frames per second runs in a raw mode for 59.94, the genlock stretches every frame by another amount, and a display may lose the signal. The demo core makes 49.920 frames per second, so only the three modes for 50 Hz are right for it.

The demo core and two of the three cores are inside of a range. The 49.920 frames per second of the demo core and of the Amiga fit the modes for 50 Hz as they are: the genlock would add 2,376 pixel clocks to each frame in 720p and 864 in 576p. The 59.731 of the Game Boy core fit only the two modes with 480 lines.

**A machine outside of these ranges** needs a timing of its own. In 576p and 480p, add or remove a line of the vertical pause. This often fits exactly, because a line of these modes is half as long as a line of a machine with 15 kHz. In 720p, take a pixel clock that is a little faster than the exact one. These are the numbers of the C64 core:

| C64 | Signal | Whole raster | Pixel clock | The genlock adds to each frame |
| --- | --- | --- | --- | --- |
| PAL, 50.124 Hz | 720x576 | 864 x 624 | 27.0238 MHz | nothing |
| PAL, 50.124 Hz | 1280x720 | 1980 x 750 | 74.4444 MHz | 197 pixel clocks |
| NTSC, 59.826 Hz | 720x480 | 858 x 526 | 27.0000 MHz | nothing |
| NTSC, 59.826 Hz | 1280x720 | 1650 x 750 | 74.0625 MHz | 463 pixel clocks |

The tables for its three special clocks are in `video_out_clock.vhd` (`CLK_SEL` `1000`, `1001` and `1010`), but no mode of the template uses them. Such a timing needs no new name. Write a record for it, and put this record as `TIMING` into the row of the raw mode that does not fit your machine. In 576p and in 480p there are two such rows, one for 4:3 and one for 5:4 displays. The visible size, the polarity of the sync signals and `CEA_CTA_VIC` stay those of the normal mode: the suite `hdmi-modes` compares the two. For the record, for a new pixel clock and for the suite, follow the steps 1, 3 and 5 of [Adding a mode](#adding-a-mode). The card [`feature-hdmi-genlock.md`](../upgrading/feature-hdmi-genlock.md) has the calculation. The vertical back porch needs at least 20 lines, because the 16 longer ones have to be over before the scaler gets the first lines of the next picture. A mode with fewer stops the build. The name of a raw mode ends with `_RAW`, and the suite `hdmi-modes` checks that the numbers fit the machine.

**How it is connected.** The raw mode is chosen in `CORE/vhdl/mega65.vhd`, where the menu selects the HDMI mode. The function `video_mode_raw` finds the raw mode for the same display. The demo core has flicker-free as well, so its menu has one choice of three lines, "Sync: Off", "Sync: Flicker-free" (the default) and "Sync: Raw". With "Raw" the core has to stay on its original clock, otherwise the machine and HDMI would both correct the same distance. This is the part of the process `p_menu_qnice` that decides:

```vhdl
if qnice_osm_control_i(C_MENU_HDMI_60HZ) = '1' then
   qnice_video_mode   <= C_HDMI_60_MODES(qnice_hdmi_60_line);
   qnice_flicker_free <= '0';
elsif qnice_osm_control_i(C_MENU_SYNC_RAW) = '1' then
   qnice_video_mode   <= video_mode_raw(C_HDMI_50_MODES(qnice_hdmi_50_line));
   qnice_flicker_free <= '0';
else
   qnice_video_mode   <= C_HDMI_50_MODES(qnice_hdmi_50_line);
   qnice_flicker_free <= qnice_osm_control_i(C_MENU_SYNC_FLICKER_FREE);
end if;
```

The bit of "60 Hz" comes first. The menu hides the lines "Sync" while "60 Hz" is selected, but they keep their bits, and `video_mode_raw` also finds the raw modes with 59.94 Hz, which do not fit the demo core. 640x480 and 800x600 have no raw mode, and the function gives them back as they are. What your core changes:

- **The list to which "Sync" belongs.** For a machine with 60 Hz the lines depend on "60 Hz" in `config.vhd`, and "60 Hz" gets the mark `OPTM_G_STDSEL`. In the process the two branches change their places: it asks for the bit of "50 Hz" first (add a constant `C_MENU_HDMI_50HZ` for this line), and the lines "Sync" belong to the modes with 60 Hz behind it. The default has to be the branch without a bit of the frequency, because all bits are 0 after power-on, until the firmware has read the settings. For the same reason the signal `qnice_video_mode` gets the start value `C_HDMI_60_MODES(0)`. If the machine knows two frame rates, such as PAL and NTSC, each one needs its own raw modes and its own condition.
- **The warning.** The screen can stay black, so a [warning window](menu.md#warning-windows) opens before "Sync: Raw" is selected and tells the user how to get back. Its text `WRN_RAW` in `CORE/m2m-rom/warning_windows.asm` names the frame rate of the demo core. The C64 core has the rate in the menu itself: `Raw 50.1 Hz` and `Raw 59.8 Hz`.
- **The tests.** The suites `menu-wiring` and `core-flicker-free` name the three lines. The first one has the frequency in five places: the entries "50 Hz", "60 Hz" and the three lines "Sync" in `MEANING`, the table `WHILE` with the lines that only count while the other frequency is selected, the list `HDMI`, and the functions `hdmi_modes` and `views`. The second one has the texts in `FLICKER_FREE`, `OFF` and `RAW`, the frequency in `RATE`, its lines in `MODES`, and the line of the other frequency in `OTHER_RATE`.

**After a change it takes time.** When the user has selected a raw mode, and also when a reset starts the picture of the machine anew, HDMI has to find its place behind the machine, and a tear line can wander through the picture once. This takes up to 6.5 seconds in 720p and up to 2.5 seconds in 576p, if the two frames are almost equally long. The more the genlock has to add to each frame, the less is left for this: for the Amiga in 720p it is up to 15.5 seconds.

**Interlace works.** The two fields of an interlaced picture do not have the same length, for example 312 and 313 lines. If HDMI followed both, each frame would need another length than the one before. So the genlock follows every second field only and spreads the correction over two HDMI frames. If a machine switches between interlaced and normal pictures, its frame rate changes by half a line. The raw mode has to fit both.

**A small picture works, too.** "The bottom of the screen" is no problem here, because the genlock knows it: it measures how long the machine writes, and it makes the distance at the top larger until HDMI ends at least 0.75 milliseconds after the machine. For this it has to see the picture that the scaler gets. "Zoom-in" is right by itself. If your core crops the picture with the inputs `vimin` and `vimax` of the scaler, as the Amiga core does, the process `p_video_from_core` in `digital_pipeline.vhd` has to see the cropped picture as well.

**What is proven.** One tester has confirmed the raw modes of the C64 core on hardware. The genlock of the template does more than the one of that core: interlace and small pictures have only been simulated. Nobody knows which displays accept a raw mode, so try each one on more than one display.

### What neither can do

Both ways need a frame rate that is known when the core is built. A machine that can switch between PAL and NTSC has two such rates, and the C64 core has two clocks and its own raw modes for each of them. The genlock accepts small differences, the ranges of the table above. But a machine whose programs set the frame rate while they run, for example one with the programmable video chip 6845, fits neither. For such a machine there would have to be three frame buffers, with one to two frames of delay and a frame that is shown twice or left out now and then, or a display with a variable frame rate. No core has either. Such a machine has to live with the tear line on HDMI. On VGA it has none.

## The menu in both pictures

The firmware draws the menu into a memory of characters. It does not know which displays are connected. The area that it draws on is called the *canvas* here. It has `VGA_DX` x `VGA_DY` pixels, and a character takes 16 x 16 of them. For 720 x 576 this makes 45 columns and 36 lines.

There are two copies of this memory, because each output reads it with its own clock. QNICE writes both at the same time. In each path the stage `video_overlay.vhd` counts the columns and lines of the picture, and `vga_osm.vhd` decides for each pixel whether the menu covers it and which color it has. The menu is not transparent: where it is, it replaces the picture.

**On VGA** the menu is drawn after the scandoubler, with one canvas pixel for each pulse of `video_ce_ovl_o`. In the 15 kHz modes a line of the picture shows every second line of the canvas. So the menu covers nearly the whole screen of a tube, and the user wants it smaller there.

**On HDMI** the menu is drawn behind the scaler, with one canvas pixel for each pixel of the HDMI mode. It is as sharp as the display allows, and the filters do not touch it. The canvas lies at the right edge of the frame and begins at the top line. In 720p with a canvas of 720 x 576 it covers the columns 560 to 1279.

### The size

The menu can be drawn in nine sizes. `qnice_osm_cfg_scaling_o` has nine bits. While none of them is `'1'`, the menu keeps its size. Otherwise the lowest bit that is `'1'` selects it:

| Bit | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Pixels per character | 16 | 15 | 14 | 13 | 12 | 11 | 10 | 9 | 8 |
| Size | 100% | 94% | 88% | 81% | 75% | 69% | 63% | 56% | 50% |

The letters are stored with 8 x 8 pixels (`M2M/font/Anikki-8x8-m2m.rom`). At 100% each pixel of a letter becomes a block of 2 x 2, at 50% it is one pixel. For the sizes between, a filter mixes neighboring pixels, so that no stroke of a letter gets lost. At 15 kHz this works for 88, 75, 63 and 50% only: with 94, 81, 69 and 56% the upper stroke of a letter can fall between two lines of the screen, and a `T` looks like an `I`. Recommend the other sizes to users of a tube.

To let the user choose, give nine lines of the menu that follow each other one group, with 100% as the first one, and connect their bits. In the demo core these are the lines 100 to 108, in the submenu "OSM". `mega65.vhd` has a name for this range and uses it in the assignment:

```vhdl
subtype  C_MENU_OSM_SCALING       is natural range 108 downto 100;    -- menu: "OSM: %s" > "50%" .. "100%"

qnice_osm_cfg_scaling_o    <= qnice_osm_control_i(C_MENU_OSM_SCALING);
```

The range counts down, because the first line has to become bit 0.

A font of your own has to consist of blocks of 2 x 2 equal pixels, because only one pixel of each block is stored. `M2M/font/README.md` describes how to make the file. `FONT_DX` and `FONT_DY` in `globals.vhd` stay 16 in every size, because they describe the canvas and not the font.

A smaller size does not give you more room. The canvas keeps its number of characters, so the limit for a menu window is the same in all sizes: `OPTM_DX` in `CORE/vhdl/config.vhd` can be at most `VGA_DX/16 - 2`, and `OPTM_DY` at most `VGA_DY/16 - 2`. The 2 is the frame. For 720 x 576 these are 43 columns and 34 lines. If a window is larger, the firmware stops with a fatal error at the start of the core, before the machine runs, and the error code is the largest value that fits. A menu or a submenu with more lines than `OPTM_DY` stops it as well, at the start or, in a menu with [lines that depend on another item](menu.md#lines-that-depend-on-another-item), when the user opens the view that is too high. [The on-screen menu](menu.md) says how to divide a long menu.

### Outputs with fewer lines than the canvas

A canvas of 576 lines does not fit into an HDMI mode with 480 lines. So `video_overlay.vhd` measures the picture, and if the canvas does not fit, it takes the largest size that does: 81% in this example. It also moves the canvas so that every window stays complete. The same happens on VGA when a machine changes to a picture with fewer lines. The size that the user has selected counts only if it is smaller.

This is automatic, and it has one consequence for a new core. If the menu is smaller on VGA than you expect, the template has counted too few pixels in a line or too few lines. It accepts up to 4 fewer than `VGA_DX` and `VGA_DY`. Check `video_ce_ovl_o` first.

## Resets and the picture

The scaler is always reset together with the memory that holds its frame buffer. Its write request must not survive the reset, because the memory would then get only the beginning of a block. The HDMI picture stays black, and on R3, where the HyperRAM waits for the rest, the menu can hang as well. The template takes care of this, as long as `video_rst_o` of your core does nothing on its own: the scaler takes it as a reset too, and the memory does not. In the demo core it follows only the lock of the clock generator, and yours should do the same. [The scaler forgets its write burst](clocks-and-resets.md#the-scaler-forgets-its-write-burst) has the details.

A long press of the reset button also resets the clock generator of HDMI. `video_out_clock.vhd` first switches to a spare clock of 50 MHz, then programs the generator again, and switches back when the clock is stable. So the pixel clock never stops. The scaler could not recover from a stopped clock, and HDMI would stay black while VGA is fine. See [The HDMI clock never stops](clocks-and-resets.md#the-hdmi-clock-never-stops).

## Which stage made the picture wrong

First look at both connectors and at the menu. The menu is added late in both paths. If it is fine and the picture behind it is wrong or missing, then the clock, the encoder and the display work, and the fault is before the menu stage. Then read the measured values on the serial console (see [What the template measures](#what-the-template-measures)).

| What you see | Where to look first |
| --- | --- |
| Wrong on both connectors, menu fine | the signals of the core: the colors, the blanking and its polarity, `video_ce_o` |
| Shifted, rolling or torn to the side on VGA, HDMI fine | the polarity and the length of the sync signals. The scaler finds the picture by the blanking, so HDMI does not show this mistake |
| HDMI black or in one color with a menu, VGA without a signal in `Standard` | the horizontal blanking: if it never changes, neither the scaler nor the scandoubler finds the beginning of a line. Without the scandoubler (at 15 kHz, or for a machine that has 31 kHz by itself) VGA still gets the sync of the core. Or the vertical sync: if it never changes, the scaler never starts a picture, and VGA has no signal at 15 kHz either. The report on the serial console tells the two apart: without the horizontal blanking it says `DX=0  DY=0` in the line `M2M`, without the vertical sync the length of the vertical pulse is 0 |
| HDMI black with a menu, VGA black but with a signal | the colors, or a vertical blanking that is always `'1'` |
| HDMI black with a menu, VGA fine in `Standard` | the frame buffer: on R3 the core can block the HyperRAM, which it shares with the scaler, see [Debugging](debugging.md#e-hdmi-is-black-vga-shows-the-machine) |
| HDMI black with one filter only | a slot without a table: `CORE_FILTERS`, and the numbers that go to `M2M$LOAD_POLYPHASE` |
| Another filter in the menu changes nothing on HDMI | `ASCAL_USAGE` is not 1, or the list of the filters has the wrong lines, see [The filters](#the-filters) |
| HDMI without a signal, VGA fine | the HDMI mode and the display. Try another mode, then `qnice_dvi_o` |
| VGA without a signal in `Standard`, fine at 15 kHz | the scandoubler and `video_ce_ovl_o`, then the sync pulses (`VGA_STD_SYNC`) |
| VGA without a signal at 15 kHz | normal for a PC monitor |
| Wrong colors in `Standard`, right at 15 kHz and on HDMI | the sync pulses: `VGA_STD_SYNC` |
| Every second column is missing in `Standard` | Hq2x with fewer than four cycles per pixel: `VGA_LINEDOUBLER` |
| The right part of the picture is wrong in `Standard`, fine at 15 kHz | a line has more visible pixels than the scandoubler can store, see [The scandoubler](#the-scandoubler) |
| A comb pattern in `Standard`, lines displaced to the side | `video_ce_ovl_o` does not hit the pixels of the scandoubler always at the same place |
| The menu on VGA has the wrong size or ends far away from the right edge, on HDMI it is fine | the number of pulses of `video_ce_ovl_o` per line, `VGA_DX`, `VGA_DY` |
| A line wanders through the picture on HDMI every few seconds | the frame rates differ: flicker-free is off, or it is not connected, and the mode is no raw mode |
| The same although flicker-free is on | the frame rate of the HDMI mode is not between the two clocks |
| The same in a raw mode | in the first seconds after a change this is normal. If it stays, the raw mode does not fit the frame rate of the machine, see [HDMI follows the machine](#hdmi-follows-the-machine) |
| A tear line that stays in the same part of the screen | in the first seconds after a change of the HDMI mode this is normal. If it stays for minutes, the faster clock is only a little faster than HDMI, see [Flicker-free](#flicker-free-the-machine-follows-hdmi), "It takes a while until the lead is right" |
| VGA flickers now and then | flicker-free changes the clock. Switch it off for VGA, or use a raw mode |
| HDMI without a signal in a raw mode only | the display does not accept the frame rate, or the raw mode is one for another machine |
| Too wide or too high on HDMI | the shape in `HDMI_VIEW`, or the display stretches the picture itself |
| The right end of some lines is wrong on HDMI, only in 720p with 59.94 or 60 Hz | the lines come too late from the frame buffer, see [The HDMI modes](#the-hdmi-modes) |
| Lines are missing all over the picture on HDMI, or its right edge is cut off | more lines or columns than the HDMI rectangle has: the scaler only enlarges. With "Zoom-in" the rectangle depends on the size in `HDMI_VIEW`, see [The shape of the picture](#the-shape-of-the-picture) |
| "Size: 90%" or "Size: 80%" changes nothing | normal in an HDMI mode in which this size would cut off a part of the picture (`C_ZOOM_FITS`). In the demo core both work only in 720p, and 90% also in 800x600 |
| "Zoom-in" shows the wrong part | `HDMI_ZOOM_WINDOWS` still has the numbers of the demo core |
| Interlaced pictures jump or shimmer on HDMI | `video_fl_o` is not connected, or the HDMI picture has fewer lines than both fields together |
| Slanted lines look like a saw in an interlaced picture | the two values of `video_fl_o` are the wrong way round |
| HDMI black or striped after a reset | [Resets and the picture](#resets-and-the-picture) |

## Things that break easily

- `video_ce_o` counts the pixels of the machine, `video_ce_ovl_o` those of the output after the scandoubler. If the second one does not fit `VGA_DX`, the menu on VGA has the wrong size, and if it does not keep step with the scandoubler, monitors lose the signal.
- Sync and blanking are active high. The scaler takes everything outside of the blanking for the picture, and an inverted blanking signal gives it the border instead.
- The HDMI mode has to fit the frame rate of the machine. Flicker-free can only reach rates between the two clocks of the core, and a 50 Hz machine in a 60 Hz mode has a tear line ten times per second. A raw mode accepts only a small range of frame rates, and nothing refuses a wrong one.
- `VGA_DX` and `VGA_DY` decide three things at once: the canvas of the menu, the largest menu window and the size of the frame buffer. After a change look at all three.
- Leave the two assertions for the size of the frame buffer in `mega65.vhd` in place, and change the constant that the first one compares with when you rename the regions of the memory. Without them a larger picture can overwrite the memory of the core on R3, and nothing warns you.
- The two small buffers of the scaler need their constraints. `i_dpram` and `o_dpram` in `ascal.vhd` are written with one clock and read with another. Two lines in `M2M/common.xdc` give Vivado a sensible limit for these paths, and the attribute `ram_style` keeps the buffers in LUTs, where the lines find them. If one half is missing, a build misses its timing by several nanoseconds without any visible reason.
- Leave `ascal.vhd` and its single frame buffer as they are. [The scaler and its frame buffer](#the-scaler-and-its-frame-buffer) has the reasons and says what has to survive if you replace the file.
- The names of the modes and the menu lines are not connected. `mega65.vhd` finds a menu line by its number (`C_MENU_...`). If you insert a line above, the wrong HDMI mode is selected. The suite `menu-wiring` sees this, and so does [the menu checker](menu.md#the-menu-checker) if the text of the line stands behind the constant.

## How to test a change

`python3 run_tests.py <name>` in the root of the repository runs one suite, and `python3 run_tests.py gate` runs all quick ones. These belong to the picture:

| Suite | What it checks | Time |
| --- | --- | --- |
| `hdmi-modes` | selects every HDMI mode and compares clock, timing, rectangle and place of the menu with a list. It also calculates the frame rate and the shape of the picture on the display | seconds |
| `genlock-picture` | the raw modes: each HDMI frame shows exactly one picture of the machine, also with an interlaced, a cropped and a small one. The pictures go through `framework.vhd` and the real scaler in a small HDMI mode. `genlock-picture-real` does it with the real timings and takes half an hour | about a minute |
| `hdmi-genlock` | the genlock against a model of its control law, in 480p, and that its division needs no divider. `hdmi-genlock-full` has all timings and takes more than three hours | 1 to 2 minutes |
| `flicker-free` | a core with two clocks follows the two signals of `hdmi_flicker_free.vhd`, with a PAL and an NTSC raster in each HDMI mode of their frame rate, with a small picture and with an interlaced one: as many pictures as HDMI, and no tear line. The scaler is a model here. `flicker-free-full` begins at more places, and `flicker-free-picture` sends the raster of the demo core through the real scaler in all HDMI modes, also with "Zoom-in" and its smallest size, which takes about two hours | a good minute |
| `core-flicker-free` | the same loop with `clk.vhd` and `mega65.vhd` of your core, and that the original clock stays with "Sync: Off" and "Sync: Raw" and while HDMI has another frame rate. The numbers of the machine stand at the top of the script and of the bench | about 40 seconds |
| `menu-wiring` | each line of the menu gives the ports of `MEGA65_Core` the values that its text names, without a third value in between: the modes of HDMI with "Sync", "Zoom-in" with its sizes, the modes of VGA, the size of the menu. The picture on HDMI has the right shape and is never smaller than the window, in each mode with each size | about ten seconds |
| `demo-menu` | the complete firmware with the menu of the demo core: each line of the filters calls `M2M$SET_FILTER` with its number, and after the next start the saved filter comes back | less than a minute |
| `demo-vga` | the picture that the demo core sends: its raster, the sync pulses and both clock enables. `demo-vga-pins` in the group `long` follows it to the VGA connector and compares each pixel in all three VGA modes, in `Standard` also with a menu that covers the whole picture. `demo-vga-full`, in the same group, shows this menu in each mode | about 15 seconds |
| `hdmi-audio-clock` | the number from which the display makes its audio clock is exact on average, in every HDMI mode and after each change of the mode | seconds |
| `mmcm-tables` | the tables of the pixel clocks | seconds |
| `pixel-clock-tables` | each value of `CLK_SEL` loads its table, also when its bits arrive one after the other | half a minute |
| `zoom-window` | which pixels reach the scaler with your numbers in `HDMI_ZOOM_WINDOWS` | about 20 seconds |
| `hdmi-filters` | each of the eight filters, by its number and by its menu line, brings the right mode and the right tables to the scaler, and so do tables of a core. The routines of the firmware run on the simulated QNICE with the real block RAM | about half a minute |
| `video-filters` | `convert.py` makes the tables of the folder again, and both tools refuse wrong tables | seconds |
| `polyphase` | the firmware copies a pair of filter tables from its own memory into the scaler | seconds |
| `interlace` | the scaler puts two fields together, and progressive pictures stay as they are | under a minute |
| `scandoubler` | the plain line doubler with 2, 3, 4 and 10 cycles per pixel: every pixel of every line arrives. Hq2x shows the same picture with 4 and 10 cycles, and with 2 it loses every second pixel | 1 to 4 minutes |
| `analog-adjust` | position and edges of the VGA picture, alone and together with the sync reshaper | about a minute |
| `analog-overscan` | the edges of the VGA picture on the rasters of an interlaced Amiga, of a C64 and on random ones, clock by clock | under a minute |
| `analog-pins` | the moved picture at the pins of the VGA connector, behind the real scandoubler and at 15 kHz, also with pixels of different lengths | about a minute |
| `osm` | the menu in several sizes, pixel by pixel, and on pictures that are smaller than the canvas. `osm-full` takes all nine sizes | about a minute |
| `av-wiring` | the size of the menu, the field flag and the position of the VGA picture arrive in the two pipelines | seconds |
| `menu-size` | the firmware stops if a menu window is larger than the screen or a menu is longer than its window. It uses menus of its own and does not look at yours | seconds |
| `ascal_reset` | a reset in the middle of a write or read request of the scaler, with the HyperRAM | under a minute |
| `video_out_clock` | the HDMI pixel clock during a long press of the button | about 35 seconds |
| `sdram` | the scaler with its frame buffer in the SDRAM and a small picture, also after resets, and who gets which memory on all four boards | about a minute |
| `framebuffer_budget` | the frame buffer of your picture fits in front of the memory of the core, and the assertions stop pictures that are too large | seconds |

Which suite for which change:

| You changed | Run |
| --- | --- |
| the table of the HDMI modes: a new mode or another timing | `hdmi-modes`, `hdmi-audio-clock`, `mmcm-tables`, `pixel-clock-tables`, `flicker-free` |
| `video_modes_pkg.vhd` in another way, `av_pipeline.vhd`, `digital_pipeline.vhd` or `crop.vhd` | `hdmi-modes`, `hdmi-audio-clock`, `zoom-window`, `interlace`, `av-wiring`, `genlock-picture` |
| the lines of the menu that select a mode, and what `mega65.vhd` makes of them | `menu-wiring` |
| `hdmi_flicker_free.vhd` or its thresholds in `av_pipeline.vhd` | `flicker-free`, `core-flicker-free`, and `flicker-free-picture` once before a release |
| the two clocks in `clk.vhd`, the process `p_core_speed` | `core-flicker-free`, `build-tcl` |
| `video_out_clock.vhd` | `mmcm-tables`, `pixel-clock-tables`, `video_out_clock`, `hdmi-modes`, `hdmi-audio-clock` |
| `hdmi_genlock.vhd` or `hdmi_genlock_ref.vhd` | `genlock-picture`, `hdmi-genlock`, and `hdmi-genlock-full` once before a release |
| `ascal.vhd`, for example to a newer version | `ascal_reset`, `sdram`, `interlace`, `genlock-picture`, `flicker-free-picture`, and a long look at real displays |
| `HDMI_ZOOM_WINDOWS` | `zoom-window`, `menu-wiring` |
| `HDMI_VIEW` | `menu-wiring` |
| `filters.asm`, the loader of the tables in `tools.asm`, a table, or a tool that makes the tables | `hdmi-filters`, `polyphase`, `video-filters`, `make-rom` |
| the lines of the filters in the menu, or their list `HDMI_FILTERS` in `m2m-rom.asm` | `demo-menu` |
| `video_fl_o` | `interlace`, `av-wiring` |
| `analog_pipeline.vhd`, `analog_positioner.vhd`, `analog_overscan.vhd` or `vga_sync_reshaper.vhd` | `analog-adjust`, `analog-overscan`, `analog-pins` |
| `scandoubler.v`, `hq2x.sv` or `video_mixer.sv` | `scandoubler`, `analog-pins` |
| `video_overlay.vhd`, `vga_osm.vhd`, `vga_recover_counters.vhd` or the font | `osm`, and `analog-adjust` for the VGA path |

[Testing](testing.md#you-changed-x-run-y) has the other files. `scandoubler-full` and `sdram_full` run the same benches with full-size pictures and take much longer. The other suites with `-full` in their names have more sizes, rasters and pixel rates than the short ones.

What no suite covers: the picture behind a filter, the composite sync of the 15 kHz mode (`csync.sv`, the benches have a simple model of it), and how a real display reacts. On the hardware look at these:

- every HDMI mode that the menu offers, on more than one display,
- a picture that scrolls sideways for a few minutes, once with flicker-free and once in each raw mode. A tear line or a jump shows at once,
- the three VGA modes, `Standard` on a PC monitor and the others on a tube if somebody has one,
- the file browser in every mode, because it uses the whole canvas,
- ten short and ten long presses of the reset button.

## Where to read next

- [Clocks and resets](clocks-and-resets.md): the clock of the core, the second clock for flicker-free, the chain of resets.
- [Memory](memory.md): the HyperRAM, the SDRAM and the frame buffer.
- [The on-screen menu](menu.md): how to add lines and read them in `mega65.vhd`.
- [Recipes](recipes.md): blanking for a core that has only sync, a picture that the user can move.
- [Timing closure](timing-closure.md): constraints and what to do when a build misses its timing.

The files to open first:

| File | What it has |
| --- | --- |
| `CORE/vhdl/main.vhd` | the video signals and the two clock enables of the core |
| `CORE/vhdl/mega65.vhd` | the assignments that turn menu lines into video settings |
| `CORE/vhdl/globals.vhd` | the constants of the table in [The picture of the whole](#the-picture-of-the-whole), each with a comment |
| `M2M/vhdl/av_pipeline/av_pipeline.vhd` | both paths, the way of the settings into their clocks, the memory of the menu |
| `M2M/vhdl/av_pipeline/video_modes_pkg.vhd` | the HDMI modes, the shapes, the presets for the sync pulses |
| `M2M/vhdl/av_pipeline/digital_pipeline.vhd` | the scaler with all its settings, the rectangle, the encoder |
| `M2M/rom/filters.asm` | the eight HDMI filters with their tables, and the routines that switch between them |
| `M2M/vhdl/av_pipeline/analog_pipeline.vhd` | the whole VGA path |
| `M2M/vhdl/hdmi_flicker_free.vhd` | the measurement of the distance for flicker-free |
| `M2M/vhdl/av_pipeline/hdmi_genlock_ref.vhd`, `M2M/vhdl/av_pipeline/hdmi_genlock.vhd` | the raw modes: what has to be known about the picture of the machine, and the control loop |
