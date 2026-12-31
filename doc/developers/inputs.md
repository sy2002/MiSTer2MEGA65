# Inputs: keyboard, joysticks, paddles, mice, the floppy drive

Read this chapter when you connect the keyboard, the joystick ports or the internal floppy drive of the MEGA65 to your machine, or when an input does something that you do not expect. It shows what arrives at the core, in which form and on which clock, and what the core has to make of it: for a home computer with a key matrix, for a computer that receives key codes, and for a console with a joypad.

## Words used in this chapter

| Word | Meaning |
| --- | --- |
| core side, `M2M/` | Your machine lives in `CORE/`. The code around it, which knows the board, lives in `M2M/`. The two meet in the entity `MEGA65_Core` in `CORE/vhdl/mega65.vhd`, and every signal that travels between the two is in its port list |
| board top | the outermost file of the FPGA, `M2M/vhdl/top_mega65-r3.vhd` to `top_mega65-r6.vhd`. There is one for each board revision of the MEGA65 (R3A uses the one of R3), and it connects the pins with `M2M/` and with your core |
| QNICE, Shell | QNICE is a small 16-bit processor in the FPGA, next to your machine. Its program, the Shell, draws the on-screen menu and loads files |
| clock domain | all registers that run on the same clock. A signal that goes from one domain to another needs a special circuit in between, see [Clocks and resets](clocks-and-resets.md). This chapter has two: the clock of the core (`main_clk`, 54 MHz in the demo core) and the clock of QNICE (`qnice_clk`, 50 MHz). Signals of `MEGA65_Core` that belong to them begin with `main_` or `qnice_`. The three `osm_*` outputs are the exception, they belong to the clock of the core |
| low active | `'0'` means pressed and `'1'` means released. Such signals have `_n` in their name. Keys and joystick lines are low active, because a switch connects a line to ground, and a resistor pulls it up while the switch is open. The pins of the floppy drive have no `_n`, although `'0'` is the active level there too |
| socket | one of the two DB9 connectors of the MEGA65 |
| port | one of the two joystick ports of your machine. Socket 1 is port 1 as long as "Flip joystick ports" is off, see below |

Sockets and ports have similar names in the files, and it is easy to mix them up:

| File | `fa_*`, `fb_*` | `joy_1_*`, `joy_2_*` | `main_joy1_*`, `main_joy2_*` | `main_joy_1_*`, `main_joy_2_*` |
| --- | --- | --- | --- | --- |
| board top | sockets 1 and 2 | | ports 1 and 2 | |
| `M2M/vhdl/framework.vhd` | | sockets 1 and 2 | ports 1 and 2 | |
| `CORE/vhdl/mega65.vhd` | | | | ports 1 and 2 |
| `CORE/vhdl/main.vhd` | | ports 1 and 2 | | |

## The way from the connectors to the core

```
 the MEGA65                  M2M/vhdl/                                           MEGA65_Core
                             framework.vhd                                       mega65.vhd

+-----------------+         +-----------------+                                 +----------------+
| keyboard with   |         | m2m_keyb.vhd    |--- key number, pressed -------->| keyboard.vhd   |
| its own         |<------->|                 |--- state of Caps Lock --------->|                |
| controller      |         |                 |<-- which key opens the menu ----|                |
+-----------------+         +-----------------+                                 |                |
                                     | keys of the menu                         |                |
                                     v                                          |                |
                              Shell on QNICE                                    |                |
                                                                                |                |
+-----------------+         +-----------------+                                 |                |
| sockets 1 and 2:|-------->| debouncer.vhd   |--- 5 lines per port ----------->| main.vhd       |
| 5 lines each    |<--------| flip, on/off,   |<-- lines to pull low -----------|                |
|                 |         | filter, mice    |--- 2 paddle values per port --->|                |
|                 |         +-----------------+                                 |                |
|                 |                  ^                                          |                |
|                 |                  | cdc_stable                               |                |
|                 |         +-----------------+                                 |                |
| 2 paddle pins   |-------->| mouse_input.vhdl|                                 |                |
| each            |         | (QNICE clock)   |                                 |                |
+-----------------+         +-----------------+                                 |                |
                                                                                |                |
+-----------------+                                                             |                |
| internal floppy |<-- the 13 pins, not touched on the way -------------------->|                |
| drive           |                                                             |                |
+-----------------+                                                             +----------------+
```

The files between the connectors and the core:

- `M2M/vhdl/m2m_keyb.vhd` talks to the keyboard and hands the keys to the core and to the Shell.
- `M2M/vhdl/debouncer.vhd` handles both joystick sockets in both directions. The bouncing of switches is only one of its subjects.
- `M2M/vhdl/controllers/M65/mouse_input.vhdl` measures the paddles. It runs on the clock of QNICE inside of `M2M/vhdl/qnice_wrapper.vhd`, and `cdc_stable`, a circuit for values that must not be torn apart, brings the values to the clock of the core.
- The pins of the floppy drive go from the board top straight to the core.

These are the signals of `MEGA65_Core`. "In" and "out" are seen from the core.

| Signals | Direction | Clock | What they carry |
| --- | --- | --- | --- |
| `main_kb_key_num_i`, `main_kb_key_pressed_n_i` | in | core | the keyboard, one key after the other |
| `main_kb_capslock_n_i` | in | core | state of Caps Lock, valid also while the menu is open |
| `osm_key_a_o`, `osm_key_b_o`, `osm_combo_o` | out | core | which key opens the menu |
| `main_joy_1_up_n_i`, `_down_`, `_left_`, `_right_`, `_fire_`, the same for port 2 | in | core | the ten joystick lines |
| `main_joy_1_up_n_o` and so on | out | core | the lines that the core pulls low |
| `main_pot1_x_i`, `main_pot1_y_i`, `main_pot2_x_i`, `main_pot2_y_i` | in | core | paddles and mice, 8 bits each |
| `main_mouse_amiga_o`, `main_mouse_rclick_o` | out | core | settings for an Amiga mouse, one bit per socket |
| `qnice_paddle_atari_o` | out | QNICE | setting for Atari paddles, one bit per socket |
| `qnice_flip_joyports_o` | out | QNICE | exchange the two sockets |
| `f_*_i` (five) | in | none | the internal floppy drive, straight from the pins |
| `f_*_o` (eight) | out | any | the internal floppy drive, straight to the pins |

The column "Clock" tells you which half of the menu state you decode a setting from. The bits of the menu arrive twice: `main_osm_control_i` belongs to the clock of the core, `qnice_osm_control_i` to that of QNICE. So a menu line that switches Atari paddles is read from `qnice_osm_control_i`, and one that switches an Amiga mouse from `main_osm_control_i`. [The on-screen menu](menu.md) explains these bits.

