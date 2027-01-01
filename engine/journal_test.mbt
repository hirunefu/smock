// Seam 1 tests of the Journal: what an entry records, the bound by entry
// count and by bytes with the eviction counts per Session, Session
// isolation, the query filter, the Journal turned off, reset scopes and
// reloads. Entries come from requests the engine handles, and are committed
// as the server commits them.

///|
/// A Mock `users` for `users.example.com`, the Default Mock, with two Stubs.
let journal_users : String =
  #|{ "mocks": [{ "name": "users", "hosts": ["users.example.com"], "default": true }],
  #|  "stubs": [
  #|    { "id": "get-user", "mock": "users",
  #|      "request": { "method": "GET", "path": "/users/1" },
  #|      "response": { "status": 200, "body": "Alice" } },
  #|    { "id": "create-user", "mock": "users",
  #|      "request": { "method": "POST", "path": "/users",
  #|                   "headers": { "X-Api-Key": "secret" } },
  #|      "response": { "status": 201 } } ] }

///|
/// Sends a request, as `Harness::send` does, and commits its Journal entry,
/// if the engine returned one, then finishes it `duration_ms` later.
/// Returns whether there was an entry.
fn Harness::record(
  self : Harness,
  meth : String,
  target : String,
  headers~ : Array[(String, String)] = [],
  body~ : String = "",
  session? : String,
  duration_ms~ : Int64 = 1,
) -> Bool {
  let outcome = self.send(meth, target, headers~, body~, session?)
  guard outcome.journal is Some(entry) else { return false }
  self.engine.commit(entry)
  entry.finish(at=self.now + duration_ms)
  true
}

///|
/// Queries the Journal for `session` with the query given as JSON text, and
/// returns the page as JSON, or the error.
fn Harness::query(
  self : Harness,
  session : String?,
  query~ : String = "{}",
) -> Json raise {
  let query = @engine.JournalQuery::from_json(@json.parse(query))
  ToJson::to_json(self.engine.query_journal(query, session~))
}

///|
test "a committed entry records the request, its Session, Host and Mock, the Stub that answered, the status, the timing and the definition set digest" {
  let h = harness([("users.json", journal_users)])
  let recorded = h.record(
    "GET",
    "/users/1?x=y",
    headers=[("Host", "Users.Example.com:8080"), ("Accept", "text/plain")],
    session="test-a",
    duration_ms=7,
  )
  inspect(recorded, content="true")
  let digest = h.engine.status().digest
  json_inspect(h.query(Some("test-a")), content={
    "entries": [
      {
        "seq": 1,
        "receivedAt": "2026-10-12T14:30:05.123Z",
        "durationMs": 7,
        "session": "test-a",
        "host": "users.example.com",
        "mock": "users",
        "viaDefault": false,
        "digest": Json::string(digest),
        "request": {
          "method": "GET",
          "target": "/users/1?x=y",
          "version": "HTTP/1.1",
          "headers": [
            { "name": "Host", "value": "Users.Example.com:8080" },
            { "name": "Accept", "value": "text/plain" },
          ],
          "body": {
            "encoding": "utf-8",
            "data": "",
            "size": 0,
            "truncated": false,
          },
        },
        "stub": "get-user",
        "stubSource": "file",
        "scenario": Json::null(),
        "responseIndex": Json::null(),
        "crud": Json::null(),
        "variablesWritten": [],
        "dataWritten": [],
        "dataError": Json::null(),
        "nearMiss": Json::null(),
        "status": 200,
        "fault": Json::null(),
        "templateError": Json::null(),
      },
    ],
    "more": false,
    "evicted": 0,
  })
  // A clock set back between the request and its last byte gives no
  // duration below 0: the Admin API document's JournalEntry schema gives
  // durationMs a minimum of 0 (openapi/admin.json).
  // The entry finished 1 ms before its request was read gets 0: its
  // durationMs is "How long the response took, ..., or 0 when the clock
  // reads an earlier time at the last byte than when the request was
  // read" (openapi/admin.json, JournalEntry), the sentence that the
  // maintainer chose on 2026-12-20 (#333).
  let _ = h.record("GET", "/users/1", session="test-b", duration_ms=-1)
  guard h.query(Some("test-b"))
    is { "entries": [{ "durationMs": Number(duration, ..), .. }], .. } else {
    fail("no duration")
  }
  inspect(duration, content="0")
}

///|
/// The entries a query for `session` returns, one per line, as the method,
/// the target and the Session, oldest first, then `more` and `evicted`.
fn Harness::listed(
  self : Harness,
  session : String?,
  query~ : String = "{}",
) -> String raise {
  let page = self.engine.query_journal(
    @engine.JournalQuery::from_json(@json.parse(query)),
    session~,
  )
  let lines = page.entries.map(entry => {
    let session = entry.session.unwrap_or("no Session")
    "\{entry.request.meth} \{entry.request.target} (\{session})"
  })
  lines.push("more: \{page.more}, evicted: \{page.evicted}")
  lines.join("\n")
}

///|
test "a query returns only the calling Session's entries, oldest first; requests without a Session form their own space" {
  let h = harness([("users.json", journal_users)])
  let _ = h.record("GET", "/a/1", session="test-a")
  let _ = h.record("GET", "/b/1", session="test-b")
  let _ = h.record("GET", "/none/1")
  let _ = h.record("GET", "/a/2", session="test-a")
  let _ = h.record("GET", "/none/2")
  inspect(
    [
      h.listed(Some("test-a")),
      h.listed(Some("test-b")),
      h.listed(None),
      h.listed(Some("test-c")),
    ].join("\n--\n"),
    content=(
      #|GET /a/1 (test-a)
      #|GET /a/2 (test-a)
      #|more: false, evicted: 0
      #|--
      #|GET /b/1 (test-b)
      #|more: false, evicted: 0
      #|--
      #|GET /none/1 (no Session)
      #|GET /none/2 (no Session)
      #|more: false, evicted: 0
      #|--
      #|more: false, evicted: 0
    ),
  )
}

///|
test "an entry the server has not committed is not in the Journal" {
  let h = harness([("users.json", journal_users)])
  let outcome = h.send("GET", "/users/1", session="test-a")
  inspect(outcome.journal is Some(_), content="true")
  inspect(
    h.listed(Some("test-a")),
    content=(
      #|more: false, evicted: 0
    ),
  )
}

///|
test "a query returns at most limit entries, the oldest, and says when more passed" {
  let h = harness([("users.json", journal_users)])
  for i in 1..<=3 {
    let _ = h.record("GET", "/users/\{i}", session="test-a")
  }
  inspect(
    [
      h.listed(Some("test-a"), query="{ \"limit\": 2 }"),
      h.listed(Some("test-a"), query="{ \"limit\": 3 }"),
    ].join("\n--\n"),
    content=(
      #|GET /users/1 (test-a)
      #|GET /users/2 (test-a)
      #|more: true, evicted: 0
      #|--
      #|GET /users/1 (test-a)
      #|GET /users/2 (test-a)
      #|GET /users/3 (test-a)
      #|more: false, evicted: 0
    ),
  )
  // The smallest limit is 1 (the Limit schema of openapi/admin.json,
  // minimum 1; JournalQuery::from_json's doc comment, an integer from 1 to
  // 10,000): one entry, the oldest, and more passed.
  inspect(
    h.listed(Some("test-a"), query="{ \"limit\": 1 }"),
    content=(
      #|GET /users/1 (test-a)
      #|more: true, evicted: 0
    ),
  )
  // Without a limit, a query returns at most 100 entries (admin-api.md,
  // The Journal: "100 by default"; the Limit schema's default; the doc
  // comment of JournalQuery::from_json): of 101, the oldest 100.
  for i in 4..<=101 {
    let _ = h.record("GET", "/users/\{i}", session="test-a")
  }
  let page = h.engine.query_journal(
    @engine.JournalQuery::from_json(@json.parse("{}")),
    session=Some("test-a"),
  )
  let first = page.entries[0].request.target
  let last = page.entries[page.entries.length() - 1].request.target
  inspect(
    "\{page.entries.length()} entries, \{first} to \{last}, more: \{page.more}",
    content="100 entries, /users/1 to /users/100, more: true",
  )
}

///|
/// What the Journal holds: its entries and bytes, and how many entries the
/// bound has evicted since the process started.
fn Harness::stats(self : Harness) -> String {
  let stats = self.engine.journal_stats()
  "\{stats.entries} entries, \{stats.bytes} bytes, \{stats.evictions} evicted"
}

