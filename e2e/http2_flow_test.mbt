// Seam 2 tests of flow control over h2c: a response body larger than the
// client's windows goes out as the windows allow, from a task of its own (a
// slow write), which resumes when the client widens a window, while the
// connection's other streams go on.

///|
/// A response as a test shows it, with its body replaced by whether it is
/// `expected`, and its length.
fn H2Response::checked(self : H2Response, expected : String) -> String {
  let body = @utf8.decode_lossy(self.body)
  let shown : H2Response = { ..self, body: b"", }
  let gap = if self.ended == "end" { "" } else { "\n" }
  "\{shown.render()}\{gap}body: \{self.body.length()} octets, as the Stub gives it: \{body == expected}"
}

///|
async test "h2c: a response body larger than both of the client's windows goes out within them, as the client widens them, and arrives in full" {
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let response = client.request("GET", "/big", authority="localhost")
      let entries = smock.journal_once(1, within=patience_ms)
      inspect(
        [response.checked(big_body), ..entries].join("\n"),
        content=(
          #|200
          #|accept-ranges: bytes
          #|date: <now>
          #|content-length: 150000
          #|
          #|body: 150000 octets, as the Stub gives it: true
          #|/big: stub "big", status 200
        ),
      )
    })
  })
}

///|
async test "h2c: a client SETTINGS frame that raises the initial window resumes a stream waiting for window, as h2spec's http2/6.9.2/1 checks" {
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      let out = []
      // A window of 0: the HEADERS go out, and the body waits.
      raw.send([
        Settings(params=[(@http2.settings_initial_window_size, 0)], ack=false),
        raw.get(1, "/item"),
        fence,
      ])
      out.push(raw.frames_until_ping_ack())
      out.push("--- the initial window raised to 3")
      raw.send([
        Settings(params=[(@http2.settings_initial_window_size, 3)], ack=false),
      ])
      out.push(raw.runs_until(frame => frame is Data(..)))
      out.push("--- the initial window raised to 100")
      raw.send([
        Settings(params=[(@http2.settings_initial_window_size, 100)], ack=false),
      ])
      out.push(raw.runs_until(frame => ends_stream(frame, 1)))
      inspect(
        out.join("\n"),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, date: <now>, content-length: 5]
          #|--- the initial window raised to 3
          #|SETTINGS ACK
          #|DATA 1: 1 frames, 3 octets
          #|--- the initial window raised to 100
          #|SETTINGS ACK
          #|DATA 1 END_STREAM: 1 frames, 2 octets
        ),
      )
    })
  })
}

///|
async test "h2c: a client that grants window one octet at a time, on the stream or on the connection, gets one small DATA frame for each grant, and its whole response" {
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      let out = []
      // On the stream: a window of 1 for "hello".
      raw.send([
        Settings(params=[(@http2.settings_initial_window_size, 1)], ack=false),
        raw.get(1, "/item"),
      ])
      let body = @buffer.Buffer()
      let mut frames = 0
      while raw.read_frame() is Some(frame) {
        if frame is Data(data~, end_stream~, ..) {
          frames += 1
          body.write_bytesview(data)
          out.push(raw.render_frame(frame))
          if end_stream {
            break
          }
          raw.send([WindowUpdate(stream_id=1, increment=1)])
        }
      }
      out.push(
        "on the stream: \{frames} DATA frames, body \{@utf8.decode_lossy(body.to_bytes())}",
      )
      // On the connection: the stream's window wide open, and a body nine
      // octets larger than the connection window.
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      raw.send([
        Settings(
          params=[(@http2.settings_initial_window_size, 0x7fffffff)],
          ack=false,
        ),
        raw.get(1, "/medium"),
      ])
      let body = @buffer.Buffer()
      let granted = []
      while raw.read_frame() is Some(frame) {
        if frame is Data(data~, end_stream~, ..) {
          body.write_bytesview(data)
          if body.length() > 65535 {
            granted.push(raw.render_frame(frame))
          }
          if end_stream {
            break
          }
          if body.length() >= 65535 {
            raw.send([WindowUpdate(stream_id=0, increment=1)])
          }
        }
      }
      out.push("---")
      out.append(granted)
      out.push(
        "on the connection: \{granted.length()} DATA frames after the first 65535 octets, body as the Stub gives it: \{@utf8.decode_lossy(body.to_bytes()) == medium_body}",
      )
      inspect(
        out.join("\n"),
        content=(
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 END_STREAM 1 octets
          #|on the stream: 5 DATA frames, body hello
          #|---
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 1 octets
          #|DATA 1 END_STREAM 1 octets
          #|on the connection: 9 DATA frames after the first 65535 octets, body as the Stub gives it: true
        ),
      )
    })
  })
}

