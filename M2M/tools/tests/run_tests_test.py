#!/usr/bin/env python3
"""Test of the test runner run_tests.py in the root of the repository.

The runner searches below its own folder. So the test puts a copy of it into a
temporary folder, together with small suites that pass, fail or hang.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))

failures = []


def check(name, ok, output=""):
    print("%-4s %s" % ("ok" if ok else "FAIL", name))
    if not ok:
        failures.append(name)
        for line in output.splitlines():
            print("     | " + line)


def suite(name, run, **changes):
    return dict({"name": name, "about": "test", "groups": ["gate"], "needs": [], "run": run,
                 "timeout": 20}, **changes)


class Repository:
    def __init__(self, folder):
        self.folder = folder
        self.logs = os.path.join(folder, "tmp")
        os.mkdir(self.logs)
        shutil.copy(os.path.join(ROOT, "run_tests.py"), folder)

    def write(self, path, content):
        path = os.path.join(self.folder, path)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(content if isinstance(content, str) else json.dumps(content))

    def run(self, *arguments, **environment):
        env = dict(os.environ, TMPDIR=self.logs)
        env.update(environment)
        done = subprocess.run([sys.executable, os.path.join(self.folder, "run_tests.py")] + list(arguments),
                              env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        return done.returncode, done.stdout.decode()

    def child(self):
        """The process that a suite has started in the background, None if it is gone."""
        try:
            with open(os.path.join(self.folder, "CORE", "b", "pid")) as f:
                pid = int(f.read())
            os.kill(pid, 0)
            return pid
        except (OSError, ValueError):
            return None

    def child_is_there(self):
        return wait_until(lambda: self.child())

    def child_is_gone(self):
        return wait_until(lambda: not self.child())


def wait_until(condition):
    for _ in range(100):
        if condition():
            return True
        time.sleep(0.05)
    return False


def test_results(repo):
    repo.write("M2M/a/suite.json", suite("good", "echo RESULT: PASS"))
    repo.write("CORE/b/suite.json", [
        suite("bad", "echo first line; echo 'RESULT: FAIL two words'; exit 1"),
        suite("wrong-status", "echo RESULT: PASS; exit 3"),
        suite("silent", "echo all is well"),
        suite("not-last", "echo RESULT: PASS; echo Segmentation fault"),
        suite("partly", "echo RESULT: PASSED 3 of 10"),
        suite("umlaut", "printf '\\303\\244 RESULT\\n'; exit 1"),
        suite("left-behind", "sleep 60 & echo $! > pid; echo RESULT: PASS"),
        suite("folder", "test -f suite.json && echo RESULT: PASS"),
        suite("clipboard", "echo x | pbcopy && echo x | xclip -selection clipboard && echo RESULT: PASS"),
        suite("tool", 'echo "RESULT: PASS"; test "$GHDL" = /bin/sh', needs=["ghdl"]),
        suite("too-old", "echo first line; echo 'RESULT: SKIP tool 1.0 is too old'; exit 2"),
        suite("skip-status", "echo 'RESULT: SKIP tool 1.0 is too old'"),
        suite("skip-reason", "echo 'RESULT: SKIP'; exit 2"),
        suite("slow", "echo RESULT: PASS", groups=["long"]),
        suite("hang", "sleep 60 & echo $! > pid; echo waiting; sleep 60", groups=["long"], timeout=1),
        suite("endless", "sleep 60 & echo $! > pid; sleep 60", groups=["long"], timeout=60),
    ])

    status, out = repo.run("good")
    check("a suite that passes gives status 0", status == 0 and "1 passed, 0 failed, 0 skipped" in out, out)
    check("no log is left after success", os.listdir(repo.logs) == [], out)

    status, out = repo.run("bad")
    check("a suite that fails gives status 1, its reason and its output",
          status == 1 and "two words" in out and "first line" in out, out)
    log = out.split("full output: ")[1].splitlines()[0]
    check("the log of a failed suite is kept", os.path.exists(log), out)
    for name, text in (("wrong-status", "status is 3"), ("silent", "not a RESULT line"),
                       ("not-last", "not a RESULT line"), ("partly", "not a RESULT line"),
                       ("skip-status", "status is 0"), ("skip-reason", "not a RESULT line")):
        status, out = repo.run(name)
        check('the suite "%s" fails' % name, status == 1 and text in out, out)

    status, out = repo.run("too-old", "good")
    check("a suite can say that it cannot run here", status == 0 and "SKIP" in out and "tool 1.0 is too old" in out
          and "1 passed, 0 failed, 1 skipped" in out, out)
    status, out = repo.run("too-old")
    check("nothing but such a suite is no success either", status == 2, out)
    status, out = repo.run("--no-skip", "too-old", "good")
    check("with --no-skip this is a failure as well", status == 1 and "tool 1.0 is too old" in out
          and "first line" in out and "1 passed, 1 failed, 0 skipped" in out, out)

    status, out = repo.run("umlaut", PYTHONIOENCODING="ascii")
    check("output that the terminal cannot show does not stop the runner",
          status == 1 and "\\xe4 RESULT" in out and "0 passed, 1 failed" in out, out)

    status, out = repo.run("folder", "clipboard")
    check("a suite runs in its folder and finds clipboard tools", status == 0, out)
    status, out = repo.run("tool", GHDL="/bin/sh")
    check("GHDL names the program to use", status == 0, out)
    status, out = repo.run("tool", "good", GHDL="/no/such/program")
    check("a missing tool skips the suite", status == 0 and "missing: ghdl" in out and "1 skipped" in out, out)
    status, out = repo.run("tool", GHDL="/no/such/program")
    check("nothing but skipped suites is no success", status == 2, out)
    status, out = repo.run("--no-skip", "tool", "good", GHDL="/no/such/program")
    check("with --no-skip a missing tool is a failure, and the other suites run",
          status == 1 and "missing: ghdl" in out and "1 passed, 1 failed, 0 skipped" in out, out)
    status, out = repo.run("--no-skip", "tool", "good", GHDL="/bin/sh")
    check("with --no-skip and all tools nothing changes",
          status == 0 and "2 passed, 0 failed, 0 skipped" in out, out)

    start = time.monotonic()
    status, out = repo.run("hang")
    check("a suite that hangs is stopped",
          status == 1 and "no result after 1 s" in out and "waiting" in out and time.monotonic() - start < 30, out)
    check("the programs that it started are stopped as well", repo.child_is_gone())
    status, out = repo.run("left-behind")
    check("a program that a suite leaves behind is stopped", status == 0 and repo.child_is_gone(), out)

    runner = subprocess.Popen([sys.executable, os.path.join(repo.folder, "run_tests.py"), "endless"],
                              stdout=subprocess.DEVNULL)
    repo.child_is_there()
    runner.terminate()
    check("the runner stops its suite when it is stopped", runner.wait(timeout=20) == 143 and repo.child_is_gone())


def test_selection(repo):
    status, out = repo.run("gate", "good")
    check("a group runs its suites once and no others",
          status == 1 and out.count("good ") == 1 and "clipboard" in out and "slow" not in out, out)
    status, out = repo.run("--list")
    check("--list shows all suites and runs none",
          status == 0 and all(name in out for name in ("good", "slow", "hang", "CORE/b")) and "PASS" not in out, out)
    status, out = repo.run("nosuch")
    check("an unknown name is an error", status == 2 and "nosuch" in out, out)
    status, out = repo.run()
    check("no name is an error and shows the groups", status == 2 and "gate" in out and "long" in out, out)


def test_manifests(repo):
    repo.write("M2M/submodule/.git", "gitdir: elsewhere")
    repo.write("M2M/submodule/suite.json", "not for us")
    status, out = repo.run("good")
    check("a submodule is not searched", status == 0, out)

    incomplete = suite("x", "true")
    del incomplete["timeout"]
    for name, content, text in (
            ("no JSON", "{", "suite.json"),
            ("a missing key", incomplete, '"timeout" is missing'),
            ("an unknown key", suite("x", "true", tiemout=3), '"tiemout" is unknown'),
            ("an unknown tool", suite("x", "true", needs=["vivado"]), "vivado"),
            ("an unknown group", suite("x", "true", groups=["gaet"]), "gaet"),
            ("a list in the groups", suite("x", "true", groups=[["gate"]]), "suite.json"),
            ("a name with a slash", suite("a/b", "true"), "a/b"),
            ("a name that exists", suite("good", "true"), "more than one"),
            ("the name of a group", suite("long", "true"), "a suite and of a group")):
        repo.write("M2M/wrong/suite.json", content)
        status, out = repo.run("good")
        check("a wrong suite.json stops the run: " + name, status == 2 and text in out, out)


# What .github/workflows/gate.yml has to contain for each tool that a suite of the gate needs
INSTALLED = {
    "ghdl": (r"_URL: \S+/ghdl-\S+", r"ghdl/bin\S* >> \S*GITHUB_PATH"),
    "nvc": (r"_URL: \S+/nvc_\S+", r"apt-get install [^\n]*\$file"),
    "iverilog": (r"_URL: \S+/iverilog\b", r"make install"),
    "cc": (r"apt-get install (?:[^\n]|\\\n)*\bgcc\b",),
    "tclsh": (r"apt-get install (?:[^\n]|\\\n)*\btcl\b",),
    "qnice": (r"^ +submodules: recursive$", r"CORE/make_qasm\.sh", r"emulator && bash make\.bash"),
}


def workflow_problems(text, needs):
    """What is wrong with the workflow file, as a list of texts. needs: the tools of the suites"""
    text = "".join(line + "\n" for line in text.splitlines() if not line.lstrip().startswith("#"))
    problems = ["does not get " + tool for tool in sorted(needs) if tool not in INSTALLED
                or not all(re.search(pattern, text, re.M) for pattern in INSTALLED[tool])]
    files = re.findall(r"(\w+)_URL: \S+/releases/download/", text)
    rules = {
        "does not compare the checksum of each file": all(
            re.search(r"\b%s_SHA256: [0-9a-f]{64}\n" % name, text)
            and re.search(r'"\$%s_SHA256  \$file" \| sha256sum --check' % name, text) for name in files),
        "does not run the gate, or skips something": "run_tests.py --no-skip gate" in text,
        "can do more than read": re.search(r"^permissions:\n  contents: read\n\n", text, re.M)
        and text.count("permissions:") == 1 and "secrets." not in text and "pull_request_target" not in text,
        # A name like v7 can be moved to other code at any time
        "uses an action without the 40 digits of its commit": all(
            re.match(r"\S+@[0-9a-f]{40}(\s|$)", action) for action in re.findall(r"\buses:\s*(.*)", text)),
        "has no fixed version of Ubuntu": re.findall(r"runs-on: (.*)", text)
        and all(re.match(r"ubuntu-\d+\.\d+$", machine) for machine in re.findall(r"runs-on: (.*)", text)),
        "has no time limit": "timeout-minutes:" in text,
        "also runs for tags": not re.search(r"^  push:\n(?!    branches:)", text, re.M),
    }
    return problems + [problem for problem, good in rules.items() if not good]


def test_workflow():
    """The run on GitHub has every tool that a suite needs, and no access to anything."""
    path = os.path.join(ROOT, ".github", "workflows", "gate.yml")
    if not os.path.exists(path):
        print("     no .github/workflows/gate.yml, so there is nothing to check")
        return
    with open(path) as f:
        text = f.read()
    sys.path.insert(0, ROOT)
    import run_tests
    needs = {tool for suite in run_tests.find_suites() if "gate" in suite["groups"] for tool in suite["needs"]}
    problems = workflow_problems(text, needs)
    check("gate.yml has every tool of the gate, fixed versions and no rights", not problems, "\n".join(problems))

    # Each of these changes would be a mistake. A core may have deleted a line, then there is nothing to try.
    for old, new, problem in (
            (r"(uses: actions/checkout)@.*", r"\1@v7", "40 digits"),
            (r"^( +)- name: Run the gate$", r"\1- uses: somebody/something@main\n\n\g<0>", "40 digits"),
            (r"^( +)runs-on: .*", r"\1runs-on: ubuntu-latest", "version of Ubuntu"),
            (r"^ +timeout-minutes: .*\n", "", "time limit"), (r"^ +submodules: recursive\n", "", "get qnice"),
            (r"^ +branches: .*\n", "", "tags"), (r" --no-skip", "", "skips something"),
            (r"^( +)timeout-minutes: .*", r"\g<0>\n\1permissions: write-all", "more than read"),
            (r"_SHA256: [0-9a-f]{64}$", "_SHA256: none", "checksum")):
        changed = re.sub(old, new, text, flags=re.M)
        found = workflow_problems(changed, {"qnice"})
        check("gate.yml with a mistake (%s)" % problem, changed == text or any(problem in f for f in found),
              "\n".join(found))
    without = re.sub(r"^      - name: Build Icarus Verilog\n(?:.*\n)*?\n", "", text, flags=re.M)
    check("the step for a tool that no suite needs can go", not workflow_problems(without, needs - {"iverilog"}))
    check("the step for a tool that a suite needs cannot go", without == text or
          workflow_problems(without, needs | {"iverilog"}) == ["does not get iverilog"])


def main():
    with tempfile.TemporaryDirectory() as folder:
        repo = Repository(folder)
        test_results(repo)
        test_selection(repo)
        test_manifests(repo)
    test_workflow()
    if failures:
        print("RESULT: FAIL " + ", ".join(failures))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
