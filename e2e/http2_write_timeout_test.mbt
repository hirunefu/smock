// Seam 2 tests of the write timeout over h2c, under flow control: it runs
// while a response body waits for the client to widen the connection
// window, and closes the connection past it, with no GOAWAY; a stream whose
// own window stays at zero is reset with CANCEL, alone. A window that
// widens, however slowly, restarts it, and smock's own waits never count.
// Each test takes the time it measures from before it sends the request:
// other tests can run before a send returns, and a time taken after it
// could make the timeout look short.

///|
async test "h2c: a client that keeps the connection window at zero is closed at the write timeout, with no GOAWAY and no RST_STREAM, unlogged, and a new connection is served" {
  with_definitions(flow_definitions(), dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--write-timeout-ms", "500"],
      smock => {
        // "When the connection window stays at zero that long, the
        // connection closes" (docs/running.md, The write timeout), which the
        // test allows up to 4 times the write timeout.
        let write = 500L
        let raw = smock.raw_h2(settings=false)
        defer raw.close()
        let start = @async.now()
        // Wide stream windows, so that only the connection window of 65,535
        // octets holds the body back.
        raw.send([
          Settings(
            params=[(@http2.settings_initial_window_size, 1_000_000)],
            ack=false,
          ),
          raw.get(1, "/big"),
        ])
        let frames = raw.frames_until(start, _ => false)
        let client = smock.h2c()
        defer client.close()
        let after = client.request("GET", "/item", authority="localhost")
        inspect(
          [
            ..frames.shown,
            "ended by \{frames.how}, after at least 500 ms: \{frames.end_ms >= write}, within 4 times the write timeout: \{frames.end_ms < 4 * write}",
            "a new connection: \{after.brief()}",
            "Journal:",
            ..smock.journal_once(2, within=patience_ms),
          ].join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
            #|DATA 1 16384 octets
            #|DATA 1 16384 octets
            #|DATA 1 16384 octets
            #|DATA 1 16383 octets
            #|ended by a FIN, after at least 500 ms: true, within 4 times the write timeout: true
            #|a new connection: 200 hello (end)
            #|Journal:
            #|/big: stub "big", status 200
            #|/item: stub "item", status 200
          ),
        )
      },
    )
    // Timeouts are not logged.
    inspect(log_entries(stopped.logs), content=startup_only_h2c)
  })
}

///|
async test "h2c: a stream whose own window stays at zero for the write timeout while another stream completes is reset with CANCEL, alone: its entry is committed, and the connection goes on" {
  with_definitions(flow_definitions(), dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--write-timeout-ms", "1500"],
      smock => {
        // "When only a stream's own window does, that stream gets RST_STREAM
        // CANCEL" (docs/running.md, The write timeout), which the test
        // allows up to 4 times the write timeout.
        let write = 1500L
        let raw = smock.raw_h2(settings=false)
        defer raw.close()
        let out = []
        let start = @async.now()
        // Stream windows of 0, with the connection window open: both bodies
        // wait for their own windows.
        raw.send([
          Settings(params=[(@http2.settings_initial_window_size, 0)], ack=false),
          raw.get(1, "/item"),
          raw.get(3, "/item"),
          fence,
        ])
        out.push(raw.frames_until_ping_ack())
        // Stream 3's window widens a while later, and its body goes out,
        // while stream 1's stays at zero. The client has a second left to
        // widen it, so that a busy machine that holds the test or smock up
        // there does not have stream 3 reset too (#293).
        @async.sleep(500)
        out.push("--- stream 3's window widened by 5")
        raw.send([WindowUpdate(stream_id=3, increment=5)])
        let frames = raw.frames_until(start, frame => frame is RstStream(..))
        out.append(frames.shown)
        out.push(
          "stream 1 reset after at least 1500 ms: \{frames.end_ms >= write}, within 4 times the write timeout: \{frames.end_ms < 4 * write}",
        )
        out.push("--- stream 5 sent, and its window widened by 5")
        raw.send([raw.get(5, "/item"), WindowUpdate(stream_id=5, increment=5)])
        out.push(raw.frames_until_stream_ends(5))
        out.push("---")
        out.append(smock.journal_once(3, within=patience_ms))
        inspect(
          out.join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, date: <now>, content-length: 5]
            #|HEADERS 3 END_HEADERS [:status: 200, date: <now>, content-length: 5]
            #|--- stream 3's window widened by 5
            #|DATA 3 END_STREAM 5 octets
            #|RST_STREAM 1 CANCEL
            #|stream 1 reset after at least 1500 ms: true, within 4 times the write timeout: true
            #|--- stream 5 sent, and its window widened by 5
            #|HEADERS 5 END_HEADERS [:status: 200, date: <now>, content-length: 5]
            #|DATA 5 END_STREAM 5 octets
            #|---
            #|/item: stub "item", status 200
            #|/item: stub "item", status 200
            #|/item: stub "item", status 200
          ),
        )
      },
    )
    // Timeouts are not logged.
    inspect(log_entries(stopped.logs), content=startup_only_h2c)
  })
}