///|
async test "h2c: two bodies larger than the windows, on one connection, both arrive in full" {
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let first = client.send("GET", "/big", authority="localhost")
      let second = client.send("GET", "/big", authority="localhost")
      let second_response = client.response(second)
      let first_response = client.response(first)
      inspect(
        [
          first_response.checked(big_body),
          "---",
          second_response.checked(big_body),
          "---",
          ..smock.journal_once(2, within=patience_ms),
        ].join("\n"),
        content=(
          #|200
          #|accept-ranges: bytes
          #|date: <now>
          #|content-length: 150000
          #|
          #|body: 150000 octets, as the Stub gives it: true
          #|---
          #|200
          #|accept-ranges: bytes
          #|date: <now>
          #|content-length: 150000
          #|
          #|body: 150000 octets, as the Stub gives it: true
          #|---
          #|/big: stub "big", status 200
          #|/big: stub "big", status 200
        ),
      )
    })
  })
}

///|
/// A predicate on frames that holds once `octets` of DATA have come, on
/// any of the streams, counting from when it is made: all that a widening
/// of the connection window by `octets` lets smock send. A share of the
/// window that goes to the wrong stream then shows in what was read, where
/// waiting for a stream to end would wait in vain.
fn data_total(octets : Int32) -> (@http2.Frame) -> Bool {
  let mut seen = 0
  frame => {
    if frame is Data(data~, ..) {
      seen += data.length()
    }
    seen >= octets
  }
}

///|
async test "h2c: streams waiting on the connection window get it in the order they became ready: after a connection WINDOW_UPDATE, the stream that waited first sends its DATA first, one that has sent waits behind the others, and a new response waits behind them all" {
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      let out = []
      // Wide stream windows, so that only the connection window of 65,535
      // octets holds the bodies back. Stream 3 takes all of it at once and
      // waits for more; stream 1, after its delay, finds none, and waits
      // behind it.
      raw.send([
        Settings(
          params=[(@http2.settings_initial_window_size, 1_000_000)],
          ack=false,
        ),
        raw.get(1, "/slow-big"),
        raw.get(3, "/big"),
      ])
      out.push(raw.runs_until(frame => frame is Headers(stream_id=1, ..)))
      out.push("--- the connection window widened by 500")
      raw.send([WindowUpdate(stream_id=0, increment=500)])
      out.push(raw.runs_until(data_seen(3, 500)))
      // Stream 3 now waits behind stream 1, which gets the next 500 octets,
      // though stream 5's short body, which comes with them, would fit.
      out.push("--- the connection window widened by 500, and stream 5 opened")
      raw.send([WindowUpdate(stream_id=0, increment=500), raw.get(5, "/item")])
      out.push(raw.runs_until(data_seen(1, 500)))
      // Stream 3 has waited longest: "When several streams wait for the
      // connection window, they get it in the order they began to wait, and
      // a stream that has sent what it was given waits behind the others"
      // (docs/http2.md, Streams that wait). So a widening of the 83,965
      // octets left of its body goes to it alone. A wider one would give
      // streams 5 and 1 their shares too, and their tasks could send them
      // between stream 3's DATA frames.
      out.push("--- the connection window widened by 83965")
      raw.send([WindowUpdate(stream_id=0, increment=83_965)])
      out.push(raw.runs_until(data_total(83_965)))
      // Then the 149,505 octets left of the bodies of streams 1 and 5, which
      // one widening gives to both: their tasks may send in either order,
      // which is not checked here. The next test checks which of the two
      // waits first, as the maintainer decided on 2026-11-18: a stream
      // begins to wait as soon as the windows hold back part of its body
      // (#381, #391).
      out.push("--- the connection window widened by 149505")
      raw.send([WindowUpdate(stream_id=0, increment=149_505)])
      let rest = raw.runs_until(data_total(149_505)).split("\n").collect()
      let rest = rest.iter().map(line => line.to_owned()).collect()
      rest.sort()
      out.append(rest)
      inspect(
        out.join("\n"),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 3 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
          #|DATA 3: 4 frames, 65535 octets
          #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
          #|--- the connection window widened by 500
          #|DATA 3: 1 frames, 500 octets
          #|--- the connection window widened by 500, and stream 5 opened
          #|HEADERS 5 END_HEADERS [:status: 200, date: <now>, content-length: 5]
          #|DATA 1: 1 frames, 500 octets
          #|--- the connection window widened by 83965
          #|DATA 3 END_STREAM: 6 frames, 83965 octets
          #|--- the connection window widened by 149505
          #|DATA 5 END_STREAM: 1 frames, 5 octets
          #|DATA 1 END_STREAM: 10 frames, 149500 octets
        ),
      )
    })
  })
}

