"""The mutant schema of the mutation runner (CONTRIBUTING.md, "Mutation
runner"): one build of a program that holds every BODY mutant of the
packages given, each switched on only when SMOCK_MUTANT names its number
as the program starts. So a package that only the program's own tests
reach, as smock's server and cmd/smock are reached through e2e, is built
once for all its mutants (#344).

A schema lives in a mutation copy alone, a tree that run.sync made, where
it changes three things:

  the mutated files  each mutant's original text becomes a switch, which
                     holds the replacement and the original (switch);
  mutant/            a package of its own at the module's root, which
                     reads the variable once, before any function of a
                     mutated package runs, and says which number is on;
  moon.pkg           the mutated packages import mutant.

The numbers run from 1, over all the mutants of the run and never over a
shard's alone (numbered), so that every shard builds the same schema,
which its digest shows, and so that a number names the same mutant in
each. With the variable unset or empty, no mutant is on, and the program
does what the plain one does. ANY makes the first call of a function that
has a mutant abort, for the self-test. With any other text, a number that
the schema does not hold included, the program aborts as it starts, so
that such a run cannot pass for a mutant that survived.

The compiler type-checks all the mutants at once (Schema.check). A mutant
that it refuses is taken out of the schema, never runs, and is unviable
(Schema.records). What a run does with a schema, in order:

  mutants = schema.numbered(directories, found, listed)
  built = schema.Schema(tree, module, mutants)
  built.check(moon, target)
  binary = built.build(moon, target, program)
  records = built.records(package, mutants_of_the_package, run)
"""

import hashlib
import json
import posixpath
import re
import subprocess

import native
import sites as finder

# The variable that switches a mutant on, by its number, and the value that
# makes every function that has a mutant abort.
VARIABLE = "SMOCK_MUTANT"
ANY = "any"
# The package that the schema adds to the mutation copy, and its files.
PACKAGE = "mutant"
PACKAGE_IMPORTS = """import {
  "moonbitlang/core/env",
}
"""
PACKAGE_SOURCE = """\
// Written by scripts/mutation/schema.py into the mutation copy, which alone
// holds this package.

///|
/// The numbers from 1 to %(last)d that name no mutant of this schema.
let missing : Array[Int32] = [%(missing)s]

///|
/// The number of the mutant that is on, read once, as the program starts:
/// 0, no mutant's, when %(variable)s is unset or empty, and -1 when it is
/// `%(any)s`.
let selected : Int32 = match @env.get_env_var("%(variable)s") {
  None | Some("") => 0
  Some("%(any)s") => -1
  Some(text) =>
    for number in 1..<=%(last)d {
      if number.to_string() == text && !missing.contains(number) {
        break number
      }
    } nobreak {
      abort("%(variable)s is \\{text}, which names no mutant of this schema")
    }
}

///|
/// Whether the mutant of a number is on.
pub fn on(number : Int32) -> Bool {
  if selected < 0 {
    abort("%(variable)s is %(any)s, and a function that has a mutant was called")
  }
  number == selected
}
"""
# A moon.pkg's imports for the package's source, not for its tests alone.
IMPORTS = re.compile(r"^import \{\n(?=[^}]*^\}[ \t]*$)", re.MULTILINE)


class SchemaError(Exception):
    """What stops a schema: a mutant it has no switch for, or a tree that
    does not check or build for a reason that is no mutant's."""


def numbered(directories, found, listed=()):
    """The mutants of a schema, each a site with its number, in the
    numbers' order: the BODY sites that found, the finder's (sites,
    skipped) of each package, gives for the packages given; then the
    listed mutants (choice.resolve's, in the run's order) that are none of
    those, such as a BODY mutant that operator set v1 does not make. Give
    it the whole run's, never a shard's. A mutant listed twice has one
    number."""
    mutants = {site["id"]: site for directory in directories for site in found[directory][0]
               if site["operator"] == "BODY"}
    for site in listed:
        mutants.setdefault(site["id"], site)
    return [dict(site, number=number) for number, site in enumerate(mutants.values(), start=1)]


