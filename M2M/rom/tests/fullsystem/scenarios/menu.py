"""The menu opens, items and switches can be selected, a submenu shows its choice in the main menu.

Every selection has to arrive in the 512 menu bits that the core sees. In the submenu for HDMI, "50 Hz" and "60 Hz"
decide which display modes the user sees. M2M/rom/tests/shell_emu.py is quicker: with it CORE/tests/demo_menu selects
every line of the menu."""

from results import menu_bit, menu_line

SESSIONS = ["""
reset
ready 100
press SPACE
press HELP
screen opened
goto White ball
press RETURN
screen switch
goto HDMI:
press RETURN
screen submenu
goto 576p 50 Hz 4:3
press RETURN
screen mode
goto UP 60 Hz
press RETURN
screen rate
press UP
press RETURN
goto Back to main menu
press RETURN
screen back
press HELP
screen closed
"""]


def check(run):
    opened = run.screen("opened")
    run.expect(opened.cursor.startswith("Drive X:"), "the cursor starts on the line with OPTM_G_START")
    run.expect(run.csr("opened")["keyboard"] == 0, "the core does not get the keys of the menu")

    def moved(before, after, old, new):
        return run.menu_bits(before) ^ run.menu_bits(after) == {menu_line(old), menu_line(new)}
    run.expect("White ball" in run.screen("switch").selected(), "the switch shows its mark")
    run.expect(run.menu_bits("switch") ^ run.menu_bits("opened") == {menu_line("White ball")},
               "the bit of the switch changes, and no other bit")
    run.expect(menu_bit("C_MENU_WHITE_BALL") in run.menu_bits("switch"), "it is the bit that mega65.vhd reads for it")

    submenu = run.screen("submenu")
    run.expect("HDMI Settings" in submenu and "Demo Core" not in submenu, "the submenu takes the place of the menu")
    run.expect("720p 50 Hz 16:9" in submenu.selected(), "the submenu shows its default")
    mode = run.screen("mode")
    run.expect("576p 50 Hz 4:3" in mode.selected() and "720p 50 Hz 16:9" not in mode.selected(), "the menu shows the new item")
    run.expect(moved("switch", "mode", "720p 50 Hz 16:9", "576p 50 Hz 4:3"),
               "the bits of the two items change, and no other bit")
    run.expect(menu_bit("C_MENU_HDMI_4_3_50") in run.menu_bits("mode"), "it is the bit that mega65.vhd reads for this mode")

    rate = run.screen("rate")
    run.expect("720p 60 Hz 16:9" in rate and "576p 50 Hz 4:3" not in rate and "Sync: Off" not in rate,
               "with \"60 Hz\" the menu shows the other list")
    run.expect(moved("mode", "rate", "50 Hz", "60 Hz"), "the hidden lines keep their bits")

    back = run.screen("back")
    run.expect("HDMI: 576p 50 Hz 4:3" in back, "the main menu shows what the submenu has selected")
    run.expect(back.cursor.startswith("HDMI:"), "the cursor is back on the line of the submenu")
    run.expect(not run.screen("closed").shown and run.csr("closed")["keyboard"] == 1, "Help closes the menu")
