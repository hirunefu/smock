// Seam 2 tests of a Mock's built-in reflection service, gRPC's
// `grpc.reflection.v1` and `v1alpha`, over h2c and h2: every request kind
// gets its reply from the Mock's set, each file without its source info,
// a name the set lacks gets the reflection error NOT_FOUND, the health
// service is described from the descriptor smock embeds unless the set
// defines it, and each call answers one request, as soon as its message is
// whole, then RST_STREAM NO_ERROR while the client still sends. Reflection
// answers are not journaled, and count in the request metrics under their
// Mock with `stub=""`. The requests and replies are protoc-encoded fixtures
// of gRPC's reflection.proto (scripts/gen-protobuf-fixtures.sh); a reply
// that carries files is filled with protoc's sets of one file each.

///|
/// The path of reflection's one method, in version `version`, `v1` or
/// `v1alpha`.
fn reflection_path(version : String) -> String {
  "/grpc.reflection.\{version}.ServerReflection/ServerReflectionInfo"
}

///|
/// The octets of the protoc-encoded fixture `path`, under
/// fixtures/protobuf/.
async fn protobuf_fixture(path : String) -> Bytes {
  @fs.read_file("fixtures/protobuf/\{path}").binary()
}

///|
/// The octets of the protoc-encoded reflection message `name`, under
/// fixtures/protobuf/reflection/.
async fn reflection_fixture(name : String) -> Bytes {
  protobuf_fixture("reflection/\{name}.binpb")
}

///|
/// `n` as a varint, 7 bits to an octet, least significant first.
fn varint_octets(n : Int32) -> Bytes {
  let out = @buffer.Buffer()
  let mut rest = n
  while rest >= 0x80 {
    out.write_byte(((rest & 0x7f) | 0x80).to_byte())
    rest = rest >> 7
  }
  out.write_byte(rest.to_byte())
  out.to_bytes()
}

///|
/// `reply`, a reply whose last field is an empty `file_descriptor_response`,
/// its tag and a length of 0, as protoc encodes `file_descriptor_response
/// {}`, with `files` in it instead: the octets of a FileDescriptorResponse,
/// which are those of a FileDescriptorSet with the same files, in the same
/// order, as each is field 1 of its message.
fn with_files(reply : Bytes, files : Bytes) -> Bytes {
  let n = reply.length()
  guard n >= 2 && reply[n - 2] == b'\x22' && reply[n - 1] == b'\x00' else {
    abort("the reply does not end with an empty file_descriptor_response")
  }
  reply[:n - 2].to_owned() + b"\x22" + varint_octets(files.length()) + files
}

///|
/// The files that a reply about `annotated.proto` carries: the file, then
/// protobuf's descriptor.proto, which it imports, each without its source
/// info, as protoc builds a set of each alone.
async fn annotated_files() -> Bytes {
  protobuf_fixture("annotated/annotated-file.binpb") +
  protobuf_fixture("annotated/descriptor-file.binpb")
}

///|
/// The requests of `reflection_mocks`' Mock, each with the reply it gets:
/// the name of the request's fixture, or `nothing` for a message of zero
/// octets, which asks nothing, and the reply's octets.
async fn reflection_exchanges() -> Array[(String, Bytes)] {
  let annotated = annotated_files()
  let health = protobuf_fixture("health/health.binpb")
  let out = []
  for
    exchange in [
      ("list", b""),
      ("by-filename", annotated),
      ("by-symbol", annotated),
      ("by-extension", annotated),
      ("extension-numbers", b""),
      ("health-symbol", health),
      ("health-filename", health),
      ("missing-file", b""),
      ("missing-symbol", b""),
      ("missing-extension", b""),
      ("missing-type", b""),
    ] {
    let (name, files) = exchange
    let reply = reflection_fixture("\{name}-reply")
    out.push(
      (name, if files.length() > 0 { with_files(reply, files) } else { reply }),
    )
  }
  out.push(("nothing", reflection_fixture("nothing-reply")))
  out
}

///|
/// The octets of the request `name`, as `reflection_exchanges` names it.
async fn reflection_request(name : String) -> Bytes {
  if name == "nothing" {
    b""
  } else {
    reflection_fixture(name)
  }
}

