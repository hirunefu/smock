# Before merging into main

This page is for the maintainer. Work lands on an integration branch
(`integration/<name>`), and the integration branch is merged into `main`
when it is ready. A contributor's pull request goes through the same
checklist.

Dependabot's pull requests are the exception. They move only the GitHub
Actions and the image's base, and go into `main` on green CI, without
this checklist ([Dependency updates](releasing.md#dependency-updates)).

The benchmark on GKE Autopilot, and the one in the `mockoon` log format,
belong to the release, not to a merge
([The benchmark before a release](releasing.md#the-benchmark-before-a-release)).

## Checklist

- [ ] **CI is green on the branch's head**, in its run on the push of that
  commit, or on the pull request when the branch is a fork's
  ([What CI runs](../CONTRIBUTING.md#what-ci-runs)), and the branch's
  issues are done. The lists of h2spec's cases that do not pass,
  `scripts/h2spec/plain.txt` and `scripts/h2spec/tls.txt`, name no case
  that waits for an issue. The lists of the YAML test suite,
  `yaml-test-suite/safe.txt` and `yaml-test-suite/openapi.txt`, may name a
  bug, with its issue.
- [ ] **The diff is read**, against the merge base with `main`:

  ```sh
  git switch main && git pull --ff-only && git switch -
  git diff main...integration/<name>
  git diff --stat main...integration/<name> -- '*_test.mbt' '*_wbtest.mbt'   # the tests alone
  ```

  No check lists a test that was deleted, skipped or weakened, so look for
  them here: a test that goes names the one that takes over
  ([Removing a test](../CONTRIBUTING.md#removing-a-test)), and an expected
  value that changes has its source
  ([What makes a good test](../CONTRIBUTING.md#what-makes-a-good-test)).
- [ ] **The documents say what the branch changes**, and
  [CHANGELOG.md](../CHANGELOG.md) has an entry under `## [Unreleased]` for
  each change that a user of smock can see.
- [ ] **If the branch raises moonhttp**, it has passed the gate of
  [Upgrading moonhttp](releasing.md#upgrading-moonhttp).
- [ ] **If the branch changes the request path**, the
  [local benchmark](#the-local-benchmark) shows no regression.
- [ ] **Merge** the branch into `main` with a merge commit, through a pull
  request:

  ```sh
  gh pr create --base main --head integration/<name> --title "Merge integration/<name>" --body-file <summary>
  gh pr merge --merge
  ```

  or locally:

  ```sh
  git switch main && git merge --no-ff integration/<name> && git push
  ```

  The pull request or the merge commit's message says what the branch
  brings, and what the benchmark showed when it ran. CI's run on the push
  to `main` skips the tests that the branch's run passed on the same tree,
  and builds and checks `main`'s release binaries.

## The local benchmark

The request path is what a request runs through from its socket to its
answer: the connection loops, TLS, the matching, the templates and the
other kinds of response, the Journal, the metrics and the log. A new
toolchain changes it too. A change to the documents, the tests, the chart,
the workflows, or a command other than `smock serve` does not.

Run the plan of the
[GKE Autopilot profiles](../bench/README.md#gke-autopilot-profiles) on the
usual machine, plugged in, with other programs closed and the CPU
frequency governor at `performance`. It takes about 54 minutes:

```sh
scripts/build-release.sh
python3 bench/bench.py run --plan bench/plan-autopilot.json --out bench/results/local-<date>
python3 bench/compare.py <previous local results> bench/results/local-<date>
```

The previous results are those of the last run of `main` or of a release
on the same machine. Without any, run `main` first.

- `bench/compare.py` exits with 1 when p99 or p99.9 got more than 20% (and
  more than 1 ms) worse at a step that counts, when a target was missed,
  or when the newer run did not measure a step that the older one
  measured. Its first lines say which steps count, and whether anything
  besides smock differed ([Comparing runs](../bench/README.md#comparing-runs)).
- A verdict that says *disturbed* means that other tasks used smock's CPUs
  in that step. Run that profile again, with other programs closed, before
  you look for the cause in smock.
- A regression or a missed target is resolved, or recorded in the merge
  with its reason.

`bench/results/` is ignored by git. Keep the results outside the worktree,
since the next run compares with them.
