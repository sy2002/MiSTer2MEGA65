#!/usr/bin/env python3
"""The catalogue of changes that an existing core can take over.

    python3 M2M/tools/upgrading.py check            are all cards well formed?
    python3 M2M/tools/upgrading.py check --index    and is UPGRADING.md up to date?
    python3 M2M/tools/upgrading.py index            print the index of the cards
    python3 M2M/tools/upgrading.py index --write    write it into UPGRADING.md
    python3 M2M/tools/upgrading.py list --kind fix  one card per line, for scripts
    python3 M2M/tools/upgrading.py base <core>      which release did a core start from?

Every core changes its copy of M2M/, so it cannot merge a newer version of the
template. It takes over single changes instead. Each change has a card, a file
in doc/upgrading/ that says what the change is good for, how to find out whether
a core has it, and how to take it over. UPGRADING.md starts with the text for the
reader, and its index lists all cards. --root <folder> works on another
repository than the one that contains this file. It has to be the root of the
template or of a core, a folder that contains M2M/.

CARDS

A card is named <kind>-<key>.md. It looks like this:

    # <what it is, in one line>

    - Kind: fix | feature | tool
    - Area: firmware | menu | drives | video | audio | inputs | memory | boards |
            build | tests         up to three, for example: video, memory
    - Size: S | M | L | XL
    - Since: V2.1.1                 only for a card that came after V2.1.0

    ## What you get                 or: ## What goes wrong without it
    ## Who needs it
    ## Does your core have it?      contains a command in a fence
    ## Files
    ## How to take it over
    ## Test
    ## Origin

The first area is the main one: the index is sorted by it.

A key and a title belong to one card only. A section has to say something: a
comment, a placeholder like <the steps> or the word TODO does not count. Outside
of code, a dollar sign is written \\$, and there is no ==, because some readers of
Markdown make mathematics or yellow text of them. The folder contains nothing but
cards and, if you like, a README.md.

A card names another card by its file name, for example feature-menu-nested.md.
"list" shows these names in its last column. "check" prints a note if there is no
such card, or if a card is named by its key alone (`menu-nested`), which "list"
does not see. A note is no failure, because a card can arrive before the one that
it names. With --index it is one.

"check" also compares the version in M2M/TEMPLATE.md with the one in VERSIONS.md,
and no card can be newer than this version. In a core the two are different
things: there, M2M/TEMPLATE.md names the version of the template that the core
started from, and "Commit" and "Copied on" are filled in. "check" then leaves the
version alone.

The catalogue tells older cores what they are missing. A new core does not need
it and removes UPGRADING.md together with doc/upgrading/. "check" is satisfied
with that, but not if only one of the two is gone.

BASE

Run "base" with the tool of a clone of the template, from the root of the core:

    python3 ../MiSTer2MEGA65/M2M/tools/upgrading.py base .

It compares the files in M2M/ of the core with every release of the template,
which is every tag like V2.0.1 in the repository of this tool, and with its
newest commit, "this template". It only reads the core. The comparison needs no
history in the core, because it calculates the same checksums as git from the
files themselves. A file also counts as identical if only its line ends differ,
those of Windows or those of Unix, because git can change them. The clone of the
template has to be complete. In a shallow one the older releases are missing, and
every core would seem to come from the newest.

The core started from the release that has the most files in common with it. But
one kind of file speaks against a release: a file that the core has in the state
of an older release. Files travel forward, when a core takes over a fix or when
the template takes over the work of a core, and hardly ever backward. So a core
with old files did not start from the newer release, even if it has more files in
common with that one. Each old file outweighs five common ones (OLD_WEIGHT).
If two releases fit equally well, the newer one is the answer. If the core has a
file M2M/TEMPLATE.md that says something else, the output tells you.

The differences are then listed against that release. Files of the core are
marked:

    =template   the same as in this template: nothing to take over
    changed     this template has another version of the file
    own         this template has no file with this name

The status is 0 if everything is fine, 1 if "check" found a problem or the cards
are not fit for an index, and 2 if a command cannot do its work.

done by sy2002 in 2026 and licensed under GPL v3
"""

import argparse
import hashlib
import os
import re
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CARDS = "doc/upgrading"
CATALOGUE = "UPGRADING.md"
RECORD = "M2M/TEMPLATE.md"
VERSIONS = "VERSIONS.md"

KINDS = ("fix", "feature", "tool")
AREAS = ("firmware", "menu", "drives", "video", "audio", "inputs", "memory", "boards", "build", "tests")
MAX_AREAS = 3
SIZES = ("S", "M", "L", "XL")
FIRST_VERSION = "V2.1.0"                # of a card without the line "Since"
BENEFIT = ("What you get", "What goes wrong without it")
CHECK = "Does your core have it?"
SECTIONS = ("Who needs it", CHECK, "Files", "How to take it over", "Test", "Origin")