///|
/// The Mock `greeter`, for the Host `greeter.svc`, with gRPC's helloworld
/// set, and a gRPC Stub on SayHello whose reply is HelloReply with the
/// message "Hello Tom": 16 octets once framed, as
/// e2e/grpc_headers_test.mbt shows them.
let flow_greeter : String =
  #|mocks:
  #|  - name: greeter
  #|    hosts: [greeter.svc]
  #|    grpc: { descriptorSet: greeter.binpb }
  #|stubs:
  #|  - id: hello
  #|    mock: greeter
  #|    request: { path: /helloworld.Greeter/SayHello }
  #|    response: { json: { message: Hello Tom } }

///|
async test "h2c: a response or a gRPC reply that the windows hold back waits for the connection window from then, so a stream that has just sent what it was given waits behind them (#381, #391)" {
  with_definitions([..flow_definitions(), ("greeter.yaml", flow_greeter)], dir => {
    write_bytes(
      dir,
      "files/greeter.binpb",
      @fs.read_file(greeter_set_path).binary(),
    )
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      let out = []
      // Wide stream windows, so that only the connection window of 65,535
      // octets holds the bodies back. Stream 3 takes all of it at once and
      // waits for more; stream 1, after its delay, finds none, and waits
      // behind it.
      raw.send([
        Settings(
          params=[(@http2.settings_initial_window_size, 1_000_000)],
          ack=false,
        ),
        raw.get(1, "/slow-big"),
        raw.get(3, "/big"),
      ])
      out.push(raw.runs_until(frame => frame is Headers(stream_id=1, ..)))
      out.push("--- the connection window widened by 500")
      raw.send([WindowUpdate(stream_id=0, increment=500)])
      out.push(raw.runs_until(data_seen(3, 500)))
      // In one write: the next 500 octets, which go to stream 1; stream 5,
      // whose response smock queues before stream 1 has sent them, with no
      // room for its body; and stream 7, a gRPC call whose reply smock
      // queues the same way, with no room for its message.
      out.push(
        "--- the connection window widened by 500, and streams 5 and 7 opened, in one write",
      )
      raw.send([
        WindowUpdate(stream_id=0, increment=500),
        raw.get(5, "/item"),
        headers_frame(
          7,
          raw.block(call_fields("/helloworld.Greeter/SayHello", "greeter.svc")),
          end_stream=false,
        ),
        Data(
          stream_id=7,
          data=framed(@fs.read_file(hello_request_path).binary()),
          end_stream=true,
          padding=0,
        ),
      ])
      out.push(raw.runs_until(data_seen(1, 500)))
      // "When several streams wait for the connection window, they get it in
      // the order they began to wait, and a stream that has sent what it was
      // given waits behind the others" (docs/http2.md, Streams that wait).
      // Stream 3 has waited longest, so the 83,965 octets left of its body
      // go to it. "A stream begins to wait as soon as the windows hold back
      // part of its body" (the same section, #381, #391): stream 5 began to
      // wait as its response was queued, with no room for its body, before
      // stream 1 sent its 500 octets, so the next 5 octets go to stream 5.
      // A gRPC reply "waits for window as a response body does, in the same
      // order as the connection's other streams" (docs/grpc/messages.md, The
      // reply): stream 7 began to wait after stream 5, and before stream 1
      // sent its 500 octets, so the 16 octets after those go to stream 7,
      // and its trailers follow. Stream 1 gets the rest after them.
      out.push("--- the connection window widened by 83965")
      raw.send([WindowUpdate(stream_id=0, increment=83_965)])
      out.push(raw.runs_until(data_total(83_965)))
      out.push("--- the connection window widened by 5")
      raw.send([WindowUpdate(stream_id=0, increment=5)])
      out.push(raw.runs_until(data_total(5)))
      out.push("--- the connection window widened by 16")
      raw.send([WindowUpdate(stream_id=0, increment=16)])
      out.push(raw.runs_until(data_total(16)))
      out.push("--- the connection window widened by 149500")
      raw.send([WindowUpdate(stream_id=0, increment=149_500)])
      out.push(raw.runs_until(data_total(149_500)))
      inspect(
        out.join("\n"),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 3 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
          #|DATA 3: 4 frames, 65535 octets
          #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
          #|--- the connection window widened by 500
          #|DATA 3: 1 frames, 500 octets
          #|--- the connection window widened by 500, and streams 5 and 7 opened, in one write
          #|HEADERS 5 END_HEADERS [:status: 200, date: <now>, content-length: 5]
          #|HEADERS 7 END_HEADERS [:status: 200, content-type: application/grpc, date: <now>]
          #|DATA 1: 1 frames, 500 octets
          #|--- the connection window widened by 83965
          #|DATA 3 END_STREAM: 6 frames, 83965 octets
          #|--- the connection window widened by 5
          #|DATA 5 END_STREAM: 1 frames, 5 octets
          #|--- the connection window widened by 16
          #|DATA 7: 1 frames, 16 octets
          #|--- the connection window widened by 149500
          #|HEADERS 7 END_STREAM END_HEADERS [grpc-status: 0]
          #|DATA 1 END_STREAM: 10 frames, 149500 octets
        ),
      )
    })
  })
}

