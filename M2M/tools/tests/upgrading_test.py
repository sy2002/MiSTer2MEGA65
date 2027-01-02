#!/usr/bin/env python3
"""Test of ../upgrading.py. It makes its own cards, and for "base" its own
template with releases and cores, in a temporary folder."""

import hashlib
import os
import shutil
import subprocess
import sys
import tempfile

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "upgrading.py")

CARD = """# A cache for the menu

- Kind: fix
- Area: menu
- Size: S

## What goes wrong without it

The menu is slow.

## Who needs it

Every core.

## Does your core have it?

```
grep -c CACHE M2M/rom/menu.asm
# this is no heading

## and neither is this
```

A 0 means no.

## Files

- `M2M/rom/menu.asm`

## How to take it over

Copy the file.

## Test

````
```
python3 run_tests.py menu
````

## Origin

The Amiga core.
"""

# A second card without a problem
OTHER = CARD.replace("A cache for the menu", "Another card")

RECORD = """# Where this copy of M2M comes from

- Version: V2.1.12
- Commit:
- Copied on:
"""

# name, file name of the card, text that is replaced, new text
GOOD = (
    ("a good card", "fix-menu-cache.md", "", ""),
    ("the other first heading", "fix-menu-cache.md", "## What goes wrong without it", "## What you get"),
    ("a card of a later version", "fix-menu-cache.md", "- Size: S\n", "- Size: S\n- Since: V2.1.12\n"),
    ("two areas", "fix-menu-cache.md", "Area: menu", "Area: video, menu"),
    ("three areas", "fix-menu-cache.md", "Area: menu", "Area: tests, menu, firmware"),
    ("a heading of level 3", "fix-menu-cache.md", "Copy the file.", "### By hand\n\nCopy the file."),
    ("a line below a list", "fix-menu-cache.md", "Copy the file.", "- Copy the file.\n---\nBuild it."),
    ("the first version with cards", "fix-menu-cache.md", "- Size: S\n", "- Size: S\n- Since: V2.1.0\n"),
    ("signs in code", "fix-menu-cache.md", "A cache for the menu", "A `<cache>` for `M2M$MENU` and `a==b`"),
    ("a dollar sign with a backslash", "fix-menu-cache.md", "Copy the file.", "It costs \\$5 or \\$6."),
    ("a comment next to a text", "fix-menu-cache.md", "Every core.", "<!-- who? -->\nEvery core. <!-- all -->"),
    ("a comment before a text in its last line", "fix-menu-cache.md", "Every core.", "<!-- who?\n--> Every core."),
    ("a comment in code", "fix-menu-cache.md", "Every core.", "Every core with `<!--` in its text."),
    ("a section that is a link", "fix-menu-cache.md", "The Amiga core.", "<https://github.com/sy2002/AExp>"),
    ("TODO in a sentence", "fix-menu-cache.md", "Copy the file.", "Replace each TODO."),
)

