#!/usr/bin/env python3
"""audio_out: builds, runs and judges the bench of MiSTer's output stage ("Audio improvements").

    stage.py --repo <repository> --build <folder>

Reads how av_pipeline.vhd instantiates audio_out.v (generic, sample_rate, coefficients), how fast the
audio clock is and how fast HDMI and the DAC take samples, writes tb_audio_out_params.vh, runs
tb_audio_out.v with Icarus Verilog and judges samples.txt and changes.txt. The judge knows the stage
from a formula of its own (stage_gain), not from the Verilog code. Ends with "RESULT: PASS" (exit
status 0) or "RESULT: FAIL ..." (exit status 1).

Environment: IVERILOG and VVP (default: iverilog and vvp from the PATH).
Details: README.md in this folder.

done by sy2002 in 2026 and licensed under GPL v3
"""
import argparse
import cmath
import math
import os
import re
import subprocess
import sys
from fractions import Fraction

HERE = os.path.dirname(os.path.abspath(__file__))

# The sound source: a chip that puts out a new value this many times per second (the SID of a C64)
SOURCE_RATE = 985248

# Stimulus, in samples of the consumer after the start. The stage mutes its output for the first 2^14 of
# its samples; the tone window starts when the filters have settled after that.
RESET_CLOCKS = 16
K_WIN = 17600          # start of the tone window
N_WIN = 4800           # its length: a tenth of a second at 48 kHz, so every multiple of 10 Hz fits exactly
K_TONE_END = K_WIN + N_WIN
K_STEP = K_TONE_END + 300
K_END = K_STEP + 1400
TONES_L = ((1000, 6000), (11000, 6000))    # (Hz, amplitude)
TONES_R = ((15000, 8000),)
DC_L = 7680            # many sound chips put out their sound on an offset
DC_R = -7680           # the same offset with the other sign, so that each channel shows its own blocker
STEP_L = 8000          # steps of the offsets, for the DC blockers
STEP_R = -8000

# What "Audio improvements" does to a tone, in dB relative to the raw signal. README.md has the same
# numbers. If you change the stage or its coefficients on purpose, change them here and there.
RESPONSE_DB = {1000: -0.24, 11000: -0.29, 15000: -1.36}

TOL_FORMULA_DB = 0.05      # stage against the formula
TOL_RESPONSE_DB = 0.10     # stage against RESPONSE_DB
MIRROR_DB = -50.0          # a mirror tone or image, relative to its tone
REST_DB = -40.0            # everything that is not one of the tones, relative to the tones
CROSSTALK_DB = -60.0       # a tone of the other channel, relative to that tone
DC_MAX = 8                 # mean of the output in the tone window, in 16-bit steps
MUTE_SAMPLES = 16384       # the start-up mute: 0.34 s
MUTE_SLACK = 16
DECAY = (1.0 - 2.0 ** -10) ** 1024    # the DC blocker after 1024 samples: corner at 7.5 Hz
TOL_DECAY = 0.01


class Fail(Exception):
    pass


def read(repo, rel):
    with open(os.path.join(repo, rel)) as f:
        return f.read()


def strip_comment(line):
    return line.split("--", 1)[0]


def one(pattern, text, what, flags=re.M):
    m = re.findall(pattern, text, flags)
    if len(m) != 1:
        raise Fail(f"{what}: found {len(m)} times (expected once)")
    return m[0]


def instance(repo):
    """The associations of the instance i_audio_out in av_pipeline.vhd as a dict."""
    lines = read(repo, "M2M/vhdl/av_pipeline/av_pipeline.vhd").splitlines()
    start = [i for i, l in enumerate(lines) if re.match(r"\s*i_audio_out\s*:\s*audio_out\b", l)]
    if len(start) != 1:
        raise Fail(f"av_pipeline.vhd: found {len(start)} instances i_audio_out (expected 1)")
    end = [i for i in range(start[0], len(lines)) if re.match(r"\s*\);\s*--\s*i_audio_out\b", lines[i])]
    if not end:
        raise Fail("av_pipeline.vhd: the end line ); -- i_audio_out is missing")
    assoc = {}
    for l in lines[start[0] + 1:end[0]]:
        l = strip_comment(l).strip()
        if "=>" not in l:
            continue
        name, value = l.split("=>", 1)
        name, value = name.strip().lower(), value.strip().rstrip(",").strip()
        if name in assoc:
            raise Fail(f"av_pipeline.vhd: i_audio_out associates {name} twice")
        assoc[name] = value
    return assoc