BEGIN = '<!-- index:begin, made by "python3 M2M/tools/upgrading.py index --write", do not edit by hand -->'
END = "<!-- index:end -->"
REPAIR = "python3 M2M/tools/upgrading.py index --write"
PARTS = (("fix", "Fixes"), ("feature", "Features"), ("tool", "Tools"))

HEAD = "this template"
SUBMODULE = "M2M/QNICE"
OLD_WEIGHT = 5
HOW_TO_BASE = ('Run "base" with the tool of a clone of the template that has all tags, from the root of the core, '
               'as in "python3 ../MiSTer2MEGA65/M2M/tools/upgrading.py base .".\n'
               'This makes the clone: git clone https://github.com/sy2002/MiSTer2MEGA65.git')


class UsageError(Exception):
    """The command cannot do its work. The text says what to do."""


class NotText(UsageError):
    """A file is not a text in UTF-8."""


def read(root, name):
    """Return the lines of a text file, or None if there is no such file."""
    path = os.path.join(root, name)
    if not os.path.isfile(path):
        return None
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().split("\n")
    except UnicodeDecodeError as e:
        raise NotText("%s: the file is not a text in UTF-8: %s" % (name, e))


def version_key(version):
    return tuple(int(number) for number in version[1:].split("."))


def is_version(text):
    return re.fullmatch(r"V(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}", text) is not None


# ---------------------------------------------------------------------------
# Cards
# ---------------------------------------------------------------------------

def find_references(lines, file):
    """Return the names of the other cards that a card mentions."""
    names = re.findall(r"(?<![\w-])(?:%s)-[a-z0-9-]+\.md(?!\w)" % "|".join(KINDS), "\n".join(lines))
    return sorted(set(names) - {file})


def outside_fences(lines):
    """Return a list of (line number from 0, line) without the fences and their
    content, a list with the numbers of the lines inside of fences, and a fence or
    a comment that nobody closes, as (what it is, number of its line), or None. A
    comment <!-- --> that begins a line is taken out of it."""
    outside = []
    inside = []
    fence = None                        # the characters that opened it
    comment = False
    opened = None
    for number, line in enumerate(lines):
        text = line.strip()
        if fence:
            if text and not text.strip(fence[0]) and len(text) >= len(fence):
                fence = None
            else:
                inside.append(number)
            continue
        if comment and "-->" in line:
            comment = False
            line = line.split("-->", 1)[1]
        while not comment and re.match(r" {0,3}<!--", line):
            opened = number
            comment = "-->" not in line
            line = line.split("-->", 1)[-1]
        if comment:
            outside.append((number, ""))
            continue
        text = line.strip()
        start = re.match(r"(`{3,})[^`]*$|(~{3,})", text)
        if start:
            fence = start.group(1) or start.group(2)
            opened = number
        else:
            outside.append((number, line))
    return outside, inside, ("comment" if comment else "fence", opened) if fence or comment else None


def without_code(line):
    """The line without its code spans"""
    return re.sub(r"(?<!`)(`+)(?!`).+?(?<!`)\1(?!`)", "", line)


def says_something(line):
    """False for a line that shows a reader nothing: no letter and no digit, only a
    comment or a placeholder like <the steps>, or only TODO"""
    return bool(re.search(r"[^\W_]", line)
                and not re.fullmatch(r"\W*(<(?!https?:)[^>]*>|TODO|TBD|FIXME)\W*", line, re.IGNORECASE))


def check_markup(text):
    """Return what some readers of Markdown do not show as it is written."""
    text = without_code(text)
    problems = []
    if re.search(r"(?<!\\)\$", text):
        problems.append("a dollar sign outside of code, which can turn into mathematics. Write \\$ or a code span")
    if "==" in text and text.strip().strip("="):
        problems.append("== outside of code, which can turn the text yellow. Write it in a code span")
    return problems


def underlined(outside):
    """Return the numbers of the lines that are headings of level 1 or 2 because
    the next line consists of = or -."""
    return [number for (number, line), (below, line_below) in zip(outside, outside[1:])
            if below == number + 1 and re.fullmatch(r" {0,3}(=+|--+)\s*", line_below)
            and re.match(r" {0,3}[^\s#>|*+-]", line)]