def switch(mutant):
    """The text that takes the place of a mutant's original text: the
    replacement when the mutant's number is on, and else the original,
    which stays as it is, on the lines it had. Its form is the operator's:
    a body stays a block. An operator without a form here has no schema."""
    original, replacement = mutant["original"], mutant["replacement"]
    if mutant["operator"] == "BODY" and all(t.startswith("{") and t.endswith("}") for t in (original, replacement)):
        return f"{{ if @{PACKAGE}.on({mutant['number']}) {replacement} else {original} }}"
    raise SchemaError(f"{mutant['id']}: the schema has no switch for this change of {mutant['operator']}")


def switched(text, mutants):
    """The text of a file with the switch of each of its mutants given, and
    where each switch lies in it: (start, end, number), each end a line
    and a column, as the compiler gives them."""
    source = finder.SourceFile(None, text)
    pieces, spans, at, length = [], [], 0, 0
    for mutant in sorted(mutants, key=lambda m: (m["line"], m["column"])):
        inserted = switch(mutant)
        start = source.offset(mutant["line"], mutant["column"])
        end = start + len(mutant["original"])
        if text[start:end] != mutant["original"]:
            raise SchemaError(f"{mutant['id']}: its original text is not at {mutant['line']}:{mutant['column']}")
        if start < at:
            raise SchemaError(f"{mutant['id']}: another mutant of the schema changes the same text")
        pieces += [text[at:start], inserted]
        length += start - at
        spans.append((length, length + len(inserted), mutant["number"]))
        length += len(inserted)
        at = end
    changed = finder.SourceFile(None, "".join([*pieces, text[at:]]))
    return changed.text, [(changed.position(start), changed.position(end), number) for start, end, number in spans]


def with_import(text, name):
    """The text of a moon.pkg whose package imports one more, by name."""
    line = f'  "{name}",\n'
    block = IMPORTS.search(text)
    if block:
        return text[: block.end()] + line + text[block.end() :]
    return f"import {{\n{line}}}\n\n{text}"


def messages(output, kind):
    """moon's JSON messages of a kind in an output, a line each."""
    found = []
    for line in output.split("\n"):
        try:
            item = json.loads(line)
        except ValueError:
            continue
        if isinstance(item, dict) and item.get("$message_type") == kind:
            found.append(item)
    return found


def errors(output, tree):
    """The errors among moon's JSON diagnostics in an output: each one's
    path, relative to the tree, its place and its message."""
    return [(str(item.get("path", "")).removeprefix(f"{tree}/"), item.get("loc", ""), item.get("message", ""))
            for item in messages(output, "diagnostic") if item.get("level") == "error"]


def blamed(found, spans):
    """The mutants to blame for errors: the number of each one whose switch
    holds the start of an error, with the messages of its errors. An error
    outside every switch blames none."""
    lines = {}
    for path, loc, message in found:
        place = finder.LOC.match(loc)
        at = (int(place.group(1)), int(place.group(2))) if place else (0, 0)
        for start, end, number in spans.get(path, []):
            if start <= at < end:
                lines.setdefault(number, []).append(f"{path}:{loc}: {message}")
    return {number: "\n".join(mine) for number, mine in lines.items()}


