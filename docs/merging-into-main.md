# Before merging into main

This page is for the maintainer. Work lands on an integration branch (`integration/<name>`), and the
integration branch is merged into `main` when it is ready. Benchmarks run on
a developer's machine by default. The full benchmark and a run on real GKE
Autopilot happen only here, before that merge (the decision on #4):

- Nothing runs the benchmark on a schedule. `.github/workflows/benchmark.yml`
  runs only when started by hand from the Actions tab, not on pull
  requests or pushes either, and `scripts/check-benchmark-workflow.sh`
  checks in CI that it has no trigger but `workflow_dispatch`.
- No runner or cluster is kept for benchmarks. A GKE run makes its cluster
  and deletes it again.

Dependabot's pull requests are the exception. They move only the GitHub
Actions and the image's base, and go into `main` on green CI, without
this checklist ([Dependency updates](releasing.md#dependency-updates)).

Work through the checklist in order. Each run's results go to
`bench/results/`, which git ignores; keep the directories of each
pre-merge run somewhere that lasts (outside the worktree), since the next
pre-merge run compares with them.

## Checklist

- [ ] **CI is green on the integration branch**, in its run on the push
  of the branch's head, and its issues are done. That run keeps the
  release binaries that the GKE run below takes, and keeps them only when
  every job passed.
  CI also runs h2spec, the HTTP/2 conformance tool, against the plain
  port and the TLS port, on linux/amd64
  ([Build and test](../CONTRIBUTING.md#build-and-test)). Before the merge,
  its lists of the cases that do not pass, `scripts/h2spec/plain.txt` and
  `scripts/h2spec/tls.txt`, name no case that waits for an issue, and each
  listed case that the run reports as passing has come off them. On a branch that raises moonhttp, this run is
  part of the checks the upgrade needs.
  CI also runs the YAML test suite against smock's YAML parser, in both of
  its modes ([yaml-test-suite/README.md](../yaml-test-suite/README.md)).
  Unlike h2spec's lists, its lists of the cases that do not pass,
  `yaml-test-suite/safe.txt` and `yaml-test-suite/openapi.txt`, may keep
  entries marked as bugs, each with its issue, until yaml's L4 ticket
  (#323) fixes them. A listed case that passes already fails the run.
- [ ] **The merge check passes**, and you have read the weakening report
  that it prints, and acknowledged it in the merge record. Bring `main`
  up to date first, since the check compares the branch with it:

  ```sh
  git switch main && git pull --ff-only && git switch -
  python3 scripts/check-merge.py integration/<name>
  ```

  It reads the reports that the branch checks kept on the push of the
  branch's head ([The changed-lines job](../CONTRIBUTING.md#the-changed-lines-job)).
  It refuses the merge, and says why with the run's link, when that run
  is missing, still running or failed, compared the branch with another
  base than `main`, or did not cover the whole diff, and when its report
  shows an unexplained survivor on the changed lines of a package at L4,
  which `mutation/l4-packages.txt` names (none at first). A diff too large
  for a push's shards is covered by a run started by hand:
  `gh workflow run branch-checks.yml --ref integration/<name>`, then the
  check again once that run has passed. The check prints the unexplained
  survivors in the other packages, which only report, and each
  stale-covered survivor with its stale entry's id, which does not block:
  the stale entries are re-triaged in a batch. An outside contributor's
  pull request is first pushed to a branch here, so that the branch checks
  run on it; Dependabot's pull requests keep their own path.
- [ ] **If the branch raises moonhttp**, it has passed the gate of
  [Upgrading moonhttp](releasing.md#upgrading-moonhttp): h2spec against
  both traffic ports, the e2e tests, and the interop check by hand with
  curl, Go, the JVM and a browser, and with gRPC calls from grpc-java and
  grpc-python, with the results in the merge record.
  The runs below follow, as for any branch. Any change that raises the
  moonhttp version the build resolves is such an upgrade, and CI fails on
  it until `moon.mod` names the new version.
- [ ] **See whether any non-test source differs from `main`.** A merge in
  which none differs needs no benchmark, and its merge record says that
  none differs (decided by the maintainer on 2026-12-01, in the
  forty-second round of #275's answers). The steps from **Run the local
  Autopilot plan** to **Post the summary**, and **Keep the results**, are
  then left out. Every other step of this checklist applies to every
  merge.

  Non-test source is what the release binary and the image are built
  from, apart from documents. It lies in these files, which the diff
  below lists when they differ:

  - each `.mbt` file of a package of the workspace (`moon.work`) that is
    not a test file (`*_test.mbt`, `*_wbtest.mbt`), generated ones such as
    `unicode/data.mbt` included, in every package: which packages the
    binary links is found by building it, below, not by a list that would
    go stale;
  - the C stubs that a `moon.pkg` names as `native-stub`,
    `openssl/openssl.c` and `server/reset.c`;
  - `moon.work`, and each module's `moon.mod`, the root's and those of
    `grpc`, `http1`, `protobuf`, `re2`, `xml` and `yaml`, whose imports
    set the versions of the modules the build resolves;
  - each `moon.pkg`, but for its imports for tests alone (`for "test"` and
    `for "wbtest"`) and its settings for tests alone, such as
    `max_concurrent_tests`;
  - the toolchain's pin, `.moonbit-version`, and
    `scripts/install-moonbit.sh`, which installs it;
  - what builds the binary: `prebuild.py`, which gives the link flags and
    writes the build information, `buildinfo/gen_build_info.sh`,
    `scripts/build-release.sh`, `.github/actions/native-setup/`, and the
    jobs that build the binaries, `release` in
    `.github/workflows/build-test.yml` (the binaries that the GKE run
    below takes) and `build` in `.github/workflows/release.yml`, with what
    each takes from the rest of its file that the build reads: the file's
    `env`, but for release.yml's three variables named below, its
    `defaults`, and the inputs of its trigger;
  - what makes the image: the `Dockerfile`, with its base.

  The build information names the commit, so it differs at every merge;
  it does not count. Nor do documents and their examples, `LICENSE` and
  `NOTICE` among them, though the image copies these two beside the
  binary. Tests, `bench/`, `mutation/`, `exclusions.toml`, the Helm
  chart, and the other scripts and workflows do not count either, nor
  does anything else that the build does not read. So a merge that
  changes only `bench/` runs no benchmark, and the next pre-merge
  comparisons are then with results of the plan, request mix, definition
  set, targets or harness as they were before it: `bench/compare.py`'s
  first lines name a plan, request mix or definition set that differs,
  but not a change to the targets, whose file it reads as it is now, nor
  one to the harness, `bench/bench.py` and `bench/gke/` with the GKE load
  generator's image, which it does not compare. This is wider
  than what the release's check of the weekly run, `scripts/check-weekly-run.py`,
  counts as non-test source of a package: the package's `.mbt` files but
  its test files and generated ones
  ([The weekly mutation run](releasing.md#the-weekly-mutation-run)).

  With `main` up to date, as for the merge check, list the files above
  that differ. The three dots compare the branch with its
  merge base with `main`, as the merge check does, so that a change only
  `main` has, such as Dependabot's new base, is not listed as one that
  the merge makes:

  ```sh
  git diff --stat main...integration/<name> -- '*.mbt' '*.c' '*moon.pkg' '*moon.mod' moon.work \
    .moonbit-version scripts/install-moonbit.sh prebuild.py buildinfo scripts/build-release.sh \
    .github/actions/native-setup .github/workflows/build-test.yml .github/workflows/release.yml \
    Dockerfile \
    ':!*_test.mbt' ':!*_wbtest.mbt' ':!scripts/mutation/fixture' ':!scripts/coverage-tests'
  ```

  It prints nothing when none differs. Read the diff of each file it lists
  (`git diff main...integration/<name> -- <file>`) first. A `moon.pkg`
  changed in its imports or settings for tests alone does not count. A
  workflow changed outside the two jobs above does not count either, as
  in its other jobs or in the comments at its top, unless the change is
  to what those jobs take from the rest of their file and the build
  reads: that counts as a change to the jobs. Today that is
  build-test.yml's input `toolchain`, which `release` passes to
  native-setup. release.yml's `env` holds three variables today,
  `IMAGE`, `CHARTS` and `COSIGN_RELEASE`, which the build of neither the
  binary nor the image reads: they name where the image and the chart are
  published and the release of cosign that signs both, and they do not
  count because the build reads none of them. A change that makes the
  build read one counts, and from then on that variable counts like any
  other. Any other variable of that `env`, a new one included, counts,
  and so does a `defaults` that either file gains; neither has one today.
  build-test.yml's job `release` holds one setting today that the build of
  neither the binary nor the image reads: `syft-version`, the release of
  syft that the job downloads once it has built both, to make the image's
  SBOM. It does not count because the build does not read it (decided by
  the maintainer on 2026-12-02, in the forty-ninth round of #275's
  answers). A change that makes the build read it counts, and from then on
  it counts like any other change inside the job. Every other change
  inside the two jobs counts. The files' `permissions` do not count
  (decided by the maintainer on 2026-12-01, in the forty-fifth round of
  #275's answers). release.yml's
  `plan` gives `build` only the version and the commit, which are build
  information, and the toolchain's name that its checks expect. Every
  other listed file but a `.mbt` file or a `moon.pkg` counts whenever it
  differs: the C stubs, `moon.work` and the `moon.mod` files, the
  toolchain's pin, what builds the binary and what makes the image.

  A change to a `moon.pkg`'s options for the C compiler and the linker
  counts whenever it differs too, even when the release binary built
  below is still `main`'s, byte for byte, since that comparison is of one
  architecture's binary and such an option can change the other
  architecture's binary alone (decided by the maintainer on 2026-12-01,
  in the forty-fifth round of #275's answers). These options are its
  `link` option for the native backend,
  `options(link: { "native": { ... } })`, with the fields that the pinned
  toolchain's `moon` knows as `cc`, `cc-flags`, `cc-link-flags`,
  `stub-cc`, `stub-cc-flags`, `stub-cc-link-flags`, `stub-lib-deps` and
  `exports`, and its list of C stubs, `options("native-stub": [ ... ])`.
  They count in any `moon.pkg`, also where they reach only test
  executables, as a library's own `cc`, `cc-flags` and `cc-link-flags`
  do: they are not among the settings for tests alone above.

  Any other change to a listed `.mbt` file or `moon.pkg` does not count
  when the release binary, built in one checkout with the same build
  information, is still `main`'s, byte for byte: comments alone, doc
  comments included; the code of a package of the workspace that the
  binary does not link, such as the generated certificates of `testcerts`
  and the testees of `protobuf-conformance` and `yaml-test-suite`; or
  anything else that leaves the binary the same (decided by the
  maintainer on 2026-12-01, in the forty-fourth round of #275's answers).
  Build both in one checkout, since the binary holds the checkout's path,
  with the same build information, and compare them:

  ```sh
  dir=$(mktemp -d)
  git switch --detach main
  SMOCK_COMMIT=000000000000 scripts/build-release.sh && cp dist/smock "$dir/main"
  git switch --detach integration/<name>
  SMOCK_COMMIT=000000000000 scripts/build-release.sh && cmp dist/smock "$dir/main" && echo same
  ```

  When they differ, those files count.

  The merge record says that no non-test source differs from `main`,
  names the two commits compared, and says why each listed file does not
  count. For a `.mbt` file or a `moon.pkg` that does not count by the
  comparison, it says that the two release binaries were built so and
  compared, and that `cmp` found them the same.
- [ ] **Run the local Autopilot plan** on the usual machine, the full plan
  (about 54 minutes), as the benchmark's
  [GKE Autopilot profiles](../bench/README.md#gke-autopilot-profiles) section
  says: plugged in, other programs closed, the CPU frequency governor at
  `performance`.

  ```sh
  scripts/build-release.sh
  python3 bench/bench.py run --plan bench/plan-autopilot.json --out bench/results/premerge-local-<date>
  ```

  Read the *Targets* table of its `summary.md`. Targets are checked per
  CPU architecture: `bench/targets.json` has a set for arm64 and one for
  amd64, a run checks the set of the architecture it ran on (arm64 on the
  M1), and the line above the table says which. A missed target is a
  finding to resolve or to record before the merge. The targets of
  `http-keep-alive` hold for the two HTTP/2 cases too, so a miss on one of
  them is such a finding as well
  ([Targets for several cases](../bench/README.md#targets-for-several-cases)).
- [ ] **Compare it with the previous pre-merge local run**, from the same
  machine:

  ```sh
  python3 bench/compare.py <previous local results> bench/results/premerge-local-<date>
  ```

  It exits with 1 when p99 or p99.9 got more than 20% (and more than 1 ms)
  worse at a profile, case and rate, when a target was missed, or when the
  newer run did not measure a step the older one measured. Only steps at
  or below their profile's target rate in `bench/targets.json`, for the
  newer run's architecture, count, and
  p99.9 only where both runs measured at least 10,000 requests at the
  step: the rest swing from run to run, and the report shows them for
  reference without failing
  ([Comparing runs](../bench/README.md#comparing-runs)). A previous run from
  before the [HTTP/2 cases](../bench/README.md#http2-cases) has no steps
  for them: they are listed as only in the newer run, and the HTTP/1.1
  cases are compared as usual. `h2c-multiplexed`, which runs only here and
  has no target, is likewise listed against a run from before it, and
  compared like any case against a run that has it. Its first lines say
  whether the machine, the plan or anything else besides smock differed,
  and which steps count. A change to the plan's `about` alone is no
  difference, but a run from before runs recorded the plan's hash without
  it, such as the pre-merge run of 0d984c8, has only its file's hash: the
  first comparison with one may show the plan as changed when only its
  description did. A verdict that says *disturbed* means other tasks used
  at least 1% of smock's CPUs in that step, in either run: rerun that
  profile with other programs closed before looking for the cause in
  smock. A run from before runs recorded other tasks, such as the
  pre-merge run of 0.3.0, has no record of them, and the report says so.
- [ ] **Run the local Autopilot plan with the `mockoon` log format**, right
  after, with the same binary, and compare it with the run above
  ([In the merge checklist](../bench/README.md#in-the-merge-checklist)):

  ```sh
  python3 bench/bench.py run --plan bench/plan-autopilot.json --log-format mockoon --out bench/results/premerge-local-<date>-mockoon
  python3 bench/compare.py bench/results/premerge-local-<date> bench/results/premerge-local-<date>-mockoon
  ```

  The mode on stalls when the comparison fails by the rule at a step
  that counts. Then take the numbers to the maintainer before the merge,
  who decides what to do: request lines are written by an async write
  that their own request awaits, so a stall shows there. Its missed
  targets are for reference only. The run itself exits with 1 when a
  step's `Transaction recorded` lines differ from the requests smock
  answered: a bug to fix before the merge.
- [ ] **Run the benchmark on GKE Autopilot** with `scripts/gke-bench.sh`
  ([On GKE Autopilot](../bench/README.md#on-gke-autopilot)). It needs gcloud
  logged in (`gcloud auth login`), docker, kubectl, python3, setsid, curl,
  and the MoonBit toolchain or a release binary, and the project and
  region in the
  environment. The pre-merge run is on x86 (amd64) nodes, in zone
  us-central1-a, whatever machine starts it: Autopilot has x86 Pods in
  every region, and plenty of them, and us-central1 costs less than
  Tokyo. Keep to one architecture and one zone from run to run, so that
  each compares with the previous one; its summary checks the targets of
  that architecture, the amd64 ones on x86 nodes. From an
  arm64 machine, which cannot build smock for amd64, take the release
  binary CI built for linux/amd64 on the push of the commit checked out
  (check that the run's `headSha` is `git rev-parse HEAD`; CI keeps it for
  7 days, from a run whose every job passed; the script refuses a binary
  whose build information names another commit).
  First a dry run, which only reads:

  ```sh
  gh run list -R hirunefu/smock --workflow CI --branch integration/<name> --event push --limit 1 --json databaseId,headSha
  dir=$(mktemp -d)
  gh run download <run-id> -R hirunefu/smock -n smock-linux-amd64 --dir "$dir"
  export GKE_BENCH_PROJECT=<project ID> GKE_BENCH_REGION=us-central1 GKE_BENCH_ZONE=us-central1-a
  scripts/gke-bench.sh --dry-run --arch amd64 --smock "$dir/smock"
  ```

  An Arm (arm64) run needs a region with Arm Pods: us-central1, us-east1,
  us-west1, europe-west1, europe-west2, europe-west4 or asia-southeast1
  (GKE's documentation, 2026-10-14); the script warns of any other. One
  failed when its zone had no Arm nodes left. Unless `GKE_BENCH_ZONE` pins
  one, Autopilot chooses the zone, and the load generator runs in smock's.

  It checks the APIs, the quotas the run's four nodes draw on (on amd64,
  32 vCPUs free in `CPUS_ALL_REGIONS` and in the region's `CPUS`, 400 GB
  of boot disk in `SSD_TOTAL_GB`, and 4 addresses in `IN_USE_ADDRESSES`;
  on arm64, where only Autopilot's two nodes are x86, 16 of the vCPUs in
  `CPUS` and 200 GB in each of `SSD_TOTAL_GB` and `HDB_TOTAL_GB`, and the
  Arm nodes' own CPU quota is not checked; it names the one that is short,
  and more can be asked for on the console's Quotas page), and that nothing is
  left from an earlier run, and prints every
  command it would run and the cost estimate. A full amd64 run is
  expected to cost about $0.40, and at most about $0.78 if it ran until
  its time limit of 100 minutes, before tax (about $0.48 and $0.95 in
  asia-northeast1); the free tier usually covers the cluster's management
  fee. When the checks pass
  and the estimate is acceptable, run it (about 75 minutes), with the
  machine kept awake, on power and online for the whole run, since the
  watchdog that deletes the cluster at the time limit runs on it:

  ```sh
  systemd-inhibit --what=sleep:idle:handle-lid-switch scripts/gke-bench.sh --yes --arch amd64 --smock "$dir/smock"
  ```

  Only the maintainer starts a run with `--yes`, since it costs money. It
  must end with `nothing is left`. A profile whose traffic ports did not
  answer, before its first step or after a step that got no response at
  all, ends early: the run says `profile <name> ended early` and why, goes
  on to the next profile, and exits 1. Look at `raw/<profile>/smock.log`
  and `raw/<profile>/service.json` in the results directory, and at the
  address the load generator checked in `raw/<profile>/generator.log`, to
  find out why, and run again once it is understood. If it says what is left instead, or
  was killed, delete what it names (it prints the commands), and check
  `watchdog.log` in the results directory: the watchdog deletes the
  cluster and the repository at the time limit even when the script was
  killed. If the machine slept, lost its network or shut down during the
  run, the watchdog may not have run: run `scripts/gke-bench.sh --dry-run`,
  which names any cluster or repository left by an earlier run, and delete
  them. The billing report shows the actual cost a day or so later.
- [ ] **Compare the GKE run with the previous pre-merge GKE run**:

  ```sh
  python3 bench/compare.py <previous GKE results> bench/results/gke-<date>-<time>
  ```

  Compare GKE runs with GKE runs and local runs with local runs: the
  numbers of the two kinds differ by design (about half the throughput on
  GKE), and the comparison says so when they are mixed. Runs on different
  architectures are not compared as regressions: the comparison says that
  they differ, compares no step, and still fails on a missed target. When
  the previous pre-merge GKE run was on the other architecture, this run is
  the first of its own and the baseline of the next. When smock's node had
  another CPU under a profile, the comparison names how: a latency that
  changed with it may be the node's rather than smock's. Each step's
  `per_second` and `smock_cpu` in `summary.json` (its first second, how
  long smock waited for a CPU beside how long its CPU limit held it back,
  `throttled_s`, which that wait includes, the node's steal time) help
  tell them apart. When the targets have changed since a run,
  `python3 bench/bench.py check-targets <results>` checks it against them
  as they are now, without running anything or changing its directory.

  Under the small CPU limits (autopilot-burst-min and autopilot-min), a
  regression of smock's CPU a request, or a step that now saturates, may
  be the node's. In the GKE runs that compared the binaries of 0d984c8
  and 52ee405, smock's CPU a request differed by close to 2× between
  ek-standard-8 nodes with the same CPU, far more than between the two
  binaries on one node. Before you treat such a regression as
  smock's, settle it on one node
  ([Comparing smock binaries on one node](../bench/README.md#comparing-smock-binaries-on-one-node)).
  Run `main`'s binary and the integration branch's as variants, the
  latter twice as an A/A pair. It is expected to cost about $0.33 in
  us-central1, and at most $0.77:

  ```sh
  scripts/gke-bench.sh --yes --arch amd64 --plan bench/plan-same-node.json \
    --profiles autopilot-burst-min,autopilot-min --time-limit 100m \
    --variant main="$main/smock" --variant new="$dir/smock" --variant newb="$dir/smock"
  ```

  `$main/smock` is the release binary CI built for linux/amd64 on the
  push of `main`'s commit. Its `summary.md` says, step by step and over
  each profile, whether `new` costs more than `main` on the same node,
  read against how far `new` and `newb` differ. A difference inside that
  spread is not a regression.
- [ ] **Post the summary on the pull request or the merge record**: both
  runs' `summary.md` and both comparisons. They name the machine, the
  architecture, region, zone and node types, never the account or the
  project; check before posting that nothing does:

  ```sh
  grep -rl "$GKE_BENCH_PROJECT" bench/results/premerge-local-<date> bench/results/gke-<date>-<time> || echo clean
  ```

  The raw data (`raw/`, `conditions.json`) stays with the maintainer.
- [ ] **Merge** the integration branch into `main` with a merge commit:
  through a pull request, which holds the summary,

  ```sh
  gh pr create --base main --head integration/<name> --title "Merge integration/<name>" --body-file <summary>
  gh pr merge --merge
  ```

  or locally, with the summary in the merge commit's message:

  ```sh
  git switch main && git merge --no-ff integration/<name> && git push
  ```

  CI's run on the push to `main` skips the jobs `checks`, `test` and
  `release-test`, the checks of the sources and the test suites, when the
  branch held all of `main`, so that the merge's tree is the branch
  head's, and a CI run on a push of that head, to a branch other than
  `main`, passed in the last 24 hours: that run tested the same tree
  ([Build and test](../CONTRIBUTING.md#build-and-test)). The job
  `release`, with its checks of the release binary and the image, h2spec
  among them, the conformance suite, the SDK job and the job `scripts`
  still run. Otherwise it runs every job, which takes longer and changes
  nothing else. Either way, it builds and checks `main`'s release
  binaries, and keeps them once every job has passed; the next comparison
  on one node takes them as `main`'s.

- [ ] **Keep the results** of both runs as the baseline of the next
  pre-merge run.
