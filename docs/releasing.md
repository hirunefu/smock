# Making a release

A release publishes the image `ghcr.io/hirunefu/smock:<version>`, the Helm
chart `oci://ghcr.io/hirunefu/charts/smock` with version `<version>`, and a
GitHub release with the binaries `smock-<version>-linux-amd64` and
`smock-<version>-linux-arm64`, their SBOMs, `LICENSE` and `NOTICE`.
[Installing smock](installing.md) says how people use them. This page is
for the maintainer who makes one.

## What a tag does

Pushing a tag `v<major>.<minor>.<patch>` (or
`v<major>.<minor>.<patch>-<pre-release>`) runs
`.github/workflows/release.yml`. On an amd64 and an arm64 runner, each
building for its own architecture without emulation, it builds smock with
the toolchain in `.moonbit-version`, builds the image and runs
`scripts/smoke-test-image.sh` on it. Only then does it push, combine, sign
and attest the image, verify it with `scripts/verify-image.sh`, push and
sign the Helm chart packaged by `scripts/package-helm-chart.sh`, verify it
with `scripts/verify-chart.sh`, and create the GitHub release with notes
from `scripts/release-notes.sh`. It never runs on pull requests. Started
by hand from the Actions tab, it builds and smoke-tests everything and
keeps the binaries, images, chart and notes as workflow artifacts, but
publishes nothing. `scripts/check-release-workflow.sh`, run in CI, checks
those rules.

The tag names the version. Keep the `version` in `moon.mod` the same. A
pre-release tag adds a suffix to that version: `v0.4.0-rc.1` was tagged
with `version = "0.4.0"`.

Before it builds anything, the workflow's first job, plan, checks that
the tag's version, without a pre-release suffix, is the `version` in
`moon.mod` (`scripts/check-tag-version.sh`), and, for a pushed tag, that
CI passed on the tagged commit (`scripts/check-ci-passed.sh`). CI does not
run on tags, so the run it looks for is CI's run on a push of that commit
to a branch, such as `main`.

