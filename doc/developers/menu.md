# The on-screen menu

Read this chapter before you add, move or remove a menu line, and before you write VHDL or firmware that depends on a menu setting. It shows how a menu is written, what the menu can do, how a setting gets into the hardware and onto the SD card, and which mistakes the tools find for you.

Two terms come up in every section. *QNICE* is the small CPU that the template puts next to your core. The *Shell* is the firmware that runs on it: it draws the menu, reads the keys and talks to the SD card. [The firmware](firmware.md) explains both.

## One line, one index, one bit, one byte

You write the menu as data, in one file: `CORE/vhdl/config.vhd`. Three parties read it, and each of them sees something else:

```
 CORE/vhdl/config.vhd          the Shell (M2M/rom)            CORE/vhdl/mega65.vhd
+------------------------+    +-------------------------+    +------------------------+
| OPTM_ITEMS             |    | draws the lines         |    | qnice_osm_control_i(n) |
|   the text of line n   |--->| moves the cursor        |--->| main_osm_control_i(n)  |
| OPTM_GROUPS            |    | keeps what is selected  |    |   1 while line n is    |
|   what line n is       |    |                         |    |   selected             |
+------------------------+    +-------------------------+    +------------------------+
                                           |
                                           v
                              settings file on the SD card:
                              byte n is 1 while line n is selected
```

What holds the three together is a number: the position of a line in the list. Count the lines from 0, from the top of the list to its end, and count everything: headlines, separators, and the lines inside of submenus. This number is the **index** of the line.

The demo core shows it. Its menu starts with ` Demo Core      00:00:00` (index 0), a separator (1) and ` Drive X:%s` (2). These are the lines 15 to 19 in the two lists of `config.vhd`, with the index written behind them:

```vhdl
   " HDMI: %s\n"            &    -- 15
   " HDMI Settings\n"       &    -- 16
   "\n"                     &    -- 17
   " 50 Hz\n"               &    -- 18
   " 60 Hz\n"               &    -- 19
```

```vhdl
   OPTM_G_SUBMENU,                     -- 15  opens the submenu "HDMI: %s"
   OPTM_G_TEXT + OPTM_G_HEADLINE,      -- 16  headline "HDMI Settings"
   OPTM_G_LINE,                        -- 17  separator
   OPTM_G_HDMI_Rate + OPTM_G_STDSEL,   -- 18  selected by default
   OPTM_G_HDMI_Rate,                   -- 19
```

The core gives the lines that it needs a name. This is from `CORE/vhdl/mega65.vhd`:

```vhdl
constant C_MENU_HDMI_60HZ         : natural :=  19;   -- menu: "60 Hz"
constant C_MENU_HDMI_16_9_50      : natural :=  21;   -- menu: "720p 50 Hz 16:9"
```

So while "60 Hz" is selected, `qnice_osm_control_i(C_MENU_HDMI_60HZ)` is 1, and byte 19 of the settings file is 1 after the menu was closed. Lines that cannot be selected keep the bit and the byte at 0.

Three things follow from this model, and most trouble with menus comes from forgetting one of them:

- **A new line moves everything behind it.** Insert a line at index 5, and "60 Hz" becomes line 20. Its bit is now bit 20, but `C_MENU_HDMI_60HZ` still says 19. The core compiles, starts, and reads the bit of the neighbor.
- **An old settings file does not fit the new menu.** Its bytes belong to the old lines. That is why the Shell compares the size of the file with the size that fits the menu, and why the name of the file should contain the version of the core.
- **A change of the menu needs a new bitstream.** `config.vhd` becomes a small ROM in the FPGA, and the Shell reads the menu from there.

