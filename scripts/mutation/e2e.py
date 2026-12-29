"""Runs the BODY mutants of a program and of the packages it is built from
through the program's e2e tests (CONTRIBUTING.md, "Mutation runner",
"Mutants through e2e"), for packages that no in-process test covers, as
smock's server and cmd/smock (#344). scripts/mutation/run.py
--through-e2e builds one schema of all the mutants (schema.py) and runs
the e2e tests with a Suite, which takes the place of the runner's Worker:

- The e2e tests are built once, in the worker's own tree, whose sources
  no mutant touches, and the schema once, in a tree beside it. To switch a
  mutant on, the runner writes its number where it would write a mutated
  file (Suite.place), and nothing is built.
- Every run of the tests gets the schema's binary in SMOCK_E2E_BINARY,
  one patience in SMOCK_E2E_PATIENCE_MS, the mutant's number, if one is
  on, in SMOCK_MUTANT, and a limit on the memory that a process may map,
  since one process of a mutant that loops while it keeps what it reads
  could otherwise take the machine's.
- After each run, the Suite stops the program's processes that the run
  left behind, and counts them. It notes each test that skipped, whichever
  run it skipped in, and stops there when none may (--no-skips).

The runs without a mutant, the time limit and the confirmation of kills
and time-outs are the runner's (run.run_tests, confirm.py), with one rule
more: a test that fails in both runs without a mutant stops the run, since
it is no flaky test but a program that the schema changed or a machine
that is not set up. Then comes the self-test: with SMOCK_MUTANT=any each
function that has a mutant aborts, and the run stops unless a test sees
it. The tests that pass all the same call no such function, or the
variable does not reach the program they start: the report names them.
"""

import os
import re
import resource
import signal
import threading
import time
from pathlib import Path

import confirm
import matrix
import native
import schema

# The directory, at the module's root, of the package whose tests run the
# program.
TESTS = "e2e"
# The variables by which the tests' harness takes the program's binary and
# how many milliseconds a test waits for the program (CONTRIBUTING.md,
# "Build and test").
BINARY = "SMOCK_E2E_BINARY"
PATIENCE = "SMOCK_E2E_PATIENCE_MS"
# The patience of every run, a quarter of the harness's own. The time limit
# of a run leaves about 16 s beside a run of smock's e2e tests of 46 to 51 s
# (1.25 times the run and 4 s), so a test that waits the harness's 20 s for
# what a mutant took away would mostly be cut off, and the time-out names
# no test. In trial runs of eight mutants, no test failed without a mutant
# at 5,000 ms (run 52451482716). At 3,000 one did in 3 of 11 runs (run
# 52451492017): smock answers it after 2 s, and closes its connection after
# that.
PATIENCE_MS = 5_000
# The most address space that a process of a run may map, in bytes.
MEMORY_LIMIT = 4 * 1024**3
# What a test that skips prints, a line that starts so and names the test.
SKIPPED = re.compile(r'^skipped (".*)$', re.MULTILINE)
# How long, in seconds, a process that a run just stopped may take to go
# before it counts as left behind.
GOING_S = 2.0
# How often, in seconds, the memory that the machine has left is read.
WATCH_S = 0.5
# How many of the tests that kill a mutant the report names.
NAMED = 3


class Switch:
    """What says which mutant is on: the value of SMOCK_MUTANT for the runs
    of the tests, none when it is empty. The runner and confirm.py write it
    as they write a mutated file."""

    def __init__(self):
        self.value = ""

    def write_text(self, content, encoding=None):
        self.value = content


def available():
    """The memory that the machine has available, in bytes, or None where
    /proc does not say."""
    try:
        text = Path("/proc/meminfo").read_text(encoding="utf-8")
    except OSError:
        return None
    found = re.search(r"^MemAvailable:\s*(\d+) kB$", text, re.MULTILINE)
    return int(found.group(1)) * 1024 if found else None


class Watch:
    """Reads the memory that the machine has available again and again while
    the block runs: the least of it, None when /proc does not say."""

    def __enter__(self):
        self.least = available()
        self.ended = threading.Event()
        self.thread = threading.Thread(target=self.read, daemon=True)
        self.thread.start()
        return self

    def read(self):
        while self.least is not None and not self.ended.wait(WATCH_S):
            self.least = min(self.least, available() or self.least)

    def __exit__(self, *_):
        self.ended.set()
        self.thread.join()


def running(binary):
    """The processes that run a binary, by their numbers."""
    found = []
    for entry in Path("/proc").glob("[0-9]*"):
        try:
            if os.readlink(entry / "exe") == str(binary):
                found.append(int(entry.name))
        except OSError:
            # It has ended, or is another user's.
            continue
    return found


def stop_left(binary, going=GOING_S):
    """Stops the processes that still run a binary after a run of the
    tests, and gives how many there were. A process that the run stopped
    has a moment to go."""
    deadline = time.monotonic() + going
    while found := running(binary):
        if time.monotonic() > deadline:
            break
        time.sleep(0.05)
    for process in found:
        try:
            os.kill(process, signal.SIGKILL)
        except ProcessLookupError:
            pass
    return len(found)


