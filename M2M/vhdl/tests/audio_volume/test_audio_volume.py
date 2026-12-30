#!/usr/bin/env python3
"""Test of audio_volume.vhd: Stereo Mix, volume, and the registers that decode the menu.

The model in this file computes the output of every clock cycle. Its Stereo Mix is a
transcription of aud_mix_top in MiSTer's sys/audio_out.v with the bit slices of Verilog,
so it does not share the shifts of the VHDL:

    a1 <= {core_audio[15],core_audio};  a2 <= a1 + {linux_audio[15],linux_audio};   // linux = 0
    pre_out <= a2[16:1];                                    // this is pre_in of the other channel
    case(mix)
       0: a3 <= a2;
       1: a3 <= $signed(a2) - $signed(a2[16:3]) + $signed(pre_in[15:2]);
       2: a3 <= $signed(a2) - $signed(a2[16:2]) + $signed(pre_in[15:1]);
       3: a3 <= {a2[16],a2[16:1]} + {pre_in[15],pre_in};
    endcase

MiSTer takes pre_in from the sample before, audio_volume.vhd mixes the two channels of the
same sample. The arithmetic is the same.

done by sy2002 in 2026 and licensed under GPL v3
"""

import math
import os
import random
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
DUT = os.path.join(HERE, "..", "..", "audio_volume.vhd")
GHDL = os.environ.get("GHDL", "ghdl")

CORNERS = [-32768, -32767, -32766, -16385, -16384, -9, -8, -7, -5, -4, -3, -2, -1,
           0, 1, 2, 3, 4, 5, 7, 8, 9, 16383, 16384, 32765, 32766, 32767]


def bits(value, high, low):
    """value[high:low] of Verilog, as an unsigned number"""
    return (value >> low) & ((1 << (high - low + 1)) - 1)


def signed(field, width):
    return field - (1 << width) if field & (1 << (width - 1)) else field


def stereo_mix(mix, own, other):
    a2 = own & 0x1FFFF
    pre_in = bits(other & 0x1FFFF, 16, 1)
    if mix == 0:
        a3 = a2
    elif mix == 1:
        a3 = a2 - signed(bits(a2, 16, 3), 14) + signed(bits(pre_in, 15, 2), 14)
    elif mix == 2:
        a3 = a2 - signed(bits(a2, 16, 2), 15) + signed(bits(pre_in, 15, 1), 15)
    else:
        a3 = (bits(a2, 16, 16) << 16 | bits(a2, 16, 1)) + (bits(pre_in, 15, 15) << 16 | pre_in)
    a3 = signed(a3 & 0x1FFFF, 17)
    # MiSTer limits the result to 16 bits. It never has to, so the VHDL does not do it.
    assert -32768 <= a3 <= 32767
    return a3


# At half of the percentage the sound is half as loud, which is -10 dB
GAIN = [round((step / 20) ** (math.log2(10) / 2) * 32768) for step in range(21)]


class Model:
    """The registers of audio_volume.vhd"""

    def __init__(self):
        self.volume, self.stereo, self.mixed = 20, 0, (0, 0)
        self.lines = []

    def clock(self, volume_lines, stereo_lines, left, right):
        """One clock cycle. volume_lines and stereo_lines are the selected lines of the menu,
        counted from 0."""
        out = [sample * GAIN[self.volume] >> 15 for sample in self.mixed]
        self.mixed = (stereo_mix(self.stereo, left, right), stereo_mix(self.stereo, right, left))
        if volume_lines:
            self.volume = 20 - max(volume_lines)
        if stereo_lines:
            self.stereo = max(stereo_lines)
        self.lines.append("%s %s %d %d %d %d" % (
            "".join("1" if line in volume_lines else "0" for line in range(20, -1, -1)),
            "".join("1" if line in stereo_lines else "0" for line in range(3, -1, -1)), left, right, out[0], out[1]))


def vectors():
    rnd = random.Random(247)

    def sample():
        return rnd.choice(CORNERS) if rnd.random() < 0.2 else rnd.randrange(-32768, 32768)

    model = Model()
    # The start: no line is selected, the volume is 100% and the stereo is full
    for _ in range(20):
        model.clock((), (), sample(), sample())
    # All corners
    for stereo in range(4):
        for left in CORNERS:
            for right in CORNERS:
                model.clock((0,), (stereo,), left, right)
    # Every volume with every stereo and the largest samples
    for volume in range(21):
        for stereo in range(4):
            for left, right in ((32767, -32768), (-32768, 32767), (32767, 32767), (-32768, -32768)) * 2:
                model.clock((volume,), (stereo,), left, right)
    # The user moves through the menu, and the core plays all the time. The bits of the two lines
    # change one after the other, in both orders, or, because each bit crosses into the clock
    # domain of the core on its own, together.
    lines = [20, 3]
    for _ in range(3000):
        group = rnd.randrange(2)
        old, new = lines[group], rnd.randrange((21, 4)[group])
        between = rnd.choice(((), (old, new)))
        for selected in ((old,), between, (new,)):
            for _ in range(rnd.choice((0, 1, 2, 5))):
                now = [(line,) for line in lines]
                now[group] = selected
                model.clock(now[0], now[1], sample(), sample())
        lines[group] = new
    return model.lines


def main():
    assert GAIN[0] == 0 and GAIN[20] == 0x8000
    lines = vectors()
    with tempfile.TemporaryDirectory() as folder:
        with open(os.path.join(folder, "vectors.txt"), "w") as f:
            f.write("\n".join(lines) + "\n")
        for command in (["-a", "--std=08", DUT, os.path.join(HERE, "tb_audio_volume.vhd")],
                        ["-e", "--std=08", "tb_audio_volume"],
                        ["-r", "--std=08", "tb_audio_volume", "-gG_VECTORS=vectors.txt"]):
            done = subprocess.run([GHDL] + command, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            output = done.stdout.decode("latin-1")
            print(output, end="")
            if done.returncode != 0:
                print("RESULT: FAIL ghdl " + command[0])
                return 1
    if "cycles %d, errors 0" % len(lines) not in output:
        print("RESULT: FAIL the output is not the one of the model")
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
