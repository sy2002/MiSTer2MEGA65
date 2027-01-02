"""The core starts behind the welcome screen or after it, as RESET_KEEP says, and gets the keys only when it may.

First start: RESET_KEEP = true. The core stays in reset until Space has closed the welcome screen. Keyboard and
joysticks are connected all the time, so that it knows which keys are down when it leaves the reset.
Second start: RESET_KEEP = false. The core runs behind the welcome screen, and the three switches ..._AT_RESET = false
keep keyboard and joysticks away from it until the welcome screen is closed.
Both switch the welcome screen on (WELCOME_ACTIVE), also in a core that shows none."""

SPEEDUP = 1024                          # most of a start is the wait for the SD card, and nothing here depends on times


def settings(keep):
    return {"CORE/vhdl/config.vhd": [(r"(constant %s\s*:\s*boolean\s*:=\s*)\w+;" % name, r"\g<1>%s;" % value) for name, value in
                                     (("WELCOME_ACTIVE", "true"), ("RESET_KEEP", keep), ("KEYBOARD_AT_RESET", "false"),
                                      ("JOY_1_AT_RESET", "false"), ("JOY_2_AT_RESET", "false"))]}


PATCHES = [settings("true"), settings("false")]

SESSIONS = ["""
reset
ready 100
screen welcome
press SPACE
screen running
"""] * 2


def check(run):
    def inputs(session, screen):
        return [session.csr(screen)[name] for name in ("keyboard", "joy1", "joy2")]
    keep, release = run.sessions
    for start, session in (("RESET_KEEP = true: ", keep), ("RESET_KEEP = false: ", release)):
        run.expect("Press Space to continue." in session.screen("welcome"), start + "the welcome screen of config.vhd is there")
        run.expect(not session.screen("running").shown, start + "Space switches the welcome screen off")
        run.expect([session.csr("running")[name] for name in ("reset", "pause")] == [0, 0], start + "then the core runs")
        run.expect(inputs(session, "running") == [1, 1, 1], start + "then keyboard and joysticks are connected")
    run.expect(keep.csr("welcome")["reset"] == 1, "RESET_KEEP = true: the core is in reset behind the welcome screen")
    run.expect(inputs(keep, "welcome") == [1, 1, 1], "RESET_KEEP = true: keyboard and joysticks are connected from the start")
    run.expect(release.csr("welcome")["reset"] == 0, "RESET_KEEP = false: the core runs behind the welcome screen")
    for name, value in zip(("the keys", "joystick 1", "joystick 2"), inputs(release, "welcome")):
        run.expect(value == 0, "RESET_KEEP = false: the core does not get %s of the welcome screen" % name)
