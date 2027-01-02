# A long press of the reset button keeps the HDMI picture

- Kind: fix
- Area: video
- Size: S

## What goes wrong without it

After a long press of the reset button (1.5 seconds or more) the HDMI picture can stay black or show the same lines again and again, while the menu and the VGA output keep working. A short press of the button or a power cycle brings the picture back.

The long press stops the clock generator of HDMI while the clock multiplexer still uses its output. The pixel clock stops and later starts again at a wrong speed until the generator is locked. The scaler has left its reset by then. It runs on this broken clock, gets out of step and does not recover.

With the fix a reset takes the same way as a change of the video mode: first the multiplexer switches to the 50 MHz backup clock, then the generator is reset and programmed again. The reset also goes through a synchronizer, so that all registers of the state machine see it in the same clock.

## Who needs it

Every core.

## Does your core have it?

```
grep -n "mmcm_rst <=" M2M/vhdl/controllers/HDMI/video_out_clock.vhd
grep -n "rsti_s" M2M/vhdl/controllers/HDMI/video_out_clock.vhd
```

First command: `cfg_rst or rsti` means that your core has the defect, `cfg_rst` alone that it has the fix. If the first command shows the fix and the second one finds nothing, only the synchronizer is missing (step 4).

## Files

- `M2M/vhdl/controllers/HDMI/video_out_clock.vhd`
- `M2M/vhdl/tests/video_out_clock/`

## How to take it over

1. In the branch `if rsti = '1' then` of the process `MAIN` remove `cfg_rst <= '1';` and replace `cfg_state <= RESET;` by `clk_mux <= '0';`, `cfg_cnt <= "11";` and `cfg_state <= RESET_WAIT;`.
2. Change the assignment of `mmcm_rst` to `mmcm_rst <= cfg_rst;`. Both steps belong together.
3. Give `clki_div`, `cfg_rst` and `clk_mux` the initial value `'0'`. The hardware has it anyway, the bench needs it.
4. Take `rsti` through the synchronizer `SYNC1`: make its `G_DATA_SIZE` larger by one, connect `rsti` to the new bit of `src_data_i` and `rsti_s` to the new bit of `dst_data_o`, declare the signal `rsti_s`, and write `if rsti_s = '1' then` in the process `MAIN`. The number of the new bit depends on the width of the port `sel`:
   - `sel` has 3 bits, as in M2M V2.0.1: `G_DATA_SIZE => 5`, `src_data_i(4) => rsti` and `dst_data_o(4) => rsti_s`.
   - `sel` has 4 bits, as in C64MEGA65 and in a core with `feature-hdmi-genlock.md`: `G_DATA_SIZE => 6`, `src_data_i(5) => rsti` and `dst_data_o(5) => rsti_s`. Bit 4 belongs to `sel(3)` there.

   AExp does not have this step and works on hardware. The reason for it: `M2M/common.xdc` declares the path from the reset register false, so a build may route it with a delay of nearly one clock. If `cfg_cnt` then sees the reset one clock later than `cfg_state`, the wait for the multiplexer is skipped and the defect is back. The constraints need no change, because the lines for `cdc_stable` in `M2M/common.xdc` match every instance of it.
5. Keep the names of the registers `clki_div` and `clk_mux`: `M2M/common.xdc` refers to them.

The defect of `fix-ascal-reset-burst.md` looks nearly the same to the user but has another cause. Take both.

## Test

`M2M/vhdl/tests/video_out_clock/run.sh` (nvc, about 35 seconds). It runs the real file with models of the Xilinx clock cells through the power-up, a long press, and resets in every state of the reprogramming, at pixel clocks of 74.25 MHz and 25.2 MHz. It checks that the pixel clock never pauses, that no edge of the unlocked generator reaches the scaler, and that the generator is only programmed while it is in reset. Four broken copies have to fail: the old behavior, no wait after the switch, programming without a reset, and a reset that `cfg_cnt` sees too late.

Three things to know:

- The bench has a `sel` of 4 bits. If yours has 3, change two places in `tb_video_out_clock_reset.vhd`: the signal becomes `std_logic_vector(2 downto 0) := "010"`, and the later assignment becomes `sel <= "000"`.
- For the broken copies the script looks for the changed lines of the template, with their spaces and comments. So copy these lines as they are, and take step 4 as well. Otherwise the script ends with `video_out_clock.vhd does not look as expected`.
- The suite with `test_tables.py` in the same folder belongs to `feature-hdmi-genlock.md`. Without that card remove its entry from `suite.json`.

On hardware: hold the reset button for two seconds, release it, and look at the HDMI picture. Repeat this ten times.

## Origin

AExp (Amiga 500), commit `b6f2d98`, AExp issue #39. Confirmed on hardware there, without step 4, which is simulated only.
