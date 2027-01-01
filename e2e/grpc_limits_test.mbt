// Seam 2 tests of the decoder's bounds, beside spec E's denial-of-service
// cases: a hostile message cannot make smock print more JSON than
// `--body-limit`, or print more JSON values than a message of its size may.
// A message whose decoded JSON passes the limit, or holds more values than
// its size allows, gets RESOURCE_EXHAUSTED as soon as it does. None is
// journaled; each counts as rejected traffic. The hostile messages are
// written here, record by record, as no encoder writes them; the sets are
// protoc's (scripts/gen-protobuf-fixtures.sh).

///|
/// `count` copies of `record`, joined.
fn copies(record : Bytes, count : Int32) -> Bytes {
  let out = @buffer.Buffer(size_hint=record.length() * count)
  for _ in 0..<count {
    out.write_bytesview(record)
  }
  out.to_bytes()
}

///|
/// The most process `pid`'s resident set has been, in bytes: VmHWM of
/// /proc/<pid>/status, in KiB.
async fn peak_resident_set(pid : Int32) -> Double {
  for line in @fs.read_file("/proc/\{pid}/status").text().split("\n") {
    if line.strip_prefix("VmHWM:") is Some(rest) &&
      rest.trim().strip_suffix(" kB") is Some(kib) {
      return @string.parse_double(kib.trim()) * 1024.0
    }
  }
  fail("no VmHWM in /proc/\{pid}/status")
}

///|
/// A reply as the tests show it: `:status`, `grpc-status` and
/// `grpc-message`, the DATA frames it had, and how it ended.
fn limits_reply(reply : GrpcReply) -> String {
  let fields = match reply.trailers {
    Some(trailers) => [..reply.head, ..trailers]
    None => reply.head
  }
  let shown = fields
    .filter(field => field.0 is (":status" | "grpc-status" | "grpc-message"))
    .map(field => "\{field.0}: \{field.1}")
  "\{shown.join(", ")}, \{reply.data.length()} DATA (\{reply.ended})"
}

///|
/// The targets of the Journal's entries, in order, joined by spaces, or
/// `none`.
async fn journaled_targets(smock : Smock) -> String {
  let (_, journal) = smock.journal()
  guard journal is Object({ "entries": Array(entries), .. }) else {
    fail("no entries: \{journal.stringify()}")
  }
  let targets = []
  for entry in entries {
    guard entry
      is Object({ "request": Object({ "target": String(target), .. }), .. }) else {
      fail("no target: \{entry.stringify()}")
    }
    targets.push(target)
  }
  if targets.is_empty() {
    "none"
  } else {
    targets.join(" ")
  }
}

///|
/// The Mock `shelf`, the Default Mock, with collections.proto's set, a
/// gRPC Stub on Fill that answers any message, and an HTTP Stub that takes
/// uploads.
let limits_shelf : String =
  #|mocks:
  #|  - name: shelf
  #|    default: true
  #|    grpc: { descriptorSet: collections.binpb }
  #|stubs:
  #|  - id: fill
  #|    mock: shelf
  #|    request: { path: /collections.Shelf/Fill }
  #|    response: { json: {} }
  #|  - id: upload
  #|    mock: shelf
  #|    request: { method: POST, path: /upload }
  #|    response: { status: 200 }

///|
/// The default `--body-limit`, 10 MiB.
let default_body_limit : Int32 = 10485760

///|
async test "the ticket's example: a message of 10 MiB of empty Items, whose JSON would pass --body-limit, gets RESOURCE_EXHAUSTED at once, is not journaled, and counts as rejected traffic; it costs smock no more memory than an HTTP/2 upload of 10 MiB and its JSON" {
  with_collections_set(limits_shelf, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      // First an HTTP/2 upload of as many octets as --body-limit lets
      // through, the most an HTTP request's body holds.
      let upload = client.send(
        "POST",
        "/upload",
        authority="localhost",
        headers=[],
        body=copies(b"a", default_body_limit),
      )
      guard client.response(upload).status == 200 else {
        fail("the upload failed")
      }
      let uploaded = peak_resident_set(smock.pid)
      // As many empty Items, field 10, of 2 octets each, as fit in
      // --body-limit with the prefix. Each prints
      // `{"name":"","sizes":[],"stock":{}}`, 16 times its size, so the
      // JSON would be 160 MiB.
      let body = framed(copies(b"\x52\x00", (default_body_limit - 5) / 2))
      // No document gives the answer a time ("at the end, as soon as it
      // shows", docs/grpc/unmatched-and-refused-calls.md, Protocol checks
      // and limits), and the peak RSS shows that smock never built the
      // 160 MiB of JSON.
      let reply = client.call("/collections.Shelf/Fill", body~)
      let called = peak_resident_set(smock.pid)
      inspect(
        [
          limits_reply(reply),
          "peak RSS within the upload's, plus --body-limit for the JSON: \{called <= uploaded + default_body_limit.to_double()}",
          "journaled: \{journaled_targets(smock)}",
          smock.metric("smock_requests_total"),
        ].join("\n"),
        content=(
          #|:status: 200, grpc-status: 8, grpc-message: the decoded request message is over the body limit, 0 DATA (end)
          #|peak RSS within the upload's, plus --body-limit for the JSON: true
          #|journaled: /upload
          #|smock_requests_total{mock="shelf",stub="upload"} 1
          #|smock_requests_total{mock="",stub=""} 1
        ),
      )
    })
  })
}