def check_headings(headings):
    """Compare the headings of level 2 with the ones that a card has to have."""
    problems = []
    names = [name for _, name in headings]
    first = [name for name in names if name in BENEFIT]
    if not first:
        problems.append('the heading "## %s" or "## %s" is missing' % BENEFIT)
    elif len(set(first)) > 1:
        problems.append('"## %s" and "## %s" are both there, a card has only one of them' % BENEFIT)
    for name in SECTIONS:
        if name not in names:
            problems.append('the heading "## %s" is missing' % name)
    for name in sorted(set(names), key=names.index):
        if name not in BENEFIT + SECTIONS:
            problems.append('the heading "## %s" does not belong in a card' % name)
        elif names.count(name) > 1:
            problems.append('the heading "## %s" is there %d times' % (name, names.count(name)))
    if not problems and names[1:] != list(SECTIONS):
        problems.append("the headings are in the wrong order, the right one is: %s"
                        % ", ".join((" or ".join(BENEFIT),) + SECTIONS))
    return problems


def check_areas(text):
    """Return what is wrong with the line "Area", or None."""
    areas = text.split(", ")
    unknown = [area for area in areas if area not in AREAS]
    if unknown:
        return ('"Area" is "%s", and "%s" is unknown. It takes one to %d of these, separated by a comma and a '
                'space: %s' % (text, unknown[0], MAX_AREAS, ", ".join(AREAS)))
    if len(set(areas)) < len(areas):
        return '"Area" is "%s", and one of them is there twice' % text
    if len(areas) > MAX_AREAS:
        return '"Area" is "%s", but a card has at most %d areas, the main one first' % (text, MAX_AREAS)
    return None


def read_card(root, file, newest):
    """Return a card as a dictionary, and the list of its problems. The
    dictionary is complete only if there are none. newest: the version that a card
    can have at most, or None"""
    problems = []
    card = {"file": file, "kind": "", "key": "", "since": FIRST_VERSION}
    name = re.fullmatch(r"(%s)-([a-z0-9-]+)\.md" % "|".join(KINDS), file)
    if name:
        card["kind"], card["key"] = name.groups()
    else:
        problems.append("the file name has to be <kind>-<key>.md, with the kind %s or %s and a key of "
                        "lowercase letters, digits and -" % (", ".join(KINDS[:-1]), KINDS[-1]))

    lines = read(root, CARDS + "/" + file)
    if lines[0].startswith("\ufeff"):
        problems.append("the file starts with a byte order mark, which is invisible. Save it as UTF-8 without one")
        lines[0] = lines[0][1:]
    card["refers"] = find_references(lines, file)
    outside, inside, not_closed = outside_fences(lines)
    if not_closed:
        problems.append("the %s that starts in line %d is not closed" % (not_closed[0], not_closed[1] + 1))
    card["spans"] = {span for _, line in outside for span in re.findall(r"`([^`]+)`", line)}

    title = re.fullmatch(r"#(?:[ \t]+(.*))?", lines[0].rstrip())
    card["title"] = " ".join((title.group(1) or "").split()) if title else ""
    if not title:
        problems.append('the first line has to be the title, "# <what it is>"')
    elif not card["title"]:
        problems.append("the title is empty")
    elif not says_something(card["title"]) or re.search(r"<[^>]*>", without_code(card["title"])):
        problems.append("the title has a placeholder: %s" % card["title"])
    elif card["title"].endswith("."):
        problems.append("the title ends with a period")

    # Everything between the title and the first section
    headings = [(number, line.strip().strip("#").strip()) for number, line in outside
                if re.match(r" {0,3}##(\s|$)", line)]
    end = headings[0][0] if headings else len(lines)
    head = [line.rstrip() for line in lines[1:end]]
    if head[:1] != [""]:
        problems.append("the line after the title has to be empty")
    head = [line for line in head if line]
    for number, bullet in enumerate(("Kind", "Area", "Size")):
        start = "- %s:" % bullet
        if number < len(head) and head[number].startswith(start):
            card[bullet.lower()] = head[number][len(start):].strip()
        else:
            problems.append('line %d after the title has to be "%s ..."; the order is Kind, Area, Size'
                            % (number + 1, start))
            break
    else:
        rest = head[3:]
        if rest and rest[0].startswith("- Since:"):
            card["since"] = rest.pop(0)[len("- Since:"):].strip()
            if not is_version(card["since"]):
                problems.append('"Since" is "%s", it has to be a version like %s' % (card["since"], FIRST_VERSION))
            elif version_key(card["since"]) < version_key(FIRST_VERSION):
                problems.append('"Since" is "%s", but there are no cards before %s' % (card["since"], FIRST_VERSION))
            elif newest and version_key(card["since"]) > version_key(newest):
                problems.append('"Since" is "%s", but the newest version in %s is %s'
                                % (card["since"], VERSIONS, newest))
        if rest:
            problems.append('this does not belong between the line "Size" and the first section: %s' % rest[0])
        if name and card["kind"] != name.group(1):
            problems.append('"Kind" is "%s", but the file name says "%s"' % (card["kind"], name.group(1)))
        wrong_areas = check_areas(card["area"])
        if wrong_areas:
            problems.append(wrong_areas)
        if card["size"] not in SIZES:
            problems.append('"Size" is "%s", possible are: %s' % (card["size"], ", ".join(SIZES)))

    # The sections
    for number, line in outside:
        if number and re.match(r" {0,3}#(\s|$)", line):
            problems.append("line %d is a second title: %s" % (number + 1, line.strip()))
    for number in underlined(outside):
        problems.append("line %d is a heading, because the line below it consists of - or =" % (number + 1))
    for number, line in outside:
        problems += ["line %d has %s" % (number + 1, problem) for problem in check_markup(line)]
    problems += check_headings(headings)
    ends = [number for number, _ in headings[1:]] + [len(lines)]
    for (start, heading), stop in zip(headings, ends):
        code = [lines[n].strip() for n in inside if start < n < stop and says_something(lines[n])]
        text = [line for n, line in outside if start < n < stop and says_something(line)
                and not re.match(r" {0,3}#+(\s|$)", line)]
        if not text and not code:
            problems.append('the section "%s" is empty' % heading)
        elif heading == CHECK and all(line.startswith("#") for line in code):
            problems.append('the section "%s" needs a fence with the command to run' % heading)
    return card, problems


