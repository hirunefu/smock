"""Tests of the mutation runner's schema build, scripts/mutation/schema.py,
on the packages clock and cmd/tell of the fixture module
scripts/mutation/fixture, a library and the program that runs it, whose
comments give the outcome of each function's BODY mutant, and on smock's
own server and cmd/smock, whose sources they read and never build.

#344's acceptance criterion asks for it: "One build, in the mutation
copy's own target directory, holds a BODY mutant for every function ...
that has a default for its return type, each switched on only when the
variable names it; the variable is read once at startup. Each mutant is
type-checked before it enters the schema; one that fails is left out and
counted as unviable. With the variable unset, the binary behaves as the
plain one. Functions with no default are counted as skipped."

They need python3, git, moon and moonc (the toolchain of
.moonbit-version), and a C compiler, since the program builds natively.

usage: python3 -m unittest discover -s scripts/mutation -v
"""

import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import choice
import native
import run
import schema
from test_choice import fixture_history
from test_native import logging_moon

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
FINDER = [sys.executable, str(HERE / "sites.py")]
PACKAGES = ["clock", "cmd/tell"]

# The mutants of the fixture that operator set v1 makes, in the order of
# their numbers, from 1: the BODY sites of clock, then those of cmd/tell.
# The other three functions, after_midnight, is_morning and command, have
# none, as a comment in each says.
BODIES = [
    "clock/clock.mbt,is_hour,BODY,{…},{ false },0",
    'clock/clock.mbt,Hour::words,BODY,{…},{ "" },0',
    "clock/clock.mbt,step,BODY,{…},{ 0 },0",
    "clock/clock.mbt,count_down,BODY,{…},{ 0 },0",
    "cmd/tell/main.mbt,run,BODY,{…},{ 0 },0",
    "cmd/tell/main.mbt,usage,BODY,{…},{ 0 },0",
]
# The listed mutants that v1 does not make, in the list's order, from 7:
# the implementation that writes no return type, and two of a wrong type,
# one in each package.
MORNING = "clock/clock.mbt,impl Halved for Hour with is_morning,BODY,{…},{ false },0"
WRONG_CLOCK = "clock/clock.mbt,Hour::after_midnight,BODY,{…},{ 0 },0"
WRONG_TELL = "cmd/tell/main.mbt,command,BODY,{…},{ 0 },0"
# Every command of the program, and one it does not have, as arguments.
COMMANDS = ("help", "valid 9", "valid 24", "morning 9", "morning 12", "say 9", "turns 3", "what 3", "")
# What each mutant changes, by its number: the commands whose exit status or
# stdout is another than the plain program's, with those they have instead,
# from the default that takes the body's place. With step's, number 3, the
# count of `turns 3` never ends.
CHANGES = {
    1: {"valid 9": (1, "")},
    2: {"say 9": (0, "\n")},
    3: {"turns 3": None},
    4: {"turns 3": (0, "")},
    5: {"valid 24": (0, ""), "morning 12": (0, ""), "say 9": (0, ""), "turns 3": (0, ""), "what 3": (0, "")},
    6: {"what 3": (0, ""), "": (0, "")},
    7: {"morning 9": (1, "")},
}


def site(number, line, column, original, replacement, operator="BODY"):
    """A mutant of a file, made by hand."""
    return {"id": f"m{number}", "number": number, "file": "a.mbt", "operator": operator, "line": line,
            "column": column, "original": original, "replacement": replacement}


def entry(root, commit, found, definition, replacement):
    """A line of a list that gives a function that the finder skipped
    another body, by offset on a commit."""
    skipped = next(s for _, rest in found.values() for s in rest if s["definition"] == definition)
    text = (root / skipped["file"]).read_text(encoding="utf-8")
    offset = sum(len(line) + 1 for line in text.split("\n")[: skipped["line"] - 1]) + skipped["column"] - 1
    return {"file": skipped["file"], "offset": offset, "original": skipped["original"], "replacement": replacement,
            "commit": commit, "operator": "BODY"}