///|
/// A Mock at `reflected.svc` whose set holds annotated.proto, with custom
/// options and source info, and protobuf's descriptor.proto, with
/// reflection and health on; `quiet`, with the same set and reflection off.
let reflection_mocks : String =
  #|mocks:
  #|  - name: accounts
  #|    hosts: [reflected.svc]
  #|    grpc: { descriptorSet: annotated.binpb, reflection: true, health: true }
  #|  - name: quiet
  #|    hosts: [quiet.svc]
  #|    grpc: { descriptorSet: annotated.binpb }

///|
/// Runs `f` with a definitions directory holding `files` and the bodies
/// `bodies`, each a fixture under fixtures/protobuf/ copied to its name in
/// the body-file subdirectory.
async fn with_sets(
  files : Array[(String, String)],
  bodies : Array[(String, String)],
  f : async (String) -> Unit,
) -> Unit {
  with_definitions(files, dir => {
    @fs.mkdir("\{dir}/files")
    for body in bodies {
      write_bytes(dir, "files/\{body.0}", protobuf_fixture(body.1))
    }
    f(dir)
  })
}

///|
async test "reflection: each request kind, v1 and v1alpha alike, gets one reply from the Mock's set, files without their source info and with their custom options, a name the set lacks NOT_FOUND, and none is journaled, each counted under the Mock with stub=\"\"" {
  with_sets(
    [("mocks.yaml", reflection_mocks)],
    [("annotated.binpb", "annotated/annotated.binpb")],
    dir => {
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        let client = smock.h2c()
        defer client.close()
        let out = []
        for version in ["v1", "v1alpha"] {
          for exchange in reflection_exchanges() {
            let (name, expected) = exchange
            let reply = client.call(
              reflection_path(version),
              authority="reflected.svc",
              body=framed(reflection_request(name)),
            )
            out.push(
              "\{version} \{name}: \{reply.data == [framed(expected)]}, \{reply.outline()}",
            )
          }
        }
        // docs/http2.md, What a Stub sees: "Without `:authority`, the `host`
        // field gives the Host." A reply gives it in `valid_host`
        // (docs/grpc/services-and-connections.md, Reflection).
        let stream = client.send(
          "POST",
          reflection_path("v1"),
          headers=[
            ("host", "reflected.svc"),
            ("content-type", "application/grpc"),
            ("te", "trailers"),
          ],
          body=framed(reflection_fixture("list")),
        )
        let by_host = client.reply(stream)
        out.push(
          "v1 list, its Host in the host field: \{by_host.data == [framed(reflection_fixture("list-reply"))]}, \{by_host.outline()}",
        )
        out.push(calls_journaled(smock))
        out.push(smock.metric("smock_requests_total"))
        out.push(smock.metric("smock_unmatched_requests_total"))
        inspect(
          out.join("\n"),
          content=(
            #|v1 list: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 by-filename: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 by-symbol: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 by-extension: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 extension-numbers: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 health-symbol: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 health-filename: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 missing-file: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 missing-symbol: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 missing-extension: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 missing-type: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 nothing: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha list: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha by-filename: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha by-symbol: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha by-extension: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha extension-numbers: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha health-symbol: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha health-filename: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha missing-file: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha missing-symbol: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha missing-extension: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha missing-type: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha nothing: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1 list, its Host in the host field: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|
            #|smock_requests_total{mock="accounts",stub=""} 25
            #|
          ),
        )
      })
    },
  )
}

