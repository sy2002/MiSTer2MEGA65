# A reset while the HDMI scaler writes no longer blocks the HyperRAM

- Kind: fix
- Area: video, memory
- Size: S

## What goes wrong without it

After a press of the reset button QNICE hangs (no menu, no keyboard), or the HDMI picture stays black or shows stripes, while the rest keeps working. Another short press often helps, or only a power cycle. It happens now and then, in one core at every second reset, in another one at every tenth.

The scaler `ascal.vhd` writes the picture into the HyperRAM in bursts of 64 words. Its reset clears everything except the write request. The memory leaves the reset one clock before the scaler does, takes the old request for a new burst, gets 8 words of it and waits for the other 56. From then on the reads of the core, of QNICE and of the scaler itself can get lost.

## Who needs it

Every core.

## Does your core have it?

```
grep -nE -- "--(avl_write_i|i_wr)<='0';" M2M/vhdl/av_pipeline/ascal.vhd
```

Two lines of output: the two assignments are commented out and your core has the defect. No output: your core has the fix.

## Files

- `M2M/vhdl/av_pipeline/ascal.vhd`
- `M2M/vhdl/tests/ascal_reset/`

## How to take it over

1. Enable `i_wr<='0';` in the reset branch of the process `InAT` and `avl_write_i<='0';` in the reset branch of the process `Avaloir`.
2. The fix needs the scaler and the HyperRAM to be reset together. In M2M they are: `clk_m2m.vhd` feeds the reset of the core into the reset of the HyperRAM, and `digital_pipeline.vhd` resets the scaler with it. Do not separate them. The scaler also takes `video_rst_o` of your core as a reset. If your core pulses that signal alone, while the HyperRAM keeps running, it still cuts a burst.
3. Look at the first seconds of the HDMI picture after power-on. On the MegaPET the fix shows colored stripes there for about a second: probably memory that nobody has written yet.

The watchdog in `qnice2hyperram.vhd` is no replacement. It rescues a lost read of QNICE, not a memory that waits for words.

## Test

`M2M/vhdl/tests/ascal_reset/run.sh` (nvc, about half a minute). It simulates the real files from the scaler down to the HyperRAM controller, presses reset at 128 different clocks from the start of a write request (84 of them inside it) and 32 times at a read request, and checks that the scaler requests nothing during the reset, that every burst is complete, that QNICE and the core get their data, and that the picture comes back. It also proves that it finds the defect when the two lines are missing, and when the reset of `avl_read_i` is missing.

On hardware: press the reset button 30 times and open the menu each time.

## Origin

Found on hardware by Rhialto in the MegaPET (issue #59) and again by 0xa000 on two boards, a MEGA65 R6 and a QMTECH Wukong (pull request #75). MJoergen found the two lines. The MegaPET has them since April 2025 (`Rhialto/PET_MEGA65`, commit `f1ce8dd`).
