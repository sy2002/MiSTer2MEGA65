#!/usr/bin/env python3
"""The config file of a release has the name that the core opens.

make_release.py compares CFG_FILE in config.vhd with shell_config.filename in
release.toml. This test runs the script on small sources of its own: with names
that fit it packs a release, with names that differ it stops and writes nothing.
At the end it compares the two names of the core in CORE/.

done by sy2002 in 2026 and licensed under GPL v3
"""

import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]

FAKE_CORETOOL = """#!/usr/bin/env python3
import sys
open(sys.argv[sys.argv.index("-B") + 1], "w").write("cor")
"""

CONFIG_VHD = """
constant CORE_VERSION : string := "V1.2";
%s
constant OPTM_SIZE         : natural := 7;
constant OPTM_FLAGS        : natural := 1;
constant RMB_FILES         : natural := 0;
constant RMB_PATH_SIZE     : natural := 256;
"""

RELEASE_TOML = """
[core]
file_base = "TEST"
display_name = "Test Core"
boards = ["R6"]
[version]
check = "core_version_constant"
file = "CORE/vhdl/config.vhd"
constant = "CORE_VERSION"
[shell_config]
enabled = %s
filename = "%s"
[release_notes]
versions_md = "skip"
[alpha]
inofficial_md = "skip"
"""

BUILT = 'constant CFG_FILE : string := "/test/test-" & CORE_VERSION & ".cfg";'

# What it is, config.vhd, release.toml, and the message (None: the names fit)
CASES = [
    ("built from CORE_VERSION", BUILT, "test-{version}.cfg", None),
    ("a fixed name", 'constant CFG_FILE : string := "/test/testcfg";', "testcfg", None),
    ("spread over lines, with a comment",
     'constant CFG_FILE : string :=   -- "/old" & NAME;\n   "/test/" & NAME &\n   ".cfg";  -- the end\n'
     'constant NAME : string := "a--b;" & core_version;', "a--b;V1.2.cfg", None),
    ("the root folder", 'constant CFG_FILE : string := "/" & CORE_VERSION;', "{version}", None),
    ("another beginning", BUILT, "text-{version}.cfg", "opens the config file '/test/test-V1.2.cfg'"),
    ("another ending", BUILT, "test-{version}", "release is 'test-V1.2'"),
    ("release.toml has an old version", BUILT, "test-V1.1.cfg", "release is 'test-V1.1.cfg'"),
    ("config.vhd has no version", 'constant CFG_FILE : string := "/test/test.cfg";', "test-{version}.cfg",
     "opens the config file '/test/test.cfg'"),
    ("capital letters", BUILT, "TEST-{version}.cfg", "release is 'TEST-V1.2.cfg'"),
    ("a function", 'constant CFG_FILE : string := path("/test", 1);', "test.cfg", "cannot read the value of CFG_FILE"),
    ("an open end", 'constant CFG_FILE : string := "/test/" & ;', "test", "cannot read the value of CFG_FILE"),
    ("an unknown constant", 'constant CFG_FILE : string := "/test/" & NAME;', "test", "there are 0 string constants NAME"),
    ("no constant", "-- " + BUILT, "test-{version}.cfg", "there are 0 string constants CFG_FILE"),
    ("two constants", BUILT + "\n" + BUILT, "test-{version}.cfg", "there are 2 string constants CFG_FILE"),
    ("a circle", 'constant CFG_FILE : string := NAME;\nconstant NAME : string := cfg_file;', "test",
     "is built from itself"),
]


class Tree:
    """A core with one board, whose bitstream is an empty file."""

    def __init__(self, folder):
        self.root = Path(folder)
        for name in ("make_release.py", "M2M/tools/make_config.sh"):
            (self.root / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(str(ROOT / name), str(self.root / name))
        for name in ("CORE/vhdl", "CORE/CORE-R6.runs/impl_1", "bin"):
            (self.root / name).mkdir(parents=True)
        (self.root / "CORE/CORE-R6.runs/impl_1/mega65_r6.bit").write_text("bit")
        (self.root / "bin/coretool").write_text(FAKE_CORETOOL)
        (self.root / "bin/coretool").chmod(0o755)

    def release(self, config, enabled, filename):
        """Run the script. Returns its status, its output and the files of the release."""
        (self.root / "CORE/vhdl/config.vhd").write_text(CONFIG_VHD % config)
        (self.root / "CORE/release.toml").write_text(RELEASE_TOML % (enabled, filename))
        shutil.rmtree(str(self.root / "releases"), ignore_errors=True)
        done = subprocess.run([sys.executable, "make_release.py", "V1.2", "releases"], cwd=str(self.root),
                              env=dict(os.environ, PATH=str(self.root / "bin") + os.pathsep + os.environ["PATH"]),
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
        files = {path.name: path.read_bytes() for path in self.root.glob("releases/*/*")}
        return done.returncode, " ".join(done.stdout.decode("utf-8", "replace").split()), files


def load_script():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location("make_release", str(ROOT / "make_release.py"))
    script = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = script             # the data classes of the script need it
    spec.loader.exec_module(script)
    return script


def main():
    failed = []

    def check(what, ok, detail=""):
        print("%-4s %s" % ("ok" if ok else "FAIL", what))
        if not ok:
            failed.append(what)
            print("     " + str(detail)[-1000:])

    with tempfile.TemporaryDirectory() as folder:
        tree = Tree(folder)
        for what, config, filename, message in CASES:
            status, output, files = tree.release(config, "true", filename)
            if message is None:
                name = filename.replace("{version}", "V1.2")
                check(what, status == 0 and files.get(name) == b"\xff" * 8, (status, output, sorted(files)))
            else:
                check("wrong: " + what, status == 1 and message in output and not files, (status, output, sorted(files)))
        status, output, files = tree.release("", "false", "test.cfg")
        check("a core that saves no settings has no config file and needs no name", status == 0 and len(files) == 2,
              (status, output, sorted(files)))

    script = load_script()
    config = script.load_release_config(ROOT)
    if config.version_check == "core_version_constant":
        text = (ROOT / config.version_file).read_text(encoding="utf-8", errors="replace")
        try:
            script.check_config_file_name(ROOT, config, script.vhdl_string(text, config.version_constant))
            check("the two names of the core in CORE/", True)
        except (SystemExit, ValueError) as error:
            check("the two names of the core in CORE/", False, error)
    print("RESULT: FAIL " + failed[0] if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
