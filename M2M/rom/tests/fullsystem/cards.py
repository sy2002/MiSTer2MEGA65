"""
SD cards for the scenarios.

    from cards import Card, pattern

    def card():
        sd = Card()
        sd.add_file("/m2m/GAME.IMG", pattern(1, 10240))
        sd.add_settings()
        return sd

Card is the Fat32 of ../mkfat32.py, which builds the image: add_dir() and
add_file(). Two things are new: the file with the settings of the core, and
reading a file back from the blocks that a run has left on the card.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import subprocess
import sys
import tempfile

import sim

sys.path.insert(0, os.path.join(sim.HERE, ".."))
from mkfat32 import SECTOR, Fat32       # noqa: E402


def pattern(seed, size):
    """The bytes that "drive_write <drive> <lba> <blocks> <seed>" writes."""
    return bytes((seed + i + 3 * (i // 256)) % 256 for i in range(size))


def settings_path():
    """The file with the settings: CFG_FILE in config.vhd."""
    with open(sim.source("CORE/vhdl/config.vhd"), encoding="latin-1") as f:
        return re.search(r'constant\s+CFG_FILE\s*:\s*string\s*:=\s*"([^"]*)"', f.read()).group(1)


def new_settings():
    """What M2M/tools/make_config.sh writes: a file that says "use the defaults"."""
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "settings")
        subprocess.run(["bash", "./make_config.sh", path, "auto"], cwd=sim.source("M2M/tools"),
                       check=True, stdout=subprocess.DEVNULL)
        with open(path, "rb") as f:
            return f.read()


class Card(Fat32):
    def add_settings(self, data=None):
        """Add the file with the settings; without data as make_config.sh makes it."""
        self.add_file(settings_path(), new_settings() if data is None else data)

    def numbers(self, path):
        """The numbers of the blocks of a file, in its order. Files are in one piece."""
        self.build()
        node = self._find(path)
        first = self.layout["data_start"] + (node.cluster - 2) * self.spc
        return list(range(first, first + -(-node.size // SECTOR)))

    def read_file(self, blocks, path):
        """The content of a file in the blocks of a card, for example in
        run.blocks_after(). The firmware never moves a file or changes its size."""
        data = b"".join(blocks.get(number, bytes(SECTOR)) for number in self.numbers(path))
        return data[:self._find(path).size]
