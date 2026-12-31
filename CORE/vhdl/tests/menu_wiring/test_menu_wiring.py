#!/usr/bin/env python3
"""What the lines of the menu do in MEGA65_Core.

    test_menu_wiring.py [-v]

The number of a menu line is the number of its bit in the menu register, and mega65.vhd names
these numbers with constants (C_MENU_*). Nothing else checks that they fit to the text of the
menu. This test selects every line of the groups in MEANING and compares the ports of
MEGA65_Core with the meaning of the text. For the display mode of HDMI it also tries every
combination of the frequency, the two lists of modes and "Sync": the lines that the user does not
see keep their bits, and they must have no effect. And it looks at the picture on HDMI in each
display mode with each size of "Zoom-in": it has to be complete and to have the right shape.

It goes from each line of a group to each other line of the same group, in both orders in which
the firmware writes the bits:

* OPTM_CB_SEL (M2M/rom/options.asm) writes the lines of the group from the top to the bottom.
  If the user moves down, the old bit goes away first and for a moment no line is selected. If
  he moves up, two lines are selected.
* M2M$FORCE_MENU (M2M/rom/tools.asm) sets the new bit first.

All other ports have to stay as they are: a line that also switches something else is a mistake.
In between, no port may show a third value: for the display mode this would program the clock
generator of HDMI twice. The size of the menu is an exception. Its nine bits go to the framework as
they are, and the framework keeps the last size while there is none (test_av_wiring.py).

After power-on all bits are 0 until the firmware has read the settings. In this time each port has to
have the value of the line that is selected by default (OPTM_G_STDSEL). There are two exceptions.
Flicker-free waits for the settings, because the clocks of the core are just starting. And the lines
"Unmount on reset" are on by default, but their bits are 0 in this time. This does no harm: no drive has
a disk image yet.

At the end the bench resets the core: the drives whose line "Unmount on reset" is on have to lose their
image, and after a hard reset all of them.

Every constant C_MENU_* has to be the number of a line that this test knows, from MEANING, SWITCHES
or ACTIONS. The others have "(firmware)" in their comment, and then mega65.vhd must not use them.

@PORT-TODO: The tables below belong to the menu of the demo core. Write down what the lines of your
menu mean, by hand and not out of mega65.vhd.

-v prints what each line does. Prints "RESULT: PASS" or "RESULT: FAIL ..." as its last line.
Needs nvc.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

from fractions import Fraction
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
# the same ports. If a text is there twice, the label of its submenu stands in front of it.
MEANING = {
    "50 Hz": {"mode": "c_video_hdmi_16_9_50", "flicker": "1"},
    "60 Hz": {"mode": "c_video_hdmi_16_9_60", "flicker": "0"},
    "720p 50 Hz 16:9": {"mode": "c_video_hdmi_16_9_50"},
    "576p 50 Hz 4:3": {"mode": "c_video_hdmi_4_3_50"},
    "576p 50 Hz 5:4": {"mode": "c_video_hdmi_5_4_50"},
    "720p 60 Hz 16:9": {"mode": "c_video_hdmi_16_9_60"},
    "720p 59.94 Hz 16:9": {"mode": "c_video_hdmi_16_9_5994"},
    "480p 59.94 Hz 4:3": {"mode": "c_video_hdmi_720_5994"},
    "480p 59.94 Hz 5:4": {"mode": "c_video_hdmi_5_4_5994"},
    "800x600 60 Hz 4:3": {"mode": "c_video_svga_800_60"},
    "Sync: Off": {"mode": "c_video_hdmi_16_9_50", "flicker": "0"},
    "Sync: Flicker-free": {"mode": "c_video_hdmi_16_9_50", "flicker": "1"},
    "Sync: Raw": {"mode": "c_video_hdmi_16_9_50_raw", "flicker": "0"},
    "Size: 100%": {"size": "00"},                       # the number of the size in HDMI_VIEW of globals.vhd
    "Size: 90%": {"size": "01"},
    "Size: 80%": {"size": "10"},
    # overlay: clock cycles between two pulses of video_ce_ovl_o
    "Standard": {"scandoubler": "1", "retro": "0", "csync": "0", "overlay": "2"},
    "15 kHz with HS/VS": {"scandoubler": "0", "retro": "1", "csync": "0", "overlay": "4"},
    "15 kHz with CSYNC": {"scandoubler": "0", "retro": "1", "csync": "1", "overlay": "4"},
    # the numbers of the menu lines in audio_volume.vhd
    "Full Stereo": {"stereo": "0"},
    "Wide Stereo": {"stereo": "1"},
    "Narrow Stereo": {"stereo": "2"},
    "Mono": {"stereo": "3"},
}
MEANING.update({"Volume: %%s > %d%%" % (5 * step): {"volume": str(step)} for step in range(21)})
# The nine sizes of the menu: 100% is the lowest bit of the port
SIZES = ["100%", "94%", "88%", "81%", "75%", "69%", "63%", "56%", "50%"]
MEANING.update({"OSM: %s > " + size: {"scaling": "{:09b}".format(1 << bit)} for bit, size in enumerate(SIZES)})
IN_BETWEEN_IS_HARMLESS = ("scaling",)
WAITS_FOR_THE_SETTINGS = ("scaling", "flicker")
# Lines that only have a meaning while this line is selected as well
WHILE = {text: "60 Hz" for text in ("720p 60 Hz 16:9", "720p 59.94 Hz 16:9", "480p 59.94 Hz 4:3", "480p 59.94 Hz 5:4",
                                    "800x600 60 Hz 4:3")}
# The four choices that make up the mode of HDMI
HDMI = [("50 Hz", "60 Hz"), [text for text in MEANING if " 50 Hz " in text], list(WHILE), ("Sync: Off", "Sync: Flicker-free", "Sync: Raw")]
# Single lines: (text, port, value while the line is off, while it is on)
SWITCHES = [("Zoom-in", "zoom", "0", "1"), ("Audio improvements", "filter", "0", "1"), ("DVI (no sound)", "dvi", "0", "1"),
            ("White ball", "ball", "ee4020", "ffffff"), ("Paddle: %s", "paddle", "0", "1"),
            ("Unmount X on reset", "unmount", "000", "001"), ("Unmount Y on reset", "unmount", "000", "010"),
            ("Unmount Z on reset", "unmount", "000", "100")]
# Lines that start something: (text, a number that each rising edge of the bit makes larger by one, what has changed then).
# The game of the demo core waits for the button after power-on.
ACTIONS = [("New game", "games", {"ended": "false"})]
# The picture of the core without "Zoom-in" and with it: (columns, lines, shape)
WHOLE, ZOOMED = (720, 288, Fraction(4, 3)), (720, 216, Fraction(16, 9))
PIXELS = {"720p": (1280, 720), "576p": (720, 576), "480p": (720, 480), "800x600": (800, 600)}       # of an HDMI mode


def name_lines(lines):
    """{number: text}, with the label of the submenu in front if MEANING has it like this."""
    names, around = {}, [""]
    for number, (text, entry) in enumerate(lines):
        text = text.strip()
        if text:
            names[number] = around[-1] + text if around[-1] + text in MEANING else text
        if entry & SUBMENU and entry & 0xFF:
            around.pop()
        elif entry & SUBMENU:
            around.append(text + " > ")
    return names


def check_numbers(text, known):
    """Is each constant C_MENU_* of mega65.vhd the number of a line that the test knows?"""
    source, errors = read(os.path.join(CORE, "mega65.vhd")), []
    code = re.sub(r"--.*", "", source)
    constants = re.findall(r"(?mi)^\s*constant\s+(C_MENU_\w+)\s*:\s*natural\s*:=\s*(\d+)\s*;(.*)", source)
    for name, number, comment in constants:
        line = text.get(int(number), "no line at all")
        if "(firmware)" in comment:
            if len(re.findall(r"(?i)\b%s\b" % name, code)) > 1:
                errors.append("%s is in use in mega65.vhd, but its comment says that only the firmware uses it" % name)
        elif int(number) not in known:
            errors.append("%s is %s, and this is the line \"%s\". Correct the number, or add the line to this test"
                          % (name, number, line))
    return errors if constants else ["mega65.vhd has no constant C_MENU_*"]


def hdmi_modes():
    """What the lines for HDMI mean together: [(lines, meaning)]"""
    result = []
    for rate, mode_50, mode_60, sync in itertools.product(*HDMI):
        mode = MEANING[mode_50 if rate == "50 Hz" else mode_60]["mode"]
        raw, flicker = rate == "50 Hz" and sync == "Sync: Raw", rate == "50 Hz" and sync == "Sync: Flicker-free"
        result.append(((rate, mode_50, mode_60, sync), {"mode": mode + "_raw" * raw, "flicker": str(int(flicker))}))
    return result


def largest(mode, shape):
    """Columns and rows of the largest picture with this shape. The last word of the line is the shape of the display."""
    width, height = PIXELS[mode.split()[0]]
    wide = shape / Fraction(*map(int, mode.split()[-1].split(":")))
    return (width, height / wide) if wide > 1 else (width * wide, height)


def views():
    """The picture in each mode with each size of "Zoom-in": [(lines, meaning, columns and rows on HDMI)]"""
    result = []
    for mode, sync, size in itertools.product(HDMI[1] + HDMI[2], ("Sync: Off", "Sync: Raw"), [text for text in MEANING if "Size: " in text]):
        rate = "60 Hz" if mode in WHILE else "50 Hz"
        meaning = {"mode": MEANING[mode]["mode"] + "_raw" * (rate == "50 Hz" and sync == "Sync: Raw")}
        result.append(((rate, mode, sync, size), dict(meaning, zoom="0"), largest(mode, WHOLE[2])))
        # The scaler only makes pictures larger. When a part of the largest picture has fewer columns or rows than the
        # window of the core, HDMI shows the left part of the window and drops the rest. So the line has no effect then
        columns, rows = largest(mode, ZOOMED[2])
        part = Fraction(int(re.search(r"\d+", size).group()), 100)
        fits = columns * part >= ZOOMED[0] and rows * part >= ZOOMED[1]
        result.append(((rate, mode, sync, "Zoom-in", size), dict(meaning, zoom="1", size=MEANING[size]["size"] if fits else "00"),
                       (columns * part, rows * part) if fits else (columns, rows)))
    return result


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
        text = name_lines(lines)
        number_of = {name: number for number, name in text.items()}
        groups = {}
        for number, (_, entry) in enumerate(lines):
            if entry & 0xFF not in (0, 0xFF) and not entry & (SINGLESEL | HELP | SUBMENU):
                groups.setdefault(entry & 0xFF, []).append(number)
        checked = [group for group in groups.values() if any(text[line] in MEANING for line in group)]
        for group in checked:
            errors += ["the test does not know the line \"%s\"" % text[line] for line in group
                       if text[line] not in MEANING]
        errors += ["config.vhd has no line \"%s\"" % name for name in
                   list(MEANING) + [line[0] for line in SWITCHES + ACTIONS] if name not in number_of]
        if errors or not checked:
            raise Failure("\n".join(errors) or "the menu has no line that this test knows")
        errors += check_numbers(text, set(sum(checked, []) + [number_of[line[0]] for line in SWITCHES + ACTIONS]))

        # Everything in one long run. A step is a few writes, and then the ports have to have the wanted values. In
        # between, they may only have these and the ones from before.
        writes, plan = [], []

        def write(bits, what="", wanted={}, before=None):
            plan.append((len(writes), len(writes) + len(bits), what, wanted, before))
            writes.extend(bits)

        write([(line, int(bool(lines[line][1] & STDSEL))) for group in checked for line in group])     # the default settings
        for group in checked:
            context = number_of.get(WHILE.get(text[group[0]]))
            write([(context, 1)] if context else [])
            for old, new in itertools.permutations(group, 2):
                for bits in changes(old, new, group):
                    # start from the old line, without a check of what happens in between
                    write([(line, 0) for line in group if line != old] + [(old, 1)], text[old], MEANING[text[old]])
                    write(bits, "from \"%s\" to \"%s\"" % (text[old], text[new]), MEANING[text[new]], MEANING[text[old]])
            # leave the default, so that the next group finds it
            default = next(line for line in group if lines[line][1] & STDSEL)
            write([(line, int(line == default)) for line in group] + ([(context, 0)] if context else []))
        for selected, wanted in hdmi_modes():
            bits = [(number_of[name], int(name in selected)) for name in sum(map(list, HDMI), [])]
            write(bits, " + ".join(selected), wanted)
        pictures, choices = {}, sum(map(list, HDMI), ["Zoom-in"] + [text for text in MEANING if "Size: " in text])
        for selected, wanted, rectangle in views():
            write([(number_of[name], int(name in selected)) for name in choices])
            write([], " + ".join(selected), wanted)
            pictures[len(plan) - 1] = rectangle
        write([(number_of[name], int(bool(lines[number_of[name]][1] & STDSEL))) for name in choices])       # the default again
        for name, port, off, on in SWITCHES:
            write([(number_of[name], 1)], "\"%s\" on" % name, {port: on})
            write([(number_of[name], 0)], "\"%s\" off" % name, {port: off})
        for name, counter, changes_to in ACTIONS:
            for times in ("1", "2"):
                write([(number_of[name], 1)], "\"%s\"" % name, dict(changes_to, **{counter: times}))
                write([(number_of[name], 0)], "\"%s\" ends" % name, dict(changes_to, **{counter: times}))

        box = CoreBox(os.path.join(build, "core"))
        box.write("menu.txt", "".join("%d %d\n" % bit for bit in writes))
        box.write("unmount.txt", " ".join("%d" % number_of[name] for name, port, _, _ in SWITCHES if port == "unmount") + "\n")
        box.compile(os.path.join(HERE, "tb_menu_wiring.vhd"))
        output = box.run("tb_menu_wiring")
        ports = {}                                                     # step: all values that were seen, in their order
        for number, values in re.findall(r"^STEP (\d+) (.*)", output, re.M):
            ports.setdefault(int(number), []).append(dict(value.split("=") for value in values.lower().split()))
        if len(ports) <= len(writes):
            raise Failure("the bench stopped after %d of %d writes" % (len(ports) - 1, len(writes)))
        for group in checked:
            for line in group:
                for port, value in MEANING[text[line]].items() if lines[line][1] & STDSEL and text[line] not in WHILE else ():
                    if ports[0][-1][port] != value and port not in WAITS_FOR_THE_SETTINGS:
                        errors.append("after power-on %s is %s, but \"%s\" is selected by default" % (
                            port, ports[0][-1][port], text[line]))

        # The picture on HDMI, as the framework calculates it from the mode, the zoom and the number of the size
        rectangles = {(mode.lower(), zoom, size): (int(columns), int(rows)) for mode, zoom, size, columns, rows in
                      re.findall(r"^PICTURE (\w+) (\d) (\d) (\d+) (\d+)$", output, re.M)}
        for number, wanted in pictures.items():
            _, last, what, _, _ = plan[number]
            final = ports[last][-1]
            got = rectangles[final["mode"], final["zoom"], str(int(final["size"], 2))]
            if any(abs(one - other) > 1 for one, other in zip(got, wanted)):               # one pixel for the rounding
                errors.append("%s: the picture on HDMI has %d x %d pixels, wanted %d x %d" % (what, *got, *wanted))

        for name, _, changes_to in ACTIONS:
            errors += ["after power-on %s is %s already, without \"%s\"" % (port, value, name)
                       for port, value in changes_to.items() if ports[0][-1][port] == value]

        told = set()
        for first, last, what, wanted, before in plan:
            final = ports[last][-1]
            for port in final if last > first and wanted else ():
                strange = [state[port] for number in range(first + 1, last + 1) for state in ports[number]
                           if state[port] != ports[first][-1][port]]
                if port not in wanted and strange:
                    errors.append("%s: it also changes %s from %s to %s" % (what, port, ports[first][-1][port], strange[0]))
            for port, value in wanted.items():
                if final[port] != value:
                    errors.append("%s: %s is %s, wanted %s" % (what, port, final[port], value))
                if before and port not in IN_BETWEEN_IS_HARMLESS:
                    seen = [state[port] for number in range(first + 1, last + 1) for state in ports[number]]
                    strange = [value for value in seen if value not in (wanted[port], before[port])]
                    if strange:
                        errors.append("%s: %s is %s in between" % (what, port, strange[0]))
            if verbose and wanted and not before and what not in told:
                told.add(what)
                print("%-74s %s" % (what, " ".join("%s=%s" % item for item in wanted.items())))
        print("%d groups with %d lines, %d switches, %d actions, %d combinations of the lines for HDMI, %d changes" % (
            len(checked), sum(len(group) for group in checked), len(SWITCHES), len(ACTIONS), len(hdmi_modes()), len(plan)))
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
