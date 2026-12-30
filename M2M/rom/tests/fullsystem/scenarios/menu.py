"""The menu opens, items and switches can be selected, a submenu shows its choice in the main menu.

Every selection has to arrive in the 512 menu bits that the core sees."""

from results import menu_bit, menu_line

SESSIONS = ["""
reset
ready 100
press SPACE
press HELP
screen opened
goto Item A.3
press RETURN
screen item
goto HDMI:
press RETURN
screen submenu
goto 576p 50 Hz 4:3
press RETURN
screen mode
goto Back to main menu
press RETURN
screen back
goto HDMI: Zoom-in
press RETURN
screen switch
press HELP
screen closed
"""]


def check(run):
    opened = run.screen("opened")
    run.expect(opened.cursor == "Item A.1", "the cursor starts on the line with OPTM_G_START")
    run.expect("Item A.2" in opened.selected(), "the default of config.vhd is selected")
    run.expect(run.csr("opened")["keyboard"] == 0, "the core does not get the keys of the menu")

    def moved(before, after, old, new):
        return run.menu_bits(before) ^ run.menu_bits(after) == {menu_line(old), menu_line(new)}
    item = run.screen("item")
    run.expect("Item A.3" in item.selected() and "Item A.2" not in item.selected(), "the menu shows the new item")
    run.expect(moved("opened", "item", "Item A.2", "Item A.3"), "the bits of the two items change, and no other bit")

    submenu = run.screen("submenu")
    run.expect("HDMI Settings" in submenu and "Demo Headline A" not in submenu,
               "the submenu takes the place of the menu")
    run.expect("720p 50 Hz 16:9" in submenu.selected(), "the submenu shows its default")
    run.expect(moved("item", "mode", "720p 50 Hz 16:9", "576p 50 Hz 4:3"),
               "a selection in the submenu changes its bits")

    run.expect(menu_bit("C_MENU_HDMI_4_3_50") in run.menu_bits("mode"), "it is the bit that mega65.vhd reads for this mode")

    back = run.screen("back")
    run.expect("HDMI: 576p 50 Hz 4:3" in back, "the main menu shows what the submenu has selected")
    run.expect(back.cursor.startswith("HDMI:"), "the cursor is back on the line of the submenu")

    run.expect("HDMI: Zoom-in" in run.screen("switch").selected(), "the switch shows its mark")
    run.expect(run.menu_bits("switch") ^ run.menu_bits("back") == {menu_line("HDMI: Zoom-in")},
               "the bit of the switch changes, and no other bit")
    run.expect(menu_bit("C_MENU_HDMI_ZOOM") in run.menu_bits("switch"), "it is the bit that mega65.vhd reads for it")
    run.expect(not run.screen("closed").shown and run.csr("closed")["keyboard"] == 1, "Help closes the menu")
