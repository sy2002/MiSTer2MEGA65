#!/usr/bin/env python3
"""The genlock of the raw HDMI modes: hdmi_genlock.vhd and hdmi_genlock_ref.vhd.

    test_genlock.py quick        480p with a few starts and disturbances, and a synthesis with
                                 GHDL that must not find a latch or a divider (a minute)
    test_genlock.py full         all timings with all starts and disturbances, and the closed
                                 loop with interlace and small pictures (hours)
    test_genlock.py loop [n]     only the closed loop, or only timing n of it
    test_genlock.py mutants      broken copies of both files, each has to fail (20 minutes)
    test_genlock.py <n> [set]    only timing n of C_MODES in tb_hdmi_genlock_pkg.vhd, with all cases
                                 or with the set near (as in "quick"), starts or disturb

Two benches do the work:

* tb_hdmi_genlock.vhd compares hdmi_genlock.vhd, clock by clock, with a model of its
  control law and of the output timing of the scaler.
* tb_hdmi_genlock_core.vhd closes the loop with hdmi_genlock_ref.vhd and a core that is
  interlaced or fills only a part of the HDMI frame.

The real scaler with a picture is in ../hdmi/test_genlock_picture.py.

-v prints everything that the benches report. Prints "RESULT: PASS" or "RESULT: FAIL ..."
as its last line. Needs nvc and, for "quick", GHDL (the environment variables NVC and
GHDL, otherwise the programs on the path).

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
AV = os.path.join(ROOT, "M2M", "vhdl", "av_pipeline")
GENLOCK = "hdmi_genlock.vhd"
REF = "hdmi_genlock_ref.vhd"
LAW = "tb_hdmi_genlock"
LOOP = "tb_hdmi_genlock_core"
MODES = 6                       # entries of C_MODES
LOOP_MODES = (3, 0, 2)          # 480p, 720p at 50 Hz and at 59.94 Hz

VERBOSE = False


class Failure(Exception):
    pass


class Bench:
    """Both benches, compiled with the two files or with a broken copy of one of them."""

    def __init__(self, folder, broken=None):
        self.folder = folder
        os.makedirs(folder)
        sources = []
        for name in (GENLOCK, REF):
            path = os.path.join(AV, name)
            if broken and broken[0] == name:
                text = open(path, encoding="utf-8").read()
                for old, new in broken[1]:
                    if text.count(old) != 1:
                        raise Failure("%s: found %d times, not once: %s" % (name, text.count(old), old))
                    text = text.replace(old, new)
                path = os.path.join(folder, name)
                with open(path, "w", encoding="utf-8") as output:
                    output.write(text)
            sources.append(path)
        sources += [os.path.join(HERE, name + ".vhd") for name in (
            "tb_ascal_timing_pkg", "tb_hdmi_genlock_pkg", LAW, LOOP)]
        self.nvc("-a", *sources)

    def nvc(self, *arguments):
        done = subprocess.run([os.environ.get("NVC") or "nvc", "--std=2008"] + list(arguments), cwd=self.folder,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        if done.returncode != 0 and arguments[0] != "-r":
            raise Failure("nvc %s\n%s" % (" ".join(arguments), done.stdout[-3000:]))
        return done.stdout

    def run(self, top, **generics):
        """Run a bench. Return its reports and the first error, or None."""
        self.nvc("-e", *(["-gG_%s=%s" % (name.upper(), str(value).lower() if isinstance(value, bool) else value)
                          for name, value in generics.items()] + [top]))
        output = self.nvc("-r", top)
        reports = re.findall(r"(TB[:_].*)", output)
        if VERBOSE:
            print("\n".join("   " + re.sub(r" +", " ", report) for report in reports))
        if "TB: RESULT PASS" in reports:
            return reports, None
        errors = [report for report in reports if report.startswith("TB_ERROR")] or re.findall(
            r"\*\* (?:Fatal|Error): (.*)", output) or ["the simulation did not finish: " + output[-1000:]]
        return reports, re.sub(r" +", " ", errors[0])


def summary(name, reports, error, errors):
    if error:
        print("%s: %s" % (name, error))
        errors.append("%s: %s" % (name, error))
        return
    facts = [re.sub(r" +", " ", report[4:]) for report in reports if "longest pull-in of a start" in report or
             "reader behind writer" in report]
    print("%s: ok" % name)
    for fact in facts:
        print("   " + fact)


def synthesis(folder, errors):
    """GHDL makes hardware of both files, without a latch and without a division by a signal, which is too
    slow for the pixel clock. Copies with one of them have to be found."""
    latch = (("\nbegin\n\n   htotal_o ", "\n   signal kept : std_logic;\nbegin\n\n   kept <= hs_i when vs_i = '1';\n\n   htotal_o "),)
    divider = ((" <= (target_i - d) / 2;", " <= (target_i - d) / frames;"),)
    ghdl = os.environ.get("GHDL") or "ghdl"
    for name, change, defect in ((GENLOCK, (), ""), (REF, (), ""), (GENLOCK, latch, " with a latch"),
                                 (GENLOCK, divider, " with a division by a signal")):
        text = open(os.path.join(AV, name), encoding="utf-8").read()
        for old, new in change:
            if text.count(old) != 1:
                raise Failure("%s does not look as expected" % name)
            text = text.replace(old, new)
        place = tempfile.mkdtemp(dir=folder)
        with open(os.path.join(place, name), "w", encoding="utf-8") as output:
            output.write(text)
        log = ""
        for step in (["-a", "--std=08", name], ["--synth", "--std=08", "--out=verilog", name[:-4]]):
            done = subprocess.run([ghdl] + step, cwd=place, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  universal_newlines=True)
            log += done.stdout
        # done.stdout is Verilog now, for example: n81 = $signed(n79) / $signed(32'b00000000000000000000000000000010)
        division = re.search(r".* [/%] (?!(\$signed\()?\d+'b).*", done.stdout)
        clean = done.returncode == 0 and "latch" not in log.lower() and not division
        print("synthesis of %s%s: %s" % (name, defect, "clean" if clean else "a problem is found"))
        if clean == bool(defect):
            errors.append("synthesis of %s: %s" % (name, division.group(0) if division else log[-1000:]))


# name: (file, [(text, replacement)], bench, generics). The timing 3 is 480p, the fastest one.
NO_REF = """               if good /= C_LOCK_FRAMES and (half_i = '0' or missed = '1') then
                  stretch <= 0;
               end if;"""
WINDOW = "               if d + frames * C_K_MAX >= target_i and d < target_i + band_i then"
STARTS = dict(mode=3, set="starts", failfast=True)
DISTURB = dict(mode=3, set="disturb", failfast=True)
MUTANTS = {
    "target_i + band_i counts as inside the band": (GENLOCK, [(
        "            elsif d < target_i + band_i then", "            elsif d <= target_i + band_i then")], LAW, STARTS),
    "no stretch above the band": (GENLOCK, [(
        "            else\n               stretch <= C_K_MAX;", "            else\n               stretch <= 0;")], LAW, STARTS),
    "the stretch lines begin with index 1": (GENLOCK, [(
        "               idx := 0;", "               idx := 1;")], LAW, STARTS),
    "one stretch line too many gets the extra clock": (GENLOCK, [(
        "            elsif idx < stretch mod C_LINES then", "            elsif idx <= stretch mod C_LINES then")], LAW, STARTS),
    "every line after the vsync is stretched": (GENLOCK, [(
        "               idx := line_idx + 1;", "               idx := line_idx;")], LAW, STARTS),
    "htotal_o is not limited": (GENLOCK, [(
        "                C_HTOTAL_MAX             when htotal_i + extra > C_HTOTAL_MAX else\n", "")], LAW, DISTURB),
    "locked after 7 frames": (GENLOCK, [("good = C_LOCK_FRAMES else '0';", "good >= C_LOCK_FRAMES - 1 else '0';")], LAW, STARTS),
    "a measurement without a new reference is used": (GENLOCK, [(
        "            valid   := ref_new = '1' and d /= C_CNT_MAX;", "            valid   := d /= C_CNT_MAX;")], LAW, DISTURB),
    "a reference in the clock of the measurement is lost": (GENLOCK, [(
        "            ref_new <= ref_i;  ", "            ref_new <= '0';  ")], LAW, STARTS),
    "rst_i does not end a long line": (GENLOCK, [(
        "            line_idx <= C_LINES;\n            extra    <= 0;", "            line_idx <= C_LINES;")], LAW, DISTURB),
    "htotal_o follows enable_i one clock late": (GENLOCK, [(
        "   htotal_o  <= htotal_i                 when enable_i = '0' else", "   htotal_o  <=")], LAW, DISTURB),
    "the distance is one clock short": (GENLOCK, [(
        "            cnt     <= 1;", "            cnt     <= 0;")], LAW, STARTS),
    "largest stretch 4095": (GENLOCK, [(
        "   constant C_K_MAX       : natural := 4080;", "   constant C_K_MAX       : natural := 4095;")], LAW, STARTS),
    "the lock window is one clock too small": (GENLOCK, [(
        WINDOW, WINDOW.replace("C_K_MAX >=", "C_K_MAX - 1 >="))], LAW, STARTS),
    "enable_i does not clear the armed measurement": (GENLOCK, [(
        "            armed    <= '0';\n", "            if rst_i = '1' then\n               armed <= '0';\n            end if;\n")],
        LAW, DISTURB),
    "no flywheel": (GENLOCK, [(NO_REF, "               stretch <= 0;")], LAW, dict(DISTURB, mode=2)),
    "a missing reference clears the lock counter": (GENLOCK, [(
        "            if valid then\n" + WINDOW, "            if not valid then\n               good <= 0;\n            else\n" + WINDOW)],
        LAW, DISTURB),
    "the stretch is held without a lock": (GENLOCK, [(
        "good /= C_LOCK_FRAMES and (half_i = '0' or missed = '1')", "false")], LAW, dict(DISTURB, mode=2)),
    "a missing reference counts as good": (GENLOCK, [(
        "            if valid then\n" + WINDOW, "            if true then\n" + WINDOW.replace("if d", "if not valid or (d").replace(" then", ") then"))],
        LAW, DISTURB),
    "a measurement in every line": (GENLOCK, [("            armed   <= '0';\n", "")], LAW, STARTS),
    # interlace and the target
    "both fields are followed": (REF, [(
        "interlaced := field_i xor field_last;", "interlaced := '0';")], LOOP, dict(mode=2, last=0)),
    "one field is followed, with all of the correction in each frame": (GENLOCK, [(
        "               frames := 2;", "               frames := 1;"), (
        " <= (target_i - d) / 2;", " <= target_i - d;")], LOOP, dict(mode=2, last=0)),
    "no reference while the field flag stays 1": (REF, [(
        "ref        <= not (interlaced and field_i);", "ref        <= not field_i;")], LOOP, dict(mode=3, first=2, last=2)),
    "always 2.0 ms": (REF, [("if need > 2 * clk_khz_i then", "if false then")], LOOP, dict(mode=3, first=3, last=3)),
    "the core is finished 0.75 ms earlier": (REF, [(
        "length + clk_khz_i / 2 + clk_khz_i / 4", "length")], LOOP, dict(mode=3, first=3, last=3)),
    "the length of the first line only": (REF, [(
        "if de_d = '1' and de_i = '0' then", "if de_d = '1' and de_i = '0' and line_end = 0 then")], LOOP, dict(mode=3, first=3, last=3)),
    "the length of a picture is never taken over": (REF, [(
        "            length <= line_end;", "            length <= length;")], LOOP, dict(mode=3, first=3, last=3)),
}


def main():
    global VERBOSE
    arguments = sys.argv[1:]
    if "-v" in arguments:
        VERBOSE = True
        arguments.remove("-v")
    what = arguments[0] if arguments else "quick"
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-genlock.")
    try:
        if what == "mutants":
            for number, (name, (source, change, top, generics)) in enumerate(MUTANTS.items()):
                if len(arguments) > 1 and arguments[1] not in name:
                    continue
                _, error = Bench(os.path.join(build, str(number)), (source, change)).run(top, **generics)
                print("%s: %s" % (name, error or "not found"), flush=True)
                if not error:
                    errors.append("the bench does not find: %s" % name)
        elif what in ("quick", "full", "loop") or what.isdigit():
            bench = Bench(os.path.join(build, "design"))
            if what == "quick":
                summary("control law, timing 3", *bench.run(LAW, mode=3, set="near", locked=21), errors)
                synthesis(build, errors)
            if what.isdigit():
                cases = dict(set=arguments[1]) if len(arguments) > 1 else {}
                if cases.get("set") == "near":
                    cases["locked"] = 21
                summary("control law, timing " + what, *bench.run(LAW, mode=int(what), **cases), errors)
            if what == "full":
                summary("the models of the scaler", *bench.run(LAW, mode=3, xcheck=True, frames=45), errors)
                for mode in range(MODES):
                    summary("control law, timing %d" % mode, *bench.run(LAW, mode=mode), errors)
                    sys.stdout.flush()
            if what in ("full", "loop"):
                for mode in LOOP_MODES if len(arguments) < 2 else [int(arguments[1])]:
                    summary("closed loop, timing %d" % mode, *bench.run(LOOP, mode=mode), errors)
                    sys.stdout.flush()
        else:
            print(__doc__)
            return 2
    except Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(build)
    for error in errors[:10]:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