def bit(assoc, name):
    v = assoc.get(name)
    if v not in ("'0'", "'1'"):
        raise Fail(f"av_pipeline.vhd: i_audio_out: {name} => {v} (expected '0' or '1')")
    return int(v[1])


def global_const(text, name, width):
    """Value of a std_logic_vector constant of globals.vhd: to_signed(<number>, <width>) or a bit string."""
    decl = one(rf"^\s*constant\s+{name}\s*:\s*std_logic_vector\(\s*(\d+)\s+downto\s+0\s*\)\s*:=\s*(.+?);",
               text, f"globals.vhd: constant {name}", re.M | re.I)
    if int(decl[0]) + 1 != width:
        raise Fail(f"globals.vhd: {name} has {int(decl[0]) + 1} bits (expected {width})")
    m = re.fullmatch(r"std_logic_vector\(\s*to_signed\(\s*(-?[\d_]+)\s*,\s*(\d+)\s*\)\s*\)", decl[1].strip(), re.I)
    if m:
        if int(m.group(2)) != width:
            raise Fail(f"globals.vhd: {name}: to_signed with {m.group(2)} bits (expected {width})")
        return int(m.group(1).replace("_", ""))
    m = re.fullmatch(r'"([01]+)"', decl[1].strip())
    if m and len(m.group(1)) == width:
        return int(m.group(1), 2)
    raise Fail(f"globals.vhd: cannot read the value of {name}: {decl[1].strip()}")