///|
test "when the entry bound is reached, the oldest entries are evicted and each Session counts its own; the no-Session space has its own count" {
  let h = harness(
    [("users.json", journal_users)],
    journal=@engine.JournalSettings(max_entries=3),
  )
  let _ = h.record("GET", "/a/1", session="test-a")
  let _ = h.record("GET", "/b/1", session="test-b")
  let _ = h.record("GET", "/none/1")
  let _ = h.record("GET", "/a/2", session="test-a")
  let _ = h.record("GET", "/b/2", session="test-b")
  let _ = h.record("GET", "/none/2")
  let out = [
    h.listed(Some("test-a")),
    h.listed(Some("test-b")),
    h.listed(None),
    h.listed(Some("test-c")),
    h.stats(),
  ]
  for i in 3..<=5 {
    let _ = h.record("GET", "/a/\{i}", session="test-a")
  }
  out.push(h.listed(Some("test-a")))
  out.push(h.listed(Some("test-b")))
  out.push(h.listed(None))
  out.push(h.stats())
  // The default bound is 10000 entries (running.md, Settings,
  // --journal-max-entries; JournalSettings' doc comment): the 10001st
  // entry evicts the oldest. Each entry counts 320 bytes, 256 and two for
  // each of the 32 code units of GET, /users/1, HTTP/1.1, the Mock users
  // and the Stub get-user, far below the default byte bound.
  let default = harness([("users.json", journal_users)])
  for _ in 0..<10000 {
    let _ = default.record("GET", "/users/1")
  }
  out.push(default.stats())
  let _ = default.record("GET", "/users/1")
  out.push(default.stats())
  inspect(
    out.join("\n--\n"),
    content=(
      #|GET /a/2 (test-a)
      #|more: false, evicted: 1
      #|--
      #|GET /b/2 (test-b)
      #|more: false, evicted: 1
      #|--
      #|GET /none/2 (no Session)
      #|more: false, evicted: 1
      #|--
      #|more: false, evicted: 0
      #|--
      #|3 entries, 1092 bytes, 3 evicted
      #|--
      #|GET /a/3 (test-a)
      #|GET /a/4 (test-a)
      #|GET /a/5 (test-a)
      #|more: false, evicted: 2
      #|--
      #|more: false, evicted: 2
      #|--
      #|more: false, evicted: 2
      #|--
      #|3 entries, 1092 bytes, 6 evicted
      #|--
      #|10000 entries, 3200000 bytes, 0 evicted
      #|--
      #|10000 entries, 3200000 bytes, 1 evicted
    ),
  )
  // A negative bound "counts as 0" (JournalSettings' doc comment of
  // max_entries, as the maintainer decided on 2026-12-24, #333): the Journal
  // holds no entry, and evicts each one it is given.
  let none = []
  for max_entries in [0, -1, @int.MIN_VALUE] {
    let h = harness(
      [("users.json", journal_users)],
      journal=@engine.JournalSettings(max_entries~),
    )
    let _ = h.record("GET", "/users/1", session="test-a")
    let _ = h.record("GET", "/users/2")
    none.push("\{max_entries}: \{h.stats()}; \{h.listed(Some("test-a"))}")
  }
  inspect(
    none.join("\n"),
    content=(
      #|0: 0 entries, 0 bytes, 2 evicted; more: false, evicted: 1
      #|-1: 0 entries, 0 bytes, 2 evicted; more: false, evicted: 1
      #|-2147483648: 0 entries, 0 bytes, 2 evicted; more: false, evicted: 1
    ),
  )
}

///|
test "an entry counts 256 bytes, two for each UTF-16 code unit of its text and the bytes of its truncated body" {
  let h = harness([("users.json", journal_users)])
  let _ = h.record(
    "GET",
    "/users/1",
    headers=[("Host", "users.example.com")],
    body="abc",
    session="s",
  )
  // GET, /users/1, HTTP/1.1, Host, users.example.com, the Session s, the
  // Host users.example.com, the Mock users and the Stub get-user hold 71
  // code units.
  inspect(h.stats(), content="1 entries, 401 bytes, 0 evicted")
  // Why a template failed is text the entry holds too (JournalSettings'
  // max_bytes): the worked example of templates.md, "Missing values and
  // render errors", fails at /response/json/customer with "body.customer.name
  // is missing", 23 and 29 code units. With POST, /orders, HTTP/1.1, the
  // Mock orders and the Stub create-order, 89 code units, and the body
  // {"items":[]}, 12 bytes.
  let failed = harness([create_order_example])
  let _ = failed.record("POST", "/orders", body="{\"items\":[]}")
  inspect(failed.stats(), content="1 entries, 446 bytes, 0 evicted")
}

///|
/// The failed conditions of the newest entry's Near miss, one per line, each
/// with the length in bytes of every value the entry keeps for it.
fn Harness::kept_values(self : Harness) -> String raise {
  guard self.answered(None)
    is { "nearMiss": { "failed": Array(failed), .. }, .. } else {
    fail("no Near miss")
  }
  failed
  .map(failed => {
    guard failed
      is { "condition": String(condition), "actual": Array(actual), .. } else {
      return "?"
    }
    let lengths = actual.map(value => {
      match value {
        String(text) => @utf8.encode(text).length().to_string()
        _ => "?"
      }
    })
    "\{condition}: \{actual.length()} kept [\{lengths.join(", ")}]"
  })
  .join("\n")
}

