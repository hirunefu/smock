// Seam 2 tests of the timeouts of an HTTP/2 connection over h2c, which one
// watchdog per connection keeps: each stream's read timeout, the idle
// timeout, and the close that follows a GOAWAY with NO_ERROR.

///|
/// Mock `m` with Stubs that answer `/upload`, whatever the method, and
/// `/fast` at once.
let slow_uploads : String =
  #|{ "mocks": [{ "name": "m" }],
  #|  "stubs": [
  #|    { "id": "upload", "mock": "m", "request": { "path": "/upload" },
  #|      "response": { "status": 200, "body": "uploaded" } },
  #|    { "id": "fast", "mock": "m", "request": { "path": "/fast" },
  #|      "response": { "status": 200, "body": "fast" } } ] }

///|
async test "h2c: a stream whose request does not arrive within the read timeout is reset with CANCEL, alone: the other streams are answered, and a stream that began later has the read timeout from its own first frame" {
  // The fast response has a second to come before the stalled stream's read
  // timeout, and the rest of the later body, sent once that stream is reset,
  // has a second before its own stream's, so that a busy machine that holds
  // the test or smock up there does not change what comes (#293).
  with_definitions([("m.json", slow_uploads)], dir => {
    let _ = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "2000", "--idle-timeout-ms",
        "10000",
      ],
      smock => {
        let client = smock.h2c()
        defer client.close()
        let start = @async.now()
        // Half a body, then nothing more.
        let stalled = client.send(
          "POST",
          "/upload",
          authority="localhost",
          headers=[("content-length", "10")],
          body=b"01234",
          end=false,
        )
        @async.sleep(1000)
        // Half a body, and the rest 1000 to 2000 ms later: past the stalled
        // stream's deadline, within its own.
        let later = client.send(
          "POST",
          "/upload",
          authority="localhost",
          headers=[("content-length", "10")],
          body=b"01234",
          end=false,
        )
        // A late stream gets RST_STREAM alone, and "the connection's other
        // streams go on" (docs/http2.md, Timeouts): the fast response ends
        // before anything of the stalled stream, its reset included, comes.
        let fast = client.request("GET", "/fast", authority="localhost")
        let fast_first = client.kept_for(stalled) == 0
        let reset = client.response(stalled)
        let reset_ms = @async.now() - start
        client.send_data(later, b"56789")
        let completed = client.response(later)
        let completed_ms = @async.now() - start
        let after = client.request("GET", "/fast", authority="localhost")
        inspect(
          [
            "fast, during the stalled upload: \{fast.brief()}, before its reset: \{fast_first}",
            "stalled: \{reset.brief()}, after at least 2000 ms: \{reset_ms >= 2000}",
            "later: \{completed.brief()}, after the stalled stream's deadline: \{completed_ms >= 2000}",
            "after: \{after.brief()}",
            "Journal:",
            ..smock.journal_once(3, within=0),
          ].join("\n"),
          content=(
            #|fast, during the stalled upload: 200 fast (end), before its reset: true
            #|stalled: no response (reset CANCEL), after at least 2000 ms: true
            #|later: 200 uploaded (end), after the stalled stream's deadline: true
            #|after: 200 fast (end)
            #|Journal:
            #|/fast: stub "fast", status 200
            #|/upload: stub "upload", status 200
            #|/fast: stub "fast", status 200
          ),
        )
      },
    )
  })
}

