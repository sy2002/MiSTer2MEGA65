#!/usr/bin/env python3
"""check_menu.py finds each kind of mistake in the menu of a small core.

The core below has one line of each kind. Every case changes one place and names
the message that has to come, or none if the change is right. A message that
begins with "note: " must not be an error. The flags of the
menu lines come from CORE/vhdl/config.vhd, so the test also notices when the
format between config.vhd and the Shell changes and check_menu.py does not.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.dont_write_bytecode = True

from check_menu import FLAG_NAMES, ROOT, Check, SourceError  # noqa: E402

CONFIG = r'''
constant CORE_VERSION : string := "V1";
constant BAR          : string := character'val(196) & character'val(196);
constant SCR_WELCOME  : string := "Core " & CORE_VERSION & "\n" & BAR & "\n";
constant HELP_1       : string := "\n Keys 1/2\n; -- "" no comment\n";
constant HELP_2       : string := "\n Keys 2/2\n";
constant WHS_DATA     : string := SCR_WELCOME & HELP_1 & HELP_2;
constant HELP_1_START : natural := SCR_WELCOME'length;
constant HELP_2_START : natural := HELP_1_START + HELP_1'length;
constant WHS : WHS_RECORD_ARRAY_TYPE := (
   (page_count => 1, page_start => (0, 0), page_length => (SCR_WELCOME'length, 0)),
   (page_count => 2, page_start => (HELP_1_START, HELP_2_START), page_length => (HELP_1'length, HELP_2'length)));
constant OPTM_SIZE  : natural := 25;
constant OPTM_DX    : natural := 20;
constant OPTM_DY    : natural := 14;
constant OPTM_FLAGS : natural := 2;
constant OPTM_FLAG_A : natural := 0;
constant OPTM_FLAG_B : natural := 1;
constant RMB_FILES     : natural := 1;
constant RMB_PATH_SIZE : natural := 256;
constant OPTM_ITEMS : string :=
   " Machine; -- PAL\n" &     -- line 0; a "text" with a semicolon and two dashes
   " Machine NTSC\n"    &
   "\n"                 &
   " Drive:%s\n"        &     -- line 3
   " ROM:%s\n"          &
   " Zoom\n"            &     -- line 5
   " Strong zoom\n"     &
   " Format disk\n"     &
   " Keys\n"            &     -- line 8
   " HDMI: %s\n"        &     -- line 9
   " HDMI\n"            &
   "\n"                 &
   " 50 Hz\n"           &     -- line 12
   " 50 Hz wide\n"      &
   " 60 Hz\n"           &     -- line 14
   " 60 Hz wide\n"      &
   " Filter\n"          &     -- line 16
   " Off\n"             &
   " On\n"              &
   " Back\n"            &     -- line 19
   " Back\n"            &     -- line 20
   " Turbo\n"           &     -- line 21
   " Off\n"             &
   " On\n"              &
   " Close\n";                -- line 24
constant OPTM_G_Machine : integer := 1;
constant OPTM_G_Drive   : integer := 2;
constant OPTM_G_Rom     : integer := 3;
constant OPTM_G_Zoom    : integer := 4;
constant OPTM_G_Strong  : integer := 5;
constant OPTM_G_Format  : integer := 6;
constant OPTM_G_Keys    : integer := 7;
constant OPTM_G_Pal     : integer := 8;
constant OPTM_G_Ntsc    : integer := 9;
constant OPTM_G_Filter  : integer := 10;
constant OPTM_G_Turbo   : integer := 254;
constant OPTM_GROUPS : OPTM_GTYPE := (
   OPTM_G_Machine + OPTM_G_STDSEL + OPTM_G_START,                      -- 0
   OPTM_G_Machine,
   OPTM_G_LINE,
   OPTM_G_Drive + OPTM_G_MOUNT_DRV,                                    -- 3
   OPTM_G_Rom + OPTM_G_LOAD_ROM,
   OPTM_G_Zoom + OPTM_G_SINGLESEL,                                     -- 5
   OPTM_G_Strong + OPTM_G_SINGLESEL + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_Zoom, 1),
   OPTM_G_Format + OPTM_G_SINGLESEL + OPTM_G_ACTION,
   OPTM_G_Keys + OPTM_G_HELP,                                          -- 8
   OPTM_G_SUBMENU,                                                     -- 9
   OPTM_G_TEXT + OPTM_G_HEADLINE,
   OPTM_G_LINE,
   OPTM_G_Pal + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_Machine, 0),           -- 12
   OPTM_G_Pal + OPTM_DEP(OPTM_G_Machine, 0),
   OPTM_G_Ntsc + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_Machine, 1),          -- 14: the whole choice is hidden at the start
   OPTM_G_Ntsc + OPTM_DEP(OPTM_G_Machine, 1),
   OPTM_G_SUBMENU,                                                     -- 16
   OPTM_G_Filter + OPTM_G_STDSEL,
   OPTM_G_Filter,
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                      -- 19
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                      -- 20
   OPTM_G_TEXT + OPTM_G_HEADLINE,                                      -- 21
   OPTM_G_Turbo + OPTM_G_STDSEL,
   OPTM_G_Turbo,
   OPTM_G_CLOSE                                                        -- 24
);
'''

GLOBALS = """
constant VGA_DX  : natural := 720;
constant VGA_DY  : natural := 256;
constant FONT_DX : natural := 16;
constant FONT_DY : natural := 16;
constant C_VDNUM : natural := 1;
constant C_CRTROMS_MAN_NUM : natural := 1;
"""

MEGA65 = """
constant C_MENU_ZOOM   : natural := 5;     -- menu: "Zoom"
constant C_MENU_FLT_ON : natural := 18;    -- menu: "Filter" > "On" smooths the picture
constant C_MENU_TRB_ON : natural := 23;    -- menu: "Turbo" > "On"
constant C_MENU_DEEP   : natural := 17;    -- menu: "HDMI: %s" > "Filter" > "Off"
constant C_MENU_OTHER  : natural := 3;     -- without a text
subtype  C_MENU_PAL is natural range 13 downto 12;  -- menu: "50 Hz wide" .. "50 Hz"
"""

# 20 + 176 + 1 + 4 x 25 + 1 words, and 5 texts with 22 words
FIRMWARE = """
MENU_HEAP_SIZE  .EQU 520
HEAP_SIZE       .EQU 480                        ; 1000 - 520 = 480
"""

MENU_ASM = "OPTM_STRUCTSIZE .EQU 20\n"

C, G, M, F = "config.vhd", "globals.vhd", "mega65.vhd", "m2m-rom.asm"


def more(count, group, item):
    """Add lines in front of the first one, and make room for them."""
    return [(C, "natural := 25;", "natural := %d;" % (25 + count)), (C, 'string :=\n   " Machine;', 'string :=\n%s   " Machine;' % (item * count)),
            (C, "(\n   OPTM_G_Machine", "(\n%s   OPTM_G_Machine" % ((group + ",\n") * count)), (C, "natural := 14;", "natural := 500;"),
            (G, "256", "8032"), (F, ".EQU 520", ".EQU 8000"), (F, "1000 - 520", "8480 - 8000"), (M, MEGA65, "")]


# The switches in the lines 6 and 7 share a number, and both depend on "Zoom"
SHARED = [(C, "OPTM_G_Format + OPTM_G_SINGLESEL + OPTM_G_ACTION", "OPTM_G_Strong + OPTM_G_SINGLESEL + OPTM_DEP(OPTM_G_Zoom, 0)")]

# "Filter" in line 16 shows %s, and it has two switches inside instead of a choice
SUMMARY = [(C, '" Filter\\n"  ', '" Filter: %s\\n"  '), (C, "   OPTM_G_Filter + OPTM_G_STDSEL,\n   OPTM_G_Filter,\n", "   20 + OPTM_G_SINGLESEL,\n   21 + OPTM_G_SINGLESEL,\n"),
           (M, '"Filter" > "On"', '"On"'), (M, ' > "Filter" >', " >")]
EMPTY = (F, "\nMENU", "\nSUBMENU_SUMMARY XOR     R8, R8                  ; R8 = 0 = no custom string\n                RET\nMENU")
FILTERS = (F, "\nMENU", "\n; M2M$SET_FLT_MENU loads the filter\n                RSUB    M2M$SET_FLT_MENU, 1\nMENU")

# What it is, [(file, old text, new text), ...], and the message (None: right)
CASES = [
    ("the core as it is", [], None),
    # The two lists
    ("a text is missing", [(C, '   " Zoom\\n"            &     -- line 5\n', "")], "OPTM_ITEMS has 24 lines, but OPTM_SIZE is 25"),
    ("an entry is missing", [(C, "   OPTM_G_Machine,\n", "")], "OPTM_GROUPS has 24 entries, but OPTM_SIZE is 25"),
    ("a wrong OPTM_SIZE", [(C, "natural := 25;", "natural := 26;")], "OPTM_ITEMS has 25 lines, but OPTM_SIZE is 26"),
    ("a capital N", [(C, 'Zoom\\n"', 'Zoom\\N"')], "a backslash without a lower-case n"),
    ("no end of the last line", [(C, 'Close\\n"', 'Close"')], "the last line does not end with"),
    ("512 bits", more(485, "OPTM_G_LINE", '"\\n" &\n'), None),
    ("513 bits", more(486, "OPTM_G_LINE", '"\\n" &\n'), "OPTM_SIZE + OPTM_FLAGS: 511 + 2 is more than 512"),
    ("4,095 characters", more(194, "OPTM_G_TEXT", '" 01234567890123456\\n" &\n') + [(C, " Format disk\\n", " Format\\n")], None),
    ("4,096 characters", more(194, "OPTM_G_TEXT", '" 01234567890123456\\n" &\n') + [(C, " Format disk\\n", " Formats\\n")], "OPTM_ITEMS: 4096 characters, the maximum is 4095"),
    # Texts
    ("a wide line", [(C, " Zoom\\n", " A zoom of the picture\\n")], 'line 5 "A zoom of the picture": 22 characters, but OPTM_DX is 20'),
    ("the widest line", [(C, " Format disk\\n", " 1234567890123456789\\n")], None),
    ("one character more", [(C, " Format disk\\n", " 12345678901234567890\\n")], "21 characters, but OPTM_DX is 20"),
    ("the widest line with %s", [(C, " ROM:%s\\n", " 123456789012345678:%s\\n")], None),
    ("no space at the beginning", [(C, '" Zoom', '"Zoom')], 'line 5 "Zoom": a line that can be selected starts with a space'),
    ("no text", [(C, '" Zoom\\n"', '"\\n"')], 'line 5 "": a line that can be selected starts with a space'),
    ("a separator with a text", [(C, "   OPTM_G_Machine,\n", "   OPTM_G_LINE,\n")], "a line with OPTM_G_LINE has no text"),
    ("%s in a switch", [(C, " Zoom\\n", " Zoom %s\\n")], "nothing replaces the %s here"),
    ("%s twice", [(C, " ROM:%s\\n", " ROM:%s %s\\n")], 'line 4 "ROM:%s %s": the Shell replaces only the first %s'),
    ("%s twice in a submenu with a choice", [(C, '" Filter\\n"  ', '" Filter:%s%s\\n"  '), EMPTY, (M, '"Filter" > "On"', '"Filter:%s%s" > "On"'),
                                             (M, '"Filter" > "Off"', '"Filter:%s%s" > "Off"')], 'line 16 "Filter:%s%s": the Shell replaces only the first %s'),
    ("%s in a submenu without a choice, and SUBMENU_SUMMARY is empty", SUMMARY + [EMPTY], 'line 16 "Filter: %s": the %s shows the selected item of a choice, but'),
    ("%s in a submenu without a choice, and SUBMENU_SUMMARY does something", SUMMARY, 'note: line 16 "Filter: %s": the %s shows the selected item of a choice'),
    ("%s twice in a submenu, and SUBMENU_SUMMARY does something", [(C, " HDMI: %s\\n", " HDMI: %s, %s\\n"), (M, "HDMI: %s", "HDMI: %s, %s")],
     'note: line 9 "HDMI: %s, %s": the Shell replaces only the first %s'),
    ("%s in a submenu with a choice", [SUMMARY[0], EMPTY, (M, '"Filter" > "On"', '"Filter: %s" > "On"'), (M, '"Filter" > "Off"', '"Filter: %s" > "Off"')], None),
    # Submenus and flags
    ("a submenu is not closed", [(C, "   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                      -- 20", "   OPTM_G_TEXT,")],
     'line 9 "HDMI: %s": this submenu is not closed'),
    ("a submenu is closed twice", [(C, "   OPTM_G_TEXT + OPTM_G_HEADLINE,                                      -- 21", "   OPTM_G_CLOSE + OPTM_G_SUBMENU,")],
     'line 21 "Turbo": it closes a submenu, but none is open'),
    ("a submenu with a group", [(C, "   OPTM_G_SUBMENU,                                                     -- 16", "   OPTM_G_SUBMENU + OPTM_G_Keys,")],
     'line 16 "Filter": this combination of flags has no meaning'),
    ("no start line", [(C, " + OPTM_G_START", "")], "exactly one line needs it, but 0 have it"),
    ("two start lines", [(C, "   OPTM_G_Machine,\n", "   OPTM_G_Machine + OPTM_G_START,\n")], "exactly one line needs it, but 2 have it"),
    ("the start line is in a submenu", [(C, " + OPTM_G_START", ""), (C, "   OPTM_G_Filter,\n", "   OPTM_G_Filter + OPTM_G_START,\n")],
     'line 18 "On": OPTM_G_START has to be on a line of the main menu'),
    ("the start line is a separator", [(C, " + OPTM_G_START", ""), (C, "   OPTM_G_LINE,\n   OPTM_G_Drive", "   OPTM_G_LINE + OPTM_G_START,\n   OPTM_G_Drive")],
     "OPTM_G_START has to be on a line of the main menu"),
    ("a flag is there twice", [(C, "OPTM_G_MOUNT_DRV,", "OPTM_G_MOUNT_DRV + OPTM_G_SINGLESEL,")], 'line 3 "Drive:%s": a flag is there twice'),
    # Groups
    ("group number 0", [(C, "OPTM_G_Zoom    : integer := 4", "OPTM_G_Zoom    : integer := 0")], "OPTM_G_ZOOM: it is 0, but a menu group has a number from 1 to 254"),
    ("group number 255", [(C, ":= 254;", ":= 255;")], "OPTM_G_TURBO: it is 255"),
    ("group number 300", [(C, "OPTM_G_Zoom    : integer := 4", "OPTM_G_Zoom    : integer := 300")], "OPTM_G_ZOOM: it is 300"),
    ("a switch without a group", [(C, "OPTM_G_Zoom + OPTM_G_SINGLESEL,", "OPTM_G_SINGLESEL,")], "a line of this kind needs a menu group"),
    ("two choices with one number", [(C, "OPTM_G_Turbo   : integer := 254", "OPTM_G_Turbo   : integer := 10")],
     "group 10 (OPTM_G_FILTER, OPTM_G_TURBO): two choices with the same number"),
    ("a choice and a switch with one number", [(C, "OPTM_G_Turbo   : integer := 254", "OPTM_G_Turbo   : integer := 4")],
     "group 4 (OPTM_G_TURBO, OPTM_G_ZOOM): the lines 5, 22, 23 are of different kinds: choice, switch"),
    ("two default items", [(C, "   OPTM_G_Turbo,\n", "   OPTM_G_Turbo + OPTM_G_STDSEL,\n")], "group 254 (OPTM_G_TURBO): 2 lines have OPTM_G_STDSEL"),
    ("no default item", [(C, "OPTM_G_Turbo + OPTM_G_STDSEL", "OPTM_G_Turbo")], "group 254 (OPTM_G_TURBO): 0 lines have OPTM_G_STDSEL"),
    ("a drive is a default", [(C, "OPTM_G_MOUNT_DRV,", "OPTM_G_MOUNT_DRV + OPTM_G_STDSEL,")], 'line 3 "Drive:%s": OPTM_G_STDSEL is for settings'),
    ("a headline is a default", [(C, "OPTM_G_HEADLINE,                                      -- 21", "OPTM_G_HEADLINE + OPTM_G_STDSEL,")],
     'line 21 "Turbo": OPTM_G_STDSEL has no meaning here'),
    ("two switches with one number", [(C, "OPTM_G_Format + OPTM_G_SINGLESEL + OPTM_G_ACTION", "OPTM_G_Strong + OPTM_G_SINGLESEL")],
     "group 5: all its lines have to depend on the same group"),
    ("two switches with one number and the same mother", SHARED, None),
    ("two names with one number", [(C, "OPTM_G_Strong  : integer := 5", "OPTM_G_Strong  : integer := 4"), (C, " + OPTM_DEP(OPTM_G_Zoom, 1)", "")],
     "group 4 (OPTM_G_STRONG, OPTM_G_ZOOM): the lines 5, 6 are switches with the same number and different names"),
    ("a line that depends on a shared number", SHARED + [(C, "OPTM_G_Turbo + OPTM_G_STDSEL,", "OPTM_G_Turbo + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_Strong, 1),"),
                                                         (C, "   OPTM_G_Turbo,\n", "   OPTM_G_Turbo + OPTM_DEP(OPTM_G_Strong, 0),\n")],
     "group 5 (OPTM_G_STRONG): the lines 6, 7 share this number, so no line can depend on it"),
    ("two actions with one number", [(C, "   OPTM_G_Zoom + OPTM_G_SINGLESEL,", "   OPTM_G_Format + OPTM_G_SINGLESEL + OPTM_G_ACTION,"), (C, " + OPTM_DEP(OPTM_G_Zoom, 1)", "")],
     "group 6 (OPTM_G_FORMAT): the lines 5, 7 need a number of their own"),
    ("a drive and a switch with one number", [(C, "OPTM_G_Drive   : integer := 2", "OPTM_G_Drive   : integer := 5")], "are of different kinds: drive, switch"),
    # Actions
    ("an action without OPTM_G_SINGLESEL", [(C, "OPTM_G_SINGLESEL + OPTM_G_ACTION", "OPTM_G_ACTION")], "OPTM_G_ACTION needs OPTM_G_SINGLESEL"),
    ("an action that mounts", [(C, "OPTM_G_SINGLESEL + OPTM_G_ACTION", "OPTM_G_MOUNT_DRV + OPTM_G_ACTION")], "OPTM_G_ACTION needs OPTM_G_SINGLESEL and no other"),
    ("an action is a default", [(C, "OPTM_G_ACTION,", "OPTM_G_ACTION + OPTM_G_STDSEL,")], 'line 7 "Format disk": OPTM_G_STDSEL is for settings'),
    ("an action is a mother", [(C, "OPTM_DEP(OPTM_G_Zoom, 1)", "OPTM_DEP(OPTM_G_Format, 1)")], "A line that starts an action or shows a help page is always off"),
    ("a dependent action", [(C, "OPTM_G_ACTION,", "OPTM_G_ACTION + OPTM_DEP2(OPTM_G_Turbo, 0, 1),")], None),
    # Dependencies
    ("a mother without a line", [(C, "OPTM_DEP(OPTM_G_Zoom, 1)", "OPTM_DEP(77, 1)")], "it depends on the group 77, but no line has this number"),
    ("an item that a switch does not have", [(C, "OPTM_DEP(OPTM_G_Zoom, 1)", "OPTM_DEP(OPTM_G_Zoom, 2)")], "it depends on the item 2 of the group 4, but only the items 0 to 1"),
    ("an item that a choice does not have", [(C, "OPTM_DEP(OPTM_G_Zoom, 1)", "OPTM_DEP(OPTM_G_Machine, 2)")], "it depends on the item 2 of the group 1, but only the items 0 to 1"),
    ("the item 4 of a choice", more(4, "OPTM_G_Machine", '" M\\n" &\n') + [(C, "OPTM_DEP(OPTM_G_Zoom, 1)", "OPTM_DEP(OPTM_G_Machine, 4)")],
     "it depends on the item 4 of the group 1, but only the items 0 to 3"),
    ("the item 3 of a choice", more(4, "OPTM_G_Machine", '" M\\n" &\n') + [(C, "OPTM_DEP(OPTM_G_Zoom, 1)", "OPTM_DEP(OPTM_G_Machine, 3)")], None),
    ("a line that depends on itself", [(C, "OPTM_DEP(OPTM_G_Zoom, 1)", "OPTM_DEP(OPTM_G_Strong, 1)")], "it depends on its own group"),
    ("two mothers in one choice", [(C, "OPTM_G_Pal + OPTM_DEP(OPTM_G_Machine, 0)", "OPTM_G_Pal + OPTM_DEP(OPTM_G_Turbo, 0)")], "group 8: all its lines have to depend on the same group"),
    ("a mother for one line only", [(C, "OPTM_G_Pal + OPTM_DEP(OPTM_G_Machine, 0)", "OPTM_G_Pal")], "group 8: all its lines have to depend on the same group"),
    ("two dependencies in one line", [(C, "OPTM_DEP(OPTM_G_Zoom, 1)", "OPTM_DEP(OPTM_G_Zoom, 1) + OPTM_DEP(OPTM_G_Zoom, 0)")], "a line can have one dependency only"),
    ("a dependent submenu", [(C, "   OPTM_G_SUBMENU,                                                     -- 16", "   OPTM_G_SUBMENU + OPTM_DEP(OPTM_G_Zoom, 1),")], "cannot depend on another line"),
    ("a dependent help line", [(C, "OPTM_G_HELP,", "OPTM_G_HELP + OPTM_DEP(OPTM_G_Zoom, 1),")], "cannot depend on another line"),
    ("a dependent line that closes the menu", [(C, "   OPTM_G_CLOSE                                                        -- 24", "   OPTM_G_CLOSE + OPTM_DEP(OPTM_G_Zoom, 1)")],
     'line 24 "Close": the first and the last line of a submenu'),
    ("a dependent line that closes a submenu", [(C, "   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                      -- 20", "   OPTM_G_CLOSE + OPTM_G_SUBMENU + OPTM_DEP(OPTM_G_Zoom, 1),")],
     'line 20 "Back": the first and the last line of a submenu'),
    ("a help line is a mother", [(C, "OPTM_DEP(OPTM_G_Zoom, 1)", "OPTM_DEP(OPTM_G_Keys, 1)")], "it depends on the group 7. A line that starts an action or shows a help page"),
    ("a circle", [(C, "OPTM_G_Zoom + OPTM_G_SINGLESEL,", "OPTM_G_Zoom + OPTM_G_SINGLESEL + OPTM_DEP(OPTM_G_Strong, 1),")], "the groups 4, 5: they depend on each other in a circle"),
    ("a hidden default", [(C, "OPTM_G_Pal + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_Machine, 0)", "OPTM_G_Pal + OPTM_G_STDSEL + OPTM_DEP(OPTM_G_Machine, 1)")],
     'line 12 "50 Hz": it is selected at the start, but the user does not see it'),
    # The window
    ("OPTM_DY is too small", [(C, "natural := 14;", "natural := 13;")], "the main menu: up to 14 lines are visible at the same time, but OPTM_DY is 13"),
    ("a submenu is too high", [(C, "natural := 14;", "natural := 5;")], 'the submenu of line 9 "HDMI: %s": up to 6 lines'),
    ("the window is higher than the screen", [(G, "256", "255")], "OPTM_DY: 14 and the frame are more than the 15 characters"),
    ("the window is wider than the screen", [(G, "720", "350")], "OPTM_DX: 20 and the frame are more than the 21 characters"),
    # The filters of HDMI
    ("a menu of filters, and ASCAL_USAGE is 2", [FILTERS, (C, "constant RMB_FILES", "constant ASCAL_USAGE : natural := 2;\nconstant RMB_FILES")],
     "ASCAL_USAGE: it is 2, but the menu of the filters"),
    ("a menu of filters, and ASCAL_USAGE is 1", [FILTERS, (C, "constant RMB_FILES", "constant ASCAL_USAGE : natural := 1;\nconstant RMB_FILES")], None),
    ("no menu of filters, and ASCAL_USAGE is 2", [(C, "constant RMB_FILES", "constant ASCAL_USAGE : natural := 2;\nconstant RMB_FILES")], None),
    # Drives, ROMs, help
    ("more drives than lines", [(G, "C_VDNUM : natural := 1", "C_VDNUM : natural := 2")], "C_VDNUM in globals.vhd is 2: but the menu has 1 lines with OPTM_G_MOUNT_DRV"),
    ("more lines than drives", [(G, "C_VDNUM : natural := 1", "C_VDNUM : natural := 0")], "C_VDNUM in globals.vhd is 0: but the menu has 1 lines"),
    ("more ROMs than lines", [(G, "MAN_NUM : natural := 1", "MAN_NUM : natural := 2")], "C_CRTROMS_MAN_NUM in globals.vhd is 2: but the menu has 1 lines with OPTM_G_LOAD_ROM"),
    ("more lines than ROMs", [(G, "MAN_NUM : natural := 1", "MAN_NUM : natural := 0")], "C_CRTROMS_MAN_NUM in globals.vhd is 0: but the menu has 1 lines"),
    ("a help line without pages", [(C, "OPTM_G_Format + OPTM_G_SINGLESEL + OPTM_G_ACTION", "OPTM_G_Format + OPTM_G_HELP")],
     'line 8 "Keys": the array WHS has no pages at the position 2 for it'),
    ("a help line with 0 pages", [(C, "page_count => 2", "page_count => 0")], 'line 8 "Keys": the array WHS has no pages at the position 1 for it'),
    ("16 help lines", more(15, "9 + OPTM_G_HELP", '" H\\n" &\n'), 'line 23 "Keys": a menu can have 15 help lines'),
    ("a wide help page", [(C, " Keys 2/2\\n", " " + "=" * 43 + "\\n")], "help topic 1, page 2: the line"),
    ("a high help page", [(C, " Keys 2/2\\n", "\\n" * 13 + "end")], "help topic 1, page 2: 15 lines, the window has room for 14"),
    ("a high welcome screen", [(C, '"\\n" & BAR', '"' + "\\n" * 14 + '" & BAR')], "the welcome screen, page 1: 15 lines"),
    ("empty lines at the end of a page", [(C, " Keys 2/2\\n", " Keys 2/2\\n" + "\\n" * 20)], None),
    ("a help page with 4,094 characters", [(C, " Keys 2/2\\n", " Keys 2/2 " + "\\n" * 2041)], None),
    ("a help page with 4,095 characters", [(C, " Keys 2/2\\n", " Keys 2/2" + "\\n" * 2042)], "help topic 1, page 2: 4095 characters, the maximum is 4094"),
    ("more pages than WHS_MAX_PAGES", [(C, "page_count => 2", "page_count => 3")], "it has 3 pages, but WHS_MAX_PAGES is 2"),
    ("a page behind the end of the data", [(C, "SCR_WELCOME & HELP_1 & HELP_2;", "SCR_WELCOME & HELP_1;")], "it ends behind the end of WHS_DATA"),
    # Flags and remembered files
    ("a flag beyond OPTM_FLAGS", [(C, "OPTM_FLAG_B : natural := 1", "OPTM_FLAG_B : natural := 2")], "OPTM_FLAG_B: it is 2, but OPTM_FLAGS is 2"),
    ("two flags with one number", [(C, "OPTM_FLAG_B : natural := 1", "OPTM_FLAG_B : natural := 0")], "2 constants have the number 0"),
    ("another RMB_PATH_SIZE", [(C, "natural := 256", "natural := 128")], "RMB_PATH_SIZE: it is 128, but remember.asm needs 256"),
    # The constants of mega65.vhd
    ("the constant of another line", [(M, "natural := 5;", "natural := 6;")], 'C_MENU_ZOOM: 6 is "Strong zoom", but the comment says "Zoom". This is line 5'),
    ("the constant of another submenu", [(M, "natural := 18;", "natural := 23;")], 'C_MENU_FLT_ON: 23 is "On", but the comment says "Filter" > "On". This is line 18'),
    ("a text that does not exist", [(M, '"Zoom"', '"Zoom-in"')], "There is no such line"),
    ("one end of a block", [(M, "13 downto 12", "14 downto 12")], 'C_MENU_PAL: 14 is "60 Hz", but the comment says "50 Hz wide". This is line 13'),
    ("a block with one text", [(M, ' .. "50 Hz"', "")], "C_MENU_PAL: cannot read its comment"),
    ("a comment without a text", [(M, '-- menu: "Zoom"', "-- menu: Zoom")], "C_MENU_ZOOM: cannot read its comment"),
    ("a constant beyond the menu", [(M, "natural := 3;", "natural := 25;")], "C_MENU_OTHER: 25 is not a line of the menu, which has the lines 0 to 24"),
    ("a constant for a separator", [(M, "natural := 3;", "natural := 2;")], "C_MENU_OTHER: 2 is a separator line"),
    ("a constant without a text", [], "note: they have no comment with the text of their line: C_MENU_OTHER"),
    ("a constant that is no decimal number", [(M, "natural := 18;", "natural := 16#17#;")], "C_MENU_FLT_ON: cannot read its number"),
    ("a constant that is calculated", [(M, "natural := 18;", "natural := C_MENU_ZOOM + 18;")], "C_MENU_FLT_ON: cannot read its number"),
    ("a block with a constant as its end", [(M, "13 downto 12", "C_MENU_ZOOM + 3 downto 7")], "C_MENU_PAL: cannot read its number"),
    ("a block on two lines", [(M, "range 13 downto 12", "range\n   16 downto 15")], "C_MENU_PAL: cannot read its number"),
    ("a text that is there twice", [(M, 'natural := 18;    -- menu: "Filter" > "On"', 'natural := 23;    -- menu: "On"')],
     'note: C_MENU_FLT_ON: the text in its comment is there in the lines 18 and 23. If 23 is right, write  "Turbo" > "On"  for it'),
    ("two lines that no comment can tell apart", [(C, " 50 Hz wide\\n", " 50 Hz\\n"), (M, '"50 Hz wide" ..', '"50 Hz" ..')],
     "note: C_MENU_PAL: the text in its comment is there in the lines 12 and 13. No comment can tell the lines 12 and 13 apart"),
    # The memory
    ("one word too few", [(F, ".EQU 520", ".EQU %d"), (F, "- 520 = 480", "- %d = 480")], "the menu needs"),
    ("HEAP_SIZE did not follow", [(F, ".EQU 520", ".EQU 521")], "HEAP_SIZE 480 in m2m-rom.asm: it does not fit to its comment"),
    ("HEAP_SIZE is not the result of its calculation", [(F, ".EQU 480 ", ".EQU 490 ")], "HEAP_SIZE 490 in m2m-rom.asm: it does not fit to its comment"),
    ("a wrong calculation of HEAP_SIZE", [(F, ".EQU 480 ", ".EQU 490 "), (F, "= 480", "= 490")], "HEAP_SIZE 490 in m2m-rom.asm: it does not fit to its comment"),
    ("no HEAP_SIZE", [(F, "\nHEAP_SIZE ", "\nHEAPSIZE ")], "HEAP_SIZE: m2m-rom.asm has no line that begins with it"),
    ("HEAP_SIZE without its calculation", [(F, "; 1000 - 520 = 480", "")], 'it needs a comment like "; 1000 - 520 = 480"'),
    # What the script cannot read
    ("a missing constant", [(C, "constant OPTM_DY    : natural := 14;", "")], "there is no constant OPTM_DY"),
    ("an unknown name", [(C, "OPTM_G_Zoom + ", "OPTM_G_Zomm + ")], "entry 5 of OPTM_GROUPS: there is no constant OPTM_G_ZOMM"),
    ("a constant that needs itself", [(C, "natural := 14;", "natural := OPTM_DY;")], "the constant OPTM_DY needs its own value"),
]


def template_flags():
    """The constants OPTM_G_* that every core has, from config.vhd of this repository."""
    with open(os.path.join(ROOT, "CORE", "vhdl", "config.vhd"), encoding="latin-1") as f:
        return "\n".join(line for line in f.read().split("\n")
                         if re.match(r"constant\s+(%s)\s" % "|".join(FLAG_NAMES), line))


def main():
    failed = []

    def check(what, ok, detail=""):
        print("%-4s %s" % ("ok" if ok else "FAIL", what))
        if not ok:
            failed.append(what)
            print("     " + str(detail))

    flags = template_flags()

    def errors(changes):
        sources = {C: flags + CONFIG, G: GLOBALS, M: MEGA65, F: FIRMWARE}
        for file, old, new in changes:
            if old not in sources[file]:
                raise SystemExit("RESULT: FAIL the test cannot change %r in %s" % (old, file))
            sources[file] = sources[file].replace(old, new, 1)
        try:
            result = Check(sources[C], sources[G], sources[M], sources[F], MENU_ASM)
        except SourceError as error:
            return [str(error)], [], []
        return result.errors, result.sizes, result.notes

    _, sizes, _ = errors([])
    needed = sum(int(line.split()[0]) for line in sizes if " words: the menu" in line or " texts for" in line)
    for what, changes, message in CASES:
        if what == "one word too few":
            changes = [(file, old, new % (needed - 1)) for file, old, new in changes]
        found, _, notes = errors(changes)
        if message and message.startswith("note: "):
            check(what, not found and any(message[6:] in note for note in notes), found + notes)
        else:
            check(what, not found if message is None else any(message in error for error in found), found)
    # Constants that nobody checks: a note, or an error with --strict. The menu of this test has one without a text
    all_checked = MEGA65.replace("-- without a text", '-- menu: "Drive:%s"')
    for what, mega65, names in (
            ("each constant has a text", all_checked, []),
            ("a constant without a text", MEGA65, ["C_MENU_OTHER"]),
            ("a text that is there twice", all_checked.replace('"Turbo" > "On"', '"On"'), ["C_MENU_TRB_ON"]),
            ("no constant at all", MEGA65.replace("C_MENU_", "C_LINE_"), ["C_MENU_*"])):
        result = Check(flags + CONFIG, GLOBALS, mega65, FIRMWARE, MENU_ASM)
        before = list(result.errors)
        result.be_strict()
        check("--strict: " + what, not before and [error.partition(":")[0] for error in result.errors] == names, result.errors)
    # A mistake must not hide behind others: most cases have exactly one message
    several = [what for what, changes, message in CASES if message and len(errors(changes)[0]) > 1 and what != "one word too few"]
    print("     more than one message: %s" % ", ".join(several))

    wanted = ["283 bytes: the settings file, 25 for the lines, 2 for the flags, 256 for remembered files",
              "14 lines: the highest view, the main menu. OPTM_DY is 14",
              "6 constants C_MENU_*: 5 fit to the text in their comment, 1 have no comment with a text",
              "110 words: 5 texts for the lines with %s"]
    lines = [line.strip() for line in sizes]
    check("the sizes", all(line in lines for line in wanted), sizes)
    exact = needed == 20 + sum(len(text) for text in re.findall(r'^   "([^"]*)"', CONFIG.partition("OPTM_ITEMS")[2], re.M)) + 1 + 4 * 25 + 1 + 5 * 22
    check("the memory of the menu", exact, needed)
    print("RESULT: FAIL %s" % ", ".join(failed) if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