///|
async test "h2c: a fast stream is answered at once while a large body on the same connection waits for window" {
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      let out = []
      // Stream windows of 1,000 octets: stream 1's body waits for its own
      // window, while stream 3's short body fits at once.
      raw.send([
        Settings(
          params=[(@http2.settings_initial_window_size, 1000)],
          ack=false,
        ),
        raw.get(1, "/big"),
        raw.get(3, "/item"),
        fence,
      ])
      out.push(raw.frames_until_ping_ack())
      out.push("--- both windows widened")
      raw.send([
        WindowUpdate(stream_id=0, increment=100_000),
        WindowUpdate(stream_id=1, increment=149_000),
      ])
      out.push(raw.runs_until(frame => ends_stream(frame, 1)))
      out.push("---")
      out.append(smock.journal_once(2, within=patience_ms))
      inspect(
        out.join("\n"),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
          #|DATA 1 1000 octets
          #|HEADERS 3 END_HEADERS [:status: 200, date: <now>, content-length: 5]
          #|DATA 3 END_STREAM 5 octets
          #|--- both windows widened
          #|DATA 1 END_STREAM: 10 frames, 149000 octets
          #|---
          #|/item: stub "item", status 200
          #|/big: stub "big", status 200
        ),
      )
    })
  })
}

///|
async test "h2c: a request that comes right behind a grant of window to a large body is answered at once from the rest of the connection window, and the body then goes on with what it was granted" {
  // docs/http2.md, Streams that wait: "So a client with small windows still
  // gets the whole body, and the other streams of the connection go on
  // meanwhile." Of the order, the same section: "a response queued while
  // another stream is about to send what it was given waits ahead of that
  // stream". This one has no need to wait, and so it goes out ahead of it.
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      // The connection window is wide, and stream 1 waits for its own.
      raw.send([
        Settings(
          params=[(@http2.settings_initial_window_size, 1000)],
          ack=false,
        ),
        WindowUpdate(stream_id=0, increment=1_000_000),
        raw.get(1, "/big"),
      ])
      let out = [raw.runs_until(data_seen(1, 1000))]
      out.push("--- stream 1's window widened by 1000, and stream 3 sent")
      raw.send([WindowUpdate(stream_id=1, increment=1000), raw.get(3, "/item")])
      out.push(raw.runs_until(data_seen(1, 1000)))
      inspect(
        out.join("\n"),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
          #|DATA 1: 1 frames, 1000 octets
          #|--- stream 1's window widened by 1000, and stream 3 sent
          #|HEADERS 3 END_HEADERS [:status: 200, date: <now>, content-length: 5]
          #|DATA 3 END_STREAM: 1 frames, 5 octets
          #|DATA 1: 1 frames, 1000 octets
        ),
      )
    })
  })
}

