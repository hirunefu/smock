"""Tests of the mutation runner's runs through e2e, scripts/mutation/e2e.py
and run.py --through-e2e, on the fixture module scripts/mutation/fixture:
its program cmd/tell and the package clock, which only the program's e2e
tests reach, as smock's cmd/smock and server. A comment in each function
gives the outcome of its BODY mutant with those tests, and the reason.

#344's acceptance criteria ask for it: "The baseline runs twice on the
schema binary with the variable unset. Each mutant runs the whole e2e
suite. A kill counts only when the failing tests fail again with the
variable set and pass with it unset, and a time-out is confirmed by the
rule of #301"; and the report "lists the pseudo-tested functions (BODY
mutants that survive) and, for each killed mutant, the e2e tests that
killed it". The rules of the confirmation and of the time limit are #301's
and #431's (CONTRIBUTING.md, "Outcomes and kill credit").

They need python3, git, jq, moon and moonc (the toolchain of
.moonbit-version), a C compiler, since the program and its tests build
natively, and Linux, whose /proc names each process's binary. One mutant
times out, whose limit is about 4 s.

usage: python3 -m unittest discover -s scripts/mutation -v
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

import confirm
import e2e
import run
import schema
from test_choice import fixture_history, read_lines
from test_native import logging_moon
from test_schema import BODIES, FINDER, MORNING, PACKAGES, WRONG_CLOCK, WRONG_TELL, entry

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
RUN = HERE / "run.py"
MERGE = HERE / "merge.py"
TESTS = "mutation/fixture/e2e"
# The e2e tests of the fixture, in moon's order.
ALSO = "the machine lets the test do what TELL_ALSO asks for"
HELP = "tell says what it is for"
HOUR = "9 is an hour of the day"
NO_HOUR = "24 is no hour of the day"
NOON = "9 comes before noon"
TURNS = "it takes 3 turns to count down from 3"
WRONG_CALL = "a command that tell does not have is a wrong call"
# What the first of them says when it skips.
SKIP = '"what TELL_ALSO asks for" (e2e/tell_test.mbt): this machine lacks it'
# What the comments of the fixture's functions say of each mutant: its
# number, its outcome, and the tests that kill it. The last two do not
# check, so they never run.
OUTCOMES = {
    BODIES[0]: (1, "killed", [HOUR]),
    BODIES[1]: (2, "survived", []),
    BODIES[2]: (3, "timed out", []),
    BODIES[3]: (4, "killed", [TURNS]),
    BODIES[4]: (5, "killed", [NO_HOUR, TURNS, WRONG_CALL]),
    BODIES[5]: (6, "killed", [WRONG_CALL]),
    MORNING: (7, "killed", [NOON]),
    WRONG_CLOCK: (8, "unviable", []),
    WRONG_TELL: (9, "unviable", []),
}
KEY = ("file", "definition", "operator", "original", "replacement", "ordinal")


def through(root, tmp, out, *args, moon="moon", **variables):
    """Runs run.py --through-e2e on the fixture's program, with variables
    beside the environment."""
    environment = {k: v for k, v in os.environ.items() if k not in ("TELL_ALSO", "TELL_UNDER", schema.VARIABLE)}
    return subprocess.run(
        [sys.executable, str(RUN), "--root", str(root), "--work", str(tmp / "work"), "--out", str(out),
         "--moon", str(moon), "--through-e2e", "cmd/tell", *args],
        capture_output=True, text=True, env=dict(environment, **variables))


class ThroughE2eTest(unittest.TestCase):
    """One run of a list with every mutant of clock and cmd/tell, those of
    OUTCOMES, whose first test writes down what each run of the tests gave
    it, and leaves a process behind when mutant 3 is on; and more runs in
    the same work directory, whose builds they reuse."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="test-e2e-"))
        cls.addClassCleanup(shutil.rmtree, cls.tmp, ignore_errors=True)
        cls.root = cls.tmp / "root"
        commit = fixture_history(cls.root)
        found = {d: run.find_sites(FINDER, cls.root, d) for d in PACKAGES}
        lines = [{k: site[k] for k in KEY} for d in PACKAGES for site in found[d][0] if site["operator"] == "BODY"]
        lines += [entry(cls.root, commit, found, *of) for of in (
            ("impl Halved for Hour with is_morning", "{ false }"), ("Hour::after_midnight", "{ 0 }"),
            ("command", "{ 0 }"))]
        cls.list = cls.tmp / "list.jsonl"
        cls.list.write_text("".join(json.dumps(line) + "\n" for line in lines), encoding="utf-8")
        cls.moon, cls.log = logging_moon(cls.tmp)
        cls.runs = cls.tmp / "runs.txt"
        also = (f'echo "${{SMOCK_MUTANT-unset}} $SMOCK_E2E_PATIENCE_MS $(ulimit -v)" >>"{cls.runs}";'
                ' if [ "$SMOCK_MUTANT" = 3 ]; then setsid "$SMOCK_E2E_BINARY" turns 3 >/dev/null 2>&1 & fi')
        cls.out = cls.tmp / "out"
        cls.result = through(cls.root, cls.tmp, cls.out, "--list", str(cls.list), "--patience-ms", "1500",
                             "--no-skips", moon=cls.moon, TELL_ALSO=also, SMOCK_MUTANT="1")
        if cls.result.returncode != 0:
            raise AssertionError(f"run.py failed ({cls.result.returncode}):\n{cls.result.stderr}")
        cls.binary = Path(re.search(r"^cmd/tell: a schema of .*, in (.*)$", cls.result.stderr, re.MULTILINE).group(1))
        cls.addClassCleanup(e2e.stop_left, cls.binary, 0)
        cls.records = {r["id"]: r for r in read_lines(cls.out / "mutants.jsonl")}
        cls.summary = json.loads((cls.out / "summary.json").read_text(encoding="utf-8"))
        cls.report = (cls.out / "report.md").read_text(encoding="utf-8")

    def another(self, name, *args, mutant=BODIES[0], **variables):
        """A run of one mutant, is_hour's unless given, in the same work
        directory: how it ended, and where its output is."""
        out = self.tmp / name
        return through(self.root, self.tmp, out, "--mutant", mutant, *args, "clock", "cmd/tell", **variables), out

    def test_each_mutant_has_the_outcome_that_the_fixture_gives(self):
        self.assertEqual({i: (r["number"], r["outcome"], [t["name"] for t in r["killing_tests"]])
                          for i, r in self.records.items()}, OUTCOMES)
        clock, tell = self.summary["packages"]
        self.assertEqual([(p["mutants"], p["killed"], p["timed_out"], p["survived"], p["unviable"])
                          for p in (clock, tell)], [(6, 3, 1, 1, 1), (3, 2, 0, 0, 1)])
        # The functions whose BODY mutant survives.
        self.assertEqual([f["definition"] for p in (clock, tell) for f in p["pseudo_tested"]], ["Hour::words"])
        self.assertIn("- `Hour::words` (clock/clock.mbt): Unexplained.", self.report)
        for record in self.records.values():
            self.assertEqual(record["backend"], "native", record["id"])

    def test_the_program_and_its_tests_are_each_built_once(self):
        commands = self.log.read_text(encoding="utf-8").splitlines()
        self.assertEqual(len([c for c in commands if c.startswith("build ")]), 1, commands)
        self.assertEqual(len([c for c in commands if "--build-only" in c]), 1, commands)
        for record in self.records.values():
            self.assertEqual(record["timings"]["build_s"], 0, record["id"])

    def test_the_tests_run_twice_without_a_mutant_and_confirm_each_kill_and_time_out(self):
        # #344: "The baseline runs twice on the schema binary with the
        # variable unset. Each mutant runs the whole e2e suite. A kill counts
        # only when the failing tests fail again with the variable set and
        # pass with it unset, and a time-out is confirmed by the rule of
        # #301." Here is each run of the tests, by its value of SMOCK_MUTANT,
        # which the runner's own environment never gives. The self-test comes
        # between.
        runs = [line.split() for line in self.runs.read_text(encoding="utf-8").splitlines()]
        expected = ["unset", "unset", "any"]
        for record in self.records.values():
            number = str(record["number"])
            expected += {"survived": [number], "unviable": []}.get(record["outcome"], [number, number, "unset"])
        self.assertEqual([mutant for mutant, _, _ in runs], expected)
        for identifier in (BODIES[0], BODIES[2]):
            record = self.records[identifier]
            self.assertEqual(record["confirmation"], "confirmed")
            self.assertEqual(set(record["ended"]), {"run", "again", "without"})
        self.assertTrue(self.records[BODIES[2]]["ended"]["again"]["timed_out"])

    def test_every_run_has_the_same_patience_and_memory_limit(self):
        runs = [line.split() for line in self.runs.read_text(encoding="utf-8").splitlines()]
        self.assertEqual({tuple(rest) for _, *rest in runs}, {("1500", str(e2e.MEMORY_LIMIT // 1024))})
        self.assertEqual(self.summary["selection"]["through_e2e"], {"program": "cmd/tell", "patience_ms": 1500})
        self.assertIn("- Each test waited at most 1500 ms for the program (SMOCK_E2E_PATIENCE_MS), and no process"
                      " could map more than 4.0 GiB of memory.", self.report)

    def test_a_process_that_a_run_leaves_behind_is_stopped_and_counted(self):
        # The two runs with mutant 3, whose process counts without an end.
        self.assertEqual(self.summary["packages"][0]["through_e2e"]["left_processes"], 2)
        self.assertEqual(e2e.running(self.binary), [])
        self.assertIn("- Processes of the program that the runs left behind, now stopped: 2.", self.report)

    def test_the_self_test_names_the_tests_that_call_no_mutated_function(self):
        mine = self.summary["packages"][0]["through_e2e"]["self_test"]
        self.assertEqual(mine["failed_tests"], 6)
        self.assertEqual(mine["passed"], [f"{TESTS}/tell_test.mbt:{name}" for name in (ALSO, HELP)])
        self.assertIn("6 tests failed. 2 passed, so they call no such function, or the variable does not reach the"
                      f" program they start: `{TESTS}/tell_test.mbt:{HELP}`, `{TESTS}/tell_test.mbt:{ALSO}`.",
                      self.report)

    def test_the_kill_matrix_names_the_e2e_tests(self):
        matrix = json.loads((self.out / "matrix" / "cmd" / "tell.json").read_text(encoding="utf-8"))
        self.assertEqual((matrix["package"], matrix["backend"], matrix["packages"]),
                         ("mutation/fixture/cmd/tell", "native", [TESTS]))
        self.assertEqual({t["layer"] for t in matrix["tests"]}, {"e2e"})
        self.assertEqual(len(matrix["tests"]), 8)
        self.assertEqual({m["id"]: m["killing_tests"] for m in matrix["mutants"]},
                         {BODIES[4]: [f"{TESTS}/tell_test.mbt:{name}" for name in (NO_HOUR, TURNS, WRONG_CALL)],
                          BODIES[5]: [f"{TESTS}/tell_test.mbt:{WRONG_CALL}"], WRONG_TELL: []})

    def test_the_table_of_the_outcomes_has_a_cell_under_each_heading(self):
        # The run is a listed set, which has no pinned and other alternatives
        # to tell apart, so its table has no column for them.
        lines = self.report.splitlines()
        heads = [i for i, line in enumerate(lines) if line.startswith("|") and "| unconfirmed | score |" in line]
        self.assertEqual(len(heads), 2)
        for i in heads:
            self.assertEqual(lines[i], "| mutants | killed | timed out | survived | unviable | unconfirmed | score |")
            self.assertEqual([line.count("|") for line in lines[i:i + 3]], [8, 8, 8])

    def test_the_report_gives_each_mutants_number_and_killing_tests(self):
        for line in (f"| 4 | `{BODIES[3]}` | killed | 1: {TURNS} |",
                     f"| 3 | `{BODIES[2]}` | timed out | none named |",
                     f"| 2 | `{BODIES[1]}` | survived |  |",
                     f"| 5 | `{BODIES[4]}` | killed | 3: {NO_HOUR}; {TURNS}; {WRONG_CALL} |"):
            self.assertIn(line + "\n", self.report)
        self.assertRegex(self.report, r"\| timed out \| 1 \| \d+\.\d \| \d+\.\d \|")
        digest = self.summary["packages"][0]["through_e2e"]["schema"]["digest"]
        self.assertIn(f"a schema of 9 mutants, 2 of them unviable ({digest})", self.report)

    def test_a_mutant_runs_again_by_its_number(self):
        # The command of CONTRIBUTING.md, "Mutants through e2e".
        ended = {}
        for value in ("", "4", "2"):
            result = subprocess.run(["moon", "test", "--target", "native", "-p", TESTS], cwd=self.root, text=True,
                                    capture_output=True,
                                    env=dict(os.environ, SMOCK_MUTANT=value, SMOCK_E2E_BINARY=str(self.binary)))
            ended[value] = result.returncode, re.findall(r"^Total tests: .*$", result.stdout, re.MULTILINE)
        self.assertEqual((ended[""][0], ended["4"][0] != 0, ended["2"][0]), (0, True, 0), ended)
        self.assertEqual(ended["4"][1], ["Total tests: 8, passed: 7, failed: 1."])

    def test_the_run_stops_when_the_variable_does_not_reach_the_program(self):
        result, out = self.another("no-variable", TELL_UNDER="env -u SMOCK_MUTANT")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertRegex(result.stderr, "run: the self-test failed: with SMOCK_MUTANT=any, .* ended with exit status 0,"
                                        " and named no failed test that gives kill credit")
        self.assertFalse(out.exists())

    def test_the_run_stops_when_only_a_test_without_kill_credit_sees_the_self_test(self):
        # CONTRIBUTING.md, "Mutants through e2e": "The run stops unless a
        # test that gives kill credit fails." The program never sees the
        # variable, and the one test that does fails in the first run too.
        once = self.tmp / "self-test"
        result, _ = self.another("self-test-out", TELL_UNDER="env -u SMOCK_MUTANT", TELL_ALSO=(
            f'[ -e "{once}" ] || {{ : >"{once}"; exit 1; }}; [ "$SMOCK_MUTANT" != any ]'))
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertRegex(result.stderr, "run: the self-test failed: with SMOCK_MUTANT=any, .* ended with exit status"
                                        " [1-9][0-9]*, and named no failed test that gives kill credit")

    def test_the_run_stops_when_a_test_fails_in_both_runs_without_a_mutant(self):
        result, _ = self.another("both", TELL_ALSO="exit 1")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"run: tests of {TESTS} failed in both runs without a mutant", result.stderr)
        self.assertIn(f"not set up for them: `{ALSO}` (tell_test.mbt)\n", result.stderr)

    def test_a_test_that_fails_in_one_run_without_a_mutant_gives_no_kill_credit(self):
        # It fails in the first run, and whenever is_hour's mutant is on: as
        # in any run, it gives no credit, and the other test kills.
        once = self.tmp / "once"
        result, out = self.another("once-out", TELL_ALSO=f'[ -e "{once}" ] || {{ : >"{once}"; exit 1; }};'
                                                         ' [ "$SMOCK_MUTANT" != 1 ]')
        self.assertEqual(result.returncode, 0, result.stderr)
        summary = json.loads((out / "summary.json").read_text(encoding="utf-8"))
        self.assertEqual([(t["name"], t["runs"]) for t in summary["packages"][0]["baseline"]["failed"]], [(ALSO, [1])])
        record, = read_lines(out / "mutants.jsonl")
        self.assertEqual((record["outcome"], [t["name"] for t in record["killing_tests"]],
                          [t["name"] for t in record["no_credit"]]), ("killed", [HOUR], [ALSO]))

    def test_a_survivor_that_only_tests_without_kill_credit_saw_is_told_apart(self):
        # The one test that sees the mutant of words fails in the first run
        # too, so it gives no kill credit, and the mutant counts as a
        # survivor (CONTRIBUTING.md, "Mutants through e2e").
        once = self.tmp / "no-credit"
        result, out = self.another("no-credit-out", mutant=BODIES[1], TELL_ALSO=(
            f'[ -e "{once}" ] || {{ : >"{once}"; exit 1; }}; [ "$SMOCK_MUTANT" != 2 ]'))
        self.assertEqual(result.returncode, 0, result.stderr)
        record, = read_lines(out / "mutants.jsonl")
        self.assertEqual((record["outcome"], record["killing_tests"]), ("survived", []))
        report = (out / "report.md").read_text(encoding="utf-8")
        self.assertIn(f"| 2 | `{BODIES[1]}` | survived | none, but without kill credit: {ALSO} |\n", report)
        self.assertIn("a survivor that made only tests without kill credit fail may be killed in another run: run"
                      " them again, as a list, before the survivors are read.", report)

    def test_a_kill_that_does_not_repeat_is_unconfirmed_and_told_apart(self):
        # A test fails in the first run with the mutant of words on, which no
        # test kills, and in no other run.
        once = self.tmp / "with"
        result, out = self.another("unconfirmed", mutant=BODIES[1], TELL_ALSO=(
            f'[ "$SMOCK_MUTANT" != 2 ] || [ -e "{once}" ] || {{ : >"{once}"; exit 1; }}'))
        self.assertEqual(result.returncode, 0, result.stderr)
        record, = read_lines(out / "mutants.jsonl")
        self.assertEqual((record["outcome"], record["confirmation"]),
                         ("unconfirmed", "the tests that failed passed when run again with the mutant on"))
        summary = json.loads((out / "summary.json").read_text(encoding="utf-8"))["packages"][0]
        self.assertEqual((summary["unconfirmed"], summary["survived"], summary["pseudo_tested"]), (1, 0, []))
        report = (out / "report.md").read_text(encoding="utf-8")
        self.assertIn("run them again, as a list, before the survivors are read.", report)
        self.assertIn(f"### Unconfirmed (1)\n\n#### `{BODIES[1]}`\n", report)

    def test_a_test_that_skips_is_reported_and_stops_a_run_that_takes_none(self):
        result, out = self.another("skips", TELL_ALSO="exit 77")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"- Tests that skipped, which kill nothing: {SKIP}.", (out / "report.md").read_text())
        # In every run, and only in those with is_hour's mutant on, as when
        # what the test needs fails for a moment.
        for name, also in (("no-skips", "exit 77"), ("no-skips-with", '[ "$SMOCK_MUTANT" != 1 ] || exit 77')):
            result, _ = self.another(name, "--no-skips", TELL_ALSO=also)
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertIn(f"run: tests of {TESTS} skipped, so what they alone would kill would pass for survivors:"
                          f"\n{SKIP}", result.stderr)

    def test_a_run_whose_test_program_stops_says_how_it_ended(self):
        # #344: the report lists, for each killed mutant, the e2e tests that
        # killed it. Where the tests' own process ends, moon names none, and
        # says how the process ended, which the record and the report give.
        # The process here ends on SIGABRT, as on an abort in a test.
        result, out = self.another("stopped", TELL_ALSO='[ "$SMOCK_MUTANT" != 1 ] || kill -ABRT $PPID')
        self.assertEqual(result.returncode, 0, result.stderr)
        record, = read_lines(out / "mutants.jsonl")
        self.assertEqual((record["outcome"], record["killing_tests"], record["ended"]["run"]["failed_tests"]),
                         ("killed", [], 0))
        how = "The test executable exited with signal: 6 (SIGABRT)"
        self.assertIn(how, record["message"])
        self.assertIn(f"| 1 | `{BODIES[0]}` | killed | none named: {how}", (out / "report.md").read_text())

    def test_shards_of_one_schema_merge_and_others_do_not(self):
        shards = [self.tmp / f"shard-{n}" for n in (1, 2)]
        for number, shard in enumerate(shards, start=1):
            result = through(self.root, self.tmp, shard, "--operator", "BODY", "--shard", f"{number}/2", *PACKAGES)
            self.assertEqual(result.returncode, 0, result.stderr)
        merged = self.tmp / "merged"
        result = subprocess.run([sys.executable, str(MERGE), "--out", str(merged), *map(str, shards)],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        # The numbers are the whole run's in each shard, and the same as
        # with a list, whose mutants outside v1 come after them.
        self.assertEqual({r["id"]: (r["number"], r["outcome"], [t["name"] for t in r["killing_tests"]])
                          for r in read_lines(merged / "mutants.jsonl")}, {i: OUTCOMES[i] for i in BODIES})
        summary = json.loads((merged / "summary.json").read_text(encoding="utf-8"))
        self.assertEqual([s["shard"] for s in summary["packages"][0]["shards"]], ["1/2", "2/2"])
        self.assertIn("a schema of 6 mutants, 0 of them unviable", (merged / "report.md").read_text(encoding="utf-8"))
        # A shard whose schema was another one.
        path = shards[1] / "summary.json"
        other = json.loads(path.read_text(encoding="utf-8"))
        for package in other["packages"]:
            package["through_e2e"]["schema"]["digest"] = "sha256:0"
        path.write_text(json.dumps(other), encoding="utf-8")
        result = subprocess.run([sys.executable, str(MERGE), "--out", str(merged), *map(str, shards)],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 1)
        self.assertIn("merge: the shards built different schemas", result.stderr)

    def test_the_shards_of_a_list_merge_into_the_whole_run(self):
        # The mutants outside v1, whose numbers come after v1's, are in the
        # second shard, and a test skips there alone.
        shards = [self.tmp / f"list-{n}" for n in (1, 2)]
        for number, shard in enumerate(shards, start=1):
            result = through(self.root, self.tmp, shard, "--list", str(self.list), "--shard", f"{number}/2",
                             TELL_ALSO='[ "$SMOCK_MUTANT" != 7 ] || exit 77')
            self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn(MORNING, [r["id"] for r in read_lines(shards[0] / "mutants.jsonl")])
        merged = self.tmp / "list-merged"
        result = subprocess.run([sys.executable, str(MERGE), "--out", str(merged), *map(str, shards)],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual({r["id"]: (r["number"], r["outcome"], [t["name"] for t in r["killing_tests"]])
                          for r in read_lines(merged / "mutants.jsonl")}, OUTCOMES)
        # What the runs showed is that of both shards, in each package's
        # part of the report.
        report = (merged / "report.md").read_text(encoding="utf-8")
        self.assertEqual(report.count(f"- Tests that skipped, which kill nothing: {SKIP}.\n"), 2)

    def test_the_documents_command_lists_the_mutants_to_run_again(self):
        # CONTRIBUTING.md, "Mutants through e2e": the mutants whose kill was
        # not confirmed, and the survivors that made only tests without kill
        # credit fail; one that a list named goes back as its own entry
        # there, by which this class's run found it.
        section = (REPO / "CONTRIBUTING.md").read_text(encoding="utf-8").split("\n### Mutants through e2e\n")[1]
        command = re.search(r"^jq -c '(.*?)'", section.split("\n### ")[0], re.MULTILINE | re.DOTALL).group(1)
        hour, words, morning = (dict(self.records[i]) for i in (BODIES[0], BODIES[1], MORNING))
        # is_hour's as a run without a list records it.
        del hour["listed"]
        hour.update(outcome="survived", no_credit=hour.pop("killing_tests"))
        morning.update(outcome="unconfirmed")
        killed = dict(self.records[BODIES[3]], no_credit=[{"name": ALSO}])
        records = self.tmp / "again.jsonl"
        records.write_text("".join(json.dumps(r) + "\n" for r in (hour, words, killed, morning)), encoding="utf-8")
        result = subprocess.run(["jq", "-c", command, str(records)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        listed = {line["definition"]: line for line in read_lines(self.list) if "definition" in line}
        self.assertEqual([json.loads(line) for line in result.stdout.splitlines()],
                         [listed["is_hour"], self.records[MORNING]["listed"]])
        self.assertIn(self.records[MORNING]["listed"], read_lines(self.list))


class FixtureTest(unittest.TestCase):
    """The fixture module beside smock's own."""

    def test_the_fixture_imports_the_version_of_async_that_smock_does(self):
        # docs/releasing.md, "What Dependabot does not cover": it "imports
        # `moonbitlang/async` too: move it with smock's".
        smocks, fixtures = (re.findall(r'"(moonbitlang/async@[^"]+)"', path.read_text(encoding="utf-8"))
                            for path in (REPO / "moon.mod", HERE / "fixture" / "moon.mod"))
        self.assertEqual(len(smocks), 1)
        self.assertEqual(fixtures, smocks)


class OptionTest(unittest.TestCase):
    """The options that go with --through-e2e, checked before any run."""

    def refused(self, *args):
        result = subprocess.run([sys.executable, str(RUN), *args], capture_output=True, text=True)
        self.assertEqual(result.returncode, 2, args)
        return result.stderr

    def test_a_run_through_e2e_takes_body_mutants_and_no_other_mode(self):
        body = ("--through-e2e", "cmd/tell", "--operator", "BODY", "clock")
        for option in (("--workers", "2"), ("--matrix",), ("--changed",)):
            self.assertIn("--through-e2e runs one mutant at a time", self.refused(*body, *option), option)
        for args in (("clock",), ("--operator", "ROR", "clock"), ("--operator", "BODY", "--operator", "ROR", "clock")):
            self.assertIn("--through-e2e runs BODY mutants", self.refused("--through-e2e", "cmd/tell", *args), args)
        self.assertIn("--patience-ms must be at least 1", self.refused(*body, "--patience-ms", "0"))


class ProcessTest(unittest.TestCase):
    """What the runner does about a program's processes, without moon."""

    def test_a_binary_that_still_runs_is_stopped_after_a_moment(self):
        with tempfile.TemporaryDirectory(prefix="test-e2e-left-") as tmp:
            binary = Path(tmp).resolve() / "left"
            shutil.copy(shutil.which("sleep"), binary)
            # It ends by itself within the moment that it has to go.
            process = subprocess.Popen([binary, "0.2"])
            self.assertEqual(e2e.stop_left(binary, 10), 0)
            process.wait()
            # A process of the same program under another path is no one's.
            other = subprocess.Popen([shutil.which("sleep"), "30"])
            process = subprocess.Popen([binary, "30"])
            try:
                start = time.monotonic()
                self.assertEqual(e2e.stop_left(binary, 0.1), 1)
                self.assertEqual(process.wait(10), -9)
                self.assertLess(time.monotonic() - start, 10)
                self.assertIsNone(other.poll())
            finally:
                for one in (process, other):
                    one.kill()
                    one.wait()

    def test_how_and_where_the_test_program_ended_is_kept_before_a_long_list_of_tests(self):
        # What moon prints when a test aborts natively: the stack trace, then
        # how the test program ended, then each test that was running, here
        # ten with names as long as those of smock's e2e tests, so that the
        # output's end holds neither.
        how = "The test executable exited with signal: 6 (SIGABRT) (core dumped)"
        trace = ("PanicError\n    at @moonbitlang/core/array.Array::at[Int] (/moon/lib/core/builtin/array.mbt:1059)\n"
                 "    at @smock/smock/log.pick (/work/tree-1/log/log.mbt:3)\n")
        test = ("    at @smock/smock/e2e_blackbox_test.last (/work/tree-1/e2e/harness_test.mbt:22)\n"
                "    at @smock/smock/e2e_blackbox_test.f (/work/tree-1/e2e/a_test.mbt:14)\n")
        driver = "    at main (/work/tree-1/e2e/__generated_driver_for_blackbox_test.mbt:531)\n    at ??? (???:0)\n"
        said = (f"Error: failed to run test for target Native\n\nCaused by:\n    Failed to run the test: e2e.exe\n"
                f"    {how}\n    Active tests at executable exit:\n")
        said += "".join(f'      - /work/tree-1/e2e/a_test.mbt:{n} "{"a name " * 50}"\n' for n in range(10))
        killed = {"outcome": "killed", "killing_tests": []}
        for output, first in ((trace + test + driver + said, f"{how}, at e2e/harness_test.mbt:22"),
                              (trace + driver + said, how), (said, how)):
            kept = confirm.message(output, "/work/tree-1")
            self.assertEqual(kept, f"{first}\n\n{output[-2000:]}")
            self.assertEqual(e2e.killers(dict(killed, message=kept)), f"none named: {first}")
        # moon said nothing of how the program ended.
        self.assertEqual(confirm.message("x" * 3000, "/work/tree-1"), "x" * 2000)
        self.assertEqual(e2e.killers(dict(killed, message="x" * 2000)), "none named")

    def test_the_report_escapes_and_shortens_the_killing_tests(self):
        tests = [{"name": f"a | b {n}", "file": "a.mbt", "index": n} for n in range(4)]
        tests[0]["name"] = ""
        self.assertEqual(e2e.killers({"outcome": "killed", "killing_tests": tests}),
                         "4: a.mbt#0; a \\| b 1; a \\| b 2 and 1 more")


if __name__ == "__main__":
    unittest.main()
