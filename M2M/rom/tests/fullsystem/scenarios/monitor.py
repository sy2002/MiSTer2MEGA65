"""Run/Stop + Cursor Up + Help leads into the QNICE Monitor, and its command C R back into the Shell."""

SESSIONS = ["""
reset
ready 100
press SPACE
keys RUNSTOP+UP
wait_ms 2
keys RUNSTOP+UP+HELP
wait_uart 50 QMON>
keys NONE
send ME8000
wait_uart 50 QMON>
send CR{_START_MON_GO}
ready 100
press HELP
screen menu
"""]


def check(run):
    run.expect("QMON>" in run.serial, "the Monitor shows its prompt")
    run.expect("MEMORY/EXAMINE" in run.serial.upper(), "the Monitor obeys a command")
    run.expect("Demo Headline A" in run.screen("menu"), "back in the Shell, Help opens the menu")
