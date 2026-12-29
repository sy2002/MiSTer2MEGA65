#!/usr/bin/env python3
"""The display gets the right audio clock in every video mode.

    test_audio_clock.py

HDMI has no audio clock. The display makes it from the pixel clock and two numbers that
come about once in a millisecond: 128 * 48000 Hz = pixel clock * N / CTS. If CTS is off on
average, the display plays at another speed than the samples arrive, and every few seconds
there is one too many or one is missing.

Runs tb_audio_clock.vhd and compares the CTS values of all modes with the pixel clock that
the registers in video_out_clock.vhd really make. The average has to be exact.

Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import re
import shutil
import sys
import tempfile
from fractions import Fraction

import stage
from test_modes import MODES, clocks


def main():
    pixel_clocks = clocks()
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-audio-clock.")
    try:
        bench = stage.Stage(build)
        bench.compile_framework(["framework", "av_pipeline", "digital_pipeline", "clk_synthetic_enable"])
        bench.compile("tb_audio_clock.vhd")
        output = bench.run("tb_audio_clock")
        lines = re.findall(r"^CTS (\S+) sel=(\d+) d=(\d+) n=(\d+) values=(\S+), period=(\d+)", output, re.M)
        for mode, sel, period, n, values, distance in lines:
            clock = pixel_clocks[int(sel, 2)]
            period = int(period)
            wanted = clock * int(n) / (128 * 48000)
            # The bench changes the mode right after a packet, so already the first one belongs to the new mode
            values = [int(value) for value in values.split(",")]
            print("%-24s %.4f MHz: CTS %s" % (mode, clock / 1000000, " ".join(str(value) for value in values[:6])))
            for start in range(len(values) - period + 1):
                average = Fraction(sum(values[start:start + period]), period)
                if average != wanted:
                    rate = 48000 * wanted / average
                    errors.append("%s: CTS is %.4f on average, wanted %.4f: one sample off every %.1f seconds" % (
                        mode, average, wanted, abs(1 / (rate - 48000))))
                    break
            if abs(int(distance) - 1000000) > 1000:
                errors.append("%s: a packet every %s ns, wanted one in a millisecond" % (mode, distance))
        if {line[0] for line in lines} != set(MODES) or len(lines) != 2 * len(MODES) - 1:
            errors.append("%d lines for %d modes" % (len(lines), len(MODES)))
        nearest = int(re.search(r"^NEAREST (\d+)", output, re.M).group(1))
        print("CTS stands still for %d us before and after each request" % nearest)
        if nearest < 400:
            errors.append("CTS changes too close to a request")
    except stage.Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(build)
    for error in errors:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
