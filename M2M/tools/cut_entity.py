#!/usr/bin/env python3
"""Cut the declaration of an entity out of a VHDL file and give it an empty body.

    cut_entity.py <file.vhd> <entity> <output.vhd>

A simulator then checks every instance of the entity against its real ports and
generics, without the files that the real body needs. With "all" as the entity,
the script does this for every entity in the file.

The output has the same line numbers as the source, so an error message points
to the right line of the original file. Packages in the source are left out;
analyze them from their own file first.

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import re
import sys


def blank_comments(text):
    """Return the text with comments and string contents replaced by spaces.

    All positions stay the same, so that a match in the result is also the
    position in the original text.
    """
    token = re.compile(
        r"--[^\n]*"               # comment up to the end of the line
        r"|/\*.*?\*/"             # VHDL-2008 block comment
        # string literal, also with a base: the x in x"0F" is no name
        r"|(?:(?<!\w)\d*[sSuU]?[bBoOxXdD])?\"(?:[^\"\n]|\"\")*\""
        # character literal, for example '"' or ';'. Behind a name an apostrophe begins an
        # attribute or a qualified expression: std_logic_vector'('0' & a)
        r"|(?<!\w)'(?:[^\n])'",
        re.S)

    def blank(match):
        return re.sub(r"[^\n]", " ", match.group(0))

    return token.sub(blank, text)


def find_entities(code):
    """Return (name, start of context clause, end) of each entity in the code."""
    result = []
    for start in re.finditer(r"\bentity\s+(\w+)\s+is\b", code, re.I):
        name = start.group(1)
        end = re.compile(r"\bend\b(\s+entity)?(\s+" + name + r")?\s*;", re.I).search(code, start.end())
        if not end:
            raise ValueError("no end of entity " + name)
        # the library and use clauses directly in front of the entity
        context = re.search(r"(?:\b(?:library|use|context)\b[^;]*;\s*)*\Z", code[:start.start()], re.I)
        result.append((name, context.start(), end.end()))
    return result


def cut(text, wanted):
    """Return the VHDL text with the wanted entity ("all": every entity) and an empty body."""
    code = blank_comments(text)
    entities = [e for e in find_entities(code) if wanted.lower() in ("all", e[0].lower())]
    if not entities:
        raise ValueError("no entity " + wanted)
    out = []
    pos = 0
    for name, start, end in entities:
        out.append(re.sub(r"[^\n]", "", text[pos:start]))
        out.append(text[start:end])
        out.append(" architecture empty of {0} is begin end architecture empty;".format(name))
        pos = end
    return "".join(out) + "\n"


def main():
    if len(sys.argv) != 4:
        print(__doc__.split("\n\n")[1].strip(), file=sys.stderr)
        return 2
    source, wanted, output = sys.argv[1:]
    with open(source, encoding="latin-1") as f:
        text = f.read()
    try:
        result = cut(text, wanted)
    except ValueError as error:
        print("cut_entity.py: {0}: {1}".format(source, error), file=sys.stderr)
        return 1
    with open(output, "w", encoding="latin-1") as f:
        f.write(result)
    return 0


if __name__ == "__main__":
    sys.exit(main())
