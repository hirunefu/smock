# Contributing to smock

Bug reports and proposals are welcome as
[issues](https://github.com/hirunefu/smock/issues). Before a pull request
that changes code, open an issue and talk the approach over there, so that
the work fits where smock is going. Report a vulnerability privately, as
[SECURITY.md](SECURITY.md) says.

This document is for people who work on smock itself. The
[Contributing to smock](docs/README.md#contributing-to-smock) list in
docs/README.md names the other documents for contributors: the
architecture decisions (ADRs), the glossary and the maintainer's
checklists.

A change to smock:

- uses the words of [GLOSSARY.md](GLOSSARY.md) in code, documents and
  messages, and keeps to the [ADRs](docs/adr/) or proposes a new one;
- comes with its tests ([What makes a good test](#what-makes-a-good-test));
- changes the documents of what it changes, the JSON Schema or the Admin
  API document included, and gets an entry under `## [Unreleased]` in
  [CHANGELOG.md](CHANGELOG.md) when a user of smock can see it;
- is made of small commits. A commit's subject is a short summary in the
  imperative that ends with its issue in parentheses, such as `(#275)`.

## Contents

- [Layout](#layout)
- [Toolchain](#toolchain)
- [Build and test](#build-and-test)
- [What makes a good test](#what-makes-a-good-test)
- [Removing a test](#removing-a-test)
- [Benchmark](#benchmark)
- [Making a release](#making-a-release)

## Layout

[docs/architecture.md](docs/architecture.md) follows a request through the
code, says what each package may import, and lists the files to touch for
each common kind of change. This section says what each directory is.

The repository is a MoonBit workspace (`moon.work`) of seven modules:

| Directory | Module | What it is |
|---|---|---|
| `.` | `smock/smock` | smock itself. Its parts are packages of this module. |
| `grpc/` | `smock/grpc` | gRPC's wire rules: framing, status codes, status messages and metadata ([README](grpc/README.mbt.md)). |
| `http1/` | `smock/http1` | The HTTP/1.1 codec. |
| `protobuf/` | `smock/protobuf` | Descriptor sets, and protobuf messages to and from JSON ([README](protobuf/README.mbt.md)). |
| `re2/` | `smock/re2` | RE2-syntax regular expressions ([README](re2/README.mbt.md)). |
| `xml/` | `smock/xml` | An XML parser that refuses DTDs, and simple paths into a document ([README](xml/README.mbt.md)). |
| `yaml/` | `smock/yaml` | A parser and a writer of safe-subset YAML, with a YAML 1.2 mode for OpenAPI documents (`yaml/yaml.mbt`). |

The six protocol modules do no I/O and do not depend on smock, so they can
be published on mooncakes on their own.

### Packages of smock

These packages of `smock/smock` do no I/O, and build for `wasm-gc` too:

- `definitions`: reads a definition set, given as names and bytes, into an
  immutable snapshot, or into diagnostics (file, JSON Pointer, message).
  Its validation is written by hand and follows the JSON Schema.
- `engine`: decides the response to each request from the snapshot, for
  `smock serve` and for `smock render`. It holds the state of each Mock
  and Session, and the Journal, and applies the Admin API's operations.
- `template`: response templates: the expression grammar, the helpers,
  escaping by media type, and structured templates. It parses a template
  once and renders it for a request, the time and one 64-bit draw.
- `llm`: writes an LLM response in one LLM API's wire form, and holds each
  API's vocabulary and load checks, an API to a file.
- `importopenapi`: converts an OpenAPI document into a Definition file,
  for `smock import-openapi`. `importopenapi/import.mbt` lists its parts.
- `serverparsers`: the parsers and checks of `server` that need no I/O,
  such as the ClientHello's host name and smock's own checks of an HTTP/2
  request, so that in-process tests reach them. It imports no moonhttp
  ([ADR 0007](docs/adr/0007-no-standing-measure-judges-the-tests.md)).
- `settings`: the settings of `smock serve`, each a flag with a matching
  `SMOCK_<NAME>` variable and a row in `settings/serve.mbt` or, for one
  that `smock check` and `smock render` take too, `settings/loading.mbt`,
  and the arguments of the other commands.
- `log`: the JSON logger, in smock's own shape or in the Mockoon CLI's,
  and the RFC 3339 times it writes and reads.
- `metrics`: the metrics registry, rendered in the Prometheus text format.
- `usage`: understands what Linux says of a process and its cgroup, for
  the metrics and the Journal's bound. `server` reads the files for it.
- `prng`: the seeded generator that Faults and template helpers draw from.
  Its sequence for a seed is fixed, the same on every target.
- `cookies`: reads a request's cookies, by one set of rules for
  conditions, the Near miss and templates.
- `unicode`: the case mappings and the White_Space property of one pinned
  Unicode version, which `scripts/gen-unicode-data.py` generates. The data
  changes only with a new format version.
- `buildinfo`: the version, commit and toolchain a binary was built with.
- `testcerts`: a test PKI, used only by tests.
  `scripts/gen-test-certificates.sh` writes it again.

These do I/O or bind C, and are native only:

- `cmd/smock`: the `smock` binary: its commands and their exit statuses.
- `server`: the listeners, the HTTP/1.1 and HTTP/2 connection loops and
  the Admin API. HTTP/2's framing, header compression and connection state
  come from moonbitstack/moonhttp
  ([ADR 0005](docs/adr/0005-http2-comes-from-moonhttp.md)). Its one C
  function, in `server/reset.c`, is for the `reset` Fault.
- `openssl`: the bindings to OpenSSL, the one C library that
  [ADR 0001](docs/adr/0001-moonbit-with-c-only-for-tls.md) allows. A TLS
  connection there does no I/O: `server` carries its bytes.
- `defdir`: reads the definitions directory and loads it.
- `watch`: polls the definitions directory and the certificate files every
  second, and decides when a change has settled
  ([Reloading](docs/definition-files.md#reloading)).
- `e2e`: tests that run the `smock` binary as a black box.
- `schema`: a test over the Definition-file fixtures that needs no binary.
- `protobuf-conformance` and `yaml-test-suite`: the programs that
  protobuf's conformance suite ([README](protobuf-conformance/README.md))
  and the YAML test suite ([README](yaml-test-suite/README.md)) drive.
  smock's image holds neither.

A package that does I/O or uses FFI declares `supported_targets = "native"`,
and `scripts/check-no-io.sh` names it. That script checks that every other
package, a new one included, does no I/O and builds for `wasm-gc`, and CI
tests it there
([What each package may import](docs/architecture.md#what-each-package-may-import)).

### Other directories

- `schema/v1/definitions.json` is the JSON Schema of Definition files, the
  contract for their format. `schema/v1/fixtures/` holds the files that CI
  checks with both the Schema and smock.
- `openapi/admin.json` is the OpenAPI document of the Admin API, the
  contract for it.
- `fixtures/protobuf/` holds the Descriptor sets and messages that tests
  read, beside their `.proto` sources
  ([README](fixtures/protobuf/README.md)).
- `charts/smock/` is the Helm chart, and `Dockerfile` makes the image.
- `bench/` is the [benchmark](#benchmark).
- `llm-sdks/` checks smock's LLM responses with the vendors' official SDKs
  ([README](llm-sdks/README.md)).
- `scripts/` holds the checks below. The comment at the top of each script
  says what it does, what it needs and how to run it.

## Toolchain

The MoonBit toolchain version is pinned in `.moonbit-version`, and CI and
the release workflow install exactly that version.
`scripts/install-moonbit.sh` installs it on Linux, amd64 or arm64, in
place of the toolchain in `~/.moon`, and only when its archives have the
SHA-256 in `.moonbit-version.sha256`
([how the pin is moved](docs/releasing.md#what-dependabot-does-not-cover)).
Put `~/.moon/bin` on your `PATH` yourself: the script does not. A weekly
run also builds and tests with the latest stable MoonBit, and opens an
issue when that fails (`.github/workflows/latest-toolchain.yml`).
moonbitstack/moonhttp is pinned to one exact version too, and raised only
on purpose ([Upgrading moonhttp](docs/releasing.md#upgrading-moonhttp)).

A native build needs a C compiler, `python3` and OpenSSL 3 (on Debian and
Ubuntu, `libssl-dev`). `moon` runs `prebuild.py` before every native build:
it adds the flags that link OpenSSL, and records the commit checked out and
the toolchain in the binary.

## Build and test

To run a commit that no release holds yet, build it from a checkout:

```sh
moon update                      # the registry index, once
moon build --target native
SMOCK_ADMIN_TOKEN=change-me _build/native/debug/build/smock/smock/cmd/smock/smock.exe serve --dir defs
```

For every change:

```sh
moon fmt
moon check --deny-warn --target all
moon test --target wasm-gc                   # every package that does no I/O
moon test --target native                    # every module, the e2e tests included
moon test --target wasm-gc -p smock/smock/engine   # one package
```

`-p` takes a package's whole path: `smock/smock/<directory>`, or
`smock/<name>` for the six protocol modules, such as `smock/grpc`. A wrong
path runs no test and still exits with 0, so read the count of tests that
the run reports.

The native build of all the tests takes much memory. `-j 1` builds with one
job, such as for the e2e tests alone:

```sh
moon test --target native -p smock/smock/e2e --build-only -j 1
```

Checks of the sources:

```sh
scripts/check-no-io.sh           # no I/O in any package that it does not name
scripts/check-no-c.sh            # the C boundary of ADR 0001 (after moon check)
scripts/check-moonhttp-pin.sh    # the build resolves the moonhttp that moon.mod names
scripts/check-notice.sh          # NOTICE names the toolchain and every module the build resolves
scripts/check-openapi.sh         # the Admin API document is valid OpenAPI 3.1 (needs uvx or pipx)
scripts/test-openssl-asan.sh     # the OpenSSL bindings under AddressSanitizer and LeakSanitizer
python3 scripts/check-doc-links.py     # the documents' links into the repository
python3 bench/gen_definitions.py --check       # the benchmark's definitions are what their generator writes
python3 scripts/gen-unicode-data.py --check    # so is unicode/data.mbt (downloads from unicode.org)
PROTOC=~/.local/bin/protoc scripts/gen-protobuf-fixtures.sh --check   # and the protobuf fixtures (scripts/install-protoc.sh)
helm lint --strict charts/smock --set adminAuth.tokenSecret.name=smock-admin-token
scripts/test-helm-chart.sh       # the chart's rendering (needs helm, yq and jq)
```

Checks of the release binary and the image. The `install` scripts put a
pinned tool into `~/.local/bin`, or into the directory given:

```sh
scripts/build-release.sh                             # dist/smock
scripts/check-schema.sh dist/smock                   # the JSON Schema and smock agree on every fixture (needs uvx or pipx)
scripts/install-jsonnet.sh
python3 scripts/check-doc-examples.py dist/smock     # the examples of the user documents work
scripts/install-h2spec.sh
scripts/check-h2spec.sh dist/smock                   # HTTP/2 conformance, on the plain and the TLS port
scripts/install-grpcurl.sh
scripts/check-grpcurl.sh dist/smock                  # a real gRPC client, and the calls the gRPC guide shows
scripts/check-llm-sdks.sh dist/smock                 # the official LLM SDKs read smock's LLM responses
docker build --tag smock:dev .
scripts/smoke-test-image.sh smock:dev 0.0.0-dev "$(git rev-parse --short=12 HEAD)" "moonc $(moonc -v | cut -d' ' -f1)"
scripts/test-helm-chart-on-kind.sh smock:dev         # the chart on a kind cluster (scripts/install-tools.sh ~/.local/bin helm kubectl kind)
```

Outside suites of the protocol modules, and reports:

```sh
scripts/build-conformance-runner.sh   # protobuf's conformance runner (needs CMake and a C++17 compiler)
scripts/check-conformance.sh          # protobuf's conformance suite against smock/protobuf
scripts/check-yaml-test-suite.sh      # the YAML test suite against smock/yaml, in both of its modes
scripts/coverage.sh                   # the coverage of the in-process tests, with each uncovered point
moon bench -p smock/smock/engine --release   # match index lookups: 100 vs 10,000 Stubs
```

Some of the scripts have a test of their own, `scripts/test-<name>.sh`: run
it when you change the script, unless the next paragraph has you delete it.
When you change `release.yml`, run `scripts/check-release-workflow.sh`,
which needs `yq` and `jq`.

A workflow gets no check of its own, and a check of the repository's form
(how its files are written, not what smock does) gets no test. The path of
a release is the exception, since a release cannot be taken back:
`release.yml`, its gates, the SBOM and NOTICE. Outside that path, some
checks of the repository's form still have a test from before this rule:
delete it when you next change the check.

### Lists of known cases

h2spec, the YAML test suite and protobuf's conformance suite each have a
committed list of the cases that do not pass, with the reason of each:
`scripts/h2spec/plain.txt` and `tls.txt`, `yaml-test-suite/safe.txt` and
`openapi.txt`, and `protobuf-conformance/failure_list.txt`. A case that
fails without being listed fails the check. A listed case that passes
comes off its list.

### Fixtures and golden files

- A file added under `schema/v1/fixtures/` joins the cross-check of the
  Schema with smock. The [README](schema/v1/fixtures/README.md) there says
  which directory it belongs in.
- A whole Definition file in a user document is run by
  `scripts/check-doc-examples.py`. What the document leaves out, such as a
  body file, comes from `scripts/doc-examples/context.txt`, which names
  the example by its number in the document. So a change that adds or
  moves such an example may change that file too.
- Each file of `scripts/grpcurl/calls/` is a grpcurl command and what it
  prints, and the gRPC guide shows only those calls.
- `e2e/golden/` holds what `smock import-openapi` writes for two
  documents. A change to the import, to `openapi/admin.json` or to a part
  of the Schema that it refers to may change them. The failing test prints
  the command that writes them again.
- The goldens in `engine/llm_golden_*_test.mbt` and
  `e2e/mockoon_golden_test.mbt` compare smock's output with the vendors'
  examples and with lines that Mockoon wrote. Each names the differences
  that are on purpose, and any other fails. An example copied there gives
  its source, the date and its licence; from a page that grants none, take
  a short excerpt only.

### The e2e tests

The tests in `e2e/` run the binary itself. Each builds `cmd/smock` first,
once for the whole run, then starts smock with a definitions directory of
its own and port 0 for each port (`e2e/harness_test.mbt`). They need
`moon`, `moonc`, `git`, `kill`, `mkfifo` and `openssl` on `PATH`. A few
need more, and pass with a line that says why they skipped where it is
missing:

- a systemd user manager that can limit memory, for the tests of the byte
  bounds ([Run it on your machine](bench/README.md#run-it-on-your-machine));
- unprivileged user namespaces, which Ubuntu 24.04 forbids by default:
  `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0`.

All e2e tests run in one process, on one event loop, ten at a time. So:

- **No aborts on what came from smock.** An index past the end of an array,
  a map's `[key]` or `unwrap()` on `None` ends every test, and `moon`
  names none that failed. Use a pattern, or a `guard` whose `else` calls
  `fail` and says what came.
- **No more than about 20 ms of computing between awaits**, since it holds
  up every other test's timers and reads. Build a large input once, in a
  top-level `let`, with `String::make`, `Bytes::make` or by doubling, not
  with `String::repeat`. A check that must compute for longer, and needs
  no `smock`, goes in a package of its own, as `schema` does.
- **Time from before the request is sent**, not after an await, which can
  come late.
- **A helper that several test files use belongs in a harness file**, whose
  name ends in `harness_test.mbt`. Move it there when the file that holds
  it goes, or when more files come to use it. Nothing checks it: the
  compiler names a helper that is missing.

A timing test that fails once in ten runs passes most single runs of CI.
After a change to one, run the e2e tests many times on CI's runners, with
`arch` `amd64` or `arm64`; the artifact `e2e-repeat-linux-<arch>` names the
tests that failed. `scripts/repeat-e2e.sh` does the same on a machine.

```sh
gh workflow run e2e-repeat.yml -f arch=amd64 -f runs=30
```

### What CI runs

`.github/workflows/ci.yml` runs on each push to a branch and on each pull
request. It does not run on a tag, whose commit a branch's run has tested,
nor on a push to a `dependabot/**` branch, whose pull request runs it. A
newer push to a branch or a pull request cancels the run of the older one,
except on `main`. Its jobs run side by side:

- `scripts`: the checks of the release workflow, scripts, documents,
  generated files and the chart's rendering, which need no build of smock.
  A step that fails does not stop the steps after it.
- `yaml-test-suite`, and `coverage`, which only reports: the run passes
  also when that job fails.
- The jobs of `build-test.yml`: `checks` (the checks of the sources, and
  the tests on wasm-gc); `test` (the native tests, on amd64 and arm64);
  `release-test`, on both (the engine's tests in a release build, where a
  seeded delay must be the one that wasm-gc draws, and the sanitizer run);
  `release`, on both (the release binary, the image and their checks);
  `protobuf-conformance`; and `llm-sdks`. h2spec runs on amd64 alone.
- `keep`, once every job but `coverage` has passed: it keeps the release
  binaries as the artifacts `smock-linux-amd64` and `smock-linux-arm64`
  for 7 days. When a job failed, re-running the failed jobs within 7 days
  keeps them too.

On a push to `main` that merges a branch, the jobs `checks`, `test` and
`release-test` are skipped when the merge's tree is the branch head's and
CI passed on a push of that head in the last 24 hours, since that run
tested the same tree (`scripts/ci-plan.sh`). Every other job runs.

Some workflows run apart: `bench-tests.yml`, when `bench/` or a script it
uses changes; `unicode-data.yml`, when the Unicode data or its generator
changes, and weekly; `schema-pages.yml`, which publishes the JSON Schema
when a push to `main` changes it; and `benchmark.yml` and
`e2e-repeat.yml`, only when started by hand.

## What makes a good test

The tests are held by review, by smock's own suites and by outside suites,
and by no standing measure of the tests
([ADR 0007](docs/adr/0007-no-standing-measure-judges-the-tests.md)). So
the review of a change reads its tests by these rules:

- **Its expected value comes from a named source**, which the test or its
  name cites: a section of a spec, a sentence of smock's documents, an
  issue, the output of a reference tool such as protoc or an official SDK,
  or a decision of the maintainer. It never comes from what the code
  prints today. `moon test -u` is a convenience: check what it fills in
  against the source before you commit it. A test that disagrees with the
  code is a bug to report, never one to turn green with `-u`.
- **It drives a public interface**, and survives a refactor that keeps the
  behaviour. In-process tests use a package's public functions; the
  engine's go through `engine/harness_test.mbt`, with in-memory Definition
  files, a fixed clock and a seeded random source.
- **It is at the lowest level that can show the thing.** What a template,
  a condition or a Scenario does belongs in the tests of `template`,
  `definitions` or `engine`. An e2e test is for what only a socket, a
  process, TLS or a clock can show: the commands and their exit statuses,
  the connection loops, reloads, logs, and the Admin API's routing,
  authentication and contract.
- **It checks one behaviour.** Before you add a test, look for the one
  that checks the same behaviour, and extend it.
- **A limit is tested at the limit and just past it**, with the smallest
  input that crosses it. A limit that no document states gets documented
  first.
- **It has the input that must fail.** A parser or a condition is tested
  with inputs that almost match as well as with matches. When mutants
  first measured smock's tests, a missing boundary or negative input was
  behind about half of the gaps, nearly all of them on covered lines.
- **It checks the exact text** of a message, a header or a log line that a
  user sees, not only that there is one.
- **A time bound is relative** to the competing event or to the configured
  value, such as under three times it, and never to the runner's speed. A
  fixed number stays only where a document states it.
- **A property comes from a spec**, as a round trip or as agreement with a
  reference. It reports its classes of input, shrinks, and runs with a
  fixed seed, a constant beside it, such as `FULL_MATCH_SEED` in
  `re2/full_match_wbtest.mbt`.

Tests to learn from: `http1`'s tests of split input and random garbage,
`re2`'s conformance table, `protobuf`'s tests on protoc's fixtures,
`llm`'s size test (exactly 1 MiB is within the bound, one byte more is
over it), and the boundary pairs of `settings`.

`scripts/coverage.sh` lists the points that no in-process test reaches.
Read it for the code you changed. No count is a target, and a covered line
is not a tested one.

## Removing a test

A test may go when another test, which stays, shows the same thing. The
commit names the test that takes over. An e2e test stays when only a
socket, a process, TLS or a clock can show what it checks.

A test that pins an implementation detail, or a constant that no spec,
document or user fixes, is better rewritten than removed.

Two tests that reach the same code may still show different things. Keep a
test that is:

- the only one of a feature, a documented limit, a rule of an ADR, a
  message a user sees, an Admin API reply's endpoint and status, or a
  closed bug;
- of a documented example that nothing else runs;
- of a constant that a spec or a vendor's published API fixes;
- of behaviour that a dependency provides, such as the HTTP/2 rules and
  limits that moonhttp enforces, so that an upgrade that drops one fails
  ([ADR 0005](docs/adr/0005-http2-comes-from-moonhttp.md));
- of smock's own C, or that native, release and wasm-gc builds agree;
- part of an overlap made on purpose: the goldens, the Admin API contract
  checker's own tests, the codec tests on protoc's fixtures, the boundary
  pairs of `settings`, and the reloads of files behind symlinks.

Coverage alone, a similar text, a target count or CI's speed is no reason
to remove one.

## Benchmark

`bench/` measures smock's real request path at fixed arrival rates, under
the CPU and memory limits of small GKE Autopilot Pods, and checks the
performance targets. It runs before each release
([The benchmark before a release](docs/releasing.md#the-benchmark-before-a-release)),
and on a developer's machine for a change to the request path, before the
merge ([Before merging into main](docs/merging-into-main.md)).
[bench/README.md](bench/README.md) says how to run it, what a run writes
and how to compare runs. The
[chart's sizing table](charts/smock/README.md#sizing) has what it measured.

## Making a release

[docs/releasing.md](docs/releasing.md) describes how the maintainer makes
and publishes a release, and which dependencies Dependabot keeps up to
date.