///|
async test "h2c: a stream whose own window has stayed at zero for the write timeout is not reset while the connection window is at zero too: the connection closes at its own write timeout, with no RST_STREAM and no GOAWAY" {
  with_definitions(flow_definitions(), dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--write-timeout-ms", "1500"],
      smock => {
        // docs/http2.md, Timeouts: "While a body waits for its stream's own
        // window, and the connection window is open, the write timeout runs
        // for that stream alone"; and "While a body waits for the
        // connection window, the write timeout runs for the connection.
        // [...] Past it, the connection closes, without GOAWAY". The test
        // allows that up to 4 times the write timeout.
        let write = 1500L
        let raw = smock.raw_h2(settings=false)
        defer raw.close()
        // Stream windows of 10 octets, with the connection window open:
        // stream 1's body waits for its own window.
        raw.send([
          Settings(
            params=[(@http2.settings_initial_window_size, 10)],
            ack=false,
          ),
          raw.get(1, "/big"),
        ])
        // Well within the write timeout, stream 3, with a wide window of its
        // own, takes the rest of the connection window, and waits for it. It
        // has a second to do so, so that a busy machine that holds the test
        // or smock up there does not have stream 1 reset first (#293).
        @async.sleep(500)
        let widened = @async.now()
        raw.send([
          raw.get(3, "/big"),
          WindowUpdate(stream_id=3, increment=100_000),
        ])
        // The octets of DATA on each stream.
        let taken : Map[Int32, Int32] = Map([])
        let frames = raw.frames_until(widened, frame => {
          if frame is Data(stream_id~, data~, ..) {
            taken[stream_id] = taken.get_or_default(stream_id, 0) +
              data.length()
          }
          false
        })
        inspect(
          [
            ..frames.shown.filter(shown => !shown.has_prefix("DATA ")),
            "DATA on 1: \{taken.get_or_default(1, 0)} octets, on 3: \{taken.get_or_default(3, 0)} octets",
            "ended by \{frames.how}, at least 1500 ms after stream 3 took the connection window: \{frames.end_ms >= write}, within 4 times the write timeout: \{frames.end_ms < 4 * write}",
            "Journal:",
            ..smock.journal_once(2, within=patience_ms),
          ].join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
            #|HEADERS 3 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
            #|DATA on 1: 10 octets, on 3: 65525 octets
            #|ended by a FIN, at least 1500 ms after stream 3 took the connection window: true, within 4 times the write timeout: true
            #|Journal:
            #|/big: stub "big", status 200
            #|/big: stub "big", status 200
          ),
        )
      },
    )
    // Timeouts are not logged.
    inspect(log_entries(stopped.logs), content=startup_only_h2c)
  })
}

///|
/// Reads frames until DATA or RST_STREAM ends `stream`, or smock ends the
/// connection, and after each DATA frame on it that does not, waits
/// `pause_ms`, then sends `grant(n)`, a frame that widens a window, for the
/// `n`th time, counting from 1. Returns the DATA and RST_STREAM frames of
/// `stream`, as `render_frame` shows them, and then `closed` if smock ended
/// the connection.
async fn RawH2::granting(
  self : RawH2,
  stream : Int32,
  grant : (Int32) -> @http2.Frame,
  pause_ms~ : Int32,
) -> Array[String] {
  let out = []
  let mut granted = 0
  for ;; {
    guard self.read_frame() is Some(frame) else {
      out.push("closed")
      break
    }
    match frame {
      Data(stream_id~, end_stream~, ..) if stream_id == stream => {
        out.push(self.render_frame(frame))
        if end_stream {
          break
        }
        @async.sleep(pause_ms)
        granted += 1
        self.send([grant(granted)])
      }
      RstStream(stream_id~, ..) if stream_id == stream => {
        out.push(self.render_frame(frame))
        break
      }
      _ => ()
    }
  }
  out
}

