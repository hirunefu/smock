#!/usr/bin/env python3
"""Checks the list of packages at L4, mutation/l4-packages.txt (#312,
CONTRIBUTING.md, "The ladder"), which the merge check and the release's
check of the latest weekly run read. The list names one package a line, by
its directory, as mutation/site-counts/ names it. A name that is no
package holds nothing at L4: the merge check passes over it, and the
release's check refuses every release, as no weekly run runs it. So each
name must have its file of site counts, mutation/site-counts/<name>.jsonl,
and no name may come twice.

usage: python3 scripts/check-l4-packages.py [<tree>]

<tree> is the checkout to check: this one, unless it is given.

A line names what is left of it once its comment, from a #, is cut off
and its white space stripped, and a line left blank names nothing: the
check reads the list with the merge check's own reading
(scripts/check-merge.py, l4_names), which is also how the release's check
of the weekly run (scripts/check-weekly-run.py) reads it. A name is a path
below the checkout: names of directories joined by /, none of them empty,
. or .. (cmd/smock for the package in cmd/smock).

It prints each problem as <list>:<line>: <name>: <what is wrong>, and then
a count. It exits with 1 when it found a problem, and with 2 when the list
cannot be read or the arguments are not one tree.

CI runs it on every push (ci.yml). scripts/test-check-l4-packages.sh tests
it.
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
LIST = "mutation/l4-packages.txt"
COUNTS = "mutation/site-counts"


def load(name, path):
    """A script beside this one, as a module."""
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


check_merge = load("check_merge", os.path.join(HERE, "check-merge.py"))


def plural(count, word):
    return f"{count} {word}" if count == 1 else f"{count} {word}s"


def problems_of(text, root):
    """The problems of the list's text, each as (line, name, what is
    wrong), given the tree's files of site counts under root, and how many
    names the list gives."""
    names = check_merge.l4_names(text)
    problems = []
    first = {}
    for number, name in names:
        if name in first:
            problems.append((number, name, f"named again, first on line {first[name]}"))
            continue
        first[name] = number
        parts = name.split("/")
        if any(part in ("", ".", "..") for part in parts):
            problems.append((number, name, "is not a package's directory, a path below the checkout"))
        elif not os.path.isfile(os.path.join(root, COUNTS, *parts[:-1], parts[-1] + ".jsonl")):
            problems.append((number, name,
                             f"{COUNTS}/ has no {name}.jsonl, so no package has that directory"))
    return problems, len(names)


def main(argv):
    if len(argv) > 2 or any(arg.startswith("-") for arg in argv[1:]):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    root = argv[1] if len(argv) > 1 else os.path.dirname(HERE)
    path = os.path.join(root, LIST)
    shown = path if len(argv) > 1 else LIST
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read()
    except (OSError, UnicodeDecodeError) as error:
        why = error.strerror if isinstance(error, OSError) else str(error)
        print(f"check-l4-packages: cannot read {shown}: {why}", file=sys.stderr)
        return 2
    problems, names = problems_of(text, root)
    for number, name, what in problems:
        print(f"{shown}:{number}: {name}: {what}")
    if problems:
        print(f"check-l4-packages: {plural(names, 'name')}, {plural(len(problems), 'problem')}")
        return 1
    if names == 0:
        print("check-l4-packages: no package is at L4")
    else:
        print(f"check-l4-packages: {plural(names, 'package')} at L4, each with its site counts")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