///|
test "an entry keeps form and XML values up to the body limit in total, each counting its bytes and 32 more, so that many values, even empty ones, cannot take it past the limit; every actual value counts 32 bytes toward the entry's, whatever its condition" {
  let form = harness(
    [
      (
        "m.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [{ "id": "f", "mock": "m",
          #|    "request": { "body": { "form": { "a": "x", "b": "x" } } },
          #|    "response": { "status": 200 } }] }
        ),
      ),
    ],
    journal=@engine.JournalSettings(body_limit=1000),
  )
  let headers = [("Content-Type", "application/x-www-form-urlencoded")]
  let lines = []
  // Values of 90 bytes: eight take 976 bytes, the ninth is cut to the 24
  // left, and the values after it, b's included, are left out.
  let _ = form.record(
    "POST",
    "/",
    headers~,
    body=("a=" + "v".repeat(90) + "&").repeat(500) + "b=w",
  )
  lines.push(form.kept_values())
  lines.push(form.stats())
  // Empty values: 32 of them reach the limit.
  let _ = form.record("POST", "/", headers~, body="a&".repeat(50000))
  lines.push(form.kept_values())
  lines.push(form.stats())
  let xml = harness(
    [
      (
        "m.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [{ "id": "x", "mock": "m",
          #|    "request": { "body": { "xml": { "/r/a": "x", "/r/@b": "x" } } },
          #|    "response": { "status": 200 } }] }
        ),
      ),
    ],
    journal=@engine.JournalSettings(body_limit=1000),
  )
  let _ = xml.record(
    "POST",
    "/",
    body="<r b='w'>" + ("<a>" + "v".repeat(90) + "</a>").repeat(500) + "</r>",
  )
  lines.push(xml.kept_values())
  lines.push(xml.stats())
  let _ = xml.record("POST", "/", body="<r>" + "<a/>".repeat(50000) + "</r>")
  lines.push(xml.kept_values())
  lines.push(xml.stats())
  // Values of 18 bytes, 50 each: the twentieth reaches the limit exactly,
  // so the five after it are left out (matching.md, "When no Stub
  // matches": "the value that reaches the limit is cut there, at the start
  // of the character the limit would split, and the values after it are
  // left out"). The body, 525 bytes, is whole; the
  // entry counts 256, two for each of the 420 code units of POST, /,
  // HTTP/1.1, the Content-Type field, the Mock m, the Stub f and the
  // values kept, the body, and 32 for each of the 20 values.
  let _ = form.record(
    "POST",
    "/",
    headers~,
    body=("a=" + "w".repeat(18) + "&").repeat(25),
  )
  lines.push(form.kept_values())
  lines.push(form.stats())
  // A value's bytes are those of its UTF-8 (#333), as many octets for
  // each character as RFC 3629, section 3, gives its range: U+007F 1,
  // U+0080 and U+07FF 2, U+0800 and U+FFFF 3, U+10000 4. The six take 15
  // bytes and 192 more, so the last value is cut to the 793 bytes left.
  // The body is cut to 1000 bytes; the values kept hold 800 UTF-16 code
  // units (U+10000 is two), which count two bytes each, as the 60 of the
  // rest do: 256 + 1720 + 1000 + 32 * 7 = 3200 more bytes.
  let _ = form.record(
    "POST",
    "/",
    headers~,
    body="a=\u{7F}&a=\u{80}&a=\u{7FF}&a=\u{800}&a=\u{FFFF}&a=\u{10000}&a=" +
      "v".repeat(1000),
  )
  lines.push(form.kept_values())
  lines.push(form.stats())
  // U+10FFFF, the last character of RFC 3629's range of four octets,
  // takes four, as U+10000 does, and two such characters in one value take
  // eight: UTF-16 data is first decoded to characters, which are then
  // encoded (RFC 3629, section 3). The two values take 12 bytes and 64
  // more, so the last value is cut to the 924 bytes left. The body is cut
  // to 1000 bytes; the values kept hold 930 UTF-16 code units, which count
  // two bytes each, as the 60 of the rest do: 256 + 1980 + 1000 + 32 * 3 =
  // 3332 more bytes.
  let _ = form.record(
    "POST",
    "/",
    headers~,
    body="a=\u{10FFFF}&a=\u{10000}\u{10FFFF}&a=" + "v".repeat(1000),
  )
  lines.push(form.kept_values())
  lines.push(form.stats())
  // The value that reaches the limit is cut there (matching.md, "When no
  // Stub matches"), whatever its characters: after a value of 962 bytes,
  // which costs 994, six bytes are left, so three characters of three
  // bytes each (U+0800, RFC 3629, section 3) keep two. The body, 976
  // bytes, is whole; the values kept hold 964 UTF-16 code units, which
  // count two bytes each, as the 60 of the rest do: 256 + 2048 + 976 +
  // 32 * 2 = 3344 more bytes.
  let _ = form.record(
    "POST",
    "/",
    headers~,
    body="a=" + "v".repeat(962) + "&a=\u{800}\u{800}\u{800}",
  )
  lines.push(form.kept_values())
  lines.push(form.stats())
  inspect(
    lines.join("\n"),
    content=(
      #|form:a: 9 kept [90, 90, 90, 90, 90, 90, 90, 90, 24]
      #|form:b: 0 kept []
      #|1 entries, 3152 bytes, 0 evicted
      #|form:a: 32 kept [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
      #|form:b: 0 kept []
      #|2 entries, 5552 bytes, 0 evicted
      #|xml:/r/a: 9 kept [90, 90, 90, 90, 90, 90, 90, 90, 24]
      #|xml:/r/@b: 0 kept []
      #|1 entries, 3062 bytes, 0 evicted
      #|xml:/r/a: 32 kept [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
      #|xml:/r/@b: 0 kept []
      #|2 entries, 5372 bytes, 0 evicted
      #|form:a: 20 kept [18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18]
      #|form:b: 0 kept []
      #|3 entries, 7813 bytes, 0 evicted
      #|form:a: 7 kept [1, 2, 2, 3, 3, 4, 793]
      #|form:b: 0 kept []
      #|4 entries, 11013 bytes, 0 evicted
      #|form:a: 3 kept [4, 8, 924]
      #|form:b: 0 kept []
      #|5 entries, 14345 bytes, 0 evicted
      #|form:a: 2 kept [962, 6]
      #|form:b: 0 kept []
      #|6 entries, 17689 bytes, 0 evicted
    ),
  )
  // A character at the limit and across it, whatever its octets: the last
  // of one octet, the first and the last of two and of three, and the first
  // of four (RFC 3629, section 3). The value is `a` and the character, so
  // under a limit of one octet and the character's it is kept whole; under
  // one octet less, the limit would split the character, or leave no room
  // for one of one octet, and the value "is cut there, at the start of the
  // character the limit would split" (matching.md, "When no Stub
  // matches"): `a` stays.
  let across = []
  let edges = [
    ("U+007F", "\u{7F}", 1),
    ("U+0080", "\u{80}", 2),
    ("U+07FF", "\u{7FF}", 2),
    ("U+0800", "\u{800}", 3),
    ("U+FFFF", "\u{FFFF}", 3),
    ("U+10000", "\u{10000}", 4),
  ]
  for edge in edges {
    let (name, character, octets) = edge
    for body_limit in [1 + octets, octets] {
      let h = harness(
        [
          (
            "m.json",
            (
              #|{ "mocks": [{ "name": "m" }],
              #|  "stubs": [{ "id": "f", "mock": "m",
              #|    "request": { "body": { "form": { "a": "x" } } },
              #|    "response": { "status": 200 } }] }
            ),
          ),
        ],
        journal=@engine.JournalSettings(body_limit~),
      )
      let _ = h.record("POST", "/", headers~, body="a=a\{character}")
      across.push("\{name} under \{body_limit}: \{h.kept_values()}")
    }
  }
  inspect(
    across.join("\n"),
    content=(
      #|U+007F under 2: form:a: 1 kept [2]
      #|U+007F under 1: form:a: 1 kept [1]
      #|U+0080 under 3: form:a: 1 kept [3]
      #|U+0080 under 2: form:a: 1 kept [1]
      #|U+07FF under 3: form:a: 1 kept [3]
      #|U+07FF under 2: form:a: 1 kept [1]
      #|U+0800 under 4: form:a: 1 kept [4]
      #|U+0800 under 3: form:a: 1 kept [1]
      #|U+FFFF under 4: form:a: 1 kept [4]
      #|U+FFFF under 3: form:a: 1 kept [1]
      #|U+10000 under 5: form:a: 1 kept [5]
      #|U+10000 under 4: form:a: 1 kept [1]
    ),
  )
  // The actual values of the other conditions count 32 bytes each toward the
  // entry's too (JournalSettings' max_bytes: "32 for each actual value of
  // its Near miss"), and nothing toward the body limit, here 0. The entry
  // counts 256; two for each of the 62 code units of POST, /?q&q&q,
  // HTTP/1.1, the header fields, 26, the Mock m, the Stub s, the values, 12,
  // and the Scenario n with its required state On; no byte of body; and 32
  // for each of the 13 values: 256 + 124 + 416 = 796.
  let others = harness(
    [
      (
        "m.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [{ "id": "s", "mock": "m",
          #|    "request": { "method": "PUT", "path": "/p", "query": { "q": "x" },
          #|      "headers": { "X-K": "x" }, "cookies": { "c": "x" }, "body": "x" },
          #|    "scenario": { "name": "n", "requires": "On" },
          #|    "response": { "status": 200 } }] }
        ),
      ),
    ],
    journal=@engine.JournalSettings(body_limit=0),
  )
  let _ = others.record("POST", "/?q&q&q", headers=[
    ("X-K", ""),
    ("X-K", ""),
    ("Cookie", "c=; c=; c=; c="),
  ])
  inspect(
    "\{others.kept_values()}\n\{others.stats()}",
    content=(
      #|method: 1 kept [4]
      #|path: 1 kept [1]
      #|query:q: 3 kept [0, 0, 0]
      #|header:x-k: 2 kept [0, 0]
      #|cookie:c: 4 kept [0, 0, 0, 0]
      #|body: 1 kept [0]
      #|scenario:n: 1 kept [7]
      #|1 entries, 796 bytes, 0 evicted
    ),
  )
}

///|
test "when the byte bound is reached, the oldest entries are evicted; an entry over the whole bound is evicted at once" {
  let body = "x".repeat(3000)
  let h = harness(
    [("users.json", journal_users)],
    journal=@engine.JournalSettings(max_bytes=8000),
  )
  for i in 1..<=4 {
    let _ = h.record("POST", "/users/\{i}", body~, session="test-a")
  }
  let out = [h.listed(Some("test-a"))]
  let small = harness(
    [("users.json", journal_users)],
    journal=@engine.JournalSettings(max_bytes=1000),
  )
  let _ = small.record("POST", "/users/1", body~, session="test-a")
  out.push(small.listed(Some("test-a")))
  out.push(small.stats())
  inspect(
    out.join("\n--\n"),
    content=(
      #|POST /users/3 (test-a)
      #|POST /users/4 (test-a)
      #|more: false, evicted: 2
      #|--
      #|more: false, evicted: 1
      #|--
      #|0 entries, 0 bytes, 1 evicted
    ),
  )
  // An entry that takes the bound exactly is kept: the Journal evicts at
  // once only an entry that takes more than the bound (grpc/unmatched-and-
  // refused-calls.md, "The values a message may print"), and its entries take
  // at most the bound (JournalSettings' max_bytes). Each GET /users/1 counts
  // 320 bytes, 256 and two for each of the 32 code units of GET, /users/1,
  // HTTP/1.1, the Mock users and the Stub get-user; the second evicts the
  // first.
  let exact = harness(
    [("users.json", journal_users)],
    journal=@engine.JournalSettings(max_bytes=320),
  )
  let _ = exact.record("GET", "/users/1")
  let alone = [exact.stats()]
  let _ = exact.record("GET", "/users/1")
  alone.push(exact.stats())
  inspect(
    alone.join("\n"),
    content=(
      #|1 entries, 320 bytes, 0 evicted
      #|1 entries, 320 bytes, 1 evicted
    ),
  )
  // The smallest entry past the bound, one byte over it: "The Journal
  // evicts at once an entry that takes more than the bound" (grpc/
  // unmatched-and-refused-calls.md, "The values a message may print").
  let one_short = harness(
    [("users.json", journal_users)],
    journal=@engine.JournalSettings(max_bytes=319),
  )
  let _ = one_short.record("GET", "/users/1")
  inspect(one_short.stats(), content="0 entries, 0 bytes, 1 evicted")
  // Entries that take the bound exactly together are all kept: only beyond
  // it are the oldest evicted (running.md, Settings, --journal-max-bytes).
  // Two entries of 320 bytes fill a bound of 640; a third evicts the first.
  let full = harness(
    [("users.json", journal_users)],
    journal=@engine.JournalSettings(max_bytes=640),
  )
  let _ = full.record("GET", "/users/1")
  let _ = full.record("GET", "/users/1")
  let together = [full.stats()]
  let _ = full.record("GET", "/users/1")
  together.push(full.stats())
  inspect(
    together.join("\n"),
    content=(
      #|2 entries, 640 bytes, 0 evicted
      #|2 entries, 640 bytes, 1 evicted
    ),
  )
}

