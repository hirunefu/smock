///|
let sample : @buildinfo.BuildInfo = {
  version: "1.2.3",
  commit: "0123456789ab",
  toolchain: "moonc v0.10.20+65efd5b93",
}

///|
/// Whether `value` can be one of the values that gen_build_info.sh
/// records. Its last comment: "The values become MoonBit string literals,
/// so only plain characters pass", and its `case` gives the set, letters,
/// digits, `.`, `+`, `_`, a space and `-`, and refuses an empty value.
fn recordable(value : String) -> Bool {
  value != "" &&
  value
  .iter()
  .all(c => {
    c is ('A'..<='Z' | 'a'..<='z' | '0'..<='9' | '.' | '+' | '_' | ' ' | '-')
  })
}

///|
test "the current build carries a version, a commit and the moonc that compiled it" {
  // current's doc comment: "The build information of this binary,
  // recorded when it was built"; BuildInfo's: "its version, its commit
  // and the MoonBit toolchain that compiled it". No value is pinned:
  // gen_build_info.sh says that SMOCK_VERSION overrides the version and
  // SMOCK_COMMIT the commit, and a build_info.mbt that is already there
  // may name an older commit; e2e/serve_test.mbt holds the commit of a
  // native build. The toolchain's form: openapi/admin.json, the schema
  // Status, `toolchain`: "The MoonBit toolchain smock was built with, as
  // `smock --version` prints it, such as `moonc v0.10.20+65efd5b93`".
  // (#338)
  let build = @buildinfo.current()
  assert_true(recordable(build.version))
  assert_true(recordable(build.commit))
  assert_true(recordable(build.toolchain))
  guard build.toolchain is [.. "moonc ", .. version] else {
    fail("the toolchain is \{build.toolchain}")
  }
  assert_true(version.length() > 0)
}

///|
test "the version line names the version, the commit and the toolchain" {
  inspect(
    sample.version_line(),
    content="smock 1.2.3 (commit 0123456789ab, moonc v0.10.20+65efd5b93)",
  )
}

///|
test "the startup entry carries the version, the commit and the toolchain" {
  // log_startup's doc comment gives this line as its example. The
  // maintainer confirmed the level `info` and the keys `version`, `commit`
  // and `toolchain` on 2026-12-24 (the sixty-eighth round of #275's
  // answers, point 19, #338).
  let lines = []
  let logger = @log.Logger(write_line=line => lines.push(line), now=() => {
    1_791_815_405_123L
  })
  sample.log_startup(logger)
  inspect(
    lines.join("\n"),
    content=(
      #|{"time":"2026-10-12T14:30:05.123Z","level":"info","msg":"smock starting","version":"1.2.3","commit":"0123456789ab","toolchain":"moonc v0.10.20+65efd5b93"}
    ),
  )
}

///|
test "the startup entry carries further fields after the build" {
  // log_startup's doc comment: "the version, the commit and the toolchain,
  // then `fields`", after the entry's own keys, as in its example. The
  // maintainer confirmed the level `info` and the keys `version`, `commit`
  // and `toolchain` on 2026-12-24 (the sixty-eighth round of #275's
  // answers, point 19, #338).
  let lines = []
  let logger = @log.Logger(write_line=line => lines.push(line), now=() => {
    1_791_815_405_123L
  })
  sample.log_startup(logger, fields={ "adminAuth": "off" })
  inspect(
    lines.join("\n"),
    content=(
      #|{"time":"2026-10-12T14:30:05.123Z","level":"info","msg":"smock starting","version":"1.2.3","commit":"0123456789ab","toolchain":"moonc v0.10.20+65efd5b93","adminAuth":"off"}
    ),
  )
}

///|
test "the build-info metric is a gauge that is always 1 and carries the version, the commit and the toolchain as labels" {
  // register_metric's doc comment: `smock_build_info` is "a gauge that
  // is always 1 and carries the version, the commit and the toolchain as
  // labels"; admin-api.md, Metrics: "`smock_build_info` carries the
  // version, commit and toolchain as labels". openapi/admin.json, the
  // description of `GET /metrics` (getMetrics): "`smock_build_info` is
  // always 1 and carries the build as labels: `version`, `commit` and
  // `toolchain`, the same as `smock --version` and the status"; the
  // `text/plain` example of its 200 response gives the whole render of
  // the metric: the `# HELP` line with its words, the `# TYPE` line, and
  // the sample with its labels in the order version, commit, toolchain
  // and the value `1`, with no timestamp, each line ending in a line
  // feed. The example is the source of the words and the order, as the
  // maintainer decided on 2026-12-17 (the sixtieth round of #275's
  // answers, point 3, #338). Its version is 0.1.0, where `sample`'s is
  // 1.2.3; its commit and toolchain are `sample`'s. (#338)
  let registry = @metrics.Registry()
  sample.register_metric(registry)
  inspect(
    registry.render(),
    content=(
      #|# HELP smock_build_info The smock build: its version, commit and MoonBit toolchain, as labels. Always 1.
      #|# TYPE smock_build_info gauge
      #|smock_build_info{version="1.2.3",commit="0123456789ab",toolchain="moonc v0.10.20+65efd5b93"} 1
      #|
    ),
  )
}