///|
async test "h2c: when a SETTINGS frame narrows the window of a stream that has just been granted part of the connection window, the stream sends what its window still allows, and the rest of the grant goes to the stream waiting after it" {
  // RFC 9113, section 6.9.2: "When the value of
  // SETTINGS_INITIAL_WINDOW_SIZE changes, a receiver MUST adjust the size of
  // all stream flow-control windows that it maintains by the difference
  // between the new value and the old value." docs/http2.md, Streams that
  // wait: "When several streams wait for the connection window, they get it
  // in the order they began to wait, and a stream that has sent what it was
  // given waits behind the others."
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      // Stream 1 takes the connection window of 65,535 octets, and has
      // 4,465 of its own window left. Stream 3 waits behind it.
      raw.send([
        Settings(
          params=[(@http2.settings_initial_window_size, 70_000)],
          ack=false,
        ),
        raw.get(1, "/big"),
        raw.get(3, "/big"),
      ])
      let out = [raw.runs_until(frame => frame is Headers(stream_id=3, ..))]
      // The connection window has 4,000 octets for stream 1. The new
      // initial window, 2,465 octets smaller, leaves it 2,000 of its own.
      out.push(
        "--- the connection window widened by 4000, and the streams' windows narrowed by 2465",
      )
      raw.send([
        WindowUpdate(stream_id=0, increment=4000),
        Settings(
          params=[(@http2.settings_initial_window_size, 67_535)],
          ack=false,
        ),
      ])
      out.push(raw.runs_until(data_seen(3, 2000)))
      inspect(
        out.join("\n"),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
          #|DATA 1: 4 frames, 65535 octets
          #|HEADERS 3 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
          #|--- the connection window widened by 4000, and the streams' windows narrowed by 2465
          #|SETTINGS ACK
          #|DATA 1: 1 frames, 2000 octets
          #|DATA 3: 1 frames, 2000 octets
        ),
      )
    })
  })
}

///|
async test "h2c: a stream reset while its body waits for window ends its slow write at once: its entry is committed, no more of its body is sent, and the window it was woken for goes to the stream waiting after it" {
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      let out = []
      // Stream 1 takes the connection window and waits for more; stream 3,
      // with a short body, waits behind it.
      raw.send([
        Settings(
          params=[(@http2.settings_initial_window_size, 1_000_000)],
          ack=false,
        ),
        raw.get(1, "/big"),
        raw.get(3, "/item"),
      ])
      out.push(raw.runs_until(frame => frame is Headers(stream_id=3, ..)))
      // The window wakes stream 1, and the reset in the same read ends it
      // before it sends: stream 3 gets the window instead.
      out.push("--- the connection window widened by 10, and stream 1 reset")
      raw.send([
        WindowUpdate(stream_id=0, increment=10),
        RstStream(stream_id=1, error_code=@http2.error_cancel),
      ])
      out.push(raw.runs_until(frame => ends_stream(frame, 3)))
      out.push("--- nothing more on stream 1")
      raw.send([WindowUpdate(stream_id=0, increment=200_000), fence])
      let more = raw.frames_until_ping_ack()
      out.push(if more == "" { "(no frame)" } else { more })
      out.push("---")
      out.append(smock.journal_once(2, within=patience_ms))
      inspect(
        out.join("\n"),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
          #|DATA 1: 4 frames, 65535 octets
          #|HEADERS 3 END_HEADERS [:status: 200, date: <now>, content-length: 5]
          #|--- the connection window widened by 10, and stream 1 reset
          #|DATA 3 END_STREAM: 1 frames, 5 octets
          #|--- nothing more on stream 1
          #|(no frame)
          #|---
          #|/big: stub "big", status 200
          #|/item: stub "item", status 200
        ),
      )
    })
  })
}