///|
test "an entry over the whole byte bound is evicted alone: the older entries, of any Session, stay" {
  let h = harness(
    [("users.json", journal_users)],
    journal=@engine.JournalSettings(max_bytes=2000),
  )
  let _ = h.record("GET", "/users/1", session="test-a")
  let _ = h.record("GET", "/users/2", session="test-a")
  // The two entries take 332 and 380 bytes; the third, over 3000.
  let _ = h.record("POST", "/users/3", body="x".repeat(3000), session="test-b")
  inspect(
    [h.listed(Some("test-a")), h.listed(Some("test-b")), h.stats()].join(
      "\n--\n",
    ),
    content=(
      #|GET /users/1 (test-a)
      #|GET /users/2 (test-a)
      #|more: false, evicted: 0
      #|--
      #|more: false, evicted: 1
      #|--
      #|2 entries, 712 bytes, 1 evicted
    ),
  )
}

///|
test "a body over the body limit is truncated, at the start of a UTF-8 sequence it would split; a body that is not UTF-8 is shown in base64" {
  let h = harness(
    [("users.json", journal_users)],
    journal=@engine.JournalSettings(body_limit=4),
  )
  let _ = h.record("POST", "/users", body="Hello, world", session="s")
  let _ = h.record("POST", "/users", body="abcé", session="s")
  let _ = h.record("POST", "/users", body="abc", session="s")
  let outcome = h.engine.handle(
    {
      meth: "POST",
      target: "/users",
      version: "HTTP/1.0",
      headers: [],
      body: b"\xff\xfe\x00\x01\x02",
    },
    session=Some("s"),
    now=h.now,
    rand=h.rand,
  )
  h.engine.commit(outcome.journal.unwrap())
  let lines = []
  guard h.query(Some("s")) is Object({ "entries": Array(entries), .. }) else {
    fail("no entries")
  }
  for entry in entries {
    guard entry
      is Object(
        { "request": Object({ "version": version, "body": body, .. }), .. },
      ) else {
      fail("no request")
    }
    lines.push("\{version.stringify()} \{body.stringify()}")
  }
  inspect(
    lines.join("\n"),
    content=(
      #|"HTTP/1.1" {"encoding":"utf-8","data":"Hell","size":12,"truncated":true}
      #|"HTTP/1.1" {"encoding":"utf-8","data":"abc","size":5,"truncated":true}
      #|"HTTP/1.1" {"encoding":"utf-8","data":"abc","size":3,"truncated":false}
      #|"HTTP/1.0" {"encoding":"base64","data":"//4AAQ==","size":5,"truncated":true}
    ),
  )
  // The default body limit is 4096 bytes (running.md, Settings,
  // --journal-body-limit; JournalSettings' doc comment, 4 KiB): a body of
  // 4097 bytes keeps 4096 of them.
  let default = harness([("users.json", journal_users)])
  let _ = default.record("POST", "/users", body="x".repeat(4097), session="s")
  guard default.query(Some("s"))
    is {
      "entries": [
        {
          "request": {
            "body": {
              "data": String(data),
              "size": size,
              "truncated": truncated,
              ..
            },
            ..
          },
          ..
        },
      ],
      ..
    } else {
    fail("no body")
  }
  inspect(
    "\{data.length()} of \{size.stringify()}, truncated: \{truncated.stringify()}",
    content="4096 of 4097, truncated: true",
  )
  // A body of exactly the body limit is kept whole: an entry keeps at most
  // that much of a body (admin-api.md, The Journal: "keeps at most 4 KiB of
  // each body (--journal-body-limit)"; running.md, Settings).
  let _ = default.record(
    "POST",
    "/users",
    body="x".repeat(4096),
    session="exact",
  )
  guard default.query(Some("exact"))
    is {
      "entries": [
        {
          "request": {
            "body": {
              "data": String(data),
              "size": size,
              "truncated": truncated,
              ..
            },
            ..
          },
          ..
        },
      ],
      ..
    } else {
    fail("no body")
  }
  inspect(
    "\{data.length()} of \{size.stringify()}, truncated: \{truncated.stringify()}",
    content="4096 of 4096, truncated: false",
  )
  // The cut goes back to the start of the character it would split, when
  // the body is UTF-8 (admin-api.md, The Journal: "cut at a character
  // boundary when the body is UTF-8"), however far back that is: U+1F600
  // takes four octets (RFC 3629, section 3), so after a letter, with a limit
  // of 4, only the letter is kept, and alone, with a limit of 3, nothing.
  let three = harness(
    [("users.json", journal_users)],
    journal=@engine.JournalSettings(body_limit=3),
  )
  let _ = h.record("POST", "/users", body="a\u{1F600}", session="four")
  let _ = three.record("POST", "/users", body="\u{1F600}", session="three")
  let cut = []
  for pair in [(h, "four"), (three, "three")] {
    guard pair.0.query(Some(pair.1))
      is { "entries": [{ "request": { "body": body, .. }, .. }], .. } else {
      fail("no body")
    }
    cut.push(body.stringify())
  }
  inspect(
    cut.join("\n"),
    content=(
      #|{"encoding":"utf-8","data":"a","size":5,"truncated":true}
      #|{"encoding":"utf-8","data":"","size":4,"truncated":true}
    ),
  )
  // "Whatever the body, the cut is made at the limit and moved back one
  // byte at a time, at most three bytes, while the first byte it leaves
  // out is from 0x80 to 0xBF, so a body that is not UTF-8 may keep up to
  // three bytes fewer than the limit" (admin-api.md, The Journal): five
  // 0x80 bytes, which are not UTF-8, under the limit of 4 keep one byte,
  // 0x80, shown in base64. The maintainer confirmed this cut as the code
  // has it on 2026-12-17 (#333).
  let not_utf8 = h.engine.handle(
    {
      meth: "POST",
      target: "/users",
      version: "HTTP/1.1",
      headers: [],
      body: b"\x80\x80\x80\x80\x80",
    },
    session=Some("not-utf8"),
    now=h.now,
    rand=h.rand,
  )
  h.engine.commit(not_utf8.journal.unwrap())
  guard h.query(Some("not-utf8"))
    is { "entries": [{ "request": { "body": body, .. }, .. }], .. } else {
    fail("no body")
  }
  inspect(
    body.stringify(),
    content=(
      #|{"encoding":"base64","data":"gA==","size":5,"truncated":true}
    ),
  )
}

///|
/// The newest entry of `session` as JSON, with only the members that say
/// who answered and how: `host`, `mock`, `viaDefault`, `stub`, `nearMiss`,
/// `status` and `fault`.
fn Harness::answered(self : Harness, session : String?) -> Json raise {
  guard self.query(session, query="{ \"limit\": 10000 }")
    is Object({ "entries": Array(entries), .. }) &&
    entries.last() is Some(Object(entry)) else {
    fail("no entry")
  }
  let out = Map([])
  for
    name in [
      "host", "mock", "viaDefault", "stub", "nearMiss", "status", "fault",
    ] {
    out[name] = entry[name]
  }
  Json::object(out)
}

///|
/// Two Mocks for their own Hosts, without a Default Mock: `orders`, whose
/// Stub wants an API key and a JSON body, and `users`.
let journal_orders : String =
  #|{ "mocks": [
  #|    { "name": "orders", "hosts": ["orders.example.com"] },
  #|    { "name": "users", "hosts": ["users.example.com"] } ],
  #|  "stubs": [
  #|    { "id": "create-order", "mock": "orders",
  #|      "request": { "method": "POST", "path": "/orders",
  #|                   "headers": { "X-Api-Key": { "pattern": "k-[0-9]+" } },
  #|                   "body": { "json": { "item": "book" } } },
  #|      "response": { "status": 201 } } ] }

///|
test "an unmatched request's entry holds the Near miss with expected and actual values; the body's actual value is truncated like the body" {
  let h = harness(
    [("orders.json", journal_orders)],
    journal=@engine.JournalSettings(body_limit=8),
  )
  let _ = h.record(
    "POST",
    "/orders",
    headers=[("Host", "orders.example.com"), ("X-Api-Key", "nope")],
    body="{\"item\":\"pen\",\"n\":1}",
    session="s",
  )
  json_inspect(h.answered(Some("s")), content={
    "host": "orders.example.com",
    "mock": "orders",
    "viaDefault": false,
    "stub": Json::null(),
    "nearMiss": {
      "stub": "create-order",
      "stubSource": "file",
      "failed": [
        {
          "condition": "header:x-api-key",
          "expected": { "pattern": "k-[0-9]+" },
          "actual": ["nope"],
        },
        {
          "condition": "body",
          "expected": { "json": { "item": "book" } },
          "actual": ["{\"item\":"],
        },
      ],
    },
    "status": 404,
    "fault": Json::null(),
  })
}

