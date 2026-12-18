///|
let sample : @buildinfo.BuildInfo = {
  version: "1.2.3",
  commit: "0123456789ab",
  toolchain: "moonc v0.10.20+65efd5b93",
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