///|
async test "reflection: a request on a stream the client keeps open is answered once its message is whole, then RST_STREAM NO_ERROR, and a second request on that stream gets nothing; two requests in one frame get one reply" {
  with_sets(
    [("mocks.yaml", reflection_mocks)],
    [("annotated.binpb", "annotated/annotated.binpb")],
    dir => {
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        let start = @async.now()
        let list = framed(reflection_fixture("list"))
        let by_symbol = framed(reflection_fixture("by-symbol"))
        let out = [raw.acknowledge_settings()]
        // The request's message in two DATA frames: its prefix and one
        // octet, then the rest.
        raw.send([
          headers_frame(
            1,
            raw.block(call_fields(reflection_path("v1"), "reflected.svc")),
            end_stream=false,
          ),
          Data(
            stream_id=1,
            data=list[:6].to_owned(),
            end_stream=false,
            padding=0,
          ),
          Ping(payload=b"\x00\x00\x00\x00\x00\x00\x00\x01", ack=false),
        ])
        out.push("v1, its message not whole yet:")
        out.push(raw.frames_until_ping_ack())
        raw.send([
          Data(
            stream_id=1,
            data=list[6:].to_owned(),
            end_stream=false,
            padding=0,
          ),
        ])
        let data : Map[Int32, Array[Bytes]] = Map([])
        let collect = (frame : @http2.Frame) => {
          if frame is Data(stream_id~, data=octets, ..) {
            match data.get(stream_id) {
              Some(list) => list.push(octets)
              None => data[stream_id] = [octets]
            }
          }
        }
        out.push("v1, its message whole:")
        out.append(
          raw.frames_until(start, frame => {
            collect(frame)
            frame is RstStream(stream_id=1, ..)
          }).shown,
        )
        // A second request on the stream, which smock has reset, and two
        // requests in one frame on a stream to v1alpha.
        raw.send([
          Data(stream_id=1, data=by_symbol, end_stream=true, padding=0),
          headers_frame(
            3,
            raw.block(call_fields(reflection_path("v1alpha"), "reflected.svc")),
            end_stream=false,
          ),
          Data(stream_id=3, data=by_symbol + list, end_stream=false, padding=0),
        ])
        out.push("a second request on stream 1, then two in one frame on 3:")
        out.append(
          raw.frames_until(start, frame => {
            collect(frame)
            frame is RstStream(stream_id=3, ..)
          }).shown,
        )
        raw.send([Ping(payload=b"\x00\x00\x00\x00\x00\x00\x00\x02", ack=false)])
        out.push("nothing more:")
        out.push(raw.frames_until_ping_ack())
        out.push(
          "stream 1 got the list: \{data.get(1) == Some([framed(reflection_fixture("list-reply"))])}",
        )
        out.push(
          "stream 3 got the symbol's file: \{data.get(3) == Some([framed(with_files(reflection_fixture("by-symbol-reply"), annotated_files()))])}",
        )
        out.push(calls_journaled(smock))
        out.push(smock.metric("smock_requests_total"))
        inspect(
          out.join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|v1, its message not whole yet:
            #|SETTINGS ACK
            #|v1, its message whole:
            #|HEADERS 1 END_HEADERS [:status: 200, content-type: application/grpc, date: <now>]
            #|DATA 1 74 octets
            #|HEADERS 1 END_STREAM END_HEADERS [grpc-status: 0]
            #|RST_STREAM 1 NO_ERROR
            #|a second request on stream 1, then two in one frame on 3:
            #|HEADERS 3 END_HEADERS [:status: 200, content-type: application/grpc, date: <now>]
            #|DATA 3 14457 octets
            #|HEADERS 3 END_STREAM END_HEADERS [grpc-status: 0]
            #|RST_STREAM 3 NO_ERROR
            #|nothing more:
            #|
            #|stream 1 got the list: true
            #|stream 3 got the symbol's file: true
            #|
            #|smock_requests_total{mock="accounts",stub=""} 2
          ),
        )
      })
    },
  )
}

///|
/// docs/grpc/services-and-connections.md, One request per call: "When the
/// first message has arrived, smock looks the call up again, so a call that
/// a reload has left without the service gets the answer its HEADERS would
/// get at that time". That is the answer to a method the set lacks,
/// `unknown method`, then RST_STREAM NO_ERROR while the client still sends,
/// and the Journal records it with an empty body whose size counts the
/// octets that had arrived (docs/grpc/unmatched-and-refused-calls.md, Calls
/// answered from their HEADERS).
async test "reflection: a reload that turns reflection off between a call's HEADERS and its first message gives the call the answer its HEADERS would get then" {
  with_sets(
    [("mocks.yaml", reflection_mocks)],
    [("annotated.binpb", "annotated/annotated.binpb")],
    dir => {
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        let out = [raw.acknowledge_settings()]
        // The answer to the PING says that smock has read the HEADERS.
        raw.send([
          headers_frame(
            1,
            raw.block(call_fields(reflection_path("v1"), "reflected.svc")),
            end_stream=false,
          ),
          Ping(payload=b"\x00\x00\x00\x00\x00\x00\x00\x01", ack=false),
        ])
        out.push("its HEADERS, with reflection on:")
        out.push(raw.frames_until_ping_ack())
        let before = smock.status()
        write(
          dir,
          "mocks.yaml",
          reflection_mocks.replace(old="reflection: true, ", new=""),
        )
        let _ = smock.swapped(before)
        raw.send([
          Data(
            stream_id=1,
            data=framed(reflection_fixture("list")),
            end_stream=false,
            padding=0,
          ),
        ])
        out.push("its message, with reflection off:")
        out.append(
          raw.frames_until(@async.now(), frame => {
            frame is RstStream(stream_id=1, ..)
          }).shown,
        )
        out.push(calls_journaled(smock))
        out.push(smock.metric("smock_requests_total"))
        out.push(smock.metric("smock_unmatched_requests_total"))
        inspect(
          out.join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|its HEADERS, with reflection on:
            #|SETTINGS ACK
            #|its message, with reflection off:
            #|HEADERS 1 END_STREAM END_HEADERS [:status: 200, content-type: application/grpc, grpc-status: 12, grpc-message: unknown method, date: <now>]
            #|RST_STREAM 1 NO_ERROR
            #|"accounts" /grpc.reflection.v1.ServerReflection/ServerReflectionInfo ""/8 200 "UNIMPLEMENTED" near miss null
            #|smock_requests_total{mock="accounts",stub=""} 1
            #|smock_unmatched_requests_total{mock="accounts"} 1
          ),
        )
      })
    },
  )
}