///|
test "an entry says when the Default Mock answered because no Mock lists the Host" {
  let h = harness([("users.json", journal_users)])
  let _ = h.record("GET", "/users/1", headers=[("Host", "Usres.example.com")])
  json_inspect(h.answered(None), content={
    "host": "usres.example.com",
    "mock": "users",
    "viaDefault": true,
    "stub": "get-user",
    "nearMiss": Json::null(),
    "status": 200,
    "fault": Json::null(),
  })
}

///|
test "a request for an unknown Host, without a Default Mock, is recorded under its Session with no Mock" {
  let h = harness([("orders.json", journal_orders)])
  let _ = h.record(
    "GET",
    "/users/1",
    headers=[("Host", "usres.example.com")],
    session="s",
  )
  let _ = h.record("GET", "/users/1", session="s")
  inspect(
    h.listed(Some("s")),
    content=(
      #|GET /users/1 (s)
      #|GET /users/1 (s)
      #|more: false, evicted: 0
    ),
  )
  json_inspect(h.answered(Some("s")), content={
    "host": Json::null(),
    "mock": Json::null(),
    "viaDefault": false,
    "stub": Json::null(),
    "nearMiss": Json::null(),
    "status": 404,
    "fault": Json::null(),
  })
}

///|
/// `users`, the Default Mock, and `orders`, each for its own Host.
let journal_shop : Array[(String, String)] = [
  ("users.json", journal_users),
  (
    "orders.json",
    (
      #|{ "mocks": [{ "name": "orders", "hosts": ["orders.example.com"] }] }
    ),
  ),
]

///|
test "the filter takes a Mock, a method, a path and headers with the semantics of Stub conditions, and a time range [since, until) on the receive time" {
  let h = harness(journal_shop)
  let users = ("Host", "users.example.com")
  // Received at 14:30:05.123, .133, .143 and .153.
  let _ = h.record(
    "GET",
    "/users/1",
    headers=[users, ("X-Trace", "a")],
    session="s",
  )
  h.now += 10
  let _ = h.record(
    "POST",
    "/users",
    headers=[users, ("X-Api-Key", "secret")],
    session="s",
  )
  h.now += 10
  let _ = h.record(
    "GET",
    "http://orders.example.com/orders/7?x=1",
    headers=[("X-Trace", "b"), ("x-trace", "c")],
    session="s",
  )
  h.now += 10
  let _ = h.record("GET", "/users/a%20b", headers=[users], session="s")
  // Another Session's entry never passes.
  let _ = h.record("GET", "/users/1", headers=[users], session="other")
  let filters = [
    "{}", "{ \"mock\": \"orders\" }", "{ \"mock\": \"gone\" }", "{ \"method\": \"POST\" }",
    "{ \"path\": \"/users/1\" }", "{ \"path\": \"/users/a b\" }", "{ \"path\": \"/orders/7\" }",
    "{ \"path\": { \"pattern\": \"/users/.*\" } }", "{ \"headers\": { \"x-trace\": \"c\" } }",
    "{ \"headers\": { \"X-TRACE\": { \"pattern\": \"[ab]\" } } }", "{ \"headers\": { \"X-Trace\": \"a\", \"Host\": \"orders.example.com\" } }",
    "{ \"method\": \"GET\", \"mock\": \"users\" }", "{ \"since\": \"2026-10-12T14:30:05.133Z\" }",
    "{ \"until\": \"2026-10-12T14:30:05.143Z\" }", "{ \"since\": \"2026-10-12T16:30:05.133+02:00\", \"until\": \"2026-10-12T14:30:05.143Z\" }",
  ]
  let out = []
  for filter in filters {
    let page = h.engine.query_journal(
      @engine.JournalQuery::from_json(@json.parse("{ \"filter\": \{filter} }")),
      session=Some("s"),
    )
    let targets = page.entries.map(entry => {
      "\{entry.request.meth} \{entry.request.target}"
    })
    let listed = if targets.is_empty() { "none" } else { targets.join(", ") }
    out.push("\{filter} -> \{listed}")
  }
  inspect(
    out.join("\n"),
    content=(
      #|{} -> GET /users/1, POST /users, GET http://orders.example.com/orders/7?x=1, GET /users/a%20b
      #|{ "mock": "orders" } -> GET http://orders.example.com/orders/7?x=1
      #|{ "mock": "gone" } -> none
      #|{ "method": "POST" } -> POST /users
      #|{ "path": "/users/1" } -> GET /users/1
      #|{ "path": "/users/a b" } -> GET /users/a%20b
      #|{ "path": "/orders/7" } -> GET http://orders.example.com/orders/7?x=1
      #|{ "path": { "pattern": "/users/.*" } } -> GET /users/1, GET /users/a%20b
      #|{ "headers": { "x-trace": "c" } } -> GET http://orders.example.com/orders/7?x=1
      #|{ "headers": { "X-TRACE": { "pattern": "[ab]" } } } -> GET /users/1, GET http://orders.example.com/orders/7?x=1
      #|{ "headers": { "X-Trace": "a", "Host": "orders.example.com" } } -> none
      #|{ "method": "GET", "mock": "users" } -> GET /users/1, GET /users/a%20b
      #|{ "since": "2026-10-12T14:30:05.133Z" } -> POST /users, GET http://orders.example.com/orders/7?x=1, GET /users/a%20b
      #|{ "until": "2026-10-12T14:30:05.143Z" } -> GET /users/1, POST /users
      #|{ "since": "2026-10-12T16:30:05.133+02:00", "until": "2026-10-12T14:30:05.143Z" } -> POST /users
    ),
  )
}

///|
test "a query or a filter that does not have the shape of the Admin API document is rejected with every problem and where it is" {
  let queries = [
    "[]", "{ \"filter\": 1 }", "{ \"filter\": { \"query\": { \"a\": \"b\" }, \"body\": \"x\" } }",
    "{ \"filter\": { \"mock\": \"\" } }", "{ \"filter\": { \"method\": \"G T\" } }",
    "{ \"filter\": { \"path\": \"users\" } }", "{ \"filter\": { \"path\": { \"pattern\": \"(\" } } }",
    "{ \"filter\": { \"headers\": { \"X-Id\": 1 } } }", "{ \"filter\": { \"since\": \"yesterday\", \"until\": 1 } }",
    "{ \"limit\": 0 }", "{ \"limit\": 1.5 }", "{ \"limit\": 10001 }", "{ \"extra\": 1 }",
    "{ \"filter\": { \"mock\": 1 }, \"limit\": \"10\" }",
  ]
  let out = []
  for query in queries {
    let result = try
      @engine.JournalQuery::from_json(@json.parse(query)) |> ignore |> Ok
    catch {
      err => Err(err)
    }
    match result {
      Ok(_) => out.push("\{query}: valid")
      Err(err) => {
        let message = match err {
          @engine.InvalidQuery(_) as err => err.message()
          err => "unexpected: \{err}"
        }
        out.push("\{query}:\n  \{message.replace_all(old="\n", new="\n  ")}")
      }
    }
  }
  // "The problems come in the order in which `json` writes the members
  // they are about" (JournalQuery::from_json's doc comment, and
  // JournalFilter::from_json's, which reads `filter`), the sentence that
  // the maintainer chose on 2026-12-17 (#333): /filter/query before
  // /filter/body, /filter/since before /filter/until, and /filter/mock before
  // /limit.
  inspect(
    out.join("\n"),
    content=(
      #|[]:
      #|  must be an object
      #|{ "filter": 1 }:
      #|  /filter: must be an object
      #|{ "filter": { "query": { "a": "b" }, "body": "x" } }:
      #|  /filter/query: is not a known field
      #|  /filter/body: is not a known field
      #|{ "filter": { "mock": "" } }:
      #|  /filter/mock: must be a non-empty string
      #|{ "filter": { "method": "G T" } }:
      #|  /filter/method: must be an HTTP token, such as GET
      #|{ "filter": { "path": "users" } }:
      #|  /filter/path: must start with /
      #|{ "filter": { "path": { "pattern": "(" } } }:
      #|  /filter/path/pattern: is not a valid pattern: position 0: missing closing )
      #|{ "filter": { "headers": { "X-Id": 1 } } }:
      #|  /filter/headers/X-Id: must be a string or an object
      #|{ "filter": { "since": "yesterday", "until": 1 } }:
      #|  /filter/since: must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z
      #|  /filter/until: must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z
      #|{ "limit": 0 }:
      #|  /limit: must be an integer from 1 to 10000
      #|{ "limit": 1.5 }:
      #|  /limit: must be an integer from 1 to 10000
      #|{ "limit": 10001 }:
      #|  /limit: must be an integer from 1 to 10000
      #|{ "extra": 1 }:
      #|  /extra: is not a known field
      #|{ "filter": { "mock": 1 }, "limit": "10" }:
      #|  /filter/mock: must be a non-empty string
      #|  /limit: must be an integer from 1 to 10000
    ),
  )
  // A filter read alone: JournalFilter::from_json's doc comment reads an
  // object whose members are all optional, and raises InvalidQuery with
  // every problem, each with a JSON Pointer into it (RFC 6901: "/mock" for
  // the member mock). The JournalFilter schema of openapi/admin.json gives
  // mock at least one character and allows no other member.
  // The pointers are sorted before they are shown: core's String order,
  // shortest first, puts /mock before /extra whatever order they are
  // found in.
  let filters = [
    "{}", "{ \"mock\": \"users\", \"method\": \"GET\" }", "{ \"mock\": \"\" }", "{ \"mock\": \"\", \"extra\": 1 }",
  ]
  let read = []
  for filter in filters {
    let shown = try {
      @engine.JournalFilter::from_json(@json.parse(filter)) |> ignore
      "valid"
    } catch {
      @engine.InvalidQuery(problems) => {
        let pointers = problems.map(problem => problem.pointer)
        pointers.sort()
        "invalid at \{pointers.join(", ")}"
      }
      err => "unexpected: \{err}"
    }
    read.push("\{filter}: \{shown}")
  }
  inspect(
    read.join("\n"),
    content=(
      #|{}: valid
      #|{ "mock": "users", "method": "GET" }: valid
      #|{ "mock": "" }: invalid at /mock
      #|{ "mock": "", "extra": 1 }: invalid at /mock, /extra
    ),
  )
}