class TextTest(unittest.TestCase):
    """What the schema writes, without a compiler."""

    def test_a_switch_holds_the_replacement_and_the_original(self):
        self.assertEqual(schema.switch(site(17, 1, 1, "{\n  1\n}", "{ 0 }")),
                         "{ if @mutant.on(17) { 0 } else {\n  1\n} }")

    def test_a_change_that_has_no_switch_stops_the_schema(self):
        # An operator that the schema has no form for, and a BODY mutant of
        # a list whose text is no block.
        for mutant in (site(1, 1, 1, "<", "<=", "ROR"), site(1, 1, 1, "{ 1 }", "0"), site(1, 1, 1, "1", "{ 0 }")):
            with self.assertRaisesRegex(schema.SchemaError, "m1: the schema has no switch for this change"):
                schema.switch(mutant)

    def test_the_text_of_a_file_with_its_switches_and_where_they_lie(self):
        text = "fn f() -> Int32 { 1 }\nfn g() -> Unit {\n  h()\n}\n"
        changed, spans = schema.switched(text, [site(2, 2, 16, "{\n  h()\n}", "{ () }"),
                                                site(1, 1, 17, "{ 1 }", "{ 0 }")])
        self.assertEqual(changed, "fn f() -> Int32 { if @mutant.on(1) { 0 } else { 1 } }\n"
                                  "fn g() -> Unit { if @mutant.on(2) { () } else {\n  h()\n} }\n")
        self.assertEqual(spans, [((1, 17), (1, 54), 1), ((2, 16), (4, 4), 2)])

    def test_a_mutant_that_is_not_where_it_says_or_shares_its_text_stops_the_schema(self):
        text = "fn f() -> Int32 { 1 }\n"
        with self.assertRaisesRegex(schema.SchemaError, "m1: its original text is not at 1:16"):
            schema.switched(text, [site(1, 1, 16, "{ 1 }", "{ 0 }")])
        with self.assertRaisesRegex(schema.SchemaError, "m2: another mutant of the schema changes the same text"):
            schema.switched(text, [site(1, 1, 17, "{ 1 }", "{ 0 }"), site(2, 1, 17, "{ 1 }", "{ 2 }")])

    def test_smocks_sources_come_back_when_each_switch_gives_way_to_its_original(self):
        # "With the variable unset, the binary behaves as the plain one"
        # (#344): in server and cmd/smock, each switch holds the text it
        # took the place of, and nothing else of a file changes, nor the
        # line of any of it.
        directories = ["server", "cmd/smock"]
        found = {d: run.find_sites(FINDER, REPO, d) for d in directories}
        mutants = schema.numbered(directories, found)
        files = {m["file"] for m in mutants}
        self.assertLessEqual({"server/tls.mbt", "cmd/smock/main.mbt"}, files)
        for file in sorted(files):
            text = (REPO / file).read_text(encoding="utf-8")
            mine = [m for m in mutants if m["file"] == file]
            changed, spans = schema.switched(text, mine)
            self.assertEqual(changed.count("\n"), text.count("\n"), file)
            self.assertEqual([m["number"] for m in mine], [number for _, _, number in spans], file)
            for mutant in mine:
                self.assertEqual(changed.count(schema.switch(mutant)), 1, mutant["id"])
                changed = changed.replace(schema.switch(mutant), mutant["original"])
            self.assertEqual(changed, text, file)

    def test_a_package_imports_the_switch_whatever_its_moon_pkg_holds(self):
        line = '  "m/mutant",\n'
        tests = 'import {\n  "m/a",\n} for "test"\n'
        source = 'import {\n  "m/b",\n}\n'
        for text, expected in (("", f"import {{\n{line}}}\n\n"),
                               (tests, f"import {{\n{line}}}\n\n{tests}"),
                               (source + tests, f'import {{\n{line}  "m/b",\n}}\n{tests}'),
                               (tests + source, f'{tests}import {{\n{line}  "m/b",\n}}\n')):
            self.assertEqual(schema.with_import(text, "m/mutant"), expected)

    def test_an_error_blames_the_mutant_whose_switch_holds_its_start(self):
        spans = {"a.mbt": [((1, 17), (1, 54), 1), ((2, 16), (4, 4), 2)]}
        self.assertEqual(schema.blamed([("a.mbt", "1:38-1:39", "wrong"), ("a.mbt", "3:3-3:6", "one"),
                                        ("a.mbt", "4:3-5:1", "two")], spans),
                         {1: "a.mbt:1:38-1:39: wrong", 2: "a.mbt:3:3-3:6: one\na.mbt:4:3-5:1: two"})
        # Before a switch, after one, in another file, and nowhere.
        self.assertEqual(schema.blamed([("a.mbt", "1:16-1:20", ""), ("a.mbt", "4:4-4:5", ""),
                                        ("b.mbt", "1:20-1:21", ""), ("", "", "")], spans), {})


