## MiSTer2MEGA65 Version 2.1.0 (December 2026): eight HDMI filters

The firmware can switch between eight filters while the core runs. This section
describes them, the tables that they use, and how to add a table of your own.

### The filters

| Name | Mode of the scaler | Horizontal table | Vertical table | What you see |
|---|---|---|---|---|
| No Filter | nearest neighbor | - | - | Raw pixels. If the scale factor is not a whole number, some columns are wider than others |
| Sharp Bilinear | sharp bilinear | - | - | Sharp pixels with a narrow, soft border between them. No dark or bright lines at edges |
| Bicubic | bicubic | - | - | A little more contrast at edges than Sharp Bilinear |
| Smooth | polyphase | `GS_Sharpness_050` | `GS_Sharpness_050` | Soft pixels |
| **Lanczos** (default) | polyphase | `lanczos2_12` | `lanczos2_12` | Sharp and even, with a faint bright or dark line next to hard edges |
| Scanlines | polyphase | `lanczos2_12` | `Scan_Br_110_80` | Dark lines between the lines of the picture. Until V2.0.1 this was the only filter ("CRT emulation") |
| CRT (S-Video) | polyphase | `CRT_Sim_SVideo_H` | `Scan_Br_110_80` | Scanlines, and a mild horizontal blur |
| CRT (Composite) | polyphase | `CRT_Sim_Composite_H` | `Scan_Br_110_80` | Scanlines, and the strong horizontal blur of an old television |

The first three are built into the scaler (`ascal.vhd`) and need no table. The
others use its polyphase mode: to calculate a pixel of the HDMI picture, the
scaler takes the four nearest pixels of the core, multiplies each with a
coefficient and adds them up. Which four coefficients it takes depends on where
the new pixel lies between the old ones, in 64 steps. So a table has 64 rows of
four numbers, which makes 256 words. There is one table for the horizontal and
one for the vertical direction.

The tables are in a block RAM that only the firmware can read (device `0x0008`,
`i_vfilters` in `M2M/vhdl/qnice_wrapper.vhd`). `M2M/tools/make_filter_rom.sh`
collects them for it. `_M2M$FLT_TAB` in `M2M/rom/filters.asm` contains the list
of filters, and `M2M$SET_FILTER` copies the tables of a filter into the scaler and
switches to its mode. A core with a menu calls
`M2M$SET_FLT_MENU`, which finds the selected line. The upgrade card
`doc/upgrading/feature-hdmi-filters.md` shows what the menu and the core need.

### The tables in this folder

The brightness is the sum of the four coefficients of a row, where 256 stands
for 100%. A vertical table with rows below 100% makes scanlines: the darkest row
belongs to the place halfway between two lines.

| File | Source in Filters_MiSTer | Direction | Brightness | Used by |
|---|---|---|---|---|
| `lanczos2_12` | Upscaling - Lanczos Bicubic etc | both | 100% | Lanczos, Scanlines |
| `GS_Sharpness_050` | Upscaling - Recommended | both | 100% | Smooth |
| `SharpBilinear_080` | Upscaling - SharpBilinear | both | 100% | - |
| `CRT_Sim_SVideo_H` | CRT - Simulation | horizontal | 99% to 102% | CRT (S-Video) |
| `CRT_Sim_Composite_H` | CRT - Simulation | horizontal | 98% to 101% | CRT (Composite) |
| `Scan_Br_110_80` | Scanlines - Brighter | vertical | 88% to 110% | Scanlines and both CRT filters |
| `Scan_Br_105_80`, `Scan_Br_115_80`, `Scan_Br_120_80` | Scanlines - Brighter | vertical | 84% to 105%, 92% to 115%, 95% to 120% | - |
| `Scanlines_80` | Scanlines - Standard | vertical | 80% to 101% | - |
| `CRT_Sim_SVideo_V`, `CRT_Sim_Composite_V` | CRT - Simulation | vertical | 40% to 100% | - |

The source is the MiSTer project
https://github.com/MiSTer-devel/Filters_MiSTer, folder `Filters`.

**Why the CRT filters do not use the vertical tables of MiSTer.** In MiSTer the
files `CRT_Sim_*_V` are one of three stages. Behind them come a gamma table,
which makes the picture brighter, and a shadow mask. M2M has only the first
stage. On their own these tables darken a quarter of the rows to about 40%, and
the picture gets a dark band in every line. `Scan_Br_110_80` keeps the average
brightness close to 100%, and the difference between S-Video and Composite is in
the horizontal table anyway. The two files are here for a core that adds the
missing stages. Their coefficients are the same.

### How to add a table: `convert.py`

`convert.py` reads the filter files of MiSTer and writes two files for each:

- `.asm`: the table as `.DW` lines behind a label. The label is the name of the
  file in capital letters.
- `.out`: pairs of address and value for the command `M L` of the QNICE Monitor.
  With it you can load a table into the running scaler over the serial console
  (device `0x0003`). These files are not in git.

Add two lines at the end of the script and run it in this folder:

```
convert_file(MODE_OUT, '<source>.txt', '<name>.out', <address>, 10,
             <skip_header_lines>, <skip_lines>, <shift_right>, <shift_left>)
convert_file(MODE_ASM, '<source>.txt', '<name>.asm', <address>, 10,
             <skip_header_lines>, <skip_lines>, <shift_right>, <shift_left>)
```

