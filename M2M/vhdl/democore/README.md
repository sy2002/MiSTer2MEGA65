# Demo Core

This is a very simple demonstration core, a small game. The purpose is to show how the M2M framework connects to the Core.

`make_ball.py` makes a small ROM file with another picture for the ball. It shows how a user loads a ROM from the SD card: `CORE/vhdl/demo_rom.vhd` is the device that takes it. It can also make the colors for the paddle, a ROM that needs no device of its own: it goes into a plain RAM in `CORE/vhdl/mega65.vhd`.

When porting a new core, these files may be deleted.

