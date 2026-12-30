#!/usr/bin/env python3
"""Make and check the pixel clock tables of video_out_clock.vhd.

The HDMI pixel clock comes from an MMCM, a clock generator of the FPGA, that is
reprogrammed at run time. M2M/vhdl/controllers/HDMI/video_out_clock.vhd holds one
table of 23 register values for each pixel clock. The values follow the Xilinx
application note XAPP888. This tool calculates them, so that nobody has to copy
them by hand.

  mmcm_tables.py check [--vhdl FILE] [-v]
      Calculate every table of video_out_clock.vhd again from the parameters in
      the comment above it, compare all rows, and decode the rows with a second,
      independent piece of code. Exit status 0 only if everything matches.
      The file can have several functions with tables, whose addresses all start
      at 0. "table" in the output is the place in its function: 001 begins at x"20".
      -v also shows where the tables differ from the exact words of XAPP888.

  mmcm_tables.py find MHZ
      The settings that come closest to a pixel clock.

  mmcm_tables.py gen M D O0 O1 [--sel N] [--desired MHZ]
      Print the table of a setting in the format of video_out_clock.vhd. N is the
      value of the port sel (0 to 15) that selects it. The tables 0 to 7 belong
      into the function cfg_tbl, and 8 and up into cfg_tbl_raw, where the
      addresses start at 0 again.

  mmcm_tables.py limits M D O0 O1
      Compare a setting with the limits of the FPGA (xc7a200t, speed grade -2;
      DS181 and UG472).

A setting has four numbers: M = CLKFBOUT_MULT_F (2 to 64 in steps of 0.125),
D = DIVCLK_DIVIDE, O0 = CLKOUT0_DIVIDE_F and O1 = CLKOUT1_DIVIDE. The MMCM runs at
100 MHz * M / D. Divided by O1 this is the pixel clock, divided by O0 the clock of
the serializer. The serializer needs five times the pixel clock: O1 = 5 * O0.

Example, a table for 65 MHz (1024x768 at 60 Hz) for the free selector 11:

  mmcm_tables.py find 65
  mmcm_tables.py gen 13 1 4 20 --sel 11

The tables in video_out_clock.vhd were made with a spreadsheet that writes some
words a little differently from XAPP888. None of these differences changes a
clock, and this tool writes the same words as the spreadsheet: reserved bit 12 of
the first counter register is 1 (masked), the mask of every second counter
register is 0x8000, the EDGE bit of DIVCLK is 0 and the one of a divider of 1 is 1,
and the two upper bits of two lock fields are stored as {0, bit 9}.

Only phase 0 and a duty cycle of 50 % are possible, video_out_clock.vhd uses
nothing else.

done by sy2002 in 2026 and licensed under GPL v3
"""

import argparse
import os
import re
import sys
from fractions import Fraction as F

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
VHDL_DEFAULT = os.path.join(ROOT, "M2M", "vhdl", "controllers", "HDMI", "video_out_clock.vhd")

F_REF = F(100)          # MHz, board oscillator (generic fref of video_out_clock)

# --------------------------------------------------------------------------------------------
# Transcription of the XAPP888 functions (mmcme2_drp_func.h v1.31, 19 Sep 2018)
# --------------------------------------------------------------------------------------------

FRAC_PRECISION = 10
MASK32 = 0xFFFFFFFF