///|
/// On `raw`, opened with `settings` false to a smock that serves
/// `reflection_mocks`: calls reflection on stream 1 for the list of
/// services, with a window of 50 octets for each stream, less than the 74
/// of the framed reply, and leaves the request open. Once those 50 have
/// come, sends `frames`, which widen the window, and reads until `stop`
/// holds for a frame. Returns the frames that came, one per line, with
/// `label` where `frames` were sent, then whether their DATA is the list.
async fn list_past_window(
  raw : RawH2,
  label : String,
  frames : Array[@http2.Frame],
  stop : (@http2.Frame) -> Bool,
) -> Array[String] {
  let start = @async.now()
  raw.send([
    Settings(params=[(@http2.settings_initial_window_size, 50)], ack=false),
    headers_frame(
      1,
      raw.block(call_fields(reflection_path("v1"), "reflected.svc")),
      end_stream=false,
    ),
    Data(
      stream_id=1,
      data=framed(reflection_fixture("list")),
      end_stream=false,
      padding=0,
    ),
  ])
  let data = @buffer.Buffer()
  let collect = (frame : @http2.Frame) => {
    if frame is Data(stream_id=1, data=octets, ..) {
      data.write_bytesview(octets)
    }
  }
  let out = raw.frames_until(start, frame => {
      collect(frame)
      data.length() >= 50
    }).shown
  out.push(label)
  raw.send(frames)
  out.append(
    raw.frames_until(start, frame => {
      collect(frame)
      stop(frame)
    }).shown,
  )
  out.push(
    "the list: \{data.to_bytes() == framed(reflection_fixture("list-reply"))}",
  )
  out
}

///|
async test "reflection: a reply larger than the stream's window, to a request on a stream the client keeps open, is sent as the client widens it, then its trailers, then RST_STREAM NO_ERROR, and is counted, not journaled" {
  // Sources: docs/grpc/services-and-connections.md, "One request per call":
  // smock "sends one response message and the OK trailers, then RST_STREAM
  // `NO_ERROR` if the client is still sending"; docs/http2.md, "Streams that
  // wait": it "sends what the windows allow", "and sends more each time the
  // client widens a window"; the first, "In the Journal and the metrics":
  // reflection answers "are not recorded in the Journal", and the metrics
  // count each "under its Mock with `stub=""`".
  with_sets(
    [("mocks.yaml", reflection_mocks)],
    [("annotated.binpb", "annotated/annotated.binpb")],
    dir => {
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        let raw = smock.raw_h2(settings=false)
        defer raw.close()
        let out = list_past_window(
          raw,
          "the stream's window widened by 1000:",
          [WindowUpdate(stream_id=1, increment=1000)],
          frame => frame is RstStream(stream_id=1, ..),
        )
        // The answer counts once it has gone out, so the client may have it
        // before the metrics do.
        let counted = wait_for(patience_ms, () => {
          let lines = smock.metric("smock_requests_total")
          if lines == "" {
            None
          } else {
            Some(lines)
          }
        })
        out.push(counted.unwrap_or("not counted"))
        let journaled = calls_journaled(smock)
        out.push(
          if journaled == "" {
            "(nothing journaled)"
          } else {
            journaled
          },
        )
        inspect(
          out.join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, content-type: application/grpc, date: <now>]
            #|DATA 1 50 octets
            #|the stream's window widened by 1000:
            #|DATA 1 24 octets
            #|HEADERS 1 END_STREAM END_HEADERS [grpc-status: 0]
            #|RST_STREAM 1 NO_ERROR
            #|the list: true
            #|smock_requests_total{mock="accounts",stub=""} 1
            #|(nothing journaled)
          ),
        )
      })
    },
  )
}