///|
/// Runs `f` with a definitions directory holding `limits.yaml`: the Mock
/// `burrows`, with limits.proto's set, and a gRPC Stub on Dig that answers
/// any message; and the Mock `shelf` of `limits_shelf`, with
/// collections.proto's set.
async fn with_burrows(f : async (String) -> Unit) -> Unit {
  let yaml =
    #|mocks:
    #|  - name: burrows
    #|    hosts: [burrows.svc]
    #|    grpc: { descriptorSet: limits.binpb }
    #|stubs:
    #|  - id: dig
    #|    mock: burrows
    #|    request: { path: /limits.Burrows/Dig }
    #|    response: { json: {} }
  with_collections_set(limits_shelf, dir => {
    write_bytes(dir, "limits.yaml", @utf8.encode(yaml))
    write_bytes(
      dir,
      "files/limits.binpb",
      @fs.read_file("\{limits_dir}/limits.binpb").binary(),
    )
    f(dir)
  })
}

///|
/// A length-delimited record of field `field` that holds `value`: its tag,
/// then its length as a varint.
fn length_delimited(field : Int32, value : Bytes) -> Bytes {
  let out = @buffer.Buffer(size_hint=value.length() + 10)
  out.write_byte(((field << 3) | 2).to_byte())
  let mut length = value.length()
  while length >= 0x80 {
    out.write_byte(((length & 0x7F) | 0x80).to_byte())
    length = length >> 7
  }
  out.write_byte(length.to_byte())
  out.write_bytesview(value)
  out.to_bytes()
}

///|
async test "strings whose JSON passes --body-limit get RESOURCE_EXHAUSTED and cost smock no more than an HTTP/2 upload of 10 MiB and its JSON: a proto2 string and a proto2 map key that are not UTF-8, which print U+FFFD, 3 octets, for each bad octet, and a proto3 string of control characters, which print 6 each" {
  with_burrows(dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let upload = client.send(
        "POST",
        "/upload",
        authority="localhost",
        headers=[],
        body=copies(b"a", default_body_limit),
      )
      guard client.response(upload).status == 200 else {
        fail("the upload failed")
      }
      let uploaded = peak_resident_set(smock.pid)
      // Octets that fit in --body-limit with the prefix and a record's
      // tags and lengths.
      let octets = default_body_limit - 64
      let bad = copies(b"\xff", octets)
      let calls = [
        (
          "a proto2 string",
          "burrows.svc",
          "/limits.Burrows/Dig",
          length_delimited(1, bad),
        ),
        (
          "a proto2 map key",
          "burrows.svc",
          "/limits.Burrows/Dig",
          length_delimited(4, length_delimited(1, bad)),
        ),
        (
          "a proto3 string",
          "localhost",
          "/collections.Shelf/Fill",
          length_delimited(8, copies(b"\x01", octets)),
        ),
      ]
      let out = []
      for call in calls {
        let (what, authority, path, message) = call
        let reply = client.call(path, authority~, body=framed(message))
        out.push("\{what}: \{limits_reply(reply)}")
      }
      let called = peak_resident_set(smock.pid)
      out.push(
        "peak RSS within the upload's, plus --body-limit for the JSON: \{called <= uploaded + default_body_limit.to_double()}",
      )
      out.push("journaled: \{journaled_targets(smock)}")
      inspect(
        out.join("\n"),
        content=(
          #|a proto2 string: :status: 200, grpc-status: 8, grpc-message: the decoded request message is over the body limit, 0 DATA (end)
          #|a proto2 map key: :status: 200, grpc-status: 8, grpc-message: the decoded request message is over the body limit, 0 DATA (end)
          #|a proto3 string: :status: 200, grpc-status: 8, grpc-message: the decoded request message is over the body limit, 0 DATA (end)
          #|peak RSS within the upload's, plus --body-limit for the JSON: true
          #|journaled: /upload
        ),
      )
    })
  })
}