///|
/// The outcome of a query for `session`: the listed entries, or the error.
fn Harness::outcome(
  self : Harness,
  session : String?,
  query~ : String = "{}",
) -> String raise {
  let parsed = @engine.JournalQuery::from_json(@json.parse(query))
  let _ = self.engine.query_journal(parsed, session~) catch {
    err => return "refused: \{@debug.to_string(err)}"
  }
  self.listed(session, query~).replace_all(old="\n", new="; ")
}

///|
test "a Mock whose journal is false is not recorded, and a query whose filter names it is refused; queries without it are not" {
  let h = harness([
    ("users.json", journal_users),
    (
      "orders.json",
      (
        #|{ "mocks": [{ "name": "orders", "hosts": ["orders.example.com"], "journal": false }] }
      ),
    ),
  ])
  let order = h.send("GET", "http://orders.example.com/orders/1", session="s")
  inspect(order.journal is None, content="true")
  inspect(order.plan.status, content="404")
  let _ = h.record("GET", "/users/1", session="s")
  inspect(
    [
      h.outcome(Some("s")),
      h.outcome(Some("s"), query="{ \"filter\": { \"mock\": \"orders\" } }"),
      h.outcome(Some("s"), query="{ \"filter\": { \"mock\": \"users\" } }"),
    ].join("\n"),
    content=(
      #|GET /users/1 (s); more: false, evicted: 0
      #|refused: JournalOff(Some("orders"))
      #|GET /users/1 (s); more: false, evicted: 0
    ),
  )
}

///|
test "with the Journal off globally, no request is recorded and every query is refused" {
  let h = harness(
    [("orders.json", journal_orders)],
    journal=@engine.JournalSettings(enabled=false),
  )
  let outcomes = [
    h.send("POST", "http://orders.example.com/orders", session="s"),
    h.send("GET", "http://unknown.example.com/", session="s"),
    h.send("GET", "/"),
  ]
  inspect(
    outcomes.map(outcome => (outcome.journal is None).to_string()).join(", "),
    content="true, true, true",
  )
  inspect(
    [
      h.outcome(Some("s")),
      h.outcome(None, query="{ \"filter\": { \"mock\": \"users\" } }"),
      h.stats(),
    ].join("\n"),
    content=(
      #|refused: JournalOff(None)
      #|refused: JournalOff(None)
      #|0 entries, 0 bytes, 0 evicted
    ),
  )
}

///|
/// Resets `scope`, as what it removed, or the error.
fn Harness::reset_journal(self : Harness, scope : @engine.ResetScope) -> String {
  let removed = self.engine.reset(scope) catch {
    err => return @debug.to_string(err)
  }
  "removed \{removed.ephemeral_stubs} Ephemeral Stubs, \{removed.journal_entries} entries"
}

///|
test "reset clears the calling Session's entries and eviction count across all Mocks, one Mock's entries for every Session, or the whole Journal and every eviction count" {
  let h = harness(journal_shop, journal=@engine.JournalSettings(max_entries=6))
  let users = "http://users.example.com/users/1"
  let orders = "http://orders.example.com/orders/1"
  // The bound evicts these first two.
  let _ = h.record("GET", users, session="test-a")
  let _ = h.record("GET", users, session="test-b")
  for session in [Some("test-a"), Some("test-b"), None] {
    let _ = h.record("GET", users, session?)
    let _ = h.record("GET", orders, session?)
  }
  let listed = (session : String?) => {
    h.listed(session).replace_all(old="\n", new="; ")
  }
  let out = [
    "test-a: \{listed(Some("test-a"))}",
    "test-b: \{listed(Some("test-b"))}",
    "reset Session test-a: \{h.reset_journal(Session(Some("test-a")))}",
    "test-a: \{listed(Some("test-a"))}",
    "test-b: \{listed(Some("test-b"))}",
    "reset Mock orders: \{h.reset_journal(Mock("orders"))}",
    "test-b: \{listed(Some("test-b"))}",
    "no Session: \{listed(None)}",
    "reset no Session: \{h.reset_journal(Session(None))}",
    "no Session: \{listed(None)}",
    "reset all: \{h.reset_journal(All)}",
    "test-b: \{listed(Some("test-b"))}",
    h.stats(),
  ]
  inspect(
    out.join("\n"),
    content=(
      #|test-a: GET http://users.example.com/users/1 (test-a); GET http://orders.example.com/orders/1 (test-a); more: false, evicted: 1
      #|test-b: GET http://users.example.com/users/1 (test-b); GET http://orders.example.com/orders/1 (test-b); more: false, evicted: 1
      #|reset Session test-a: removed 0 Ephemeral Stubs, 2 entries
      #|test-a: more: false, evicted: 0
      #|test-b: GET http://users.example.com/users/1 (test-b); GET http://orders.example.com/orders/1 (test-b); more: false, evicted: 1
      #|reset Mock orders: removed 0 Ephemeral Stubs, 2 entries
      #|test-b: GET http://users.example.com/users/1 (test-b); more: false, evicted: 1
      #|no Session: GET http://users.example.com/users/1 (no Session); more: false, evicted: 0
      #|reset no Session: removed 0 Ephemeral Stubs, 1 entries
      #|no Session: more: false, evicted: 0
      #|reset all: removed 0 Ephemeral Stubs, 1 entries
      #|test-b: more: false, evicted: 0
      #|0 entries, 0 bytes, 2 evicted
    ),
  )
}

///|
test "the Journal survives a reload, each entry keeping the digest of the definition set that served it; a Mock's journal follows the definitions served" {
  let h = harness(journal_shop, journal=@engine.JournalSettings(max_entries=3))
  let users = "http://users.example.com/users/1"
  let orders = "http://orders.example.com/orders/1"
  let first = h.engine.status().digest
  // The bound evicts the first two, one before the reload and one after,
  // so that the eviction count shows that it survives too.
  let _ = h.record("GET", users, session="s")
  let _ = h.record("GET", users, session="s")
  let _ = h.record("GET", orders, session="s")
  let _ = h.record("GET", users, session="s")
  // The new set turns the Journal of orders off.
  let _ = h.reload([
    ("users.json", journal_users),
    (
      "orders.json",
      (
        #|{ "mocks": [{ "name": "orders", "hosts": ["orders.example.com"], "journal": false }] }
      ),
    ),
  ])
  let second = h.engine.status().digest
  let recorded_orders = h.record("GET", orders, session="s")
  let _ = h.record("GET", users, session="s")
  let digests = (query : String) => {
    let page = h.engine.query_journal(
      @engine.JournalQuery::from_json(@json.parse(query)),
      session=Some("s"),
    )
    page.entries
    .map(entry => {
      let digest = if entry.digest == first {
        "first"
      } else if entry.digest == second {
        "second"
      } else {
        entry.digest
      }
      "\{entry.mock.unwrap_or("-")} served by the \{digest} set"
    })
    .join(", ") +
    "; evicted: \{page.evicted}"
  }
  let out = [
    "a request for orders is recorded after the reload: \{recorded_orders}",
    digests("{}"),
    h.outcome(Some("s"), query="{ \"filter\": { \"mock\": \"orders\" } }"),
  ]
  // The next set declares no orders: its entries can still be queried.
  let _ = h.reload([("users.json", journal_users)])
  out.push(digests("{ \"filter\": { \"mock\": \"orders\" } }"))
  inspect(
    out.join("\n"),
    content=(
      #|a request for orders is recorded after the reload: false
      #|orders served by the first set, users served by the first set, users served by the second set; evicted: 2
      #|refused: JournalOff(Some("orders"))
      #|orders served by the first set; evicted: 2
    ),
  )
}