///|
async test "reflection: a reply larger than the stream's window, to a request that the client ends while the reply waits, is sent as the client widens it, then its trailers, and no RST_STREAM" {
  // Sources: docs/grpc/services-and-connections.md, "One request per call":
  // smock "sends one response message and the OK trailers, then RST_STREAM
  // `NO_ERROR` if the client is still sending", which this one no longer is
  // when the trailers go out. RFC 9113, section 8.1: with that RST_STREAM, a
  // server may "request that the client abort transmission of a request",
  // and nothing of this one is left to send.
  with_sets(
    [("mocks.yaml", reflection_mocks)],
    [("annotated.binpb", "annotated/annotated.binpb")],
    dir => {
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        let raw = smock.raw_h2(settings=false)
        defer raw.close()
        // smock takes the frames of one write in order, so it has read the
        // end of the request when it sends the rest of the reply.
        let out = list_past_window(
          raw,
          "the request ended, then the stream's window widened by 1000:",
          [
            Data(stream_id=1, data=b"", end_stream=true, padding=0),
            WindowUpdate(stream_id=1, increment=1000),
          ],
          frame => frame is Headers(stream_id=1, end_stream=true, ..),
        )
        // An RST_STREAM would follow the trailers at once, so it would come
        // before the answer to a PING sent once they are here.
        raw.send([Ping(payload=b"\x00\x00\x00\x00\x00\x00\x00\x01", ack=false)])
        let after = raw.frames_until_ping_ack()
        out.push(
          "after the trailers: \{if after == "" { "nothing" } else { after }}",
        )
        inspect(
          out.join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, content-type: application/grpc, date: <now>]
            #|DATA 1 50 octets
            #|the request ended, then the stream's window widened by 1000:
            #|DATA 1 24 octets
            #|HEADERS 1 END_STREAM END_HEADERS [grpc-status: 0]
            #|the list: true
            #|after the trailers: nothing
          ),
        )
      })
    },
  )
}

///|
async test "reflection: the health service is described from the descriptor smock embeds, or from the Mock's set when it defines grpc.health.v1, and a Mock without a set lists health alone" {
  let yaml =
    #|mocks:
    #|  - name: probed
    #|    hosts: [reflected.svc]
    #|    grpc: { descriptorSet: health-proto.binpb, reflection: true, health: true }
  with_sets(
    [("mocks.yaml", yaml)],
    [("health-proto.binpb", "reflection/health-proto.binpb")],
    dir => {
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        let client = smock.h2c()
        defer client.close()
        let out = []
        for
          exchange in [
            ("list", reflection_fixture("list-health-reply")),
            (
              "health-symbol",
              with_files(
                reflection_fixture("health-symbol-reply"),
                reflection_fixture("health-proto"),
              ),
            ),
            (
              "health-filename",
              reflection_fixture("health-filename-missing-reply"),
            ),
          ] {
          let (name, expected) = exchange
          let reply = client.call(
            reflection_path("v1"),
            authority="reflected.svc",
            body=framed(reflection_fixture(name)),
          )
          out.push(
            "the set's health.proto, \{name}: \{reply.data == [framed(expected)]}",
          )
        }
        inspect(
          out.join("\n"),
          content=(
            #|the set's health.proto, list: true
            #|the set's health.proto, health-symbol: true
            #|the set's health.proto, health-filename: true
          ),
        )
      })
    },
  )
  let yaml =
    #|mocks:
    #|  - name: probed
    #|    hosts: [reflected.svc]
    #|    grpc: { reflection: true, health: true }
  with_sets([("mocks.yaml", yaml)], [], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let out = []
      for
        exchange in [
          ("list", reflection_fixture("list-health-reply")),
          (
            "health-symbol",
            with_files(
              reflection_fixture("health-symbol-reply"),
              protobuf_fixture("health/health.binpb"),
            ),
          ),
        ] {
        let (name, expected) = exchange
        let reply = client.call(
          reflection_path("v1"),
          authority="reflected.svc",
          body=framed(reflection_fixture(name)),
        )
        out.push("no set, \{name}: \{reply.data == [framed(expected)]}")
      }
      out.push(smock.metric("smock_requests_total"))
      inspect(
        out.join("\n"),
        content=(
          #|no set, list: true
          #|no set, health-symbol: true
          #|smock_requests_total{mock="probed",stub=""} 2
        ),
      )
    })
  })
}