# the same, and a part of the message
BROKEN = (
    ("an unknown kind in the file name", "bug-menu-cache.md", "", "", "the file name has to be"),
    ("no kind in the file name", "menu.md", "", "", "the file name has to be"),
    ("no key in the file name", "fix-.md", "", "", "the file name has to be"),
    ("a capital letter in the key", "fix-Menu.md", "", "", "the file name has to be"),
    ("an underscore in the key", "fix-menu_cache.md", "", "", "the file name has to be"),
    ("no title", "fix-menu-cache.md", "# A cache for the menu\n", "A cache for the menu\n",
     "the first line has to be the title"),
    ("an empty title", "fix-menu-cache.md", "# A cache for the menu", "# ", "the title is empty"),
    ("a title with a period", "fix-menu-cache.md", "for the menu\n", "for the menu.\n", "ends with a period"),
    ("no empty line after the title", "fix-menu-cache.md", "menu\n\n- Kind", "menu\n- Kind",
     "the line after the title has to be empty"),
    ("no kind", "fix-menu-cache.md", "- Kind: fix\n", "", 'line 1 after the title has to be "- Kind: ..."'),
    ("no area", "fix-menu-cache.md", "- Area: menu\n", "", 'line 2 after the title has to be "- Area: ..."'),
    ("no size", "fix-menu-cache.md", "- Size: S\n", "", 'line 3 after the title has to be "- Size: ..."'),
    ("the bullets in another order", "fix-menu-cache.md", "- Area: menu\n- Size: S\n", "- Size: S\n- Area: menu\n",
     'line 2 after the title has to be "- Area: ..."'),
    ("another kind than the file name", "fix-menu-cache.md", "Kind: fix", "Kind: tool",
     '"Kind" is "tool", but the file name says "fix"'),
    ("an unknown area", "fix-menu-cache.md", "Area: menu", "Area: menus", '"Area" is "menus"'),
    ("an unknown second area", "fix-menu-cache.md", "Area: menu", "Area: menu, videos", '"videos" is unknown'),
    ("an area twice", "fix-menu-cache.md", "Area: menu", "Area: menu, video, menu", "is there twice"),
    ("four areas", "fix-menu-cache.md", "Area: menu", "Area: menu, video, build, tests", "at most 3 areas"),
    ("areas without a space", "fix-menu-cache.md", "Area: menu", "Area: menu,video", '"menu,video" is unknown'),
    ("areas with another separator", "fix-menu-cache.md", "Area: menu", "Area: menu | video",
     '"menu | video" is unknown'),
    ("a comma at the end", "fix-menu-cache.md", "Area: menu", "Area: menu,", '"menu," is unknown'),
    ("no area behind the bullet", "fix-menu-cache.md", "Area: menu", "Area:", '"Area" is ""'),
    ("an unknown size", "fix-menu-cache.md", "Size: S", "Size: XS", '"Size" is "XS"'),
    ("a wrong version", "fix-menu-cache.md", "- Size: S\n", "- Size: S\n- Since: 2.1.1\n", '"Since" is "2.1.1"'),
    ("a fifth bullet", "fix-menu-cache.md", "- Size: S\n", "- Size: S\n- Since: V2.1.1\n- Author: me\n",
     "this does not belong between"),
    ("text before the first heading", "fix-menu-cache.md", "- Size: S\n", "- Size: S\n\nIt is small.\n",
     "this does not belong between"),
    ("no first heading", "fix-menu-cache.md", "## What goes wrong without it\n\nThe menu is slow.\n\n", "",
     '"## What you get" or "## What goes wrong without it" is missing'),
    ("both first headings", "fix-menu-cache.md", "## Who needs", "## What you get\n\nA menu.\n\n## Who needs",
     "are both there"),
    ("no heading Who needs it", "fix-menu-cache.md", "## Who needs it\n", "", '"## Who needs it" is missing'),
    ("no heading Does your core", "fix-menu-cache.md", "## Does your core have it?\n", "",
     '"## Does your core have it?" is missing'),
    ("no heading Files", "fix-menu-cache.md", "## Files\n", "", '"## Files" is missing'),
    ("no heading How to", "fix-menu-cache.md", "## How to take it over\n", "", '"## How to take it over" is missing'),
    ("no heading Test", "fix-menu-cache.md", "## Test\n", "", '"## Test" is missing'),
    ("no heading Origin", "fix-menu-cache.md", "## Origin\n", "", '"## Origin" is missing'),
    ("a heading twice", "fix-menu-cache.md", "## Origin\n", "## Files\n\nMore.\n\n## Origin\n",
     '"## Files" is there 2 times'),
    ("the headings in another order", "fix-menu-cache.md",
     "## Files\n\n- `M2M/rom/menu.asm`\n\n## How to take it over\n\nCopy the file.\n",
     "## How to take it over\n\nCopy the file.\n\n## Files\n\n- `M2M/rom/menu.asm`\n", "in the wrong order"),
    ("the first heading at the end", "fix-menu-cache.md",
     "## What goes wrong without it\n\nThe menu is slow.\n\n## Who needs it\n\nEvery core.\n",
     "## Who needs it\n\nEvery core.\n\n## What goes wrong without it\n\nThe menu is slow.\n", "in the wrong order"),
    ("one more heading of level 2", "fix-menu-cache.md", "## Origin", "## Traps\n\nNone.\n\n## Origin",
     '"## Traps" does not belong in a card'),
    ("one more heading of level 1", "fix-menu-cache.md", "Copy the file.", "# Copy\n\nCopy the file.",
     "is a second title: # Copy"),
    ("a heading that is underlined", "fix-menu-cache.md", "Copy the file.", "Copying\n---\nCopy the file.",
     "line 32 is a heading"),
    ("an empty section", "fix-menu-cache.md", "The Amiga core.\n", "", 'the section "Origin" is empty'),
    ("a section with nothing but a heading", "fix-menu-cache.md", "Every core.", "### All",
     'the section "Who needs it" is empty'),
    ("no command to check a core", "fix-menu-cache.md",
     "```\ngrep -c CACHE M2M/rom/menu.asm\n# this is no heading\n\n## and neither is this\n```\n", "",
     "needs a fence with the command"),
    ("an empty fence instead of a command", "fix-menu-cache.md",
     "grep -c CACHE M2M/rom/menu.asm\n# this is no heading\n\n## and neither is this\n", "",
     "needs a fence with the command"),
    ("a fence that is not closed", "fix-menu-cache.md", "The Amiga core.\n", "The Amiga core.\n\n```\ngit log\n",
     "the fence that starts in line 45 is not closed"),
    ("a comment that is not closed", "fix-menu-cache.md", "The Amiga core.\n", "The Amiga core.\n\n<!-- and\n",
     "the comment that starts in line 45 is not closed"),
    ("a byte order mark", "fix-menu-cache.md", "# A cache for the menu", "\ufeff# A cache for the menu",
     "a byte order mark"),
    ("a version before the first card", "fix-menu-cache.md", "- Size: S\n", "- Size: S\n- Since: V1.0.0\n",
     '"Since" is "V1.0.0", but there are no cards before V2.1.0'),
    ("a version that does not exist", "fix-menu-cache.md", "- Size: S\n", "- Size: S\n- Since: V2.1.13\n",
     '"Since" is "V2.1.13", but the newest version in VERSIONS.md is V2.1.12'),
    ("a version with a zero in front", "fix-menu-cache.md", "- Size: S\n", "- Size: S\n- Since: V2.01.0\n",
     '"Since" is "V2.01.0", it has to be'),
    ("the title of the example", "fix-menu-cache.md", "A cache for the menu", "<one line: what it is>",
     "the title has a placeholder"),
    ("a title with a placeholder", "fix-menu-cache.md", "A cache for the menu", "A cache for <name>",
     "the title has a placeholder"),
    ("TODO as the title", "fix-menu-cache.md", "A cache for the menu", "TODO", "the title has a placeholder"),
    ("a dollar sign in the title", "fix-menu-cache.md", "A cache for the menu", "From $7000 to $8000",
     "line 1 has a dollar sign"),
    ("equals signs in the title", "fix-menu-cache.md", "A cache for the menu", "When a==b",
     "line 1 has == outside of code"),
    ("a dollar sign in a section", "fix-menu-cache.md", "Copy the file.", "From $7000 to `$8000`.",
     "line 32 has a dollar sign"),
    ("equals signs in a section", "fix-menu-cache.md", "Copy the file.", "Only if a==b.",
     "line 32 has == outside of code"),
    ("a section with a comment", "fix-menu-cache.md", "Every core.", "<!-- who? -->",
     'the section "Who needs it" is empty'),
    ("a section with a long comment", "fix-menu-cache.md", "Every core.", "<!-- who?\nall? -->",
     'the section "Who needs it" is empty'),
    ("a section with a comment in a list", "fix-menu-cache.md", "Every core.", "- <!-- who? -->",
     'the section "Who needs it" is empty'),
    ("a section with a bullet", "fix-menu-cache.md", "Every core.", "-", 'the section "Who needs it" is empty'),
    ("a section with a line", "fix-menu-cache.md", "Every core.", "***", 'the section "Who needs it" is empty'),
    ("a section with TODO", "fix-menu-cache.md", "Every core.", "- TODO:", 'the section "Who needs it" is empty'),
    ("a section with a placeholder", "fix-menu-cache.md", "Every core.", "<the condition>",
     'the section "Who needs it" is empty'),
    ("a comment instead of a command", "fix-menu-cache.md", "grep -c CACHE M2M/rom/menu.asm\n", "",
     "needs a fence with the command"),
    ("a section that is commented out", "fix-menu-cache.md", "## Files\n\n- `M2M/rom/menu.asm`\n",
     "<!--\n## Files\n\n- `M2M/rom/menu.asm`\n-->\n", '"## Files" is missing'),
)

