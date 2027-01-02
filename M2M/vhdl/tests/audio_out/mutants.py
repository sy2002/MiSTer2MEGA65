#!/usr/bin/env python3
"""Mutants of the bench audio_out: every check of the bench has to be able to fail.

    mutants.py [--keep] [<mutant> ...]

Each mutant is a copy of the eight source files that the bench reads or compiles, with one change.
stage.py has to reject it with the checks that the mutant names. The unchanged copy runs first as the
control and has to pass. Nothing in the repository is changed.

Environment: JOBS (default 1) runs that many simulations at the same time; IVERILOG and VVP as for
run.sh. One simulation takes one to three minutes. Ends with "RESULT: PASS" (exit status 0) or
"RESULT: FAIL ..." (exit status 1).

done by sy2002 in 2026 and licensed under GPL v3
"""
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.environ.get("REPO", os.path.abspath(os.path.join(HERE, "..", "..", "..", "..")))

AV = "M2M/vhdl/av_pipeline/av_pipeline.vhd"
DP = "M2M/vhdl/av_pipeline/digital_pipeline.vhd"
STAGE = "M2M/vhdl/av_pipeline/audio_out.v"
FW = "M2M/vhdl/framework.vhd"
IIR = "M2M/vhdl/controllers/MiSTer/iir_filter.v"
DAC = "M2M/vhdl/controllers/M65/audio.vhd"
GLOBALS = "CORE/vhdl/globals.vhd"
CLK = "M2M/vhdl/clk_m2m.vhd"
FILES = (AV, DP, STAGE, FW, IIR, DAC, GLOBALS, CLK)

# name: (what it is, the checks that have to reject it, [(file, old text, new text), ...])
# Each old text has to occur exactly once in its file.
MUTANTS = {
    "divide_512": ("sample_rate '0': the stage divides its clock by 512, 24,000 samples per second",
                   ("rate", "mirror", "response"),
                   [(AV, "sample_rate => '1',", "sample_rate => '0',")]),
    "clock_24576": ("the audio clock of MiSTer with our sample_rate: the stage makes 96,000 samples",
                    ("consumers", "rate"),
                    [(FW, "G_AUDIO_CLOCK_RATE      => 12_288_000,", "G_AUDIO_CLOCK_RATE      => 24_576_000,"),
                     (CLK, "CLKFBOUT_MULT_F      => 48.000,", "CLKFBOUT_MULT_F      => 96.000,")]),
    "clock_unlike": ("the clock generator makes another clock than framework.vhd says",
                     ("setup",),
                     [(CLK, "CLKOUT0_DIVIDE_F     => 78.125,", "CLKOUT0_DIVIDE_F     => 78.250,")]),
    "hdmi_96k": ("HDMI takes 96,000 samples per second",
                 ("consumers", "rate"),
                 [(DP, "HDMI_PCM_SAMPLING    : natural := 48_000;", "HDMI_PCM_SAMPLING    : natural := 96_000;")]),
    "dac_96k": ("the DAC of R4 to R6 takes a sample every 128 clocks",
                ("consumers",),
                [(DAC, "signal fs_counter : integer range 0 to 255;", "signal fs_counter : integer range 0 to 127;"),
                 (DAC, "if fs_counter /= 255 then", "if fs_counter /= 127 then")]),
    "divide_511": ("the divider of the stage counts 511 clocks",
                   ("rate",),
                   [(STAGE, "add  <= 2'd1 << sample_rate;", "add  <= 2'd1;")]),
    "mute_half": ("the start-up mute does not follow sample_rate: 0.17 s",
                  ("mute",),
                  [(STAGE, "if(!dly2[13+sample_rate])", "if(!dly2[13])")]),
    "blocker_15hz": ("the DC blocker keeps the coefficient of the slow sample rate: corner at 15 Hz",
                     ("blocker",),
                     [(IIR, "sample_rate ? {{10{y[39]}}, y[39:10]}", "sample_rate ? {{09{y[39]}}, y[39:09]}")]),
    "blocker_off": ("no DC blocker",
                    ("dc", "blocker"),
                    [(IIR, "assign dout = mute ? 16'd0 : y[38:23];", "assign dout = mute ? 16'd0 : din;")]),
    "blocker_right_off": ("the right channel goes around its DC blocker",
                          ("dc", "blocker"),
                          [(STAGE, ".core_audio(adr),", ".core_audio(a_en2 ? acr : 16'd0),")]),
    "blocker_right_15hz": ("only the right DC blocker has its corner at 15 Hz",
                           ("blocker",),
                           [(STAGE, "DC_blocker dcb_r\n(\n\t.clk(clk),\n\t.ce(sample_ce),\n\t.sample_rate(sample_rate),",
                             "DC_blocker dcb_r\n(\n\t.clk(clk),\n\t.ce(sample_ce),\n\t.sample_rate(1'b0),")]),
    "channels": ("the low-pass hands out left and right swapped",
                 ("crosstalk",),
                 [(IIR, "if (sample_ce) out <= {out_l, out_r};", "if (sample_ce) out <= {out_r, out_l};")]),
    "tap_weight": ("bit 1 of a scale factor of the low-pass weighs 1/4 instead of 1/8",
                   ("formula",),
                   [(IIR, "if(cx[1]) x_mul =  x_mul + {{3{x[39]}}, x[39:3]};",
                     "if(cx[1]) x_mul =  x_mul + {{2{x[39]}}, x[39:2]};")]),
    "cx1_2": ("audio_cx1 = 2 instead of 3, the default of MiSTer: 0.4 dB quieter",
              ("response",),
              [(GLOBALS, "constant audio_cx1      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(3, 8));",
                "constant audio_cx1      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(2, 8));")]),
    "filter_half": ("the low-pass runs at half its rate: corner at 10 kHz",
                    ("response",),
                    [(GLOBALS, "std_logic_vector(to_signed(7056000, 32));", "std_logic_vector(to_signed(3528000, 32));")]),
    "att_6db": ("audio_att = 1: 6 dB quieter",
                ("response",),
                [(GLOBALS, 'constant audio_att      : std_logic_vector( 4 downto 0) := "00000";',
                  'constant audio_att      : std_logic_vector( 4 downto 0) := "00001";')]),
    "mix_mono": ("audio_mix = 3: the mixer of the stage blends the channels",
                 ("crosstalk",),
                 [(GLOBALS, 'constant audio_mix      : std_logic_vector( 1 downto 0) := "00";',
                   'constant audio_mix      : std_logic_vector( 1 downto 0) := "11";')]),
    "unsigned": ("is_signed '0': the stage takes the samples as unsigned",
                 ("rest",),
                 [(AV, "is_signed   => '1',", "is_signed   => '0',")]),
    "clock_video": ("the stage runs on the video clock",
                    ("setup",),
                    [(AV, "clk         => audio_clk_i,", "clk         => video_clk_i,")]),
    "hdmi_half": ("HDMI takes half of HDMI_PCM_SAMPLING",
                  ("setup",),
                  [(DP, "dst_speed_i => HDMI_PCM_SAMPLING,", "dst_speed_i => HDMI_PCM_SAMPLING / 2,")]),
    "left_is_right": ("the right samples wired to both inputs of the stage",
                      ("setup",),
                      [(AV, "core_l      => audio_left_i,", "core_l      => audio_right_i,")]),
}