///|
/// docs/grpc/services-and-connections.md, Reflection: `list_services` gives
/// "The services of every file of the set, in the order of the set, then
/// `grpc.health.v1.Health` when health is on and the set does not define
/// it."
async test "reflection: a Mock that does not turn health on lists the services of its set alone" {
  let yaml =
    #|mocks:
    #|  - name: accounts
    #|    hosts: [reflected.svc]
    #|    grpc: { descriptorSet: annotated.binpb, reflection: true }
  with_sets(
    [("mocks.yaml", yaml)],
    [("annotated.binpb", "annotated/annotated.binpb")],
    dir => {
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        let client = smock.h2c()
        defer client.close()
        let reply = client.call(
          reflection_path("v1"),
          authority="reflected.svc",
          body=framed(reflection_fixture("list")),
        )
        let expected = framed(reflection_fixture("list-without-health-reply"))
        inspect(
          "\{reply.data == [expected]}, \{reply.outline()}",
          content="true, :status: 200, grpc-status: 0, 1 DATA (end)",
        )
      })
    },
  )
}

///|
async test "reflection: a Mock that does not turn reflection on has no reflection service, and gRPC's protocol checks come first, so a request with no message, cut short, or that does not decode is refused as any call is" {
  with_sets(
    [("mocks.yaml", reflection_mocks)],
    [("annotated.binpb", "annotated/annotated.binpb")],
    dir => {
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        let client = smock.h2c()
        defer client.close()
        let out = []
        let off = client.call(
          reflection_path("v1"),
          authority="quiet.svc",
          body=framed(reflection_fixture("list")),
        )
        out.push("reflection off: \{off.outline()}")
        // With reflection on, a call to another path that names no method of
        // the set stays a call to an unknown method
        // (docs/grpc/unmatched-and-refused-calls.md, Calls answered from
        // their HEADERS).
        let elsewhere = client.call(
          "/annotated.Accounts/Missing",
          authority="reflected.svc",
          body=framed(reflection_fixture("list")),
        )
        out.push("a method the set lacks: \{elsewhere.outline()}")
        let list = framed(reflection_fixture("list"))
        for
          call in [
            ("no message", b""),
            ("a message cut short", list[:list.length() - 1].to_owned()),
            ("a prefix cut short", b"\x00\x00"),
            // `list_services`, field 7, a string that is not UTF-8.
            ("a string that is not UTF-8", framed(b"\x3a\x01\xff")),
            // `file_by_filename`, field 3, with wire type 7, which protobuf
            // does not define (docs/grpc/unmatched-and-refused-calls.md,
            // Protocol checks and limits). A field that comes with another
            // defined wire type than its type's is skipped instead, as
            // protobuf's parsers skip it.
            ("wire type 7", framed(b"\x1f")),
          ] {
          let (what, body) = call
          let reply = client.call(
            reflection_path("v1"),
            authority="reflected.svc",
            body~,
          )
          out.push("\{what}: \{reply.outline()}")
        }
        out.push(calls_journaled(smock))
        out.push(smock.metric("smock_requests_total"))
        out.push(smock.metric("smock_unmatched_requests_total"))
        inspect(
          out.join("\n"),
          content=(
            #|reflection off: :status: 200, grpc-status: 12, grpc-message: unknown method, 0 DATA (end)
            #|a method the set lacks: :status: 200, grpc-status: 12, grpc-message: unknown method, 0 DATA (end)
            #|no message: :status: 200, grpc-status: 12, grpc-message: the request has no message, 0 DATA (end)
            #|a message cut short: :status: 200, grpc-status: 13, grpc-message: the request ends inside a message, 0 DATA (end)
            #|a prefix cut short: :status: 200, grpc-status: 13, grpc-message: the request ends inside a message prefix, 0 DATA (end)
            #|a string that is not UTF-8: :status: 200, grpc-status: 13, grpc-message: the request message cannot be decoded, 0 DATA (end)
            #|wire type 7: :status: 200, grpc-status: 13, grpc-message: the request message cannot be decoded, 0 DATA (end)
            #|"quiet" /grpc.reflection.v1.ServerReflection/ServerReflectionInfo ""/0 200 "UNIMPLEMENTED" near miss null
            #|"accounts" /annotated.Accounts/Missing ""/0 200 "UNIMPLEMENTED" near miss null
            #|smock_requests_total{mock="quiet",stub=""} 1
            #|smock_requests_total{mock="accounts",stub=""} 1
            #|smock_requests_total{mock="",stub=""} 5
            #|smock_unmatched_requests_total{mock="quiet"} 1
            #|smock_unmatched_requests_total{mock="accounts"} 1
          ),
        )
      })
    },
  )
}