///|
async test "h2c: a field block still open at the read timeout, after HEADERS and a CONTINUATION, gets GOAWAY NO_ERROR, unlogged; smock then reads and discards what the client sends, and closes with a FIN a second later" {
  with_definitions([("m.json", slow_uploads)], dir => {
    let stopped = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "600", "--idle-timeout-ms",
        "10000",
      ],
      smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        // A stream answered first, so that the GOAWAY names it.
        raw.send([
          headers_frame(
            1,
            raw.block(request_fields("GET", "/fast", "localhost")),
          ),
        ])
        let answered = raw.frames_until_stream_ends(1)
        let block = raw.block(request_fields("GET", "/fast", "localhost"))
        let half = block.length() / 2
        // A header block "still open" at the read timeout gets GOAWAY
        // (docs/http2.md, Timeouts), which the test allows up to 3 times the
        // read timeout, well before the idle timeout.
        let read = 600L
        let start = @async.now()
        raw.send([
          Headers(
            stream_id=3,
            fragment=block[:half].to_owned(),
            end_stream=true,
            end_headers=false,
            priority=None,
            padding=0,
          ),
        ])
        // More of the block, but not its end: the deadline still counts
        // from the HEADERS.
        @async.sleep(300)
        raw.send([
          Continuation(
            stream_id=3,
            fragment=block[half:half + 1].to_owned(),
            end_headers=false,
          ),
        ])
        let goaway = raw.frames_until(start, is_goaway)
        // The rest of the block, and a PING, as a client might send before
        // it reads the GOAWAY: neither is answered.
        raw.send([
          Continuation(
            stream_id=3,
            fragment=block[half + 1:].to_owned(),
            end_headers=true,
          ),
          Ping(payload=b"\x00\x00\x00\x00\x00\x00\x00\x01", ack=false),
        ])
        let after = raw.frames_until(start, _ => false)
        inspect(
          [
            answered,
            "---",
            ..goaway.shown,
            "GOAWAY after at least 600 ms: \{goaway.end_ms >= read}, within 3 times the read timeout: \{goaway.end_ms < 3 * read}",
            "then: \{after.shown.length()} frames, \{after.how}, about a second after the GOAWAY: \{about_a_second(goaway.end_ms, after.end_ms, earliest=read)}",
          ].join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, smock-mock: m; via=default, date: <now>, content-length: 4]
            #|DATA 1 END_STREAM 4 octets
            #|---
            #|GOAWAY last=1 NO_ERROR
            #|GOAWAY after at least 600 ms: true, within 3 times the read timeout: true
            #|then: 0 frames, a FIN, about a second after the GOAWAY: true
          ),
        )
      },
    )
    inspect(log_entries(stopped.logs), content=startup_only_h2c)
  })
}

///|
async test "h2c: trailers whose field block is still open at the read timeout of their stream's request, which counts from its first HEADERS, get GOAWAY NO_ERROR: the stream gets no RST_STREAM and no response, its request is not in the Journal, and the connection closes with a FIN a second later" {
  with_definitions([("m.json", slow_uploads)], dir => {
    let stopped = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "2000", "--idle-timeout-ms",
        "10000",
      ],
      smock => {
        // docs/http2.md, Timeouts: the read timeout runs "from the first
        // frame of its request to its end", and with a header block "still
        // open by then", "the connection gets GOAWAY NO_ERROR and closes
        // instead". The trailers begin halfway through it, so a GOAWAY less
        // than a read timeout after them counts from the HEADERS. Each half
        // is a second, which leaves a busy machine that long to get the
        // trailers to smock before the timeout, and the GOAWAY to the test
        // before that limit (#293).
        let read = 2000L
        let raw = smock.raw_h2()
        defer raw.close()
        let start = @async.now()
        raw.send([
          headers_frame(
            1,
            raw.block(request_fields("POST", "/upload", "localhost")),
            end_stream=false,
          ),
        ])
        @async.sleep(1000)
        let trailers = @async.now() - start
        raw.send([
          Headers(
            stream_id=1,
            fragment=raw.block([("x-note", "1")]),
            end_stream=true,
            end_headers=false,
            priority=None,
            padding=0,
          ),
        ])
        let goaway = raw.frames_until(start, is_goaway)
        let after = raw.frames_until(start, _ => false)
        inspect(
          [
            ..goaway.shown,
            "GOAWAY after at least 2000 ms: \{goaway.end_ms >= read}, less than a read timeout after the trailers began: \{goaway.end_ms - trailers < read}",
            "then: \{after.shown.length()} frames, \{after.how}, about a second after the GOAWAY: \{about_a_second(goaway.end_ms, after.end_ms, earliest=read)}",
            "Journal: \{smock.journal_once(1, within=0).length()} entries",
          ].join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|GOAWAY last=1 NO_ERROR
            #|GOAWAY after at least 2000 ms: true, less than a read timeout after the trailers began: true
            #|then: 0 frames, a FIN, about a second after the GOAWAY: true
            #|Journal: 0 entries
          ),
        )
      },
    )
    inspect(log_entries(stopped.logs), content=startup_only_h2c)
  })
}

