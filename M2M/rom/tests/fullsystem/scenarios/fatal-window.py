"""A menu window that is higher than the screen stops the Shell with a message at the start."""

PATCHES = {"CORE/vhdl/config.vhd": [(r"(constant OPTM_DY\s*:\s*natural\s*:=\s*)\d+;", r"\g<1>60;")]}

SESSIONS = ["""
reset
wait_uart 40 QMON>
screen stopped
"""]


def check(run):
    screen = run.screen("stopped")
    run.expect("OPTM_CHK_WIN" in screen and "OPTM_DY" in screen, "the screen tells what is wrong")
    run.expect("OPTM_CHK_WIN" in run.fatal() and "OPTM_DY" in run.fatal(), "the serial line tells it as well", run.fatal())
    # The full screen is the window of the message, and rows are its lines without the frame
    run.expect(run.fatal().endswith("Error code: %04X" % len(screen.rows)), "the error code is the largest OPTM_DY that fits",
               run.fatal()[-16:])
    run.expect(run.csr("stopped")["reset"] == 1, "the core does not start")