class Schema:
    """The schema of some mutants in a mutation copy. Its unviable mutants
    are those that check took out: each one's number, with the compiler's
    message."""

    def __init__(self, tree, module, mutants):
        """tree holds the workspace's files as they are (run.sync), module
        is the name of the module at its root, which every package of the
        mutants is of, and mutants are those of numbered."""
        self.tree = tree
        self.module = module
        self.mutants = mutants
        self.numbers = {mutant["id"]: mutant["number"] for mutant in mutants}
        self.unviable = {}
        # The files the schema changes, and the text each has without it.
        sources = {mutant["file"] for mutant in mutants}
        packages = {posixpath.join(posixpath.dirname(file), "moon.pkg") for file in sources}
        self.texts = {file: (tree / file).read_text(encoding="utf-8") for file in sorted(sources | packages)}

    def write(self):
        """Writes the schema into the tree, without the unviable mutants,
        and gives where each switch lies, by file (switched)."""
        held = [mutant for mutant in self.mutants if mutant["number"] not in self.unviable]
        importing = {posixpath.join(posixpath.dirname(mutant["file"]), "moon.pkg") for mutant in held}
        spans = {}
        for file, text in self.texts.items():
            if file in importing:
                text = with_import(text, f"{self.module}/{PACKAGE}")
            elif not file.endswith("moon.pkg"):
                text, spans[file] = switched(text, [mutant for mutant in held if mutant["file"] == file])
            (self.tree / file).write_text(text, encoding="utf-8")
        package = self.tree / PACKAGE
        package.mkdir(exist_ok=True)
        (package / "moon.pkg").write_text(PACKAGE_IMPORTS, encoding="utf-8")
        (package / f"{PACKAGE}.mbt").write_text(PACKAGE_SOURCE % {
            "variable": VARIABLE, "any": ANY, "last": len(self.mutants),
            "missing": ", ".join(map(str, sorted(self.unviable)))}, encoding="utf-8")
        return spans

    def check(self, moon, target):
        """Writes the schema and type-checks it, all its mutants at once,
        with the moon command given and in the target directory given. It
        takes out the mutants that the compiler's errors blame, and checks
        again, until the check passes: moon checks no package that imports
        one that fails, so a round can show errors that the one before did
        not. A check that fails with no mutant to blame stops the run with
        moon's output."""
        directories = sorted({posixpath.dirname(mutant["file"]) for mutant in self.mutants})
        while True:
            spans = self.write()
            status, output = self.run_moon(moon, "check", target, "--no-mbti", *directories)
            if status == 0:
                return
            found = blamed(errors(output, self.tree), spans)
            if not found:
                raise SchemaError(f"the schema does not check, and none of its mutants is to blame:\n{output}")
            self.unviable.update(found)

    def build(self, moon, target, program):
        """Builds the program, a package's directory, from the schema that
        check left in the tree: the path of its binary. It builds natively,
        with moon's own C compiler and flags, as the runner's native runs
        do."""
        native.unset_c_variables()
        status, output = self.run_moon(moon, "build", target, program)
        if status != 0:
            raise SchemaError(f"{program} does not build with the schema:\n{output}")
        for item in messages(output, "artifact"):
            if item.get("package") == f"{self.module}/{program}":
                return item["path"]
        raise SchemaError(f"moon names no binary of {program}:\n{output}")

    def run_moon(self, moon, command, target, *arguments):
        """Runs a moon command natively in the tree: its exit status and its
        output, with diagnostics and binaries as JSON."""
        result = subprocess.run([*moon, command, "--target", native.BACKEND, "--output-json", "--target-dir",
                                 str(target), *arguments], cwd=self.tree, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT)
        return result.returncode, result.stdout.decode("utf-8", errors="replace")

    def number(self, site):
        """The number of a mutant, which a site of the run's gives by its
        id: what VARIABLE is set to, to switch it on."""
        return self.numbers[site["id"]]

    def records(self, package, sites, run):
        """The records of a package's mutants, given as the run's sites, in
        their order, each with its number. run makes those of the mutants
        that the schema holds, whose sites it takes in their order. An
        unviable mutant never runs, since no number switches it on: its
        record, made here as run.run_mutant makes one, gives the compiler's
        message."""
        records = iter(run([site for site in sites if self.number(site) not in self.unviable]))
        out = []
        for site in sites:
            number = self.number(site)
            if number in self.unviable:
                record = dict(site, package=package, backend=native.BACKEND, outcome="unviable", killing_tests=[],
                              timings={"build_s": 0.0, "run_s": 0.0}, message=self.unviable[number])
            else:
                record = next(records)
            out.append(dict(record, number=number))
        return out

    def summary(self):
        """What a run's summary says of its schema: how many mutants have a
        number, how many of them are unviable, and the digest, a SHA-256 of
        the numbers, with each one's id and texts and whether it is
        unviable. Two shards of one run have the same."""
        lines = [[mutant["number"], mutant["id"], mutant["original"], mutant["replacement"],
                  mutant["number"] in self.unviable] for mutant in self.mutants]
        digest = hashlib.sha256(json.dumps(lines, ensure_ascii=False).encode("utf-8")).hexdigest()
        return {"mutants": len(self.mutants), "unviable": len(self.unviable), "digest": f"sha256:{digest}"}