def list_cards(root):
    """Return the names in the folder of the cards. macOS and other programs put
    files there whose name starts with a dot."""
    folder = os.path.join(root, CARDS)
    return sorted(name for name in os.listdir(folder) if name[0] != ".") if os.path.isdir(folder) else []


def check_twins(cards):
    """A reader of the index cannot tell two cards with the same title apart, and
    a key is the name of one change."""
    problems = []
    for what in "title", "key":
        first = {}
        for card in cards:
            other = first.setdefault(card[what].lower(), card["file"])
            if card[what] and other != card["file"]:
                problems.append("%s/%s: has the same %s as %s" % (CARDS, card["file"], what, other))
    return problems


def read_cards(root):
    """Return all cards in the order of the index, and all problems."""
    newest = newest_version(root)
    cards = []
    problems = []
    for file in list_cards(root):
        if file.lower() == "readme.md":
            continue
        if not file.endswith(".md") or not os.path.isfile(os.path.join(root, CARDS, file)):
            problems.append("%s/%s: this is no card. A card is a file <kind>-<key>.md in this folder" % (CARDS, file))
            continue
        try:
            card, found = read_card(root, file, newest)
        except NotText as e:
            problems.append(str(e))
            continue
        cards.append(card)
        problems += ["%s/%s: %s" % (CARDS, file, text) for text in found]
    problems += check_twins(cards)
    if not problems:
        cards.sort(key=lambda card: (KINDS.index(card["kind"]), AREAS.index(card["area"].split(", ")[0]),
                                     card["key"]))
    return cards, problems


def good_cards(root):
    """The cards for an index or a list. A card with a problem would be missing
    there or in the wrong place, and nobody would notice."""
    cards, problems = read_cards(root)
    if problems:
        print("\n".join(problems), file=sys.stderr)
        print("Repair the cards first.", file=sys.stderr)
        sys.exit(1)
    if not cards:
        raise UsageError("There are no cards in %s." % os.path.join(root, CARDS))
    return cards


def check_references(cards):
    """Return the names of cards that lead nowhere: there is no such card, or
    "list" does not see the name because it is the key alone."""
    files = {card["file"] for card in cards}
    keys = {card["key"]: card["file"] for card in cards}
    problems = []
    for card in cards:
        problems += ["%s/%s: refers to %s, which does not exist" % (CARDS, card["file"], name)
                     for name in card["refers"] if name not in files]
        problems += ['%s/%s: refers to a card by its key alone, `%s`. Write %s, so that "list" shows it'
                     % (CARDS, card["file"], key, keys[key])
                     for key in sorted(card["spans"] & set(keys)) if key != card["key"]]
    return problems


# ---------------------------------------------------------------------------
# M2M/TEMPLATE.md and the versions
# ---------------------------------------------------------------------------

def read_record(root):
    """Return the lines Version, Commit and Copied on of M2M/TEMPLATE.md as a
    dictionary, or None if there is no such file."""
    lines = read(root, RECORD)
    if lines is None:
        return None
    record = {}
    for _, line in outside_fences(lines)[0]:
        entry = re.match(r"- (Version|Commit|Copied on):(.*)", line)
        if entry:
            record.setdefault(entry.group(1), entry.group(2).strip())
    return record


def is_core(record):
    """In the template itself, Commit and Copied on are empty."""
    return bool(record and (record.get("Commit") or record.get("Copied on")))


