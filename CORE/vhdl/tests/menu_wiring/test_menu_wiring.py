#!/usr/bin/env python3
"""What the lines of the menu do in MEGA65_Core.

    test_menu_wiring.py [-v]

The number of a menu line is the number of its bit in the menu register, and mega65.vhd names
these numbers with constants (C_MENU_*). Nothing else checks that they fit to the text of the
menu. This test selects every line of the groups in MEANING and compares the ports of
MEGA65_Core with the meaning of the text.

It goes from each line of a group to each other line of the same group, in both orders in which
the firmware writes the bits:

* OPTM_CB_SEL (M2M/rom/options.asm) writes the lines of the group from the top to the bottom.
  If the user moves down, the old bit goes away first and for a moment no line is selected. If
  he moves up, two lines are selected.
* M2M$FORCE_MENU (M2M/rom/tools.asm) sets the new bit first.

In between, no port may show a third value: for the display mode this would program the clock
generator of HDMI twice. The size of the menu is an exception. Its nine bits go to the framework as
they are, and the framework keeps the last size while there is none (test_av_wiring.py).

After power-on all bits are 0 until the firmware has read the settings. In this time each port has to
have the value of the line that is selected by default (OPTM_G_STDSEL).

Every constant C_MENU_* has to be the number of a line that this test knows: from MEANING, SWITCHES
or ELSEWHERE.

-v prints what each line does. Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line.
Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import itertools
import os
import re
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
from core_box import CORE, CoreBox, Failure, HELP, SINGLESEL, STDSEL, SUBMENU, menu_lines, read  # noqa: E402

# The text of a line in config.vhd and the ports that it decides about. All lines of a group have
# the same ports.
MEANING = {
    " 720p 50 Hz 16:9": {"mode": "c_video_hdmi_16_9_50"},
    " 720p 60 Hz 16:9": {"mode": "c_video_hdmi_16_9_60"},
    " 720p 59.94 Hz 16:9": {"mode": "c_video_hdmi_16_9_5994"},
    " 576p 50 Hz 4:3": {"mode": "c_video_hdmi_4_3_50"},
    " 576p 50 Hz 5:4": {"mode": "c_video_hdmi_5_4_50"},
    " 720x480 59.94 Hz": {"mode": "c_video_hdmi_720_5994"},
    " 800x600 60 Hz": {"mode": "c_video_svga_800_60"},
    # overlay: clock cycles between two pulses of video_ce_ovl_o
    " Standard": {"scandoubler": "1", "retro": "0", "csync": "0", "overlay": "2"},
    " 15 kHz with HS/VS": {"scandoubler": "0", "retro": "1", "csync": "0", "overlay": "4"},
    " 15 kHz with CSYNC": {"scandoubler": "0", "retro": "1", "csync": "1", "overlay": "4"},
}
# The nine sizes of the menu: 100% is the lowest bit of the port
SIZES = ["100%", "94%", "88%", "81%", "75%", "69%", "63%", "56%", "50%"]
MEANING.update({" " + size: {"scaling": "{:09b}".format(1 << bit)} for bit, size in enumerate(SIZES)})
IN_BETWEEN_IS_HARMLESS = ("scaling",)
# Single lines: (text, port, value while the line is off, while it is on)
SWITCHES = [(" HDMI: CRT emulation", "polyphase", "0", "1"), (" HDMI: Zoom-in", "zoom", "0", "1"),
            (" Audio improvements", "filter", "0", "1")]
# Lines without a port that this bench could watch. Only their numbers are compared with the text.
ELSEWHERE = {
    "C_MENU_FLICKER_FREE": " HDMI: Flicker-free",     # selects a clock: see CORE/vhdl/tests/flicker_free
    "C_MENU_REMEMBER_X": " Remember Drive X",         # only for the firmware
}


def check_numbers(text, known):
    """Is each constant C_MENU_* of mega65.vhd the number of a line that the test knows?"""
    errors = []
    constants = re.findall(r"(?mi)^\s*constant\s+(C_MENU_\w+)\s*:\s*natural\s*:=\s*(\d+)\s*;",
                           read(os.path.join(CORE, "mega65.vhd")))
    for name, number in constants:
        line = text.get(int(number), "no line at all")
        if line != ELSEWHERE.get(name, line) or (name not in ELSEWHERE and int(number) not in known):
            errors.append("%s is %s, and this is the line \"%s\". Correct the number, or add the line to this test"
                          % (name, number, line))
    return errors if constants else ["mega65.vhd has no constant C_MENU_*"]


def changes(old, new, group):
    """Both orders in which the firmware writes the bits of a group."""
    from_top = [(line, 1 if line == new else 0) for line in sorted(group)]
    return [from_top, [(new, 1), (old, 0)]]


def main():
    verbose = "-v" in sys.argv[1:]
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-menu-wiring.")
    try:
        lines = menu_lines()
        text = {number: line for number, (line, _) in enumerate(lines)}
        groups = {}
        for number, (line, entry) in enumerate(lines):
            if entry & 0xFF not in (0, 0xFF) and not entry & (SINGLESEL | HELP | SUBMENU):
                groups.setdefault(entry & 0xFF, []).append(number)
        checked = [group for group in groups.values() if any(text[line] in MEANING for line in group)]
        for group in checked:
            errors += ["the test does not know the line \"%s\"" % text[line] for line in group
                       if text[line] not in MEANING]
        if errors:
            raise Failure("\n".join(errors))
        missing = [name for name, _, _, _ in SWITCHES if name not in text.values()]
        if missing or not checked:
            raise Failure("there is no line %s" % missing)
        errors += check_numbers(text, set(sum(checked, []) + [line for line in text if text[line] in [
            name for name, _, _, _ in SWITCHES]]))

        # Everything in one long run: steps are (bits to write, line that is left, line that is selected)
        writes, plan = [], []

        def write(bits, old, new):
            plan.append((len(writes), len(writes) + len(bits), old, new))
            writes.extend(bits)

        for group in checked:
            for old, new in itertools.permutations(group, 2):
                for bits in changes(old, new, group):
                    # start from the old line, without a check of what happens in between
                    write([(line, 0) for line in group if line != old] + [(old, 1)], None, old)
                    write(bits, old, new)
        for name, _, _, _ in SWITCHES:
            line = next(number for number in text if text[number] == name)
            write([(line, 1)], None, line)
            write([(line, 0)], line, None)

        box = CoreBox(os.path.join(build, "core"))
        box.write("menu.txt", "".join("%d %d\n" % bit for bit in writes))
        box.compile(os.path.join(HERE, "tb_menu_wiring.vhd"))
        output = box.run("tb_menu_wiring")
        ports = {}                                                     # step: all values that were seen, in their order
        for number, values in re.findall(r"^STEP (\d+) (.*)", output, re.M):
            ports.setdefault(int(number), []).append(dict(value.split("=") for value in values.split()))
        if len(ports) <= len(writes):
            raise Failure("the bench stopped after %d of %d writes" % (len(ports) - 1, len(writes)))
        for group in checked:
            for line in group:
                for port, value in MEANING[text[line]].items() if lines[line][1] & STDSEL else ():
                    if ports[0][-1][port].lower() != value and port not in IN_BETWEEN_IS_HARMLESS:
                        errors.append("after power-on %s is %s, but \"%s\" is selected by default" % (
                            port, ports[0][-1][port], text[line]))

        switches = {name: (port, off, on) for name, port, off, on in SWITCHES}
        told = set()
        for first, last, old, new in plan:
            line = new if new is not None else old
            final = ports[last][-1]
            if text[line] in switches:
                port, off, on = switches[text[line]]
                wanted = {port: on if new is not None else off}
            else:
                wanted = MEANING[text[line]]
            for port, value in wanted.items():
                if final[port].lower() != value:
                    errors.append("\"%s\": %s is %s, wanted %s" % (text[line], port, final[port], value))
                if old is not None and new is not None and port not in IN_BETWEEN_IS_HARMLESS:
                    before = MEANING[text[old]][port]
                    seen = [state[port].lower() for number in range(first + 1, last + 1) for state in ports[number]]
                    strange = [value for value in seen if value not in (wanted[port], before)]
                    if strange:
                        errors.append("from \"%s\" to \"%s\": %s is %s in between" % (text[old], text[new], port, strange[0]))
            if verbose and old is None and new is not None and line not in told:
                told.add(line)
                print("%3d %-22s %s" % (line, text[line], " ".join("%s=%s" % item for item in wanted.items())))
        print("%d groups with %d lines and %d switches, %d changes" % (
            len(checked), sum(len(group) for group in checked), len(SWITCHES), len(plan)))
    except Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(build)
    errors = list(dict.fromkeys(errors))
    for error in errors[:12]:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