| Parameter | Meaning |
|---|---|
| address | only for `.out`: `0x7000` for a horizontal and `0x7100` for a vertical table |
| `skip_header_lines` | the number of lines in front of the first coefficients. They become comments in the `.asm` file |
| `skip_lines` | 1 for a file with 64 rows, 4 for a file with 256 rows, of which every fourth is used |
| `shift_right`, `shift_left` | shift every coefficient by this number of bits, see below |

| Files of MiSTer | `skip_header_lines` | `skip_lines` | `shift_left` |
|---|---|---|---|
| `lanczos2_12` | 6 | 4 | 0 |
| `SharpBilinear_*`, `Scanlines_*`, `Scan_Br_*`, `CRT Simulation (*)` | 7 | 1 | 1 |
| `GS_Sharpness_*` | 11 | 1 | 1 |

Then bring the table to the firmware in one of these ways:

- **Block RAM.** Write the `.asm` file into `CORE_FILTERS` in
  `CORE/m2m-rom/make_rom.sh`, with its path as seen from `CORE/m2m-rom`:
  `CORE_FILTERS=(../../M2M/video_filters/SharpBilinear_080.asm)`. There is room
  for three tables of the core. The firmware uses their numbers: `M2M$VF_CORE`
  for the first one, `M2M$VF_CORE + 1` and `M2M$VF_CORE + 2` for the others. A
  slot without a table contains zeros, and with it the picture is black.
- **Firmware ROM.** Include the `.asm` file in `CORE/m2m-rom/m2m-rom.asm`. It
  takes 256 words of the ROM. The firmware uses its label.

`M2M$LOAD_POLYPHASE` in `M2M/rom/tools.asm` loads two tables into the scaler and
accepts both, a number and a label.

### 256 is 100%

The scaler takes 256 for 1.0. Its function `poly_nn`, which repeats pixels and so
must not change them, shows this: it gives one pixel the coefficient 256 and the
others 0. A row with the sum S makes the picture S / 256 times as bright.

The files of MiSTer do not all count like this. Those with 64 rows take 128 for
1.0, so they need `shift_left` = 1. The Lanczos files with 256 rows take 256 for
1.0 and need `shift_left` = 0. A shift that is one too large makes the picture
twice as bright, which looks washed out, and a coefficient above 511 turns
negative, because the scaler has signed numbers with 10 bits.

`convert.py` stops with an error in these cases: when it does not find exactly 64
rows, when a coefficient does not fit into 10 bits, and when the brightest row
has a sum outside of 240 to 320.

## MiSTer filters that are used for C64MEGA65 Release 1

The choice of optimal filters for our CRT emulation was done by KiDra
in March 2022.

### Compromise solution for Release 1

Release 1 of C64MEGA65 only supports horizontal and vertical filters for
performing the CRT emulation. There is no gamma correction and no shadow mask.

This leads to `Scan_Br_120_80.txt` being a bit too bright but the "pure"
version `Scanline_80.txt` being a bit too dark. We found `Scan_Br_110_80.txt`
being optimal for our purposes - at least as long we are not supporting
gamma correction and shadhow mask: The +10% in brightness compensates the
perceived -10% in brightness due to the emulated scan lines.

### KiDRa's optimal filter choice

#### Horizontal filter: lanczos2_12.txt

"It is the option where you set what upscaling method to use.
I use lanczos2_12.txt, because it adds a bit of blur and imperfection around
edges, without going too blurry (it does not replicate composite blending)."

https://github.com/MiSTer-devel/Filters_MiSTer/blob/master/Filters/Upscaling%20-%20Lanczos%20Bicubic%20etc/lanczos2_12.txt

#### Vertical filter: Scan_Br_120_80.txt

"This one adds the scanlines. Br_120 increases the brightness and thus
counterbalances the darkening of the image caused by the Shadow Mask filter.
80 is rather mild in scanlines, because I do not like these overblown dark
scanlines some folks use."

https://github.com/MiSTer-devel/Filters_MiSTer/blob/master/Filters/Scanlines%20-%20Brighter/120pct%20Brightness/Scan_Br_120_80.txt

#### Gamma Correction: CRT_Simulation.txt

"It corrects the gamma curve, because CRTs and LCDs have different gamma
curves and without correction dark parts of the screen would be too bright.
The `CRT Simulation` version creates nice, crisp colors."

https://github.com/MiSTer-devel/Filters_MiSTer/blob/master/Gamma/CRT%20Simulation.txt

#### Shadow Mask: VGA_Squished_BGR_1987.txt

"The shadow mask adds the aperture grill / slot look. VGA squished is one of
the most finely granular shadow masks and to me adds the delicate look of a
classic crt screen."

https://github.com/MiSTer-devel/ShadowMasks_MiSTer/blob/main/Shadow_Masks/Complex%20(Multichromatic)/CRT%20Styles/Subpixel%20BGR%20(Common)/VGA%20%5BSquished%5D%20%5BBGR%5D%20(1987).txt

##### Non recommended alternative: Commodore_1084_BGR_1987.txt

"Commodore 1084 - I would not use that setting, but here the file so you can
experiment with it ... pattern is too prominent ..."

https://github.com/MiSTer-devel/ShadowMasks_MiSTer/blob/main/Shadow_Masks/Complex%20(Multichromatic)/CRT%20Styles/Subpixel%20BGR%20(Common)/Commodore%201084%20%5BBGR%5D%20(1987).txt

