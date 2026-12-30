# The output stage behind "Audio improvements"

The template's menu item "Audio improvements" sends the sound of the core through MiSTer's output stage `M2M/vhdl/av_pipeline/audio_out.v` before HDMI and the DAC take their 48,000 samples per second. The stage has a low-pass, which keeps false tones out of the sampled sound, and a DC blocker, which removes the offset that many sound chips have.

The stage makes its sample rate from its clock with a fixed divider: 512 with `sample_rate` at `'0'`, 256 with `'1'`. MiSTer runs it at 24.576 MHz, M2M at 12.288 MHz. So M2M needs the divider 256. With the wrong one the build is fine and no tool complains. You only hear it, as mirror tones and a loss of treble. This bench checks that the stage, as `av_pipeline.vhd` instantiates it, delivers one clean sample for every sample that HDMI and the DAC take.

## How to run

```
M2M/vhdl/tests/audio_out/run.sh [--keep]
M2M/vhdl/tests/audio_out/mutants.py [--keep] [<mutant> ...]
```

Both need Icarus Verilog (`iverilog` and `vvp` in the `PATH`, or `$IVERILOG` and `$VVP`) and Python 3. `run.sh` takes one to three minutes. `--keep` keeps the build folder with the samples, the logs and the parameters that were read from the sources.

`mutants.py` proves that the bench can fail: it changes copies of the sources in 21 ways, and the bench has to find each change. That is one simulation for each change; `JOBS` sets how many of them run at the same time (default 1).

## What is real and what is a model

- Real: `audio_out.v` and `M2M/vhdl/controllers/MiSTer/iir_filter.v`. `stage.py` reads the generic and the inputs of the instance `i_audio_out` from the sources before every run: `sample_rate`, `is_signed` and the wiring from `av_pipeline.vhd`, `G_AUDIO_CLOCK_RATE` from `framework.vhd`, which has to be the frequency that `i_clk_audio` in `clk_m2m.vhd` makes, and the `audio_*` coefficients from `CORE/vhdl/globals.vhd`.
- Model of the sound source: a chip that puts out a new value 985,248 times per second. On the left two tones of 1 kHz and 11 kHz on an offset of 7680, on the right one tone of 15 kHz on an offset of -7680. After the tones both offsets make a step, in opposite directions.
- Model of the consumers: one sample every 256 clocks. `stage.py` computes the 256 from `HDMI_PCM_SAMPLING` in `digital_pipeline.vhd` and the audio clock, and compares it with the DAC driver `M2M/vhdl/controllers/M65/audio.vhd` of R4 to R6.
- The bench starts the registers of the stage at 0, as the FPGA does. A simulator would start some of them at X.

## What is checked

`RESULT: FAIL` prints the names of the failed checks.

| Check | What it means |
|---|---|
| `consumers` | HDMI and the DAC take their samples at the same rate |
| `rate` | the stage hands out one new sample for each one that is taken: none goes out twice, none is lost |
| `mute` | the output is silent for the first 0.34 seconds after the reset |
| `formula` | the level of each tone fits a formula of the stage, computed from the coefficients (`stage_gain` in `stage.py`) |
| `response` | the level of each tone is within 0.1 dB of the table below |
| `mirror` | no tone at 24 kHz minus the frequency of a tone, the mark of a stage that runs at half the sample rate |
| `rest` | everything in the output that is not one of the tones is at least 40 dB below them |
| `dc` | the offset is gone, on each channel |
| `crosstalk` | the tones of one channel do not appear in the other one |
| `blocker` | after a step of the offset the output of each channel falls to 1/e within 1024 samples (7.5 Hz) |
| `setup` | the sources look as `stage.py` expects them, and the simulation ran to its end |

What the stage does to a tone, with the coefficients of the template (the defaults of MiSTer's `sys_top.v`):

| Tone | 1 kHz | 5 kHz | 10 kHz | 11 kHz | 15 kHz | 20 kHz |
|---|---|---|---|---|---|---|
| Level | -0.24 dB | -0.20 dB | -0.21 dB | -0.29 dB | -1.36 dB | -5.02 dB |

## When you change the coefficients

A core brings the `audio_*` constants of its own MiSTer core. Then the levels change and `response` fails, while `formula` has to pass. Put the new levels into `RESPONSE_DB` in `stage.py`: the bench prints them, and the formula next to them. The formula knows scale factors `cx0` to `cx2` from 0 to 7 and `audio_mix` at `"00"`. If you use others, or if you take the stage out of your core, delete this bench.

## What it does not cover

- The switch itself, `select_or_mute_audio` in `av_pipeline.vhd`, which passes the raw samples while "Audio improvements" is off.
- The clock domain crossing in front of the stage, the audio packets of HDMI, the driver of the DAC, and `pcm_to_pdm.vhdl` of the R3.
- The clamps of the stage: the tones stay below two thirds of the full scale.
- How it sounds. Listen on the hardware, on HDMI and on the jack.

## The remaining differences to MiSTer

- The low-pass runs at 6.144 MHz per channel instead of 7.056 MHz, because the audio clock is slower. Its corner is at about 18 kHz instead of 20.6 kHz.
- `sample_rate` also selects the start-up mute and the coefficients of the DC blocker. The mute lasts 0.34 instead of 0.17 seconds, and the corner of the DC blocker is at 7.5 instead of 15 Hz.
