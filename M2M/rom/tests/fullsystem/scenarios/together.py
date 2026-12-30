"""Settings, two drives and the file browser use the SD card in turns, and nobody damages the data of the others.

The file system of QNICE has one buffer for one block of the card, and the settings and the drives have a
handle of their own for the same card."""

from cards import Card, pattern, settings_path
from results import menu_line

# The drives of the demo core have no memory for their images: all of them name the same device in C_VD_BUFFER
PATCHES = {"CORE/vhdl/globals.vhd": [(r"(constant C_VD_BUFFER\s*:\s*vd_buf_array\s*:=)[^;]*;",
                                      r'\g<1> (x"0102", x"0103", x"0104", x"EEEE");')]}

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
goto Drive X:
press RETURN
goto First.img
press RETURN
goto Zoom-in
press RETURN
press HELP
screen saved
drive_write 0 2 1 10
wait_saved 200
press HELP
goto Drive Y:
press RETURN
goto Second.img
press RETURN
goto CRT emulation
press RETURN
press HELP
screen saved_again
drive_read 1 0 4
drive_write 1 1 1 20
drive_write 0 3 1 30
wait_saved 200
screen end_of_work
"""]

FIRST, SECOND = pattern(1, 2048), pattern(150, 2048)


def card():
    sd = Card()
    sd.add_file("/m2m/First.img", FIRST)
    sd.add_file("/m2m/Second.img", SECOND)
    sd.add_settings()
    return sd


def check(run):
    sd = card()
    before, after = run.blocks_before(), run.blocks_after()
    mounts = [(drive, values["size"]) for drive, event, values in run.drives() if event == "mounted"]
    run.expect(mounts == [(0, 2048), (1, 2048)], "both images are mounted")
    reads = [values["data"] for _, event, values in run.drives() if event == "read"]
    run.expect(reads == [SECOND], "drive Y has the data of its file")
    run.expect(sd.read_file(after, "/m2m/First.img") == FIRST[:1024] + pattern(10, 512) + pattern(30, 512),
               "the first file has the two blocks that were written to drive X")
    run.expect(sd.read_file(after, "/m2m/Second.img") == SECOND[:512] + pattern(20, 512) + SECOND[1024:],
               "the second file has the block that was written to drive Y")

    size = len(sd.read_file(after, settings_path()))
    number = sd.numbers(settings_path())[0]
    run.expect(after[number][menu_line("HDMI: Zoom-in")] == 1 and after[number][menu_line("HDMI: CRT emulation")] == 1,
               "both settings are saved")
    run.expect(size >= 512 or not any(after[number][size:]),
               "nothing strange is behind the end of the file with the settings")
    files = sum((sd.numbers(path) for path in ("/m2m/First.img", "/m2m/Second.img", settings_path())), [])
    run.expect(all(after[number] == before.get(number, bytes(512)) for number in after if number not in files),
               "the folders and the file allocation table are untouched")