def read_sources(repo):
    a = instance(repo)
    p = {}

    # generic: CLK_RATE comes from G_AUDIO_CLOCK_RATE, which framework.vhd sets
    if a.get("clk_rate", "").upper() != "G_AUDIO_CLOCK_RATE":
        raise Fail(f"av_pipeline.vhd: i_audio_out: CLK_RATE => {a.get('clk_rate')} (expected G_AUDIO_CLOCK_RATE)")
    fw = "\n".join(strip_comment(l) for l in read(repo, "M2M/vhdl/framework.vhd").splitlines())
    p["clk_rate"] = int(one(r"\bG_AUDIO_CLOCK_RATE\s*=>\s*([\d_]+)\s*(?:,|\)|$)", fw,
                            "framework.vhd: G_AUDIO_CLOCK_RATE => <number>").replace("_", ""))

    # The number in framework.vhd has to be the frequency of the real clock: i_clk_audio in clk_m2m.vhd
    clk = "\n".join(strip_comment(l) for l in read(repo, "M2M/vhdl/clk_m2m.vhd").splitlines())
    mmcm = one(r"\bi_clk_audio\s*:.*?\bport\s+map\b", clk, "clk_m2m.vhd: the instance i_clk_audio", re.S | re.I)
    n = {name: Fraction(one(rf"\b{name}\s*=>\s*([\d.]+)", mmcm, f"clk_m2m.vhd: i_clk_audio: {name}", re.I))
         for name in ("CLKIN1_PERIOD", "CLKFBOUT_MULT_F", "DIVCLK_DIVIDE", "CLKOUT0_DIVIDE_F")}
    clock = 10 ** 9 / n["CLKIN1_PERIOD"] * n["CLKFBOUT_MULT_F"] / n["DIVCLK_DIVIDE"] / n["CLKOUT0_DIVIDE_F"]
    if clock != p["clk_rate"]:
        raise Fail(f"i_clk_audio in clk_m2m.vhd makes a clock of {float(clock):.0f} Hz, but G_AUDIO_CLOCK_RATE in "
                   f"framework.vhd is {p['clk_rate']}")

    p["sample_rate"] = bit(a, "sample_rate")
    p["is_signed"] = bit(a, "is_signed")

    # the wiring of the clock, the reset and the samples
    for port, want in (("clk", "audio_clk_i"), ("reset", "audio_rst_i"),
                       ("core_l", "audio_left_i"), ("core_r", "audio_right_i"),
                       ("al", "audio_filt_left"), ("ar", "audio_filt_right")):
        if a.get(port, "").lower() != want:
            raise Fail(f"av_pipeline.vhd: i_audio_out: {port} => {a.get(port)} (expected {want})")
    for port in ("alsa_l", "alsa_r"):
        if re.sub(r"\s+", "", a.get(port, "")) != "(others=>'0')":
            raise Fail(f"av_pipeline.vhd: i_audio_out: {port} => {a.get(port)} (expected (others => '0'))")

    # the coefficients are constants of globals.vhd
    g = read(repo, "CORE/vhdl/globals.vhd")
    for port, width in (("flt_rate", 32), ("cx", 40), ("cx0", 8), ("cx1", 8), ("cx2", 8),
                        ("cy0", 24), ("cy1", 24), ("cy2", 24), ("att", 5), ("mix", 2)):
        name = a.get(port, "")
        if not re.fullmatch(r"audio_\w+", name, re.I):
            raise Fail(f"av_pipeline.vhd: i_audio_out: {port} => {name} (expected a constant audio_* of globals.vhd)")
        p[port] = global_const(g, name, width)

    # HDMI: one sample every G_AUDIO_CLOCK_RATE / HDMI_PCM_SAMPLING clocks (clk_synthetic_enable)
    dp = "\n".join(strip_comment(l) for l in read(repo, "M2M/vhdl/av_pipeline/digital_pipeline.vhd").splitlines())
    hdmi = int(one(r"\bconstant\s+HDMI_PCM_SAMPLING\s*:\s*natural\s*:=\s*([\d_]+)\s*;", dp,
                   "digital_pipeline.vhd: constant HDMI_PCM_SAMPLING").replace("_", ""))
    one(r"\bsrc_speed_i\s*=>\s*G_AUDIO_CLOCK_RATE\s*(?:,|\)|$)", dp,
        "digital_pipeline.vhd: src_speed_i => G_AUDIO_CLOCK_RATE")
    one(r"\bdst_speed_i\s*=>\s*HDMI_PCM_SAMPLING\s*(?:,|\)|$)", dp,
        "digital_pipeline.vhd: dst_speed_i => HDMI_PCM_SAMPLING")
    if p["clk_rate"] % hdmi:
        raise Fail(f"the audio clock of {p['clk_rate']} Hz is not a multiple of the {hdmi} samples per second of HDMI")
    p["hdmi_rate"] = hdmi
    p["cons_div"] = p["clk_rate"] // hdmi

    # the AK4432 of R4 to R6: one sample per round of fs_counter
    dac = "\n".join(strip_comment(l) for l in read(repo, "M2M/vhdl/controllers/M65/audio.vhd").splitlines())
    top = int(one(r"\bsignal\s+fs_counter\s*:\s*integer\s+range\s+0\s+to\s+(\d+)\s*;", dac,
                  "audio.vhd: signal fs_counter : integer range 0 to <number>"))
    one(r"\bif\s+fs_counter\s*/=\s*%d\s+then\b" % top, dac, f"audio.vhd: if fs_counter /= {top} then")
    p["dac_div"] = top + 1
    return p


