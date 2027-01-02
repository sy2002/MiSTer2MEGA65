# A tool that makes and checks the tables of the HDMI pixel clock

- Kind: tool
- Area: video
- Size: S

## What you get

The HDMI pixel clock comes from an MMCM, a clock generator of the FPGA. `M2M/vhdl/controllers/HDMI/video_out_clock.vhd` holds one table of 23 register values for each pixel clock. The official way to such a table needs Vivado, a Xilinx script and a spreadsheet, and then copying by hand. One wrong word in it gives a black screen or a wrong clock in one video mode, and no simulation notices.

`M2M/tools/mmcm_tables.py` replaces this:

```
M2M/tools/mmcm_tables.py check                      all tables against their parameters
M2M/tools/mmcm_tables.py find 65                    settings for a pixel clock of 65 MHz
M2M/tools/mmcm_tables.py gen 13 1 4 20 --sel 11     the VHDL lines of a table
```

It needs only Python 3.

## Who needs it

Every core, once, to check its tables: cores that took their `M2M/` before 2026-10-23 have three broken ones (for 25.175, 27.027 and 74.176 MHz), if they did not repair them, see `fix-pixel-clock-tables.md`. After that every core that adds a pixel clock.

## Does your core have it?

```
ls M2M/tools/mmcm_tables.py
```

C64MEGA65 has its own version in `CORE/vhdl/test/tb_hdmi_raw_clock/`. The one of the template reads the file of that core, too, with its second table function.

## Files

- `M2M/tools/mmcm_tables.py`
- `M2M/tools/tests/mmcm_tables/`

## How to take it over

1. Copy both. To check your tables without copying anything, run the tool of the template on your file:

```
M2M/tools/mmcm_tables.py check --vhdl <your core>/M2M/vhdl/controllers/HDMI/video_out_clock.vhd
```

2. If a table is wrong, replace its rows by the output of `gen` with the parameters in the comment above the table.

Two things to know when you add a clock:

- The port `sel` has 4 bits in the template. The selectors 0 to 10 have a table, and 11 to 15 are free: write the table behind the last one in `cfg_tbl_raw` and raise the limit in `tbl_sel` by one. In a core whose `sel` has 3 bits, all eight tables are in use, see `feature-hdmi-genlock.md`.
- Vivado times the design at the setting in the `generic map` of the MMCM at the end of the file, 74.25 MHz. The clock uncertainty of `hdmi_clk` in `M2M/common.xdc` covers clocks up to 74.444 MHz. A faster pixel clock has to become this setting.

## Test

`python3 M2M/tools/tests/mmcm_tables/test_mmcm_tables.py`, a few seconds. It checks the real file, and it checks that the tool rejects broken copies of it.

## Origin

C64MEGA65 (`fd38038a`). In the template the tool came with commit `71ef0ef3`. The tables themselves were repaired there with commit `3cc747a`.
