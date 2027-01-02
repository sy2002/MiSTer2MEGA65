# HDMI modes with 59.94 Hz for machines with an NTSC picture

- Kind: feature
- Area: video
- Size: M

## What you get

Two more HDMI modes: 720p at 59.94 Hz (`C_VIDEO_HDMI_16_9_5994`) and 480p at 59.94 Hz for a 5:4 monitor (`C_VIDEO_HDMI_5_4_5994`). With `C_VIDEO_HDMI_720_5994`, which is 480p at 59.94 Hz for a 4:3 monitor, there is one mode for each kind of display, like the three modes at 50 Hz.

A machine with an NTSC picture runs near 59.94 Hz. If HDMI runs at 60 Hz, "flicker-free" has to bend the speed of the machine further, and without it the picture tears more often.

## Who needs it

Every core of a machine with NTSC.

## Does your core have it?

```
grep -n "C_HDMI_720p_5994" M2M/vhdl/av_pipeline/video_modes_pkg.vhd
grep -nF "CLK_KHZ + audio_cts_inc" M2M/vhdl/av_pipeline/digital_pipeline.vhd
```

The first command is about the mode, the second one about its audio clock (step 2). No line: your core does not have it. C64MEGA65 has both, but its record says 74167 without a fraction.

## Files

- `M2M/vhdl/av_pipeline/video_modes_pkg.vhd`
- `M2M/vhdl/av_pipeline/digital_pipeline.vhd` (the process `p_pcm_acr`, the assignment of `audio_pcm_cts` and two signals)
- `M2M/vhdl/controllers/HDMI/video_out_clock.vhd` (only comments, if your clock tables are repaired already)

## How to take it over

1. Take the card `feature-hdmi-mode-table.md` first. Then this card is the record `C_HDMI_720p_5994`, two names in `video_mode_type` and two rows in `C_VIDEO_MODES`, and the audio clock of step 2.
2. HDMI has no audio clock. The display makes it from the pixel clock and the number CTS, which is the pixel clock in kHz. The new pixel clock is 74166 2/3 kHz. With a rounded CTS the display would play 0.2 samples per second less than it gets, so about every 5 seconds there is one too many. That is why the display gets 74166 in one packet and 74167 in the next two. Take these parts:
   - `video_modes_pkg.vhd`: the fields `CTS_FRAC_N` and `CTS_FRAC_D` of `video_modes_t`. Add them to every record of your core: 0 and 1 if the pixel clock is a whole number of kHz.
   - `digital_pipeline.vhd`: the signals `audio_cts_acc` and `audio_cts_inc`, the process `p_pcm_acr`, which calculates them, and the check `gen_assert_cts_frac`.
   - `digital_pipeline.vhd`, outside of the process: the assignment `audio_pcm_cts <= ... CLK_KHZ + audio_cts_inc ...`. It sends the result. Without this line the core builds, but every packet says 74166, which is worse than the rounded number.
3. The mode 720p at 59.94 Hz uses the pixel clock with the selector `110` (`0110` in the template, whose selector has 4 bits). Cores that took their `M2M/` before 2026-10-23 have a wrong table there and would get no picture: take the card `fix-pixel-clock-tables.md` first. `python3 M2M/tools/mmcm_tables.py check` (card `tool-mmcm-tables.md`) tests the tables.
4. Add menu lines and select the modes in `CORE/vhdl/mega65.vhd`: in the template with an entry in each of the lists `C_HDMI_60_LINES` and `C_HDMI_60_MODES` (`fix-video-mode-decoder.md`), in V2.0.1 with one more branch in the chain of `qnice_video_mode_o`. The C64 core shows the 50 Hz modes when the machine runs in PAL and the 59.94 Hz modes when it runs in NTSC.
5. If your core uses "flicker-free", its two clock speeds have to lie around the frame rate of the mode: 59.933 Hz in 720p (the pixel clock is 74.1667 MHz, not the 74.176 MHz of the standard), 59.940 Hz in 480p.
6. The 480p modes show 480 rows. A menu that is made for more rows needs a smaller size there.

C64MEGA65 has a mode `C_VIDEO_HDMI_4_3_5994`. It is the same as `C_VIDEO_HDMI_720_5994`.

## Test

`python3 run_tests.py hdmi-modes hdmi-audio-clock mmcm-tables` (nvc, seconds). The first one checks frame rate and picture shape of every mode, the second one that the average of CTS is exactly right in every mode, the third one the registers of the pixel clocks.

The first two expect all fifteen modes of the template, so they pass only when your core also has the raw modes with the field `GENLOCK` and the function `video_mode_raw`, see step 7 of `feature-hdmi-mode-table.md`. The section "Test" of that card says what else `hdmi-modes` needs. In a core with fewer modes both say FAIL although your change is right.

## Origin

C64MEGA65, commits `1066fb60`, `e55fac75` and `49467375` (C64MEGA65 issue #181). Two testers of that core confirmed them on hardware. The fraction of CTS is from commit `96df5057` of that core, which uses it for its modes at the frame rate of the C64 and sends a rounded CTS in 720p at 59.94 Hz.
