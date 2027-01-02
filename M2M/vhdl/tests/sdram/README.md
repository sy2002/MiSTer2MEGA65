# The frame buffer of the HDMI scaler in the SDRAM

On the boards R4, R5 and R6 the HDMI scaler keeps its frame buffer in the SDRAM: `sdram_gen` in `M2M/vhdl/framework.vhd` and the controller `M2M/vhdl/controllers/SDRAM/sdram.vhd`. The benches here run this path without Vivado and without a board.

```
./run.py quick        a minute, part of the gate
./run.py wiring       seconds: only the board tops and framework.vhd
./run.py full         25 minutes: the picture of the demo core in seven HDMI modes, and one that is too fast
./run.py mutants      two minutes: broken versions of the sources, each of them has to fail
```

## What runs

- **`tb_sdram.vhd`: the controller.** One master writes and reads random bursts in all banks and compares every word with a memory of its own. Then it presses reset, each time one clock later in a burst.
- **`tb_sdram_scaler.vhd`: the scaler.** A picture goes through the real `ascal.vhd`, `avm_decrease.vhd` and `sdram.vhd` into the memory and back, and the bench checks each pixel at the HDMI side. The small picture also has to come back after a reset in the middle of a write. The big one has the size and the load of a real core: a line that comes too late from the memory shows wrong pixels.
- **`wiring.vhd`: the boards.** The four real board tops and the real `framework.vhd`, with a bench in the place of the scaler, the core and QNICE. On R3 all three have to arrive in the HyperRAM. On the other boards the scaler has to arrive at the pins of the SDRAM, and the core and QNICE in the HyperRAM.

`sdram_model.vhd` is the chip. It decodes the pins and checks the commands, their order and their times. Between two words its data lines are unknown, so a controller that samples at the wrong moment reads garbage. The model holds a few rows only, and a cell that nobody wrote returns a pattern made of its address.

## What the benches found out about the controller

`sdram.vhd` is made for one user, the scaler, and it has limits. The scaler stays within them, and the bench checks that. Another user has to know them:

- **A write burst has no gaps.** The controller takes a word in every clock, whether there is one or not.
- **A burst stays in its page** of 1024 words. The column counter of the chip starts again at 0.
- **A read has 1 to 252 words, a write 1 to 255.** A longer read gets no data.
- **A reset lasts longer than a burst**, 256 clocks are enough. The reset button gives 50 ms.
- **The way to the chip and back takes 2.5 to 9.6 ns:** output register, pin, board, chip, pin, and the setup time of the input register. The controller samples the data at a fixed clock and has no training. This only works while the registers are in the I/O cells (`IOB` in `sdram.vhd`) and the controller is close to its pins (`pblock_sdram`). Nobody has measured the way on a board.

One time of the data sheet is missed by a little, the **refresh**: a running burst delays it. With the pictures below it comes every 780 to 802 clocks and in a memory without any pause about every 820 clocks, instead of 781. A frame buffer does not notice: each row that holds a part of the picture is written and read again with every picture, and that refreshes it as well.

The C64 core runs this controller on hardware, with one difference. There PRECHARGE closes the row one clock (10 ns) after the last word of a write. The data sheet wants 12 ns and 2 clocks (t_DPL, Rev. B1, pages 17 and 18), because the chip needs this time to store the word. So the controller here waits one clock longer: a write burst of the scaler takes 73 clocks instead of 72. The C64 core has no report of wrong pixels, but the chip does not promise to get along with less.

## The picture of the demo core, and the limit

`run.py full` sends pictures through the scaler and counts the wrong pixels of a picture. It has two sources:

- **The demo core:** 720 x 288 pixels, 15,625 lines per second. Most old machines are like this.
- **A source with 31 kHz:** 720 x 576 pixels, 31,250 lines per second. It has twice as much to write.

| Source | HDMI mode | wrong pixels | load of the SDRAM |
| --- | --- | --- | --- |
| demo core | 720p, 50 Hz | 0 | 37 percent |
| demo core | 720p, 59.94 and 60 Hz | 0 | 40 percent |
| demo core | 576p, 50 Hz, for displays with 4:3 and with 5:4 | 0 | 37 percent |
| demo core | 480p, 59.94 Hz | 0 | 40 percent |
| demo core | 800 x 600, 60 Hz | 0 | 41 percent |
| 31 kHz | 720p, 60 Hz | 7,875 of 691,200 | 80 percent |

The demo core needs less than half of what the memory can do, in every mode of its menu.

The source with 31 kHz shows the limit. In 720p with 60 Hz the end of about every fifth line comes too late: up to 110 pixels at the right edge show what belongs four lines higher. An HDMI line lasts 2,222 clocks of the memory there. In this time the scaler has to read a line of the core, which is 17 bursts of 64 words with 76 clocks each, and up to 15 write bursts of 73 clocks fall into the same time. So a line takes up to 2,389 clocks, and the memory has no pause in them. In 720p with 59.94 Hz it is the same. With 15 kHz there are half as many write bursts, and a line takes up to 1,900 clocks.

This is a limit of a memory with 100 MHz and not one of the SDRAM: with the frame buffer in the HyperRAM, and nobody else using it, there are about 10,000 wrong pixels. Opening and closing the row costs 12 clocks for each read and 9 for each write, and longer bursts would not help: a line is 9 bursts of 128 words, and the sum stays the same. The bench allows 10,000 wrong pixels for this source, so that it notices when it gets worse. The demo core may not have a single one.

## What the benches cannot show

- The times of the real pins. There are no timing constraints for them, so Vivado does not check them either.
- The model has its times from the data sheet of the chip (ISSI IS42S16320F, Rev. B1 of 07/17/2017, pages 17 and 20, speed grade -6). Nobody compared it with a real chip.

MJoergen has a bench of his own for this controller, with another model of the chip: `github.com/MJoergen/SDRAM` (commit `22574c1`). The controller here passes it with GHDL and the stubs of `M2M/vhdl/tests/stubs`, at 100 and at 166 MHz. Whoever wants to repeat this at 100 MHz has to change his model first: its CAS latency is a fixed time of 6 ns (`sdram_sim.vhd`), which only fits 166 MHz, and it has to follow the clock.