# mmcm_lock_lookup: LockRefDly(5) LockFBDly(5) LockCnt(10) LockSatHigh(10) UnlockCnt(10), index = M (1..64)
_LOCK = """
00110_00110_1111101000_1111101001_0000000001
00110_00110_1111101000_1111101001_0000000001
01000_01000_1111101000_1111101001_0000000001
01011_01011_1111101000_1111101001_0000000001
01110_01110_1111101000_1111101001_0000000001
10001_10001_1111101000_1111101001_0000000001
10011_10011_1111101000_1111101001_0000000001
10110_10110_1111101000_1111101001_0000000001
11001_11001_1111101000_1111101001_0000000001
11100_11100_1111101000_1111101001_0000000001
11111_11111_1110000100_1111101001_0000000001
11111_11111_1100111001_1111101001_0000000001
11111_11111_1011101110_1111101001_0000000001
11111_11111_1010111100_1111101001_0000000001
11111_11111_1010001010_1111101001_0000000001
11111_11111_1001110001_1111101001_0000000001
11111_11111_1000111111_1111101001_0000000001
11111_11111_1000100110_1111101001_0000000001
11111_11111_1000001101_1111101001_0000000001
11111_11111_0111110100_1111101001_0000000001
11111_11111_0111011011_1111101001_0000000001
11111_11111_0111000010_1111101001_0000000001
11111_11111_0110101001_1111101001_0000000001
11111_11111_0110010000_1111101001_0000000001
11111_11111_0110010000_1111101001_0000000001
11111_11111_0101110111_1111101001_0000000001
11111_11111_0101011110_1111101001_0000000001
11111_11111_0101011110_1111101001_0000000001
11111_11111_0101000101_1111101001_0000000001
11111_11111_0101000101_1111101001_0000000001
11111_11111_0100101100_1111101001_0000000001
11111_11111_0100101100_1111101001_0000000001
11111_11111_0100101100_1111101001_0000000001
11111_11111_0100010011_1111101001_0000000001
11111_11111_0100010011_1111101001_0000000001
11111_11111_0100010011_1111101001_0000000001
""" + "11111_11111_0011111010_1111101001_0000000001\n" * 28
LOCK_TABLE = [int(s.replace("_", ""), 2) for s in _LOCK.split()]

# mmcm_filter_lookup for the bandwidth OPTIMIZED: CP(4) RES(4) LFHF(2), index = M (1..64)
_FILTER = ("0010_1111_00 0100_1111_00 0101_1011_00 0111_0111_00 1101_0111_00 1110_1011_00 "
           "1110_1101_00 1111_0011_00 1110_0101_00 1111_0101_00 1111_1001_00 1101_0001_00 " +
           "1111_1001_00 " * 4 + "1111_0101_00 " * 2 + "1100_0001_00 " * 3 + "0101_1100_00 " * 4 +
           "0011_0100_00 " * 16 + "0010_1000_00 " * 5 + "0111_0001_00 " * 2 + "0100_1100_00 " * 4 +
           "0110_0001_00 " * 2 + "0101_0110_00 " * 3 + "0010_0100_00 " * 4 +
           "0100_1010_00 0011_1100_00 0011_1100_00")
FILTER_TABLE = [int(s.replace("_", ""), 2) for s in _FILTER.split()]
assert len(LOCK_TABLE) == 64 and len(FILTER_TABLE) == 64


def round_frac(decimal, precision):
    """round_frac(): Verilog vector [32:1], so decimal[k] is bit k-1 of the integer."""
    if (decimal >> (FRAC_PRECISION - precision - 1)) & 1:
        return (decimal + (1 << (FRAC_PRECISION - precision))) & MASK32
    return decimal


def mmcm_divider(divide, duty_cycle=50000):
    """mmcm_divider(): returns (w_edge, no_count, high_time, low_time)."""
    if divide >= 64:     # duty-cycle clamp of v1.31 for divide >= 64
        dmin = ((divide - 64) * 100000) // divide
        dmax = int((64.5 / divide) * 100000)
        duty_cycle = min(max(duty_cycle, dmin), dmax)
    duty_fix = ((duty_cycle << FRAC_PRECISION) & MASK32) // 100000
    if divide == 1:
        return 0, 1, 1, 1
    temp = round_frac((duty_fix * divide) & MASK32, 1)
    high = (temp >> FRAC_PRECISION) & 0x7F          # temp[FRAC_PRECISION+7 : FRAC_PRECISION+1]
    w_edge = (temp >> (FRAC_PRECISION - 1)) & 1      # temp[FRAC_PRECISION]
    if high == 0:
        high, w_edge = 1, 0
    if high == divide:
        high, w_edge = divide - 1, 1
    low = divide - high
    return w_edge, 0, high & 0x3F, low & 0x3F


def mmcm_count_calc(divide):
    """mmcm_count_calc() for phase 0: returns (reg1, reg2) = (lower, upper) 16-bit words.
    mmcm_phase(divide, 0) gives mx = 0, phase_mux = 0, delay_time = 0."""
    edge, no_count, high, low = mmcm_divider(divide)
    reg1 = (0 << 13) | (0 << 12) | (high << 6) | low
    reg2 = (0 << 8) | (edge << 7) | (no_count << 6) | 0
    return reg1, reg2


