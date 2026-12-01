///|
/// A logger whose lines are collected in memory and whose clock is fixed at
/// 2026-10-12T14:30:05.123Z.
fn capture() -> (@log.Logger, Array[String]) {
  let lines = []
  let logger = @log.Logger(write_line=line => lines.push(line), now=() => {
    1_791_815_405_123L
  })
  (logger, lines)
}

///|
test "an entry is one JSON object with the time, the level and the message" {
  let (logger, lines) = capture()
  logger.info("listening")
  inspect(
    lines.join("\n"),
    content=(
      #|{"time":"2026-10-12T14:30:05.123Z","level":"info","msg":"listening"}
    ),
  )
}

///|
test "structured fields follow the message, in the order given" {
  let (logger, lines) = capture()
  logger.info("listening", fields={
    "port": 8080,
    "tls": false,
    "hosts": ["a.example", "b.example"],
    "limits": { "headers": 100 },
  })
  inspect(
    lines.join("\n"),
    content=(
      #|{"time":"2026-10-12T14:30:05.123Z","level":"info","msg":"listening","port":8080,"tls":false,"hosts":["a.example","b.example"],"limits":{"headers":100}}
    ),
  )
}

///|
test "each entry names its level and takes one line" {
  let (logger, lines) = capture()
  logger.info("reloaded")
  logger.warn("certificate expires soon", fields={ "days": 3 })
  logger.error("reload failed", fields={ "errors": 2 })
  inspect(
    lines.join("\n"),
    content=(
      #|{"time":"2026-10-12T14:30:05.123Z","level":"info","msg":"reloaded"}
      #|{"time":"2026-10-12T14:30:05.123Z","level":"warn","msg":"certificate expires soon","days":3}
      #|{"time":"2026-10-12T14:30:05.123Z","level":"error","msg":"reload failed","errors":2}
    ),
  )
}

///|
test "newlines and quotes in messages and fields stay inside one line" {
  let (logger, lines) = capture()
  logger.error("invalid definitions:\n  \"a.json\"", fields={
    "file": "dir\twith\ttabs/b\"\n.json",
  })
  inspect(lines.length(), content="1")
  inspect(
    lines[0],
    content=(
      #|{"time":"2026-10-12T14:30:05.123Z","level":"error","msg":"invalid definitions:\n  \"a.json\"","file":"dir\twith\ttabs/b\"\n.json"}
    ),
  )
}

///|
test "a field named like time, level or msg does not replace them" {
  let (logger, lines) = capture()
  logger.info("reloaded", fields={
    "msg": "from a field",
    "time": 5,
    "level": "debug",
    "files": 3,
  })
  inspect(
    lines.join("\n"),
    content=(
      #|{"time":"2026-10-12T14:30:05.123Z","level":"info","msg":"reloaded","fields.msg":"from a field","fields.time":5,"fields.level":"debug","files":3}
    ),
  )
}