The two vectors `qnice_osm_control_i` and `main_osm_control_i` have the same content. The first one belongs to the clock of QNICE, the second one to the clock of your core. They have 512 bits, enough for 512 menu lines and [settings without a line](#settings-without-a-menu-line) together. The firmware writes the bits through two registers of QNICE: `M2M$CFM_ADDR` selects one of 32 windows, and `M2M$CFM_DATA` holds the 16 bits of this window (`M2M/rom/sysdef.asm`). The menu of the C64 core has 339 lines, the one of the Amiga core 148, the one of the Game Boy core 116.

## A small menu, complete

This menu has a switch (an item that is on or off) and a submenu with a choice (one of several items is selected, here one of two). It uses the building blocks of every larger menu. All of it stands in the part of `config.vhd` below the line "START YOUR CONFIGURATION BELOW THIS LINE" of the menu:

```vhdl
constant OPTM_SIZE         : natural := 12;  -- number of lines
constant OPTM_DX           : natural := 23;  -- width of the window
constant OPTM_DY           : natural := 6;   -- height of the largest view

constant OPTM_ITEMS        : string :=
   " My Core\n"          &   --  0
   "\n"                  &   --  1
   " Model: %s\n"        &   --  2
   " Model\n"            &   --  3
   "\n"                  &   --  4
   " PAL\n"              &   --  5
   " NTSC\n"             &   --  6
   "\n"                  &   --  7
   " Back\n"             &   --  8
   " Flip joysticks\n"   &   --  9
   "\n"                  &   -- 10
   " Close Menu\n";          -- 11

constant OPTM_G_MODEL      : integer := 1;
constant OPTM_G_FLIP_JOYS  : integer := 2;
```

Behind the definition of the type `OPTM_GTYPE`, which stays as it is, follows the meaning of each line:

```vhdl
constant OPTM_GROUPS       : OPTM_GTYPE := (
   OPTM_G_HEADLINE,                                       --  0  My Core
   OPTM_G_LINE,                                           --  1
   OPTM_G_SUBMENU,                                        --  2  opens "Model: %s"
   OPTM_G_HEADLINE,                                       --  3  Model
   OPTM_G_LINE,                                           --  4
   OPTM_G_MODEL     + OPTM_G_STDSEL,                      --  5  PAL, the default
   OPTM_G_MODEL,                                          --  6  NTSC
   OPTM_G_LINE,                                           --  7
   OPTM_G_SUBMENU   + OPTM_G_CLOSE,                       --  8  closes "Model: %s"
   OPTM_G_FLIP_JOYS + OPTM_G_SINGLESEL + OPTM_G_START,    --  9  a switch, cursor starts here
   OPTM_G_LINE,                                           -- 10
   OPTM_G_CLOSE                                           -- 11  closes the menu
);
```

This is what the user sees:

```
      main menu                       after Return on "Model: PAL"
+-----------------------+            +-----------------------+
| My Core               |            | Model                 |
|-----------------------|            |-----------------------|
| Model: PAL            |            |*PAL                   |
| Flip joysticks        |            | NTSC                  |
|-----------------------|            |-----------------------|
| Close Menu            |            | Back                  |
+-----------------------+            +-----------------------+
```

The Shell prints the mark of a selected line into the first column, where the text has its leading space. The font has a dot for an item of a choice (`*` in the picture) and `=` for a switch that is on.

In `mega65.vhd` two constants connect the menu with the core:

```vhdl
constant C_MENU_MODEL_NTSC     : natural := 6;    -- menu: "NTSC"
constant C_MENU_FLIP_JOYS      : natural := 9;    -- menu: "Flip joysticks"
```

The comment behind a constant has the text of the line that is meant. With it, a script can find a wrong number: [the menu checker](#the-menu-checker).

The demo core has other parts that belong to its own menu. If you replace that menu, change them in the same step:

- the `C_MENU_*` constants in `mega65.vhd` and the lines that use them,
- the virtual drives, which show a disk image on the SD card to the machine as a disk drive, because each of them needs a menu line. For a menu without drives, like this one, set the three constants that the comment above `C_VDNUM` in `CORE/vhdl/globals.vhd` names, and delete the example `i_vdrives` in `mega65.vhd`,
- the two ROMs with the picture of the ball and the colors of the paddle, because each file of `C_CRTROMS_MAN` needs a menu line as well. For a menu that loads nothing, set `C_CRTROMS_MAN_NUM` and `C_CRTROMS_MAN` as the comment above them says, and delete the examples: the phases [4](porting.md#phase-4-wire-mainvhd) and [6](porting.md#phase-6-replace-the-services-one-by-one) of Porting name all their places,
- the firmware in `CORE/m2m-rom/` where it names menu lines or groups. In `m2m-rom.asm` these are the callbacks `SUBMENU_SUMMARY`, `PREP_LOAD_IMAGE`, `PREP_START`, `OSM_SEL_POST` and `HANDLE_CORE_IO` with the table `HDMI_FILTERS`. In files of their own there are the keyboard shortcuts (`shortcut_keys.asm`), the [warning windows](#warning-windows) of "Sync: Raw" and "White ball" (`warning_windows.asm`), and the switch "Remember Drive X" ([`remembered_files.asm`](#files-that-the-core-remembers)). The firmware does not build while it names a line that is gone. If your menu has no warning and no remembered file, take the examples for them out: the last point of [Warning windows](#warning-windows) and the first point of [Giving the user such a switch](#giving-the-user-such-a-switch) say how,
- four tests that name lines of this menu: `CORE/tests/demo_menu/demo_menu_test.py` walks through the whole menu, `CORE/vhdl/tests/menu_wiring/test_menu_wiring.py` knows every line that does something in the hardware, `M2M/rom/tests/shortcut_keys_test.py` the lines of the shortcuts, and `CORE/vhdl/tests/flicker_free/test_core_flicker_free.py` has at its top the lines of the HDMI modes with 50 Hz, "60 Hz", the three lines "Sync" and "Standard". A core without a second clock deletes the folder of the last one ([A core with one clock](clocks-and-resets.md#a-core-with-one-clock)),
- the constants `OPTM_FLAGS` and `RMB_FILES` below `OPTM_GROUPS`. Set them to 0 if your menu has no warning and no remembered file, and do not delete them. Only `OPTM_FLAG_WARN_RAW`, the flag of the example, has to go: with `OPTM_FLAGS` at 0 the menu checker reports every flag that is left.

## Writing the lines

### The text: `OPTM_ITEMS`

`OPTM_ITEMS` is one long string with all lines. For the compiler it is only a string, so it checks none of these rules. [The menu checker](#the-menu-checker) checks them:

- **Every line ends with `\n`, also the last one.** VHDL strings have no escape sequences, so `\n` is two characters, a backslash and a small `n`, which the Shell interprets. A capital `\N` is not a line end: the Shell counts one line less, and everything behind it is wrong.
- **A separator is only `"\n"`.** The Shell draws the horizontal line itself.
- **A line that can be selected starts with a space.** The mark of the selection is printed there and covers the first character. Texts and headlines start with a space too, so that they line up. The checker looks only at the lines that can be selected.
- **A line has at most `OPTM_DX` characters.** The Shell does not wrap or cut a fixed text. A longer one runs over the frame.
- **The whole string stays below 4,096 characters.** QNICE reads `config.vhd` through a window of 4,096 words, one word per character. `\n` counts as two characters. The string of the C64 core has 3,556.

### The meaning: `OPTM_GROUPS`

Each entry of `OPTM_GROUPS` is a number that you build by adding named constants. The lowest eight bits hold the **group number**. The constants called `OPTM_G_...` in the upper part of the menu section are **flags**, bits above the group number, and you never change them.

You invent the group numbers, from 1 to 254, and give each a name, as `OPTM_G_MODEL` above. There are two ways to use one:

- **A choice:** several lines have the same group number. One of them is selected at any time, and selecting another one takes the mark away from the old one. "PAL" and "NTSC" above are a choice. Exactly one line of a choice carries `OPTM_G_STDSEL`, the selection that the core has when there is no settings file.
- **A switch:** one line with a group number of its own and the flag `OPTM_G_SINGLESEL`. Return turns it on or off. With `OPTM_G_STDSEL` it is on by default.

The comments in the sources call a choice "multi-select" and a switch "single-select".

These are the flags:

| Flag | What the line is |
| --- | --- |
| `OPTM_G_TEXT` | plain text that cannot be selected. The value is 0, so it is the entry without any flag |
| `OPTM_G_HEADLINE` | like text, in a brighter color |
| `OPTM_G_LINE` | a separator; the text in `OPTM_ITEMS` is `"\n"` |
| `OPTM_G_STDSEL` | selected by default |
| `OPTM_G_START` | the cursor starts here. One line of the menu has it, and this line is in the main menu, not inside a submenu |
| `OPTM_G_SINGLESEL` | a switch |
| `OPTM_G_SUBMENU` | opens a submenu |
| `OPTM_G_SUBMENU + OPTM_G_CLOSE` | closes a submenu |
| `OPTM_G_CLOSE` | closes the menu. This is the group number 255, so do not use 255 for a group of your own |
| `OPTM_G_MOUNT_DRV` | mounts a disk image in a virtual drive. The first line with this flag is drive 0, the second drive 1 |
| `OPTM_G_LOAD_ROM` | loads a file. The first line with this flag belongs to the first entry of `C_CRTROMS_MAN` in `globals.vhd` |
| `OPTM_G_HELP` | opens a help page. The first line with this flag opens the first help topic |
| `OPTM_G_SINGLESEL + OPTM_G_ACTION` | starts something once and holds no setting, see [Lines that start an action](#lines-that-start-an-action) |
| `OPTM_DEP(...)`, `OPTM_DEP2(...)` | functions, not flags: the line is visible only sometimes, see [Lines that depend on another item](#lines-that-depend-on-another-item) |

For the menu engine, lines that mount, load, open a help page or start an action are special switches. The flags of the first three contain the bit of `OPTM_G_SINGLESEL` already, so do not add it again: the sum would be another flag. Each of these lines needs a group number that no other line has, because the Shell finds the line by its number.

### Submenus

A submenu is a pair of brackets. The line with `OPTM_G_SUBMENU` opens it, the line with `OPTM_G_SUBMENU + OPTM_G_CLOSE` closes it, and everything between them belongs to the submenu. The opening line is what the user sees in the menu above. Inside the submenu it is not shown, so most submenus repeat it as a headline. The closing line is shown inside, usually with the text "Back".

A submenu can contain another one, to any depth: put a complete pair of brackets into it. The HDMI menu of the demo core contains the submenu for the filters:

```
 HDMI: %s                  OPTM_G_SUBMENU                    opens the submenu
  HDMI Settings            OPTM_G_HEADLINE
  ...
  Filter: %s               OPTM_G_SUBMENU                    opens the inner one
   HDMI Filter             OPTM_G_HEADLINE
   ...
   Back to HDMI Settings   OPTM_G_CLOSE + OPTM_G_SUBMENU     closes the inner one
  Zoom-in                  OPTM_G_Zoom + OPTM_G_SINGLESEL
  ...
  Back to main menu        OPTM_G_CLOSE + OPTM_G_SUBMENU     closes the outer one
```

The list in `config.vhd` is flat, and the indices run through all submenus. In the small menu above, "Flip joysticks" has the index 9 although it is the second line that the user can select.

### The text behind `%s`

A line can contain one `%s`. A second one would stay in the line as it is, so [the menu checker](#the-menu-checker) reports it. The Shell replaces the `%s` each time it draws the menu. What appears there depends on the line:

| Line | Text for `%s` |
| --- | --- |
| opens a submenu | the selected item of the first visible choice inside the submenu. Submenus inside it are skipped |
| mounts a disk image | the name of the file, or `OPTM_S_MOUNT` (`<Mount Drive>`) while the drive is empty, or `OPTM_S_SAVING` (`<Saving>`) while changed data is on its way to the SD card |
| loads a file | the name of the file, or `OPTM_S_CRTROM` (`<Load>`) |

The three constants `OPTM_S_...` stand at the beginning of the menu section in `config.vhd`. A result that is wider than the menu is shortened.

If the submenu has no choice of its own, the Shell stops with the message `No selected menu group item found within submenu.` when it draws the line. Leave the `%s` out in this case, as the C64 core does for its submenu "Keyboard Shortcuts", which contains only other submenus. Or provide the text in the firmware.

For this the firmware of your core has a callback. A *callback* is a routine in `CORE/m2m-rom/m2m-rom.asm` that the Shell calls at a certain moment and that you fill in. `SUBMENU_SUMMARY` is called for every submenu line with a `%s`. It gets the text of the line in `R8`, and in `R9` a pointer to the group entry of the line: `R9` minus `M2M$RAMROM_DATA` is the index. It has three answers, and the demo core has an example of each:

- **0 in `R8`, and `R9` as it was:** use the normal text. This is right for most submenus. A core that needs nothing else has a callback of two instructions, `XOR R8, R8` and `RET`.
- **0 in `R8`, and another line in `R9`:** use the normal text, but look for the choice behind this line. `R9` is a pointer to the group entry of the line, as before. The first choice in the HDMI submenu of the demo core is "50 Hz" or "60 Hz", and the user wants to see the display mode. So the callback returns the line "60 Hz" there, the Shell takes the first visible choice behind it, and the main menu says `HDMI: 720p 50 Hz 16:9`.
- **An address in `R8`:** a complete new line. At 0% the demo core returns ` Volume: Mute`. The Shell prints such a line as it is, so it has at most `OPTM_DX` characters with its leading space. The C64 core makes a text out of three choices in this way: `Model: PAL C128 2x`.

The menu checker does not know for which lines the callback returns a text. While the callback consists of the two instructions, a `%s` without a choice is a mistake for the checker, and otherwise it prints only a note.

### The size of the window

`OPTM_DX` and `OPTM_DY` are the width and the height of the menu window in characters, without the frame. The Shell draws the window in the upper right corner of the screen.

- `OPTM_DY` is the number of lines of the **largest view**. A view is what the user sees at once: the main menu or one submenu. Count the opening line of a submenu in the menu above it and the closing line inside. Of lines that are never visible together, count only as many as can be visible at the same time. The [menu checker](#the-menu-checker) counts all views and prints the number.
- The frame takes one character on each side, and a character has 16 by 16 pixels. So `OPTM_DX + 2` must not be larger than `VGA_DX / 16`, and `OPTM_DY + 2` not larger than `VGA_DY / 16`. `VGA_DX` and `VGA_DY` in `CORE/vhdl/globals.vhd` are the size of the visible picture of your core as a VGA monitor gets it, with each line doubled if the machine sends 15 kHz. This limit is the same for every output and for every size in which the menu is drawn. On an output with fewer lines or columns, for example HDMI with 640x480, the menu gets smaller by itself ([Video](video.md#outputs-with-fewer-lines-than-the-canvas)).

The demo core has 720 and 576 there, which is 45 by 36 characters, so its menu can have at most 43 characters in a line and 34 lines in a view. It uses 25 and 30, and its largest view is the submenu of the volume. The Amiga core has the same size and uses all 34 lines. The Game Boy core has only 28 rows and therefore at most 26 lines.

`OPTM_SIZE` is the number of all lines. The compiler checks that `OPTM_GROUPS` has exactly this many entries. For `OPTM_ITEMS` it cannot do that, because this is only a string. The menu checker compares all three.

## How the user moves through the menu

| Key | What it does in the menu |
| --- | --- |
| Help | closes the menu. While the menu is closed, it opens it |
| Cursor up, Cursor down | go to the previous or next line that can be selected, and wrap around at the end. While the user holds the key, it repeats: the first time after 0.3 seconds, then 20 times per second |
| Cursor left, Cursor right | jump to the first or last line that can be selected |
| Return | selects the line, enters a submenu, or leaves it on the line "Back" |
| Space | like Return. On the line of a drive with a disk image it takes the image out, and on the line of a loaded file it unloads the file if the core [supports this](drives.md#unloading-with-space) |
| Run/Stop | goes one level up. In the main menu it closes the menu |

A core can choose another key than Help for opening and closing the menu, see [Inputs](inputs.md).

When the menu opens again, the cursor is where the user left it, also inside a submenu. Only after "Close Menu" it starts again at the line with `OPTM_G_START`.

The core keeps running while the menu is open, but by default it gets no keys and no joysticks, so that Return does not end up in a game. Four constants in `config.vhd` change that: `OPTM_PAUSE` pauses the core, and `KEYBOARD_AT_OSD`, `JOY_1_AT_OSD` and `JOY_2_AT_OSD` leave the inputs connected.

## What a menu line can do

### Lines that depend on another item

Some lines make sense only together with another setting. The demo core has a list of HDMI modes with 50 Hz and one with 60 Hz, and the user should see only the list that fits to the frequency that he has chosen above it. So each of these lines names an item of another group and is visible only while this item is selected. The other group is called the **mother** of the line. These are two of the lines, from `OPTM_GROUPS`:

```vhdl
OPTM_G_HDMI_50 + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_HDMI_Rate, 0),   -- 720p 50 Hz 16:9
OPTM_G_HDMI_60 + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_HDMI_Rate, 1),   -- 720p 60 Hz 16:9
```

`OPTM_G_HDMI_Rate` is the choice "50 Hz" (item 0) or "60 Hz" (item 1). The items of the mother count from 0, in the order of their lines. `OPTM_DEP2(mother, a, b)` makes a line visible for two items. If the mother is a switch, item 0 means "off" and item 1 means "on": the three sizes of the picture have `OPTM_DEP(OPTM_G_Zoom, 1)`, so the user sees them while "Zoom-in" is on. The C64 core has two such lists of HDMI modes, and their mother is the choice between PAL and NTSC.

**This is only about what the user sees.** A hidden line keeps its index, its bit, its selection and its byte in the settings file. That is useful: the two lists are two groups, so each remembers its own HDMI mode. It also means that the hardware sees the bits of both groups all the time. Your VHDL has to look at the mother first and then at the group that belongs to it ([Which vector to read](#which-vector-to-read)).

The rules, which the Shell checks when it starts:

- All lines of one group have the same mother, or none of them has one. They may name different items of it.
- A mother can have a mother itself. Only the selected item of the mother counts, not whether the user can see the mother at this moment. A line cannot depend on its own group.
- The lines that open or close a submenu, "Close Menu" and help lines cannot depend on anything. Everything else can: texts, headlines, separators, lines that mount or load, and the start line. If the start line is hidden, the cursor starts on the next visible line.

Two rules the Shell does not check, so run the [menu checker](#the-menu-checker), which finds both mistakes:

- Only the items 0 to 3 of a mother can be named, because the entry has four bits for them, and the next bit is the flag of a [line that starts an action](#lines-that-start-an-action). The two functions accept no other number: with `OPTM_DEP(mother, 4)` the suite `core-vhdl` stops with `value 4 outside of NATURAL range 0 to 3 for parameter ITEM`. Whether Vivado stops as well was not tried. A mother can have more than four items. While one of the others is selected, all its dependent lines are hidden.
- Two mothers must not depend on each other, also not through a third one. The user might never see any of them.

The mother can also change without a key of the user, because your firmware selects another item with `M2M$FORCE_MENU` or because a reset or a changed SD card takes out the disk of a mount line. The menu then draws its lines again before it takes the next key.

Different items of the same mother within one group are for a choice that shrinks and grows. The Amiga core has a choice "Drives" with the items 1, 2 and 3, and the choice "Drive df1" depends on it:

```vhdl
OPTM_G_DF1MODE + OPTM_DEP2(OPTM_G_DRIVES, 1, 2),                  -- Disk Image
OPTM_G_DF1MODE + OPTM_DEP2(OPTM_G_DRIVES, 1, 2),                  -- Hardware Floppy
OPTM_G_DF1MODE + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_DRIVES, 0),      -- Off
```

With one drive the user sees only "Off", with two or three drives the other two items. Here is a trap: when the user changes from one drive to two, "Off" disappears but stays selected, because hiding never changes a selection. The core has to select a visible item itself, in the callback after the selection, with `M2M$FORCE_MENU` (see [Reading and changing a setting in the firmware](#reading-and-changing-a-setting-in-the-firmware)).

### Text that changes while the menu is open

A `%s` is filled in when the menu is drawn. For a status that changes while the user looks at it there is the routine `OPTM_LIVE_TEXT` in `M2M/rom/menu.asm`. It replaces some characters of a line and paints only them, so nothing flickers. The C64 core shows with it what the disk drive of the MEGA65 is doing:

```
  8:Internal 1581              nothing happens
  8:Internal 1581 Motor        the motor turns
  8:Internal 1581 Reading      a sector is read
  8:Internal 1581 Writing      a sector is written
```

The line in `OPTM_ITEMS` is a plain text (`OPTM_G_TEXT`) that already has its full length, filled up with spaces: `" 8:Internal 1581        \n"`. The routine can only replace characters, not make a line longer. It wants four things:

| Register | Content |
| --- | --- |
| `R8` | the index of the line |
| `R9` | the first character to replace, counted from 0. Character 0 is the leading space |
| `R10` | the address of the new text |
| `R11` | the number of characters. The new text has exactly this length, so fill it up with spaces |

Call it from the callback `HANDLE_CORE_IO` in `CORE/m2m-rom/m2m-rom.asm`. The Shell calls this callback all the time, also while the menu waits for a key. Three things belong in your code:

- **Do nothing while `OPTM_FOREGROUND` is 0.** This variable is 1 while the menu is on the screen and waits for a key. It is 0 while the menu is closed and while a file browser or a help page covers it.
- **Paint only when the status has changed.** The callback runs many times per second.
- **Forget the last status whenever `OPTM_FOREGROUND` is 0.** Each time the menu opens, the Shell reads all texts from `config.vhd` again, and your line shows its original text. If your code still remembers the old status, it sees no change and paints nothing.

The demo core shows the time in the first line of its menu in this way. Its routine `CLOCK_SHOW` in `m2m-rom.asm` follows the three rules and is an example to start from: the line has the text `00:00:00` at the place of the time, and the variable `CLOCK_SECOND` remembers the second that is on the screen.

### Lines that mount or load

A line with `OPTM_G_MOUNT_DRV` or `OPTM_G_LOAD_ROM` opens the file browser. Its position among the lines of its kind says which drive or which memory it belongs to, also while it is hidden. [Drives and loading](drives.md) explains what happens from there on.

### Lines that open a help page

A line with `OPTM_G_HELP` shows one or more pages of text, see [Welcome and help pages](#welcome-and-help-pages).

### Lines that start an action

"Format disk" is not a setting but an order: do it now, once. A normal switch is wrong for it. Its mark would stay in the menu, the bit would be saved, and the core would format a disk at the next start.

A line with the flag `OPTM_G_ACTION` in addition to `OPTM_G_SINGLESEL` is made for this. In the demo core "New game" is one. This is its entry in `OPTM_GROUPS`:

```vhdl
OPTM_G_New_Game + OPTM_G_SINGLESEL + OPTM_G_ACTION,               -- starts a new game
```

The Shell calls the callbacks for it like for a switch that goes on, and afterwards it clears the mark and the bit. In the settings file the line always has a 0, and the Shell ignores a 1 that it finds there. So the line is also no reason to save the settings. There are two places for the work:

- **In the firmware,** in the callback `OSM_SEL_POST`. It gets the group number of the line in `R8`, and `R9` is always 1 (see [The callbacks around a selection](#the-callbacks-around-a-selection)).
- **In the hardware of your core.** The bit of the line in `main_osm_control_i` becomes 1 before `OSM_SEL_POST` is called, and the Shell clears it at least 1.3 ms after the callback has returned. This is long enough for every clock above 10 kHz. How long the bit is 1 is not fixed, so start the work at its rising edge, once. If your core has `OPTM_PAUSE` set to `true`, the whole pulse comes while the core is paused, so the logic that sees the edge must not stop then. "New game" works in this way. These two lines of the process `p_menu_main` in `mega65.vhd` make one clock cycle out of the bit, and the game starts again with it:

```vhdl
main_new_game_d <= main_osm_control_i(C_MENU_NEW_GAME);
main_new_game   <= main_osm_control_i(C_MENU_NEW_GAME) and not main_new_game_d;
```

The rules for such a line:

- It has a group number of its own and no `OPTM_G_STDSEL`.
- No other line can depend on it, because it is always off. It can be a dependent line itself.
- A [keyboard shortcut](#keyboard-shortcuts) starts the action with `SC$PRESS`, if the line is in the main menu and visible. Do not set the bit with `M2M$SET_SETTING` or `M2M$FORCE_MENU`: the Shell clears only a bit that a selection has set.

An action that can do harm deserves a [warning window](#warning-windows), and one that resets the machine has to wait for the drives first, see [How long a reset has to be](clocks-and-resets.md#how-long-a-reset-has-to-be). The Amiga core has a line for an action, "Reload Screen Config", which reads the position of the picture from the SD card again. It does not use the flag: its `OSM_SEL_POST` clears the bit by hand.

### Several switches with one group number

Switches may share a group number. Each keeps its own mark, bit and byte, because these belong to the line and not to the group. This saves names when a core has a block of similar switches. In the demo core the three lines from "Unmount X on reset" to "Unmount Z on reset" share the number `OPTM_G_Unmount`, and "Audio improvements" and "DVI (no sound)" share `OPTM_G_Sound`. These rules come with it:

- **Use one constant for all of them.** The menu checker takes two constants with the same number for a mistake, because usually they are one.
- **The callbacks cannot tell the switches apart.** They get the group number and "on" or "off". If your firmware has to know which line it was, read the bits with `M2M$GET_SETTING`, or give the switches numbers of their own.
- **Such a number belongs to plain switches only.** Lines that mount, load, open a help page or start an action need a number of their own, and a shared number cannot be the mother of other lines. In all these cases the Shell takes the first line with the number and ignores the others.
- **If one of the switches depends on another group, all of them depend on this group.** They may name different items of it.
- **`SC$PRESS` selects the first of them.** If this line is hidden or in a submenu, a shortcut selects nothing, also when another one is visible.

### Refusing a selection

Sometimes a selection is wrong at this moment. The C64 core does not let the user change the mode of a drive while that drive is busy, for example while it reads or writes. The place to say no is the callback `OSM_SEL_PRE`, which the Shell calls before the core sees the new selection. There are two ways:

- **Cancel it.** Return `OSM_SEL_CANCEL` in `R8` and 0 in `R9`. The Shell takes the selection back, draws the menu again and does nothing else: no file browser opens, the hardware does not see the new setting, and `OSM_SEL_POST` is not called. The demo core does this when the user leaves a [warning window](#warning-windows), and for "White ball" while the ball has its picture from a ROM. The menu then shows the old state again and gives no reason. So for "White ball" a window says why it does not work: the part behind `_WARN_PRE_BALL` in `CORE/m2m-rom/warning_windows.asm` is an example for such a window without a question.
- **Put the old item back.** Select it with `M2M$FORCE_MENU` and return 0. The C64 core does this while the drive is busy. For the Shell this is a normal selection: it goes on and calls `OSM_SEL_POST`, and `R9` still names the item that the user has pressed, not the one that is selected now. An `OSM_SEL_POST` that resets the machine for "item 2 selected" would do so although the selection was refused. Let it read the bits with `M2M$GET_SETTING` instead.

Decide this at the beginning of `OSM_SEL_PRE`, before the callback changes anything itself: the Shell takes back only the selection of the user. A [keyboard shortcut](#keyboard-shortcuts) that selects a refused line gets the answer 0 from `SC$PRESS`. The only line that cannot be refused is "Close Menu": the menu closes whatever the callback returns.

Every other value in `R8` is the address of an error message, and the Shell stops with it. The message can be a text in [the string ROM](firmware.md#the-string-rom).

The same callback can also change another group before the selection takes effect. When the user gives the internal floppy drive to drive 8 while drive 9 has it, the C64 core accepts this, but first it switches drive 9 to another mode with `M2M$FORCE_MENU`. So the hardware never sees two owners.

### Settings without a menu line

Some settings have to be saved but do not belong in the menu, for example "do not show this warning again". The sources call them flags, but they have nothing to do with the flags of a menu line. `config.vhd` lists them behind the menu. The demo core has one:

```vhdl
constant OPTM_FLAGS        : natural := 1;   -- amount of flags; 0 if there are none, but do not delete the line
constant OPTM_FLAG_WARN_RAW : natural := 0;  -- "do not show again" of the warning window of "Sync: Raw" (warning_windows.asm)
```

The flags follow the menu lines: flag n is bit `OPTM_SIZE + n` of the menu state and byte `OPTM_SIZE + n` of the settings file. So number them from 0 on. A flag is off until something sets it, and it takes no room in the memory of the menu. `OPTM_SIZE + OPTM_FLAGS` can be 512 at most.

The firmware reads and writes a flag with the same routines as a menu line. They want its place in the menu state, so add the number of menu lines, which is in the variable `OPTM_ICOUNT`:

```
                MOVE    OPTM_ICOUNT, R8
                MOVE    @R8, R8                 ; R8: number of menu lines
                ADD     OPTM_FLAG_WARN_RAW, R8  ; R8: place of the flag
                RSUB    M2M$GET_SETTING, 1      ; R9: 1 = on, 0 = off
```

`M2M$SET_SETTING` writes a flag in the same way. For a flag this is right while the menu is open as well, because a selection writes only the bits of the menu lines. When the menu closes, the Shell saves a changed flag like any other setting. If your firmware changes a flag while the menu is closed, call `SC$SAVE_LATER` (see [Reading and changing a setting in the firmware](#reading-and-changing-a-setting-in-the-firmware)). The C64 core has seven flags, one for each warning that the user can switch off.

### Warning windows

Some settings surprise people: a memory expansion that most programs do not expect, a picture that not every monitor shows, a switch that resets the machine. For such a line the core can open a window that explains what can happen, before anything has changed. The machine keeps running behind it, unless `OPTM_PAUSE` stops it. This is the window of "Sync: Raw" in the demo core. With this setting HDMI gets the frame rate of the machine, and not every display can show it ([Video](video.md#hdmi-follows-the-machine)):

```
+-------------------------------------------+
|                                           |
| HDMI Sync: Raw                            |
|                                           |
| Raw sends the picture with the frame rate |
| of the demo core: 49.92 Hz.               |
| Not every TV or monitor can show this.    |
| The screen might stay black, and then you |
| do not see this menu either.              |
|                                           |
| If it is still black after five seconds,  |
| press these two keys:                     |
|                                           |
|     Cursor up and then Enter              |
|                                           |
| This switches back to Flicker-free. Do it |
| before you close the menu: Closing it     |
| saves the setting in the config file.     |
|                                           |
|-------------------------------------------|
|                                           |
| To continue, press these cursor keys one  |
| after the other:                          |
|                                           |
|     Left     Right     Up     Down        |
|                                           |
| Space, Run/Stop or Enter: Go back without |
| changing anything.                        |
|                                           |
| [ ] Do not show this warning again        |
|     (press F13 and then Enter)            |
|                                           |
+-------------------------------------------+
```

The user has to press four cursor keys one after the other, so nobody goes on by accident. Space, Run/Stop and Return, which the window calls Enter, leave it, and the selection is [refused](#refusing-a-selection). The tick in the box is a [setting without a menu line](#settings-without-a-menu-line).

The window with its keys and its box is in `M2M/rom/warnings.asm`. Which line needs a warning, and what the window says, is in `CORE/m2m-rom/warning_windows.asm`. `OSM_SEL_PRE` calls the routine `WARN_PRE` in there before it does anything else. In the demo core this is its main part:

```
                CMP     OPTM_G_Sync, R8         ; "Sync: Raw" is the item 2..
                RBRA    _WARN_PRE_GO, !Z        ; ..of its group
                CMP     2, R9
                RBRA    _WARN_PRE_GO, !Z

                MOVE    WRN_RAW, R8             ; R8: text
                MOVE    OPTM_FLAG_WARN_RAW, R9  ; R9: flag of the box
                XOR     R10, R10                ; R10: this does not reset
                RSUB    WARN$CONFIRM, 1         ; ..the machine
                RBRA    _WARN_PRE_CNCL, C
```

`WARN$CONFIRM` does the rest. It shows no window if the user has ticked the box before. Otherwise it waits for the decision, stores the tick and brings the menu back. The carry flag is 1 if the user has left the window, and then `OSM_SEL_PRE` returns `OSM_SEL_CANCEL`.

A warning of your own takes four steps:

1. Add a flag `OPTM_FLAG_WARN_<name>` to `config.vhd`, and increase `OPTM_FLAGS`.
2. Write the text between the string ROM markers of `warning_windows.asm`. Begin it with `\n`, because line 1 of the window stays empty. Line 2 is the title, and the lines 4 to 17 are for the text. A line has at most 42 characters with its leading space.
3. Compare the group and the item in `WARN_PRE` and call `WARN$CONFIRM`. Warn only when something is switched on: for a switch, look whether `R9` is 1. For a choice there is nothing to do, because the menu ignores an item that is selected already.
4. Make a new [settings file](#making-the-file). It is one byte longer.

**If the setting resets the machine, put 1 into `R10`.** A reset takes away what the virtual drives have not saved yet. So `WARN$CONFIRM` then also waits until every drive has written its data to the SD card, with a second window "Please wait" that closes by itself. It asks the drives as its last step, also when the box is ticked. Do nothing slow between its return and the reset, because a drive can hand in a new block at any time, and the reset would lose it. The routine for the reset is [`M2M$RESET_CORE`](clocks-and-resets.md#how-long-a-reset-has-to-be). If a setting resets the machine but needs no warning, copy the steps of `WARN$CONFIRM` from the label `_WARNC_WAIT` on.

What else to know:

- **The window needs a screen of 45 by 33 characters,** and these are `VGA_DX / 16` and `VGA_DY / 16`. The demo core has 45 by 36. The picture of the Game Boy core, 32 by 28, is too small. On such a screen the Shell stops with `Warning window: The screen is too small.` when a window opens. Then change the positions at the beginning of `warnings.asm` and the texts at its end. The suite `warnings`, one of the tests that `run_tests.py` in the root of the repository runs ([Testing](testing.md)), compares the size with your `globals.vhd` and measures your texts.
- **A keyboard shortcut shows the window only if it selects the line** with `SC$PRESS`. A shortcut that writes the setting itself with `M2M$SET_SETTING` shows none.
- **The drives keep working while a window is open,** because the window calls `HANDLE_IO`.
- **There are no windows in a firmware that [runs in RAM](firmware.md#firmware-in-ram).** Each selection takes effect at once there.
- **A core without warnings** leaves out the call of `WARN_PRE` in `OSM_SEL_PRE` together with the five lines behind it, which refuse the selection (up to the label `_OSM_PRE_GO`), its `#include` in `m2m-rom.asm`, the file `warning_windows.asm`, and the flag: delete `OPTM_FLAG_WARN_RAW` and set `OPTM_FLAGS` to 0. `warnings.asm` stays, because the Shell uses "Please wait" itself: [before it loads a cartridge or a ROM](drives.md#a-load-that-resets-the-machine), [before it mounts another disk image](drives.md#while-a-drive-holds-unsaved-data), and before F1 or F3 in the file browser changes the SD card. So the size of the screen also matters for a core that has a drive and no warning of its own.

## From a menu bit to the hardware

### Which vector to read

Read `qnice_osm_control_i` in logic that runs with the clock of QNICE, and `main_osm_control_i` in logic that runs with the clock of your core. The outputs of `mega65.vhd` whose names start with `qnice_`, for example `qnice_video_mode_o`, belong to the first kind. A switch needs one line:

```vhdl
qnice_zoom_crop_o          <= qnice_osm_control_i(C_MENU_HDMI_ZOOM);       -- 0 = no zoom/crop
```

For a choice you need a decoder, some lines of VHDL that turn several bits into one value. `mega65.vhd` has the function `selected_line` for this. One list names the lines of the choice, a second one says what each line means, and the function finds the position of the selected line in the first list. These are the HDMI modes with 50 Hz of the demo core:

```vhdl
constant C_HDMI_50_LINES : menu_lines_t := (C_MENU_HDMI_16_9_50, C_MENU_HDMI_4_3_50, C_MENU_HDMI_5_4_50);
constant C_HDMI_50_MODES : hdmi_modes_t(C_HDMI_50_LINES'range) := (
   C_VIDEO_HDMI_16_9_50, C_VIDEO_HDMI_4_3_50, C_VIDEO_HDMI_5_4_50);
signal   qnice_hdmi_50_line : natural range C_HDMI_50_LINES'range := 0;
```

```vhdl
-- in the process p_menu_qnice, which runs with qnice_clk_i
qnice_hdmi_50_line <= selected_line(qnice_osm_control_i, C_HDMI_50_LINES, qnice_hdmi_50_line);
```

`C_HDMI_50_MODES(qnice_hdmi_50_line)` is then the selected mode. `qnice_hdmi_50_line` is a register, and the next section says why. It starts with position 0, so the first line of the list has to be the one with `OPTM_G_STDSEL`: then the hardware has the right value also before the firmware has read the settings. A new mode is a new line in the menu and one more entry in both lists ([Adding a mode](video.md#adding-a-mode)).

**If a choice depends on a mother, make one list and one register for each group, and look at the mother first.** The modes with 60 Hz have the same three parts, `C_HDMI_60_LINES`, `C_HDMI_60_MODES` and `qnice_hdmi_60_line`. The bits of both lists are there all the time, also those of the list that the user does not see. So the process asks for "60 Hz" before it uses one of them (without the lines for [flicker-free](video.md#flicker-free-the-machine-follows-hdmi)):

```vhdl
if qnice_osm_control_i(C_MENU_HDMI_60HZ) = '1' then
   qnice_video_mode <= C_HDMI_60_MODES(qnice_hdmi_60_line);
elsif qnice_osm_control_i(C_MENU_SYNC_RAW) = '1' then
   qnice_video_mode <= video_mode_raw(C_HDMI_50_MODES(qnice_hdmi_50_line));
else
   qnice_video_mode <= C_HDMI_50_MODES(qnice_hdmi_50_line);
end if;
```

`video_mode_raw` gives the [raw mode](video.md#hdmi-follows-the-machine) for the same display. The three lines "Sync" depend on "50 Hz" as well, so "Sync: Raw" comes second.

The three VGA modes work like one of the two lists, with `C_VGA_LINES` and `C_VGA_MODES`. They are needed in both clock domains, so there are two registers: `qnice_vga_line` reads `qnice_osm_control_i`, and `main_vga_line` reads `main_osm_control_i`.

### The moment without a bit

In the menu, exactly one item of a choice is selected. In the hardware that is not always true. After a selection the Shell writes the state of all lines into the vector, one bit after the other, from index 0 to the end. In the small menu of this chapter, "PAL" is line 5 and "NTSC" is line 6:

```
 from PAL to NTSC                       from NTSC to PAL

 bit 5   --------________________       bit 5   ________----------------
 bit 6   ________________--------       bit 6   ----------------________
                 ^                                      ^
           no bit is set                         both bits are set
```

A decoder has to be built so that both moments do no harm. The volume shows what can go wrong. It is a choice of 21 lines from 100% to 0%. Imagine a decoder that says "100%, unless one of the other bits is set". The user goes from 10% to 5%: the bit of 10% is cleared, then the bit of 5% is set, and in between the machine plays at full volume. The entity of the template for the volume, `M2M/vhdl/audio_volume.vhd`, uses a register that changes only when it sees a bit:

```vhdl
if rising_edge(clk_i) then
   for i in volume_menu_i'low to volume_menu_i'high loop
      if volume_menu_i(i) = '1' then
         volume <= 20 - i;
      end if;
   end loop;
   -- a second loop does the same for the stereo mix
end if;
```

`volume_menu_i` has the bits of the 21 lines, and bit 0 is the line of 100%. So `volume` is a number from 20 (100%) to 0. While no bit is set, it keeps its value. While two bits are set, one is the old and one the new value, and both are harmless. [Audio](audio.md#the-menu-lines) shows how a core connects its menu lines and what becomes of the number.

So ask for every choice: what does my logic do for a short time without any bit, and with two? A chain of `when ... else` answers with its last value, the default. This is fine where a third value does no harm for some microseconds, for example a wrong color. The HDMI mode is no such case. Imagine such a chain with the default "720p 50 Hz", and a user who goes from "576p 50 Hz 4:3" to the line below it, "576p 50 Hz 5:4". The generator of the pixel clock follows at once: it is programmed for 720p and then again for 576p, although both 576p modes have the same clock.

The function `selected_line` takes care of both moments. It gets the old position as its last parameter, and returns it as long as not exactly one line is selected:

```vhdl
   for i in lines'range loop
      if control(lines(i)) = '1' then
         result := i;
         count  := count + 1;
      end if;
   end loop;
   if count = 1 then
      return result;
   end if;
   return current;
```

Use it for every choice of your own, with one register for each group and each clock domain. There are two exceptions in the demo core:

- **The bits go to the logic as they are, and this logic keeps the last value** while no bit is set. The nine sizes of the menu do this at `qnice_osm_cfg_scaling_o`, and the volume and the stereo mix at `audio_volume.vhd`.
- **A single bit decides between two values.** "50 Hz" or "60 Hz" is such a choice, and the process above only asks for the bit of "60 Hz". It is 0 or 1 at every moment, so there is no third value. The same holds for "Sync: Raw" and "Sync: Flicker-free", because each of them is asked alone.

Never build logic that needs exactly one bit, for example a `case` over the bits whose `others` branch resets something.

### Reading and changing a setting in the firmware

The firmware should not contain a line number, because the next menu line would make it wrong. `CORE/m2m-rom/make_rom.sh`, which builds the firmware, reads the constants out of the VHDL files and writes them as names into `osm_const.asm`:

| In the VHDL | In the firmware |
| --- | --- |
| `C_MENU_HDMI_ZOOM` in `mega65.vhd`: the index of a line | `OSM_HDMI_ZOOM` |
| `OPTM_G_Filter` in `config.vhd`: a group number | `OPTM_G_Filter` |
| `OPTM_FLAG_WARN_RAW` in `config.vhd`: the number of a [setting without a line](#settings-without-a-menu-line) | `OPTM_FLAG_WARN_RAW` |

For this the constants have to stand on a line of their own with a plain number, `constant C_MENU_HDMI_ZOOM : natural := 47;`. The build stops with a message if it cannot read one, or if there is no menu line or no group at all. The flags of a menu line, for example `OPTM_G_HELP`, get no name in the firmware. A line that only the firmware needs gets a `C_MENU_*` constant as well.

Three routines in `M2M/rom/tools.asm` work with these names. All take the index of the line in `R8`:

| Routine | What it does |
| --- | --- |
| `M2M$GET_SETTING` | returns the bit of the line in `R9` |
| `M2M$SET_SETTING` | writes `R9` (0 or 1) into this one bit. It does not know about groups and does not touch the menu |
| `M2M$FORCE_MENU` | writes the bit, sets or clears the mark in the menu, and in a choice it also deselects the old item |

While the menu is open, use `M2M$FORCE_MENU`. The menu has its own copy of the selection and writes it over all bits when the user selects the next line, so a change with `M2M$SET_SETTING` would be lost. In a choice it can only select, not deselect: one item has to stay. In `OSM_SEL_PRE` and `OSM_SEL_POST` (see [The callbacks around a selection](#the-callbacks-around-a-selection)) you can always call it, because the menu is open there, also when a [keyboard shortcut](#keyboard-shortcuts) has selected the line and the user does not see the menu. While the file browser is open, a call stops the Shell with the fatal error `menu.asm: OPTM_RUN is not running.`

While the menu is closed, for example in the action of a keyboard shortcut, use `M2M$SET_SETTING`. In a choice, set the new item first and clear the old one afterwards, so that the hardware never sees the moment without a bit. `M2M$FORCE_MENU` is the wrong routine here. It looks for the old item in the menu's own copy, and this copy is as old as the last opening of the menu. If your firmware has changed the choice since then, two items stay selected. Before the menu was opened for the first time, there is no copy at all. The Shell saves settings when the menu closes and compares with the state at its opening, so it does not notice this change. Call `SC$SAVE_LATER`: it saves the settings about three seconds after the last change.

**In the background, look at `OPTM_FOREGROUND` first.** The callback `HANDLE_CORE_IO` runs all the time, whatever is on the screen. The variable `OPTM_FOREGROUND` is 1 only while the menu is open and waits for a key, and only then this callback may call `M2M$FORCE_MENU`. Otherwise remember the change and do it in a later call: while the file browser is open, the Shell would stop, and while a help page is open, the mark of the line would be painted into the page. While the menu is closed (the variable `OPTM_STRUCT` is 0), you do not have to wait: use `M2M$SET_SETTING` as above. This also holds while the window for a [remembered file that does not come back](#what-happens-at-the-start) waits for the user. When a keyboard shortcut selects a line or a remembered file comes back, the Shell runs the menu without showing it. It reads all bits into the menu's own copy right before, and until this selection is done `OPTM_STRUCT` is not 0. A change with `M2M$SET_SETTING` in this short time can get lost, so do it later.

Call `M2M$FORCE_MENU` there only when the state has really changed. If other lines [depend on the item](#lines-that-depend-on-another-item), the menu draws its lines again before it takes the next key. An item of this kind that changes in every call of `HANDLE_CORE_IO` locks the menu: it never reads a key again.

### The callbacks around a selection

Two callbacks in `CORE/m2m-rom/m2m-rom.asm` run for each selection:

```
 the user presses Return on a line
          |
          v
 the menu changes the mark and its own copy of the selection
          |
          v
 OSM_SEL_PRE          the hardware still has the old state
          |
          +---- OSM_SEL_CANCEL ----> the menu takes the old state back,
          |                          and nothing else happens
          v
 the file browser or a help page, if the line has one
          |
          v
 the Shell writes the bits of all lines into the vector
          |
          v
 OSM_SEL_POST         the hardware has the new state
          |
          v
 the menu waits for the next key
```

Both callbacks get the same three values:

| Register | Content |
| --- | --- |
| `R8` | the group number of the line, 255 for "Close Menu" |
| `R9` | for a choice the selected item, counted from 0. For a switch 1 for "on" and 0 for "off". For a help page or an action always 1. For a line that mounts or loads, 1 if it was empty when the user selected it, and 0 if it had a file |
| `R10` | the key: Return (`OPTM_KEY_SELECT`) or Space (`OPTM_KEY_SELALT`). A [keyboard shortcut](#keyboard-shortcuts) that selects the line counts as Return |

Both return 0 in `R8` when all is well, and `OSM_SEL_PRE` can also [refuse the selection](#refusing-a-selection).

**For a line that mounts or loads, `R9` does not tell `OSM_SEL_POST` what has happened.** It has the state from before the file browser opened: it is 1 after Return on an empty drive, even if the user has left the browser without a file, and 0 after Return on a drive with an image, although the drive has one afterwards too. So read the bit of the line with `M2M$GET_SETTING`: it is 1 when the drive has an image or the file is loaded.

Use `OSM_SEL_PRE` to refuse or to correct a selection, because the hardware has not seen it yet. In this callback `M2M$GET_SETTING` still returns the old state. Use `OSM_SEL_POST` for what has to follow the new state, for example a reset of the machine after the user has selected another ROM.

The callbacks are not called when the user enters or leaves a submenu, and not when the user selects an item of a choice that is selected already. In both cases nothing changes. They are called for the line "Close Menu", but not when the user closes the menu with Help or Run/Stop.

## The settings file

The menu saves itself into a file on the SD card, the settings file. The sources call it the config file. Its path is the constant `CFG_FILE` in `config.vhd`, in the demo core `/m2m/m2m-demo-V1.0.cfg`, and saving is on while `SAVE_SETTINGS` is `true`.

The file has one byte per menu line, 1 for a selected line and 0 for all others, then one byte per flag of `OPTM_FLAGS`, and then 256 bytes for each [file that the core can remember](#files-that-the-core-remembers). For the demo core with its 114 lines, one flag and one file these are 371 bytes:

```
 byte 0                             114    115                           371
      +-----------------------------+------+-----------------------------+
      | menu lines, 0 or 1 each     | flag | path of the remembered file |
      | OPTM_SIZE                   |      | RMB_FILES x RMB_PATH_SIZE   |
      +-----------------------------+------+-----------------------------+
```

That is all: no header, no names, no version. So the bytes of one menu mean nothing in another one, even if both have the same number of lines.

For this reason the version belongs in the name. Then a new version of the core never reads the file of the old one. The version of the core stands in one place, the constant `CORE_VERSION` in `config.vhd`, and the name is built with it:

```vhdl
constant CORE_VERSION : string := "V1.0";
```

```vhdl
constant CFG_FILE          : string := "/m2m/m2m-demo-" & CORE_VERSION & ".cfg";
```

A release contains such a file, and its name is in `CORE/release.toml`. `make_release.py` compares the two names and stops if they differ, because the core would not find the file.

### Making the file

The FAT32 code of QNICE can overwrite the bytes of a file, but it cannot create a file or make it longer. So the file has to be on the card before the core starts, with exactly the right size. A script makes it:

```
M2M/tools/make_config.sh m2m-demo-V1.0.cfg auto
```

With `auto` the script calculates the size from the four constants `OPTM_SIZE`, `OPTM_FLAGS`, `RMB_FILES` and `RMB_PATH_SIZE` in `config.vhd`. It fills the file with the value `0xFF`, which tells the Shell that the file is new. The script works from every folder, and the first argument can be a path, also one on the SD card. The file has to be in the folder that `CFG_FILE` names, `/m2m` for the demo core. If you make it in the root of the repository or in `M2M/tools` first, git ignores it there, as long as its name ends with `.cfg`. `make_release.py` puts such a file into every release, see [Building](building.md).

Make a new file after each change of the number of lines, flags or remembered files. After a change that keeps the number, for example two lines that changed their places, the Shell cannot see that the old file is wrong. Then make a new one as well.

### When the Shell loads it

The Shell reads the file at its start, before the core leaves its reset. The last column is what it writes to the serial console (see [Debugging](debugging.md)):

| What it finds | What it does | Message |
| --- | --- | --- |
| `SAVE_SETTINGS` is `false` | default settings, never saves | `Remember settings: OFF` |
| no SD card | default settings, never saves | `Unable to mount SD card.` |
| no file with this name | default settings, never saves | `Config file not found:` |
| a file with another size | default settings, never saves | `Corrupt config file:` |
| a file whose first byte is `0xFF` | default settings, saves from now on | `New config file found:` |
| any other first byte, and a value among the lines and the flags that is not 0 or 1 | stops with a fatal error | `Corrupt: Illegal config value.` |
| a good file | takes the settings from it | `Using config file:` |

The default settings are the lines with `OPTM_G_STDSEL`. All flags are off then. "Never saves" means until the next start of the core.

### When the Shell saves it

The Shell saves when the user closes the menu, and only if a setting is different from the moment when the menu was opened, or if a [remembered file](#files-that-the-core-remembers) has changed. Two things can stop it:

- **A virtual drive has data that is not on the SD card yet.** The settings and the drive would use the same buffer. The console says `New settings cannot be saved because the core is currently saving to a disk image.` For a changed setting the Shell does not try again by itself, and the change gets into the file together with the next one. For a changed path of a remembered file it tries again every three seconds until the drive is done, and then it saves the settings as well.
- **The SD card with the settings file is gone.** The settings file is on the card that was active at the start, and on another card the Shell must not write to the same place. The MEGA65 has a slot in the bottom tray and one at the back, and the Shell works with one of them at a time. The active slot changes when somebody puts a card into the slot at the back or takes it out, and when the user chooses the other slot in the file browser with F1 or F3. The Shell also recognizes another card in the same slot, at the latest when it wants to save. It takes the card for gone, too, when the slot changes for a moment, when somebody touches a card while the Shell saves the settings, when the card fails, and when firmware of your core writes too late through the device handle of the settings file, which it should not use at all ([Drives and loading](drives.md#a-file-that-your-core-opens-itself) has the reasons). From then on it saves nothing until the next start, also when the first card is back. The console says `Reason: SD card changed.`

[Drives and loading](drives.md#when-the-sd-card-changes) explains how the Shell recognizes a card, and the one change that it does not notice.

Lines that mount a drive, load a file or [start an action](#lines-that-start-an-action) are always written as 0, and a 1 that the file has for such a line does not count. Otherwise the menu would show a disk at the next start that is not there, or do something that nobody has asked for. A disk that is to come back has its path in the third part of the file, as the next section shows.

## Files that the core remembers

On a real machine a disk stays in its drive until somebody takes it out. The core can do the same with the files that the user has picked in the menu: disk images, cartridges and ROMs. When the core starts again, the Shell mounts and loads them once more. The user decides about each of them with a switch in the menu. In the demo core this is "Remember Drive X".

Each file that can be remembered has a *slot*: a virtual drive, or a menu line that loads a file. The slot holds the complete path of the file, for example `/m2m/games/disk1.d64`, and the path is saved in the [settings file](#the-settings-file). Without a settings file on the SD card nothing is remembered.

### Giving the user such a switch

The machinery is in `M2M/rom/remember.asm`. Your core says what its slots are, in these places:

1. **The number of slots** is the constant `RMB_FILES` in `config.vhd`, 1 in the demo core. Do not delete the constant, and leave `RMB_PATH_SIZE` at 256. A core that remembers nothing sets `RMB_FILES` to 0, and the firmware contains no code for remembered files. Then delete the line "Remember Drive X" with `OPTM_G_Remember_X` and `C_MENU_REMEMBER_X`. `OPTM_SIZE` and the constants of all lines behind it become smaller by one. `OPTM_DY` stays in the demo core, because the line is in the main menu and the largest view is the submenu of the volume. The [settings file](#making-the-file) has to be made again. The example in `CORE/m2m-rom/remembered_files.asm` can stay, because with `RMB_FILES` at 0 only an empty `RMB_POST` is left of it. If your core never remembers a file, delete this file, its `#include` and the call of `RMB_POST` in `m2m-rom.asm`.
2. **Each slot gets a switch,** a normal line with `OPTM_G_SINGLESEL` and a group number of its own, and a constant `C_MENU_*` in `mega65.vhd`. Only the firmware uses its number.
3. **The callback `RMB_SLOT`** in `CORE/m2m-rom/remembered_files.asm` describes a slot. It gets the number of the slot in `R8`, counted from 0. The demo core has only one, so it does not look at the number. Here is its code, with the meaning of each register that it returns:

```
RMB_SLOT        XOR     R8, R8                  ; R8:  0 = virtual drive, 1 = cartridge or ROM
                XOR     R9, R9                  ; R9:  number of the drive, or of the cartridge or ROM
                MOVE    OSM_REMEMBER_X, R10     ; R10: menu line of the switch
                MOVE    1, R11                  ; R11: 1 = the device is there, 0 = not at the moment
                MOVE    1, R12                  ; R12: when its turn comes at the start: 1, 2 or 3
                RET
```

4. **The callback `RMB_SLOT_TEXT`** in the same file prints the words that name the file in the window for a file that does not come back.
5. **`OSM_SEL_POST` tells the Shell** when the user has used a switch: it calls `RMB$SWITCH` with the slot in `R8`, and 1 for "on" or 0 for "off" in `R9`. In the demo core the routine `RMB_POST` in `remembered_files.asm` does this.
6. **Each further slot costs 257 words of RAM.** Lower the second `HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm` by this number, and correct the calculation in the comment behind it. With two files it is 26751, and the comment is `; 28927 - 2176 = 26751`. If you forget the number and the RAM is too small, `make_rom.sh` stops, says how many words are missing and prints a line for `HEAP_SIZE` that fits, with its comment. The menu checker finds a comment that does not match.
7. **The settings file grows by 256 bytes for each slot,** so make a new one.

Two rules for the line that mounts the drive or loads the file: it has to be in the main menu and not in a submenu, and it must not be hidden while `R11` is 1. The Shell selects this line at the start without showing the menu, as a [keyboard shortcut](#keyboard-shortcuts) does. If it cannot find the line, a window says at every start that the file could not be used. So a core whose user can switch a drive off returns 0 in `R11` while the drive is off. The slot is then skipped without a message, and its path stays.

### What the core remembers, and what makes it forget

Only the user makes the core forget a file. A reset that takes the disk out of the drive does not, and neither does an SD card that is taken out:

| What happens | The path in the slot |
| --- | --- |
| a file is mounted or loaded, in the menu, with a shortcut, or with [Next disk](drives.md#next-disk-the-image-that-follows-with-one-key) | becomes the path of this file |
| Space on the menu line unmounts the drive or unloads the file | is empty |
| the user uses the switch while the drive is empty or nothing is loaded | is empty |
| the user switches it off while a file is there | stays, but the settings file gets an empty path as long as the switch is off |
| a reset empties the drive, or its SD card is gone; the MEGA65 is switched off | stays |

Two files cannot be remembered: one whose path has more than 255 characters (and what "Next disk" mounts after it), and one that was picked after the SD card with the settings file was gone, because the Shell does not save anything then. If the switch is on, a window says so, for the second reason only once per start.

### What happens at the start

The Shell brings the files back at the very end of its start, when the machine runs and the welcome screen is closed. It cannot do it earlier, because `vdrives.vhd` ignores a mount during a reset that empties the drives. So the machine sees the disk appear, as if the user had inserted it quickly. A slot is skipped if its switch is off, if its path is empty, or if `RMB_SLOT` returns 0 in `R11`.

**The order is `R12` of `RMB_SLOT`:** first all slots with 1, then those with 2, then those with 3. It matters if loading a cartridge or a ROM resets the machine, because the reset empties each drive that does not [keep its image](drives.md#a-drive-that-keeps-its-image-over-a-reset). Give the cartridge 1 and the drives 2.

The restore shows no [warning window](#warning-windows): the user has seen it when he loaded the file for the first time. If he holds Run/Stop at this moment, nothing is restored, and all paths stay. So a file that stops the core cannot lock him out.

If a file does not come back, a window names its path and the reason, and the user chooses:

| Answer | What it does |
| --- | --- |
| Try again | tries the same file once more |
| Select another file | opens the file browser |
| Not now (ask again at the next start) | goes on without the file. Run/Stop means the same |
| Forget this file | empties the slot. The switch stays on |

If the reason is an error of the SD card, the Shell mounts the card again before the window opens, because the controller ignores every command after an error. If this fails, too, "Try again" mounts it once more. It is also the right answer if somebody has [touched a card](drives.md#when-the-sd-card-changes) while the core was looking at the file: then the core may have refused a good file because of wrong bytes. A drive that was saving at this moment loses nothing: [its image is written once more](drives.md#following-a-write-the-write-back-cache).

This window has the size of a warning window, so it needs a screen of 45 by 33 characters, too. In a firmware that [runs in RAM](firmware.md#firmware-in-ram) nothing is remembered, and the paths in the settings file stay as they are.

## Welcome and help pages

The Shell can show full pages of text: a welcome screen at the start, and help topics that the user opens with a menu line. Both are strings in the first part of `config.vhd`. The array `WHS` (welcome and help screens) says which pages belong together:

```
 WHS(0)   the welcome screen
 WHS(1)   the topic of the first menu line with OPTM_G_HELP
 WHS(2)   the topic of the second one, and so on
```

The array has at most 16 entries, so a menu can have up to 15 help lines. A topic can have up to 256 pages. Cursor left and right turn them, Space or Run/Stop closes them.

A new page needs four steps, all in `config.vhd`. For a page of the demo core they look like this:

```vhdl
-- 1. the text
constant HELP_3 : string :=
   "\n Demo Core for MEGA65 ============= 3 of 3\n\n" &
   " VGA: Which mode fits your display?\n\n" &
   -- ...
   " Cursor left: Back\n" &
   " Press Space to close the help screen.";

-- 2. all texts in one long string
constant WHS_DATA : string := SCR_WELCOME & HELP_1 & HELP_2 & HELP_3;

-- 3. where the page starts in this string
constant HELP_3_START      : natural := HELP_2_START + HELP_2'length;
```

The fourth step is the entry in `WHS`: the number of pages of the topic, their starts and their lengths. `WHS_RECORDS` is the number of topics including the welcome screen, and `WHS_MAX_PAGES` the largest number of pages in a topic. Entries with fewer pages are filled up with zeros. If you have no welcome screen, set `WELCOME_ACTIVE` to `false` and keep the first entry, filled with zeros, because the help lines count from `WHS(1)`.

Then the menu needs a line for the topic, for example `" About & Help\n"` with a group number of its own and `OPTM_G_HELP`.

Rules for the text:

- `\n` is written as in the menu, with a small `n`, and counts as two characters. A page can have 4,094 characters.
- The Shell does not wrap lines. A page fills the whole screen, so a line has room for `VGA_DX / 16 - 2` characters, 43 in the demo core and 30 in the Game Boy core. It has `VGA_DY / 16 - 2` lines, 34 in the demo core. [The menu checker](#the-menu-checker) finds a page that is too large.
- The first line that contains two equals signs in a row is the title of the page. The Shell shows this line in the color of the headlines, also on the welcome screen. The demo core fills its titles up with these signs and writes the number of the page behind them, as in the example above. Do not underline a headline with a line of equals signs: that line would be the title.
- Write the version of the core into a page with the constant `CORE_VERSION`, not as a fixed text. Otherwise one of the two is wrong some day. The demo core does it on the welcome screen and on its first help page: `" Version " & CORE_VERSION & "\n" &`.

`WELCOME_AT_RESET` says whether the welcome screen comes back after a long press of the reset button, which restarts the Shell, or only when the MEGA65 is switched on.

## Keyboard shortcuts

While the menu is closed, the keys F9 to F14 can do what a menu line does, without showing the menu. The keyboard has three keys for this: F10, F12 and F14 are F9, F11 and F13 together with Shift. What each of the six does is a decision of your core. The Shell calls the callback `SC_KEY` in `CORE/m2m-rom/shortcut_keys.asm` with the number of the key in `R8`, 0 for F9 to 5 for F14. The file has a table with one action per key, and `SC_KEY` jumps to the right one. This is the table of the demo core with the action of F9:

```
SC_KEY_ACTIONS  .DW     _SCK_MOUNT_X            ; F9
                .DW     _SCK_NEXT_X             ; F10
                .DW     _SCK_ZOOM               ; F11
                .DW     _SCK_NONE               ; F12
                .DW     _SCK_VOL_DOWN           ; F13
                .DW     _SCK_VOL_UP             ; F14

_SCK_MOUNT_X    MOVE    OPTM_G_Drive_X, R8      ; same as Return on this line
                RSUB    SC$PRESS, 1
                RBRA    _SCK_NONE, 1
```

F9 opens the file browser for "Drive X". F10 mounts the [next disk image](drives.md#next-disk-the-image-that-follows-with-one-key) of the same folder, for games that come on several disks. If the drive is empty or the SD card was changed, F10 opens the file browser instead. F11 switches "Zoom-in". F13 makes the volume one step of 5% lower and F14 one step higher. F12 does nothing.

An action works in one of three ways:

- **It selects a menu line.** `SC$PRESS` gets a group number in `R8` and selects the first line of this group with the real menu engine, but invisibly. So the callbacks, the file browser, a help page and the saving work as if the user had pressed Return in the menu. The line has to be in the main menu. If it is in a submenu, or hidden at this moment, nothing happens and `R8` comes back as 0 instead of 1. The same answer comes when the core refuses the selection. In a choice the first line is always the same item, so for a choice the second way is the better one.
- **It changes a setting.** Read it with `M2M$GET_SETTING`, write it with `M2M$SET_SETTING` and call `SC$SAVE_LATER`, as [Reading and changing a setting in the firmware](#reading-and-changing-a-setting-in-the-firmware) shows. F11, F13 and F14 do this. `SC_VOLUME`, the routine for the last two, is the example for a choice: it selects the new line first and takes the old one back afterwards. This way works for a line in a submenu as well, but no callback runs. If a drive has data that is not on the SD card yet, `SC$SAVE_LATER` tries again every three seconds until the settings are saved.
- **It runs a routine that needs the menu but has no line in it.** `SC$SESSION` gets the address of the routine in `R8` and a value for it in `R9`, and runs it while the menu is open but invisible. F10 does this: mounting works with the data of the menu, for example with the mark of the line "Drive X", and the Shell puts this data together when the menu opens.

The user does not see the menu, so say what happened. `SC$TOAST` shows one line of text at the bottom of the screen for a second while the machine goes on, and `SC$TOAST2` puts two strings into this line, for example `HDMI zoom-in: ` and `on`. The line has room for `VGA_DX / 16 - 4` characters, 41 in the demo core, but never for more than 47. The Shell cuts off the rest. Both routines copy their texts, so these texts must not stand between the markers of [the string ROM](firmware.md#the-string-rom).

`SC_KEY` returns with the carry flag at 0. With 1 the Shell runs the action again for as long as the user holds the key, first after half a second and then every 0.15 seconds. This is right for the volume (F13 and F14) and wrong for a switch.

If your core lets the user open the menu with F9, F11 or F13, give this key no action, neither in its own row of the table nor in the row with Shift (F9 and F10, for example). The menu key works with Shift as well, and while the menu is closed it opens the menu, so the user could never reach the action. And your machine sees these keys too. If its software uses them, or if Shift does something there, hide them in `CORE/vhdl/keyboard.vhd`: [Inputs](inputs.md#the-keys-that-the-shell-uses) shows how.

## Adding a line, step by step

The example is a new switch "Fast loader" in the demo menu, behind "Audio improvements".

1. **Write the text.** Add `" Fast loader\n"` to `OPTM_ITEMS` in `CORE/vhdl/config.vhd`.
2. **Give it a group number.** Add a constant with the next free number: `constant OPTM_G_Fast : integer := 23;`.
3. **Write its meaning** at the same place in `OPTM_GROUPS`: `OPTM_G_Fast + OPTM_G_SINGLESEL,`. Add `+ OPTM_G_STDSEL` if it is on by default.
4. **Increase `OPTM_SIZE`** by one, and `OPTM_DY` if the largest view grew. Here it did not: the new line is in the main menu, and the largest view of the demo core is the submenu of the volume.
5. **Move the constants.** In `CORE/vhdl/mega65.vhd`, every `C_MENU_*` behind the new line grows by one. Add the new one: the line behind "Audio improvements" (95) has the index 96, so it is `constant C_MENU_FAST_LOADER : natural := 96;   -- menu: "Fast loader"`, and `C_MENU_DVI` becomes 97. A block of lines is a `subtype` with two numbers, and both grow: `C_MENU_OSM_SCALING` becomes `109 downto 101`.
6. **Use the bit.** Read `main_osm_control_i(C_MENU_FAST_LOADER)` or `qnice_osm_control_i(C_MENU_FAST_LOADER)` where the feature is. For a choice, use the function `selected_line`, because of [the moment without a bit](#the-moment-without-a-bit).
7. **Run the menu checker,** `python3 M2M/tools/check_menu.py`, and the suites of [How to test a change](#how-to-test-a-change). The checker also names a constant that you have forgotten in step 5, if its comment has the text of the line. It cannot see the number of an item inside its group, which `OSM_SEL_PRE` and `OSM_SEL_POST` get in `R9` and which `OPTM_DEP` names. A new item in front of others moves this number, so correct these places by hand.
8. **Tell the suite `menu-wiring` what the line does.** It fails at a constant `C_MENU_*` whose line it does not know. Its tables are at the top of `CORE/vhdl/tests/menu_wiring/test_menu_wiring.py`: `MEANING` for the lines of a choice, `SWITCHES` for a switch, and `ACTIONS` for a line that starts something. An entry of `SWITCHES` has the text of the line, the name of a signal, and its value while the line is off and while it is on. The names are the ones that the process `p_watch` in `tb_menu_wiring.vhd`, next to the script, prints. Most of them are ports of `MEGA65_Core`. "Fast loader" works inside of the machine, so add its signal there, as `ball` and `paddle` do it for two signals of `main.vhd`. The entry is then `("Fast loader", "fast", "0", "1")`. A line that only the firmware uses needs no entry, but `(firmware)` in the comment of its constant.
9. **Make a new settings file,** and give the core a new version before you hand it to other people.

## What finds a mistake

`OPTM_ITEMS`, `OPTM_GROUPS` and the constants `C_MENU_*` have to agree, and the compiler compares only one thing: the number of entries in `OPTM_GROUPS` with `OPTM_SIZE`. For everything else there are a checker that you run, the Shell when it starts, and you.

### The menu checker

The menu checker is a script. Start it in the root of the repository:

```
python3 M2M/tools/check_menu.py
```

It reads `config.vhd`, `globals.vhd` and `mega65.vhd` in `CORE/vhdl/`, `CORE/m2m-rom/m2m-rom.asm` and `M2M/rom/menu.asm`, and compares them. It needs no build and answers in less than a second, so run it after every change of the menu. First it prints the sizes of the menu, for [the small menu](#a-small-menu-complete) of this chapter these:

```
   12 bytes: the settings file, 12 for the lines
    6 lines: the highest view, the main menu. OPTM_DY is 6
    2 constants C_MENU_*: 2 fit to the text in their comment
  158 words: the menu with 12 lines and 88 characters
   25 words: 1 texts for the lines with %s
 2176 words: MENU_HEAP_SIZE, 1993 are free
 4992 words: HEAP_SIZE, 7168 together with MENU_HEAP_SIZE
27008 words: HEAP_SIZE, 29184 together with MENU_HEAP_SIZE
```

Then come lines with `note:`, which are worth a look, and lines with `error:`, which are mistakes. The last line is `RESULT: PASS` or `RESULT: FAIL` with the number of mistakes. With the option `--list` the script also prints every line of the menu with its index, its kind and its group. It finds:

- a different number of lines in `OPTM_ITEMS`, `OPTM_GROUPS` and `OPTM_SIZE`,
- a line that can be selected and has no leading space, a line that is wider than `OPTM_DX`, a `%s` in a kind of line where nothing replaces it, and a second `%s` in a line,
- submenus that are not balanced, a menu without exactly one `OPTM_G_START`, and flags that do not fit together,
- a choice without exactly one default, and a default that is hidden when the core starts while other items of the same choice are visible,
- a group number outside of 1 to 254, two groups that have the same number by accident, and a line that mounts, loads, opens a help page or starts an action and shares its number,
- wrong dependencies, also two mothers that depend on each other,
- an `OPTM_DY` that is smaller than the largest view, in every combination of the mothers, and a window that is larger than the screen,
- more or fewer lines for drives and files than `C_VDNUM` and `C_CRTROMS_MAN_NUM` in `globals.vhd` say, a help line without a page, and a page that does not fit onto the screen,
- a `C_MENU_*` constant that points to the wrong line,
- a [setting without a menu line](#settings-without-a-menu-line) (`OPTM_FLAG_*`) whose number is there twice or is not below `OPTM_FLAGS`,
- too little memory for the menu (`MENU_HEAP_SIZE`), and a `HEAP_SIZE` that does not match it or the calculation in its comment,
- a menu for the [filters of HDMI](video.md#the-filters) that has no effect, because `ASCAL_USAGE` in `config.vhd` is not 1.

The constants are the reason why the checker exists. A wrong constant is the most frequent mistake with menus, and neither the compiler nor the Shell can see it. The script can only see it if it knows which line you mean. So write the text of the line behind each constant, without its leading space. There are three forms:

```vhdl
constant C_MENU_HDMI_ZOOM         : natural :=  47;   -- menu: "Zoom-in"
constant C_MENU_VOLUME_100        : natural :=  67;   -- menu: "Volume: %s" > "100%"  (firmware)
subtype  C_MENU_VOLUME            is natural range  87 downto 67;     -- menu: "Volume: %s" > "0%" .. "100%"
```

The second form is for a text that is in the menu several times, as "100%", which is also a size of the menu: in front of it stands the headline above the line, or the line that opens the submenu, as it is written in `OPTM_ITEMS`. The third one is for a block of lines, with the texts of its two ends in the order of the numbers. Other words can follow behind the text. `(firmware)` says that `mega65.vhd` does not use the constant itself. When a new line moves the others, the script names each constant that has to change, and its new number:

```
error: C_MENU_FLIP_JOYS: 8 is "Back", but the comment says "Flip joysticks". This is line 9
```

What the script cannot check it says in a note: a constant without such a comment, and a comment that fits to several lines. The note then shows the comment that is clear. Only two lines with the same text below the same headline cannot be told apart, so change one of the texts.

A note is easy to overlook. With the option `--strict` a constant that nobody checks is a mistake, and so is a menu with settings and without any constant `C_MENU_*`. The suite `menu-rules` runs the script for your menu with this option, so the gate, the run of all quick suites (`python3 run_tests.py gate`), stops at each of these mistakes.

### The checks of the Shell

When the core starts, the Shell looks at the menu and stops with a message on the screen if something is wrong. It also writes the message to the serial console. The menu checker finds nearly all of these mistakes earlier. You can see the messages without a MEGA65: the suite `sim-boot` starts the Shell with your menu in a [simulation](testing.md#the-whole-shell-in-a-simulation), and it fails with the message of the Shell.

| Message | What is wrong |
| --- | --- |
| `Illegal menu size (OPTM_SIZE)` | `OPTM_SIZE` is 0 or larger than 512 minus `OPTM_FLAGS` |
| `No start menu item tag` | no line has `OPTM_G_START` |
| `OPTM_G_START must be on a menu item that is visible in the main menu` | the start line is inside a submenu |
| `The submenus in OPTM_GROUPS are not balanced` | a line that opens or closes a submenu is missing or too many |
| `An OPTM_DEP() refers to a mother group that does not exist` | wrong group number in `OPTM_DEP` |
| `An OPTM_DEP() item index is out of range for its mother group` | the mother has fewer items |
| `The items of one menu group must all have an OPTM_DEP() with the same mother group` | one line of the group has another mother or none |
| `An OPTM_DEP() must not refer to the group of its own menu item` | a line depends on itself |
| `OPTM_DEP() is not allowed on a submenu, close or help item` | see the rules of dependent lines |
| `The main menu or a submenu has more lines than OPTM_DY` | a view is too high |
| `The menu window is wider than the screen` and `The menu window is higher than the screen` | `OPTM_DX` or `OPTM_DY` is too large for `VGA_DX` and `VGA_DY`. The error code is the largest valid value |

If the message ends with `Item index = error code.`, the error code is the index of the wrong line. All error codes are hexadecimal.

Some mistakes show only when the menu is opened or drawn, or when a line is selected. The suite `shell-session` starts the complete firmware with your menu in the emulator and opens the menu once. A scenario of the simulation can go further:

| Message | What is wrong |
| --- | --- |
| `Heap corruption: Hint: MENU_HEAP_SIZE` or `OPTM_HEAP_SIZE` | the menu needs more memory, see [Things that break easily](#things-that-break-easily) |
| `Each line in OPTM_ITEMS needs to be terminated by a newline character` | `OPTM_ITEMS` has fewer lines than `OPTM_SIZE` |
| `No selected menu group item found within submenu` | a `%s` in the line of a submenu that has no choice, or a choice without a default |
| `More menu items have the attribute OPTM_G_MOUNT_DRV than there are virtual drives` | a mount line too many, or `C_VDNUM` is too small |
| `The active menu level contains more visible items` | a view is too high, and the check at the start has let it pass. This check subtracts the number of dependent lines that are always hidden in the whole menu from the height of the largest view, so in a menu with dependent lines it can count too few |
| `Warning window: The screen is too small.` | the picture of the core has fewer than 45 by 33 characters, see [Warning windows](#warning-windows) |

### What only you can find

- **A decoder that does the wrong thing.** The checker knows that a constant points to the right line. It does not know what your VHDL does with the bit. The suite `menu-wiring` knows it, but only for the lines that you write into its tables ([How to test a change](#how-to-test-a-change)).
- **A selected item that becomes hidden** when the user changes the mother.
- **A settings file of an old menu that has the same number of lines.**

So go through the menu once on the MEGA65 after a change: select every new line, look at what the core does, close the menu, switch off and on, and see that the setting is still there.

## Things that break easily

- **A new line moves the bits of all lines behind it.** Change `OPTM_ITEMS`, `OPTM_GROUPS`, `OPTM_SIZE` and the constants `C_MENU_*` in the same step, because a constant that was forgotten reads the bit of a neighbor. [The menu checker](#the-menu-checker) sees this if the constant has the text of its line in a comment, and the suite `menu-wiring` if the line is in its tables.
- **`OPTM_SIZE` is the number of lines and the number of groups.** With too few lines the Shell stops when the menu opens. With too many, there is no message: from the extra line on, each text gets the meaning that belongs to the next text, and the last one is missing in the menu. The menu checker compares the three numbers.
- **A decoder must survive a moment without a bit and with two bits.** The Shell writes the bits one after the other, and a default like "full volume" is heard. The function `selected_line` keeps the old value in these moments.
- **Do not use `M2M$SET_SETTING` while the menu is open.** The next selection writes the menu's own copy over it. Use `M2M$FORCE_MENU`.
- **Do not use `M2M$FORCE_MENU` while the file browser is open or the menu is closed.** With the file browser open, the Shell stops with a fatal error. With the menu closed, a choice can end up with two selected items. A job in `HANDLE_CORE_IO` calls it only while `OPTM_FOREGROUND` is 1, and only when something has changed.
- **Hiding a line never changes a selection.** If a choice loses its selected item, select another one in `OSM_SEL_POST`.
- **The memory of the menu grows with the menu.** Each line needs 4 words and its text. Each submenu and each load line needs a buffer that is as wide as the window with its frame, and each mount line needs two. All of this has to fit into `MENU_HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm`, which is 2,176 words in the template. The menu of the demo core takes 2,035 of them. The Shell stops with `Heap corruption` when it does not fit. The menu checker does this calculation for your menu ([The firmware](firmware.md#the-menu-heap)). If you make `MENU_HEAP_SIZE` larger, make both `HEAP_SIZE` constants below it smaller by the same amount: the file browser loses these words. Correct the calculation in the comment behind each of the two as well, because the menu checker compares it with both sizes. The second constant, in the `#else` branch, is the one of the normal build: with 3,000 words for the menu it is 26184, and its comment is `; 29184 - 3000 = 26184`. The C64 core sets `MENU_HEAP_SIZE` to 5,824 for its 339 lines, the Amiga core to 2,336 for 148. When the menu opens for the first time, the serial console shows how much is left (`Free menu heap space`, `Free OPTM heap space`).
- **The open menu keeps one word per line on the stack, and a second one while it is drawn.** With some hundred lines this is a large part of the stack. With the sizes of the template, a menu can have up to 137 lines. Neither the menu checker nor the Shell warns you about more, only the suite `stack-room`, which calculates whether there is room. [The firmware](firmware.md#the-general-stack) says what to change for more.
- **A mount line that moves into a submenu is out of reach for the remembered files.** The restore at the start finds only visible lines of the main menu, and the user gets a window at every start.
- **A changed menu needs a new settings file.** With the old one the core starts with the default settings and saves nothing, and only the serial console says why.
- **The part of `config.vhd` below "DO NOT TOUCH ANYTHING BELOW THIS LINE" belongs to the Shell.** It hands your lists to the firmware in a fixed format. A change there needs the same change in `M2M/rom/`.

## How to test a change

Run the menu checker first, `python3 M2M/tools/check_menu.py`. Then run the suites that fit your change, from the root of the repository. Most of them take a few seconds, `menu-start` and `optm-deps` about ten. These suites build the complete firmware and take 15 to 50 seconds each: `demo-menu`, `stack-room`, `shell-session`, `select-cancel`, `select-post`, `menu-action`, `menu-shared`, `menu-close`, `help-titles`, `settings-file` and `strrom`. `make-rom`, `warnings`, `load-wait` and `remember` build it as well and take one to two minutes. `menu-bits` and `sim-boot` take about a minute each, because they run on a simulated QNICE. In the group `long`, `sd-guard` takes about eleven minutes, `remember-full` about six and `menu-key` less than one. The other suites with `sim-` in front of their names belong to the group `long` and take between one and eight minutes each. The four that this table names take three to six.

| You changed | Run |
| --- | --- |
| the menu in `config.vhd` | `python3 run_tests.py menu-rules menu-wiring demo-menu core-vhdl config-menu stack-room make-rom shell-session sim-boot`, and a scenario for your menu |
| a `C_MENU_*` constant or a group number | `python3 run_tests.py menu-rules menu-wiring make-rom core-vhdl`, and a scenario for your menu, which compares the constant with its line |
| what `mega65.vhd` makes of a bit: a decoder, its lists, a switch | `python3 run_tests.py menu-wiring core-vhdl` |
| the lower part of `config.vhd` | `python3 run_tests.py config-menu` |
| `M2M/rom/menu.asm`, `menu_struct.asm` or `optm_deps.asm` | `python3 run_tests.py menu-struct menu-nav menu-size menu-start help-menu optm-deps optm-live shortcuts demo-menu`, then `sim-menu` |
| `M2M/rom/options.asm` | `python3 run_tests.py menu-start help-menu menu-keys menu-update menu-bits drive-lines rosm-save shortcuts select-cancel select-post menu-action menu-shared menu-close settings-file remember demo-menu`, then `menu-key sim-menu sim-settings`, and `sd-guard` after a change of `ROSM_SAVE`, which saves the settings: another card must not get them, and the Shell must not stop. `remember` is there for the settings file: somebody touches the SD card while the Shell reads it |
| `M2M/rom/shortcuts.asm`, or `HANDLE_HELP` in `M2M/rom/whs.asm` | `python3 run_tests.py shortcuts main-loop`, then `sim-shortcuts` |
| `WHS_SHOW_PAGES` or `_WHS_TITLE` in `M2M/rom/whs.asm`, which show a page and color its title | `python3 run_tests.py help-titles` |
| the keys in `CORE/m2m-rom/shortcut_keys.asm` | `python3 run_tests.py shortcut-actions demo-menu`. These suites name what the keys of the demo core do, so change them together with your keys. The same holds for `sim-shortcuts` |
| `SUBMENU_SUMMARY`, `PREP_LOAD_IMAGE`, `HANDLE_CORE_IO` or the table `HDMI_FILTERS` in `CORE/m2m-rom/m2m-rom.asm` | `python3 run_tests.py demo-menu bank-depth stack-room` |
| `M2M$GET_SETTING` or `M2M$SET_SETTING` in `M2M/rom/tools.asm` | `python3 run_tests.py menu-bits settings-file` |
| the flags (`OPTM_FLAGS`) | `python3 run_tests.py menu-rules make-rom settings-file` |
| `M2M/tools/make_config.sh` | `python3 run_tests.py make-config settings-file` |
| `M2M/tools/check_menu.py` | `python3 run_tests.py check-menu menu-rules` |
| `M2M$FORCE_MENU` in `M2M/rom/tools.asm` | `python3 run_tests.py help-menu` |
| a call that goes deeper than before | `python3 run_tests.py bank-depth` |
| the vector of the menu bits in `M2M/vhdl/QNICE/qnice.vhd` | `python3 run_tests.py menu-bits` |
| `M2M/rom/remember.asm`, a call of one of its routines, or `CORE/m2m-rom/remembered_files.asm` | `python3 run_tests.py remember remember-full shell-session settings-file next-disk mounting make-rom bank-depth strrom`, then `sim-remembered` |
| `M2M/rom/warnings.asm`, or `CORE/m2m-rom/warning_windows.asm` | `python3 run_tests.py warnings load-wait strrom bank-depth demo-menu`, then `sim-settings`, which opens the window of the demo core |

`python3 run_tests.py gate` runs all of them except the ones of the group `long`, together with the rest. [Testing](testing.md) explains the suites and how to write one.

Most suites test the menu engine with small menus of their own. `help-menu` opens such a menu, presses keys, and compares the complete window with the expected one after each key. `demo-menu` does this with the menu of the demo core and the complete firmware in the emulator: it selects every line at least once, answers the windows, loads the two ROMs, mounts disk images, uses the shortcuts, and starts again to see whether all settings are back. After each step it compares the picture and all bits with what `OPTM_ITEMS` and `OPTM_GROUPS` say. The walk names the lines of the demo core, so with a menu of your own you write it again in `CORE/tests/demo_menu/demo_menu_test.py`, or you delete the folder `CORE/tests/demo_menu/`. `shell-session` only opens and closes the menu, and it takes every menu as it is. The suites with `sim-` in front of their names do more with it, on the simulated hardware: `sim-boot` starts the Shell, `sim-menu` opens the menu of the demo core, selects some lines and looks at their bits, and `sim-settings` saves the settings and starts again. They know only the lines that their scripts name. So write a scenario for the lines of your own menu, as [Testing](testing.md#the-whole-shell-in-a-simulation) shows.

`menu-wiring` begins where these suites end, at the bits. It runs the complete `MEGA65_Core`, goes from each line of a choice to each other line in both orders in which the firmware writes the bits, and compares the ports with the text of the line, also in the moments in between. A line that also changes something else is a mistake. For HDMI it tries every combination of the frequency, the two lists of modes and "Sync", and it looks at the size and the shape of the picture in each mode with each size of "Zoom-in". At its end it resets the core with each combination of the three lines "Unmount X on reset" to "Unmount Z on reset", and exactly the drives whose line is on have to lose their image, after a hard reset all of them. It takes about ten seconds and needs nvc. The test knows the texts of the demo menu, so write the lines of your menu into the tables at its top: `MEANING`, `WHILE` (lines that count only while another one is selected), `HDMI`, `SWITCHES` and `ACTIONS`, and the size of your picture into `WHOLE` and `ZOOMED`. It stops at a line of a known choice, and at a constant `C_MENU_*`, that it does not know.

What is left for the MEGA65: the menu has the right size on HDMI and on VGA, every line does what its text says, the settings survive switching off and on, and the core behaves while the menu is open.

## Where to read next

- [The firmware](firmware.md): the Shell around the menu, all callbacks, the memory of QNICE
- [Drives and loading](drives.md): what happens behind a line that mounts or loads
- [Video](video.md): how the menu is drawn over the picture, and its sizes
- [Inputs](inputs.md): the key that opens the menu, and the keyboard while it is open
- `CORE/vhdl/config.vhd`: the menu of the demo core, with a comment at each constant
- `M2M/rom/options.asm`: what the Shell does with the menu, from the settings file to the callbacks
- `M2M/rom/menu.asm`, `menu_struct.asm` and `optm_deps.asm`: the engine that draws the lines and moves the cursor
