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
///
/// RFC 3339's own examples (section 5.8) are read as the instants that
/// section gives: `1985-04-12T23:20:50.52Z`; `1996-12-19T16:39:57-08:00`,
/// which is 1996-12-20T00:39:57Z; the leap second `1990-12-31T23:59:60Z`,
/// and `1990-12-31T15:59:60-08:00`, the same second, both the first second
/// of 1991, since a leap second counts as the first second of the next
/// minute (parse_time's doc comment); and `1937-01-01T12:00:27.87+00:20`,
/// which is 11:40:27.870 in UTC. A fraction is the second's decimal
/// fraction (time-secfrac), so `.52` is 520 milliseconds and `.9` is 900;
/// `9`, the last DIGIT, is read in it as any digit is; and a digit past the
/// milliseconds is dropped (parse_time's doc comment). A letter other than
/// `Z` in place of the offset, or a second offset after the `Z`, leaves a
/// text that does not end with its offset (section 5.6: time-offset = "Z" /
/// time-numoffset). Python's milliseconds, as above.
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
  // RFC 3339's examples; fractions with a 9; texts that do not end with
  // their offset.
  inspect(
    [
      "1985-04-12T23:20:50.52Z", "1996-12-19T16:39:57-08:00", "1990-12-31T23:59:60Z",
      "1990-12-31T15:59:60-08:00", "1937-01-01T12:00:27.87+00:20", "2026-10-12T14:30:05.9Z",
      "2026-10-12T14:30:05.999Z", "2026-10-12T14:30:05.9999Z", "2026-10-12T14:30:05A",
      "2026-10-12T14:30:05Z+02:00",
    ]
    .map(text => "\{text}: \{read(text)}")
    .join("\n"),
    content=(
      #|1985-04-12T23:20:50.52Z: Some(482196050520)
      #|1996-12-19T16:39:57-08:00: Some(851042397000)
      #|1990-12-31T23:59:60Z: Some(662688000000)
      #|1990-12-31T15:59:60-08:00: Some(662688000000)
      #|1937-01-01T12:00:27.87+00:20: Some(-1041337172130)
      #|2026-10-12T14:30:05.9Z: Some(1791815405900)
      #|2026-10-12T14:30:05.999Z: Some(1791815405999)
      #|2026-10-12T14:30:05.9999Z: Some(1791815405999)
      #|2026-10-12T14:30:05A: None
      #|2026-10-12T14:30:05Z+02:00: None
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

///|
/// Each number of an RFC 3339 date-time has its range (section 5.6):
/// date-month 01-12; date-mday from 01 to the month's last day, which
/// section 5.7's table gives (31 in January, March, May, July, August,
/// October and December, 30 in April, June, September and November, and in
/// February 28, or 29 in a leap year: one divisible by 4 and not by 100, or
/// by 400, appendix C); time-hour 00-23; time-minute 00-59; time-second up
/// to 60, a leap second (the test above reads the leap seconds of RFC
/// 3339's examples); and the offset's time-hour and time-minute, 00-23 and
/// 00-59.
/// docs/definition-files/template-helpers.md says the same of the dates it
/// reads: "a date that does not exist, such as `2026-02-30`" is missing, and
/// an offset has "`HH` up to 23 and `MM` up to 59, as RFC 3339 writes one".
/// So each number is read at the first and the last value of its range, and
/// a text with a month or a day of 0, or with a number one past its range,
/// is not read. February has 28 days in 1900 (divisible by 100 and not by
/// 400) and 29 in 2000 and 2024, and March 1 follows its last day. The
/// milliseconds are Python's: the datetime less the epoch.
test "parse_time reads each number of a date-time and of its offset at the ends of its range, and not one past them" {
  let read = (text : String) => {
    match @log.parse_time(text) {
      Some(ms) => "Some(\{ms})"
      None => "None"
    }
  }
  inspect(
    [
      "2026-01-01T00:00:00Z", "2026-12-31T23:59:59Z", "2026-00-01T00:00:00Z", "2026-13-01T00:00:00Z",
      "2026-01-00T00:00:00Z", "2026-12-32T00:00:00Z", "2026-12-31T24:00:00Z", "2026-12-31T23:60:00Z",
      "1990-12-31T23:59:61Z", "2026-10-12T14:30:05+23:59", "2026-10-12T14:30:05-23:59",
      "2026-10-12T14:30:05+24:00", "2026-10-12T14:30:05-24:00", "2026-10-12T14:30:05+00:60",
      "2026-10-12T14:30:05-00:60", "1900-02-28T00:00:00Z", "1900-02-29T00:00:00Z",
      "1900-03-01T00:00:00Z", "2000-02-29T00:00:00Z", "2000-02-30T00:00:00Z", "2000-03-01T00:00:00Z",
      "2024-02-29T00:00:00Z", "2024-02-30T00:00:00Z",
    ]
    .map(text => "\{text}: \{read(text)}")
    .join("\n"),
    content=(
      #|2026-01-01T00:00:00Z: Some(1767225600000)
      #|2026-12-31T23:59:59Z: Some(1798761599000)
      #|2026-00-01T00:00:00Z: None
      #|2026-13-01T00:00:00Z: None
      #|2026-01-00T00:00:00Z: None
      #|2026-12-32T00:00:00Z: None
      #|2026-12-31T24:00:00Z: None
      #|2026-12-31T23:60:00Z: None
      #|1990-12-31T23:59:61Z: None
      #|2026-10-12T14:30:05+23:59: Some(1791729065000)
      #|2026-10-12T14:30:05-23:59: Some(1791901745000)
      #|2026-10-12T14:30:05+24:00: None
      #|2026-10-12T14:30:05-24:00: None
      #|2026-10-12T14:30:05+00:60: None
      #|2026-10-12T14:30:05-00:60: None
      #|1900-02-28T00:00:00Z: Some(-2203977600000)
      #|1900-02-29T00:00:00Z: None
      #|1900-03-01T00:00:00Z: Some(-2203891200000)
      #|2000-02-29T00:00:00Z: Some(951782400000)
      #|2000-02-30T00:00:00Z: None
      #|2000-03-01T00:00:00Z: Some(951868800000)
      #|2024-02-29T00:00:00Z: Some(1709164800000)
      #|2024-02-30T00:00:00Z: None
    ),
  )
  // Section 5.7's table in 2026, a common year: the last day of each month
  // is read, and the day after it is not.
  let last_days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
  let wrong = []
  for i, last in last_days {
    let month = if i + 1 < 10 { "0\{i + 1}" } else { "\{i + 1}" }
    if @log.parse_time("2026-\{month}-\{last}T00:00:00Z") is None {
      wrong.push("2026-\{month}-\{last} is not read")
    }
    if @log.parse_time("2026-\{month}-\{last + 1}T00:00:00Z") is Some(_) {
      wrong.push("2026-\{month}-\{last + 1} is read")
    }
  }
  inspect(wrong.join("\n"), content="")
}