///|
/// docs/grpc/services-and-connections.md, A Stub wins: "a call goes to the
/// Stubs, not to the service, when the Mock has a gRPC Stub on its path",
/// and "A Mock whose own set declares the method as unary can have one."
/// Its call is journaled and counted as any call to a Stub is, and a call
/// to the service is not journaled, and counts with `stub=""` (In the
/// Journal and the metrics).
async test "reflection: a gRPC Stub on reflection's method, which the Mock's own set declares as unary, answers in the service's place, while v1alpha, which no Stub is on, is still the service's" {
  let yaml =
    #|mocks:
    #|  - name: own
    #|    hosts: [reflected.svc]
    #|    grpc: { descriptorSet: unary-reflection.binpb, reflection: true }
    #|stubs:
    #|  - id: answer
    #|    mock: own
    #|    request: { path: /grpc.reflection.v1.ServerReflection/ServerReflectionInfo }
    #|    response: { json: { text: A Stub } }
  with_sets(
    [("mocks.yaml", yaml)],
    [("unary-reflection.binpb", "unary-reflection/reflection.binpb")],
    dir => {
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        let client = smock.h2c()
        defer client.close()
        let out = []
        let by_stub = client.call(
          reflection_path("v1"),
          authority="reflected.svc",
          body=framed(protobuf_fixture("unary-reflection/question.binpb")),
        )
        let answer = framed(protobuf_fixture("unary-reflection/answer.binpb"))
        out.push(
          "v1, the Stub's answer: \{by_stub.data == [answer]}, \{by_stub.outline()}",
        )
        let by_service = client.call(
          reflection_path("v1alpha"),
          authority="reflected.svc",
          body=framed(reflection_fixture("list")),
        )
        out.push("v1alpha: \{by_service.outline()}")
        out.push(calls_journaled(smock))
        out.push(smock.metric("smock_requests_total"))
        out.push(smock.metric("smock_unmatched_requests_total"))
        inspect(
          out.join("\n"),
          content=(
            #|v1, the Stub's answer: true, :status: 200, grpc-status: 0, 1 DATA (end)
            #|v1alpha: :status: 200, grpc-status: 0, 1 DATA (end)
            #|"own" /grpc.reflection.v1.ServerReflection/ServerReflectionInfo "{\"text\":\"Who answers?\"}"/19 200 "OK" near miss null
            #|smock_requests_total{mock="own",stub="answer"} 1
            #|smock_requests_total{mock="own",stub=""} 1
            #|
          ),
        )
      })
    },
  )
}

///|
async test "reflection: the service answers over h2 on the TLS port as over h2c on the plain port" {
  with_sets(
    [("mocks.yaml", reflection_mocks)],
    [("annotated.binpb", "annotated/annotated.binpb")],
    dir => {
      with_certificates(certs => {
        let _ = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
          let out = []
          let expected = framed(
            with_files(
              reflection_fixture("by-filename-reply"),
              annotated_files(),
            ),
          )
          for port in ["h2c", "h2"] {
            let client = smock.h2_on(port)
            defer client.close()
            let reply = client.call(
              reflection_path("v1"),
              authority="reflected.svc",
              body=framed(reflection_fixture("by-filename")),
            )
            out.push("\{port}: \{reply.data == [expected]}, \{reply.outline()}")
          }
          inspect(
            out.join("\n"),
            content=(
              #|h2c: true, :status: 200, grpc-status: 0, 1 DATA (end)
              #|h2: true, :status: 200, grpc-status: 0, 1 DATA (end)
            ),
          )
        })
      })
    },
  )
}