## The keyboard arrives as a walk over 80 keys

The keyboard of the MEGA65 has a controller of its own. It sends the state of all keys to the FPGA over a serial line, one complete picture about every 0.45 ms, called a frame. On the way back the FPGA sends it the colors of the power LED and the drive LED.

`m2m_keyb.vhd` does not give your core 80 wires. It walks over the keys: it puts the number of a key on `main_kb_key_num_i` and the state of this key on `main_kb_key_pressed_n_i`, holds both for a moment, and goes on to the next number. After key 79 it starts again with key 0. In this picture the user holds the key A, which has the number 10:

```
main_kb_key_num_i        <    8     ><    9     ><    10    ><    11    ><    12    >
main_kb_key_pressed_n_i  ------------------------____________------------------------
                           one step               A is held
```

One step lasts 751 cycles of the clock of the demo core, which is 13.9 microseconds. A round over all 80 keys takes 1.1 ms, so the core sees every key about 900 times per second. `M2M/vhdl/controllers/M65/matrix_to_keynum.vhdl` computes the length of a step from `CORE_CLK_SPEED` in `CORE/vhdl/globals.vhd`:

```vhdl
keyscan_delay      <= clock_frequency / (72 * scan_frequency);
```

That is why the times are the same in every core, and why `CORE_CLK_SPEED` has to be the real frequency of your clock. In a core that switches between two clocks to follow HDMI, as the demo core does, it is the original one. The other clock is a fraction of a percent away, and this does no harm to any time in this chapter. (`SCAN_FREQUENCY` in `m2m_keyb.vhd` is 1000, and its comment speaks of 1 kHz. The formula divides by 72 keys and the walk visits 80, which gives the 900.)

The state on `main_kb_key_pressed_n_i` belongs to the number next to it and to no other key. So the first thing that a core does is to give each key a register, and to store the state whenever the walk comes by. This is the whole logic of the demo core's `CORE/vhdl/keyboard.vhd`:

```vhdl
signal key_pressed_n : std_logic_vector(79 downto 0);

example_n_o <= key_pressed_n;

keyboard_state : process(clk_main_i)
begin
   if rising_edge(clk_main_i) then
      key_pressed_n(key_num_i) <= key_pressed_n_i;
   end if;
end process;
```

`example_n_o` is the output to the demo core, which reads the 80 bits as they are. From here on `key_pressed_n(m65_space)` is `'0'` for as long as the user holds the space bar. The C64 core and the Game Boy core begin with the same line. Without the register you get no level but a pulse: the condition "the number is that of the space bar and the state is `'0'`" is true for 14 microseconds in every millisecond, and a machine that looks at another moment sees nothing.

**Bouncing.** A switch opens and closes a few times before it rests. You do not need a filter for that. `matrix_to_keynum.vhdl` remembers for each key whether it was down at any moment since the last visit of the walk, and reports it as pressed if it was. So the short gaps of a bouncing contact disappear. A press reaches your register within about 1.6 ms (a frame and a round), a release within about 2.7 ms (one round more). A machine that reads its keyboard once per picture, every 20 ms, cannot notice either.

### The numbers of the keys

`CORE/vhdl/keyboard.vhd` has a constant for each key from 0 to 75, for example `m65_a` (10), `m65_space` (60) and `m65_help` (67). Use the names. A few of them need an explanation:

| Number | Constant | What it is |
| --- | --- | --- |
| 2, 7 | `m65_horz_crsr`, `m65_vert_crsr` | cursor right and cursor down. The names come from the C64, which has only these two cursor keys |
| 73, 74 | `m65_up_crsr`, `m65_left_crsr` | cursor up and cursor left, keys of their own on the MEGA65 |
| 54, 57 | `m65_arrow_up`, `m65_arrow_left` | the keys with the printed symbols of an arrow, not the cursor keys |
| 4, 5, 6, 3, 68, 69, 70 | `m65_f1`, `m65_f3` and so on up to `m65_f13` | the seven function keys. F2, F4 and so on up to F14 are the same keys together with Shift |
| 15 | `m65_left_shift` | left Shift and also Shift Lock: the keyboard reports both as the same key |
| 72 | `m65_capslock` | the state of Caps Lock: "pressed" for as long as its LED is on |
| 75 | `m65_restore` | Restore. In the C64 it is not part of the key matrix, it triggers an interrupt of the processor (NMI) |
| 76, 77 | none | Ins/Del and Return a second time |
| 78 | none | the Caps Lock key itself: "pressed" only while a finger is on it |

## From the walk to the keyboard of your machine

`keyboard.vhd` is a file that you rewrite. Its input is the same in every core, its output is whatever your machine reads. A MiSTer core usually expects a PS/2 keyboard, because this is what MiSTer delivers, and translates it into the form of the original machine. Do not build a PS/2 keyboard for it. Look for the place behind that translation, where the core has the form of the original machine, and connect `keyboard.vhd` there. This leaves out one translation with all its gaps, and the original keyboard is often closer to the one of the MEGA65 than a PC keyboard is.

The three cores show the three forms that occur.

### A key matrix: the C64

Most home computers have no keyboard controller. The keys sit on the crossings of a grid of wires, in the C64 eight columns and eight rows, and a pressed key connects its column with its row. The machine pulls one column low, reads the rows, and knows from the row that is low which key is held. Then it takes the next column. In the C64 a chip called CIA 1 has the columns on its port A and the rows on its port B.

[`CORE/vhdl/keyboard.vhd` of the C64 core](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/keyboard.vhd) rebuilds the grid as logic, one expression per line. This is row 2, the row with the key A. `cia1_pbo_i` and `cia1_pao_i` are what the CIA puts out on both ports, `cia1_pbi_o` is what it reads:

```vhdl
cia1_pbi_o(2) <=  cia1_pbo_i(2)                                      and
                  (cia1_pao_i(0) or (key_pressed_n(m65_horz_crsr)
                                 and key_pressed_n(m65_left_crsr)))  and

                  (cia1_pao_i(1) or key_pressed_n(m65_a))            and
                  (cia1_pao_i(2) or key_pressed_n(m65_d))            and
                  (cia1_pao_i(3) or key_pressed_n(m65_g))            and
                  (cia1_pao_i(4) or key_pressed_n(m65_j))            and
                  (cia1_pao_i(5) or key_pressed_n(m65_l))            and
                  (cia1_pao_i(6) or key_pressed_n(m65_semicolon))    and
                  (cia1_pao_i(7) or key_pressed_n(m65_ctrl))         and
                  joy_1_left_n_i;
```

