# Three wrong tables of the HDMI pixel clock

- Kind: fix
- Area: video
- Size: S

## What goes wrong without it

`M2M/vhdl/controllers/HDMI/video_out_clock.vhd` makes two clocks for HDMI: the pixel clock and the clock that sends the bits, which has to be exactly five times as fast. The input `sel` selects one of eight tables with register values. Three of them have wrong values:

```
sel   nominal clock example             the fast clock is
100   25.175 MHz     640x480 59.94 Hz   35 times the pixel clock
101   27.027 MHz     720x480 60 Hz      40 times the pixel clock
110   74.176 MHz    1280x720 59.94 Hz   10 times the pixel clock
```

The clocks in this list are the ones of the standard. The right tables come close to them: 25.179, 27.031 and 74.167 MHz.

A mode that uses one of these tables shows no picture on any monitor.

## Who needs it

Every core that uses one of the three clocks. You need them when you add modes with 59.94 Hz, the frame rate of NTSC, or 720x480 pixels at exactly 60 Hz. The seven HDMI modes of M2M V2.0.1 do not use them: its mode with 720x480 pixels at 59.94 Hz runs with 27.000 MHz.

## Does your core have it?

Run these two commands in the root of your core:

```
grep 'when x"[8AC]3"' M2M/vhdl/controllers/HDMI/video_out_clock.vhd
grep -E 'CLK_SEL *=> "0*(100|101|110)"' M2M/vhdl/av_pipeline/video_modes_pkg.vhd
```

The first command prints one line for each of the three tables. If `x"00C0"` stands in a line, that table is wrong. If it is `x"0080"` for `x"83"` and `x"0000"` for `x"A3"` and `x"C3"`, the tables are right.

The second command prints the modes that use one of these tables. No output means that your core does not use them today. C64MEGA65, for example, uses the third table for 1280x720 pixels at 59.94 Hz.

## Files

`M2M/vhdl/controllers/HDMI/video_out_clock.vhd`

## How to take it over

Replace the lines with these five addresses:

```vhdl
          when x"83" => data := x"09" & x"0080" & x"8000";  -- CLKOUT0 Register 2
          when x"A3" => data := x"09" & x"0000" & x"8000";  -- CLKOUT0 Register 2
          when x"A5" => data := x"0B" & x"0000" & x"8000";  -- CLKOUT1 Register 2
          when x"C3" => data := x"09" & x"0000" & x"8000";  -- CLKOUT0 Register 2
          when x"C5" => data := x"0B" & x"0000" & x"8000";  -- CLKOUT1 Register 2
```

Do not change the lines `x"63"` and `x"65"`, although they have the same values as the wrong ones. They belong to the table for 148.5 MHz and are right there.

## Test

`python3 M2M/tools/mmcm_tables.py check` calculates all tables again and compares them. The card `tool-mmcm-tables.md` describes this tool. If your core does not have it, run it in a copy of the template and name the file of your core. Without the option `--vhdl` it checks the file next to it:

```
python3 M2M/tools/mmcm_tables.py check --vhdl <your core>/M2M/vhdl/controllers/HDMI/video_out_clock.vhd
```

## Origin

MiSTer2MEGA65, commit `3cc747a` (2026-10-23) by sy2002, found with the NTSC modes of C64MEGA65.