class SchemaTest(unittest.TestCase):
    """One schema of the fixture's clock and cmd/tell, whose list adds an
    implementation that v1 skips and two mutants of a wrong type, built
    beside the plain program."""

    @classmethod
    def setUpClass(cls):
        # An abort on purpose leaves no core dump.
        native.dump_no_core()
        cls.tmp = Path(tempfile.mkdtemp(prefix="test-schema-"))
        cls.addClassCleanup(shutil.rmtree, cls.tmp, ignore_errors=True)
        moon, cls.log = logging_moon(cls.tmp)
        root = cls.tmp / "root"
        commit = fixture_history(root)
        cls.found = {d: run.find_sites(FINDER, root, d) for d in PACKAGES}
        path = cls.tmp / "list.jsonl"
        lines = [entry(root, commit, cls.found, *of) for of in (
            ("impl Halved for Hour with is_morning", "{ false }"), ("Hour::after_midnight", "{ 0 }"),
            ("command", "{ 0 }"))]
        # A listed mutant that v1 makes has v1's number.
        of_v1 = next(s for s in cls.found["clock"][0] if s["id"] == BODIES[0])
        lines.insert(1, {k: of_v1[k] for k in ("file", "definition", "operator", "original", "replacement", "ordinal")})
        path.write_text("".join(json.dumps(line) + "\n" for line in lines), encoding="utf-8")
        chosen, unapplied = choice.resolve(root, path, choice.read_list(path), cls.found, PACKAGES)
        assert not any(unapplied.values()), unapplied
        cls.listed = [mutant for d in PACKAGES for mutant in chosen[d]]
        cls.mutants = schema.numbered(PACKAGES, cls.found, cls.listed)
        cls.schema = cls.make("schema", root)
        cls.schema.check([str(moon)], cls.tmp / "schema-target")
        cls.binary = cls.schema.build([str(moon)], cls.tmp / "schema-target", "cmd/tell")
        # The plain program: a schema of no mutants changes no source.
        cls.plain = cls.make("plain", root, mutants=[]).build(["moon"], cls.tmp / "plain-target", "cmd/tell")
        cls.root = root

    @classmethod
    def make(cls, name, root, mutants=None):
        """A schema in a tree of its own, a copy of root's files."""
        tree = cls.tmp / f"{name}-tree"
        run.sync(root, tree, run.listed_files(root))
        return schema.Schema(tree, run.package_name(root, "."), cls.mutants if mutants is None else mutants)

    @staticmethod
    def tell(binary, command, value=None, limit=20):
        """Runs the program with a command's arguments, and with the
        variable set to value, or unset, for limit seconds at most: its
        exit status, and what it wrote to stdout and to stderr."""
        environment = {k: v for k, v in os.environ.items() if k != schema.VARIABLE}
        if value is not None:
            environment[schema.VARIABLE] = str(value)
        result = subprocess.run([binary, *shlex.split(command)], env=environment, capture_output=True, text=True,
                                timeout=limit)
        return result.returncode, result.stdout, result.stderr

    def test_the_numbers_run_over_v1s_mutants_and_then_the_listed_ones_outside_it(self):
        self.assertEqual([(m["number"], m["id"]) for m in self.mutants],
                         list(enumerate([*BODIES, MORNING, WRONG_CLOCK, WRONG_TELL], start=1)))
        # The packages' order is the run's, and without a list, v1's alone.
        other = schema.numbered(PACKAGES[::-1], self.found)
        self.assertEqual([m["id"] for m in other], BODIES[4:] + BODIES[:4])
        self.assertEqual([self.schema.number(s) for s in self.listed], [7, 1, 8, 9])
        # A listed mutant of another operator is no BODY mutant, and stops
        # the schema, which has no switch for it.
        ror = next(s for s in self.found["clock"][0] if s["operator"] == "ROR")
        mutants = schema.numbered(PACKAGES, self.found, [dict(ror, in_operator_set=True)])
        self.assertEqual((mutants[-1]["number"], mutants[-1]["id"]), (7, ror["id"]))
        with self.assertRaisesRegex(schema.SchemaError, "the schema has no switch for this change of ROR"):
            self.make("ror", self.root, mutants).write()

    def test_a_mutant_that_does_not_check_is_taken_out_and_the_others_stay(self):
        # Each of the two of a wrong type, with the compiler's message, at
        # its place in the schema's text.
        self.assertEqual(sorted(self.schema.unviable), [8, 9])
        self.assertRegex(self.schema.unviable[8], r"^clock/clock\.mbt:\d+:\d+-\d+:\d+: Expr Type Mismatch")
        self.assertRegex(self.schema.unviable[9], r"^cmd/tell/main\.mbt:\d+:\d+-\d+:\d+: Expr Type Mismatch")
        # moon checks cmd/tell once clock passes: a round for each error,
        # and the one that passes. The program is built once.
        commands = [line.split()[0] for line in self.log.read_text().splitlines()]
        self.assertEqual(commands, ["check", "check", "check", "build"])

    def test_with_the_variable_unset_or_empty_the_program_is_the_plain_one(self):
        for command in COMMANDS:
            plain = self.tell(self.plain, command)
            self.assertEqual(self.tell(self.binary, command), plain, command)
            self.assertEqual(self.tell(self.binary, command, value=""), plain, command)
        # The commands do what the fixture says, so the plain program is no
        # broken one: 24 is no hour, and 3 turns count 3 down.
        self.assertEqual([self.tell(self.plain, c)[0] for c in COMMANDS], [0, 0, 1, 0, 1, 0, 3, 2, 2])

    def test_each_number_switches_its_own_mutant_on_and_no_other(self):
        for number, changes in CHANGES.items():
            for command in COMMANDS:
                if changes.get(command, "") is None:
                    with self.assertRaises(subprocess.TimeoutExpired):
                        self.tell(self.binary, command, number, limit=1)
                    continue
                expected = changes.get(command, self.tell(self.plain, command)[:2])
                self.assertEqual(self.tell(self.binary, command, number)[:2], expected, (number, command))

    def test_text_that_names_no_mutant_of_the_schema_aborts_as_the_program_starts(self):
        # An unviable mutant's number, 0, a number past the last, and texts
        # that are no number as the schema writes it. `help` calls no
        # function that has a mutant, so the program aborts before it.
        for value in (8, 9, 0, 10, -1, "01", " 1", "is_hour"):
            status, stdout, stderr = self.tell(self.binary, "help", value)
            self.assertNotEqual(status, 0, value)
            self.assertEqual(stdout, "", value)
            self.assertIn(f"SMOCK_MUTANT is {value}, which names no mutant of this schema", stderr)

    def test_any_aborts_in_the_first_function_that_has_a_mutant(self):
        self.assertEqual(self.tell(self.binary, "help", schema.ANY), self.tell(self.plain, "help"))
        for command in COMMANDS[1:]:
            status, stdout, stderr = self.tell(self.binary, command, schema.ANY)
            self.assertNotEqual(status, self.tell(self.plain, command)[0], command)
            self.assertEqual(stdout, "", command)
            self.assertIn("SMOCK_MUTANT is any, and a function that has a mutant was called", stderr)

    def test_an_unviable_mutant_never_runs_and_its_record_says_why(self):
        # #344: "one that fails is left out and counted as unviable". The
        # records are in the run's order, whatever runs.
        sites = [s for s in self.listed if s["file"].startswith("clock/")]
        ran = []

        def judge(held):
            ran.extend(s["id"] for s in held)
            return [dict(s, outcome="killed") for s in held]

        records = self.schema.records("mutation/fixture/clock", sites, judge)
        self.assertEqual(ran, [MORNING, BODIES[0]])
        self.assertEqual([(r["number"], r["id"], r["outcome"]) for r in records],
                         [(7, MORNING, "killed"), (1, BODIES[0], "killed"), (8, WRONG_CLOCK, "unviable")])
        unviable = records[2]
        self.assertEqual((unviable["package"], unviable["backend"], unviable["killing_tests"], unviable["message"]),
                         ("mutation/fixture/clock", "native", [], self.schema.unviable[8]))
        self.assertEqual(run.outcome_counts(records)["unviable"], 1)

    def test_the_digest_is_the_schemas(self):
        summary = self.schema.summary()
        self.assertEqual((summary["mutants"], summary["unviable"]), (9, 2))
        self.assertRegex(summary["digest"], r"^sha256:[0-9a-f]{64}$")
        # The same mutants and unviable ones give the same digest, and any
        # other gives another: one unviable mutant less, another text, and
        # other numbers.
        again = self.make("again", self.root)
        again.unviable = dict(self.schema.unviable)
        self.assertEqual(again.summary(), summary)
        del again.unviable[9]
        others = [again, self.make("again", self.root, [dict(self.mutants[0], replacement="{ true }")]
                                   + self.mutants[1:]),
                  self.make("again", self.root, schema.numbered(PACKAGES[::-1], self.found, self.listed))]
        for other in others[1:]:
            other.unviable = dict(self.schema.unviable)
        self.assertEqual(len({s.summary()["digest"] for s in [self.schema, *others]}), 4)

    def test_an_error_that_is_no_mutants_stops_the_schema(self):
        # A function of the source that is wrong with or without a mutant.
        broken = self.make("broken", self.root)
        path = broken.tree / "clock" / "more.mbt"
        path.write_text('///|\npub fn more() -> Int32 {\n  "more"\n}\n', encoding="utf-8")
        broken.mutants = broken.mutants[:7]
        with self.assertRaisesRegex(schema.SchemaError, "(?s)none of its mutants is to blame:.*more.mbt"):
            broken.check(["moon"], self.tmp / "broken-target")
        self.assertEqual(broken.unviable, {})


if __name__ == "__main__":
    unittest.main()