def limit_memory(limit=MEMORY_LIMIT):
    """Sets the runner's limit on address space, which every moon it starts
    from then on and every process of a run inherits, as
    native.dump_no_core does with core dumps. The builds come before it: a
    C compiler needs more."""
    _, hard = resource.getrlimit(resource.RLIMIT_AS)
    resource.setrlimit(resource.RLIMIT_AS, (limit if hard == resource.RLIM_INFINITY else min(limit, hard), hard))


class Suite:
    """The worker of a run through e2e: it builds the e2e tests in the tree
    of the runner's worker it is given, once, and runs them natively with
    the schema's binary."""

    def __init__(self, worker, binary, number, patience_ms, no_skips):
        """number gives the number of a site's mutant (Schema.number), and
        no_skips says whether a test that skips stops the run."""
        self.worker = native.twins([worker])[0]
        self.tree, self.target, self.moon = worker.tree, worker.target, worker.moon
        self.backend, self.judge = self.worker.backend, worker.judge
        self.binary = Path(binary).resolve()
        self.number = number
        self.no_skips = no_skips
        self.switch = Switch()
        self.environment = {k: v for k, v in os.environ.items() if k != schema.VARIABLE}
        self.environment.update({BINARY: str(self.binary), PATIENCE: str(patience_ms)})
        self.built = False
        # What the runs so far showed: the program's processes they left
        # behind, the tests that skipped in any of them, and the least
        # memory that the machine had available in the runs without a
        # mutant and in those with one.
        self.left = 0
        self.skipped = set()
        self.least = {"without": None, "with": None}
        # What the tests printed in the last run.
        self.output = ""

    def place(self, site, path, text, mutated):
        """Where the runner puts a mutant, and what it writes there to
        switch it off and on (run.Worker.place): its number, in the
        switch."""
        return self.switch, "", str(self.number(site))

    def build(self, package):
        """Builds the e2e tests the first time, and nothing after: (exit
        status, output, seconds)."""
        if self.built:
            return 0, "", 0.0
        status, output, seconds = self.worker.build(package)
        self.built = status == 0
        limit_memory()
        return status, output, seconds

    def moon_test(self, package, limit, build_only):
        """Runs the e2e tests, with the mutant on that the switch names. A
        test finds out what the machine lacks again in each run, so one can
        skip in any of them: when none may, that stops the run, with the
        runner's error."""
        on = self.switch.value
        self.worker.env = dict(self.environment, **({schema.VARIABLE: on} if on else {}))
        with Watch() as watch:
            ended = self.worker.moon_test(package, limit, build_only)
        which = "with" if on else "without"
        if watch.least is not None:
            self.least[which] = min(watch.least, self.least[which] or watch.least)
        self.left += stop_left(self.binary)
        self.output = ended[1]
        skipped = set(SKIPPED.findall(self.output))
        self.skipped |= skipped
        if skipped and self.no_skips:
            named = package if isinstance(package, str) else ", ".join(package)
            raise self.judge.error(f"tests of {named} skipped, so what they alone would kill would pass for"
                                   " survivors:\n" + "\n".join(sorted(skipped)))
        return ended

    def self_test(self, package, tests, limit, error):
        """Runs the tests, those moon lists (matrix.outline), with every
        mutated function aborting: how many of them failed, and the names
        of those that passed. Only a test that gives kill credit in this
        run sees it, and the run stops, with the runner's error, when none
        does."""
        self.switch.write_text(schema.ANY)
        try:
            status, output, seconds, timed_out = self.moon_test(package, limit, build_only=False)
        finally:
            self.switch.write_text("")
        failed = self.judge.failed_tests(output)
        if timed_out or not self.judge.split(failed)[0]:
            how = (f"ran past {limit:.2f} s" if timed_out else
                   f"ended with exit status {status}, and named no failed test that gives kill credit")
            raise error(f"the self-test failed: with {schema.VARIABLE}={schema.ANY}, by which each function that has a"
                        f" mutant aborts, the tests of {package} {how}, so the run could not see any mutant:\n{output}")
        names = {matrix.key(test) for test in failed}
        return {"failed_tests": len(names), "run_s": round(seconds, 3),
                "passed": [matrix.test_id(test) for test in tests if matrix.key(test) not in names]}

    def check(self, package, baseline, error):
        """Stops the run, with the runner's error, when a test of the
        package failed in both runs without a mutant."""
        both = [test for test in baseline["failed"] if len(test["runs"]) > 1]
        if both:
            named = ", ".join(f"`{test['name']}` ({test['file']})" for test in both)
            raise error(f"tests of {package} failed in both runs without a mutant, so the schema's binary does not do"
                        f" what the plain one does, or this machine is not set up for them: {named}\n{self.output}")

    def summary(self):
        """What the summary says of the runs."""
        return {"patience_ms": int(self.environment[PATIENCE]), "memory_limit": MEMORY_LIMIT,
                "skipped": sorted(self.skipped), "left_processes": self.left, "least_available": dict(self.least),
                "unset": sorted(native.UNSET)}