///|
async test "h2c: nothing follows the GOAWAY NO_ERROR of a header block still open at the read timeout, though smock is writing a body to a client that does not read, and a delayed response and an event wait for that write: the requests of these two are in the Journal before the client reads again, that of the body once the connection has closed, and that of the open block never (#561)" {
  // docs/http2.md, Timeouts: with a header block "still open by then", "the
  // connection gets GOAWAY `NO_ERROR` and closes instead". The same
  // document, Streams that wait: a stream that is reset "stops waiting at
  // once, and gets no more of its response", and so does "every stream of a
  // connection that closes. Each such request is in the Journal, as a
  // request whose client goes away is." The request of the open block "never
  // reaches the Mocks, so it has no Journal entry" (Timeouts).
  //
  // The delays of 300 ms are over well before the read timeout. The DATA
  // frame that smock is writing goes out whole, before the GOAWAY. That
  // needs the socket's buffers to take less than the client grants; where
  // they take it all, every assertion here holds all the same
  // (`RawH2::from_goaway`).
  with_definitions(huge_definitions(waiting_stubs), dir => {
    let _ = with_smock(
      ["--dir", dir, "--port", "0", "--read-timeout-ms", "800"],
      smock => {
        let raw = smock.raw_h2(settings=false)
        defer raw.close()
        let before = raw.block_waiting()
        raw.send([
          Headers(
            stream_id=7,
            fragment=raw.block(request_fields("GET", "/fast", "localhost")),
            end_stream=true,
            end_headers=false,
            priority=None,
            padding=0,
          ),
        ])
        let waiting = smock.waiting_journaled(2)
        let out = [
          "the Journal's entries of the two that wait, before the client reads again:",
          ..waiting,
          "the connection:",
          ..raw.from_goaway(before),
          "the Journal:",
        ]
        let entries = smock.journal_once(3, within=patience_ms)
        entries.sort()
        out.append(entries)
        inspect(
          out.join("\n"),
          content=(
            #|the Journal's entries of the two that wait, before the client reads again:
            #|/late: stub "late", status 200
            #|/ticks: stub "ticks", status 200
            #|the connection:
            #|GOAWAY last=5 NO_ERROR
            #|closed
            #|the Journal:
            #|/huge: stub "huge", status 200
            #|/late: stub "late", status 200
            #|/ticks: stub "ticks", status 200
          ),
        )
      },
    )
  })
}