Read it like this: the row is low if the CIA pulls it low itself, or if a column is low whose key on this row is held, or if the joystick pulls this line low. The brackets with `or` are the crossings: a crossing pulls the row low only if the column is `'0'` and the key is `'0'`. The last line is there because a joystick of a C64 hangs on the same wires as the keyboard.

The second line shows how to treat a key that the original does not have. The C64 has no key for cursor left, its users type Shift and cursor right. So the key of the MEGA65 presses cursor right here, and another expression presses Shift.

### Key codes: the Amiga

The Amiga has a keyboard with a processor of its own. It sends a number when a key goes down and the same number with bit 7 set when the key goes up. The machine wants to hear about changes, not about states.

[`CORE/vhdl/keyboard.vhd` of the Amiga core](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/keyboard.vhd) keeps the same register with 80 bits, and compares it with the walk before it stores the new state:

```vhdl
elsif kb_key_pressed_n_i /= key_pressed_n(kb_key_num_i) then
```

Every difference is one change of one key. A table with one entry per key number translates it into the code of the Amiga, and the code goes into a small queue. From there it is sent when the Amiga has read the code before it, as the original keyboard does it. The register takes over the new state only when the code is in the queue. If the queue is full, the difference is still there in the next round, so no key gets lost and none stays pressed.

The core has two such tables, and its menu has two lines under the headline "Keyboard" to choose from:

- "MEGA65": the user gets the character that is printed on the key.
- "Amiga": each key acts as the key at the same place of an Amiga keyboard, whatever is printed on it. Run/Stop is Esc and Esc is F1, for example.

The bit of the menu line "Amiga" goes from `main_osm_control_i` to the input `keyboard_mode_i` of `keyboard.vhd` and selects the table. The Shell saves it with the other settings.

### A joypad on keys: the Game Boy

