///|
async test "stdout lines: while stdout stalls, smock's own lines beyond 1,024 are dropped and counted, memory stays flat, and a request's line still waits for its own write" {
  @async.with_task_group(group => {
    // A stdout whose reader has stopped reading, until `stalled` is unset.
    let stalled = Ref(true)
    let resumed = @cond_var.Cond()
    // Each write, as one line and its newline, or as it came when it is
    // not one.
    let written : Array[String] = []
    let stdout = StdoutLines::writing_to(async fn(bytes) noraise {
      while stalled.val {
        resumed.wait()
      }
      let text = @utf8.decode_lossy(bytes)
      written.push(
        match text.strip_suffix("\n") {
          Some(line) if !line.contains("\n") => line.to_owned()
          _ => "not one line: \{text.escape()}"
        },
      )
    })
    group.spawn_bg(no_wait=true, () => stdout.run())
    // The writer takes the first line, and waits on it.
    stdout.push("first")
    @async.pause()
    let before = resident_kib()
    // Kept, these would take more than 20 MiB.
    for i in 0..<60_000 {
      stdout.push(
        "an entry of smock's own, number \{i}, as long as most are: " +
        "x".repeat(120),
      )
    }
    let grown = resident_kib() - before
    // A request's line is never dropped: its task waits for it.
    let request = group.spawn(() => stdout.write("Transaction recorded"))
    @async.pause()
    stdout.push("after the request")
    let waiting = request.try_wait() is None
    stalled.val = false
    resumed.broadcast()
    request.wait()
    inspect(
      (
        $|grew by less than 4 MiB: \{grown < 4096}
        $|dropped: \{stdout.dropped}
        $|the request waited while stdout stalled: \{waiting}
        $|written: \{written.length()} lines, \{written.iter().filter(line => line.has_prefix("not one line")).count()} not one line each
        $|\{written[0]}
        $|\{written[1].exact_view(end=33)}…
        $|\{written[1024].exact_view(end=36)}…
        $|\{written[written.length() - 1]}
      ),
      content=(
        #|grew by less than 4 MiB: true
        #|dropped: 58977
        #|the request waited while stdout stalled: true
        #|written: 1026 lines, 0 not one line each
        #|first
        #|an entry of smock's own, number 0…
        #|an entry of smock's own, number 1023…
        #|Transaction recorded
      ),
    )
  })
}

///|
test "smock_log_lines_dropped_total: each update adds exactly the lines dropped since the one before, and nothing when there are none; it stays 0 in the json format" {
  // docs/running.md, Logs: "smock's own lines then wait in a queue of up to
  // 1,024 lines: one beyond it is dropped and counted in
  // `smock_log_lines_dropped_total`." docs/admin-api.md, Metrics: it "stays
  // 0 in the `json` format", which writes no line through `StdoutLines`.
  // Nothing writes the lines here, as while the reader of stdout has stopped
  // reading.
  let registry = @metrics.Registry()
  let stdout = StdoutLines::writing_to(_ => ())
  let lines = LogMetrics::register(registry, Some(stdout))
  let out = ["At startup: \{samples(registry)}"]
  let push = count => {
    for _ in 0..<count {
      stdout.push("a line")
    }
  }
  let scrape = (label : String) => {
    lines.update()
    out.push("\{label}: \{samples(registry)}")
  }
  push(1024)
  scrape("1,024 lines wait")
  push(3)
  scrape("3 more")
  scrape("No more")
  push(2)
  scrape("2 more")
  let json_registry = @metrics.Registry()
  LogMetrics::register(json_registry, None).update()
  out.push("In the json format: \{samples(json_registry)}")
  inspect(
    out.join("\n"),
    content=(
      #|At startup: smock_log_lines_dropped_total 0
      #|1,024 lines wait: smock_log_lines_dropped_total 0
      #|3 more: smock_log_lines_dropped_total 3
      #|No more: smock_log_lines_dropped_total 3
      #|2 more: smock_log_lines_dropped_total 5
      #|In the json format: smock_log_lines_dropped_total 0
    ),
  )
}