///|
/// The clock steps through: the Unix epoch; one millisecond before it; the
/// last millisecond of 2024-02-29 and the first of 2024-03-01; 2000-02-29, a
/// leap day in a year divisible by 400; and 2100-03-01, after a February with
/// 28 days.
///
/// Then 2026-03-05T14:07:08.045Z, the instant of the table of date tokens in
/// docs/definition-files/template-helpers.md (`T` writes 1772719628045
/// there), whose 45 milliseconds take three digits, as the milliseconds of
/// an entry's time do (Logger's doc comment: RFC 3339, UTC, milliseconds);
/// and the last millisecond of the year 999 and the first of 1000, since RFC
/// 3339 writes the year in four digits (section 5.6: date-fullyear =
/// 4DIGIT). Their milliseconds are Python's: the datetime less the epoch.
///
/// Then 2000-03-01, the day after the leap day of 2000: RFC 3339's
/// February has 29 days in a year divisible by 400 (section 5.7 and
/// appendix C), and March 1 follows its last day. Python's milliseconds, as
/// above.
test "the time is UTC with milliseconds, across the calendar" {
  let times = [
    0L, -1L, 1_709_251_199_999L, 1_709_251_200_000L, 951_782_400_000L, 4_107_542_400_000L,
    1_772_719_628_045L, -30_610_224_000_001L, -30_610_224_000_000L, 951_868_800_000L,
  ]
  let lines = []
  let mut next = 0
  let logger = @log.Logger(write_line=line => lines.push(line), now=() => {
    next += 1
    times[next - 1]
  })
  for _ in times {
    logger.info("tick")
  }
  inspect(
    lines.join("\n"),
    content=(
      #|{"time":"1970-01-01T00:00:00.000Z","level":"info","msg":"tick"}
      #|{"time":"1969-12-31T23:59:59.999Z","level":"info","msg":"tick"}
      #|{"time":"2024-02-29T23:59:59.999Z","level":"info","msg":"tick"}
      #|{"time":"2024-03-01T00:00:00.000Z","level":"info","msg":"tick"}
      #|{"time":"2000-02-29T00:00:00.000Z","level":"info","msg":"tick"}
      #|{"time":"2100-03-01T00:00:00.000Z","level":"info","msg":"tick"}
      #|{"time":"2026-03-05T14:07:08.045Z","level":"info","msg":"tick"}
      #|{"time":"0999-12-31T23:59:59.999Z","level":"info","msg":"tick"}
      #|{"time":"1000-01-01T00:00:00.000Z","level":"info","msg":"tick"}
      #|{"time":"2000-03-01T00:00:00.000Z","level":"info","msg":"tick"}
    ),
  )
}

///|
/// parse_time's doc comment: it reads an RFC 3339 date-time, such as
/// `2026-10-12T14:30:05Z` or `2026-10-12T16:30:05.123+02:00`, and gives
/// `None` for a text that is not one. In RFC 3339, section 5.6, every number
/// of a date-time is written with DIGIT, %x30-39 (RFC 5234, appendix B.1); a
/// fraction has one DIGIT or more after its point (time-secfrac); and the
/// time ends with its offset (full-time = partial-time time-offset), as
/// docs/definition-files/template-helpers.md says of the dates it reads ("a
/// date-time without an offset" is missing). So a text with `/` (%x2F) or
/// `:` (%x3A), the characters on either side of the digits, in place of one
/// digit is not a date-time, and neither is one that ends after its fraction
/// or after its point. The milliseconds are Python's: the datetime less the
/// epoch.
test "parse_time reads an RFC 3339 date-time, and not a text with a character next to the digits in place of a digit, or one that ends without its offset" {
  let date_time = "2026-10-12T16:30:05.123+02:00"
  let chars : Array[Char] = date_time.iter().collect()
  let read = (text : String) => {
    match @log.parse_time(text) {
      Some(ms) => "Some(\{ms})"
      None => "None"
    }
  }
  let near_misses = []
  for i, c in chars {
    if c >= '0' && c <= '9' {
      for other in ['/', ':'] {
        let changed = chars.copy()
        changed[i] = other
        near_misses.push(String::from_array(changed))
      }
    }
  }
  inspect(
    [
      "2026-10-12T14:30:05Z", date_time, "2026-10-12T14:30:05.123", "2026-10-12T14:30:05.",
    ]
    .map(text => "\{text}: \{read(text)}")
    .join("\n"),
    content=(
      #|2026-10-12T14:30:05Z: Some(1791815405000)
      #|2026-10-12T16:30:05.123+02:00: Some(1791815405123)
      #|2026-10-12T14:30:05.123: None
      #|2026-10-12T14:30:05.: None
    ),
  )
  // 21 digits, each changed to either character, and none of the 42 texts
  // is read.
  inspect(near_misses.length(), content="42")
  inspect(
    near_misses.filter(text => @log.parse_time(text) is Some(_)).join("\n"),
    content="",
  )
}