def other_schemas(summaries):
    """Whether summaries of packages that ran through e2e name more than one
    schema: the shards of one run all build the same."""
    return len({s["through_e2e"]["schema"]["digest"] for s in summaries if "through_e2e" in s}) > 1


def gib(value):
    """A number of bytes in GiB, or words when there is none."""
    return "unknown" if value is None else f"{value / 1024**3:.1f} GiB"


def least(runs, which):
    """The least memory available over the runs of all shards."""
    return min((r["least_available"][which] for r in runs if r["least_available"][which] is not None), default=None)


def seconds(record):
    """How long a mutant's runs took: its run and those that confirm it."""
    return sum(record["timings"].get(field, 0) for field in ("run_s", "again_s", "without_s"))


def uncredited(record):
    """The tests that failed with a survivor's mutant on, all of which give
    no kill credit in its run (confirm.py), so that another run may kill
    it: none for any other mutant."""
    return record.get("no_credit", []) if record["outcome"] == "survived" else []


def names(tests):
    """The names of the first NAMED tests, and how many more there are, for
    a cell of the report."""
    first = [test["name"] or f"{test['file']}#{test['index']}" for test in tests[:NAMED]]
    more = f" and {len(tests) - NAMED} more" if len(tests) > NAMED else ""
    return "; ".join(first).replace("|", "\\|") + more


def killers(record):
    """The report's words on the tests that kill a mutant, or on those that
    would, if they gave kill credit, or on how the test program ended when
    it named none."""
    if record["killing_tests"]:
        return f"{len(record['killing_tests'])}: {names(record['killing_tests'])}"
    if uncredited(record):
        return f"none, but without kill credit: {names(uncredited(record))}"
    if record["outcome"] not in ("killed", "timed out"):
        return ""
    how = confirm.stopped(record)
    return f"none named: {how}" if how else "none named"


def report_lines(summary, records):
    """The lines of a package's report on its mutants through e2e: the
    schema, how the tests ran, over every shard that ran some, the time
    that a mutant of each outcome took, and each mutant, by its number,
    with the tests that kill it."""
    found = summary.get("through_e2e")
    if found is None:
        return []
    runs = [s["through_e2e"] for s in summary.get("shards", []) if "through_e2e" in s] or [found]
    built = found["schema"]
    out = [f"Through e2e, for all packages of the run together: the tests ran one build of {found['program']}, a"
           f" schema of {built['mutants']} mutants, {built['unviable']} of them unviable ({built['digest']}). With"
           f" `{schema.VARIABLE}=<number>`, that binary runs one of them.", ""]
    out += [f"- Each test waited at most {found['patience_ms']} ms for the program ({PATIENCE}), and no process could"
            f" map more than {gib(found['memory_limit'])} of memory."]
    tested = min((r["self_test"] for r in runs), key=lambda t: t["failed_tests"])
    passed = sorted({name for r in runs for name in r["self_test"]["passed"]})
    out += [f"- Self-test: with `{schema.VARIABLE}={schema.ANY}`, by which each function that has a mutant aborts,"
            f" {tested['failed_tests']} tests failed. "
            + (f"{len(passed)} passed, so they call no such function, or the variable does not reach the program they"
               " start: " + ", ".join(f"`{name}`" for name in passed) + "." if passed else "None passed.")]
    skipped = sorted({line for r in runs for line in r["skipped"]})
    out += ["- Tests that skipped, which kill nothing: " + ("; ".join(skipped) if skipped else "none") + "."]
    left = sum(r["left_processes"] for r in runs)
    out += [f"- Processes of the program that the runs left behind, now stopped: {left}."]
    out += [f"- The least memory that a machine had available: {gib(least(runs, 'without'))} in the runs without a"
            f" mutant, {gib(least(runs, 'with'))} in those with one."]
    unset = sorted({name for r in runs for name in r["unset"]})
    if unset:
        out += [f"- The runner unset {', '.join(unset)}, so that its builds take no C compiler or flags from the"
                " environment."]
    out += ["", "The package's mutants:", "", "| outcome | mutants | seconds a mutant | the longest |",
            "|---|---:|---:|---:|"]
    for outcome in ("killed", "timed out", "unconfirmed", "survived"):
        took = [seconds(r) for r in records if r["outcome"] == outcome]
        if took:
            out += [f"| {outcome} | {len(took)} | {sum(took) / len(took):.1f} | {max(took):.1f} |"]
    if any(r["outcome"] == "unconfirmed" or uncredited(r) for r in records):
        out += ["", "The unconfirmed mutants count neither as killed nor as survived, and a survivor that made only"
                " tests without kill credit fail may be killed in another run: run them again, as a list, before the"
                " survivors are read."]
    out += ["", "| number | mutant | outcome | tests that kill it |", "|---:|---|---|---|"]
    out += [f"| {r['number']} | `{r['id']}` | {r['outcome']} | {killers(r)} |" for r in records]
    return out + [""]
