"""A menu with more lines than OPTM_DY stops the Shell with a message at the start.

The Shell takes the highest view, the main menu or a submenu. In a menu with dependent
lines it subtracts the number of lines that are hidden at any time, whatever the user
selects: see _HLP_HEIGHT in M2M/rom/options.asm. The error code is the result."""

# The highest view of the demo core is the submenu of the volume with 30 lines. At least 5 lines are always hidden: with
# "50 Hz" the display modes for 60 Hz.
LINES = 30 - 5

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