def write_params(p, path):
    def s(v, width):                 # signed Verilog literal
        return f"-{width}'sd{-v}" if v < 0 else f"{width}'sd{v}"
    tones = TONES_L + TONES_R
    lines = [
        "// Written by stage.py from the sources. Do not edit.",
        f"localparam integer P_CLK_RATE     = {p['clk_rate']};",
        f"localparam         P_SAMPLE_RATE  = 1'b{p['sample_rate']};",
        f"localparam         P_IS_SIGNED    = 1'b{p['is_signed']};",
        f"localparam [31:0]  P_FLT_RATE     = 32'd{p['flt_rate'] & 0xFFFFFFFF};",
        f"localparam [39:0]  P_CX           = 40'd{p['cx'] & 0xFFFFFFFFFF};",
        f"localparam [7:0]   P_CX0          = 8'd{p['cx0'] & 0xFF};",
        f"localparam [7:0]   P_CX1          = 8'd{p['cx1'] & 0xFF};",
        f"localparam [7:0]   P_CX2          = 8'd{p['cx2'] & 0xFF};",
        f"localparam [23:0]  P_CY0          = {s(p['cy0'], 24)};",
        f"localparam [23:0]  P_CY1          = {s(p['cy1'], 24)};",
        f"localparam [23:0]  P_CY2          = {s(p['cy2'], 24)};",
        f"localparam [4:0]   P_ATT          = 5'd{p['att']};",
        f"localparam [1:0]   P_MIX          = 2'd{p['mix']};",
        f"localparam integer P_CONS_DIV     = {p['cons_div']};",
        "localparam integer P_CONS_PHASE   = 0;",
        f"localparam integer P_SOURCE_RATE  = {SOURCE_RATE};",
        f"localparam integer P_RESET_CLOCKS = {RESET_CLOCKS};",
        f"localparam integer P_K_WIN        = {K_WIN};",
        f"localparam integer P_N_WIN        = {N_WIN};",
        f"localparam integer P_K_TONE_END   = {K_TONE_END};",
        f"localparam integer P_K_STEP       = {K_STEP};",
        f"localparam integer P_K_END        = {K_END};",
        f"localparam real    P_F_L1         = {tones[0][0]}.0;",
        f"localparam real    P_A_L1         = {tones[0][1]}.0;",
        f"localparam real    P_F_L2         = {tones[1][0]}.0;",
        f"localparam real    P_A_L2         = {tones[1][1]}.0;",
        f"localparam real    P_F_R1         = {tones[2][0]}.0;",
        f"localparam real    P_A_R1         = {tones[2][1]}.0;",
        f"localparam integer P_DC_L         = {DC_L};",
        f"localparam integer P_DC_R         = {DC_R};",
        f"localparam integer P_STEP_L       = {STEP_L};",
        f"localparam integer P_STEP_R       = {STEP_R};",
    ]
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


def stage_gain(p, f):
    """What the stage does to a tone of f Hz that the sound source puts out: the factor of its amplitude.

    The low-pass is y[n] = x[n] + sum over k = 0..2 of (cxk / 16 * x[n-1-k] - cyk / 2^21 * y[n-1-k]),
    scaled by cx / 2^40. It gets one step per channel for every second clock enable, and the enables come
    2 * flt_rate times per second or with every clock, whatever is less. The DC blocker follows at the
    sample rate of the stage. The sound source holds each value for one of its cycles.
    """
    if not all(0 <= p[c] < 8 for c in ("cx0", "cx1", "cx2")):
        raise Fail("the formula of the judge knows the scale factors cx0 to cx2 only from 0 to 7")
    f_flt = min(p["flt_rate"], p["clk_rate"] / 2.0)
    z1 = cmath.exp(-2j * math.pi * f / f_flt)
    num = 1 + p["cx0"] / 16.0 * z1 + p["cx1"] / 16.0 * z1 ** 2 + p["cx2"] / 16.0 * z1 ** 3
    den = 1 + p["cy0"] / 2.0 ** 21 * z1 + p["cy1"] / 2.0 ** 21 * z1 ** 2 + p["cy2"] / 2.0 ** 21 * z1 ** 3
    lowpass = p["cx"] / 2.0 ** 40 * num / den
    sr = p["sample_rate"]
    fs = p["clk_rate"] / float(512 >> sr)
    w1 = cmath.exp(-2j * math.pi * f / fs)
    blocker = (1 - 2.0 ** -(10 + sr)) * (1 - w1) / (1 - (1 - 2.0 ** -(9 + sr)) * w1)
    x = math.pi * f / SOURCE_RATE
    hold = math.sin(x) / x
    mixer = 0.0 if p["att"] & 16 else 2.0 ** -(p["att"] & 15)
    return abs(lowpass) * abs(blocker) * hold * mixer


def db(x):
    return -999.0 if x <= 0 else 20.0 * math.log10(x)


def tone(x, f, fs):
    """Amplitude of the component of f Hz in x (f is a multiple of fs / len(x))."""
    acc = 0j
    w = -2j * math.pi * f / fs
    for i, v in enumerate(x):
        acc += v * cmath.exp(w * i)
    return 2.0 * abs(acc) / len(x)


