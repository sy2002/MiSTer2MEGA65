#!/usr/bin/env python3
"""Settings of the core that both outputs share arrive at the right place.

    test_av_wiring.py

Runs tb_av_wiring.vhd with the real framework.vhd and av_pipeline.vhd. The head of the bench
says what it checks.

Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import re
import shutil
import sys
import tempfile

import stage


def main():
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-av-wiring.")
    try:
        bench = stage.Stage(build)
        # Without this the logic that moves the analog picture is not there
        bench.change("globals.vhd", r"(?m)^constant VGA_ADJUST\s*:\s*boolean\s*:=[^;]*;",
                     "constant VGA_ADJUST : boolean := true;")
        bench.compile_framework(["framework", "av_pipeline"])
        bench.compile("tb_av_wiring.vhd")
        output = bench.run("tb_av_wiring")
        errors += re.findall(r"FAIL (.*)", output)
        if "CHECKED, 0 errors" not in output and not errors:
            errors.append("the bench did not end:\n" + output[-1000:])
    except stage.Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(build)
    for error in errors:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