def check_version(root):
    record = read_record(root)
    if record is None:
        return ["%s: the file is missing" % RECORD]
    here = record.get("Version", "")
    if not here:
        return ['%s: the line "- Version: V<number>.<number>.<number>" is missing' % RECORD]
    if not is_version(here):
        return ['%s: the line "Version" says "%s", it has to be a version like %s and nothing else'
                % (RECORD, here, FIRST_VERSION)]
    if is_core(record):
        return []
    first = (read(root, VERSIONS) or [""])[0].lstrip("\ufeff")
    there = re.match(r"Version (\d+\.\d+\.\d+)(\s|$)", first)
    if not there:
        return ['%s: the first line has to start with "Version <number>.<number>.<number>"' % VERSIONS]
    if here != "V" + there.group(1):
        return ['%s: the line "Version" says %s, but %s starts with version %s. In the template, both have to '
                'name the same version. In a core, fill in "Commit" and "Copied on" in %s.'
                % (RECORD, here, VERSIONS, there.group(1), RECORD)]
    return []


def newest_version(root):
    """The version of the template, which is the newest that a card can have. None
    in a core, because its cards can come from a newer template, and None if the
    versions are not in order, which "check" reports on its own."""
    try:
        record = read_record(root)
        if record is None or is_core(record) or check_version(root):
            return None
    except NotText:
        return None
    return record["Version"]


# ---------------------------------------------------------------------------
# The index
# ---------------------------------------------------------------------------

def make_index(cards):
    text = ""
    for kind, heading in PARTS:
        rows = [card for card in cards if card["kind"] == kind]
        if not rows:
            continue
        text += "### %s\n\n" % heading
        text += "| Card | Area | Size | Since | What it is |\n"
        text += "| --- | --- | --- | --- | --- |\n"
        for card in rows:
            name = card["file"][:-len(".md")]
            text += "| [%s](%s/%s) | %s | %s | %s | %s |\n" % (
                name, CARDS, card["file"], card["area"], card["size"], card["since"],
                card["title"].replace("|", "\\|"))
        text += "\n"
    return text + "%d card%s\n" % (len(cards), "" if len(cards) == 1 else "s")


def find_markers(root):
    """Return the lines of UPGRADING.md, the numbers of the lines with the two
    markers, and a problem or None."""
    lines = read(root, CATALOGUE)
    if lines is None:
        return None, 0, 0, "%s: the file is missing" % CATALOGUE
    for marker in (BEGIN, END):
        count = lines.count(marker)
        if count != 1:
            return None, 0, 0, "%s: this line has to be there once, and it is there %d times: %s" % (
                CATALOGUE, count, marker)
    begin, end = lines.index(BEGIN), lines.index(END)
    if end < begin:
        return None, 0, 0, "%s: index:end stands before index:begin" % CATALOGUE
    return lines, begin, end, None


def between_markers(cards):
    """The index with an empty line above and below it, as a list of lines."""
    return [""] + make_index(cards).split("\n")


def write_index(root, lines, begin, end, cards):
    """Replace what is between the markers. Every other line stays as it is, with
    its line end."""
    path = os.path.join(root, CATALOGUE)
    with open(path, encoding="utf-8", newline="") as f:
        ends = re.findall(r"\r\n|\r|\n", f.read()) + [""]
    new = list(zip(lines[:begin + 1], ends)) + [(line, ends[begin]) for line in between_markers(cards)]
    new += zip(lines[end:], ends[end:])
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write("".join(line + line_end for line, line_end in new))


def check_index(root, cards):
    lines, begin, end, problem = find_markers(root)
    if problem:
        return [problem]
    if lines[begin + 1:end] != between_markers(cards):
        return ['%s: the index does not fit the cards. Run "%s".' % (CATALOGUE, REPAIR)]
    return []


# ---------------------------------------------------------------------------
# The base of a core
# ---------------------------------------------------------------------------