def mmcm_frac_count_calc(divide, frac8):
    """mmcm_frac_count_calc() for phase 0, 50 %: returns (reg1, reg2, shared4).
    frac8 is the fraction in eighths (frac / 125 in the Verilog). shared4 =
    {pm_fall_frac_filtered[2:0], wf_fall_frac} = bits [35:32] of the return value."""
    even_high = divide >> 1
    even_low = even_high
    odd = divide - even_high - even_low
    oaf = 8 * odd + frac8
    lt = even_high - (1 if oaf <= 9 else 0)
    ht = even_low - (1 if oaf <= 8 else 0)
    pm_fall = ((odd & 0x7F) << 2) + (frac8 >> 1)
    wf_fall = 1 if ((2 <= oaf <= 9) or (frac8 == 1 and divide == 2)) else 0
    wf_rise = 1 if (1 <= oaf <= 8) else 0
    a_per_in_octets = 8 * divide + frac8
    a_phase = (0 + 10) * a_per_in_octets // 360000
    pm_rise = 0 if (a_phase & 0xFF) == 0 else (a_phase & 0xFF) - (a_phase & 0xF8)
    dt = (((0 + 10) * a_per_in_octets // 8) // 360000) & 0xFF
    pm_rise_f = pm_rise - 8 if pm_rise >= 8 else pm_rise
    pm_fall_frac = pm_fall + pm_rise
    pm_fall_f = (pm_fall + pm_rise - (pm_fall_frac & 0xF8)) & 0xFF
    reg1 = ((pm_rise_f & 7) << 13) | (0 << 12) | ((ht & 0x3F) << 6) | (lt & 0x3F)
    reg2 = (0 << 15) | ((frac8 & 7) << 12) | (1 << 11) | (wf_rise << 10) | (0 << 6) | (dt & 0x3F)
    shared4 = ((pm_fall_f & 7) << 1) | wf_fall
    return reg1, reg2, shared4


def lock_lookup(m_int):
    return LOCK_TABLE[m_int - 1]


def filter_lookup(m_int):
    return FILTER_TABLE[m_int - 1]


# --------------------------------------------------------------------------------------------
# Table generator
# --------------------------------------------------------------------------------------------

ROW_NAMES = [
    (0x06, "CLKOUT5 Register 1"), (0x07, "CLKOUT5 Register 2"),
    (0x08, "CLKOUT0 Register 1"), (0x09, "CLKOUT0 Register 2"),
    (0x0A, "CLKOUT1 Register 1"), (0x0B, "CLKOUT1 Register 2"),
    (0x0C, "CLKOUT2 Register 1"), (0x0D, "CLKOUT2 Register 2"),
    (0x0E, "CLKOUT3 Register 1"), (0x0F, "CLKOUT3 Register 2"),
    (0x10, "CLKOUT4 Register 1"), (0x11, "CLKOUT4 Register 2"),
    (0x12, "CLKOUT6 Register 1"), (0x13, "CLKOUT6 Register 2"),
    (0x14, "CLKFBOUT Register 1"), (0x15, "CLKFBOUT Register 2"),
    (0x16, "DIVCLK Register"),
    (0x18, "Lock Register 1"), (0x19, "Lock Register 2"), (0x1A, "Lock Register 3"),
    (0x28, "Power Register"),
    (0x4E, "Filter Register 1"), (0x4F, "Filter Register 2"),
]
NAME = dict(ROW_NAMES)

MASKS_M2M = {0x06: 0x1000, 0x07: 0x8000, 0x08: 0x1000, 0x09: 0x8000, 0x0A: 0x1000, 0x0B: 0x8000,
             0x0C: 0x1000, 0x0D: 0x8000, 0x0E: 0x1000, 0x0F: 0x8000, 0x10: 0x1000, 0x11: 0x8000,
             0x12: 0x1000, 0x13: 0x8000, 0x14: 0x1000, 0x15: 0x8000, 0x16: 0xC000,
             0x18: 0xFC00, 0x19: 0x8000, 0x1A: 0x8000, 0x28: 0x0000, 0x4E: 0x66FF, 0x4F: 0x666F}
MASKS_XAPP = dict(MASKS_M2M)
MASKS_XAPP.update({0x07: 0xC000, 0x0B: 0xFC00, 0x0D: 0xFC00, 0x0F: 0xFC00, 0x11: 0xFC00, 0x13: 0xC000})


def to_eighths(x, what):
    v = F(str(x))
    if (v * 8).denominator != 1:
        raise ValueError("%s = %s is not a multiple of 0.125" % (what, x))
    return v


def lock_m2m(v10):
    """Like the spreadsheet: bits [9:8] of a 10-bit lock field become {0, bit 9}."""
    return (v10 & 0xFF) | (((v10 >> 9) & 1) << 8)


def counter_words(divide_f, frac_allowed):
    """(reg1, reg2, shared4 or None) for an output / feedback counter."""
    di = int(divide_f)
    f8 = int((divide_f - di) * 8)
    if f8:
        if not frac_allowed:
            raise ValueError("fractional divide only on CLKOUT0 and CLKFBOUT")
        return mmcm_frac_count_calc(di, f8)
    r1, r2 = mmcm_count_calc(di)
    return r1, r2, None


def table(mult, divclk, o0, o1, style="m2m", unused_divide=10):
    """Return [(drp_addr, data, mask)] in the row order of video_out_clock.vhd."""
    m = to_eighths(mult, "CLKFBOUT_MULT_F")
    o0 = to_eighths(o0, "CLKOUT0_DIVIDE_F")
    if F(str(o1)).denominator != 1:
        raise ValueError("CLKOUT1_DIVIDE must be an integer")
    o1 = int(F(str(o1)))
    d = int(divclk)
    if not (2 <= m <= 64 and 1 <= d <= 106 and (o0 == 1 or 2 <= o0 <= 128) and 1 <= o1 <= 128):
        raise ValueError("M %s, D %s, O0 %s, O1 %s: the MMCM does not have such a divider" % (mult, d, o0, o1))
    m2m = style == "m2m"
    masks = MASKS_M2M if m2m else MASKS_XAPP

    fb1, fb2, fb_sh = counter_words(m, True)
    c01, c02, c0_sh = counter_words(o0, True)
    c11, c12, _ = counter_words(F(o1), False)
    u1, u2, _ = counter_words(F(unused_divide), False)       # CLKOUT2..6 (not used by the design)
    dv1, dv2 = mmcm_count_calc(d)

    if m2m:
        if int(o0) == 1 and o0.denominator == 1:
            c02 |= 0x0080       # EDGE with NO_COUNT for a divide of 1
        if o1 == 1:
            c12 |= 0x0080

    c5_2 = u2 if c0_sh is None else (u2 & 0xC000) | (c0_sh << 10) | (u2 & 0x03FF)
    c6_2 = u2 if fb_sh is None else (u2 & 0xC000) | (fb_sh << 10) | (u2 & 0x03FF)

    edge_d, nocount_d = (dv2 >> 7) & 1, (dv2 >> 6) & 1
    if m2m:
        edge_d = 0
    div = (edge_d << 13) | (nocount_d << 12) | dv1

    lk = lock_lookup(int(m))
    ref_dly, fb_dly = (lk >> 35) & 0x1F, (lk >> 30) & 0x1F
    lock_cnt, sat_high, unlock = (lk >> 20) & 0x3FF, (lk >> 10) & 0x3FF, lk & 0x3FF
    if m2m:
        lock_cnt, sat_high, unlock = lock_m2m(lock_cnt), lock_m2m(sat_high), lock_m2m(unlock)
    fl = filter_lookup(int(m))
    fb = [(fl >> i) & 1 for i in range(10)]
    filt1 = (fb[9] << 15) | (fb[8] << 12) | (fb[7] << 11) | (fb[6] << 8)
    filt2 = (fb[5] << 15) | (fb[4] << 12) | (fb[3] << 11) | (fb[2] << 8) | (fb[1] << 7) | (fb[0] << 4)

    words = {
        0x06: u1, 0x07: c5_2, 0x08: c01, 0x09: c02, 0x0A: c11, 0x0B: c12,
        0x0C: u1, 0x0D: u2, 0x0E: u1, 0x0F: u2, 0x10: u1, 0x11: u2, 0x12: u1, 0x13: c6_2,
        0x14: fb1, 0x15: fb2, 0x16: div,
        0x18: lock_cnt, 0x19: (fb_dly << 10) | unlock, 0x1A: (ref_dly << 10) | sat_high,
        0x28: 0xFFFF, 0x4E: filt1, 0x4F: filt2,
    }
    if m2m:
        for a in (0x06, 0x08, 0x0A, 0x0C, 0x0E, 0x10, 0x12, 0x14):
            words[a] |= 0x1000          # reserved bit 12, masked (retained from the read-back)
    return [(a, words[a], masks[a]) for a, _ in ROW_NAMES]


def pixel_mhz(mult, divclk, o1):
    return F_REF * F(str(mult)) / int(divclk) / int(o1)


def vhdl_block(mult, divclk, o0, o1, base, desired=None):
    rows = table(mult, divclk, o0, o1)
    act = pixel_mhz(mult, divclk, o1)
    des = F(str(desired)) if desired is not None else act
    ind = " " * 10
    out = [ind + "-- Desired frequency = %.3f MHz" % float(des),
           ind + "-- CLKFBOUT_MULT_F   = %.3f" % float(F(str(mult))),
           ind + "-- DIVCLK_DIVIDE     = %d" % int(divclk),
           ind + "-- CLKOUT0_DIVIDE_F  = %.3f" % float(F(str(o0))),
           ind + "-- CLKOUT1_DIVIDE    = %d" % int(o1),
           ind + "-- Actual frequency  = %.3f MHz" % float(act)]
    for i, (a, data, mask) in enumerate(rows):
        aa = a | (0x80 if i == len(rows) - 1 else 0)
        out.append(ind + 'when x"%02X" => data := x"%02X" & x"%04X" & x"%04X";  -- %s' % (
            base + i, aa, data, mask, NAME[a]))
    return "\n".join(out)


# --------------------------------------------------------------------------------------------
# Parser for video_out_clock.vhd
# --------------------------------------------------------------------------------------------

ROW_RE = re.compile(r'when\s+x"([0-9A-Fa-f]{2})"\s*=>\s*data\s*:=\s*'
                    r'x"([0-9A-Fa-f]{2})"\s*&\s*x"([0-9A-Fa-f]{4})"\s*&\s*x"([0-9A-Fa-f]{4})"')
HDR_RE = {
    "desired": re.compile(r"--\s*Desired frequency\s*=\s*([0-9.]+)"),
    "mult": re.compile(r"--\s*CLKFBOUT_MULT_F\s*=\s*([0-9.]+)"),
    "divclk": re.compile(r"--\s*DIVCLK_DIVIDE\s*=\s*([0-9]+)"),
    "o0": re.compile(r"--\s*CLKOUT0_DIVIDE_F\s*=\s*([0-9.]+)"),
    "o1": re.compile(r"--\s*CLKOUT1_DIVIDE\s*=\s*([0-9]+)"),
    "actual": re.compile(r"--\s*Actual frequency\s*=\s*([0-9.]+)"),
}


FUNCTION_RE = re.compile(r"^\s*(?:pure\s+|impure\s+)?function\s+(\w+)", re.I)


def parse_vhdl(path):
    """Return a list of tables: {function, base, params (from the comment), rows [(table
    address, DRP address byte, data, mask)]}. A table starts at a multiple of 32."""
    tables = []
    function = ""
    cur_hdr = {}
    cur = None
    with open(path, errors="replace") as f:
        lines = f.readlines()
    for line in lines:
        mm = FUNCTION_RE.search(line)
        if mm:
            function = mm.group(1).lower()
            cur_hdr = {}
            cur = None
        for k, r in HDR_RE.items():
            mm = r.search(line)
            if mm:
                if k == "desired":
                    cur_hdr = {}
                    cur = None
                cur_hdr[k] = mm.group(1)
        mm = ROW_RE.search(line.split("--")[0])
        if mm:
            row = tuple(int(x, 16) for x in mm.groups())
            if cur is None:
                cur = {"function": function, "base": row[0] & ~0x1F,
                       "params": dict(cur_hdr), "rows": []}
                tables.append(cur)
            cur["rows"].append(row)
    return tables


# --------------------------------------------------------------------------------------------
# Decoder: from the register words back to the setting. It shares no code with the generator.
# --------------------------------------------------------------------------------------------

def decode_counter(reg1, reg2):
    """Divide value of a counter (XAPP888 ClkReg1 / ClkReg2).

    Integer counters: HIGH_TIME + LOW_TIME VCO cycles (0 is 64), 1 with NO_COUNT. Fractional
    counters: XAPP888 lowers HIGH_TIME / LOW_TIME by one each when 8 * odd + FRAC is at
    most 8 / 9; the parity of the integer part follows from FRAC_WF_R, which is set
    exactly when 1 <= 8 * odd + FRAC <= 8."""
    high = (reg1 >> 6) & 0x3F
    low = reg1 & 0x3F
    frac = (reg2 >> 12) & 0x7
    if (reg2 >> 6) & 1:                 # NO_COUNT
        return F(1)
    if not (reg2 >> 11) & 1:            # FRAC_EN
        return F((high or 64) + (low or 64))
    for odd in (0, 1):
        oaf = 8 * odd + frac
        integer = high + low + (oaf <= 8) + (oaf <= 9) + odd
        if integer % 2 == odd and (reg2 >> 10) & 1 == (1 <= oaf <= 8):
            return integer + F(frac, 8)
    raise ValueError("inconsistent fractional counter %04X %04X" % (reg1, reg2))


def decode(rows):
    """The setting (M, D, O0, O1) that the rows of a table program."""
    regs = {daddr & 0x7F: data for _, daddr, data, _ in rows}
    div = regs[0x16]
    d = 1 if (div >> 12) & 1 else ((div >> 6) & 0x3F) + (div & 0x3F)    # at most 106
    return (decode_counter(regs[0x14], regs[0x15]), d,
            decode_counter(regs[0x08], regs[0x09]), decode_counter(regs[0x0A], regs[0x0B]))


# --------------------------------------------------------------------------------------------
# Commands
# --------------------------------------------------------------------------------------------

def explain(daddr, diff, file_mask, xapp_mask):
    if daddr in (0x06, 0x08, 0x0A, 0x0C, 0x0E, 0x10, 0x12, 0x14) and diff == 0x1000:
        return "reserved bit 12 of ClkReg1: masked, the MMCM keeps its own value"
    if daddr in (0x07, 0x0B, 0x0D, 0x0F, 0x11, 0x13) and file_mask != xapp_mask and diff == 0:
        return "mask 0x%04X instead of 0x%04X: reserved bits written as 0" % (file_mask, xapp_mask)
    if daddr == 0x16 and diff == 0x2000:
        return "DIVCLK EDGE (odd D): only the duty cycle inside the MMCM"
    if daddr in (0x18, 0x1A) and diff & ~0x0300 == 0:
        return "lock field bits [9:8] stored as {0, bit 9}"
    if daddr == 0x09 and diff == 0x0080:
        return "EDGE with NO_COUNT (divide 1): counter bypassed"
    return "UNEXPLAINED"


def check_table(t):
    """Return (problems, notes) of one table of the file."""
    problems, notes = [], []
    p, rows = t["params"], t["rows"]
    missing = [k for k in HDR_RE if k not in p]
    if missing:
        return ["the comment above the table lacks: %s" % ", ".join(missing)], notes
    setting = (p["mult"], p["divclk"], p["o0"], p["o1"])
    gen = table(*setting)

    if len(rows) != len(gen):
        problems.append("%d rows instead of %d" % (len(rows), len(gen)))
    for i, (row, (daddr, data, mask)) in enumerate(zip(rows, gen)):
        want = (t["base"] + i, daddr | (0x80 if i == len(gen) - 1 else 0), data, mask)
        for what, digits, a, b in zip(("table address", "DRP address", "data", "mask"),
                                      (2, 2, 4, 4), row, want):
            if a != b:
                problems.append("row %02X (%s): %s %0*X, calculated %0*X" % (
                    row[0], NAME[daddr], what, digits, a, digits, b))
    for row, (daddr, data, mask) in zip(rows, table(*setting, style="xapp888")):
        if (row[2], row[3]) != (data, mask):
            why = explain(daddr, row[2] ^ data, row[3], mask)
            notes.append("%s: %04X mask %04X, XAPP888 has %04X mask %04X: %s" % (
                NAME[daddr], row[2], row[3], data, mask, why))

    try:
        m, d, o0, o1 = decode(rows)
    except (KeyError, ValueError) as e:
        problems.append("the rows cannot be decoded: %s" % e)
    else:
        if (m, d, o0, o1) != tuple(F(x) for x in setting):
            problems.append("the rows program M %g D %d O0 %g O1 %g" % (m, d, o0, o1))
        if o1 != 5 * o0:
            problems.append("the serializer clock is %g times the pixel clock instead of 5" % (o1 / o0))

    pixel = pixel_mhz(p["mult"], p["divclk"], p["o1"])
    # The clocks 27.000 and 27.027 MHz are 0.1 percent apart, and so are their neighbors.
    if abs(pixel / F(p["desired"]) - 1) > F("0.0005"):
        problems.append("%.3f MHz is more than 0.05 %% away from the desired %s MHz" % (
            pixel, p["desired"]))
    if abs(pixel - F(p["actual"])) > F("0.001"):
        notes.append('the comment says "Actual frequency = %s MHz", it is %.3f MHz' % (
            p["actual"], pixel))
    return problems, notes


def cmd_check(args):
    path = os.path.abspath(args.vhdl)
    print("File: %s" % (os.path.relpath(path, ROOT) if path.startswith(ROOT + os.sep) else path))
    tables = parse_vhdl(path)
    bad = 0
    places = [(t["function"], t["base"]) for t in tables]
    function = None
    for t in tables:
        if t["function"] != function:
            function = t["function"]
            print("%s\ntable  M        D  O0      O1  pixel clock" % (function or "(no function)"))
        p = t["params"]
        problems, notes = check_table(t)
        if places.count((t["function"], t["base"])) > 1:
            problems.append("there is more than one table at x\"%02X\"" % t["base"])
        clock = "?"
        if {"mult", "divclk", "o1"} <= set(p):
            clock = "%.6f MHz" % pixel_mhz(p["mult"], p["divclk"], p["o1"])
        print("%s    %-7s  %-1s  %-6s  %-2s  %-14s  %s" % (
            format(t["base"] >> 5, "03b"), p.get("mult"), p.get("divclk"), p.get("o0"), p.get("o1"),
            clock, "WRONG" if problems else "ok"))
        for text in problems:
            print("       %s" % text)
        for text in notes:
            if args.verbose or "UNEXPLAINED" in text or "comment" in text:
                print("       note: %s" % text)
        bad += bool(problems)
    if not tables:
        print("RESULT: FAIL no table found")
        return 1
    if bad:
        print("RESULT: FAIL %d of %d tables are wrong" % (bad, len(tables)))
        return 1
    print("RESULT: PASS")
    return 0


# DS181 v1.27.1 Table 37 (MMCM, speed grade -2), Table 32 (BUFG), Table 15 (OSERDES DDR);
# UG472 v1.14 Table 3-7. In MHz, only OSERDES in Mb/s.
LIM = dict(pfd=(10, 500), vco=(600, 1440), fout=(F("4.69"), 800), bufg=628,
           oserdes_ddr=1250, m=(2, 64), d=(1, 106))


def limits(mult, divclk, o0, o1):
    """Return a list of (is met, text)."""
    m, o0f, d, o1i = F(str(mult)), F(str(o0)), int(divclk), int(o1)
    pfd = F_REF / d
    vco = pfd * m
    f0, f1 = vco / o0f, vco / o1i
    return [
        ((m * 8).denominator == 1 and LIM["m"][0] <= m <= LIM["m"][1],
         "CLKFBOUT_MULT_F %.3f in 2.000..64.000, steps of 0.125 (UG472 Table 3-7)" % m),
        (LIM["d"][0] <= d <= LIM["d"][1], "DIVCLK_DIVIDE %d in 1..106 (UG472 Table 3-7)" % d),
        ((o0f * 8).denominator == 1 and (o0f == 1 or 2 <= o0f <= 128),
         "CLKOUT0_DIVIDE_F %.3f in 1 or 2.000..128.000 (UG472 Table 3-7)" % o0f),
        (1 <= o1i <= 128, "CLKOUT1_DIVIDE %d in 1..128 (UG472 Table 3-7)" % o1i),
        (o1i == 5 * o0f, "CLKOUT1_DIVIDE = 5 x CLKOUT0_DIVIDE_F (serializer clock = 5 x pixel clock)"),
        (LIM["pfd"][0] <= pfd <= LIM["pfd"][1],
         "PFD %.3f MHz in 10..500 MHz (MMCM_FPFDMIN/FPFDMAX, -2)" % pfd),
        (LIM["vco"][0] <= vco <= LIM["vco"][1],
         "VCO %.3f MHz in 600..1440 MHz (MMCM_FVCOMIN/FVCOMAX, -2)" % vco),
        (f0 <= LIM["fout"][1] and f1 >= LIM["fout"][0],
         "outputs %.4f / %.6f MHz in 4.69..800 MHz (MMCM_FOUTMIN/FOUTMAX)" % (f0, f1)),
        (f0 <= LIM["bufg"], "serializer clock %.4f MHz <= 628 MHz (FMAX_BUFG, -2)" % f0),
        (2 * f0 <= LIM["oserdes_ddr"],
         "TMDS bit rate %.2f Mb/s <= 1250 Mb/s (DDR OSERDES transmitter, -2)" % (2 * f0)),
    ]


def cmd_limits(args):
    result = limits(args.M, args.D, args.O0, args.O1)
    for met, text in result:
        print("%-4s  %s" % ("ok" if met else "FAIL", text))
    return 0 if all(met for met, _ in result) else 1


def cmd_gen(args):
    print(vhdl_block(args.M, args.D, args.O0, args.O1, args.sel % 8 * 0x20, args.desired))
    broken = [text for met, text in limits(args.M, args.D, args.O0, args.O1) if not met]
    for text in broken:
        print("WARNING: outside of the limits: %s" % text, file=sys.stderr)
    return 1 if broken else 0


def cmd_find(args):
    wanted = F(args.MHZ)
    found = []
    for d in range(1, 6):               # PFD >= 20 MHz, like all tables of video_out_clock.vhd
        for o0 in range(1, 26):         # O1 = 5 * O0 <= 128
            m = F(round(wanted * d * 5 * o0 / F_REF * 8), 8)
            if m >= LIM["m"][0] and all(met for met, _ in limits(m, d, o0, 5 * o0)):
                pixel = pixel_mhz(m, d, 5 * o0)
                found.append((abs(pixel - wanted), d, -m, o0, m, pixel))
    if not found:
        print("There is no setting for %s MHz." % args.MHZ)
        return 1
    print("The best settings for %s MHz. Of equally good ones, the smaller D comes first: less jitter."
          % args.MHZ)
    print("M        D  O0  O1   VCO MHz   pixel clock      error")
    for _, d, _, o0, m, pixel in sorted(found)[:args.count]:
        print("%-7.3f  %d  %-2d  %-3d  %-8.3f  %.6f MHz  %+.0f ppm" % (
            m, d, o0, 5 * o0, F_REF * m / d, pixel, (pixel / wanted - 1) * 1000000))
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd")
    c = sub.add_parser("check", help="compare all tables of video_out_clock.vhd")
    c.add_argument("--vhdl", default=VHDL_DEFAULT)
    c.add_argument("-v", "--verbose", action="store_true")
    c.set_defaults(function=cmd_check)
    f = sub.add_parser("find", help="find settings for a pixel clock")
    f.add_argument("MHZ")
    f.add_argument("--count", type=int, default=8, help="how many (default 8)")
    f.set_defaults(function=cmd_find)
    for name, function, text in (("gen", cmd_gen, "print the table of a setting"),
                                 ("limits", cmd_limits, "check a setting")):
        g = sub.add_parser(name, help=text)
        g.add_argument("M")
        g.add_argument("D", type=int)
        g.add_argument("O0")
        g.add_argument("O1", type=int)
        g.set_defaults(function=function)
        if name == "gen":
            g.add_argument("--sel", type=int, choices=range(16), default=0)
            g.add_argument("--desired", default=None, metavar="MHZ")
    args = ap.parse_args()
    if not args.cmd:
        ap.print_help()
        return 2
    return args.function(args)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ValueError as e:
        print("error: %s" % e, file=sys.stderr)
        sys.exit(2)