def judge(p, build):
    fails = []

    def check(name, ok, text):
        print(f"  {'ok  ' if ok else 'FAIL'}  {text}")
        if not ok and name not in fails:
            fails.append(name)

    fs = p["clk_rate"] / float(p["cons_div"])
    rows = []
    with open(os.path.join(build, "samples.txt")) as f:
        for line in f:
            c = line.split()
            if len(c) != 5 or any(not re.fullmatch(r"-?\d+", v) for v in c):
                raise Fail(f"samples.txt: unexpected line: {line.strip()} (an x means that a register never left X)")
            rows.append(tuple(int(v) for v in c))
    if len(rows) != K_END or [r[0] for r in rows] != list(range(K_END)):
        raise Fail(f"samples.txt: {len(rows)} samples (expected {K_END}): the simulation did not run to its end")
    out_l = [r[3] for r in rows]
    out_r = [r[4] for r in rows]

    # 1. The consumers
    check("consumers", p["dac_div"] == p["cons_div"],
          f"HDMI takes a sample every {p['cons_div']} clocks ({p['hdmi_rate']} per second), "
          f"the DAC of R4 to R6 every {p['dac_div']} clocks")

    # 2. One new sample of the stage for every sample that the consumers take
    with open(os.path.join(build, "changes.txt")) as f:
        ch = [int(l) for l in f if l.strip()]
    phases = sorted(set(n % p["cons_div"] for n in ch))
    steps = sorted(set(b - a for a, b in zip(ch, ch[1:])))
    per_second = len(ch) * fs / N_WIN
    ok = len(phases) == 1 and 0.99 * N_WIN <= len(ch) <= N_WIN and all(s % p["cons_div"] == 0 for s in steps)
    check("rate", ok,
          f"the stage hands out {len(ch)} new samples while the consumers take {N_WIN} "
          f"(about {per_second:.0f} per second), "
          + (f"always {phases[0]} clocks after the consumer" if len(phases) == 1 else
             f"at {len(phases)} different clocks of the {p['cons_div']} between two samples of the consumer"))

    # 3. The start-up mute
    k0 = next((i for i in range(K_END) if out_l[i] != 0 or out_r[i] != 0), None)
    ok = k0 is not None and MUTE_SAMPLES <= k0 <= MUTE_SAMPLES + MUTE_SLACK
    check("mute", ok, "the output is silent for the first "
          + (f"{k0} samples, {k0 / fs:.3f} s" if k0 is not None else "(it never starts)")
          + f" (expected {MUTE_SAMPLES} to {MUTE_SAMPLES + MUTE_SLACK})")

    # 4. The tones
    wl = out_l[K_WIN:K_WIN + N_WIN]
    wr = out_r[K_WIN:K_WIN + N_WIN]
    for name, x, tones in (("left", wl, TONES_L), ("right", wr, TONES_R)):
        mean = sum(x) / float(N_WIN)
        ac = sum((v - mean) ** 2 for v in x) / float(N_WIN)
        ptones = 0.0
        for f, amp in tones:
            a = tone(x, f, fs)
            ptones += a * a / 2.0
            got = db(a / amp)
            formula = db(stage_gain(p, f))
            check("formula", abs(got - formula) <= TOL_FORMULA_DB,
                  f"{f} Hz {name}: {got:.2f} dB, the formula of the stage says {formula:.2f} dB")
            check("response", abs(got - RESPONSE_DB[f]) <= TOL_RESPONSE_DB,
                  f"{f} Hz {name}: {got:.2f} dB, expected {RESPONSE_DB[f]:.2f} dB")
            # with half the sample rate a tone comes back mirrored at a quarter of the consumer's rate
            mirror = fs / 2.0 - f
            m = db(tone(x, mirror, fs) / a) if a > 0 else 0.0
            check("mirror", m <= MIRROR_DB, f"{f} Hz {name}: its mirror tone at {mirror:.0f} Hz is at {m:.1f} dB "
                                            f"(limit {MIRROR_DB:.0f} dB)")
        rest = 10.0 * math.log10(max(ac - ptones, 1e-9) / ptones) if ptones > 0 else 0.0
        check("rest", rest <= REST_DB, f"{name}: everything that is not one of the tones is at {rest:.1f} dB "
                                       f"(limit {REST_DB:.0f} dB)")
        check("dc", abs(mean) <= DC_MAX, f"{name}: mean of the output {mean:.1f} (limit {DC_MAX}), "
                                         f"the input has an offset of {DC_L if name == 'left' else DC_R}")

    # 5. Left stays left
    for name, x, tones in (("right", wr, TONES_L), ("left", wl, TONES_R)):
        for f, amp in tones:
            c = db(tone(x, f, fs) / max(amp * stage_gain(p, f), 1e-9))
            check("crosstalk", c <= CROSSTALK_DB, f"{f} Hz of the other channel in the {name} output: {c:.1f} dB "
                                                  f"(limit {CROSSTALK_DB:.0f} dB)")

    # 6. The DC blockers: after a step of the offset the output falls to 1/e in 1024 samples (7.5 Hz).
    # What the end of the tones left in a blocker falls at the same pace, so it does not change the factor.
    for name, out, step in (("left", out_l, STEP_L), ("right", out_r, STEP_R)):
        a0 = out[K_STEP + 60]
        a1 = out[K_STEP + 60 + 1024]
        ratio = a1 / float(a0) if a0 else 0.0
        check("blocker", a0 * step > 0 and abs(a0) > abs(step) / 2 and abs(ratio - DECAY) <= TOL_DECAY,
              f"offset step of {step} on the {name}: output {a0} after 60 samples, {a1} after 1084: "
              f"factor {ratio:.3f} (expected {DECAY:.3f})")
    return fails