///|
async test "h2c: a connection with no stream gets GOAWAY NO_ERROR at the idle timeout, although its client sends PING, SETTINGS and WINDOW_UPDATE all along; a PING after it is read and not answered, and the connection ends with a FIN a second later" {
  with_definitions([("m.json", slow_uploads)], dir => {
    let stopped = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "10000", "--idle-timeout-ms",
        "1500",
      ],
      smock => {
        // PING, SETTINGS and WINDOW_UPDATE do not restart the idle timeout
        // (docs/http2.md, Timeouts), so the GOAWAY comes at it, which the
        // test allows up to 3 times. Timed from before smock can have
        // started its idle timeout. The third round is due 400 ms into it,
        // which leaves a busy machine about a second to answer it (#293).
        let idle = 1500L
        let start = @async.now()
        let raw = smock.raw_h2()
        defer raw.close()
        let ping = b"\x00\x00\x00\x00\x00\x00\x00\x02"
        // Every 200 ms, until the GOAWAY comes: each round is answered.
        let mut rounds = 0
        let goaway = for ;; {
          raw.send([
            Settings(params=[], ack=false),
            WindowUpdate(stream_id=0, increment=1),
            Ping(payload=ping, ack=false),
          ])
          let frames = raw.frames_until(start, frame => {
            frame is Ping(ack=true, ..) || is_goaway(frame)
          })
          if frames.shown is [.., last] && last.has_prefix("GOAWAY") {
            break frames
          }
          rounds += 1
          // A smock whose idle timeout these frames restart would answer
          // them for ever. A GOAWAY that comes after this would be too late
          // for the check below as well.
          guard frames.end_ms < 3 * idle else {
            fail(
              "no GOAWAY within 3 times the idle timeout, after \{rounds} rounds",
            )
          }
          @async.sleep(200)
        }
        raw.send([Ping(payload=ping, ack=false)])
        let after = raw.frames_until(start, _ => false)
        guard goaway.shown is [.., shown] else { fail("no GOAWAY") }
        inspect(
          [
            "rounds answered before it: \{rounds >= 3}",
            "\{shown}, after at least 1500 ms: \{goaway.end_ms >= idle}, within 3 times the idle timeout: \{goaway.end_ms < 3 * idle}",
            "then: \{after.shown.length()} frames, \{after.how}, about a second after the GOAWAY: \{about_a_second(goaway.end_ms, after.end_ms, earliest=idle)}",
          ].join("\n"),
          content=(
            #|rounds answered before it: true
            #|GOAWAY last=0 NO_ERROR, after at least 1500 ms: true, within 3 times the idle timeout: true
            #|then: 0 frames, a FIN, about a second after the GOAWAY: true
          ),
        )
      },
    )
    inspect(log_entries(stopped.logs), content=startup_only_h2c)
  })
}

///|
async test "h2c: a new stream restarts the idle timeout: a request still arriving at the idle deadline holds it off, and the idle timeout then runs from its response" {
  with_definitions([("m.json", slow_uploads)], dir => {
    let _ = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "10000", "--idle-timeout-ms",
        "1500",
      ],
      smock => {
        let idle = 1500L
        let start = @async.now()
        let raw = smock.raw_h2()
        defer raw.close()
        @async.sleep(500)
        // An upload that begins before the idle deadline and ends after it.
        // It has a second to begin in, so that a busy machine that holds the
        // test or smock up there does not end the connection (#293).
        raw.send([
          headers_frame(
            1,
            raw.block(request_fields("POST", "/upload", "localhost")),
            end_stream=false,
          ),
        ])
        @async.sleep(1300)
        // The idle timeout "runs again from the response that ends the last
        // stream in progress" (docs/http2.md, Timeouts), and that response
        // comes no sooner than the end of its request. So the GOAWAY comes
        // no sooner than the idle timeout after that end, timed from before
        // it was sent, so that a busy machine that reads the response late
        // does not make the timeout look short (#293). One that ran from the
        // connection's opening or from the stream's first frame would come
        // 1300 ms or more before that.
        let ending_ms = @async.now() - start
        raw.send([Data(stream_id=1, data=b"body", end_stream=true, padding=0)])
        let answered = raw.frames_until_stream_ends(1)
        let goaway = raw.frames_until(start, is_goaway)
        let after = raw.frames_until(start, _ => false)
        inspect(
          [
            answered,
            "---",
            ..goaway.shown,
            "no sooner than the idle timeout after the request ended, so not after the connection opened: \{goaway.end_ms >= ending_ms + idle}",
            "then \{after.how}",
          ].join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, smock-mock: m; via=default, date: <now>, content-length: 8]
            #|DATA 1 END_STREAM 8 octets
            #|---
            #|GOAWAY last=1 NO_ERROR
            #|no sooner than the idle timeout after the request ended, so not after the connection opened: true
            #|then a FIN
          ),
        )
      },
    )
  })
}

