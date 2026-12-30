"""A menu with more lines than OPTM_DY stops the Shell with a message at the start.

The Shell counts the lines of the main menu and of each submenu. The error code is
the number of lines."""

LINES = 24                              # of the main menu of the demo core; a submenu counts as one line

PATCHES = {"CORE/vhdl/config.vhd": [(r"(constant OPTM_DY\s*:\s*natural\s*:=\s*)\d+;", r"\g<1>5;")]}

SESSIONS = ["""
reset
wait_uart 100 QMON>
screen stopped
"""]


def check(run):
    screen = run.screen("stopped")
    run.expect("Increase OPTM_DY" in screen, "the screen tells what is wrong")
    run.expect("Increase OPTM_DY" in run.fatal(), "the serial line tells it as well", run.fatal())
    run.expect(run.fatal().endswith("Error code: %04X" % LINES), "the error code is the number of lines", run.fatal()[-16:])
    run.expect(run.csr("stopped")["reset"] == 1, "the core does not start")
