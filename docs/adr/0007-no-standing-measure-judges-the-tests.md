---
status: accepted
---

# Review and the suites hold the tests, and no standing measure judges them

Decided by the maintainer on 2026-12-31, for the spec that makes smock cheaper to change ([#564](https://github.com/hirunefu/smock/issues/564)). It supersedes [ADR 0006](0006-tests-are-judged-by-four-ledgers.md). The tests are held by three things: the review of each change, smock's own suites, and suites from outside smock (h2spec, the YAML test suite, protobuf's conformance suite, grpcurl and the vendors' LLM SDKs). No standing measure judges the tests: no mutation run, exclusion list, ledger, coverage floor or report of weakened tests stops a merge or a release, and none is kept up to date. Coverage is still reported, and no count of it gates anything. The rules that a reviewer holds a test to are in [What makes a good test](../../CONTRIBUTING.md#what-makes-a-good-test) and [Removing a test](../../CONTRIBUTING.md#removing-a-test).

The tag `test-review-machinery` names the last commit that has the tools. A one-off audit with mutants can be made from it: take the tools and their data from the tag into a branch that is never merged, run the mutants of the packages in question, and read the survivors. CONTRIBUTING.md at the tag says how the tools run. What an audit finds becomes tests and issues, and nothing else of it is kept.

The benchmark is a measure of smock, not of its tests, and moves too: it runs before a release, on a developer's machine and on GKE Autopilot, and on a developer's machine alone before the merge of a change to the request path. It no longer runs at every merge that changes smock's source ([The benchmark before a release](../releasing.md#the-benchmark-before-a-release)).

## The evidence

**For the measure.** Reading what it showed found real bugs, and the tests written for them stay. More than twenty issues say that they were found while surviving mutants or uncovered code were read. Among them: a `Content-Length` large enough to wrap a position in the HTTP/1.1 parser ([#433](https://github.com/hirunefu/smock/issues/433)), a regular expression that matched more than RE2 does ([#452](https://github.com/hirunefu/smock/issues/452)), a Descriptor set that stopped the encoder on an access out of bounds ([#541](https://github.com/hirunefu/smock/issues/541)), another that hung the load ([#546](https://github.com/hirunefu/smock/issues/546)), and a host name that kept `smock serve` from starting ([#554](https://github.com/hirunefu/smock/issues/554)). It also showed what coverage cannot: at d953f320, the in-process tests covered 96.0% of the points outside `server` and `cmd/smock`, and killed only 77.4% of the mutants sampled from the packages without I/O.

**Against it as a gate.** Those bugs were found by reading a report once, not by a check that turned red on a later change. In the git log and the issues we found no record of a gate that stopped a defect. What the gates asked for was mostly upkeep:

- From d953f320, the last commit before the review, to f6788884, smock's own source changed by 3,631 lines added and 1,972 removed. The scripts, the workflows, CONTRIBUTING.md and the review's data, most of which judge the tests, grew by 62,264 lines, and the tests by 54,619.
- In December, 156 of the 200 commits that touched non-test source also had to touch the exclusion list, the site counts, the floors or the ledgers. Nearly all were the review's own.
- Moving a function to another file, with no change to it, made its exclusions stale, if it had any, and turned the check of the site counts red.
- A weekly run took 32 to 36 hours of runner time over two and a half to three and a half hours, and a release could have to wait for one.

So the value came from the audit, and the cost from keeping it standing. The next work on smock moves many functions between files, which the gates made dearest.

## What is lost

- A new weak test in a package without I/O is no longer shown by a run of mutants.
- A fall in coverage no longer fails CI.
- Nothing reports which code of `server` and `cmd/smock` the e2e tests reach. The coverage report counts the in-process tests alone, so every point of `cmd/smock` shows as uncovered.
- The properties no longer run with a new random seed each week. Each only ever sees the inputs that its committed seed gives.
- A deleted, skipped or weakened test is no longer listed before a merge. Whoever reads the diff looks for it.
- No list says which test checks each documented feature, message and limit.
- A regression of smock's speed that a merge brings, outside a change that its author knows to touch the request path, shows only before the next release.

## What stays of ADR 0006

- **Expected values come from a named source**, never from what the code prints. A limit is tested at the limit and just past it. No percentage is a target.
- **Packages without I/O may hold smock's own HTTP/2 request checks**, which [ADR 0005](0005-http2-comes-from-moonhttp.md) left to a new decision. They live in `serverparsers`, which imports no moonhttp, and `scripts/check-no-io.sh` checks that. Whatever needs a moonhttp type stays in `server`.
- **No C is written to inject failures** of OpenSSL or the file system into a test ([ADR 0001](0001-moonbit-with-c-only-for-tls.md)).
- **ADR 0005's overlaps are kept**: the e2e tests check the HTTP/2 rules and limits that moonhttp enforces as well as smock's own, so that an upgrade that drops one fails them.

## Considered Options

- **Keep all of it.** No package without I/O has a survivor left unexplained, and the gates would keep it so. Rejected: each change to smock would go on paying for the exclusions, the counts and the floors, for gates that, as far as the records show, stopped no defect, and a refactor would pay the most.
- **Keep the runner as a tool, without gates.** The exclusions and the counts would go, and a developer could still run the mutants of a change. Rejected: the runner and its tests are about 16,000 lines of Python that follow the compiler's parse tree, so each new toolchain can break them, and a tool that nothing runs breaks without a sign. The tag keeps it whole, beside the sources and the toolchain it works with, at no cost to a change.

## Consequences

- **A change costs what it changes.** Moving a function touches the function's files alone.
- **Review carries more.** The [checklist before a merge](../merging-into-main.md) asks for the tests' diff to be read, since no check reports a test that went.
- **An audit gets dearer with time.** The further `main` moves from the tag, the more of the tools must follow the source and the toolchain first. That is accepted: an audit is made when there is a reason for one.
- **A release waits for less, and for its benchmark.** It needs CI on its commit, the version in `moon.mod`, and the benchmark, whose results are compared with the previous release's.
- **ADR 0005's gate for a moonhttp upgrade is unchanged**, its benchmark on GKE before the merge included.