A Game Boy has eight buttons, and it reads them as two rows of four: with two select lines (`joy_p54_i`) it asks for the row of the direction pad or for the row of the buttons. [`CORE/vhdl/keyboard.vhd` of the Game Boy core](https://github.com/sy2002/gbc4mega65/blob/5fc0ad7b8f612b8ea37895581464f642f8638d6d/CORE/vhdl/keyboard.vhd) gives each button a key and merges it with the joystick:

```vhdl
matrix_btn_n(0) <= key_a_n      and joy_a_n;
matrix_btn_n(1) <= key_b_n      and joy_b_n;
matrix_btn_n(2) <= key_select_n;
matrix_btn_n(3) <= key_start_n;
```

The `and` of two low active signals is `'0'` as soon as one of them is `'0'`: the button is pressed if the key or the joystick presses it. The demo core merges its keys with the joystick in port 1 in the same way, in `M2M/vhdl/democore/democore.vhd`. The Game Boy core also merges both ports with each other, so a joystick works in either socket.

The keys are the cursor keys for the direction pad, left Shift for A, the MEGA key for B, Return for Select and Space for Start.

## The keys that the Shell uses

The Shell must work in every core, also in one whose `keyboard.vhd` is still empty. So `m2m_keyb.vhd` watches the same walk and keeps a few keys in a register for QNICE. The firmware reads it at the address `M2M$KEYBOARD` (`0xFFE8`), one bit per key, `'0'` while the key is held. `M2M/rom/sysdef.asm` has the names of the bits:

| Bit | Name | Key | What the Shell does with it |
| --- | --- | --- | --- |
| 0 to 3 | `M2M$KEY_UP`, `_DOWN`, `_LEFT`, `_RIGHT` | cursor keys | move in the menu, in the file browser and in help pages |
| 4, 5 | `M2M$KEY_RETURN`, `M2M$KEY_SPACE` | Return, Space | select; on the line of a mounted drive Return replaces the disk and Space removes it, and a core can do the same with a loaded cartridge. Space also closes the welcome screen and the help pages |
| 6 | `M2M$KEY_RUNSTOP` | Run/Stop | one level back, close |
| 7 | `M2M$KEY_HELP` | the menu key, Help unless the core chooses another one | open and close the menu |
| 8, 9 | `M2M$KEY_F1`, `M2M$KEY_F3` | F1, F3 | in the file browser: take the SD card in the bottom tray (F1) or the one at the back (F3) |
| 10 to 12 | `M2M$KEY_F9`, `M2M$KEY_F11`, `M2M$KEY_F13` | F9, F11, F13 | keyboard shortcuts while the menu is closed |
| 13 | `M2M$KEY_SHIFT` | left or right Shift | turns F9, F11 and F13 into F10, F12 and F14 |

The keyboard shortcuts let the user reach a menu line without opening the menu. What each of the six keys does is the decision of your core. The Shell calls a routine for it that belongs to your core (a callback): `SC_KEY` in `CORE/m2m-rom/shortcut_keys.asm`, see [The on-screen menu](menu.md#keyboard-shortcuts). The example in this file gives five of them a function: F9 opens the file browser, F10 mounts the next disk image of the same folder, F11 switches the zoom of the HDMI picture, and F13 and F14 make the sound softer and louder. If your machine needs these keys itself, write `_SCK_NONE`, which does nothing, into all six rows of the table `SC_KEY_ACTIONS`. Do not delete a row: `SC_KEY` finds the action by counting the rows, so with a row less the keys behind it run the wrong code. Change the list `KEYS` in `M2M/rom/tests/shortcut_keys_test.py` in the same step. The suite `shortcut-actions` compares the keys with this list and fails otherwise. `demo-menu`, the walk through the menu of the demo core, presses the keys as well.

**Your core sees the same keys.** The register for the Shell is a copy. While the menu is closed, every key goes to both. For the cursor keys and Return this is what you want: they work in the machine while the menu is closed and in the menu while it is open. For the menu key and for the shortcut keys it is not. When the user presses Help, your core sees Help go down before the Shell has reacted. So leave these keys out of your mapping, as the C64 core does, or choose keys that do no harm.

With a shortcut key there is a second trap: F10 is Shift and F9, and Shift alone reaches your machine as well. The C64 core therefore releases both Shift keys for its matrix for as long as F9, F11 or F13 is held (`sc_held` in its `keyboard.vhd`):

```vhdl
left_shift_n  <= key_pressed_n(m65_left_shift)  or sc_held;
right_shift_n <= key_pressed_n(m65_right_shift) or sc_held;
```

## While the menu is open, and after the start

When the user moves through the menu with the cursor keys, the figure in the game should not walk around behind it. So the Shell cuts the connection between the inputs and the core while the menu is open. It does this with three bits of its control register `M2M$CSR`: `M2M$CSR_KBD` for the keyboard, `M2M$CSR_JOY1` and `M2M$CSR_JOY2` for the two ports of the core. A keyboard shortcut that uses the menu without showing it (the routines `SC$PRESS` and `SC$SESSION`) does the same for as long as it works, so a joystick direction that the user holds is released for this time.

What a cut connection means for the core:

- The walk over the keys goes on, but every key reads as released. A key that the user held when the menu opened is released within one round.
- All five lines of a joystick port read `'1'`, and the lines that the core pulls low are released.
- The state of Caps Lock in `main_kb_capslock_n_i` and the paddle values are not affected. A mouse that arrives on the paddle values keeps counting.

Three constants in `CORE/vhdl/config.vhd` keep a connection alive while the menu is open. (OSD, on-screen display, is another name for the menu.)

```vhdl
constant KEYBOARD_AT_OSD   : boolean := false;
constant JOY_1_AT_OSD      : boolean := false;
constant JOY_2_AT_OSD      : boolean := false;
```

`KEYBOARD_AT_OSD` stays `false` in all three cores, for the reason above. The menu does not use the joysticks, so a core may keep them: the Game Boy core sets both to `true`, and the Amiga core sets `JOY_1_AT_OSD` to `true` so that the mouse in port 1 still moves the pointer. The names mean the ports of your machine and not the sockets.

When the menu closes, the Shell waits a third of a second before it connects everything again. Otherwise the Return that closed the menu would also be typed into the machine. A key that is still held after that time arrives as a new key press.

Three more constants, `KEYBOARD_AT_RESET`, `JOY_1_AT_RESET` and `JOY_2_AT_RESET`, are about the time after the start. They matter only if `RESET_KEEP` in the same file is `false`. Then the machine already runs while the Shell shows the welcome screen, and a device whose constant is `false`, the default, reaches it only after the user has left this screen and the callback `PREP_START` has run, and never earlier than a third of a second after the start of the machine. With `true` the device is connected from the first moment, and the Space that closes the screen arrives in your machine, too. A machine that looks at its keyboard while it starts, for example for a key that selects how it starts, needs `true`.

With `RESET_KEEP` at `true`, the default, the three constants have no effect. The machine is in reset during all of this, and the keyboard and the joysticks stay connected to it. So a key or a button that the user holds is there when the machine starts. The Space that closed the welcome screen is not, because the Shell waits a third of a second before it ends the reset.

A reset of the core does not touch the walk over the keys. If your `keyboard.vhd` has a state of its own, for example a queue of key codes, clear it with the reset of your machine.

## The key that opens the menu

By default Help opens and closes the menu. Three outputs of `MEGA65_Core` choose the key, and the demo core drives them with constants:

```vhdl
-- The Help key opens and closes the menu
osm_key_a_o          <= 67;
osm_key_b_o          <= 67;
osm_combo_o          <= '0';
```

The numbers are those of the walk. With `osm_combo_o` at `'0'` the key A alone opens the menu. With `'1'` it takes both keys: the user holds key A and presses key B.

A core needs this when its machine has a Help key of its own, like the Amiga. The Amiga core lets the user choose. It has a submenu with the headline "Key to open the menu" and the lines "Help", "F11", "F13" and "MEGA + Run/Stop", and decodes them in its `mega65.vhd`:

```vhdl
osm_key_a_o <= 69 when main_osm_control_i(C_MENU_OSMKEY_F11)   = '1' else
               70 when main_osm_control_i(C_MENU_OSMKEY_F13)   = '1' else
               61 when main_osm_control_i(C_MENU_OSMKEY_COMBO) = '1' else
               67;                                    -- Help (default)
osm_key_b_o <= 63 when main_osm_control_i(C_MENU_OSMKEY_COMBO) = '1' else 67;
osm_combo_o <= main_osm_control_i(C_MENU_OSMKEY_COMBO);
```

The firmware does not know about any of this. Bit 7 of its key register means "the menu key", whatever key that is. For a pair of keys `m2m_keyb.vhd` does one thing more, because key B can have a meaning of its own. Run/Stop closes the menu. So with the menu open, one press of MEGA and Run/Stop would close it (Run/Stop) and open it again (the menu key). Therefore the bit of key B stays released from the moment at which key B goes down together with key A until the user lets go of it.

How to choose:

- Take a key that your machine can do without, because the machine sees it as well.
- Do not take the cursor keys, Return, Space, Run/Stop, F1 or F3 as key A. They have a meaning in the Shell already, and one press would count twice. As key B of a pair they are fine.
- If your core uses the keyboard shortcuts, do not offer F9, F11 or F13 as the menu key, or give the chosen key no action in `SC_KEY_ACTIONS`, neither in its own row nor in the row with Shift (F9 and F10, for example), because the menu key works with Shift as well. While the menu is closed this key opens the menu, so the user could never reach the action.

### The key combination for debugging

Hold Run/Stop and Cursor Up, then press the menu key: the Shell leaves its main loop and starts the Monitor of QNICE. If the welcome screen, the menu, a help page or the file browser is open, these keys close it first, so press them one after the other and then hold all three for about a second. The Monitor is a small command line on the serial port, with which you look into the memory of the firmware while it is stopped, see [The firmware](firmware.md). Your machine goes on running, but its virtual drives and its menu do not answer until you return from the Monitor. The combination cannot be reached while a pair with Run/Stop is the menu key, because the bit of Run/Stop is then hidden.

## Caps Lock for the core

Caps Lock is a switch and not a key: the keyboard itself toggles it, lights the LED and sends the state in every frame. That makes it a good place for a function that the user turns on and off without the menu, and sees at a glance.

`main_kb_capslock_n_i` is `'0'` while the LED is on. It differs from key 72 of the walk in two ways. It stays valid while the menu is open, when the walk reports every key as released. And it is filtered: a new state counts only after it was stable for 4 ms, so a single disturbed frame cannot flip it.

The C64 core uses it as its turbo key (`mega65.vhd` of that core): while the LED is on, the C64 runs in the turbo mode "Smart" at four times the speed, whatever the menu says. `c64_turbo_mode(1)` is the bit of "Smart":

```vhdl
c64_turbo_mode(1) <= main_osm_control_i(C_MENU_TURBO_SMART) or not main_kb_capslock_n_i;
```

With key 72 the C64 would fall back to normal speed each time the user opens the menu. Do not save this state with the settings. The keyboard keeps it, and the LED always tells the truth, also when it is already on at the start of the core.

If you want the key and not the switch, for example because your machine has a function key at this place, take key 78. The LED still toggles, no core can prevent this.

## Joystick lines

A joystick is five switches that connect a line to ground: up, down, left, right and fire. The board has a pull-up resistor on every line, so an open line reads `'1'`. These are the pins of a socket. The last two columns are the mouse of the C64 (the Commodore 1351) and the mouse of the Amiga, see [Mice](#mice):

| Pin | Joystick | Signal of the core | Paddles | Commodore 1351 | Amiga mouse |
| --- | --- | --- | --- | --- | --- |
| 1 | up | `main_joy_1_up_n_i` | | right button | vertical movement |
| 2 | down | `main_joy_1_down_n_i` | | | horizontal movement |
| 3 | left | `main_joy_1_left_n_i` | button of paddle X | | vertical movement |
| 4 | right | `main_joy_1_right_n_i` | button of paddle Y | | horizontal movement |
| 6 | fire | `main_joy_1_fire_n_i` | | left button | left button |
| 9 | | `main_pot1_x_i` | paddle X | position X | right button |
| 5 | | `main_pot1_y_i` | paddle Y | position Y | middle button |
| 7, 8 | +5 V, ground | | | | |

What the boards can do:

| | R3 and R3A | R4, R5, R6 |
| --- | --- | --- |
| read the five lines | yes | yes |
| pull a line low | no | yes |
| measure the two paddle pins | yes | yes |

Every line passes through `M2M/vhdl/debouncer.vhd` before it reaches your core:

```
 socket 1 --> synchronizer --> echo mask --> filter --+
 socket 2 --> synchronizer --> echo mask --> filter --+--> flip --> on/off --> port 1, port 2
```

The synchronizer is two flip-flops that bring the line to the clock of the core. The echo mask matters only for a core that pulls lines low, see [the next section](#lines-that-the-core-pulls-low). "Flip" exchanges the sockets, and "on/off" is the switch of the Shell for the open menu. That leaves the filter, and here you have to decide something.

### Filtered or raw

The constant `JOY_FILTER` in `CORE/vhdl/globals.vhd` selects what your core sees:

- `true` (the demo core): a line has to be stable for 1 ms before the core sees the change. This removes the bouncing of old switches and costs 1 ms of delay.
- `false`: the core sees every change after two clock cycles, as the original machine did.

| Your core | Value | Reason |
| --- | --- | --- |
| a machine that only reads joysticks, whether it is a console, an arcade machine or a home computer | `true` | nothing is faster than a hand, and a bouncing fire button could count twice |
| a machine whose mouse sits on the direction lines, such as the Amiga | `false` | a mouse with 200 counts per inch that moves at 1 m/s changes a line every 0.25 ms. The filter swallows all of these changes, and the pointer freezes and jumps |
| a machine that talks to a device in the port by pulling lines low | `false` | the answer of the device comes back within microseconds and would arrive 1 ms late |

The C64 core reads raw lines because it pulls lines low, and the Amiga core because of its mouse. The Game Boy core reads filtered lines.

### Flip joystick ports

Many old games expect the joystick in one particular port. So that the user need not change plugs, `qnice_flip_joyports_o` exchanges the two sockets when it is `'1'`. The demo core drives the constant `'0'`. The C64 core connects it to the bit of its menu line "Flip joystick ports" (`qnice_osm_control_i(C_MENU_FLIP_JOYS)`).

The flip exchanges everything that belongs to a port: the five lines that the core reads, the five lines that it pulls low, and the two paddle values. All three have to move together. A MultiJoy, for example, is an adapter for up to 16 joysticks that listens on one port and answers on the other. If only the inputs moved, the core would ask one socket and listen to the wrong one.

What does not move are the settings for the device in a socket, `main_mouse_amiga_o`, `main_mouse_rclick_o` and `qnice_paddle_atari_o`. Bit 0 is always socket 1 and bit 1 is always socket 2. They describe what is plugged in, and a flip does not change the plug.

A core that merges both ports, as the Game Boy core does, needs no flip.

## Lines that the core pulls low

On a C64 a joystick line is not only an input. A program can switch it to an output and pull it low, and some devices are built around this. The computer asks through one line and the device answers on another:

| Device | The computer drives | The device answers on |
| --- | --- | --- |
| a game pad of the Super Nintendo (SNES) on the adapter "Trap Them" | clock and latch (pins 4 and 6) | data (pin 3) |
| MultiJoy, an adapter for up to 16 joysticks | the number of a joystick on one port | the lines of the other port |
| Atari CX21, a keypad | a row of keys on pins 1 to 4 | pin 6 and both paddle pins |

A core does this with `main_joy_1_up_n_o` and its nine siblings: `'0'` pulls the line to ground, `'1'` lets go of it. There is no way to drive a line high, and no device needs it, because the resistor on the board does that. The core does not have to know anything about sockets, flip or menu: it says what its port does, and `debouncer.vhd` takes care of the rest.

On R4, R5 and R6 every line has a small driver chip that can only pull to ground, and its enable pin is an output of the FPGA (`fa_up_n_o` and so on in the board top). The board reads the line back through a buffer:

```
                        5 V
                         |
                     resistor
                         |
 pin of the socket ------+-----------> buffer ---> fa_up_n_i     the FPGA reads
                         |
                         +----< driver <---------- fa_up_n_o     '0' = pull to ground
```

R3 has no drivers. Its board top leaves the outputs of the core open, and the lines behave as if the core never pulled them. (The picture follows the schematic of R6. Those of R4 and R5 are not public, and their circuit is assumed to be the same.)

`debouncer.vhd` lets go of all five lines of a socket while the Shell has cut the connection to the port, while the socket is set to an Amiga mouse, and while the clock of the core is not stable (`main_rst_o` of `CORE/vhdl/clk.vhd`).

### Three rules for a core that uses the outputs

**Drive all ten outputs, always.** An output without a driver can become `'0'` in synthesis, and then the board holds that line to ground for as long as the core runs. The demo core sets all ten to `'1'`. Keep this block until your machine drives them. Never connect the inputs to the outputs to say that they are not used. The board would then pull a line as soon as the user presses it, and while the board pulls, the core sees the value from before the pull (see [the next section](#the-echo-and-the-guard-time)). That value is "pressed", so the core holds the line until the Shell cuts the connection to the port, which happens when the user opens the menu.

**Do not pull while the machine wakes up.** The registers of your machine may be 0 for a moment after the FPGA is configured, and a device that drives its line high works against the driver in this moment. The C64 core waits until its CIA has shown all ten bits at `'1'` once (`joy_out_guard_proc` in its `keyboard.vhd`), and only then lets the bits through:

```vhdl
joy_1_up_n_o    <= cia1_pbo_i(0) when joy_out_seen = '1' else '1';
```

**Merge your own output into your own input, if the original did.** On the original machine a program that pulls a line low also reads it low. The template takes this echo away, for the reason in the next section, so the core has to put it back. In the C64 core it is the first term of each line, `cia1_pbo_i(2) and ...` in the example of the key matrix.

### The echo and the guard time

The board reads its pins back, and it also reads back what it pulls down itself. After the core lets go of a line, the resistor needs time to pull it up again: with a cable of 1.5 m about 1 microsecond on socket 1 and about 2 microseconds on socket 2. A program that reads the port in this time would see a joystick that nobody has moved. (The two times are estimates from the circuit. Nobody has measured them.)

So `debouncer.vhd` hides a line for as long as the core pulls it and for a guard time after that. In this time the core sees the value from before:

```
output of the core   --------________________________--------------------------------
driver of the board  ---------________________________-------------------------------
pin                  ---------________________________.....--------------------------
masked               _________--------------------------------------_________________
input of the core      pin   |      value from before the pull     |       pin
```

The dots are the slow rise of the line. The guard time is 3 microseconds plus two clock cycles for the synchronizer, computed from `CORE_CLK_SPEED` (the constant `C_GUARD`). This gives 164 cycles at the 54 MHz of the demo core and 96 at the 31.5 MHz of the C64 core. A C64 program cannot notice it. The fastest way to write to the port and to read it again takes four cycles of its 1 MHz processor, and the guard time is over by then. If the processor of your machine is much faster, look at this number again: a program that reads sooner than 3 microseconds after it has released a line gets the old value.

## Paddles

A paddle is a potentiometer, a resistor that changes with a turn of the knob, between +5 V and a paddle pin of the socket. The C64 measures it with a capacitor: it empties the capacitor, lets go, and counts how long the current through the paddle needs to fill it again. The more resistance, the longer it takes. The MEGA65 has the same circuit on each of its four paddle pins:

```
 +5 V --[ paddle ]-- pin 9 or 5 --[ 1k ]--+-------------+-----------> buffer --> paddle_i(n)
                                          |             |
                                       1.2 nF      transistor <----------------- paddle_drain_o
                                          |             |
                                         GND           GND
```

`mouse_input.vhdl` runs this measurement all the time, in steps of one microsecond:

```
time in us          0               256             512             768
paddle_drain_o      ----------------________________________________
paddle_i(n)         ____________________________--------------------
counted, Commodore                  |- 258 to 512 -|
counted, Atari                      |--------- 258 to 767 ---------|
```

It empties the capacitors for 256 microseconds. Then it counts for each pin the microseconds until the voltage is high enough to read as `'1'`. The result is a number from 0 to 255. After 514 microseconds a new measurement begins.

**The core gets 255 minus this number.** This is the form that the C64 core of MiSTer expects, and `qnice_wrapper.vhd` converts the values for every core (`correct_and_flip_paddles`). If your machine wants the number that a C64 program sees, invert the bits: `not main_pot1_x_i`.

| At the pin | Count | `main_pot1_x_i` |
| --- | --- | --- |
| nothing | 255 | `x"00"` |
| a button that connects the pin to ground | 255 | `x"00"` |
| a device that drives the pin to +5 V | 0 | `x"FF"` |
| a paddle | 0 to 255, rises with the resistance | 255 to 0 |

The first two rows are the same. The board has no pull-up resistor there, so an empty socket and a pressed button look alike. This is why the template does not try to find out what is plugged in, and why a second fire button that connects a paddle pin to ground is invisible on every MEGA65.

The two buttons of a pair of paddles are not on the paddle pins. They are the left and the right line of the joystick.

### Why the values are taken over as a whole

The measurement runs on the clock of QNICE, the core on its own clock. When a value changes from `01111111` to `10000000`, all eight bits change, and they never arrive at the very same moment. A circuit that brings each bit over on its own can deliver some new and some old bits, for example `11111111`, for one clock cycle. A paddle would twitch. A mouse would jump, because its driver computes the difference of two readings.

`cdc_stable` (instance `i_qnice2main_paddles` in `framework.vhd`) takes over all 32 bits of the four values together, and only when two samples in a row are equal. So the core never sees a mix.

This works only if the 32 bits arrive within one clock cycle of each other. `M2M/common.xdc` limits their delay for this reason. A `set_false_path` or `set_clock_groups` in your `CORE/CORE.xdc` between the clock of QNICE and the clock of the core switches this limit off without a warning. If your core needs such a line, add a bus skew constraint for the instance. It limits how far apart the bits of one word may arrive. The C64 core has this one in its `CORE/CORE.xdc`:

```
set_bus_skew -from [get_cells {i_framework/i_qnice2main_paddles/input_reg_gen.src_data_reg[*]}] -to [get_cells {i_framework/i_qnice2main_paddles/cdc_stable_gen.dst_data_d_reg[*]}] 10.000
```

The number at the end is in nanoseconds and has to be smaller than one period of the clock of your core, so 10 is right for clocks below 100 MHz. Vivado shows a violation only in its bus skew report and not in the timing summary. The sign-off gates read this report, but a constraint whose names find nothing does not appear in it. So add a gate to `CORE/signoff_gates.tcl` that expects 32 cells for each of the two `get_cells`, as the C64 core has it. [Timing closure](timing-closure.md#the-sign-off-gates) explains the gates.

Then run `python3 run_tests.py build-tcl`. It tries the constraint and the gate without Vivado and takes the number of cells from the VHDL, so a gate with another number than 32 fails.

### Atari paddles

Commodore paddles have 470 kOhm, Atari paddles (CX30) have 1 MOhm. The count reaches 255 long before an Atari paddle is at its end, so only a part of its rotation does anything. `qnice_paddle_atari_o` changes the measurement for one socket: bit 0 for socket 1, bit 1 for socket 2, `'1'` for Atari. The socket then counts twice as long, up to 767 microseconds, and delivers half of the count. A paddle with 1 MOhm reads like one with 500 kOhm.

The demo core drives `"00"`. The C64 core lets the user choose between the menu lines "Port 1: C64" and "Port 1: Atari CX30", with the same for port 2, and connects the bit of the second line. The menu says "Port 1" and means socket 1.

Everything that is not an Atari paddle needs `'0'`, above all a 1351 mouse, whose position is a matter of single microseconds. While one socket is set to Atari, both sockets are measured every 769 microseconds instead of every 514.

## Mice

### The Commodore 1351

The 1351 pretends to be a pair of paddles. It watches the board emptying the capacitor and then pulls each paddle pin high at a moment that depends on its position. The count is about 64 plus a value from 0 to 127 that grows with the movement and starts again at 0 after 127. The driver in the software of the C64 reads both values once per picture and takes the difference to the last reading as the movement. The left button is the fire line, the right one the up line.

Your core has to do two things for it: select the setting for Commodore paddles, and hand on the paddle values in the form that the machine expects. The template delivers them inverted, see [Paddles](#paddles). A machine that wants the count itself and gets the inverted values sees a mouse that runs backwards.

### What an Amiga mouse does to a core that is not made for it

An Amiga mouse sends its movement over the four direction lines. Each axis has two lines that go up and down while the mouse moves, one a quarter of a period after the other. The order tells the direction. This is one period of a movement to the right:

```
down line (H)    --------________________----------------
right line (HQ)  ----------------________________--------
count                   +1      +1      +1      +1
```

When the mouse stops, the lines stay as they are. Nearly always at least one of them stays low, and for the core this is a joystick that somebody holds. On a machine whose joystick shares its lines with the keyboard, such as the C64, it looks like held keys, and the keyboard seems to be dead. Users reported this as a mouse that blocks the keyboard (issue #48).

A mouse that stands still and a joystick that is held look alike, so the template does not guess. The user has to say what is plugged in. Your core has two ways to treat the mouse: as a 1351, or with its own simulated mouse input.

### The Amiga mouse as a 1351

With `main_mouse_amiga_o(0)` at `'1'` for socket 1, or bit 1 for socket 2, `debouncer.vhd` treats the socket as follows:

- The four direction lines no longer reach the core, so the joystick and the keys are quiet.
- `M2M/vhdl/amiga_mouse.vhd` counts the movement and puts it on the paddle values of the port, in the form of a 1351. Every program that knows a 1351 works with the mouse.
- The left button is the fire line, the right one the up line, the middle one the down line.

`amiga_mouse.vhd` reads the raw pins, so it works with either value of `JOY_FILTER`. It ignores pulses shorter than 2 microseconds and counts every change. One detail explains most of its code: the driver of a 1351 takes a difference of 64 or more between two readings as a movement in the other direction. A fast mouse would go beyond that and the pointer would run backwards. So the module hands on at most one count every 400 microseconds and keeps the rest, up to 127 counts, for the following steps.

`mouse_input.vhdl`, which measures the paddles, also contains code for an Amiga mouse (`ma_amiga_mode` and similar names). It guesses from the lines what is plugged in. `qnice_wrapper.vhd` switches it off and does not connect the joystick lines to it, so do not look there for the counting.

The demo core drives `"00"`: no Amiga mouse in either socket. The C64 core lets the user choose between "Port 1: C64" and "Port 1: Amiga", where "Port 1" is socket 1 again. Connect only the bit of the line "Amiga" and ignore its neighbor. The Shell writes the two bits of such a choice one after the other, so for a moment none is set. Read like this, the moment counts as the default.

This helps a core whose machine has inputs for Commodore paddles. A machine with a mouse input of its own can take the counts out of `amiga_mouse.vhd` directly: the function `quad_count` delivers +1 or -1 for each change, before the code that exists only for the 1351.

### The right button

The right and the middle button of an Amiga mouse connect the paddle pins 9 and 5 to ground. In most mice they do only that, and then the board cannot see them, as the table of the paddle values shows. Mice and adapters that hold these pins high while the button is released do work. `amiga_mouse.vhd` believes a button only after it has seen its pin high for 4 ms, because an open pin would otherwise be a button that is held forever. It releases a button after 5 seconds, in case the mouse was unplugged.

For all other mice there is a substitute. With `main_mouse_rclick_o` at `'1'` for the socket, the left button counts as the right one if the MEGA key is held at the moment the button goes down. What counts is this moment. The core sees the up line for as long as the button stays down, also when the user lets go of the MEGA key first, and it never sees the fire line in between. The MEGA key itself still reaches your machine.

### A machine that has an Amiga mouse of its own

An Amiga core wants the opposite of all this: the direction lines as they are, because the simulated chips count the changes themselves. It sets `JOY_FILTER` to `false`, drives both mouse outputs with `"00"` and connects the lines. Do not put a debouncer of your own in front of them either.

For the right button the Amiga core takes a key as well: the user holds Run/Stop, or the key with the arrow up in the layout "Amiga" (`mouse_rmb_o` in its `keyboard.vhd`).

## The internal floppy drive

The 3.5" drive inside of the MEGA65 is connected to 13 pins of the FPGA that concern a core. They are wires and nothing else: `M2M/` has no disk controller, and the board top passes the pins to `MEGA65_Core` without a register in between. All 13 are at `'1'` while nothing happens, although their names have no `_n`.

| Port | Direction | Meaning of `'0'` |
| --- | --- | --- |
| `f_selecta_o` | out | the drive is selected and listens to the other signals |
| `f_motora_o` | out | the motor runs |
| `f_step_o` | out | a pulse moves the head by one track |
| `f_stepdir_o` | out | the head moves towards the middle of the disk |
| `f_side1_o` | out | the upper head is active. Its surface is side 1 for a PC and side 0 for a 1581, the 3.5" drive of the C64 |
| `f_density_o` | out | leave it at `'1'` for double density disks (720 KB and similar) |
| `f_wgate_o` | out | write gate: the drive writes for as long as this is low |
| `f_wdata_o` | out | write data, a pulse for every change of the magnetic field |
| `f_rdata_i` | in | read data, a pulse for every change of the magnetic field |
| `f_index_i` | in | a pulse once per turn of the disk |
| `f_track0_i` | in | the head is at track 0 |
| `f_writeprotect_i` | in | the disk is write protected |
| `f_diskchanged_i` | in | the disk was taken out |

**A core that does not use the drive has to switch it off.** An output at `'0'` does something. An output without a driver can become `'0'` in synthesis, and if this happens to all eight, the drive is selected with its motor and its write gate on, and it erases what is under its head. The demo core therefore drives all eight outputs with `'1'`. This block leaves your `mega65.vhd` only on the day when a controller takes over all eight, in reset as well.

**A core that uses the drive** has to do these things:

- Take the five inputs through a synchronizer. They change at any time and have no clock.
- Put `f_wgate_o` and `f_wdata_o` behind registers. The output of combinational logic can glitch, and a glitch on the write gate writes.
- Open the write gate only while the disk is not write protected.

Two cores have a finished controller. The C64 core uses the drive as a 1581, [`C64MEGA65: CORE/vhdl/physical_1581/`](https://github.com/MJoergen/C64MEGA65/tree/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/CORE/vhdl/physical_1581), the Amiga core as a drive for real Amiga disks, [`AExp: CORE/vhdl/physical_fdd/`](https://github.com/sy2002/AExp/tree/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/CORE/vhdl/physical_fdd). Both read and write. [Recipes](recipes.md) says what to copy from them.

## Recipes

These things live in a core and not in the template, because each machine wants them differently. [Recipes](recipes.md) says where the code is, how it works and what to copy.

- [A joystick on the cursor keys, and joystick modes](recipes.md#a-joystick-on-the-cursor-keys-and-joystick-modes) (issue #26): the Game Boy core has both. The sketch below shows the first one for a computer.
- [A second and a third fire button](recipes.md#a-second-and-a-third-fire-button) (issue #50): the Amiga core reads them from the paddle pins.
- [Several keyboard layouts](recipes.md#keyboard-layouts-and-keys-that-the-user-assigns) (issue #64): one table and one menu line per layout, as in the Amiga core.

A computer needs its cursor keys for typing, so a joystick on these keys needs a switch, and Caps Lock is a good one: while its LED is on, the keys belong to the joystick. None of the three cores has this. The following is a sketch for the direction left, not simulated. Both lines belong in `keyboard.vhd`, where `key_pressed_n` is. The file needs two more inputs for them, handed on from `mega65.vhd` through `main.vhd`: the joystick line `main_joy_1_left_n_i` (here `joy_1_left_n_i`) and `main_kb_capslock_n_i` (here `kb_capslock_n_i`).

```vhdl
joy_left_n <= joy_1_left_n_i and (key_pressed_n(m65_left_crsr) or kb_capslock_n_i);
key_left_n <= key_pressed_n(m65_left_crsr) or not kb_capslock_n_i;
```

`joy_left_n` goes to the joystick port of the machine, `key_left_n` replaces `key_pressed_n(m65_left_crsr)` in the keyboard of the machine.

## Things that break easily

- `cart_en_o` stays `'1'`, also in a core without a cartridge port. On R5 and R6 the lines of socket 2 go through the level shifter of the cartridge port. If the core switches it off, the joystick in socket 2 stops working.
- All ten joystick outputs and all eight floppy outputs have a driver at all times. `'0'` is the level that does something, and an output without a driver can become `'0'`: a joystick line that is stuck, or a disk that is damaged.
- No filter in front of a mouse that uses the direction lines. Its changes are faster than 1 ms. This concerns `JOY_FILTER` and every debouncer in the core.
- A core that pulls a joystick line does not read it at the pin. `debouncer.vhd` hides the line while it is pulled and for 3 microseconds after that. The core merges its own output into its input itself.
- A flip exchanges inputs, outputs and paddle values, and no settings. Use `qnice_flip_joyports_o`. A flip of your own in `main.vhd` is easily incomplete, and the settings for mice and paddles belong to the socket.
- The key state belongs to the key number next to it. Store it in a register per key before you use it.
- The menu key and the shortcut keys also reach the core. Leave them out of the mapping.
- The paddle values are inverted. An empty socket reads 0 and not 255.
- A false path between the clocks of QNICE and the core brings torn paddle values back. Without the bus skew constraint nothing warns you.
- `CORE_CLK_SPEED` is the real frequency of the clock, and the original one if the core has two that are close together. The walk over the keys, the filter, the guard time and the mouse compute their times from it.

## How to test a change

The suites in the table run without hardware and need only GHDL, a free simulator for VHDL, except `menu-key`, which also needs a C compiler and the [tools of QNICE](building.md#the-tools-of-qnice). `python3 run_tests.py <name>` in the root of the repository runs one of them, and [Testing](testing.md) explains the runner. Those in the group `gate` take less than about a minute each.

| You changed | Run | What it checks |
| --- | --- | --- |
| `m2m_keyb.vhd`, the menu key, Caps Lock, the MEGA key | `python3 run_tests.py keyboard shortcut-keys` | the real chain behind the keyboard with a model of the keyboard and of the Shell, and the bits of F9, F11, F13 and Shift. `menu-key` in the group `long` shows that a function key as the menu key does not run its shortcut |
| `debouncer.vhd`, `JOY_FILTER`, the guard time | `python3 run_tests.py joyports input-path` | both sockets in both directions, compared with a model in every clock cycle |
| `mouse_input.vhdl` | `python3 run_tests.py paddles` | paddles and a 1351 on a model of the circuit of the board |
| `amiga_mouse.vhd` | `python3 run_tests.py amiga-mouse joyports` | the counting, the limit of the speed, the buttons |
| the wiring in `framework.vhd` or `qnice_wrapper.vhd` | `python3 run_tests.py input-path board-tops` | the paddle values, the joystick lines in both directions and an Amiga mouse on their way through the real `framework.vhd` with two unrelated clocks: nothing exchanged, nothing torn. The keyboard is a stand-in there: that its wires are connected is all that `board-tops` checks |
| the port list of `MEGA65_Core`, or a board top | `python3 run_tests.py board-tops` | all four boards connect every port, every output has a driver, and each signal of the floppy drive goes to the pin of the same name. Two joystick lines that are swapped in a board top pass |

`joyports-long`, `paddles-long` and `amiga-mouse-long` are the same benches with many more cases. Run them once at the end of a change in the file that they test. `joyports-long` takes about 5 minutes, `amiga-mouse-long` about 6 to 7 and `paddles-long` 7 to 8, and all three take longer on a busy computer. A tool that stops its commands after 10 minutes can stop such a run in the middle, so start it detached and look at the log later:

```
( nohup python3 run_tests.py paddles-long > /tmp/paddles-long.log 2>&1 & )
```

Your own `keyboard.vhd` has no suite, because it is different in every core. The suite `core-vhdl` compiles all VHDL files of the core, and so it finds errors in types and in the connections between the files. It needs nvc, another free simulator. Without nvc the runner prints `SKIP` and does not count it as a failure. Then run `core-vhdl-ghdl`, which does the same with GHDL but notices neither a wrong width in an assignment nor a false assertion. For the behavior of your keyboard, copy the idea of `M2M/vhdl/tests/keyboard/`: its `keyboard_model.vhd` plays the MEGA65 keyboard, so a bench can press keys and look at what your machine would read.

What no suite can tell: how fast a released line really rises, whether a certain mouse or adapter keeps to the rules, and whether a layout feels right. The C64 core has three small BASIC programs for this part, in `C64MEGA65: tests/input-devices/`. One shows paddle values and joystick lines of both ports on the screen, one pulls lines low and counts echoes, and one holds a line low for a multimeter.

## Where to read next

- [Clocks and resets](clocks-and-resets.md): what a clock domain crossing is and which kinds the template has.
- [The on-screen menu](menu.md): how to add the menu lines for a layout, a mouse or a flip, and the [keyboard shortcuts](menu.md#keyboard-shortcuts).
- [The firmware](firmware.md): the Shell, its key handling and the Monitor.
- [Recipes](recipes.md): what the three cores built around these inputs.
- [Architecture](architecture.md): the whole picture, with the differences between the boards.
- The files to open first: `CORE/vhdl/mega65.vhd` (the signals and their comments), `CORE/vhdl/keyboard.vhd`, `M2M/vhdl/m2m_keyb.vhd`, `M2M/vhdl/debouncer.vhd`.