///|
async test "the JSON's limit is --body-limit, on every path that decodes a message: with --body-limit 64, a message whose JSON passes it gets RESOURCE_EXHAUSTED, an empty one and a health Check included, and a Check whose JSON fits is answered" {
  let yaml =
    #|mocks:
    #|  - name: shelf
    #|    grpc: { descriptorSet: collections.binpb, health: true }
    #|stubs:
    #|  - id: fill
    #|    mock: shelf
    #|    request: { path: /collections.Shelf/Fill }
    #|    response: { json: {} }
  with_collections_set(yaml, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0", "--body-limit", "64"], smock => {
      let client = smock.h2c()
      defer client.close()
      let fill = "/collections.Shelf/Fill"
      let check = "/grpc.health.v1.Health/Check"
      let calls : Array[(String, String, Bytes)] = [
        // `{"numbers":[],...,"items":[]}` takes 105 octets with every list
        // empty, so a Fill passes 64 whatever it sends.
        ("an empty Fill", fill, b""),
        // `{"service":"..."}`: 40 letters print 54 octets, and 10 control
        // characters 74, 6 each, from a message of 12.
        (
          "a Check whose JSON fits",
          check,
          length_delimited(1, copies(b"a", 40)),
        ),
        (
          "a Check whose JSON passes it",
          check,
          length_delimited(1, copies(b"\x01", 10)),
        ),
      ]
      let out = []
      for call in calls {
        let (what, path, message) = call
        let reply = client.call(path, body=framed(message))
        out.push("\{what}: \{limits_reply(reply)}")
      }
      inspect(
        out.join("\n"),
        content=(
          #|an empty Fill: :status: 200, grpc-status: 8, grpc-message: the decoded request message is over the body limit, 0 DATA (end)
          #|a Check whose JSON fits: :status: 200, grpc-status: 5, grpc-message: unknown service, 0 DATA (end)
          #|a Check whose JSON passes it: :status: 200, grpc-status: 8, grpc-message: the decoded request message is over the body limit, 0 DATA (end)
        ),
      )
    })
  })
}

///|
/// Runs `f` with a definitions directory holding `tables.yaml`: the Mock
/// `tables`, the Default Mock, with wide.proto's set, and a gRPC Stub on
/// Load that answers any message.
async fn with_wide(f : async (String) -> Unit) -> Unit {
  let yaml =
    #|mocks:
    #|  - name: tables
    #|    default: true
    #|    grpc: { descriptorSet: wide.binpb }
    #|stubs:
    #|  - id: load
    #|    mock: tables
    #|    request: { path: /wide.Tables/Load }
    #|    response: { json: {} }
  with_definitions([("tables.yaml", yaml)], dir => {
    @fs.mkdir("\{dir}/files")
    write_bytes(
      dir,
      "files/wide.binpb",
      @fs.read_file("\{limits_dir}/wide.binpb").binary(),
    )
    f(dir)
  })
}

///|
async test "9,500 empty Rows: a message of 19,000 octets whose JSON would hold 579,503 values gets RESOURCE_EXHAUSTED as soon as it passes the 108,768 that its size allows, and costs smock less than 6 MiB" {
  with_wide(dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let load = "/wide.Tables/Load"
      // A small call first, so that what smock allocates for its first
      // call does not count.
      let small = client.call(load, body=framed(b""))
      let before = peak_resident_set(smock.pid)
      let reply = client.call(load, body=framed(copies(b"\x0a\x00", 9500)))
      let after = peak_resident_set(smock.pid)
      inspect(
        [
          "an empty Table: \{limits_reply(small)}",
          "9,500 empty Rows: \{limits_reply(reply)}",
          "peak RSS up by less than 6 MiB: \{after - before < 6.0 * 1048576.0}",
          "journaled: \{journaled_targets(smock)}",
        ].join("\n"),
        content=(
          #|an empty Table: :status: 200, grpc-status: 0, 1 DATA (end)
          #|9,500 empty Rows: :status: 200, grpc-status: 8, grpc-message: the decoded request message holds more than 108768 values, the most for a message of 19000 octets, 0 DATA (end)
          #|peak RSS up by less than 6 MiB: true
          #|journaled: /wide.Tables/Load
        ),
      )
    })
  })
}
