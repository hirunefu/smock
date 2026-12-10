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
/// The sample line `line`, `name{pairs} value`, with its label pairs in
/// lexical order, since the Prometheus text format gives them no order.
fn sorted_pairs(line : StringView) -> String {
  guard line.find("{") is Some(open) && line.find("} ") is Some(close) else {
    return line.to_owned()
  }
  let pairs = line[open + 1:close]
    .split(",")
    .map(pair => pair.to_owned())
    .collect()
  pairs.sort_by((a, b) => a.lexical_compare(b))
  "\{line[:open]}{\{pairs.join(",")}}\{line[close + 1:]}"
}

///|
test "the build-info metric is a gauge that is always 1 and carries the version, the commit and the toolchain as labels" {
  // register_metric's doc comment: `smock_build_info` is "a gauge that
  // is always 1 and carries the version, the commit and the toolchain as
  // labels"; admin-api.md, Metrics: "`smock_build_info` carries the
  // version, commit and toolchain as labels". The Prometheus text format
  // (version 0.0.4, as metrics.mbt names it) writes the metric's `# TYPE`
  // line before its first sample, and a sample as the metric's name, its
  // label pairs `name="value"` in braces, separated by commas, then its
  // value, "a float represented as required by Go's ParseFloat()": 1 is
  // `1`. The format gives the label pairs no order, so they are sorted
  // here, and the `# HELP` line, whose words no document states, is left
  // out. (#338)
  let registry = @metrics.Registry()
  sample.register_metric(registry)
  let lines = []
  for line in registry.render().split("\n") {
    if line != "" && !line.has_prefix("# HELP ") {
      lines.push(sorted_pairs(line))
    }
  }
  inspect(
    lines.join("\n"),
    content=(
      #|# TYPE smock_build_info gauge
      #|smock_build_info{commit="0123456789ab",toolchain="moonc v0.10.20+65efd5b93",version="1.2.3"} 1
    ),
  )
}