failed = []


def report(name, problem, out=""):
    """problem: None if everything is as expected"""
    print("%-4s %s" % ("FAIL" if problem else "ok", name))
    if problem:
        failed.append(name)
        print("     " + problem)
        print("".join("     | %s\n" % line for line in out.split("\n")), end="")


def run(*arguments, env=None):
    done = subprocess.run([sys.executable, TOOL] + list(arguments), env=env, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return done.returncode, done.stdout.decode()


def expect(name, arguments, status, *parts, without=(), env=None):
    """Run the tool and look at its status and its output."""
    real, out = run(*arguments, env=env)
    problem = None
    if real != status:
        problem = "the status is %d and not %d" % (real, status)
    for part in parts:
        if part not in out:
            problem = problem or "this is not in the output: %s" % part
    for part in without:
        if part in out:
            problem = problem or "this is in the output: %s" % part
    report(name, problem, out)


def write(root, name, text):
    """text: a string, or bytes"""
    path = os.path.join(root, *name.split("/"))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(text if isinstance(text, bytes) else text.encode())


def catalogue(root, cards, record=RECORD):
    """Make a repository with these cards: {file name: text}"""
    shutil.rmtree(root, ignore_errors=True)
    write(root, "VERSIONS.md", "Version 2.1.12 - MONTH DAY, YEAR\n====\n\nVersion 2.0.1 - ...\n")
    write(root, "M2M/TEMPLATE.md", record)
    if cards:
        write(root, "UPGRADING.md", "# Upgrading\n")
    for file, text in cards.items():
        write(root, "doc/upgrading/" + file, text)
    return root


# ---------------------------------------------------------------------------
# check
# ---------------------------------------------------------------------------

def change(name, old, new):
    if CARD.count(old) != 1 and old:
        sys.exit("RESULT: FAIL the case \"%s\" does not fit the card any more" % name)
    return CARD.replace(old, new) if old else CARD


def test_cards(root):
    for name, file, old, new in GOOD:
        catalogue(root, {file: change(name, old, new)})
        expect(name, ("check", "--root", root), 0, "1 card\nRESULT: PASS\n")
    for name, file, old, new, message in BROKEN:
        # The good card shows that the message names the right file, and the
        # count that nothing else is wrong.
        catalogue(root, {file: change(name, old, new), "fix-aaa.md": OTHER})
        real, out = run("check", "--root", root)
        lines = [line for line in out.split("\n") if line.startswith("doc/upgrading/")]
        problem = None
        if real != 1 or not out.endswith("RESULT: FAIL 1 problem\n") or len(lines) != 1:
            problem = "one problem was expected, and the status 1"
        elif not lines[0].startswith("doc/upgrading/%s: " % file) or message not in lines[0]:
            problem = "the message does not say: %s ... %s" % (file, message)
        report("rejected: " + name, problem, out)

    catalogue(root, {"fix-menu-cache.md": CARD, "README.md": "# About the cards.\n"})
    expect("README.md is no card", ("check", "--root", root), 0, "1 card\nRESULT: PASS\n")
    catalogue(root, {"fix-menu-cache.md": "\n" + CARD})
    expect("an empty line before the title", ("check", "--root", root), 1,
           "doc/upgrading/fix-menu-cache.md: the first line")
    catalogue(root, {"fix-menu-cache.md": "", "tool-x.md": CARD.replace("Kind: fix", "Kind: tool")})
    expect("an empty file", ("check", "--root", root), 1, "doc/upgrading/fix-menu-cache.md: the first line")

    # The other card has a problem, too, and it is still reported
    catalogue(root, {"fix-menu-cache.md": CARD.encode("utf-16"), "tool-x.md": OTHER})
    expect("a file that is not UTF-8", ("check", "--root", root), 1,
           "doc/upgrading/fix-menu-cache.md: the file is not a text in UTF-8", "doc/upgrading/tool-x.md: \"Kind\"",
           "RESULT: FAIL 2 problems\n")
    catalogue(root, {"fix-menu-cache.md": CARD, "tool-x.md": CARD.replace("Kind: fix", "Kind: tool")})
    expect("two cards with the same title", ("check", "--root", root), 1,
           "doc/upgrading/tool-x.md: has the same title as fix-menu-cache.md\n", "RESULT: FAIL 1 problem\n")
    catalogue(root, {"fix-menu-cache.md": CARD, "tool-menu-cache.md": OTHER.replace("Kind: fix", "Kind: tool")})
    expect("two cards with the same key", ("check", "--root", root), 1,
           "doc/upgrading/tool-menu-cache.md: has the same key as fix-menu-cache.md\n", "RESULT: FAIL 1 problem\n")


def test_no_cards(root):
    """Files in the folder that are no cards. They are missing in the index, so
    somebody has to know."""
    check = ("check", "--root", root)
    for name in "fix-other.MD", "fix-other.markdown", "fix-other.txt", "fix-other.md~", "more/fix-other.md":
        catalogue(root, {"fix-menu-cache.md": CARD, name: OTHER})
        file = name.split("/")[0]
        expect("no card: " + name, check, 1, "doc/upgrading/%s: this is no card" % file, "RESULT: FAIL 1 problem\n")
        expect("no list with " + name, ("list", "--root", root), 1, "Repair the cards first")
    if hasattr(os, "symlink"):
        catalogue(root, {"fix-menu-cache.md": CARD})
        os.symlink("nowhere.md", os.path.join(root, "doc", "upgrading", "fix-link.md"))
        expect("no card: a link to nowhere", check, 1, "doc/upgrading/fix-link.md: this is no card",
               "RESULT: FAIL 1 problem\n")
    catalogue(root, {"fix-menu-cache.md": CARD, ".DS_Store": "\0", ".fix-menu-cache.md.swp": "\0"})
    expect("files with a dot in front are ignored", check, 0, "1 card\nRESULT: PASS\n")


def test_root(root):
    for arguments in ("check",), ("check", "--index"), ("index",), ("list",), ("base", root):
        expect("--root leads nowhere: " + arguments[0], arguments + ("--root", root + "-nowhere"), 2,
               "ERROR: ", "has no folder M2M", without=("RESULT: PASS",))
    shutil.rmtree(root, ignore_errors=True)
    os.makedirs(root)
    expect("--root is another folder", ("check", "--root", root), 2, "ERROR: ", "has no folder M2M")


def test_version(root):
    cards = {"fix-menu-cache.md": CARD}
    check = ("check", "--root", root)
    catalogue(root, cards, RECORD.replace("V2.1.12", "V2.0.1"))
    expect("another version than in VERSIONS.md", check, 1, "M2M/TEMPLATE.md: ", "says V2.0.1", "version 2.1.12",
           "FAIL 1 problem\n")
    catalogue(root, cards, RECORD.replace("- Version: V2.1.12\n", ""))
    expect("no version in M2M/TEMPLATE.md", check, 1, "M2M/TEMPLATE.md: the line", "is missing", "FAIL 1 problem\n")
    catalogue(root, cards, RECORD.replace("V2.1.12", "V2.1.12 (develop)"))
    expect("more than a version in M2M/TEMPLATE.md", check, 1,
           'M2M/TEMPLATE.md: the line "Version" says "V2.1.12 (develop)"', "FAIL 1 problem\n", without=("missing",))
    for file in "M2M/TEMPLATE.md", "VERSIONS.md":
        catalogue(root, cards)
        write(root, file, RECORD.encode("utf-16"))
        expect("%s is not UTF-8" % file, check, 1, file + ": the file is not a text in UTF-8", "FAIL 1 problem\n")
    catalogue(root, cards)
    write(root, "VERSIONS.md", "\ufeffVersion 2.1.12\n")
    expect("VERSIONS.md with a byte order mark", check, 0, "1 card\nRESULT: PASS\n")
    catalogue(root, cards)
    os.remove(os.path.join(root, "M2M", "TEMPLATE.md"))
    expect("no M2M/TEMPLATE.md", check, 1, "M2M/TEMPLATE.md: the file is missing", "FAIL 1 problem\n")
    catalogue(root, cards)
    write(root, "VERSIONS.md", "Versions\n")
    expect("no version in VERSIONS.md", check, 1, "VERSIONS.md: the first line", "FAIL 1 problem\n")

    core = RECORD.replace("Copied on:", "Copied on: 2027-01-31")
    catalogue(root, cards, core)
    write(root, "VERSIONS.md", "Version 1 of my core\n")
    expect("a core has versions of its own", check, 0, "1 card\nRESULT: PASS\n")
    write(root, "doc/upgrading/fix-menu-cache.md", CARD.replace("- Size: S\n", "- Size: S\n- Since: V9.0.0\n"))
    expect("a core can have a card of a newer template", check, 0, "1 card\nRESULT: PASS\n")


def test_no_catalogue(root):
    """A core that does not need the catalogue removes UPGRADING.md and the cards.
    One without the other is a mistake."""
    nothing = "no catalogue in this repository: nothing to check\nRESULT: PASS\n"
    plain = ("check", "--root", root)
    strict = ("check", "--index", "--root", root)
    core = RECORD.replace("Commit:", "Commit: 1234abc")

    def both(name, status, *parts):
        for arguments in plain, strict:
            expect("%s: %s" % (name, " ".join(arguments[:-2])), arguments, status, *parts)

    catalogue(root, {})
    both("no catalogue in the template", 0, nothing)
    for arguments in ("list",), ("index",), ("index", "--write"):
        expect("no cards: " + " ".join(arguments), arguments + ("--root", root), 2, "There are no cards")
    catalogue(root, {}, core)
    write(root, "VERSIONS.md", "Version 1 of my core\n")
    both("no catalogue in a core", 0, nothing)
    os.remove(os.path.join(root, "M2M", "TEMPLATE.md"))
    both("no catalogue and no record", 0, nothing)
    catalogue(root, {})
    write(root, "VERSIONS.md", "Version 1.0.0\n")
    both("no catalogue, but Commit and Copied on are empty", 1, "M2M/TEMPLATE.md: ", "fill in", "FAIL 1 problem\n")

    catalogue(root, {})
    write(root, "UPGRADING.md", "# Upgrading\n")
    both("UPGRADING.md alone", 1, "doc/upgrading: there are no cards", "0 cards\nRESULT: FAIL 1 problem\n")
    os.makedirs(os.path.join(root, "doc", "upgrading"))
    both("UPGRADING.md and an empty folder", 1, "doc/upgrading: there are no cards", "FAIL 1 problem\n")
    write(root, "doc/upgrading/README.md", "# About the cards\n")
    both("UPGRADING.md and a README.md", 1, "doc/upgrading: there are no cards", "FAIL 1 problem\n")
    catalogue(root, {})
    os.makedirs(os.path.join(root, "doc", "upgrading"))
    both("an empty folder alone", 0, nothing)
    catalogue(root, {"fix-menu-cache.md": CARD})
    os.remove(os.path.join(root, "UPGRADING.md"))
    both("cards alone", 1, "UPGRADING.md: the file is missing", "FAIL 1 problem\n")
    os.remove(os.path.join(root, "M2M", "TEMPLATE.md"))
    both("cards, but no record", 1, "M2M/TEMPLATE.md: the file is missing")


# ---------------------------------------------------------------------------
# index and list
# ---------------------------------------------------------------------------

def card(kind, area, title, since=""):
    text = CARD.replace("Kind: fix", "Kind: " + kind).replace("Area: menu", "Area: " + area)
    return text.replace("A cache for the menu", title).replace("- Size: S\n", "- Size: S\n" + since)


def test_index(root, tool):
    begin, end = tool.BEGIN + "\n", tool.END + "\n"
    check = ("check", "--index", "--root", root)
    write_index = ("index", "--write", "--root", root)
    skeleton = "# Upgrading\n\nRead this first.\n\n" + begin + end + "\nThe end.\n"
    cards = {
        "tool-d.md": card("tool", "build", "A tool"),
        "fix-b.md": card("fix", "video", "Later in the list"),
        "fix-a.md": card("fix", "video, firmware", "This | or that"),
        "fix-z.md": card("fix", "firmware", "First in the list", "- Since: V2.1.1\n"),
    }
    row = "| [%s](doc/upgrading/%s.md) | %s | S | %s | %s |\n"
    head = "| Card | Area | Size | Since | What it is |\n| --- | --- | --- | --- | --- |\n"
    index = ("### Fixes\n\n" + head
             + row % ("fix-z", "fix-z", "firmware", "V2.1.1", "First in the list")
             + row % ("fix-a", "fix-a", "video, firmware", "V2.1.0", "This \\| or that")
             + row % ("fix-b", "fix-b", "video", "V2.1.0", "Later in the list")
             + "\n### Tools\n\n" + head
             + row % ("tool-d", "tool-d", "build", "V2.1.0", "A tool")
             + "\n4 cards\n")

    def content():
        with open(os.path.join(root, "UPGRADING.md"), encoding="utf-8") as f:
            return f.read()

    catalogue(root, cards)
    os.remove(os.path.join(root, "UPGRADING.md"))
    status, out = run("index", "--root", root)
    report("the index", None if status == 0 and out == index else "this was expected:\n" + index, out)

    expect("no UPGRADING.md", check, 1, "UPGRADING.md: the file is missing")
    expect("no UPGRADING.md to write into", write_index, 2, "UPGRADING.md: the file is missing")
    write(root, "UPGRADING.md", skeleton)
    expect("an empty index", check, 1, "UPGRADING.md: the index does not fit", tool.REPAIR, "FAIL 1 problem\n")
    expect("the index is written", write_index, 0, "UPGRADING.md: changed")
    good = content()
    report("the text around the index stays", None if good == skeleton.replace(begin, begin + "\n" + index + "\n")
           else "the file is not what was expected", good)
    expect("the index fits", check, 0, "4 cards\nRESULT: PASS\n")
    expect("the index is written again", write_index, 0, "UPGRADING.md: no change")
    report("nothing changes", None if content() == good else "the file has changed", content())

    write(root, "doc/upgrading/feature-c.md", card("feature", "menu", "One more"))
    expect("one more card", check, 1, "UPGRADING.md: the index does not fit", "FAIL 1 problem\n")
    expect("without --index nobody looks at it", ("check", "--root", root), 0, "RESULT: PASS\n")
    os.remove(os.path.join(root, "doc", "upgrading", "feature-c.md"))
    write(root, "doc/upgrading/tool-d.md", card("tool", "build", "Another title"))
    expect("another title", check, 1, "UPGRADING.md: the index does not fit", "FAIL 1 problem\n")
    write(root, "doc/upgrading/tool-d.md", cards["tool-d.md"])
    for name, text in (("begin", good.replace(begin, "")), ("end", good.replace(end, "")),
                       ("begin twice", good + begin)):
        write(root, "UPGRADING.md", text)
        expect("a wrong marker: " + name, check, 1, "UPGRADING.md: this line has to be there once",
               "<!-- index:" + name[:3])
        expect("nothing is written: " + name, write_index, 2, "UPGRADING.md: this line has to be there once")
        report("the file is as before: " + name, None if content() == text else "the file has changed")
    write(root, "UPGRADING.md", end + begin)
    expect("the markers in the wrong order", check, 1, "index:end stands before index:begin")

    write(root, "UPGRADING.md", good)
    lost = cards["tool-d.md"].replace("Copy the file.", "First take `fix-a.md` and `doc/upgrading/fix-lost.md`.")
    write(root, "doc/upgrading/tool-d.md", lost)
    expect("a card that does not exist", check, 1,
           "doc/upgrading/tool-d.md: refers to fix-lost.md, which does not exist\n", "FAIL 1 problem\n")
    expect("without --index it can come later", ("check", "--root", root), 0,
           "note: doc/upgrading/tool-d.md: refers to fix-lost.md, which does not exist\n", "4 cards\nRESULT: PASS\n")
    short = cards["tool-d.md"].replace("Copy the file.", "First take `z` and `d`. This is not a: `a b`.")
    write(root, "doc/upgrading/tool-d.md", short)
    message = 'doc/upgrading/tool-d.md: refers to a card by its key alone, `z`. Write fix-z.md, so that "list"'
    expect("a card that is named by its key", check, 1, message, "FAIL 1 problem\n", without=("`a`", "`d`"))
    expect("the same without --index", ("check", "--root", root), 0, "note: " + message, "RESULT: PASS\n")

    # Every line outside of the index keeps its line end
    write(root, "doc/upgrading/tool-d.md", cards["tool-d.md"])
    mixed = "# Upgrading\r\n\r\nA line of Unix.\n" + begin.replace("\n", "\r\n") + end + "\r\nThe end."
    write(root, "UPGRADING.md", mixed)
    expect("a file with the line ends of Windows", write_index, 0, "UPGRADING.md: changed")
    with open(os.path.join(root, "UPGRADING.md"), "rb") as f:
        real = f.read().decode()
    wanted = mixed.replace(end, ("\n" + index + "\n").replace("\n", "\r\n") + end)
    report("the line ends stay", None if real == wanted else "the file is not what was expected", repr(real))
    expect("the index with the line ends of Windows fits", check, 0, "4 cards\nRESULT: PASS\n")
    write(root, "UPGRADING.md", good.encode("utf-16"))
    expect("UPGRADING.md is not UTF-8", check, 1, "UPGRADING.md: the file is not a text in UTF-8", "FAIL 1 problem\n")
    write(root, "UPGRADING.md", good)

    write(root, "doc/upgrading/tool-d.md", cards["tool-d.md"].replace("- Area: build\n", ""))
    expect("a card without an area is not compared", check, 1, "UPGRADING.md: not compared, repair the cards first",
           "RESULT: FAIL 2 problems\n")
    write(root, "doc/upgrading/tool-d.md", cards["tool-d.md"].replace("Area: build", "Area: none"))
    expect("no index of broken cards", write_index, 1, "doc/upgrading/tool-d.md: ", "Repair the cards first")
    report("the index is as before", None if content() == good else "the file has changed")


def test_list(root):
    catalogue(root, {
        "fix-a.md": card("fix", "video, build, menu", "Title A"),
        "fix-b.md": card("fix", "menu", "Title | B", "- Since: V2.1.9\n"),
        "feature-c.md": card("feature", "video", "Title C", "- Since: V2.1.10\n"),
        "tool-d.md": card("tool", "build", "Title D").replace(
            "Copy the file.", "Take `fix-b.md`, then [this](feature-c.md) and fix-b.md again. This is tool-d.md.\n"
            "Not a card: my-fix-a.md, fix-a, fix-a.mdx, `prefix-a.md`."),
    })
    lines = {
        "a": "fix-a.md\tfix\tvideo, build, menu\tS\tV2.1.0\tTitle A\t\n",
        "b": "fix-b.md\tfix\tmenu\tS\tV2.1.9\tTitle | B\t\n",
        "c": "feature-c.md\tfeature\tvideo\tS\tV2.1.10\tTitle C\t\n",
        "d": "tool-d.md\ttool\tbuild\tS\tV2.1.0\tTitle D\tfeature-c,fix-b\n",
    }
    for arguments, cards in ((), "bacd"), (("--kind", "fix"), "ba"), (("--area", "video"), "ac"), \
            (("--area", "menu"), "ba"), (("--area", "build"), "ad"), (("--area", "audio"), ""), \
            (("--since", "V2.1.0"), "bacd"), (("--since", "V2.1.1"), "bc"), (("--since", "V2.1.9"), "bc"), \
            (("--since", "V2.1.10"), "c"), (("--since", "V2.1.11"), ""), (("--since", "V2.0.1"), "bacd"), \
            (("--kind", "fix", "--area", "video"), "a"), (("--kind", "tool", "--area", "menu"), ""):
        status, out = run("list", "--root", root, *arguments)
        wanted = "".join(lines[key] for key in cards)
        report(" ".join(("list",) + arguments), None if (status, out) == (0, wanted) else "wrong cards", out)
    for arguments in ("--kind", "bug"), ("--area", "none"), ("--since", "2.1"):
        expect(" ".join(("list",) + arguments), ("list", "--root", root) + arguments, 2)


# ---------------------------------------------------------------------------
# base
# ---------------------------------------------------------------------------

def git(folder, *arguments):
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_SYSTEM=os.devnull)
    return subprocess.run(["git", "-C", folder] + list(arguments), env=env, check=True, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout.decode().strip()


def make_repository(folder):
    os.makedirs(folder, exist_ok=True)
    git(folder, "init")
    for key, value in (("user.name", "Test"), ("user.email", "test@example.invalid"), ("core.autocrlf", "false")):
        git(folder, "config", key, value)


def commit(folder, qnice, *tags):
    """qnice: one character, the commit of the submodule is 40 of them"""
    git(folder, "add", "-A")
    git(folder, "update-index", "--add", "--cacheinfo", "160000,%s,M2M/QNICE" % (qnice * 40))
    git(folder, "commit", "-m", "Test")
    for tag in tags:
        git(folder, "tag", tag)


def snapshot(folder):
    """Everything in a folder, to see that nobody wrote into it."""
    result = {}
    for path, _, names in os.walk(folder):
        result[path] = os.stat(path).st_mtime_ns
        for name in names:
            file = os.path.join(path, name)
            with open(file, "rb") as f:
                result[file] = (os.stat(file).st_mtime_ns, hashlib.sha1(f.read()).hexdigest())
    return result


def test_base(folder):
    template = os.path.join(folder, "template")
    numbers = range(10)

    # Three states of the template. f0 to f2 change with the second release, f3
    # to f5 after it. The last two tags are no releases.
    old = {"f%d" % n: "file %d\nold\n" % n for n in numbers}
    new = dict(old, n0="new\n", **{"f%d" % n: "file %d\nnew\n" % n for n in (0, 1, 2)})
    now = dict(new, h0="h0\n", h1="h1\n", **{"f%d" % n: "file %d\nnow\n" % n for n in (3, 4, 5)})
    make_repository(template)
    for files, qnice, tags in ((old, "a", ("V1.2.0",)), (new, "b", ("V1.10.0", "V1.11.0-rc1", "V9")), (now, "c", ())):
        for name, text in files.items():
            write(template, "M2M/vhdl/" + name, text)
        commit(template, qnice, *tags)

    def make_core(name, *states, **files):
        core = os.path.join(folder, name)
        for state in states + (files,):
            for file, text in state.items():
                write(core, "M2M/vhdl/" + file, text)
        return core

    def base(name, core, status, *parts, root=template, brief=False, without=(), env=None):
        before = snapshot(core)
        expect("base: " + name, ("base", core, "--root", root) + (("--brief",) if brief else ()), status, *parts,
               without=without, env=env)
        if snapshot(core) != before:
            report("base: %s, the core is not touched" % name, "something in the core has changed")

    # The first release with two changed files, a file of its own, an ignored one
    # and a submodule
    core = make_core("core1", old, f3="mine\n", f9="mine\n", own="mine\n", build="product\n")
    make_repository(core)
    write(core, ".gitignore", "build\n")
    commit(core, "d")
    write(core, "M2M/QNICE/f0", "not a file of M2M\n")
    parts = ("Started from: V1.2.0 (8 of 10 files are still identical)",
             "V1.2.0              10          8        2        0     0\n",
             "V1.10.0             11          5        5        1     3\n",
             "this template       13          3        7        3     5\n",
             "Files of V1.2.0 that differ in the core: 2 (2 changed)\n",
             "Files that V1.2.0 does not have: 1 (1 own)\n",
             "Files of V1.2.0 that the core does not have: 0\n",
             "because git ignores them in the core: 1\n",
             "V1.2.0          " + "a" * 40, "V1.10.0         " + "b" * 40,
             "this template   " + "c" * 40, "the core        " + "d" * 40)
    lists = ("changed     M2M/vhdl/f3\n", "changed     M2M/vhdl/f9\n", "own         M2M/vhdl/own\n")
    base("a core from the first release", core, 0, *parts, *lists,
         without=("The core says", "weak", "V9", "rc1", "more identical", "vhdl/build", "vhdl/f1"))
    base("the same with --brief", core, 0, *parts, brief=True, without=("vhdl/",))
    other = os.path.join(folder, "other")
    make_repository(other)
    write(other, "f", "x\n")
    git(other, "add", "-A")
    git(other, "commit", "-m", "Test")
    base("the variables of a git hook", core, 0, *parts,
         env=dict(os.environ, GIT_DIR=os.path.join(other, ".git"), GIT_WORK_TREE=other, GIT_PREFIX=""))

    # The second release with one file of this template and one of its new files
    core = make_core("core2", new, f4=now["f4"], h0=now["h0"], h1="mine\n")
    os.remove(os.path.join(core, "M2M", "vhdl", "f8"))
    write(core, "M2M/TEMPLATE.md", RECORD.replace("V2.1.12", "V1.10.0").replace("Commit:", "Commit: 1234abc"))
    write(core, "M2M/vhdl/lib/.git/config", "a repository inside of the core\n")
    write(core, "M2M/vhdl/sub/.git", "gitdir: ../../.git/modules/sub\n")
    base("a core from the second release", core, 0,
         "The core says: Version: V1.10.0, Commit: 1234abc, Copied on: empty (M2M/TEMPLATE.md)\n",
         "The template has no commit 1234abc.",
         "Started from: V1.10.0 (9 of 11 files are still identical)",
         "that differ in the core: 1 (1 =template)\n    =template   M2M/vhdl/f4\n",
         "that V1.10.0 does not have: 3 (1 =template, 1 changed, 1 own)\n",
         "=template   M2M/vhdl/h0\n", "changed     M2M/vhdl/h1\n", "own         M2M/TEMPLATE.md\n",
         "that the core does not have: 1\n    M2M/vhdl/f8\n",
         "unknown, the core is not a git repository", without=("The core says that",))

    # What the core says about its start
    first, second = (git(template, "rev-parse", tag) for tag in ("V1.2.0", "V1.10.0"))
    for name, version, line, part in (
            ("the start and the files agree", "V1.10.0", second, None),
            ("a short commit, and a remark behind it", "V1.10.0", second[:9] + " (x)", None),
            ("no commit", "V1.10.0", "unknown", None),
            ("the commit of another release", "V1.10.0", first,
             "The commit %s is the one of V1.2.0, but the line \"Version\" says \"V1.10.0\"." % first),
            ("a release that the template does not know", "V1.99.0", "", "does not know V1.99.0. Refresh it"),
            ("a start that is older than the files", "V1.2.0", "", "started from V1.2.0. That can be right")):
        write(core, "M2M/TEMPLATE.md", RECORD.replace("V2.1.12", version).replace("Commit:", "Commit: " + line))
        remarks = ("The core says that", "The template has no commit", "is the one of", "This clone of the template")
        base(name, core, 0, "Started from: V1.10.0 (9 of 11", part or "", without=() if part else remarks)
    core = make_core("core10", old)
    write(core, "M2M/TEMPLATE.md", RECORD.replace("V2.1.12", "V1.10.0"))
    base("a start that is newer than the files", core, 0, "Started from: V1.2.0 (10 of 10",
         "started from V1.10.0, but its files come from an older release")
    core = make_core("core11", now)
    write(core, "M2M/TEMPLATE.md", RECORD)
    write(template, "M2M/TEMPLATE.md", RECORD)
    base("this template has a version, too", core, 0, "Started from: this template",
         without=("The core says that", "This clone of the template"))
    os.remove(os.path.join(template, "M2M", "TEMPLATE.md"))

    core = make_core("core3", new, f3=now["f3"], f4=now["f4"], h0=now["h0"], h1=now["h1"])
    base("a core that took over nearly everything", core, 0,
         "Started from: V1.10.0 (9 of 11 files",
         "This template has more identical files (12), but the core also has 1 file in the state of an older release,")
    core = make_core("core4", now)
    base("a copy of this template", core, 0, "Started from: this template (13 of 13 files")
    core = make_core("core5", {name: text.replace("\n", "\r\n") for name, text in new.items()})
    base("the line ends of Windows", core, 0, "Started from: V1.10.0 (11 of 11 files")
    windows = os.path.join(folder, "windows")
    make_repository(windows)
    for name, text in old.items():
        write(windows, "M2M/vhdl/" + name, text.replace("\n", "\r\n"))
    commit(windows, "a", "V1.2.0")
    base("the line ends of Windows in the template", make_core("core12", old), 0,
         "Started from: V1.2.0 (10 of 10 files", root=windows)
    core = make_core("core6", {name: text for name, text in new.items() if name != "n0"},
                     f0="mine\n", f1="mine\n", f2="mine\n")
    base("two releases fit equally well", core, 0, "Started from: V1.10.0 (7 of 11 files")
    core = make_core("core7", new, **{"f%d" % n: "mine\n" for n in range(3, 10)})
    base("a weak result", core, 0, "Started from: V1.10.0 (4 of 11 files", "This result is weak")
    if hasattr(os, "symlink"):
        core = make_core("core8", {name: text for name, text in new.items() if name != "n0"})
        os.symlink(os.path.join(template, "M2M", "vhdl", "n0"), os.path.join(core, "M2M", "vhdl", "n0"))
        base("a symbolic link is no file", core, 0, "Started from: V1.10.0 (10 of 11 files")

    # A core without git inside of another repository, which ignores it
    outer = os.path.join(folder, "outer")
    make_repository(outer)
    write(outer, ".gitignore", "cores\n")
    git(outer, "add", "-A")
    git(outer, "commit", "-m", "Test")
    core = make_core(os.path.join("outer", "cores", "core"), old, own="mine\n")
    base("another repository around the core", core, 0, "that V1.2.0 does not have: 1 (1 own)\n",
         "unknown, the core is not a git repository", without=("git ignores them",))

    core = make_core("core9", mine="mine\n")
    base("nothing in common", core, 2, "Its start is unknown")
    core = os.path.join(folder, "empty")
    os.mkdir(core)
    base("no folder M2M", core, 2, "ERROR: ", "has no folder M2M")

    # Repositories that cannot answer
    core = os.path.join(folder, "core1")
    clone = ('from the root of the core, as in "python3 ../MiSTer2MEGA65/M2M/tools/upgrading.py base .".\n'
             "This makes the clone: git clone https://github.com/sy2002/MiSTer2MEGA65.git\n")
    base("the core is the repository of the tool", core, 2, "cannot be compared with itself", clone, root=core)

    # Clones that do not have the old releases. git ignores --depth without file://
    source = "file://" + template
    root = os.path.join(folder, "shallow")
    git(folder, "clone", "--depth", "1", source, root)
    git(root, "tag", "V1.11.0")
    base("a shallow clone of the template", core, 2, "is a shallow clone", "fetch --unshallow --tags\n",
         without=("Started from",), root=root)
    git(root, "fetch", "--unshallow", "--tags")
    base("the shallow clone is completed", core, 0, parts[0], root=root)
    root = os.path.join(folder, "broken")
    shutil.copytree(template, root)
    lost = git(root, "rev-parse", "V1.2.0:M2M")
    os.remove(os.path.join(root, ".git", "objects", lost[:2], lost[2:]))
    base("a release that git cannot read", core, 2, "git cannot read M2M/ of V1.2.0 in ", clone,
         without=("Started from",), root=root)

    root = os.path.join(folder, "refused")
    write(root, ".git", "not what git expects\n")
    write(root, "M2M/vhdl/f0", "x\n")
    base("git refuses the template", core, 2, "There are no release tags", " git says: ", clone, root=root)
    root = os.path.join(folder, "no-tags")
    make_repository(root)
    write(root, "M2M/vhdl/f0", "x\n")
    commit(root, "a")
    base("a template without release tags", core, 2, "There are no release tags", clone, root=root)
    root = os.path.join(template, "inside")
    write(root, "M2M/vhdl/f0", "x\n")
    base("a template inside of another repository", core, 2, "There are no release tags", clone, root=root)
    shutil.rmtree(root)
    write(template, "M2M/TEMPLATE.md", RECORD.replace("Commit:", "Commit: 1234abc"))
    base("the tool of another core", core, 2, "belongs to a core", clone)
    os.remove(os.path.join(template, "M2M", "TEMPLATE.md"))

    git(template, "tag", "V1.11.0")
    base("a release wins against this template", os.path.join(folder, "core4"), 0,
         "Started from: V1.11.0 (13 of 13 files")


def test_environment(tool):
    """Every call of git gets these variables. What they prevent happens only with
    other versions of git, in clones that are not complete or while somebody else
    works in the same repository."""
    seen = {}

    def fake(command, env, **_):
        seen.update(env)
        return subprocess.CompletedProcess(command, 0, b"", b"")

    real = tool.subprocess.run
    tool.subprocess.run = fake
    try:
        tool.git(".", "status")
    finally:
        tool.subprocess.run = real
    for key, value in (("GIT_OPTIONAL_LOCKS", "0"), ("GIT_NO_LAZY_FETCH", "1")):
        report("the environment of git: %s=%s" % (key, value),
               None if seen.get(key) == value else "it is %s" % seen.get(key))


def main():
    if not shutil.which("git"):
        print("RESULT: FAIL this test needs git")
        return 1
    sys.dont_write_bytecode = True
    sys.path.insert(0, os.path.dirname(TOOL))
    import upgrading

    with tempfile.TemporaryDirectory() as folder:
        root = os.path.join(folder, "cards")
        test_cards(root)
        test_no_cards(root)
        test_root(root)
        test_version(root)
        test_no_catalogue(root)
        test_index(root, upgrading)
        test_list(root)
        test_environment(upgrading)
        test_base(folder)
    print("RESULT: FAIL " + ", ".join(failed) if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