When either check fails, the workflow stops there and publishes nothing.
[When plan stops a release](#when-plan-stops-a-release) says what to do
then.

## Smoke-testing the image locally

To smoke-test the image on your machine (needs docker, curl, openssl,
readelf and jq):

```sh
scripts/build-release.sh
docker build --tag smock:dev .
scripts/smoke-test-image.sh smock:dev 0.0.0-dev "$(git rev-parse --short=12 HEAD)" "moonc $(moonc -v | cut -d' ' -f1)"
```

It runs the image as its own UID with a read-only root filesystem, no
capabilities and no privilege escalation, and checks `smock --version`, a
Stub on the plain port, HTTPS with a test certificate, and the Admin API
status operation with a token file, which must name the same build as
`smock --version`. Then, without certificate files, it checks HTTPS with
the self-signed certificate smock generates, on the same read-only root
filesystem. It also checks that the image adds nothing to its base but
the smock binary, `LICENSE` and `NOTICE`, and that the image is for the
machine it runs on.

## The first release

The first release also makes the repository and its packages public.
Work through these steps in order:

1. **Run Release by hand on `main`** from the Actions tab. It publishes
   nothing, and covers the build, the smoke test and the chart on both
   architectures.
2. **Check that no stale package is in the way.** No ghcr package `smock`
   or `charts/smock` may exist yet without a link to this repository. Reading
   packages needs the `read:packages` scope (`gh auth refresh -s read:packages`):

   ```sh
   gh api /users/hirunefu/packages/container/smock
   gh api /users/hirunefu/packages/container/charts%2Fsmock
   ```

   Each should answer 404, or name `hirunefu/smock` as its repository.
3. **Make the repository public, before any tag.** Each keyless
   signature's certificate records whether the repository is private, and
   the public Rekor transparency log keeps it for good, so a tag pushed
   while private would leave "private" there. It would also create the
   packages private, and the links in the release notes would answer 404.
   Then, under Settings → Security, turn on private vulnerability
   reporting, which [SECURITY.md](../SECURITY.md) tells reporters to use.
4. **Publish the JSON Schema.** In the repository settings, under Pages,
   set Source to GitHub Actions, then run `.github/workflows/schema-pages.yml`
   by hand. Going public does not start it, and the Schema's `$id`
   answers 404 until it has run.
5. **Add a tag ruleset for `v*`**, so that the tags that publish a release
   are protected. The ruleset `Release tags` forbids deleting and moving
   such a tag, and no one may bypass it. Rulesets answer 403 while the
   repository is private.
6. **Tag `v0.1.0-rc.1` first.** It is a pre-release, and it runs the
   publishing path of the release workflow for the first time.
7. **Make both packages public**, `ghcr.io/hirunefu/smock` and
   `ghcr.io/hirunefu/charts/smock`, in their package settings. GitHub
   creates them private, and making a package public cannot be undone.
   Then, from a machine that is not logged in to GitHub or ghcr.io, check
   that `docker pull ghcr.io/hirunefu/smock:0.1.0-rc.1`,
   `helm show chart oci://ghcr.io/hirunefu/charts/smock --version 0.1.0-rc.1`
   and [Installing smock](installing.md)'s `cosign verify` work.
8. **Tag `v0.1.0`**, the version `moon.mod` gives.
9. **Run `.github/workflows/latest-toolchain.yml` and
   `.github/workflows/benchmark.yml` by hand once.** Neither had run before
   the first release.

## Every release after

Before the release commit, run the benchmark on `main`
([The benchmark before a release](#the-benchmark-before-a-release)).

The release commit, on `main`, gives the new version in `moon.mod` and
the CHANGELOG section below. The tag names that commit, and the release
workflow stops before it builds anything unless `moon.mod` gives the
tag's version and CI's run on a push of that commit has passed
([What a tag does](#what-a-tag-does)).

In [CHANGELOG.md](../CHANGELOG.md), move the entries under
`## [Unreleased]` to a new section `## [<version>] - <date>` below it,
leave `## [Unreleased]` empty, and update the links at the end. The
release notes include that section under "Changes", with each relative
link to a file of the repository turned into a link to the file at the
release's tag. Keep such links relative in CHANGELOG.md.
`scripts/release-notes.sh` fails the release workflow, before anything is
built, when a tag that is not a pre-release has no section of its own. A
pre-release tag, such as `v<version>-rc.1`, takes its own section if there
is one, else the section of `<version>`, else `Unreleased`.

[NOTICE](../NOTICE) names the toolchain and every MoonBit module the
build resolves, of any owner and transitive ones included. CI and the
release workflow fail when NOTICE leaves out a module the build resolves
or names one it does not, when it gives a module another
version than the build resolves, or another licence or source than the
module's own module file, or when it names another toolchain than
`.moonbit-version` (`scripts/check-notice.sh`). The section of a module
that the build resolves but compiles nothing from, such as moondate,
mooncrypt and moonbase, which moonhttp imports, says "smock compiles
nothing from it", and the check fails when that does not match the
build. When `.moonbit-version` or the modules changed since the last
release, check the rest by hand: the packages that each module's section
names, and the copyright lines and NOTICE files it quotes.

The runtime, mimalloc and simdutf come with the toolchain. The image's
SBOM takes their licences and mimalloc's version from NOTICE, and the
modules from what the build resolves
(`scripts/resolved-modules.sh --json`). CI fails when the SBOM and NOTICE
disagree, on those parts or on a module's version, licence or link, or
when NOTICE names another toolchain than `.moonbit-version`
(`scripts/check-sbom-notice.sh`). Nothing reads mimalloc's version from
the toolchain, so check it by hand after a toolchain update. mimalloc's
`mi_version` returns it as one number, 217 for 2.1.7, which this shows:

```sh
objdump -d --disassemble=mi_version ~/.moon/lib/libmoonbitrun.o
```

Push the release commit to `main`, and wait until CI's run on that push
has passed:

```sh
gh run list -R hirunefu/smock --workflow CI --event push --commit "$(git rev-parse HEAD)"
```

A pushed `v*` tag can be neither deleted nor moved (step 5 of
[The first release](#the-first-release)), so run what the job plan of the
release workflow checks on the release commit before you push one: that
the tag names the version in `moon.mod`, that CI passed on the commit, and
that the release notes can be written. The version of a tag is a SemVer 2.0
version with no build metadata, so a number has no leading zero and a
pre-release has no empty part: `0.5.0-rc.1`, not `0.5.0-rc.01`.
`scripts/check-ci-passed.sh` needs jq, and gh logged in:

```sh
tag=v0.5.0   # or a pre-release, such as v0.5.0-rc.1
scripts/check-tag-version.sh "${tag#v}"
GITHUB_REPOSITORY=hirunefu/smock scripts/check-ci-passed.sh "$(git rev-parse HEAD)"
scripts/release-notes.sh "${tag#v}" "$(git rev-parse --short=12 HEAD)" "moonc v$(cat .moonbit-version)" ghcr.io/hirunefu/smock >/dev/null
```

Then push the tag on that commit. A pre-release tag, such as
`v<version>-rc.1`, tries the publishing path first. The packages stay
public, so nothing else needs doing in their settings.

### The benchmark before a release

Run it on `main` once `main` holds everything that the release will have
but the release commit, which changes only the version and the CHANGELOG.
Each run is compared with the same run of the previous release: the last
one made before that release's tag. The results go to `bench/results/`,
which git ignores: keep them outside the worktree, since the next release
compares with them.

1. **Run the local plan** and compare it, as
   [The local benchmark](merging-into-main.md#the-local-benchmark) says,
   but with the previous release's results, not with those of a later run
   of `main`: several merges, each a little slower, can add up to a
   regression that only this comparison shows. A missed target is a
   finding to resolve or to record before the release. The targets are a
   set for each CPU architecture, and hold for the two HTTP/2 cases too
   ([Targets for several cases](../bench/README.md#targets-for-several-cases)).
2. **Run it in the `mockoon` log format**, right after, with the same
   binary, and compare the two
   ([Before a release](../bench/README.md#before-a-release)):

   ```sh
   python3 bench/bench.py run --plan bench/plan-autopilot.json --log-format mockoon --out bench/results/local-<date>-mockoon
   python3 bench/compare.py bench/results/local-<date> bench/results/local-<date>-mockoon
   ```

   A regression at a step that counts is a stall: decide what to do before
   the release. Its missed targets are for reference only. The run itself
   exits with 1 when a step's `Transaction recorded` lines differ from the
   requests smock answered: a bug to fix before the release.
3. **Run it on GKE Autopilot** with `scripts/gke-bench.sh`
   ([On GKE Autopilot](../bench/README.md#on-gke-autopilot) says what it
   needs and does). It runs on x86 (amd64) nodes in zone us-central1-a
   for every release, so that each run compares with the previous one. Take
   the release binary that CI built for linux/amd64 on the push of the
   commit checked out: the run's `headSha` must be `git rev-parse HEAD`. CI
   keeps it for 7 days, from a run whose every job but `coverage` passed.
   First a dry run, which only reads:

   ```sh
   gh run list -R hirunefu/smock --workflow CI --branch main --event push --limit 1 --json databaseId,headSha
   dir=$(mktemp -d)
   gh run download <run-id> -R hirunefu/smock -n smock-linux-amd64 --dir "$dir" && chmod +x "$dir/smock"
   export GKE_BENCH_PROJECT=<project ID> GKE_BENCH_REGION=us-central1 GKE_BENCH_ZONE=us-central1-a
   scripts/gke-bench.sh --dry-run --arch amd64 --smock "$dir/smock"
   ```

   It checks the APIs, the quotas and that nothing is left from an earlier
   run, and prints every command and the cost estimate: about $0.40, and
   at most about $0.78 if it ran until its time limit of 100 minutes,
   before tax. Only the maintainer starts the run itself, since it costs
   money. It takes about 75 minutes. Keep the machine awake, on power and
   online meanwhile, since the watchdog that deletes the cluster at the
   time limit runs on it:

   ```sh
   systemd-inhibit --what=sleep:idle:handle-lid-switch scripts/gke-bench.sh --yes --arch amd64 --smock "$dir/smock"
   ```

   - It must end with `nothing is left`. If it says what is left instead,
     delete that with the commands it prints. If it was killed, or the
     machine slept or lost its network, run it again with `--dry-run`,
     which names any cluster or repository left, and delete them.
     `watchdog.log` in the results directory says what the watchdog did.
   - When it says `profile <name> ended early`, it says why, such as that
     smock's ports did not answer. `smock.log`, `service.json` and
     `generator.log` under `raw/<profile>/` in the results directory show
     more. Run it again once that is understood.
4. **Compare the GKE run with the previous release's**:

   ```sh
   python3 bench/compare.py <previous GKE results> bench/results/gke-<date>-<time>
   ```

   GKE runs compare with GKE runs only, and on the same architecture. When
   smock's node had another CPU under a profile, the comparison names it:
   a latency that changed with it may be the node's. When the targets have
   changed since a run, `python3 bench/bench.py check-targets <results>`
   checks it against them as they are now.
5. **Settle a regression under the small CPU limits on one node.** Under
   `autopilot-burst-min` and `autopilot-min`, smock's CPU a request has
   differed by close to 2x between two nodes with the same CPU. So a
   regression there, or a step that now saturates, may be the node's. Run
   the previous release's binary and the new one on one node, the new one
   twice, as an A/A pair
   ([Comparing smock binaries on one node](../bench/README.md#comparing-smock-binaries-on-one-node)).
   It costs about $0.33, and at most $0.77:

   ```sh
   old=$(mktemp -d)
   gh release download v<previous version> -R hirunefu/smock -p 'smock-*-linux-amd64' -O "$old/smock"
   scripts/gke-bench.sh --yes --arch amd64 --plan bench/plan-same-node.json \
     --profiles autopilot-burst-min,autopilot-min --time-limit 100m \
     --variant old="$old/smock" --variant new="$dir/smock" --variant newb="$dir/smock"
   ```

   Its `summary.md` says, step by step and over each profile, whether `new`
   costs more than `old`, read against how far `new` and `newb` differ. A
   difference inside that spread is not a regression.

The summaries and comparisons name the machine, the region, the zone and
the node types, never the account or the project. Before you post one,
check it, and never post the raw data (`raw/`, `conditions.json`):

```sh
grep -rl "$GKE_BENCH_PROJECT" bench/results/local-<date> bench/results/gke-<date>-<time> || echo clean
```

### When plan stops a release

When plan fails, nothing has been published for the tag: every other job
of the release workflow needs plan, so none of them runs.

- **The tag came before CI's run on its commit had passed**, as when the
  commit and the tag are pushed together. The job plan fails with
  `check-ci-passed: CI has not passed on <commit>`. Wait until that CI run
  has passed, then re-run the tag's release run, which looks for CI's run
  again. If the CI run fails for a reason that another try can clear,
  re-run it before the release run: its failed jobs within 7 days of the
  run, or the whole run.

  ```sh
  tag=v0.5.0   # the tag that was pushed
  gh run list -R hirunefu/smock --workflow CI --event push --commit "$(git rev-parse "$tag^{commit}")"   # CI's run: wait until it has passed
  gh run rerun <CI run-id> -R hirunefu/smock --failed   # only if it failed; without --failed, the whole run
  gh run list -R hirunefu/smock --workflow release.yml --event push --branch "$tag"   # the tag's release run
  gh run rerun <release run-id> -R hirunefu/smock
  ```

- **The tag names another version than `moon.mod`, CHANGELOG.md has no
  section for a tag that is not a pre-release, or CI fails on the tagged
  commit for real.** A re-run checks the same commit, and fails the same
  way. The tag stays, without a release, since it can be neither deleted
  nor moved. Put the fix in a new commit, and release that under the next
  version: `v<version>-rc.2` after `v<version>-rc.1`, or, after
  `v<version>`, the next patch version. For a patch version, give it in
  `moon.mod` and rename the CHANGELOG section of the version that was not
  released, and its link, to it: no release carries the notes of a version
  that was not released.

## Dependency updates

Dependabot (`.github/dependabot.yml`) looks for updates every Monday and
proposes them as pull requests into `main`, one for each kind: one with
every update of the GitHub Actions that the workflows and the composite
actions under `.github/actions/` use, and one with the update of the
image's distroless base in `Dockerfile`.

- Every action of another repository is pinned by commit SHA, since a tag
  can be moved to another commit, and its version stands in a comment
  after it: `actions/checkout@<commit SHA> # v<version>`. Dependabot moves
  both, so the pull request names the version it moves to. Pin an action
  that you add to a workflow in the same way.
- The base stays pinned by the digest of its multi-architecture index,
  under its tag `nonroot`, and only the digest moves. Dependabot never
  moves to another image, such as the base of the next Debian release:
  make that change by hand.

These pull requests run CI like any other. On both architectures it
builds and tests smock, builds the image, smoke-tests it, makes its SBOM
and installs the Helm chart on kind. Merge them into `main` when CI is
green, without the runs of [Before merging into main](merging-into-main.md).
CI runs for the pull request, not for the push of its `dependabot/**`
branch, so `main`'s run after the merge runs every job: only a branch's
push run lets `main` skip the tests of the same tree
([What CI runs](../CONTRIBUTING.md#what-ci-runs)).
A new base brings a new glibc and OpenSSL, which smock uses for TLS, into
the next release's image. It changes neither the binary nor the local
benchmark, which uses the host's libraries. Such updates are mostly
security fixes, so they do not wait for a benchmark. The run on GKE before
the next release builds smock's image on the new base, and so measures it.

CI does not run every action. `sigstore/cosign-installer` runs only in
the release workflow's publishing jobs, for a pushed tag, and so does
`actions/download-artifact` with the inputs they give it: CI's SDK job
downloads one artifact by name, where they download several by pattern.
After either moved, make the next release a pre-release first.
`actions/upload-pages-artifact` and
`actions/deploy-pages` run when a Schema changes on `main`: after either
moved, run `.github/workflows/schema-pages.yml` by hand, which publishes
the same Schemas again.

### What Dependabot does not cover

- **The MoonBit toolchain** in `.moonbit-version`. The weekly Latest
  MoonBit workflow (`.github/workflows/latest-toolchain.yml`) builds and
  tests with the latest stable toolchain, and opens an issue when that
  fails. It builds the modules smock imports with the rest, moonhttp
  among them, so a toolchain release that breaks moonhttp shows there
  first. The maintainer moves the pin by hand, and with it the toolchain
  that NOTICE names, which `scripts/check-notice.sh` compares with the
  pin. Then run `scripts/install-moonbit.sh record`, which downloads the
  new version's archives and writes their SHA-256 to
  `.moonbit-version.sha256`, and commit that file with the pin: nothing
  installs the new version without it. The command compares the
  toolchain's archives with the hashes that MoonBit publishes for them.
  For the core library's archive MoonBit publishes none, so its hash is
  that of the download. A version that an example or a test fixture names
  stays as it is: nothing compares it.
- **The MoonBit modules** imported in `moon.mod`. The maintainer moves
  them by hand, and checks NOTICE as
  [Every release after](#every-release-after) says. moonhttp moves only
  through its own gate: [Upgrading moonhttp](#upgrading-moonhttp).
- **The cosign version**, which `release.yml` passes to the action that
  installs cosign: once, as `COSIGN_RELEASE` in its `env`, which the
  image's and the chart's jobs both pass as `cosign-release`. Dependabot
  moves the action, not this input. The maintainer moves it by hand: when
  Dependabot moves `sigstore/cosign-installer`, check whether cosign has
  a newer release too.
- **The load generator's image** of the GKE benchmark,
  `bench/gke/generator.Dockerfile` (`python:3.13-slim`), on purpose. It
  is not shipped, and a new base between two runs on GKE would be one more
  difference between runs that should compare. The
  maintainer moves it by hand, knowing that the next comparison then
  differs by it too.
- **The tools that scripts install at pinned versions**: oha
  (`scripts/install-oha.sh`, whose version the benchmark's plans name
  too), helm, kubectl, kind and syft (`scripts/install-tools.sh`),
  kind's node image (`scripts/test-helm-chart-on-kind.sh`) and
  check-jsonschema (`scripts/check-schema.sh`). The maintainer moves them
  by hand. In `scripts/install-tools.sh` a version moves together with
  its two SHA-256 digests, for amd64 and arm64, which each project
  publishes next to the download: syft in the checksums file of its
  GitHub release. A download with another digest is not installed.
- **The SDKs of the SDK job** and its Python: openai-python and
  anthropic-sdk-python in `llm-sdks/requirements.in`, every package they
  need in `llm-sdks/requirements.txt`, by version and hash, and the Python
  in `llm-sdks/.python-version`. The maintainer raises them by hand, each
  raise a change of its own, as
  [llm-sdks/README.md](../llm-sdks/README.md#raising-a-pin) says. A change
  that a raise brings to what an existing `llm` Stub sends ships in a
  minor release with a CHANGELOG line, as does a change made to follow a
  vendor's documented form.

### Upgrading moonhttp

smock's HTTP/2 comes from moonbitstack/moonhttp, which `moon.mod` imports
at one exact version
([ADR 0005](adr/0005-http2-comes-from-moonhttp.md)). moon takes the
version that a module file gives an import as a minimum, and the build
resolves the highest version that any module asks for. So any change that
raises the moonhttp version the build resolves is an upgrade, even with
`moon.mod` unchanged: a new or upgraded module that needs a later moonhttp
raises it too. CI fails whenever the version the build resolves differs
from the one `moon.mod` names, and names both
(`scripts/check-moonhttp-pin.sh`). `moon tree` shows which module asks for
which version.

moonhttp is raised only on purpose, on an integration branch of its own
(`integration/<name>`): change its version in `moon.mod` there, with
whatever the new version needs in smock. Before that branch merges into
`main`, it needs:

- **h2spec** against both traffic ports, with every case passing but
  those its lists give a reason for, and none of them waiting for an
  issue. CI runs it against both
  ([Lists of known cases](../CONTRIBUTING.md#lists-of-known-cases)).
- **The e2e tests**, which CI runs. They check the limits and rules that
  moonhttp enforces as well as smock's own, so an upgrade that drops one
  fails them.
- **The interop check by hand**, against a release build of the branch:
  - curl, with h2c by prior knowledge and over TLS;
  - Go, with h2c by prior knowledge and with its default transport over
    TLS;
  - the JVM, with OkHttp's h2c by prior knowledge, and Java's built-in
    client over TLS and on the plain port, where it gets HTTP/1.1;
  - a browser over TLS, with a certificate it trusts;
  - gRPC unary calls from grpc-java, on Netty, and from grpc-python, on
    gRPC's C core, each over h2c on the plain port and over TLS on the
    TLS port with smock's certificate: a call that gets an OK reply, one
    that gets an error with details and trailing metadata, and one whose
    deadline a Stub's delay outlasts.

  Each HTTP client gets the Stub's response, over the protocol that the
  HTTP/2 guide's [Clients](http2.md#clients) table gives, and each Journal
  entry's `version` says the same. Each gRPC client gets the reply and its
  metadata, the error's status, message, trailer and details, and
  DEADLINE_EXCEEDED at its deadline, before the delay ends
  ([Deadlines](grpc/state-and-faults.md#deadlines)). Each Journal entry's
  `grpcStatus` says the same. These calls check smock's trailers, its
  [Trailers-Only](grpc/metadata-and-status.md#trailers-only) answers and its
  deadlines with two gRPC stacks that share no code with moonhttp or
  grpcurl. The results, with each client's version, go in the merge record.
- **The local and GKE benchmark runs**, compared with the previous runs,
  as [The benchmark before a release](#the-benchmark-before-a-release) says.
  Other changes run the GKE one only before the release; ADR 0005 asks for
  it before this merge.

On that branch, as on every other, CI also checks that moonhttp and the
modules it imports bring no C. `scripts/check-no-c.sh` scans every module
the build resolves outside moonbitlang, at the version the build resolves,
so a module that the upgrade adds is scanned too. It fails on a C source,
an `extern "C"`, a native stub, a C compiler or link flag, or a prebuild
script in any of them. CI also fails until NOTICE names each module the
upgrade adds, and drops each one the build no longer resolves, with the
versions the build resolves, as [Every release after](#every-release-after)
says. The image's SBOM follows on its own.
