# Find mistakes in the menu before a build

- Kind: tool
- Area: menu
- Size: S

## What you get

The menu of a core consists of parts that have to fit together: the texts and the groups in `config.vhd`, the numbers of drives and ROMs and the size of the screen in `globals.vhd`, the constants `C_MENU_*` in `mega65.vhd`, and `MENU_HEAP_SIZE` in `m2m-rom.asm`. Vivado checks only one of the numbers. Some mistakes stop the Shell on the machine, some appear only when the user opens the menu, and some nobody reports: a wrong `C_MENU_*` constant makes a menu line switch something else.

`check_menu.py` reads these files and finds the mistakes in less than a second. It looks at

- the number and the form of the lines, the length of the text, the sum of lines and flags
- the submenus, the start line and the flags of each line, a submenu with `%s` that has no choice whose item the Shell could show, and a second `%s` in a line
- the menu groups: their numbers, exactly one default item in each choice, and a group of its own for each line that mounts, loads, opens a help page or starts an action
- the lines that depend on others, circles of them, and a default item that the user cannot see
- the height of each view and the window on the screen
- the number of lines for drives and ROMs against `C_VDNUM` and `C_CRTROMS_MAN_NUM`, and the help lines against `WHS`
- the pages of the welcome screen and of the help, which have to fit into their window
- each `C_MENU_*` constant against the text of its line
- `ASCAL_USAGE`, which has to be 1 for a menu of the HDMI filters
- the memory of the menu

It also prints the sizes that you need when you change a menu: the size of the settings file, the highest view, and the words of `MENU_HEAP_SIZE` that are in use. `--list` prints all lines with their numbers.

## Who needs it

Every core with a menu.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/tools/check_menu.py tools/check_osm_menu.py
```

You have it if the first file exists. AExp has its predecessor, the second file, which knows the menu of the Amiga core only.

## Files

- `M2M/tools/check_menu.py`
- `M2M/tools/tests/check_menu_test.py`
- `M2M/tools/tests/suite.json`: the entries `menu-rules` and `check-menu`
- `CORE/vhdl/mega65.vhd`: the comments behind the constants `C_MENU_*`

## How to take it over

1. Copy the script and its test, and add the two entries to your `suite.json`. Without the test runner, start the script by hand or in your build: it ends with status 1 if it finds a mistake.
2. Run `python3 M2M/tools/check_menu.py`. It works with an older `config.vhd` as well: a menu without `OPTM_FLAGS`, `RMB_FILES` or `OPTM_G_ACTION` just does not have them. The calculation of the memory is the one of the Shell of the template. In a Shell without `fix-saving-text.md`, a drive needs one text less.
3. Write the text of the line behind each constant in `mega65.vhd`. Without it the script cannot know which line you mean, and a note names the constants that nobody checks:

```vhdl
constant C_MENU_HDMI_ZOOM  : natural := 47;   -- menu: "Zoom-in"
constant C_MENU_VOLUME_100 : natural := 67;   -- menu: "Volume: %s" > "100%"
subtype  C_MENU_VOLUME is natural range 87 downto 67;   -- menu: "Volume: %s" > "0%" .. "100%"
```

   With `--strict` such a constant is an error, and so is a menu with settings and without any constant. The suite `menu-rules` uses this option, because the test runner does not show the notes of a suite that passes.

   The second form is for a text that is there more than once: the label of the submenu or the headline above the line stands in front of it. If it is missing, a note says so, with `--strict` an error. Two lines with the same text below the same headline cannot be told apart, and the note says this as well. With `--strict` this is an error, too, so change one of the two texts. The number has to be a decimal number in the line of the constant. When you add a menu line, the script names each constant that has to change, and its new number.

## Test

`python3 run_tests.py menu-rules check-menu`. The first one checks the menu of your core. The second one feeds the script with small menus, each with one mistake, and expects the right message.

## Origin

AExp, `tools/check_osm_menu.py` (`32fa120`, `e58adae`) by sy2002. For the template it learned nested submenus, 512 lines, and to take the drives, the ROMs, the screen and the meaning of the constants from the core.