///|
test "a Mock-scope reset clears the entries of a Mock a reload removed; a name that neither the definitions nor the Journal knows is an unknown Mock" {
  let h = harness(journal_shop)
  let _ = h.record("GET", "http://orders.example.com/orders/1", session="s")
  let _ = h.record("GET", "http://users.example.com/users/1", session="s")
  let _ = h.reload([("users.json", journal_users)])
  let orders = "{ \"filter\": { \"mock\": \"orders\" } }"
  let out = [
    "orders: \{h.outcome(Some("s"), query=orders)}",
    "reset Mock orders: \{h.reset_journal(Mock("orders"))}",
    "orders: \{h.outcome(Some("s"), query=orders)}",
    "reset Mock orders again: \{h.reset_journal(Mock("orders"))}",
    "reset Mock payments: \{h.reset_journal(Mock("payments"))}",
    h.stats(),
  ]
  inspect(
    out.join("\n"),
    content=(
      #|orders: GET http://orders.example.com/orders/1 (s); more: false, evicted: 0
      #|reset Mock orders: removed 0 Ephemeral Stubs, 1 entries
      #|orders: more: false, evicted: 0
      #|reset Mock orders again: UnknownMock("orders")
      #|reset Mock payments: UnknownMock("payments")
      #|1 entries, 404 bytes, 0 evicted
    ),
  )
}

///|
test "an entry records the connection Fault injected; one that resets or closes the connection before a status has none" {
  let h = harness([
    (
      "faults.json",
      (
        #|{ "mocks": [{ "name": "m" }],
        #|  "stubs": [
        #|    { "id": "reset", "mock": "m", "request": { "path": "/reset" },
        #|      "fault": { "connection": { "kind": "reset" } },
        #|      "response": { "status": 200 } },
        #|    { "id": "close", "mock": "m", "request": { "path": "/close" },
        #|      "fault": { "connection": { "kind": "close" } },
        #|      "response": { "status": 200 } },
        #|    { "id": "partial", "mock": "m", "request": { "path": "/partial" },
        #|      "fault": { "connection": { "kind": "partial" } },
        #|      "response": { "status": 200, "body": "abcd" } } ] }
      ),
    ),
  ])
  let _ = h.record("GET", "/reset", session="s")
  let reset = h.answered(Some("s"))
  let _ = h.record("GET", "/close", session="s")
  let closed = h.answered(Some("s"))
  let _ = h.record("GET", "/partial", session="s")
  let partial = h.answered(Some("s"))
  json_inspect([reset, closed, partial], content=[
    {
      "host": Json::null(),
      "mock": "m",
      "viaDefault": true,
      "stub": "reset",
      "nearMiss": Json::null(),
      "status": Json::null(),
      "fault": "reset",
    },
    {
      "host": Json::null(),
      "mock": "m",
      "viaDefault": true,
      "stub": "close",
      "nearMiss": Json::null(),
      "status": Json::null(),
      "fault": "close",
    },
    {
      "host": Json::null(),
      "mock": "m",
      "viaDefault": true,
      "stub": "partial",
      "nearMiss": Json::null(),
      "status": 200,
      "fault": "partial",
    },
  ])
}

///|
test "an entry and its Near miss say whether the Stub comes from a Definition file or is an Ephemeral Stub, whatever its ID" {
  let h = harness([
    (
      "payments.json",
      (
        #|{ "mocks": [{ "name": "payments", "hosts": ["payments.svc"] }],
        #|  "stubs": [{ "id": "eph-1", "mock": "payments",
        #|    "request": { "method": "GET", "path": "/refunds" },
        #|    "response": { "status": 200, "body": "none" } }] }
      ),
    ),
  ])
  let added = h.add("payments", Some("s"), get_stub("/orders/42", 503, "down"))
  inspect(added, content="eph-1")
  for
    request in [
      ("GET", "/refunds"),
      ("GET", "/orders/42"),
      ("GET", "/orders/43"),
      ("POST", "/refunds"),
    ] {
    let _ = h.record(request.0, "http://payments.svc\{request.1}", session="s")
  }
  guard h.query(Some("s")) is Object({ "entries": Array(entries), .. }) else {
    fail("no entries")
  }
  // Each entry's target, Stub and Stub source, and its Near miss's.
  let pick = (json : Json, names : Array[String]) => {
    guard json is Object(members) else { return json }
    let out = Map([])
    for name in names {
      out[name] = members.get(name).unwrap_or("missing")
    }
    Json::object(out)
  }
  json_inspect(
    Json::array(
      entries.map(entry => {
        guard entry
          is Object(
            {
              "request": Object({ "target": target, .. }),
              "nearMiss": near_miss,
              ..
            } as members,
          ) else {
          return entry
        }
        {
          "target": target,
          "stub": members["stub"],
          "stubSource": members.get("stubSource").unwrap_or("missing"),
          "nearMiss": pick(near_miss, ["stub", "stubSource"]),
        }
      }),
    ),
    content=[
      {
        "target": "http://payments.svc/refunds",
        "stub": "eph-1",
        "stubSource": "file",
        "nearMiss": Json::null(),
      },
      {
        "target": "http://payments.svc/orders/42",
        "stub": "eph-1",
        "stubSource": "ephemeral",
        "nearMiss": Json::null(),
      },
      {
        "target": "http://payments.svc/orders/43",
        "stub": Json::null(),
        "stubSource": Json::null(),
        "nearMiss": { "stub": "eph-1", "stubSource": "ephemeral" },
      },
      {
        "target": "http://payments.svc/refunds",
        "stub": Json::null(),
        "stubSource": Json::null(),
        "nearMiss": { "stub": "eph-1", "stubSource": "file" },
      },
    ],
  )
}

///|
/// Pages through `fetch` from the start, each page after the last entry of
/// the page before, until `more` is false, and renders each page as its
/// entries' sequence numbers and targets, then `more`.
fn paged(fetch : (Int64?) -> Json raise) -> String raise {
  let pages = []
  let mut after : Int64? = None
  for _ in 0..<10 {
    guard fetch(after)
      is Object({ "entries": Array(entries), "more": more, .. }) else {
      fail("not a Journal page")
    }
    let lines = []
    for entry in entries {
      guard entry
        is Object(
          {
            "seq": Number(seq, ..),
            "request": Object({ "target": String(target), .. }),
            ..
          },
        ) else {
        fail("an entry without a sequence number: \{entry.stringify()}")
      }
      lines.push("\{seq.to_int64()} \{target}")
      after = Some(seq.to_int64())
    }
    lines.push("more: \{more.stringify()}")
    pages.push(lines.join("\n"))
    if more is False {
      break
    }
  }
  pages.join("\n--\n")
}

///|
test "each entry has a sequence number, and a query or the unmatched list pages after the last one it returned, losing and repeating none, even within one millisecond" {
  let h = harness([("users.json", journal_users)])
  // Every request is received in the same millisecond; one of another
  // Session comes between them.
  let _ = h.record("GET", "/users/1", session="s")
  let _ = h.record("GET", "/users/1", session="other")
  let _ = h.record("GET", "/a", session="s")
  let _ = h.record("GET", "/users/1?x=2", session="s")
  let _ = h.record("GET", "/b", session="s")
  let _ = h.record("GET", "/users/1?x=3", session="s")
  let query = (after : Int64?) => {
    let after = after.map_or("", after => ", \"after\": \{after}")
    h.query(Some("s"), query="{ \"limit\": 2\{after} }")
  }
  let unmatched = fn(after : Int64?) -> Json raise {
    ToJson::to_json(h.engine.unmatched(session=Some("s"), limit=1, after?))
  }
  inspect(
    "query:\n\{paged(query)}\nunmatched:\n\{paged(unmatched)}",
    content=(
      #|query:
      #|1 /users/1
      #|3 /a
      #|more: true
      #|--
      #|4 /users/1?x=2
      #|5 /b
      #|more: true
      #|--
      #|6 /users/1?x=3
      #|more: false
      #|unmatched:
      #|3 /a
      #|more: true
      #|--
      #|5 /b
      #|more: false
    ),
  )
  let read = fn(query : String) -> Int64? raise @engine.InvalidQuery {
    let json = @json.parse(query) catch { _ => abort("not JSON") }
    @engine.JournalQuery::from_json(json).after
  }
  // The After schema of openapi/admin.json, to which a JournalQuery's
  // `after` refers, is an integer with the minimum 0 and the maximum
  // 9007199254740991, 2^53 - 1.
  inspect(
    [
      "{ \"after\": 0 }", "{ \"after\": 9007199254740991 }", "{ \"after\": -1 }",
      "{ \"after\": 1.5 }", "{ \"after\": \"3\" }", "{ \"after\": 9007199254740992 }",
    ]
    .map(query => {
      let read = @debug.to_string(read(query)) catch { err => err.message() }
      "\{query}: \{read}"
    })
    .join("\n"),
    content=(
      #|{ "after": 0 }: Some(0)
      #|{ "after": 9007199254740991 }: Some(9007199254740991)
      #|{ "after": -1 }: /after: must be an integer from 0 to 9007199254740991
      #|{ "after": 1.5 }: /after: must be an integer from 0 to 9007199254740991
      #|{ "after": "3" }: /after: must be an integer from 0 to 9007199254740991
      #|{ "after": 9007199254740992 }: /after: must be an integer from 0 to 9007199254740991
    ),
  )
}

