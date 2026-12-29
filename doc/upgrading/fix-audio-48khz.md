# "Audio improvements" delivers 48,000 samples per second

- Kind: fix
- Area: audio
- Size: S

## What goes wrong without it

With the menu item "Audio improvements" on, the sound loses treble (3 dB at 12 kHz, more above) and gets false tones: a tone of 15 kHz also sounds at 9 kHz. Snare drums and other bright sounds are too soft.

The item sends the sound through MiSTer's output stage `audio_out.v`, which divides its clock by a fixed 512. MiSTer runs it at 24.576 MHz and gets 48,000 samples per second. M2M runs it at 12.288 MHz and gets 24,000, so HDMI and the DAC take every sample twice.

A second, small error is fixed with it: the filter coefficient `audio_cx1` was 2 instead of MiSTer's 3, which made the sound 0.4 dB quieter.

## Who needs it

Every core that uses `audio_out.v`, which means every core that ever sets `qnice_audio_filter_o` to `'1'`.

## Does your core have it?

```
grep -n "sample_rate =>" M2M/vhdl/av_pipeline/av_pipeline.vhd
grep -n "div = 0" M2M/vhdl/av_pipeline/audio_out.v
grep -n "constant audio_cx1" CORE/vhdl/globals.vhd
```

The first two lines answer for the sample rate. Your core has the fix if the first line shows `'1'` and the second one `reg [8:0]`, or if the first line shows `'0'` and the second one `reg [7:0]`. With `'0'` and `reg [8:0]` it has the defect.

The third line answers for the second error, the sound level. It should show 3, unless `sys/sys_top.v` of your MiSTer core has another value. C64MEGA65, for example, has the right sample rate and still 2 here.

## Files

- `M2M/vhdl/av_pipeline/av_pipeline.vhd`
- `CORE/vhdl/globals.vhd`
- `M2M/vhdl/tests/audio_out/`

## How to take it over

1. At the instance `i_audio_out` in `av_pipeline.vhd` set `sample_rate => '1'`. The stage then divides its clock by 256. MiSTer's file stays as it is.
2. If your core has the shorter divider `reg [7:0] div` in `audio_out.v` instead, it is fixed in another way. Do not take both, that would be 96,000 samples per second.
3. Compare the `audio_*` constants in `CORE/vhdl/globals.vhd` with `sys/sys_top.v` of your MiSTer core. If you use MiSTer's defaults, `audio_cx1` is 3.
4. If you have changed the audio clock, `sample_rate` has to follow: clock divided by 512 (`'0'`) or by 256 (`'1'`) has to be 48,000.

`sample_rate` also selects the coefficients of the DC blocker and the length of the start-up mute. Its corner is at 7.5 Hz (MiSTer: 15 Hz) and the mute lasts 0.34 seconds (MiSTer: 0.17). Nobody hears this.

## Test

`M2M/vhdl/tests/audio_out/run.sh` (Icarus Verilog, one to three minutes) runs the real stage with the wiring and the coefficients of your sources. If your coefficients differ from MiSTer's defaults, put your levels into `RESPONSE_DB` of `stage.py`, see the `README.md` next to it.

On hardware: switch "Audio improvements" on and off during bright music. Apart from the lost false tones the sound stays nearly the same.

## Origin

Found by ear in gbc4mega65, the Game Boy Color core (commit `0266e23`), and fixed and measured in C64MEGA65 (commits `b9d9eec6` and `b2224ca2`). Issue #86.