///|
async test "h2c: a field block that has begun holds off the idle timeout, so a read timeout longer than it gives the block the whole read timeout to arrive" {
  // The idle timeout runs until the preface comes, then until the HEADERS
  // frame, and the read timeout from that frame until the block ends. Each
  // leaves the client about a second, so that a busy machine that holds the
  // test or smock up there does not end the connection (#293).
  with_definitions([("m.json", slow_uploads)], dir => {
    let _ = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "2500", "--idle-timeout-ms",
        "1000",
      ],
      smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        let block = raw.block(request_fields("GET", "/fast", "localhost"))
        let half = block.length() / 2
        raw.send([
          Headers(
            stream_id=1,
            fragment=block[:half].to_owned(),
            end_stream=true,
            end_headers=false,
            priority=None,
            padding=0,
          ),
        ])
        // Past the idle timeout, within the read timeout.
        @async.sleep(1500)
        raw.send([
          Continuation(
            stream_id=1,
            fragment=block[half:].to_owned(),
            end_headers=true,
          ),
        ])
        inspect(
          raw.frames_until_stream_ends(1),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, smock-mock: m; via=default, date: <now>, content-length: 4]
            #|DATA 1 END_STREAM 4 octets
          ),
        )
      },
    )
  })
}

///|
async test "h2c: smock's own waits do not count: neither timeout runs while a delayed response waits, and the idle timeout runs from that response" {
  // The delay is longer than either timeout. The idle timeout runs until the
  // preface comes, then until the request. It is a second, so that a busy
  // machine that holds the test or smock up there does not end the
  // connection (#293). The request comes whole in one frame, so the client
  // has no read timeout to beat.
  let slow =
    #|{ "mocks": [{ "name": "m" }],
    #|  "stubs": [
    #|    { "id": "slow", "mock": "m", "request": { "path": "/slow" },
    #|      "response": { "status": 200, "body": "slow" },
    #|      "fault": { "delay": { "fixed": 1500 } } } ] }
  with_definitions([("m.json", slow)], dir => {
    let _ = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "300", "--idle-timeout-ms",
        "1000",
      ],
      smock => {
        // The idle timeout "runs again from the response that ends the last
        // stream in progress" (docs/http2.md, Timeouts). So the GOAWAY comes
        // no sooner than the delay and the idle timeout after the request,
        // timed from before it was sent, so that a busy machine that reads
        // the response late does not make the timeout look short (#293). The
        // test allows it up to 3 times the idle timeout after the response.
        let idle = 1000L
        let raw = smock.raw_h2()
        defer raw.close()
        let start = @async.now()
        raw.send([
          headers_frame(
            1,
            raw.block(request_fields("GET", "/slow", "localhost")),
          ),
        ])
        let answered = raw.frames_until_stream_ends(1)
        let answered_ms = @async.now() - start
        let goaway = raw.frames_until(start, is_goaway)
        inspect(
          [
            answered,
            "---",
            ..goaway.shown,
            "answered after the delay: \{answered_ms >= 1500}, GOAWAY no sooner than the idle timeout after it: \{goaway.end_ms >= 1500 + idle}, within 3 times it: \{goaway.end_ms - answered_ms < 3 * idle}",
          ].join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, smock-mock: m; via=default, date: <now>, content-length: 4]
            #|DATA 1 END_STREAM 4 octets
            #|---
            #|GOAWAY last=1 NO_ERROR
            #|answered after the delay: true, GOAWAY no sooner than the idle timeout after it: true, within 3 times it: true
          ),
        )
      },
    )
  })
}