def run_git(folder, *arguments):
    """Run a git command that only reads. Return its output, or None if it fails,
    and its messages."""
    # A git hook sets these, and git would then look at another repository
    env = {key: value for key, value in os.environ.items()
           if key not in ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_PREFIX")}
    env["GIT_OPTIONAL_LOCKS"] = "0"
    env["GIT_NO_LAZY_FETCH"] = "1"      # an incomplete clone loads nothing from the network
    try:
        done = subprocess.run(["git", "-C", folder, "-c", "core.fsmonitor=false"] + list(arguments), env=env,
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except FileNotFoundError:
        raise UsageError("This command needs git, and there is no git in the path.")
    return os.fsdecode(done.stdout) if done.returncode == 0 else None, os.fsdecode(done.stderr).strip()


def git(folder, *arguments):
    return run_git(folder, *arguments)[0]


def tree(root, commit, *path):
    """Return the entries of git ls-tree: {path: (type, id)}. There are none if git
    cannot read them."""
    entries = {}
    for line in (git(root, "ls-tree", "-r", "-z", commit, "--", *path) or "").split("\0"):
        if line:
            info, name = line.split("\t", 1)
            entries[name] = tuple(info.split()[1:3])
    return entries


class Release:
    def __init__(self, root, name, commit):
        entries = tree(root, commit, "M2M")
        if not entries:
            raise UsageError("git cannot read M2M/ of %s in %s, so the comparison would be wrong. This clone is not "
                             "complete. %s" % (name, root, HOW_TO_BASE))
        self.name = name
        self.files = {path: number for path, (kind, number) in entries.items() if kind == "blob"}
        self.qnice = entries.get(SUBMODULE, ("", ""))[1]
        self.same = self.old = self.missing = 0

    def compare(self, core, older):
        """Count the files of the core. older: the releases before this one."""
        self.same = sum(1 for path in self.files if self.has(core, path))
        self.missing = sum(1 for path in self.files if path not in core)
        self.old = sum(1 for path in core
                       if not self.has(core, path) and any(release.has(core, path) for release in older))

    def has(self, core, path):
        return path in self.files and self.files[path] in core.get(path, ())

    def score(self):
        return self.same - OLD_WEIGHT * self.old


def read_releases(root):
    """Return the releases of the template, the oldest first, and this template
    as the last one."""
    tags = []
    where, message = run_git(root, "rev-parse", "--show-cdup")
    if where == "\n":                   # not somewhere inside of another repository
        if git(root, "rev-parse", "--is-shallow-repository") == "true\n":
            raise UsageError("%s is a shallow clone, and the older releases are missing in it. This completes it:\n"
                             'git -C "%s" fetch --unshallow --tags' % (root, root))
        tags = [tag for tag in (git(root, "tag", "--list") or "").split("\n") if is_version(tag)]
    if not tags:
        raise UsageError("There are no release tags in %s. %s%s"
                         % (root, "git says: %s\n" % message if message else "", HOW_TO_BASE))
    releases = [Release(root, tag, "refs/tags/" + tag) for tag in sorted(tags, key=version_key)]
    return releases + [Release(root, HEAD, "HEAD")]


def blob_ids(path):
    """The checksums that git calculates for a file as it is, for the same file
    with the line ends of Unix, and with those of Windows."""
    with open(path, "rb") as f:
        content = f.read()
    unix = content.replace(b"\r\n", b"\n")
    return {hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()
            for data in (content, unix, unix.replace(b"\n", b"\r\n"))}


def read_core(core):
    """Return the files below M2M/ of a core: {path: checksums}"""
    def stop(error):
        raise error

    files = {}
    for folder, subfolders, names in os.walk(os.path.join(core, "M2M"), onerror=stop):
        where = os.path.relpath(folder, core).replace(os.sep, "/")
        subfolders[:] = [name for name in subfolders if where + "/" + name != SUBMODULE and name != ".git"]
        for name in names:
            path = os.path.join(folder, name)
            if name != ".git" and os.path.isfile(path) and not os.path.islink(path):
                files[where + "/" + name] = blob_ids(path)
    return files


def show_files(headline, files, brief):
    """files: a list of (path, mark)"""
    marks = [mark for _, mark in files if mark]
    counts = ", ".join("%d %s" % (marks.count(mark), mark) for mark in sorted(set(marks)))
    print("%s: %d%s" % (headline, len(files), " (%s)" % counts if counts else ""))
    if not brief:
        for path, mark in sorted(files):
            print("    %-11s %s" % (mark, path) if mark else "    " + path)


def has_git(core):
    """Is the core in a git repository? One that lies around the core and knows
    nothing of its files does not count."""
    return bool(git(core, "ls-files", "-z", "--", "M2M"))


def compare_record(root, record, releases, best):
    """Return remarks on lines of M2M/TEMPLATE.md in the core that do not fit the
    template or the files of the core."""
    remarks = []
    version = record.get("Version", "")
    commit = re.match(r"[0-9a-f]{7,40}(?!\w)", record.get("Commit", ""))
    if commit:
        commit = commit.group()
        tags = (git(root, "tag", "--points-at", commit) or "").split("\n")
        tags = sorted(filter(is_version, tags), key=version_key)
        if git(root, "rev-parse", "--verify", "--quiet", commit + "^{commit}") is None:
            remarks.append('The template has no commit %s. Either this clone of the template is older than the core, '
                           'or the line "Commit" names a commit of another repository.' % commit)
        elif tags and version not in tags:
            remarks.append('The commit %s is the one of %s, but the line "Version" says "%s".'
                           % (commit, tags[-1], version))
    names = {release.name: release.name for release in releases[:-1]}
    names[HEAD] = (read_record(root) or {}).get("Version", "")
    if not is_version(version) or not is_version(names[best.name]) or version == names[best.name]:
        return remarks
    if version not in names.values():
        remarks.append("This clone of the template does not know %s. Refresh it, or correct the line \"Version\"."
                       % version)
    elif version_key(version) > version_key(names[best.name]):
        remarks.append("The core says that it started from %s, but its files come from an older release. The line "
                       '"Version" is probably wrong, because files hardly ever travel backward.' % version)
    else:
        remarks.append("The core says that it started from %s. That can be right: a core that took over many changes "
                       "looks like one that started later." % version)
    return remarks


def show_qnice(releases, core):
    print("The commit of the submodule %s:" % SUBMODULE)
    for release in releases:
        print("%-15s %s" % (release.name, release.qnice or "none"))
    here = tree(core, "HEAD", SUBMODULE).get(SUBMODULE)
    if not has_git(core) or git(core, "rev-parse", "HEAD") is None:
        print("%-15s unknown, the core is not a git repository with a commit" % "the core")
    elif here is None or here[0] != "commit":
        print("%-15s none, %s is no submodule there" % ("the core", SUBMODULE))
    else:
        print("%-15s %s" % ("the core", here[1]))


# ---------------------------------------------------------------------------
# The commands
# ---------------------------------------------------------------------------

def attempt(check, *arguments):
    """Run a check. A file that is not a text is one more problem and no reason to
    stop, because a test ends with a line RESULT."""
    try:
        return check(*arguments)
    except NotText as e:
        return [str(e)]


def command_check(arguments):
    root = arguments.root
    has_text = os.path.isfile(os.path.join(root, CATALOGUE))
    has_cards = bool(list_cards(root))
    cards, problems = read_cards(root)
    broken = bool(problems)
    # A core without the catalogue may also be without the record
    if has_text or has_cards or os.path.isfile(os.path.join(root, RECORD)):
        problems += attempt(check_version, root)
    if has_cards and not has_text:
        problems.append("%s: the file is missing, but there is %s. A core that does not need the catalogue removes "
                        "both." % (CATALOGUE, CARDS))
    elif has_text and not cards and not broken:
        problems.append("%s: there are no cards, but there is %s. A core that does not need the catalogue removes "
                        "both." % (CARDS, CATALOGUE))
    elif arguments.index and has_text and broken:
        problems.append("%s: not compared, repair the cards first" % CATALOGUE)
    elif arguments.index and has_text:
        problems += attempt(check_index, root, cards)
    notes = check_references(cards)
    if arguments.index:
        problems += notes
        notes = []
    for problem in problems + ["note: " + note for note in notes]:
        print(problem)
    if has_text or has_cards:
        print("%d card%s" % (len(cards), "" if len(cards) == 1 else "s"))
    else:
        print("no catalogue in this repository: nothing to check")
    if problems:
        print("RESULT: FAIL %d problem%s" % (len(problems), "" if len(problems) == 1 else "s"))
        return 1
    print("RESULT: PASS")
    return 0


def command_index(arguments):
    cards = good_cards(arguments.root)
    if not arguments.write:
        print(make_index(cards), end="")
        return 0
    lines, begin, end, problem = find_markers(arguments.root)
    if problem:
        raise UsageError(problem)
    if lines[begin + 1:end] == between_markers(cards):
        print("%s: no change" % CATALOGUE)
        return 0
    write_index(arguments.root, lines, begin, end, cards)
    print("%s: changed, the index now has %d card%s" % (CATALOGUE, len(cards), "" if len(cards) == 1 else "s"))
    return 0


def command_list(arguments):
    if arguments.since and not is_version(arguments.since):
        raise UsageError("--since needs a version like %s." % FIRST_VERSION)
    for card in good_cards(arguments.root):
        if arguments.kind and card["kind"] != arguments.kind:
            continue
        if arguments.area and arguments.area not in card["area"].split(", "):
            continue
        if arguments.since and version_key(card["since"]) < version_key(arguments.since):
            continue
        refers = ",".join(name[:-len(".md")] for name in card["refers"])
        print("\t".join([card[key] for key in ("file", "kind", "area", "size", "since", "title")] + [refers]))
    return 0


def command_base(arguments):
    root = arguments.root
    core = arguments.core
    if not os.path.isdir(os.path.join(core, "M2M")):
        raise UsageError("%s has no folder M2M. Give the root folder of a core that was built with MiSTer2MEGA65."
                         % core)
    # The tool travels into every core together with M2M/. The tags there are the
    # releases of that core.
    if os.path.realpath(core) == os.path.realpath(root):
        wrong = "%s cannot be compared with itself." % root
    elif is_core(read_record(root)):
        wrong = "This tool belongs to a core and not to the template: %s." % root
    else:
        wrong = None
    if wrong:
        raise UsageError("%s %s" % (wrong, HOW_TO_BASE))
    releases = read_releases(root)
    files = read_core(core)

    record = read_record(core)
    if record is not None:
        print("The core says: %s (%s)" % (", ".join("%s: %s" % (key, record.get(key) or "empty")
                                                    for key in ("Version", "Commit", "Copied on")), RECORD))
        print()

    print("%-15s %6s %10s %8s %8s %5s" % ("Files in M2M/", "all", "identical", "changed", "missing", "old"))
    for number, release in enumerate(releases):
        release.compare(files, releases[:number])
        print("%-15s %6d %10d %8d %8d %5d"
              % (release.name, len(release.files), release.same,
                 len(release.files) - release.same - release.missing, release.missing, release.old))
    print("old: files that the core has in the state of an older release")
    print()

    # The newer release wins a tie, but a release wins against a commit without a name
    order = [release for release in releases[-1:] + releases[:-1] if release.same]
    if not order:
        raise UsageError("No file in M2M/ of this core is identical to one of a release. Its start is unknown.")
    best = max(enumerate(order), key=lambda entry: (entry[1].score(), entry[0]))[1]
    print("Started from: %s (%d of %d files are still identical)" % (best.name, best.same, len(best.files)))
    for release in releases:
        if release.same > best.same:
            print("%s has more identical files (%d), but the core also has %d file%s in the state of an older "
                  "release, so it did not start there." % (release.name[0].upper() + release.name[1:], release.same,
                                                           release.old, "" if release.old == 1 else "s"))
    if 2 * best.same < len(best.files):
        print("This result is weak, because fewer than half of the files are identical. Either the core changed "
              "most of M2M/, or it started from a commit between two releases.")
    for remark in compare_record(root, record or {}, releases, best):
        print(remark)
    print()

    def mark(path):
        if releases[-1].has(files, path):
            return "=template"
        return "changed" if path in releases[-1].files else "own"

    different = [(path, mark(path)) for path in best.files if path in files and not best.has(files, path)]
    removed = [(path, "") for path in best.files if path not in files]
    ignored = git(core, "ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--", "M2M")
    ignored = set((ignored or "").split("\0")) - set(best.files) if has_git(core) else set()
    only = [(path, mark(path)) for path in files if path not in best.files and path not in ignored]
    show_files("Files of %s that differ in the core" % best.name, different, arguments.brief)
    show_files("Files that %s does not have" % best.name, only, arguments.brief)
    show_files("Files of %s that the core does not have" % best.name, removed, arguments.brief)
    if ignored & set(files):
        print("Not counted, because git ignores them in the core: %d" % len(ignored & set(files)))
    print()
    show_qnice(releases, core)
    return 0


def main():
    # A file name with an umlaut is no reason to stop
    sys.stdout.reconfigure(errors="backslashreplace")

    root = argparse.ArgumentParser(add_help=False)
    root.add_argument("--root", metavar="FOLDER", default=argparse.SUPPRESS,
                      help="work on this repository instead of the one that contains the tool")
    parser = argparse.ArgumentParser(description="The catalogue of changes that an existing core can take over.",
                                     epilog="The head of this file explains the cards and the commands.",
                                     parents=[root])
    commands = parser.add_subparsers(dest="command", metavar="command", required=True)

    command = commands.add_parser("check", parents=[root], help="check the cards")
    command.add_argument("--index", action="store_true",
                         help="also check the index in %s and that every card that is named exists" % CATALOGUE)
    command.set_defaults(run=command_check)

    command = commands.add_parser("index", parents=[root], help="print the index of the cards")
    command.add_argument("--write", action="store_true", help="write it into %s" % CATALOGUE)
    command.set_defaults(run=command_index)

    command = commands.add_parser("list", parents=[root], help="one card per line: file, kind, area, size, "
                                                               "since, title and the cards that it refers to, "
                                                               "separated by tabs")
    command.add_argument("--kind", choices=KINDS)
    command.add_argument("--area", choices=AREAS, help="cards that have this area, also as the second or third one")
    command.add_argument("--since", metavar="VERSION", help="only cards that came with this version or later")
    command.set_defaults(run=command_list)

    command = commands.add_parser("base", parents=[root], help="find the release that a core started from")
    command.add_argument("core", help="the root folder of the core; it is only read")
    command.add_argument("--brief", action="store_true", help="count the files instead of listing them")
    command.set_defaults(run=command_base)

    arguments = parser.parse_args()
    arguments.root = os.path.abspath(getattr(arguments, "root", ROOT))
    try:
        if not os.path.isdir(os.path.join(arguments.root, "M2M")):
            raise UsageError("%s has no folder M2M. It has to be the root folder of the template or of a core."
                             % arguments.root)
        return arguments.run(arguments)
    except (UsageError, OSError) as e:
        print("ERROR: %s" % e, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