def run(repo, build):
    p = read_sources(repo)
    print(f"  i_audio_out: CLK_RATE {p['clk_rate']}, sample_rate '{p['sample_rate']}', flt_rate {p['flt_rate']}, "
          f"cx {p['cx']} ({p['cx0']}, {p['cx1']}, {p['cx2']}), cy {p['cy0']}, {p['cy1']}, {p['cy2']}, "
          f"att {p['att']}, mix {p['mix']}, is_signed '{p['is_signed']}'")
    write_params(p, os.path.join(build, "tb_audio_out_params.vh"))
    iverilog = os.environ.get("IVERILOG", "iverilog")
    vvp = os.environ.get("VVP", "vvp")
    cmd = [iverilog, "-g2012", "-I", build, "-o", os.path.join(build, "tb.vvp"),
           os.path.join(HERE, "tb_audio_out.v"),
           os.path.join(repo, "M2M/vhdl/av_pipeline/audio_out.v"),
           os.path.join(repo, "M2M/vhdl/controllers/MiSTer/iir_filter.v")]
    try:
        r = subprocess.run(cmd, cwd=build, capture_output=True, text=True, timeout=300)
    except FileNotFoundError:
        raise Fail(f"cannot start {iverilog}: install Icarus Verilog or set IVERILOG and VVP")
    with open(os.path.join(build, "build.log"), "w") as f:
        f.write(r.stdout + r.stderr)
    if r.returncode != 0:
        raise Fail("iverilog failed:\n" + "\n".join("    " + l for l in (r.stdout + r.stderr).splitlines()[:20]))
    try:
        r = subprocess.run([vvp, "-n", "tb.vvp"], cwd=build, capture_output=True, text=True, timeout=1800)
        out, rc = r.stdout + r.stderr, r.returncode
    except subprocess.TimeoutExpired:
        out, rc = "TIMEOUT\n", 1
    with open(os.path.join(build, "sim.log"), "w") as f:
        f.write(out)
    if rc != 0 or "TB: done" not in out:
        raise Fail("the simulation failed:\n" + "\n".join("    " + l for l in out.splitlines()[-10:]))
    return judge(p, build)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True)
    ap.add_argument("--build", required=True)
    args = ap.parse_args()
    try:
        fails = run(os.path.abspath(args.repo), os.path.abspath(args.build))
    except Fail as e:
        print(f"  FAIL  {e}")
        fails = ["setup"]
    if fails:
        print("RESULT: FAIL " + " ".join(fails))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
