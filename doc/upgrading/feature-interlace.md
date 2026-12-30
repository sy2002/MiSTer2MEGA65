# HDMI shows interlaced pictures without flicker

- Kind: feature
- Area: video
- Size: S

## What you get

A machine that sends an interlaced picture draws the lines 0, 2, 4 and so on in one field and the lines 1, 3, 5 in the next one. With a signal that tells the two fields apart, the scaler puts them together in its frame buffer, and HDMI shows one steady picture with the full number of lines.

Without it the scaler takes every field for a whole picture. Lines jump up and down, and fine text shimmers.

## Who needs it

Cores of machines with an interlaced mode, for example the Amiga. For all other cores nothing changes: they leave the signal at `'0'`, and the bench shows that the scaler then writes and shows exactly the same as before.

## Does your core have it?

```
grep -n -E "INTER *=> *true" M2M/vhdl/av_pipeline/digital_pipeline.vhd
grep -c -E "(video_fl_[io]|i_fl) *=> *video_fl" M2M/vhdl/av_pipeline/digital_pipeline.vhd M2M/vhdl/av_pipeline/av_pipeline.vhd M2M/vhdl/framework.vhd M2M/vhdl/top_mega65-r*.vhd
```

You have it if the first command prints a line and the second one prints the number 1 for `digital_pipeline.vhd` and `framework.vhd` and 2 for each board top. These are the lines that lead the signal from your core to the scaler. For `av_pipeline.vhd` the number is 2 if your core has the card `feature-screen-center.md`, otherwise 1. A smaller number means that a line is missing, and then an interlaced picture flickers. If the first command prints nothing and all numbers are 0, your core does not have it. AExp has it.

## Files

- `M2M/vhdl/av_pipeline/digital_pipeline.vhd` (`INTER => true` and `i_fl` at the scaler)
- `M2M/vhdl/av_pipeline/av_pipeline.vhd`, `M2M/vhdl/framework.vhd`, `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd` (the way of the signal)
- `CORE/vhdl/mega65.vhd` (port `video_fl_o`)
- `M2M/vhdl/tests/hdmi/`

## How to take it over

1. Take the changes of the files above. `ascal.vhd` needs none: it could always do this. This table has every line:

```
mega65.vhd            port                             video_fl_o
                      assignment                       video_fl_o <= ...
board tops            signal                           video_fl
                      port map of i_framework          video_fl_i => video_fl
                      port map of MEGA65_Core          video_fl_o => video_fl
framework.vhd         port                             video_fl_i
                      port map of i_av_pipeline        video_fl_i => video_fl_i
av_pipeline.vhd       port                             video_fl_i
                      port map of i_digital_pipeline   video_fl_i => video_fl_i
                      port map of i_analog_pipeline    video_fl_i => video_fl_i   (*)
digital_pipeline.vhd  port                             video_fl_i
                      generic map of i_ascal           INTER      => true
                      port map of i_ascal              i_fl       => video_fl_i
```

(*) Only with the card `feature-screen-center.md`: the overscan of the analog picture needs the signal, too. There the port has no default, and a missing line stops the build.

All other ports here have a default, and `i_ascal` has the two lines already, with `false` and `'0'`. So if you forget a line with `=>` or the assignment, the core builds without a message, and an interlaced picture flickers as before. If the declaration of a port or of the signal is missing, the build stops.

2. In your core, connect `video_fl_o` to the field signal of the MiSTer core. MiSTer calls it `VGA_F1` (in Minimig it comes from `field1`). It belongs to the clock domain of the video output.
3. The signal is `'0'` while the core sends the lines 0, 2, 4 and `'1'` while it sends 1, 3, 5. If it is the wrong way round, neighboring lines are swapped, and slanted edges look like a saw.
4. It changes between two fields, somewhere in the vertical blanking. It must stand still while the picture is progressive: the scaler takes the picture for interlaced as long as the signal changes, and for three fields longer.
5. The size of the picture is `VGA_DX` x `VGA_DY` in `globals.vhd`. `VGA_DY` has to count the lines of both fields, because the frame buffer is made for that.

Good to know:

- The picture on HDMI has to be at least twice as high as a field. Otherwise the scaler shows single fields, and the flicker is back. In 720p this is always true for PAL and NTSC. A field with 288 lines does not fit into "576p 5:4", where the picture has 540 rows.
- Things that move show a comb at their edges, as on MiSTer.
- The analog output does not put the fields together. The scandoubler doubles each field by itself, so an interlaced picture still flickers on a VGA monitor. In a 15 kHz mode the monitor gets the fields as the core sends them.
- Do not switch on triple buffering of the scaler for it. It needs three frame buffers of 2 MB.

## Test

`python3 run_tests.py interlace` (nvc, less than a minute). It sends progressive and interlaced pictures through `framework.vhd` and the real scaler, and it checks each row of the HDMI picture. A second run with `INTER => false` shows the flicker and proves that progressive pictures are the same in both. The bench starts at the ports of `framework.vhd`, so it does not see a missing line in a board top. The command above and the suite `board-tops` (card `tool-board-top-lint.md`) do.

The test puts a value of its own into `HDMI_VIEW` in `globals.vhd`, and it uses `M2M/tools/vhdl_reader.py`. So it needs `feature-hdmi-view.md` together with `feature-hdmi-mode-table.md`, and `tool-board-top-lint.md`. Interlace itself does not need these cards. In a core without them leave the test out.

On hardware: switch the machine to an interlaced still picture, for example the Workbench of an Amiga in 640 x 512. The text has to stand still.

## Origin

AExp, the Amiga 500 core, commit `29c1aa2`, tag `M2M-UPSTREAM interlace`. In use on hardware since its first release.