def run_one(work, name):
    """Returns (name, verdict line, ok)."""
    src = os.path.join(work, name, "src")
    build = os.path.join(work, name, "build")
    os.makedirs(build)
    for rel in FILES:
        os.makedirs(os.path.dirname(os.path.join(src, rel)), exist_ok=True)
        shutil.copy(os.path.join(REPO, rel), os.path.join(src, rel))
    want = ()
    if name != "control":
        what, want, edits = MUTANTS[name]
        for rel, old, new in edits:
            path = os.path.join(src, rel)
            with open(path) as f:
                s = f.read()
            if s.count(old) != 1:
                return name, f"mutant '{name}': pattern found {s.count(old)} times in {rel} (expected once): {old!r}", False
            with open(path, "w") as f:
                f.write(s.replace(old, new))
    r = subprocess.run([sys.executable, os.path.join(HERE, "stage.py"), "--repo", src, "--build", build],
                       capture_output=True, text=True)
    out = r.stdout + r.stderr
    with open(os.path.join(work, name, "stage.log"), "w") as f:
        f.write(out)
    m = re.search(r"^RESULT: (PASS|FAIL (.*))$", out, re.M)
    if not m:
        return name, f"'{name}': stage.py gave no result", False
    failed = (m.group(2) or "").split()
    if name == "control":
        ok = not failed
        return name, "control (the unchanged sources): " + ("passes" if ok else "FAILS: " + " ".join(failed)), ok
    if not failed:
        return name, f"mutant '{name}' NOT DETECTED ({what})", False
    missing = [c for c in want if c not in failed]
    if missing:
        return name, (f"mutant '{name}' rejected by {', '.join(failed)}, "
                      f"but not by {', '.join(missing)} ({what})"), False
    return name, f"mutant '{name}' rejected by {', '.join(failed)} ({what})", True


def main():
    args = sys.argv[1:]
    keep = "--keep" in args
    names = [a for a in args if a != "--keep"]
    unknown = [n for n in names if n not in MUTANTS]
    if unknown:
        print("unknown mutant(s): " + " ".join(unknown) + "\navailable: " + " ".join(MUTANTS))
        return 2
    names = ["control"] + (names or list(MUTANTS))
    jobs = max(1, int(os.environ.get("JOBS", "1")))
    work = tempfile.mkdtemp(prefix="tb_audio_out_mutants.")
    print(f"=== {len(names) - 1} mutants of the output stage and its instance, {jobs} at a time")
    bad = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        for name, line, ok in pool.map(lambda n: run_one(work, n), names):
            print("  " + line, flush=True)
            if not ok:
                bad.append(name)
    if keep:
        print("work directory kept: " + work)
    else:
        shutil.rmtree(work, ignore_errors=True)
    if bad:
        print("RESULT: FAIL " + " ".join(bad))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