///|
async test "h2c: a stream reset while its task writes part of its body to a client that does not read leaves every frame whole: what it was writing goes out in full, then the next stream's response, no more of its body, and the task ends with its entry committed" {
  // A body of 9,000,000 octets, of which the client grants about 8,000,000
  // at once: more than the socket takes while the client does not read, so
  // the stream's task is still writing when the reset comes. It sends at
  // most 16 KiB at a time, each once the last is written, so how much of
  // the body goes out before the reset depends on the socket's buffers.
  let definitions = [
    (
      "m.json",
      (
        #|{ "mocks": [{ "name": "m", "hosts": ["localhost"] }],
        #|  "stubs": [
        #|    { "id": "huge", "mock": "m", "request": { "path": "/huge" },
        #|      "response": { "status": 200, "bodyFile": "huge.txt" } },
        #|    { "id": "item", "mock": "m", "request": { "path": "/item" },
        #|      "response": { "status": 200, "body": "hello" } } ] }
      ),
    ),
    ("files/huge.txt", String::make(9_000_000, 'x')),
  ]
  with_definitions(definitions, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      // A wide stream window: the connection window of 65,535 octets goes
      // at once, and the task waits for more.
      raw.send([
        Settings(
          params=[(@http2.settings_initial_window_size, 8_000_000)],
          ack=false,
        ),
        raw.get(1, "/huge"),
      ])
      let out = [raw.runs_until(data_seen(1, 65535))]
      // A WINDOW_UPDATE owes no reply, so the reader has nothing to write,
      // and the woken task writes its DATA itself.
      raw.send([WindowUpdate(stream_id=0, increment=8_000_000)])
      @async.sleep(300)
      raw.send([
        RstStream(stream_id=1, error_code=@http2.error_cancel),
        raw.get(3, "/item"),
      ])
      out.push(
        "--- the connection window widened by 8000000, then stream 1 reset and stream 3 sent",
      )
      for line in raw.runs_until(frame => ends_stream(frame, 3)).split("\n") {
        out.push(granted_part(line.to_owned(), 7_934_465))
      }
      // Stream 1's task ended once its write was done, and committed its
      // entry then; nothing more of its body was sent.
      out.push("--- nothing more on stream 1")
      raw.send([fence])
      let more = raw.frames_until_ping_ack()
      out.push(if more == "" { "(no frame)" } else { more })
      out.push("---")
      out.append(smock.journal_once(2, within=patience_ms))
      inspect(
        out.join("\n"),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 9000000]
          #|DATA 1: 4 frames, 65535 octets
          #|--- the connection window widened by 8000000, then stream 1 reset and stream 3 sent
          #|DATA 1: whole frames, some of the 7934465 octets granted
          #|HEADERS 3 END_HEADERS [:status: 200, date: <now>, content-length: 5]
          #|DATA 3 END_STREAM: 1 frames, 5 octets
          #|--- nothing more on stream 1
          #|(no frame)
          #|---
          #|/item: stub "item", status 200
          #|/huge: stub "huge", status 200
        ),
      )
    })
  })
}

///|
/// The Mock `greeter`, for the Host `greeter.svc`, with gRPC's helloworld
/// set, and two gRPC Stubs on SayHello, told apart by `x-case`, that answer
/// after a delay of 1000 ms: `late-reply` with a message, and `late-error`
/// with an error that has initial metadata, so both send HEADERS, then
/// more.
let delayed_greeter : String =
  #|mocks:
  #|  - name: greeter
  #|    hosts: [greeter.svc]
  #|    grpc: { descriptorSet: greeter.binpb }
  #|stubs:
  #|  - id: late-reply
  #|    mock: greeter
  #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: reply } }
  #|    response: { json: { message: Hello Tom } }
  #|    fault: { delay: { fixed: 1000 } }
  #|  - id: late-error
  #|    mock: greeter
  #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: error } }
  #|    response:
  #|      headers: { x-served-by: smock }
  #|      grpc: { status: NOT_FOUND }
  #|    fault: { delay: { fixed: 1000 } }

///|
/// Stubs for `huge_definitions` that answer after a delay: `/late-body`, a
/// 200 with a body, `/late-events`, an event stream, `/late-empty`, a 204,
/// and `/late-cut`, a 204 with a partial Fault, after 1000 ms; and
/// `/late-close`, a close Fault, after 1100 ms, once the others' delays are
/// over, since it ends their waits.
let late_stubs : Array[String] = [
  (
    #|{ "id": "late-body", "mock": "m", "request": { "path": "/late-body" },
    #|  "response": { "status": 200, "body": "late" },
    #|  "fault": { "delay": { "fixed": 1000 } } }
  ),
  (
    #|{ "id": "late-events", "mock": "m", "request": { "path": "/late-events" },
    #|  "response": { "status": 200, "events": [{ "data": "late" }] },
    #|  "fault": { "delay": { "fixed": 1000 } } }
  ),
  (
    #|{ "id": "late-empty", "mock": "m", "request": { "path": "/late-empty" },
    #|  "response": { "status": 204 },
    #|  "fault": { "delay": { "fixed": 1000 } } }
  ),
  (
    #|{ "id": "late-cut", "mock": "m", "request": { "path": "/late-cut" },
    #|  "response": { "status": 204 },
    #|  "fault": { "delay": { "fixed": 1000 },
    #|    "connection": { "kind": "partial" } } }
  ),
  (
    #|{ "id": "late-close", "mock": "m", "request": { "path": "/late-close" },
    #|  "response": { "status": 200, "body": "never sent" },
    #|  "fault": { "delay": { "fixed": 1100 },
    #|    "connection": { "kind": "close" } } }
  ),
]

