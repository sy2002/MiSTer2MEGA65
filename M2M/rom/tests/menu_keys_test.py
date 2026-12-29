#!/usr/bin/env python3
"""Test of OPT_MENU_GETKEY (../options.asm), the keys of the options menu.

done by sy2002 in 2026 and licensed under GPL v3
"""

from menu_model import (KEY_CLOSE, KEY_DOWN, KEY_FIRST, KEY_LAST, KEY_MENUUP, KEY_SELALT, KEY_SELECT, KEY_UP, source,
                        words)
from testbed import compare, report, routine, run

# The names of the keys in ../sysdef.asm and what they do in the menu
KEYS = [("UP", KEY_UP), ("DOWN", KEY_DOWN), ("RETURN", KEY_SELECT), ("SPACE", KEY_SELALT), ("HELP", KEY_CLOSE),
        ("RUNSTOP", KEY_MENUUP), ("LEFT", KEY_FIRST), ("RIGHT", KEY_LAST)]


RET = "                RET\n"


def test():
    calls = [(["M2M$KEY_" + name], code) for name, code in KEYS]
    # No key is pressed, or keys that the menu does not use
    calls.append(([0, "M2M$KEY_F1", 0, "M2M$KEY_F3", "M2M$KEY_DOWN"], KEY_DOWN))
    code = routine("options.asm", "OPT_MENU_GETKEY").partition(RET)[0] + RET    # without its helpers
    got = run("menu_keys_test", files={
        "menu_keys.asm": code + source(words("KEYS", *(keys for keys, _ in calls)) + ["KEYS_END"])})
    got += [""] * (len(calls) - len(got))
    return ([compare(" ".join(str(key) for key in keys), ["%04X %04X" % (code, len(keys))], [line])
             for (keys, code), line in zip(calls, got)]
            + [compare("nothing else is printed", [], got[len(calls):])])


if __name__ == "__main__":
    report(test)
