# Recipes: what lives in a core, and how to copy it

The template contains what every core needs. Some things were built for one machine and live in its core: Ethernet in the C64 core, a floppy engine that writes back to the SD card in the Amiga core, joystick modes in the Game Boy core. They are the best starting point for the next core that needs the same. This chapter is for the agent whose user says "I want what the C64 core does with X". Each recipe says what the thing is, where it is, what to copy as it is, what to write new, and which traps its author met.

The three cores are public, and each of them is built on this template: [C64MEGA65](https://github.com/MJoergen/C64MEGA65) (Commodore 64), [AExp](https://github.com/sy2002/AExp) (Amiga 500) and [gbc4mega65](https://github.com/sy2002/gbc4mega65) (Game Boy and Game Boy Color).

## How to use a recipe

1. Find the subject in the table below, and read the recipe to its end before you copy anything. The traps are at the end.
2. Clone the core and check out the commit that the recipe was written for, see below. The links of this chapter point to files at these commits, and the names in the text are the names in those files.
3. Take the files, not single lines. Where a recipe asks you to change a file below `M2M/` in your core, move the change over by hand: each core has changed its own copy of `M2M/`, so its `framework.vhd` is not your `framework.vhd`.
4. Keep the headers. All three cores have the same license as the template, GPL v3. Single files can have other terms, above all files from the MiSTer core or from the MEGA65 project: read the header before you copy one. Decision 2 of [Starting a new core](../starting-a-core.md#round-1-before-the-first-line-of-code) says what each kind of header means for your core, and what a file without a license means. A copied file keeps its header with the names in it, and your `AUTHORS` file and your README name the core that it comes from.

```
git clone https://github.com/MJoergen/C64MEGA65
git -C C64MEGA65 checkout 7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f
git clone https://github.com/sy2002/AExp
git -C AExp checkout 0ffd8f1f94d824a9f8caa3b3a738383b01b6006d
git clone https://github.com/sy2002/gbc4mega65
git -C gbc4mega65 checkout 5fc0ad7b8f612b8ea37895581464f642f8638d6d
```

A path like `AExp: CORE/vhdl/main.vhd` means that file in that core. A path without a name in front of it is a file of the template, and so of your core.

Seven words appear in most recipes:

- **QNICE** is the small processor inside the template that runs the menu and reads and writes the SD card. The core does not see it.
- **The Shell** is the firmware of QNICE. It calls routines of your core at fixed places. These routines are called *callbacks*, and they are in `CORE/m2m-rom/m2m-rom.asm` and in the files of the same folder that it includes.
- **A device** is how QNICE reaches memory or registers of the core: it writes a 16-bit number (the device ID) and a 16-bit window number, and sees 4096 words of that device at the address `0x7000`.
- **A menu bit** belongs to one line of the menu. All of them together are the vectors `main_osm_control_i` (in the clock domain of the core) and `qnice_osm_control_i` (in the clock domain of QNICE). A bit is `'1'` while its line is selected. The constants `C_MENU_...` in `mega65.vhd` name the positions.
- **The board tops** are the four files `M2M/vhdl/top_mega65-r3.vhd` to `top_mega65-r6.vhd`, one for each version of the MEGA65 board. They are the outermost VHDL files: a pin of the FPGA reaches the core only through them.
- **HyperRAM** is a memory chip of the MEGA65 with 8 MB. It takes what is too big for the block RAM inside the FPGA, for example disk images.
- **A clock domain** is all logic that runs on the same clock. A signal that goes from one domain to another needs a circuit made for this crossing and a timing constraint, see [Clocks and resets](clocks-and-resets.md).

## All recipes

The last column names the issue of the template that the recipe answers.

| You want | Look at | Issue |
| --- | --- | --- |
| [blanking signals for a machine that has only sync](#a-blanking-generator-for-a-core-that-has-only-sync) | C64 core | #18 |
| [a joystick on the cursor keys, joystick modes of a console](#a-joystick-on-the-cursor-keys-and-joystick-modes) | Game Boy core | #26 |
| [a second and a third fire button](#a-second-and-a-third-fire-button) | Amiga core | #50 |
| [several keyboard layouts, or keys with a function that the user chooses](#keyboard-layouts-and-keys-that-the-user-assigns) | Amiga core, C64 core | #64 |
| [data of the core stored on the SD card: disks, high scores, savegames](#writing-data-of-the-core-back-to-the-sd-card) | Amiga core | #46, #69 |
| [Ethernet](#ethernet) | C64 core | #47 |
| [a picture that the user can move and crop, with values from a file](#a-picture-that-the-user-can-move-and-crop) | Amiga core | #43 |
| [the audio filters of the machine](#the-audio-filters-of-the-machine) | Amiga core | - |
| [the real floppy drive of the MEGA65](#the-real-floppy-drive-of-the-mega65) | C64 core, Amiga core | - |
| [the date and the time](#the-real-time-clock) | Amiga core, C64 core | #30 |
| [a logic analyzer inside the FPGA](#a-build-with-logic-analyzers) | C64 core | - |
| [a website from the documentation, and documentation in a release](#a-website-from-the-documentation) | Amiga core, Game Boy core | - |
| [a menu with free colors](#a-menu-with-free-colors) | no core has it | #3 |

## A blanking generator for a core that has only sync

The template needs four timing signals from the core: the two sync signals `video_hs_o` and `video_vs_o`, and the two blanking signals `video_hblank_o` and `video_vblank_o`, which are `'1'` outside the visible picture. The scaler of the HDMI output takes the pixels between the blanks as the picture, so without blanking there is no picture. Many MiSTer cores of old computers deliver only the sync, because a cathode ray tube needs nothing else. Then the core makes the blanking itself.

**Where** (C64 core)

- [`C64_MiSTerMEGA65: rtl/video_sync.vhd`](https://github.com/MJoergen/C64_MiSTerMEGA65/blob/9026e14683df93c98c90a20b2a9eddcb84db2ea0/rtl/video_sync.vhd), the generator. It is part of the MiSTer core, which C64MEGA65 has as a submodule. In a clone of C64MEGA65 you get it with `git submodule update --init CORE/C64_MiSTerMEGA65`.
- [`C64MEGA65: CORE/vhdl/main.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/main.vhd), the instance `video_sync_inst`.
- [`C64MEGA65: doc/developers/video.md`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/doc/developers/video.md), the section "The picture that leaves the C64", with a drawing of the frame.

**How it works.** The entity counts the pixels since the last horizontal sync (`dot_count`) and the lines since the last vertical sync (`line_count`), and switches the blanks at fixed positions. For PAL these are the lines that matter:

```vhdl
if line_count = 298 then vblank <= '1'; end if;
if line_count = 028 then vblank <= '0'; end if;

if wide = '0' then
   if dot_count  = 489 then hblank <= '1'; end if;
   if dot_count  = 107 then hblank <= '0'; end if;
```

What is left is a picture of 382 x 270 pixels: the screen of the C64 with a part of its border. The entity also makes new sync pulses at fixed positions (`hsync_out`, `vsync_out`), because the horizontal sync of the C64 is much too long: 12.7 microseconds become 4.8.

**To copy it.** Write your own file after this pattern, with your own numbers. The file has only 113 lines. Three things in it belong to the C64: a pixel takes four clock cycles (`clk_cnt` has two bits and starts again at each horizontal sync), there is one set of numbers for PAL and one for NTSC (the input `ntsc`), and all numbers count from the edges of its video chip. For your machine, take the first and the last visible pixel and line from the documentation of its video chip, or from the MiSTer core. If you have neither, make the visible window large first, look at the picture, and then cut it down. In the template all four signals are `'1'` while the sync or the blanking lasts. Name your entity differently if your MiSTer core contains a `video_sync` as well.

**Traps**

- Take the numbers from your machine, not from a file with the same name. Copies of `video_sync.vhd` with slightly different positions exist. One with 106 and 490 instead of 107 and 489 makes the picture of the C64 one pixel too wide on each side.
- Fixed numbers fit a machine with a fixed raster. A machine whose software programs the raster, for example one with a CRTC 6845 as in the Commodore PET, needs a generator that takes the positions from the registers of that chip.
- In this file the new vertical sync changes in the same clock cycle in which a horizontal sync begins. Keep that, so that a frame has a whole number of lines on every output.

## A joystick on the cursor keys, and joystick modes

A user without a joystick wants to play with the cursor keys, or a user with a joystick wants to play a machine that had a joypad with more buttons than a joystick has. Both are a small piece of logic in `keyboard.vhd` of the core. Which keys are free for it differs from machine to machine, so this is work for each core.

**Where** (Game Boy core)

- [`gbc4mega65: CORE/vhdl/keyboard.vhd`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/CORE/vhdl/keyboard.vhd), 165 lines: the joypad on the keyboard, and the process `map_joystick` with the joystick modes.
- [`gbc4mega65: CORE/vhdl/joystick_assist.vhd`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/CORE/vhdl/joystick_assist.vhd), the "Jump & Run Improvements".
- [`gbc4mega65: CORE/vhdl/config.vhd`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/CORE/vhdl/config.vhd), the submenu `Joystick: %s` with the lines `Standard, Fire=A`, `Standard, Fire=B`, `Up=A, Fire=B` and `Up=B, Fire=A`, and below them `Jump & Run Improvements` with `Off`, `Soft` and `Full`.
- [`gbc4mega65: CORE/vhdl/mega65.vhd`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/CORE/vhdl/mega65.vhd), the signals `main_gb_joy_map` and `main_gb_jump_assist`: the menu bits become two codes of two bits.
- [`gbc4mega65: doc/joystick.md`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/doc/joystick.md) explains the modes and the improvements to the user, with measured numbers.

**How it works.** The template tells the core about one key after the other: `key_num_i` counts through the 80 keys, about 900 times per second, and `key_pressed_n_i` says whether this key is down. The core stores the answer in a vector with one bit per key. The keys 73 and 74 are cursor up and cursor left, 2 and 7 are cursor right and cursor down. All signals are `'0'` while something is pressed, so a key and a joystick direction are combined with `and`:

```vhdl
matrix_dir_n(0) <= key_right_n  and joy_right_n;
matrix_dir_n(1) <= key_left_n   and joy_left_n;
```

The joystick modes work the same way. In the mode `Up=A, Fire=B` the direction "up" also presses the button A, so the player jumps by pushing the stick up, as on a home computer:

```vhdl
when "10" =>                  -- Up=A, Fire=B
   joy_a_n <= joy_up_n;
   joy_b_n <= joy_fire_n;
```

**A joystick for a computer core.** Let the user switch it on, because the keys are needed for typing: with a menu line, or with Caps Lock, whose state the core gets as `main_kb_capslock_n_i` (`'0'` while the light of the key is on). While it is on, combine the cursor keys and one more key, for example Space (key 60), with the joystick lines that go into the machine, and hide the same keys from the keyboard of the machine. The [chapter on inputs](inputs.md#recipes) shows both as VHDL. It is a sketch: no core has this switch. In the C64 core Caps Lock switches the turbo, and in the Amiga core it is a key of the machine.

**To copy it.** `map_joystick` and the merging lines can be copied as they are. The readout at the end of the file (`read_matrix`, with `joy_p54_i`) is the joypad register of the Game Boy and has to become the input of your machine. `joystick_assist.vhd` knows nothing about the Game Boy. It takes the five lines of a joystick and gives them back with better timing, and needs only the frequency of the core clock (`G_CLK_FREQ`). Copy it if your machine has games that jump with a button. It prolongs a short push up to at least 80 ms (`Soft`) or 200 ms (`Full`), keeps the direction left or right while the stick passes through the middle, and passes a press on at once, with one exception: a press that follows a release within 33 ms waits until these 33 ms are over (`C_REARM_MS`), so that the game sees two presses.

**Traps**

- The Shell changes the bits of a menu group one after the other, so for a moment no line of the group is selected, or two are. The decoders in the `mega65.vhd` of the Game Boy core take the first bit that they find and end with the default mode in their last branch, so that both moments give a mode that works. In your core use the function `selected_line` of the template, which keeps the old mode in these moments ([The on-screen menu](menu.md#the-moment-without-a-bit)).
- `KEYBOARD_AT_OSD`, `JOY_1_AT_OSD` and `JOY_2_AT_OSD` in `config.vhd` decide whether keys and joysticks reach the core while the menu is open. The Game Boy core lets the joysticks through and not the keyboard, because the cursor keys move the menu.
- The improvements belong only to the modes in which "up" is a button. `main.vhd` gates them with `gb_joy_map_i(1)`. In a normal mode they would hold a direction that the player has released.

## A second and a third fire button

The joystick ports of the MEGA65 have nine pins, and only five of them are the joystick of the 1980s: four directions and one fire button. Machines with more buttons put the second one on pin 9 and the third one on pin 5, the two pins that the C64 uses for paddles. Every core gets the paddle values already, as `main_pot1_x_i` (pin 9 of port 1), `main_pot1_y_i` (pin 5 of port 1) and `main_pot2_x_i`, `main_pot2_y_i` for port 2. So more buttons are a small process in the core.

**The hardware decides which buttons work at all.** The paddle pins of the MEGA65 have no pull-up resistor, on no board from R3 to R6, and the FPGA cannot drive them. They only measure how fast the pin charges a capacitor. An open pin and a pin that is connected to ground look the same:

| What is on the pin | Value in the core |
| --- | --- |
| nothing | `0x00` |
| ground (a passive button that is pressed, as in an Amiga mouse) | `0x00` |
| +5 V (the pressed second button of a C64GS joystick; an adapter with a pull-up whose button is released) | close to `0xFF` |

So a button that connects the pin to +5 V works, and a button that only connects the pin to ground is invisible, whatever the core does. For those, the user needs an adapter with a pull-up resistor. The Amiga core recommends 2 kOhm from pin 7 (+5 V) to pin 9, and another 2 kOhm from pin 7 to pin 5.

**Where** (Amiga core)

- [`AExp: CORE/vhdl/main.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/main.vhd), the process `pot_buttons` and the lines below it (`pot_rmb`, `pot_mmb`): the right and the middle button of an Amiga mouse.
- [`AExp: doc/developers/architecture.md`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/developers/architecture.md), section 11.2 "The right and middle buttons" with the circuit, and section 11.3 with a table of mice and adapters.

**How it works.** Bit 7 of the paddle value is the level of the pin. For a button to +5 V nothing more is needed: it is pressed while bit 7 is `'1'`. The Amiga core has the more difficult case, an adapter that holds the pin high and pulls it low when the button is pressed. Then "pressed" looks like "nothing connected", and an empty port would press the button forever. So the process believes a low pin only after it has seen it high:

```vhdl
if pot1_x_i(7) = '1' then
   rmb_capable  <= '1';
   rmb_watchdog <= 0;
elsif rmb_capable = '1' then
   if rmb_watchdog = C_POT_BTN_TIMEOUT then
      rmb_capable <= '0';
   else
      rmb_watchdog <= rmb_watchdog + 1;
   end if;
end if;
```

After 30 seconds of "pressed" without a break (`C_POT_BTN_TIMEOUT`) it forgets the device, because that is what a pulled plug looks like.

**To copy it.** For a button to +5 V write one line per button. For the other kind copy the process `pot_buttons`, its signals (`rmb_capable`, `rmb_watchdog`, `mmb_capable`, `mmb_watchdog`), the constant `C_POT_BTN_TIMEOUT`, which has to be 30 times the frequency of your core clock, and the two lines below the process that make `pot_rmb` and `pot_mmb`. Replace `amiga_rst` by the reset of your machine. The process serves port 1 only, so a second port needs a second copy. What a button does in the machine is your part.

**Traps**

- **The two kinds are opposites.** The line for a button to +5 V says "pressed" while the pin is high, and an adapter with a pull-up holds the pin high while nothing is pressed. So a core supports one kind, or it has a menu line with which the user selects the kind.
- A new value arrives about every half millisecond. That is fast enough for a button and too slow for a protocol on the pin.
- Paddles, a Commodore 1351 mouse and an Amiga mouse that the template translates into a 1351 (`main_mouse_amiga_o`) move the same values. A core that supports them as well needs a menu line that says what is in the port, otherwise a paddle or a mouse presses buttons.
- "Flip joystick ports" (`qnice_flip_joyports_o`) exchanges the paddle values together with the joystick lines in both directions. A core that flips the ports by itself in `main.vhd` has to exchange all of them: the lines that it reads, the lines that it pulls low, and the paddle values.
- Some adapters press two opposite directions at the same time to signal another button. The core sees both lines low and can decode this without any help of the template. Decide it before the directions go into a machine that does not expect up and down together.

## Keyboard layouts, and keys that the user assigns

Two wishes that sound alike and have different answers. *Several layouts:* the user chooses how the keys of the MEGA65 become keys of the machine, for example by the character printed on the key or by the position of the key. *Assignable keys:* the user chooses what a few keys do that the machine does not need. Both need no file of their own on the SD card: the choice is a menu line, and the menu saves its settings.

### Several layouts

**Where** (Amiga core)

- [`AExp: CORE/vhdl/keyboard.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/keyboard.vhd): the tables `C_KEYMAP_MEGA65` and `C_KEYMAP_AMIGA`, the function `resolve`, and a long header that explains both modes.
- [`AExp: CORE/vhdl/config.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/config.vhd): the headline `Keyboard` with the two lines `Amiga` and `MEGA65`.
- [`AExp: CORE/vhdl/mega65.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/mega65.vhd): the port `keyboard_mode_i` of `main.vhd` is the menu bit `C_MENU_KBD_AMIGA`.
- [`AExp: doc/keyboard.md`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/keyboard.md), the page for the user, with both layouts as tables.
- [`AExp: CORE/sim/keyboard/`](https://github.com/sy2002/AExp/tree/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/sim/keyboard), three simulations; `run.sh` takes about 1.5 minutes.

**How it works.** The mode `MEGA65` types the character that is printed on the key, the mode `Amiga` sends the key at the same position of an Amiga keyboard. The second one is a table with 80 entries. The first one is a table and more: `Shift` and `2` is a quotation mark on the MEGA65 and an `@` on the Amiga, so the core has to send another key and hide or press the shift key of the machine while the key is held. That is the job of `resolve`.

The core decides once per key press which code a key sends, stores it for this key (`key_code`), and sends the same code again when the key is released. So the user can change the layout while a key is down, and no key gets stuck.

**To copy it.** The idea of a table per layout and one menu bit fits every machine that receives key codes: a PC keyboard (PS/2), an Amiga, a Macintosh. The Amiga codes, the shift logic and the flow control with `kbd_ack_i` belong to the Amiga. For a machine that scans a key matrix, start from [`C64MEGA65: CORE/vhdl/keyboard.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/keyboard.vhd) instead and put the choice in front of the matrix.

### Keys that the user assigns

**Where** (C64 core)

- [`C64MEGA65: CORE/vhdl/config.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/config.vhd): the submenu `Keyboard Shortcuts` with one submenu for each of the six keys F9 to F14 (`F9:  %s`). Each of them has the same 11 lines, from `Off` and `Freeze` to `Volume up`.
- [`C64MEGA65: CORE/m2m-rom/shortcuts_c64.asm`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/m2m-rom/shortcuts_c64.asm): the callback `SC_KEY`. It looks up which line of the group is selected (`SC_PICKERS`, `SC_ACTIONS`) and runs the action.
- [`C64MEGA65: CORE/vhdl/keyboard.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/keyboard.vhd): the process `shortcut_keys_proc` and the signals `sc_freeze_i` and `freeze_n`, for the one action that the machine sees itself.
- [`C64MEGA65: doc/developers/menu.md`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/doc/developers/menu.md), the section "Keyboard shortcuts run the menu invisibly".

**How it works.** There are two kinds of actions. What the Shell can do (mount a disk, change the volume, exchange the joystick ports) runs in the Shell. What the machine has to notice at once (here the freeze button of a cartridge) goes through the hardware: `mega65.vhd` takes the menu bit of `Freeze` in each group, and `keyboard.vhd` pulls `freeze_n` low while a key with this function is held.

For an action in the Shell, `SC_KEY` gets the number of the key and does the work in one of three ways:

- *It selects a menu line,* to mount a disk or to load a cartridge. `SC$PRESS` gets a menu group and selects the first line of this group as if the user had done it. It reaches only lines of the main menu: for a line in a submenu or a hidden one nothing happens. In a choice, a group of lines of which exactly one is selected, it always takes the first line, so it is the wrong way for the volume, whose first line is 100%.
- *It changes a setting,* the volume or "Flip joystick ports". `M2M$GET_SETTING` reads the state of a line, `M2M$SET_SETTING` writes it, and `SC$SAVE_LATER` saves the settings. This works for a line in a submenu as well, but no callback runs. In a choice, set the new line first and clear the old one afterwards, as `SC_VOLUME` in `CORE/m2m-rom/shortcut_keys.asm` does, so that the hardware never sees the choice without a line.
- *It runs a routine inside of the invisible menu,* to mount the next disk image of the same folder. `SC$SESSION` gets the address of this routine.

The template has the routines that begin with `SC$` in `M2M/rom/shortcuts.asm` and the two that begin with `M2M$` in `M2M/rom/tools.asm`, with an example of each way in `CORE/m2m-rom/shortcut_keys.asm`: F9 selects a menu line, F13 changes the volume, and F10 mounts the next disk image. [The on-screen menu](menu.md#keyboard-shortcuts) explains the three ways.

**To copy it.** Take the menu groups and the lookup at the beginning of `SC_KEY`, and put your own actions into `SC_ACTIONS`. Three things have to fit: the order of the lines is the same in the menu and in `SC_ACTIONS`, `SC_A_COUNT` is the number of these lines, and `SC_PICKERS` has the first line of each group. The names of menu lines and groups in the firmware come from the VHDL files. In the C64 core they begin with `C64_OSM_` and `C64_OPTM_G_`, in the template with `OSM_` and `OPTM_G_`: the constant `C_MENU_SC_F9` in `mega65.vhd` becomes `OSM_SC_F9`.

### Traps of both

- The MEGA65 has three keys for F9 to F14: F10, F12 and F14 are F9, F11 and F13 with Shift. The machine sees that Shift as well. The C64 core hides both Shift keys from the machine while one of the three keys is held, and it looks at Shift only once, at the moment the key goes down.
- Do not assign a key twice. In the Amiga core the user can choose F11 or F13 as the key that opens the menu. A core that offers this and shortcuts on the same keys has to exclude one of them.
- Caps Lock comes twice in the key scan: key 72 is the state of the lock, key 78 is the key itself, down or up. A layout that uses the key as a normal key takes 78.
- Test a new layout with the software of the machine and not only with a text editor. Some Amiga games, Pinball Dreams for example, work only with the layout that follows the positions.

## Writing data of the core back to the SD card

A machine changes data that should still be there tomorrow: a floppy disk, the battery RAM of a cartridge, the high scores of an arcade game. If the machine has a disk drive from MiSTer, the virtual drives of the template do this, and you need no recipe ([Drives and loading](drives.md)). This recipe is for everything else. The Amiga core has no such drive: its three floppy drives read their disks from HyperRAM in hardware, and its firmware writes the changed tracks back into the image file in the background.

**One limit first.** The FAT32 code of QNICE can only overwrite the bytes of a file that exists. It cannot create a file, and it cannot make one longer or shorter. So a core with high scores or savegames needs a file of the right size on the SD card before the first save. Put one filled with zeros into your release, as `make_release.py` does it with the settings file (that one is filled with `0xFF`), and describe it in your README. The script knows no file of this kind, so write a file `CORE/release_hooks.py` whose function `after_package` puts yours into the release folder, see [Building](building.md#steps-of-your-own-corerelease_hookspy).

**Where** (Amiga core)

- [`AExp: doc/developers/floppy-adf.md`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/developers/floppy-adf.md) explains the whole subject, 1,500 lines, written for a reader who knows this template and no Amiga. (An ADF file is the image of an Amiga disk: all its sectors, one after the other.) For the way back to the SD card read the sections 8 and 9.
- [`AExp: CORE/m2m-rom/m2m-rom.asm`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/m2m-rom/m2m-rom.asm): the callback `HANDLE_CORE_IO`, and `FLUSH_ADF_STEP`, `ADF_SEL_WBC`, `ADF_DISARM`, `ADF_WIPE_DIRTY`, `ADF_DUP_CHECK`, `PREP_LOAD_IMAGE`.
- [`AExp: CORE/vhdl/adf_mount_wrapper.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/adf_mount_wrapper.vhd): the QNICE device of one drive. It holds the window into HyperRAM and the list of changed tracks.
- [`AExp: CORE/vhdl/adf_track_engine.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/adf_track_engine.vhd): the drive itself. It reads sectors from HyperRAM and writes them there, without QNICE.

**How it works.** The data has three stations:

```
 the machine            HyperRAM                    SD card
 writes a sector  --->  the whole disk image  --->  the .adf file
                  |                           ^
                  |  "track 17 has changed"   |  firmware: 512 bytes per call
                  +--> one bit per track -----+  of HANDLE_CORE_IO
```

1. The hardware of the core writes the data into its copy in HyperRAM and sets a bit: this track has changed. There are 166 bits per drive, in the window `0xFFFE` of the QNICE device.
2. Each write starts a countdown of 2 seconds again. The firmware begins only after 2 seconds without a write, so that a burst of writes becomes one save.
3. The Shell calls `HANDLE_CORE_IO` in every pass of its main loop, and also while the menu or the file browser is open. Each call does one small step: find a changed track, clear its bit, move to its place in the file, or write 512 bytes.
4. While a bit is set, the drive light is yellow, which means: do not switch off. The bit is cleared when the save of a track begins, so the last bytes reach the card a moment after the light has changed.

This is the step that writes, without the loop around it. `R6` is the file handle, a small structure of the FAT32 code that describes the open file and the position in it, and `R7` points into the window of the device, where each word is one byte of the file:

```
_FADF_WLOOP     MOVE    R6, R8
                MOVE    @R7++, R9               ; one file byte per word
                SYSCALL(f32_fwrite, 1)
                CMP     0, R9
                RBRA    _FADF_FATAL, !Z
                SUB     1, R5
                RBRA    _FADF_WLOOP, !Z
```

After the 512 bytes it calls `f32_fflush`, which writes the buffer to the card.

### High scores and savegames

None of the three cores saves these, so the following is a plan that uses the parts of the Amiga core, and nobody has tried it as a whole. The steps 4 to 6 have run in the emulator: the file arrived on the card, also while a virtual drive was saving, and after a change of the card nothing was written. You need much less than the Amiga core, because the data is one small block.

1. **A window for the data.** Give QNICE a device with the RAM of the machine as its window, one byte of the file per address. A dual-port RAM is enough. QNICE reads and writes on the falling edge of its clock, so the port for QNICE gets `FALLING_A` or `FALLING_B` set to `true` (`dualport_2clk_ram`). The device ID is `0x0100` or higher.
2. **Two status bits.** Put them into a second window of the same device, as the Amiga core does in window `0xFFFE`. Bit 0 says "changed": a write of the machine sets it, the firmware clears it, and if both happen in the same clock cycle, the write wins. Bit 1 says "changed, and no write for 2 seconds". The countdown is a counter in the hardware that each write starts again, so the firmware has no time to measure. The process `p_wbc` in `adf_mount_wrapper.vhd` has both bits. Both live in the clock domain of QNICE, and the write of the machine comes from the clock domain of the core. Hold the write signal for some clock cycles and take it over with `cdc_stable`. A crossing for single pulses (`cdc_pulse`) loses writes that follow each other within four cycles.
3. **Load the file at the start.** Add it to `C_CRTROMS_AUTO` in `globals.vhd` as an optional file, see [Drives and loading](drives.md). The Shell then copies it into the window before the machine starts.
4. **Open the file a second time, for writing.** The Shell has one file handle (`CRTROM_AUT_FILE`) for all files that it loads at the start, and uses it again for the next one. So declare a handle of your own, a variable of `FAT32$FDH_STRUCT_SIZE` words, and open the file with `f32_fopen` in `PREP_START`, through `HANDLE_DEV`, the device handle of the Shell. Two more variables decide whether step 5 may write: one says that the handle is valid, the other that a save is running. Set both to 0 in `START_FIRMWARE`, before the jump to `START_SHELL`. The Shell calls `HANDLE_CORE_IO` already while it shows the welcome screen, which is before `PREP_START`, and after a long press of the reset button the RAM still holds what was in it. So without this step, an old "a save is running" can write through a handle that nobody has opened. When `f32_fopen` has found the file, set the first variable to 1 and copy `VD_SDGEN`, the number of the SD card, into a third one. If the file is not on the card, the first variable stays 0 and the core never saves.
5. **Save in small steps.** In `HANDLE_CORE_IO`, do nothing while the handle is not valid. Otherwise look at bit 1. If it is set, clear bit 0 and remember that a save is running and that it begins with byte 0. In every call while a save is running, go to the place in the file with `f32_fseek`, write 512 bytes as above, and call `f32_fflush`. Count them as written only if none of the three has returned an error. After `SDG_ERR_LATE` or `FAT32$ERR_CORRUPT_DH` the 512 bytes are not on the card, so write them again in the next call. When the whole file is written, no save is running any more.
6. **Give the handle up when the card is gone.** Compare `VD_SDGEN` with your copy in every call, and in a call that writes ask `SDG$CHECK` first. If the number is another one, if `SDG$CHECK` returns the carry flag 0, or if one of the calls of step 5 ends with another error than the two above, set both variables to 0. Then the core saves nothing until its next start. [Drives and loading](drives.md#recipes) explains these rules under "When a file may still be written".

For step 4, `PREP_START` can look like this. Usually nobody has mounted the card for `HANDLE_DEV` at this moment, so the first call returns the carry flag 0. The names with `SAVE_` are yours:

```
                RSUB    SDG$CHECK, 1            ; is this card mounted already?
                RBRA    _SAVE_OPEN, C
                RSUB    WAIT_FOR_SD, 1          ; many cards need two seconds
                RSUB    FB_RE_INIT, 1           ; forget the list of the browser
                RSUB    SDG$MOUNT, 1            ; R9: 0 or an error code
                CMP     0, R9
                RBRA    _SAVE_NONE, !Z
_SAVE_OPEN      MOVE    HANDLE_DEV, R8
                MOVE    SAVE_FDH, R9            ; your file handle
                MOVE    SAVE_NAME, R10          ; "/mycore/scores.dat"
                XOR     R11, R11                ; "/" separates the folders
                SYSCALL(f32_fopen, 1)
                CMP     0, R10                  ; 0: the file is open
                RBRA    _SAVE_NONE, !Z
```

`FB_RE_INIT` makes the file browser forget its list, because after a mount this list belongs to the card before. The lines work in `PREP_START`, `OSM_SEL_PRE`, `OSM_SEL_POST` and `SC_KEY`. In every other callback never call `FB_RE_INIT` or `SDG$MOUNT`: the file browser can be open there, and then a mount can stop the core. [A file that your core opens itself](drives.md#a-file-that-your-core-opens-itself) has the reasons, and what else belongs to reading a file. One of its steps also belongs into these lines: call `SDG$BEGIN` in front of `f32_fopen` and `SDG$WAS_RESET` behind it, and open the file again if the carry flag is 1. If somebody touches a card at this moment, the place of the file can be wrong, and a save would destroy another file. Write the complete path into `SAVE_NAME`, beginning with `/`. The text stays outside of the markers of [the string ROM](firmware.md#the-string-rom), because `f32_fopen` needs the characters. The Amiga core opens its screen file in the same way (`LOAD_SCREEN_OFFSETS`), but through `CONFIG_DEVH`, the device handle of the settings file. Do not copy this, also not for a file that you only read. A read through `CONFIG_DEVH` while a drive saves destroys a sector of its disk image, without a message, because the two device handles share one sector buffer and do not know of each other. And after a change of the card each read ends with an error, mostly until the next start of the core. This can happen in `PREP_START` already, because the user can change the card while the welcome screen is open. Through `HANDLE_DEV` the library first writes what a drive has in the buffer, and after a change of the card the lines above mount the new one.

A game that the user selects in the menu has a save file of its own. The Shell keeps one handle per menu line for those files (`HNDL_RM_FILES`), and the Amiga core shows how to take a copy of it after each load.

### A drive that is too fast for the firmware

In the virtual drives the firmware copies each block that the machine asks for, and a fast drive has to wait for it. `adf_track_engine.vhd` shows the other way: the image is in HyperRAM after the mount, and the hardware fetches each sector from there through an `avm_cache` and an `avm_fifo` (see [Memory](memory.md)). The firmware is not involved in a read at all. Take this path from the Amiga core. The code around it that makes and reads the bit pattern of a floppy (MFM), and the 166 tracks, belong to the Amiga.

### Traps

- **The file handle belongs to the mount.** The Shell opens the handle again for the next file before your code hears of it. The Amiga core copies the handle after each mount and throws the copy away when a new load begins (`ADF_DISARM`). With a handle that is out of date, the save goes into the file of another disk. This also holds for a file that the core refuses: the old file stays loaded then, but the handle of its menu line belongs to the refused file ([Drives and loading](drives.md#loading-from-the-menu)).
- **A new SD card makes every handle worthless,** also when the first card comes back later. `VD_SDGEN` changes when a card is gone and when one is mounted, so compare it, and keep a note of your own that the handle is dead. The code of the Amiga core compares the slot of the card instead (`ADF_SD_SLOT`) and does not notice another card in the same slot.
- **There is one sector buffer for the whole machine.** It is in the SD card controller, and the settings file and the file browser use it as well. The FAT32 library keeps order only among the files of one device handle, so open yours through `HANDLE_DEV`. Call `f32_fflush` after each 512 bytes, before you return. If you forget it, the Shell writes the sector for a file of `HANDLE_DEV` right behind your call. If it is too late for that, the next access to your file ends with `FAT32$ERR_CORRUPT_DH`, and the data is lost.
- **Two errors are no reason to stop.** The code of the Amiga core stops the machine at every error of the FAT32 library. `SDG_ERR_LATE` and `FAT32$ERR_CORRUPT_DH` only say that a sector was not written: write it again. The Amiga core also calls `f32_fseek` in one call and `f32_fwrite` in the next one. Do both in the same call, because the place in the file can be wrong when somebody has touched the card in between.
- **Clear the bit before you read the data, not after it.** If the machine writes again while you save, the bit is set again and the track is saved again. The other order loses that write.
- **32-bit addresses.** A second `ADD` between an `ADD` and its `ADDC` destroys the carry, and calculating the address of a variable is such an `ADD`. Then each block behind the first 64 KB of the file lands 64 KB too low. `M2M/tools/check_firmware.py` of the template finds this mistake.
- **One file in two drives.** Both drives collect their own changes, and the one that saves last wins. `ADF_DUP_CHECK` refuses the second mount.

## Ethernet

The MEGA65 has an Ethernet port with 100 Mbit/s on all boards, and the template leaves it off. The C64 core uses it for a simulated network card, the RR-Net. What it has below that card fits any core: complete Ethernet frames go in and out as a stream of bytes, in the clock domain of the core. Protocols such as ARP, IP and TCP are the work of the core or of the software that runs on it, as on a real machine with a network card.

What it costs: about 1,400 lines of VHDL that you copy, nine ports through the board tops, one more output of the clock generator, constraints in all four board files, and one block RAM.

**Where** (C64 core)

- [`C64MEGA65: doc/developers/rr-net.md`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/doc/developers/rr-net.md): read the section "From the register file to the wire" first.
- [`C64MEGA65: M2M/vhdl/controllers/ethernet/eth_rmii.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/M2M/vhdl/controllers/ethernet/eth_rmii.vhd): sends and receives frames on the pins (the MAC). It adds and checks the checksum of the frame.
- [`C64MEGA65: M2M/vhdl/controllers/ethernet/eth_wrapper.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/M2M/vhdl/controllers/ethernet/eth_wrapper.vhd): everything between the core and the pins. This is the entity that you instantiate.
- [`C64MEGA65: M2M/vhdl/axis_fifo_async.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/M2M/vhdl/axis_fifo_async.vhd) and [`C64MEGA65: M2M/vhdl/axis_dropper.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/M2M/vhdl/axis_dropper.vhd): the clock domain crossing, and a buffer of 4 kB for received frames that drops a frame as a whole if it is damaged or does not fit.
- [`C64MEGA65: M2M/vhdl/framework.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/M2M/vhdl/framework.vhd) (`eth_wrapper_inst`), [`C64MEGA65: M2M/vhdl/clk_m2m.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/M2M/vhdl/clk_m2m.vhd) (`eth_clk_o`, `eth_rst_o`), [`C64MEGA65: M2M/common.xdc`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/M2M/common.xdc) and the board file, for example [`C64MEGA65: M2M/MEGA65-R6.xdc`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/M2M/MEGA65-R6.xdc) (`pblock_eth`).
- [`C64MEGA65: CORE/vhdl/rrnet.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/rrnet.vhd): the simulated network chip CS8900A of the RR-Net.

**How it works.** The core sees two streams. A byte moves in each clock cycle in which `valid` and `ready` are both `'1'`, and `last` marks the last byte of a frame:

```
 core clock                                              eth_clk, 50 MHz

 core_tx_*  ---->  FIFO, 4 bytes  ------------------->  eth_rmii  ---->  PHY
 core_rx_*  <----  axis_dropper, 4 kB  <----  FIFO  <-  eth_rmii  <----  PHY
```

The PHY is the chip next to the connector (KSZ8081). It agrees on the speed with the other side of the cable by itself.

**To copy it**

1. Copy the four files `eth_rmii.vhd`, `eth_wrapper.vhd`, `axis_fifo_async.vhd` and `axis_dropper.vhd` unchanged and add them to all four Vivado projects. `eth_wrapper.vhd` reads the constant `ETH_FIFO_ADDR_BITS` from `globals.vhd`: 12 means 4 kB.
2. Add the clock. The clock generator of the template (`i_clk_qnice` in `M2M/vhdl/clk_m2m.vhd`) runs at 1200 MHz inside, so `CLKOUT5` with `CLKOUT5_DIVIDE => 24` gives the 50 MHz. The C64 core runs its generator at 1000 MHz and divides by 20. Do not copy that part, because the HyperRAM clocks come from the same generator. Add the clock buffer and the reset (`i_xpm_cdc_async_rst_eth`) as in the C64 core.
3. Instantiate `eth_wrapper` in `framework.vhd`, take its pins and the nine core signals up to the four board tops, and remove the lines there that hold the Ethernet pins at a fixed level. The pins are in the constraint files already. `python3 M2M/vhdl/tests/board_tops/check.py` finds a port that you forgot in one of the tops.
4. Move the constraints over: `create_generated_clock` for `eth_clk`, the block that begins with `# Generic CDC. Used in M2M/vhdl/controllers/ethernet/eth_wrapper.vhd` in `common.xdc`, the three `IOB TRUE` lines, and `pblock_eth` in each board file.
5. Write the part that belongs to your machine. For a machine with a CS8900A, `rrnet.vhd` is a good start, but it needs one thing more: its RAM starts with the reset values of the chip, through the generic `INIT_VAL` of `tdp_ram.vhd`, and `tdp_ram.vhd` of the template has no such generic. Move only the generic over. The rest of that file differs on purpose: in the template a written word appears on the output of the same port at once, in the C64 core the old word appears.

**Traps**

- **The constraints name instances by their full path**, for example `i_framework/eth_wrapper_inst/axis_fifo_async_rx_inst`. If you give an instance another name, the constraint matches nothing, Vivado only prints a warning, and the crossing is not timed. Keep the names, and add the constraints to the list in `CORE/signoff_gates.tcl`, which checks after a build that they matched something.
- **A frame has to be complete before you start to send it.** The MAC needs a byte every 80 ns. If the next byte is missing in the middle of a frame, it breaks the frame off. The core clock has to be at least 12.5 MHz for the same reason.
- **The cable cannot wait.** While the core does not read, received frames collect in the 4 kB, and then they are dropped and counted (`core_rx_cnt_drop_o`). A slow machine needs this buffer.
- **100 Mbit/s only.** The network has to offer it. There is no filter for addresses either: the core sees every frame on the cable and decides.
- **Not tested on every board.** Received frames were checked on an R6. There is no record of a test on R3, R4 or R5, although the pins and the chip are the same.
- **The bench of the MAC** is `tb_eth_rmii` in the folder of the controller. If your GHDL does not know the option `--coverage`, remove it from `Makefile.inc`.

## A picture that the user can move and crop

Programs of some machines draw their picture at different places of the screen. The Amiga is the extreme case: one game sits too far left, the next one shows garbage in the border. The Amiga core lets the user correct this for each of the four screen modes of the machine, on HDMI and on the VGA connector, without a new bitstream. If your machine has one screen mode, you need only a part of it: a few menu lines with fixed steps instead of a file.

**Which part is where**

| Part | Where it is |
| --- | --- |
| moving the picture on the VGA connector, and hiding its edges | in the template: the record `qnice_vga_adjust_o` in `mega65.vhd`, and the constant `VGA_ADJUST` in `globals.vhd`, which has to be `true`; see [Video](video.md) |
| showing only a fixed part of the picture on HDMI | in the template: the constant `HDMI_ZOOM_WINDOWS` in `globals.vhd` has two windows, and `mega65.vhd` selects one; see [Video](video.md#zoom-in-the-part-of-the-picture-that-is-shown). If this is enough for your machine, you change nothing below `M2M/` |
| cropping the picture on HDMI at each edge, with values that the user changes | Amiga core, below `M2M/` |
| the table of values in a file on the SD card | Amiga core, firmware |
| finding out which screen mode the machine shows | Amiga core, firmware |
| the editor for the file, on the PC | Amiga core, a Python script |

**Where** (Amiga core)

- [`AExp: doc/screen_adjust.md`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/screen_adjust.md): the page for the user. It explains the three controls and what they can and cannot do.
- [`AExp: CORE/m2m-rom/m2m-rom.asm`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/m2m-rom/m2m-rom.asm): `LOAD_SCREEN_OFFSETS` reads the file, `DETECT_SCREEN_MODE` finds the mode and sends the values to the hardware. The constants begin with `SCR_`.
- [`AExp: aexp_screen_cfg.py`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/aexp_screen_cfg.py), the editor, and the two ready-made files [`AExp: aexp_screen.cfg_16_9`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/aexp_screen.cfg_16_9) and [`AExp: aexp_screen.cfg_4_3`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/aexp_screen.cfg_4_3).
- [`AExp: M2M/vhdl/av_pipeline/digital_pipeline.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/M2M/vhdl/av_pipeline/digital_pipeline.vhd), the process `p_crop`: the crop on HDMI.
- [`AExp: doc/developers/architecture.md`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/developers/architecture.md), section 8.3 "`screen-center`": the wiring.

**How it works.** The file `/amiga/aexp_screen.cfg` has a header of four bytes (`A`, `X`, the version, the number of modes) and one row of ten numbers per mode: four for the crop on HDMI, four for the edges on VGA, two for the position on VGA. The firmware reads it once at the start, in the callback `PREP_START`, and again when the user selects `Reload Screen Config` in the menu. If the file is missing or damaged, all numbers are 0 and the picture stays as it is.

The callback `HANDLE_CORE_IO` looks at the size of the picture that the scaler has measured (`M2M$SYS_CORE_X`, a register of the template) and at the interlace flag (`M2M$SYS_CORE_FLAGS`, a register that only the Amiga core has). A width of about 377 pixels is the low resolution, about 754 the high resolution. When it has seen the same mode several times in a row, it writes the ten numbers of this mode to the hardware.

The crop on HDMI gives the scaler a smaller rectangle of the picture, and the scaler enlarges it to the full size again. So cutting off the left edge also moves the picture to the left. That is enough to center it, but it is not a pure move.

**To copy it**

- *The template's part:* set `VGA_ADJUST` to `true`, otherwise the values have no effect. The record has six fields. `POS_X` and `POS_Y` move the whole picture, `EDGE_LEFT`, `EDGE_RIGHT`, `EDGE_TOP` and `EDGE_BOTTOM` move one edge of the visible window. A positive value means to the right or down. So `EDGE_LEFT` and `EDGE_TOP` hide something with a positive value, `EDGE_RIGHT` and `EDGE_BOTTOM` with a negative one. If your machine has interlace, `video_fl_o` has to be connected as well, otherwise the upper and the lower edge are one line off in every second field. [Video](video.md#the-position-of-the-picture) has the units and what the picture has to be like.
- *One screen mode:* leave the firmware part out. Add a submenu with fixed steps for each direction, like the one for the volume in [Audio](audio.md#the-menu-lines), and decode the selected line into the field of the record, with the function `selected_line` of `mega65.vhd` or a register like `menu_proc` in `M2M/vhdl/audio_volume.vhd`. One thing is different: take the bits from `qnice_osm_control_i`, because the record belongs to the clock of QNICE. The volume takes them from `main_osm_control_i`, because it works in the clock domain of the core. Step 4 of the card [`feature-screen-center.md`](../upgrading/feature-screen-center.md) shows how the values get into the record. Its decoder is a chain without a register, and while the user goes from one line to the next, it gives the position 0 for a moment. So take the function or the register in its place.
- *Several modes:* copy `SCR_INIT`, the whole block from `LOAD_SCREEN_OFFSETS` to `_SCR_LOGSDEC`, the constants and variables that begin with `SCR_`, and the messages that begin with `MSG_SCR_`. Call `SCR_INIT` from `START_FIRMWARE`. The Shell can call `HANDLE_CORE_IO` before `PREP_START`, and after a long press of the reset button the RAM still holds what was in it, so without `SCR_INIT` old values go to the hardware. The other two are called from `PREP_START`, `OSM_SEL_POST` and `HANDLE_CORE_IO`, as in the Amiga core. `LOAD_SCREEN_OFFSETS` opens the file through `CONFIG_DEVH`, the handle with which the Shell mounts the SD card for the settings file. Use `HANDLE_DEV` in its place, with the lines of [High scores and savegames](#high-scores-and-savegames), which also say what goes wrong with `CONFIG_DEVH`. Besides, `CONFIG_DEVH` is valid at the start only if `SAVE_SETTINGS` in `config.vhd` is `true` or your core loads a file by itself (`C_CRTROMS_AUTO`). Otherwise all values are 0, and no message says why. The code reads the interlace flag from `M2M$SYS_CORE_FLAGS`, which the template does not have. If your machine has no interlace, remove these places (`M2M$SYS_CORE_FLAGS`, `M2M$SYS_CORE_FL_INT`), and only the first two of the four rows are used. The windows of the detection (`SCR_LORES_LO`, `SCR_LORES_HI`, `SCR_HIRES_LO`, `SCR_HIRES_HI`), the number of modes and the names are yours. Change the name of the file and the two letters at its beginning, so that nobody loads the file of another core.
- *The way to the hardware:* the Amiga core sends the values through words 0 to 9 of the general purpose register of QNICE (`M2M$CFD_ADDR`, `M2M$CFD_DATA`), which arrives in `mega65.vhd` as `qnice_gp_reg_i`. Words 0 to 3 are the edges left, right, top and bottom, words 4 to 7 the crop on HDMI, words 8 and 9 the position in x and y. The lower 12 bits of each word are a signed number. Assign them to the fields of the record. The words are then not free for other uses. A positive value for the lower edge (word 3) is the number of a line in the Amiga core, and in the template it means "down". Correct this in the page for the user and in the editor if you copy them.
- *The crop on HDMI:* `p_crop` replaces the automatic size detection of the scaler (its input `iauto` is `'0'`). It needs the four values at `digital_pipeline.vhd` and the measured size back from the scaler. The path is marked `M2M-UPSTREAM screen-center` in the files of the Amiga core. Take only its HDMI part: `p_crop`, the four values (`himin_off_i`, `himax_off_i`, `vimin_off_i`, `vimax_off_i`) and the measured size (`sig_ihdmax`, `sig_ivdmax`). The same mark is on the position and the edges for VGA, which the template has in a form of its own. If your core offers a raw HDMI mode, in which HDMI follows the frame rate of the machine, the logic that measures the picture for it has to see the cropped picture as well. This is the process `p_video_from_core` in the same file, see [Video](video.md#hdmi-follows-the-machine) and step 6 of the card [`feature-hdmi-genlock.md`](../upgrading/feature-hdmi-genlock.md).

**Traps**

- `Reload Screen Config` mounts the SD card again with `f32_mnt_sd` (through `CONFIG_DEVH`, the handle of the settings file), because the user may have changed the card. Do not copy this mount, and never call `f32_mnt_sd` for `CONFIG_DEVH`: it takes [the guard of the SD card](drives.md#when-the-sd-card-changes) out of this handle, and the next save of the settings can destroy a file on the new card. Use `HANDLE_DEV` for the reload, with [the steps for a file of the core](drives.md#a-file-that-your-core-opens-itself). The line of the menu calls `OSM_SEL_POST`, and there you may mount the card.
- `Reload Screen Config` is an action and not a setting. In your core give the line the flag `OPTM_G_ACTION`, see [Lines that start an action](menu.md#lines-that-start-an-action). The Amiga core does not have this flag and switches the line off again itself, with `M2M$FORCE_MENU`. Leave only this call out when you copy its code. The calls of `OPTM_SHOW` and `OPTM_SELECT` behind it stay, because they write the text of the line again, which the message `<Loading Screen Config>` has covered.
- The detection runs in the tightest loop of the firmware. The Amiga core runs it only in every 256th pass (`SCR_TICK_MASK`).
- A CRT follows a moved picture exactly. Some flat screens with an analog input center the picture themselves and undo it. Say so in the documentation of your core.
- On VGA the values have limits. To the side, the position stops before the sync pulse reaches the picture. A large value up or down cuts off lines of the picture. If the edges would hide more than half of the columns or of the lines, both edges of this direction stay where they are. Tell the user, so that he does not look for a defect.
- In the mode `Standard`, move `EDGE_LEFT` by whole pixels, otherwise the whole picture can move by one pixel. If the position is not zero, the picture also jumps for a fraction of a second whenever this edge gets a new value. [Video](video.md#the-position-of-the-picture) has the reasons, and a limit for this edge at 15 kHz.

## The audio filters of the machine

The template has a menu line `Audio improvements`. It switches on the filter that MiSTer puts behind every core: a low-pass filter at the upper end of the audible range, which has nothing to do with the machine. Some machines have filters of their own that a listener knows. An Amiga 500 sounds dull because of a fixed low-pass filter at 4.4 kHz, and its games switch a second filter with the power light. If the sound of your machine depends on such filters, they belong into the core, in front of the volume.

**Where** (Amiga core)

- [`AExp: CORE/vhdl/audio_filters.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/audio_filters.vhd), 234 lines: both filters and the stereo mix.
- [`AExp: CORE/vhdl/main.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/main.vhd), the instance `i_audio_filters`, between the sound chip and the volume.
- [`AExp: doc/developers/audio.md`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/developers/audio.md): which filter is what in MiSTer, the measured gain, and why `Audio improvements` is not in this core.
- [`AExp: CORE/sim/audio/`](https://github.com/sy2002/AExp/tree/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/sim/audio): two benches, a few seconds. `run.sh` needs Icarus Verilog and nvc.

**How it works.** MiSTer has one filter module for all cores, `iir_filter.v`, and the template has a copy of it in `M2M/vhdl/controllers/MiSTer/`. A filter is this module with a set of numbers, and the numbers are in the top level file of the MiSTer core. For the Amiga that is `Minimig.sv`. The core takes them over digit by digit:

```vhdl
constant C_LPF4400_CX  : std_logic_vector(39 downto 0) := x"01009694D8";  -- 40'd4304835800
constant C_LPF4400_CX0 : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(1, 8));
constant C_LPF4400_CY0 : std_logic_vector(23 downto 0) := std_logic_vector(to_signed(-2088941, 24));
```

Both filters run all the time, and a multiplexer behind each of them selects the filtered or the unfiltered sound. So a filter delivers the right value from the first moment when the user or a game switches it on.

**To copy it**

1. Search the top level file of your MiSTer core for `IIR_filter`. If there is none, MiSTer models no filter for this machine, and the general one of the template is enough.
2. Copy the component declaration, one instance per filter, and the multiplexers. Replace the numbers by those of your core. Inputs that MiSTer leaves open get zeros. Do not copy the stereo mix at the end of the file: the template has one, and it comes behind your filters (`i_audio_volume` in `mega65.vhd`, see [Audio](audio.md#stereo-mix-and-volume)).
3. Look at the clock enable `ce_i`. The numbers are right for one rate only. For the Amiga it is 14.19 MHz, and because the module works on left and right in turns, each channel runs at 7.09 MHz. Find the rate in the MiSTer core and make the same one from your core clock.
4. Add one menu line per filter (`A500 Filter` and `LED Filter` in the Amiga core), with the setting of the real machine as the default.
5. Decide about `Audio improvements`. The Amiga core has no such line and sets `qnice_audio_filter_o` to `'0'`, because a second filter over the first one changes little and confuses the user. The constants `audio_cx`, `audio_cx0` and so on in `globals.vhd` belong to this general filter and are not the filters of the machine.

**Trap.** Filters of this kind can make the sound a little louder. The two of the Amiga have a gain of 0.5 dB and 1.1 dB at low frequencies, and a very loud sound is cut at the limit of 16 bits inside the filter. MiSTer does the same.

## The real floppy drive of the MEGA65

The MEGA65 has a 3.5 inch drive for double density disks. The template takes its pins to the core and does nothing with them. The C64 core uses the drive as a Commodore 1581, the Amiga core as an Amiga drive. Both read and write real disks. This is the biggest job of this chapter: the drive delivers nothing but short pulses, and a controller has to turn them into bits, sectors and checksums.

**Two ways to connect a real drive to a machine**

| | C64 core | Amiga core |
| --- | --- | --- |
| The machine sees | sectors that were read completely and checked | the bits as they come from the disk |
| Why | the drive computer of the 1581 is in the core, and the model of its controller chip (WD1772) takes bytes | the Amiga has no sectors in hardware; its software decodes the bits |
| Take it for | a machine with a controller chip that works with sectors: WD177x, uPD765 | a machine whose software reads raw tracks |
| Size | 15 files, about 5,600 lines | 9 files, about 3,500 lines |

**Where**

- C64 core: the folder [`C64MEGA65: CORE/vhdl/physical_1581/`](https://github.com/MJoergen/C64MEGA65/tree/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/physical_1581), with `physical_1581_controller.vhd` on top, and the book about it, [`C64MEGA65: doc/developers/the-1581-book.md`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/doc/developers/the-1581-book.md) (2,100 lines). Its first part explains how a floppy disk stores data, for a reader who has never thought about it. Read this part for either way.
- Amiga core: the folder [`AExp: CORE/vhdl/physical_fdd/`](https://github.com/sy2002/AExp/tree/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/physical_fdd), with `physical_fdd_top.vhd` on top, and [`AExp: doc/developers/hardware-floppy.md`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/developers/hardware-floppy.md).
- The pins in your core: 13 ports of `CORE/vhdl/mega65.vhd` whose names begin with `f_`, for example `f_rdata_i` (the read pulses) and `f_wgate_o` (the write gate: while it is `'0'`, the drive writes).

**How it works.** All reading begins with one measurement: the time between two pulses. On a double density disk it is 4, 6 or 8 microseconds, more or less, because old disks and other drives shift the pulses. The rest is a chain of small entities, nearly the same in both cores:

```
 f_rdata_i --> gaps --> short, medium or long? --> bits --> bytes, sync marks --> sector + checksum
               time     a decoder that follows
                        the speed of the disk
```

A sync mark is a pattern that cannot occur in normal data. It shows where a sector begins. Both controllers run on the 50 MHz clock of QNICE and not on the clock of the core. It is exact, it is the same in PAL and NTSC, and the smallest unit of time on the disk, 2 microseconds, is 100 clock cycles.

**To copy it**

1. Read a disk before you think of writing. Leave `f_wgate_o` and `f_wdata_o` at `'1'` in this time.
2. Take the front end as it is: from the C64 core `physical_1581_pkg` with the constants, `physical_1581_inputs`, `_mfm_gaps`, `_mfm_quantise`, `_mfm_gaps_to_bits`, `_mfm_bits_to_bytes`, `_crc` and `_mfm_decoder`. They decode the IBM format with 512 bytes per sector, which a PC with 720 kB disks and the Atari ST use as well. Only disks of the 1581 and of the MEGA65 itself were tested. Five of these files are adapted from the MEGA65 project, and their headers name its license, the LGPL v3 (`_mfm_gaps`, `_mfm_quantise`, `_mfm_gaps_to_bits`, `_mfm_bits_to_bytes`, `_crc`). Keep these headers.
3. Write the connection to the controller chip of your machine. In the C64 core this is the largest part of the work, and it is in [`C64_MiSTerMEGA65: rtl/iec_drive/fdc1772.v`](https://github.com/MJoergen/C64_MiSTerMEGA65/blob/9026e14683df93c98c90a20b2a9eddcb84db2ea0/rtl/iec_drive/fdc1772.v) (everything behind `phys_mode`): the commands become requests to the controller, and the errors of the disk become status bits of the chip.
4. Take the writer at the end, together with all its guards: `physical_1581_mfm_encoder` and `physical_1581_writer`.
5. Take the benches too. The one of the decoder, [`C64MEGA65: CORE/vhdl/test/tb_physical_1581_codec/`](https://github.com/MJoergen/C64MEGA65/tree/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/test/tb_physical_1581_codec), runs in under a minute. The complete set of the C64 core needs hours.

**Traps**

- **All signals are low active, and an output without a driver can become `'0'`.** Then the drive is selected, the motor runs, and the write gate is open: it erases the disk in the drive. So the eight lines in `mega65.vhd` that set the outputs to `'1'` leave your core only in the same step in which a controller drives all eight, during a reset as well.
- **The write gate is a register, and it is the result of many conditions.** Both cores open it only while the drive is selected, the motor runs, no error happened, and the write protect line has said "writable" for 10 ms in total. A glitch of 20 ns on this wire writes on the disk.
- **The five inputs are asynchronous.** Take each through two flip-flops. The index pulse needs a filter on top: both cores accept it only when it has been low for 200 microseconds.
- **The head needs time.** After a step it swings for some milliseconds. The C64 core waits 18 ms after the last step before it reads. It also makes the steps not faster than the machine asks for, because the stepper motor of some drives loses its place at full speed.
- **Disk change.** The drive reports a removed disk until the head makes a step with a new disk in the drive. A machine that waits for the end of this signal and never steps waits forever.
- **One drive, double density only.** `f_density_o` stays `'1'`; neither core reads high density disks. The user has to choose in the menu which drive of the machine the real drive is, and your core has to decide what happens to a disk image in this place.

## The real-time clock

The MEGA65 has a clock with a battery. The template reads it over the I2C bus of the board and gives the result to each core as `main_rtc_i`, a vector of 65 bits in the format of MiSTer. So a MiSTer core with an input called `RTC` or `rtc` can take it as it is.

From bit 0 upwards the vector has one byte each for seconds, minutes, hours (0 to 23), day, month, year (00 to 99) and day of the week (0 to 6). Each byte holds two decimal digits, four bits for each digit. Bits 63 to 56 are always `0x40`. Bit 64 changes its level when a new time was read from the clock chip.

**Where**

- Amiga core: [`AExp: CORE/vhdl/main.vhd`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/main.vhd) connects `rtc_i` to the port `rtc` of `minimig_m65`, which shows it to the Amiga as the clock chip at `$DC0000`. `RTC_STEP` in [`AExp: CORE/m2m-rom/m2m-rom.asm`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/m2m-rom/m2m-rom.asm) refreshes the time once per minute.
- C64 core: [`C64MEGA65: CORE/vhdl/main.vhd`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/main.vhd), the instance `rtcf83_inst` at the end of the file. It simulates the clock chip PCF8583 at the cassette port, from which GEOS reads the date. The menu line is `GEOS Real-Time-Clock`, off by default.
- [`C64_MiSTerMEGA65: rtl/rtcF83.sv`](https://github.com/MJoergen/C64_MiSTerMEGA65/blob/9026e14683df93c98c90a20b2a9eddcb84db2ea0/rtl/rtcF83.sv), MiSTer's model of that chip.
- In your core: `M2M/vhdl/i2c/rtc_controller.vhd`, the source of the vector.

**How it works.** The template reads the clock chip once, at the start. After that a counter in the FPGA goes on. It knows the length of each month and the leap years from 2000 to 2099, so the lower 56 bits always show the current date and time. But **bit 64 changes only when the chip was read**, and not every second. Most MiSTer cores take the time over when bit 64 changes, and never look at the vector again. From then on they count by themselves. This is where the two cores differ:

- The model of the PCF8583 is a complete clock. It takes the time over once and then runs by itself. It needs nothing more.
- The clock in the Amiga core counts only the seconds. On a MiSTer most cores get the time once, when they start, but the Linux side sends it to the Amiga core again each minute. Here nobody does that, so the time would stand still after the first minute. The firmware of the core does the job: when the minute in the RTC device of the template changes, `RTC_STEP` writes a stop and then `RTC_CMD_RESYNC` into the command register. The template reads the chip again, bit 64 changes, and the Amiga takes the new time.

**To copy it**

1. Connect `main_rtc_i` to the core.
2. Look into the MiSTer core for the place where it uses bit 64. If its clock counts minutes and hours by itself, you are done.
3. If it does not, copy `RTC_INIT`, `RTC_STEP`, the constants `RTC_...` and the variable `RTC_LAST_MIN` from the Amiga core. In `RTC_STEP`, write `M2M$RTC` in the place of `AEXP_DEV_RTC`: this is the name of the clock chip, the device `0x0006`, in the template. Call `RTC_INIT` from `START_FIRMWARE` and `RTC_STEP` from `HANDLE_CORE_IO`. `RTC_STEP` selects the RTC device and does not go back, so code behind it has to select its own device again.

**Traps**

- **The day of the week.** MiSTer sends 0 for Sunday. `rtc_controller.vhd` says that 0 is Monday. Nobody has checked which of the two a machine really gets. If your machine shows the day, compare it with a calendar.
- **The century is not there.** Software from before 2000 may show the year 26 as 1926 or refuse it. The Workbench 1.3 of the Amiga then falls back to 1978. That is the software and not the core.
- **A clock can look like another device.** The C64 finds the PCF8583 on the lines of the datasette, so programs believe that a tape is attached, and some games and demos stop. Make such a clock a menu line and leave it off by default.
- **The dates of files on the SD card stay as they are.** The FAT32 code of QNICE does not write a date when it changes a file.

## A build with logic analyzers

When a core fails on the hardware and every simulation passes, you want to see signals inside the FPGA. Vivado can build a logic analyzer into the bitstream, the ILA ("integrated logic analyzer"): it stores the values of chosen signals in block RAM, and the Hardware Manager of Vivado shows them as waveforms over the JTAG cable. Doing this by hand in the Vivado window takes many clicks after each synthesis. The C64 core does it with one word on the command line, `DEBUG=1 ./build_all.sh R6` in the folder `CORE`.

**Where** (C64 core)

- [`C64MEGA65: CORE/debug.tcl`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/debug.tcl), 233 lines: finds the marked signals and builds one analyzer per clock.
- [`C64MEGA65: CORE/build_bitstream.tcl`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/build_bitstream.tcl), the block that begins with "Debug build", and the variable `dbg` in [`C64MEGA65: CORE/build_all.sh`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/build_all.sh).

**How it works.** `debug.tcl` runs after the synthesis and before `opt_design`, because later the marked signals may be gone. It finds all signals with the attribute `MARK_DEBUG`, joins the bits of a vector to one probe, and finds the clock of each signal through the flip-flop that drives it. Then it makes one analyzer per clock (`create_debug_core`), connects the clock and the probes, calls `implement_debug_core`, and writes the list of the probes with `write_debug_probes` into an `.ltx` file, which the Hardware Manager needs next to the bitstream.

**How to use it.** Mark a signal in the VHDL source and build:

```vhdl
attribute mark_debug : string;
attribute mark_debug of sdram_a : signal is "true";
```

**To copy it.** You need `debug.tcl`, a script by J. McCluskey from the forum of Xilinx, from `build_bitstream.tcl` the variable `debug` and the block that calls the script, and from `build_all.sh` the variable `dbg` and the result `OK-DEBUG`. The block opens the result of the synthesis, runs the script, and then implements the design step by step in the same session, because the marked signals exist only there. So a debug build does not use the strategy of the Vivado project, it is not re-rolled when it misses timing, and the sign-off gates are only printed (see [Timing closure](timing-closure.md)). It is not a bitstream for a release.

**Traps**

- An analyzer needs block RAM: 100 signals with 1024 samples are three blocks of 36 kbit. A core that has used up its block RAM has no room for it.
- The analyzer changes the timing of the design. A fault that comes from bad timing can disappear in a debug build.
- Mark flip-flops, not the results of logic. Vivado changes the logic, and the signal that you marked is then not there or means something else.
- Remove the marks afterwards. A marked signal limits the optimization in a normal build as well.

## A website from the documentation

The Amiga core and the Game Boy core have a website that a script makes from `README.md` and the files in `doc/`, and GitHub publishes it after each push that changes them. A second script puts the same pages into the release archive and repairs their links. Both are useful for a core that is finished and has users. During a port they are only work.

**Where**

- [`gbc4mega65: doc/make_doc.py`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/doc/make_doc.py) and [`AExp: doc/make_doc.py`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/make_doc.py): the same program with other lists. [`AExp: doc/make_doc.md`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/make_doc.md) explains it. With it go [`gbc4mega65: doc/requirements-doc.txt`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/doc/requirements-doc.txt), the folder [`gbc4mega65: doc/theme/`](https://github.com/sy2002/gbc4mega65/tree/5fc0ad7b8f612b8ea37895581464f642f8638d6d/doc/theme) with the colors and the logo, and [`gbc4mega65: .github/workflows/pages.yml`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/.github/workflows/pages.yml), with which GitHub builds the site.
- [`gbc4mega65: CORE/release_hooks.py`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/CORE/release_hooks.py) and [`AExp: CORE/release_hooks.py`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/release_hooks.py): documentation in the release. `make_release.py` of the template loads this file if it exists.

**How it works.** `make_doc.py` begins with `README.md` and follows each link to a file of the repository. Linked Markdown files become pages, and a broken link stops the build. It uses MkDocs, a program for such sites, which it installs in a folder of its own (`doc/.venv`). `python3 doc/make_doc.py check` finds broken links, `build` makes the site. The function `after_package` in `release_hooks.py` copies the files that are listed in `RELEASE_DOCUMENTS` and `RELEASE_ASSETS`. A link to a file that is not in the archive becomes a link to GitHub.

**To copy it.** Start with the Game Boy core, because the version of the Amiga core has more in it that belongs to that core. In `make_doc.py` change the list `PREFERRED_NAVIGATION` and every place with the name of the core (`site_name`, `site_url`, `repo_url`, `/gbc4mega65/`), in `release_hooks.py` the two lists and `GITHUB_DEVELOP_BLOB`. Replace the theme. Add `doc/.venv` and `site/` to `.gitignore`. The user then switches the site on in the settings of the repository on GitHub ("Pages", source "GitHub Actions"), because this publishes something.

**Traps**

- The site shows the branch of the last push: `develop` or `master` with the workflow of the Game Boy core, only `develop` with the one of the Amiga core. So with the first push to `develop` after a release, it describes a version that the users do not have. The file `doc/DOC_FROZEN` stops the publishing while it exists; the links are still checked.
- A page that is not linked from another page is not on the site, and a new page that is missing in the lists of `release_hooks.py` is not in the archive. Nothing warns about either.

## A menu with free colors

No core has this. The following paragraph says where it would go; it was not built or tried.

The menu stores two bytes for each character on the screen: the character, and an attribute byte with its colors. In the attribute, three bits are the color of the letter and three bits the color of the background, one bit each for red, green and blue. One bit makes both dark, and one bit exchanges them. That gives eight colors in two brightness levels, and a core that wants another look can choose among these with the constants that begin with `M2M$SA_COL_` in `M2M/rom/sysdef.asm`, without any VHDL.

For colors outside of these eight, the attribute has to become a number in a table of colors, a palette. The place is `M2M/vhdl/av_pipeline/vga_osm.vhd`: its last stage turns the attribute into red, green and blue, in the function `attr2rgb`. Two things make it more than a table. When the menu is smaller than 100 percent, the edges of the letters are smooth, a mixture of the two colors. The code takes this mixture from a small table, which works because each color channel is either on or off. Free colors need a multiplication per channel there, at the 74.25 MHz of the HDMI clock. And the menu is drawn twice, once for VGA and once for HDMI, each with a clock of its own, so both need the table. If QNICE is supposed to fill the table, it also needs a device ID in `M2M/vhdl/qnice_wrapper.vhd`.

## Where to read next

- [Architecture](architecture.md): how the core and the rest of the template are connected, before you add a port.
- [Drives and loading](drives.md): the virtual drives and the loading of files, the normal way from the SD card into a core.
- [Inputs](inputs.md), [Video](video.md) and [Audio](audio.md): the parts of the template that these recipes change.
- [The on-screen menu](menu.md) and [The firmware](firmware.md): menu groups, callbacks and the budget of the firmware ROM. Each recipe with assembler code needs a part of it.
- [Building](building.md): the build with one command, and releases.
- The guides of the cores: [`C64MEGA65: AGENTS.md`](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/AGENTS.md), [`AExp: AGENTS.md`](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/AGENTS.md) and [`gbc4mega65: AGENTS.md`](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/AGENTS.md). They list the rules that each core learned.