///|
/// The entries of `session`, one per line, as the method, the target and
/// the `scenario` member.
fn Harness::moves(self : Harness, session : String?) -> String raise {
  guard self.query(session, query="{ \"limit\": 10000 }")
    is Object({ "entries": Array(entries), .. }) else {
    fail("no entries")
  }
  let lines = []
  for entry in entries {
    guard entry
      is Object(
        {
          "request": Object(
            { "method": String(meth), "target": String(target), .. },
          ),
          "scenario": scenario,
          ..
        },
      ) else {
      fail("an entry has a request and a scenario member")
    }
    lines.push("\{meth} \{target}: \{scenario.stringify()}")
  }
  lines.join("\n")
}

///|
test "an entry records the Scenario move of the Stub that answered: null without a clause or without a match, otherwise its name, from and to, where to is from without moveTo" {
  let h = harness(login)
  let _ = h.record("GET", "http://auth.svc/token", session="s")
  let _ = h.record("POST", "http://auth.svc/login", session="s")
  let _ = h.record("GET", "http://auth.svc/token", session="s")
  let _ = h.record("POST", "http://auth.svc/logout", session="s")
  let _ = h.record("PUT", "http://auth.svc/token", session="s")
  inspect(
    h.moves(Some("s")),
    content=(
      #|GET http://auth.svc/token: null
      #|POST http://auth.svc/login: {"name":"login","from":"Started","to":"In"}
      #|GET http://auth.svc/token: {"name":"login","from":"In","to":"In"}
      #|POST http://auth.svc/logout: {"name":"login","from":"In","to":"Started"}
      #|PUT http://auth.svc/token: null
    ),
  )
}

///|
test "an entry counts two bytes for each UTF-16 code unit of its Scenario move, and of the Scenario name and states of its Near miss" {
  let h = harness(checkout)
  let _ = h.record("POST", "http://payments.svc/orders/42/pay", session="s")
  let first = h.stats()
  let _ = h.record("POST", "http://payments.svc/orders/42/pay", session="s")
  // The first entry holds POST, the target, HTTP/1.1, the Session s, the
  // Host payments.svc, the Mock payments and the Stub pay: 69 code units,
  // and its move checkout, Started, Paid: 19 more. The second has no Stub,
  // 66 code units, and its Near miss pay, with checkout, Started and Paid:
  // 22 more. Each takes 256 + 2 * 88 bytes, and the second 32 more for the
  // one actual value of its Near miss, Paid.
  inspect(
    "\{first}\n\{h.stats()}",
    content=(
      #|1 entries, 432 bytes, 0 evicted
      #|2 entries, 896 bytes, 0 evicted
    ),
  )
}

///|
test "with the Journal off, for the Mock or globally, the state still moves: only the record is missing" {
  let walk = (h : Harness) => {
    let out = []
    for host in ["quiet.svc", "quiet.svc", "m.svc", "m.svc"] {
      let path = if host == "quiet.svc" { "/q" } else { "/slow" }
      let outcome = h.send("GET", "http://\{host}\{path}", session="s")
      let recorded = match outcome.journal {
        Some(entry) => {
          h.engine.commit(entry)
          "recorded"
        }
        None => "not recorded"
      }
      out.push(
        "\{host}\{path}: \{matched_id(outcome).unwrap_or("no Stub")}, \{recorded}",
      )
    }
    out.join("\n")
  }
  let quiet = harness(mishaps)
  let off = harness(mishaps, journal=@engine.JournalSettings(enabled=false))
  inspect(
    [walk(quiet), quiet.moves(Some("s")), walk(off)].join("\n--\n"),
    content=(
      #|quiet.svc/q: quiet-1, not recorded
      #|quiet.svc/q: quiet-2, not recorded
      #|m.svc/slow: slow, recorded
      #|m.svc/slow: slow-done, recorded
      #|--
      #|GET http://m.svc/slow: {"name":"slow","from":"Started","to":"Done"}
      #|GET http://m.svc/slow: {"name":"slow","from":"Done","to":"Done"}
      #|--
      #|quiet.svc/q: quiet-1, not recorded
      #|quiet.svc/q: quiet-2, not recorded
      #|m.svc/slow: slow, not recorded
      #|m.svc/slow: slow-done, not recorded
    ),
  )
}

///|
test "an entry of an HTTP/2 request shows its version, the Host its authority gives, and only the fields the client sent" {
  let h = harness([("users.json", journal_users)])
  let outcome = h.engine.handle(
    {
      meth: "GET",
      target: "/users/1?x=y",
      version: "HTTP/2",
      headers: [("accept", "text/plain")],
      body: b"",
    },
    authority="Users.Example.com:8443",
    session=Some("test-a"),
    now=h.now,
    rand=h.rand,
  )
  guard outcome.journal is Some(entry) else { fail("no entry") }
  h.engine.commit(entry)
  entry.finish(at=h.now + 3)
  let digest = h.engine.status().digest
  json_inspect(h.query(Some("test-a")), content={
    "entries": [
      {
        "seq": 1,
        "receivedAt": "2026-10-12T14:30:05.123Z",
        "durationMs": 3,
        "session": "test-a",
        "host": "users.example.com",
        "mock": "users",
        "viaDefault": false,
        "digest": Json::string(digest),
        "request": {
          "method": "GET",
          "target": "/users/1?x=y",
          "version": "HTTP/2",
          "headers": [{ "name": "accept", "value": "text/plain" }],
          "body": {
            "encoding": "utf-8",
            "data": "",
            "size": 0,
            "truncated": false,
          },
        },
        "stub": "get-user",
        "stubSource": "file",
        "scenario": Json::null(),
        "responseIndex": Json::null(),
        "crud": Json::null(),
        "variablesWritten": [],
        "dataWritten": [],
        "dataError": Json::null(),
        "nearMiss": Json::null(),
        "status": 200,
        "fault": Json::null(),
        "templateError": Json::null(),
      },
    ],
    "more": false,
    "evicted": 0,
  })
}

///|
test "a query, a verification and the unmatched requests count a Session's HTTP/2 requests like its HTTP/1.1 ones" {
  // docs/http2.md, The Journal: "Journal queries, verification and the
  // unmatched requests count both".
  let h = harness([("orders.json", unmatched_orders)])
  let send_http2 = (meth : String, authority : String, session : String) => {
    let outcome = h.engine.handle(
      { meth, target: "/orders/7", version: "HTTP/2", headers: [], body: b"", },
      authority~,
      session=Some(session),
      now=h.now,
      rand=h.rand,
    )
    if outcome.journal is Some(entry) {
      h.engine.commit(entry)
    }
  }
  send_http2("GET", "orders.example.com", "s")
  send_http2("POST", "orders.example.com", "s")
  send_http2("GET", "nowhere.example.com", "s")
  let _ = h.record(
    "GET",
    "/orders/7",
    headers=[("Host", "orders.example.com")],
    session="s",
  )
  send_http2("GET", "orders.example.com", "other")
  let answered = "{ \"mock\": \"orders\", \"method\": \"GET\", \"path\": \"/orders/7\" }"
  let versions = h.engine.unmatched(session=Some("s")).entries.map(entry => {
    entry.request.version
  })
  inspect(
    [
      h.verdicts(Some("s"), ["\"exactly\": 2"], filter=answered),
      h.listed(Some("s"), query="{ \"filter\": { \"method\": \"GET\" } }"),
      "unmatched: \{versions.join(", ")}",
    ].join("\n"),
    content=(
      #|"exactly": 2 -> {"ok":true,"count":2,"evicted":0,"reason":null}
      #|GET /orders/7 (s)
      #|GET /orders/7 (s)
      #|GET /orders/7 (s)
      #|more: false, evicted: 0
      #|unmatched: HTTP/2, HTTP/2
    ),
  )
  json_inspect(h.unmatched(Some("s")), content={
    "entries": [
      {
        "request": "POST /orders/7",
        "host": "orders.example.com",
        "mock": "orders",
        "stub": Json::null(),
        "nearMiss": {
          "stub": "get-order",
          "stubSource": "file",
          "failed": [
            { "condition": "method", "expected": "GET", "actual": ["POST"] },
          ],
        },
        "status": 404,
      },
      {
        "request": "GET /orders/7",
        "host": "nowhere.example.com",
        "mock": Json::null(),
        "stub": Json::null(),
        "nearMiss": Json::null(),
        "status": 404,
      },
    ],
    "more": false,
    "evicted": 0,
  })
}