///|
async test "h2c: a client that widens its windows slowly but steadily keeps its connection past the write timeout, by WINDOW_UPDATE on the stream or on the connection, or by SETTINGS that raise the initial window" {
  // Each widening has a second to come before the write timeout, so that a
  // busy machine that holds the test or smock up there does not end the wait
  // (#293). Each body needs at least three of them, 1800 ms in all, so a
  // write timeout that they did not restart would cut it.
  with_definitions(flow_definitions(), dir => {
    let _ = with_smock(
      ["--dir", dir, "--port", "0", "--write-timeout-ms", "1600"],
      smock => {
        let write = 1600L
        let out = []
        let raw = smock.raw_h2(settings=false)
        defer raw.close()
        let start = @async.now()
        // On the stream: a window of one octet for "hello", widened by one
        // octet every 600 ms, so that the body takes about 2400 ms in all.
        raw.send([
          Settings(params=[(@http2.settings_initial_window_size, 1)], ack=false),
          raw.get(1, "/item"),
        ])
        out.append(
          raw.granting(
            1,
            _ => WindowUpdate(stream_id=1, increment=1),
            pause_ms=600,
          ),
        )
        out.push(
          "by WINDOW_UPDATE on the stream, longer than the write timeout: \{@async.now() - start > write}",
        )
        let start = @async.now()
        // By SETTINGS: the initial window, still one octet, raised by one
        // octet every 600 ms.
        raw.send([raw.get(3, "/item")])
        out.append(
          raw.granting(
            3,
            n => {
              Settings(
                params=[(@http2.settings_initial_window_size, n + 1)],
                ack=false,
              )
            },
            pause_ms=600,
          ),
        )
        out.push(
          "by SETTINGS, longer than the write timeout: \{@async.now() - start > write}",
        )
        // On the connection: wide stream windows, and a body nine octets
        // larger than the connection window, which the client widens by
        // three octets 600 ms after each DATA frame it reads.
        let raw = smock.raw_h2(settings=false)
        defer raw.close()
        let start = @async.now()
        raw.send([
          Settings(
            params=[(@http2.settings_initial_window_size, 1_000_000)],
            ack=false,
          ),
          raw.get(1, "/medium"),
        ])
        let frames = raw.granting(
          1,
          _ => WindowUpdate(stream_id=0, increment=3),
          pause_ms=600,
        )
        // The first four frames take the connection window as it opened.
        for line in frames[4:] {
          out.push(line)
        }
        out.push(
          "by WINDOW_UPDATE on the connection, longer than the write timeout: \{@async.now() - start > write}",
        )
        out.push("---")
        out.append(smock.journal_once(3, within=patience_ms))
        inspect(
          out.join("\n"),
          content=(
            #|DATA 1 1 octets
            #|DATA 1 1 octets
            #|DATA 1 1 octets
            #|DATA 1 1 octets
            #|DATA 1 END_STREAM 1 octets
            #|by WINDOW_UPDATE on the stream, longer than the write timeout: true
            #|DATA 3 1 octets
            #|DATA 3 1 octets
            #|DATA 3 1 octets
            #|DATA 3 1 octets
            #|DATA 3 END_STREAM 1 octets
            #|by SETTINGS, longer than the write timeout: true
            #|DATA 1 3 octets
            #|DATA 1 3 octets
            #|DATA 1 END_STREAM 3 octets
            #|by WINDOW_UPDATE on the connection, longer than the write timeout: true
            #|---
            #|/item: stub "item", status 200
            #|/item: stub "item", status 200
            #|/medium: stub "medium", status 200
          ),
        )
      },
    )
  })
}

///|
async test "h2c: a Stub's delay longer than the write timeout does not count toward it: the delayed response arrives, and a delayed body that then waits for window has the whole write timeout from when it waits" {
  let definitions = [
    (
      "m.json",
      (
        #|{ "mocks": [{ "name": "m", "hosts": ["localhost"] }],
        #|  "stubs": [
        #|    { "id": "late", "mock": "m", "request": { "path": "/late" },
        #|      "response": { "status": 200, "body": "hello" },
        #|      "fault": { "delay": { "fixed": 2400 } } },
        #|    { "id": "late-big", "mock": "m", "request": { "path": "/late-big" },
        #|      "response": { "status": 200, "bodyFile": "big.txt" },
        #|      "fault": { "delay": { "fixed": 2400 } } } ] }
      ),
    ),
    ("files/big.txt", big_body),
  ]
  with_definitions(definitions, dir => {
    let _ = with_smock(
      ["--dir", dir, "--port", "0", "--write-timeout-ms", "1300"],
      smock => {
        let out = []
        let client = smock.h2c()
        defer client.close()
        let start = @async.now()
        let late = client.request("GET", "/late", authority="localhost")
        out.push(
          "/late: \{late.brief()}, after its delay: \{@async.now() - start >= 2400}",
        )
        let again = client.request("GET", "/late", authority="localhost")
        out.push("/late again, on the same connection: \{again.brief()}")
        // Wide stream windows: once the delay is over, the body takes the
        // connection window and waits for more. The client widens it 300 ms
        // later, past the write timeout from the request, twice over, but
        // within it from when the body began to wait. It has a second left
        // there, so that a busy machine that holds the test or smock up does
        // not end the connection (#293).
        let raw = smock.raw_h2(settings=false)
        defer raw.close()
        raw.send([
          Settings(
            params=[(@http2.settings_initial_window_size, 1_000_000)],
            ack=false,
          ),
          raw.get(1, "/late-big"),
        ])
        out.push("---")
        out.push(raw.runs_until(data_seen(1, 65535)))
        @async.sleep(300)
        out.push("--- the connection window widened by 100000, 300 ms later")
        raw.send([WindowUpdate(stream_id=0, increment=100_000)])
        out.push(raw.runs_until(frame => ends_stream(frame, 1)))
        out.push("---")
        out.append(smock.journal_once(3, within=patience_ms))
        inspect(
          out.join("\n"),
          content=(
            #|/late: 200 hello (end), after its delay: true
            #|/late again, on the same connection: 200 hello (end)
            #|---
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 150000]
            #|DATA 1: 5 frames, 65535 octets
            #|--- the connection window widened by 100000, 300 ms later
            #|DATA 1 END_STREAM: 6 frames, 84465 octets
            #|---
            #|/late: stub "late", status 200
            #|/late: stub "late", status 200
            #|/late-big: stub "late-big", status 200
          ),
        )
      },
    )
  })
}