///|
async test "h2c: a connection error while a stream's task writes to a client that does not read, and two gRPC calls and five HTTP requests, one of them for an event stream and two with connection Faults, wait for their delays, ends the connection with GOAWAY PROTOCOL_ERROR: they get no frame, each request is in the Journal, and a fresh connection is served" {
  // Sources: RFC 9113, section 6.9, of a WINDOW_UPDATE with an increment of
  // 0: "errors on the connection flow-control window MUST be treated as a
  // connection error", of type PROTOCOL_ERROR; docs/http2.md, Connection
  // errors: "smock then sends GOAWAY with the error code RFC 9113 gives,
  // and closes the connection", and "the client opens a new connection for
  // the rest"; the same document, Streams that wait: "every stream of a
  // connection that closes" stops waiting at once, and "gets no more of its
  // response. [...] Each such request is in the Journal, as a request whose
  // client goes away is." The same document, Faults: the Journal entry of a
  // `partial` Fault has "Its status", and that of `close` "No status".
  //
  // The error comes while stream 1's task is blocked in its write, and the
  // delays would end before the client reads again. So the responses, and
  // the GOAWAY of `/late-close`, would come only once the connection has
  // failed, and the client gets none of them. That needs the socket's
  // buffers to take less than the client grants; where they take it all,
  // every assertion here holds all the same (`RawH2::fail_while_blocked`).
  let definitions = [
    ..huge_definitions(late_stubs),
    ("greeter.yaml", delayed_greeter),
  ]
  with_definitions(definitions, dir => {
    write_bytes(
      dir,
      "files/greeter.binpb",
      @fs.read_file(greeter_set_path).binary(),
    )
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      let hello = framed(@fs.read_file(hello_request_path).binary())
      let call = (stream : Int32, case : String) => {
        [
          headers_frame(
            stream,
            raw.block(
              call_fields("/helloworld.Greeter/SayHello", "greeter.svc", more=[
                ("x-case", case),
              ]),
            ),
            end_stream=false,
          ),
          @http2.Frame::Data(
            stream_id=stream,
            data=hello,
            end_stream=true,
            padding=0,
          ),
        ]
      }
      let out = raw.fail_while_blocked(
        [
          raw.get(1, "/huge"),
          ..call(3, "reply"),
          ..call(5, "error"),
          raw.get(7, "/late-body"),
          raw.get(9, "/late-empty"),
          raw.get(11, "/late-cut"),
          raw.get(13, "/late-close"),
          raw.get(15, "/late-events"),
        ],
      )
      out.push("---")
      // They end together, in any order: sorted, a shorter line comes first.
      let entries = smock.journal_once(8, within=patience_ms)
      entries.sort()
      out.append(entries)
      out.push(smock.fresh())
      inspect(
        out.join("\n"),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 9000000]
          #|DATA 1: 4 frames, 65535 octets
          #|--- the connection window widened by 8000000, then by 0 while the client does not read
          #|DATA 1: whole frames, some of the 8000000 octets granted
          #|GOAWAY last=15 PROTOCOL_ERROR
          #|closed
          #|---
          #|/huge: stub "huge", status 200
          #|/late-cut: stub "late-cut", status 204
          #|/late-body: stub "late-body", status 200
          #|/late-empty: stub "late-empty", status 204
          #|/late-close: stub "late-close", status null
          #|/late-events: stub "late-events", status 200
          #|/helloworld.Greeter/SayHello: stub "late-error", status 200
          #|/helloworld.Greeter/SayHello: stub "late-reply", status 200
          #|then a fresh connection: 200 fast
        ),
      )
    })
  })
}
