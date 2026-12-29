// Seam 2 tests of the drain of HTTP/2 connections on SIGTERM, over h2c:
// smock's first GOAWAY, which names the highest stream ID there is, and its
// PING; the final GOAWAY, naming the last stream smock received, once the
// client acknowledges the PING or a second later; the streams that finish
// and those the client sends again elsewhere; and the close after the
// GOAWAY, or at the drain timeout.

///|
/// Whether `frame` is the PING smock sends, not an acknowledgement.
fn is_ping(frame : @http2.Frame) -> Bool {
  frame is Ping(ack=false, ..)
}

///|
async test "h2c: on SIGTERM, a connection with no stream in progress gets GOAWAY NO_ERROR naming 2^31-1 and a PING; then the final GOAWAY, naming the last stream received, once the client acknowledges the PING, or a second later when it does not; and a FIN a second after that, before the drain timeout" {
  with_definitions([("m.json", drain_defs)], dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "10000"],
      smock => {
        let acking = smock.raw_h2()
        defer acking.close()
        let silent = smock.raw_h2()
        defer silent.close()
        // A stream answered first on each, so that the final GOAWAY names
        // it.
        for raw in [acking, silent] {
          raw.send([
            headers_frame(
              1,
              raw.block(request_fields("GET", "/fast", "localhost")),
            ),
          ])
          let _ = raw.frames_until_stream_ends(1)
        }
        // docs/http2.md, The drain: the first GOAWAY and the PING come
        // first, as the frames show; the final GOAWAY comes once the client
        // answers the PING, so before the second after the first GOAWAY in
        // which smock waits for that answer (less 200 ms, in case the test
        // reads the PING late); the connection closes "about two seconds
        // after SIGTERM at the latest", which the test allows up to 3 times;
        // and smock exits before the drain timeout. No step comes sooner
        // than its second either: that of the final GOAWAY runs from SIGTERM
        // at the earliest, and that of the close from the acknowledgement,
        // sent once the PING is read, or from the end of the first second,
        // whichever is sooner: smock does not wait longer for a test that a
        // busy machine holds up before it reads the PING (#293).
        let drain = 10000L
        let start = @async.now()
        smock.terminate()
        let (acked, unacked) = @async.with_task_group(group => {
          let acked = group.spawn(() => {
            let warned = acking.frames_until_ping_acked(start)
            let told = acking.frames_until(start, is_goaway)
            let after = acking.frames_until(start, _ => false)
            [
              "a client that acknowledges the PING:",
              ..warned.shown,
              ..told.shown,
              "at once after the acknowledgement, before the second's wait is over: \{told.end_ms - warned.end_ms < 800}",
              "then: \{after.shown.length()} frames, \{after.how}, about a second after the final GOAWAY: \{about_a_second(told.end_ms, after.end_ms, earliest=warned.end_ms.min(1000))}",
              "closed within 3 times the two seconds: \{after.end_ms < 3 * 2000}",
            ]
          })
          let unacked = group.spawn(() => {
            let warned = silent.frames_until(start, is_ping)
            let told = silent.frames_until(start, is_goaway)
            let after = silent.frames_until(start, _ => false)
            [
              "a client that does not:",
              ..warned.shown,
              ..told.shown,
              "about a second after the PING: \{about_a_second(warned.end_ms, told.end_ms, earliest=0)}",
              "then: \{after.shown.length()} frames, \{after.how}, about a second after the final GOAWAY: \{about_a_second(told.end_ms, after.end_ms, earliest=1000)}",
              "closed within 3 times the two seconds: \{after.end_ms < 3 * 2000}",
            ]
          })
          (acked.wait(), unacked.wait())
        })
        let status = smock.exited()
        let exited = @async.now() - start
        inspect(
          [
            ..acked,
            ..unacked,
            "exit status \{status}, before the drain timeout: \{exited < drain}",
          ].join("\n"),
          content=(
            #|a client that acknowledges the PING:
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|GOAWAY last=1 NO_ERROR
            #|at once after the acknowledgement, before the second's wait is over: true
            #|then: 0 frames, a FIN, about a second after the final GOAWAY: true
            #|closed within 3 times the two seconds: true
            #|a client that does not:
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|GOAWAY last=1 NO_ERROR
            #|about a second after the PING: true
            #|then: 0 frames, a FIN, about a second after the final GOAWAY: true
            #|closed within 3 times the two seconds: true
            #|exit status 0, before the drain timeout: true
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
async test "h2c: of requests sent continuously while SIGTERM arrives, each is answered or above the final GOAWAY's last stream ID, and none ends in a connection reset" {
  with_definitions([("m.json", drain_defs)], dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "10000"],
      smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        // A client that sends a request every 20 ms and reads nothing
        // meanwhile, so that it neither sees the GOAWAYs nor acknowledges
        // the PING: ten requests before SIGTERM, then more for 1.5 s.
        let sent = []
        let mut signalled = None
        for i = 0; ; i = i + 1 {
          if i == 10 {
            smock.terminate()
            signalled = Some((@async.now(), 2 * i + 1))
          }
          if signalled is Some((at, _)) && @async.now() - at >= 1500 {
            break
          }
          let stream = 2 * i + 1
          raw.send([
            headers_frame(
              stream,
              raw.block(request_fields("GET", "/fast", "localhost")),
            ),
          ])
          sent.push(stream)
          @async.sleep(20)
        }
        guard signalled is Some((_, first_after)) else { fail("no SIGTERM") }
        let answered = []
        let goaways = []
        let reset = []
        let frames = raw.frames_until(@async.now(), frame => {
          match frame {
            Data(stream_id~, end_stream=true, ..) => answered.push(stream_id)
            GoAway(last_stream_id~, ..) => goaways.push(last_stream_id)
            RstStream(stream_id~, ..) => reset.push(stream_id)
            _ => ()
          }
          false
        })
        guard goaways is [0x7FFF_FFFF, last] else {
          fail(
            "GOAWAY frames naming \{goaways.map(id => id.to_string()).join(", ")}",
          )
        }
        let below = sent.filter(stream => stream <= last)
        let above = sent.filter(stream => stream > last)
        inspect(
          [
            "two GOAWAYs, the final naming a stream the client sent: \{sent.contains(last)}",
            "every stream up to it answered: \{answered == below}",
            "some of them sent after SIGTERM: \{last >= first_after}",
            "some streams above it: \{above.length() > 0}, none of them answered: \{answered.iter().all(stream => stream <= last)}",
            "streams reset: \{reset.length()}",
            "then \{frames.how}",
          ].join("\n"),
          content=(
            #|two GOAWAYs, the final naming a stream the client sent: true
            #|every stream up to it answered: true
            #|some of them sent after SIGTERM: true
            #|some streams above it: true, none of them answered: true
            #|streams reset: 0
            #|then a FIN
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
/// The frames of `frames` that are not DATA, as `render_frame` shows them.
fn Frames::besides_data(self : Frames) -> Array[String] {
  self.shown.filter(shown => !shown.has_prefix("DATA "))
}

///|
/// How many DATA frames `frames` hold.
fn Frames::data_count(self : Frames) -> Int32 {
  self.shown.filter(shown => shown.has_prefix("DATA ")).length()
}

///|
async test "h2c: an event stream goes on through the drain until it ends, after both GOAWAYs, and its connection then closes with a FIN a second later, before the drain timeout" {
  with_definitions([("m.json", drain_defs)], dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "10000"],
      smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        // The connection closes a second after the stream ends, "as after
        // any GOAWAY with NO_ERROR" (docs/http2.md, The drain, step 4), and
        // the stream ends no sooner than its ten delays of 100 ms after the
        // request. smock exits before the drain timeout.
        let drain = 10000L
        let start = @async.now()
        // Ten events, one every 100 ms.
        raw.send([
          headers_frame(
            1,
            raw.block(request_fields("GET", "/brief", "localhost")),
          ),
        ])
        let _ = raw.frames_until(start, frame => frame is Headers(..))
        @async.sleep(settle_ms)
        smock.terminate()
        let warned = raw.frames_until_ping_acked(start)
        let told = raw.frames_until(start, is_goaway)
        let rest = raw.frames_until(start, frame => {
          frame is Data(stream_id=1, end_stream=true, ..)
        })
        let after = raw.frames_until(start, _ => false)
        let status = smock.exited()
        let exited = @async.now() - start
        let events = warned.data_count() + told.data_count() + rest.data_count()
        inspect(
          [
            ..warned.besides_data(),
            ..told.besides_data(),
            ..rest.besides_data(),
            "events: \{events}, the last ending the stream: \{rest.shown is [.., "DATA 1 END_STREAM 12 octets"]}, about a second after the request: \{rest.end_ms >= 900}",
            "then: \{after.shown.length()} frames, \{after.how}, about a second after the stream ended: \{about_a_second(rest.end_ms, after.end_ms, earliest=1000)}",
            "exit status \{status}, before the drain timeout: \{exited < drain}",
          ].join("\n"),
          content=(
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|GOAWAY last=1 NO_ERROR
            #|events: 10, the last ending the stream: true, about a second after the request: true
            #|then: 0 frames, a FIN, about a second after the stream ended: true
            #|exit status 0, before the drain timeout: true
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
async test "h2c: an event stream that outlasts the drain timeout goes on until the drain timeout cuts its connection, which is counted in connectionsCut" {
  with_definitions([("m.json", drain_defs)], dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "1500"],
      smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        // A hundred events, one every 100 ms.
        raw.send([
          headers_frame(
            1,
            raw.block(request_fields("GET", "/ticks", "localhost")),
          ),
        ])
        let _ = raw.frames_until(@async.now(), frame => frame is Headers(..))
        @async.sleep(settle_ms)
        // At the drain timeout, what is still open is cut (docs/http2.md,
        // The drain). The test allows up to 3 times it.
        let drain = 1500L
        let start = @async.now()
        smock.terminate()
        let warned = raw.frames_until_ping_acked(start)
        let rest = raw.frames_until(start, _ => false)
        inspect(
          [
            ..warned.besides_data(),
            ..rest.besides_data(),
            "events during the drain: \{warned.data_count() + rest.data_count() >= 10}, none ending the stream: \{!rest.shown.iter().any(shown => shown.contains("END_STREAM"))}",
            "cut at the drain timeout: \{rest.end_ms >= drain && rest.end_ms < 3 * drain}",
          ].join("\n"),
          content=(
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|GOAWAY last=1 NO_ERROR
            #|events during the drain: true, none ending the stream: true
            #|cut at the drain timeout: true
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":1500}
        #|{"level":"info","msg":"drain ended","connectionsCut":1}
      ),
    )
  })
}

///|
async test "h2c: the acknowledgement of the drain's PING answers a PING smock sent, so it is not among the frames that do no work: a client already at their bound still gets the final GOAWAY" {
  with_definitions([("m.json", drain_defs)], dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "10000"],
      smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        let start = @async.now()
        let opened = raw.frames_until(start, frame => {
          frame is Settings(ack=true, ..)
        })
        smock.terminate()
        let payload = Ref(b"")
        let warned = raw.frames_until(start, frame => {
          guard frame is Ping(payload=p, ack=false) else { return false }
          payload.val = p
          true
        })
        // With the client's SETTINGS, 99 PINGs are 100 frames that do no
        // work within a second, the bound; the acknowledgement follows.
        raw.send([..times(ping, 99), Ping(payload=payload.val, ack=true)])
        let told = raw.frames_until(start, is_goaway)
        let after = raw.frames_until(start, _ => false)
        inspect(
          [
            ..opened.shown,
            ..warned.shown,
            runs(told.shown),
            "then: \{after.shown.length()} frames, \{after.how}",
          ].join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|PING ACK x99
            #|GOAWAY last=0 NO_ERROR
            #|then: 0 frames, a FIN
          ),
        )
      },
    )
    inspect(defence_entries(stopped.logs), content="")
  })
}

///|
async test "h2c: a connection whose preface is still arriving when SIGTERM comes drains as any other once the rest arrives: it gets GOAWAY naming 2^31-1 and a PING, the request it sends with the rest is answered, and the final GOAWAY names it" {
  with_definitions([("m.json", drain_defs)], dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "10000"],
      smock => {
        let raw = smock.raw_h2(preface=false)
        defer raw.close()
        let preface = @http2.preface
        raw.send_bytes(preface[:12].to_owned())
        @async.sleep(settle_ms)
        smock.terminate()
        // smock drains from when /readyz fails.
        let draining = wait_for(patience_ms, () => {
          if smock.probes().contains("/readyz: 503") {
            Some(())
          } else {
            None
          }
        })
        guard draining is Some(_) else { fail("smock did not drain in time") }
        let start = @async.now()
        // The rest of the preface, the client's SETTINGS and a request, in
        // one write.
        raw.send_bytes(
          preface[12:].to_owned() +
          @http2.Frame::Settings(params=[], ack=false).encode() +
          raw.get(1, "/fast").encode(),
        )
        // docs/http2.md, The drain: "The connection, idle or not, gets
        // GOAWAY with NO_ERROR and the highest stream ID there is, 2^31-1,
        // then a PING", and "the streams it has already sent, which smock
        // may not have received yet, are still served" (step 1); the second
        // GOAWAY "names the last stream it received" (step 2). It does not
        // say whether a response comes before the first GOAWAY or after
        // it, so the frames of the stream are shown apart.
        //
        // The first GOAWAY follows the rest of the preface, so it comes
        // after `start`. The final one comes once the client, which has read
        // the PING, acknowledges it, or a second after the first, whichever
        // is sooner, and the close a second after that.
        let warned = raw.frames_until_ping_acked(start)
        let told = raw.frames_until(start, is_goaway)
        let after = raw.frames_until(start, _ => false)
        let frames = [..warned.shown, ..told.shown]
        let on_stream = (shown : String) => {
          shown.has_prefix("HEADERS 1 ") || shown.has_prefix("DATA 1 ")
        }
        inspect(
          [
            "the connection:",
            ..frames.filter(shown => !on_stream(shown)),
            "the stream:",
            ..frames.filter(on_stream),
            "then: \{after.shown.length()} frames, \{after.how}, about a second after the final GOAWAY: \{about_a_second(told.end_ms, after.end_ms, earliest=warned.end_ms.min(1000))}",
            "exit status \{smock.exited()}",
          ].join("\n"),
          content=(
            #|the connection:
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|GOAWAY last=1 NO_ERROR
            #|the stream:
            #|HEADERS 1 END_HEADERS [:status: 200, smock-mock: m; via=default, date: <now>, content-length: 4]
            #|DATA 1 END_STREAM 4 octets
            #|then: 0 frames, a FIN, about a second after the final GOAWAY: true
            #|exit status 0
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
async test "h2c: SIGTERM while a connection closes after the GOAWAY of a close Fault brings it no other GOAWAY and no PING: it closes with a FIN a second after that GOAWAY, as without the drain, and smock exits with status 0" {
  // docs/http2.md, The drain, step 1: "A connection that is already closing
  // after a GOAWAY gets no other GOAWAY and no PING". The first GOAWAY of a
  // drain would name 2^31-1, and RFC 9113, section 6.8, says "Endpoints MUST
  // NOT increase the value they send in the last stream identifier".
  //
  // SIGTERM comes within the second for which smock reads on after the
  // GOAWAY. Were it later, the connection would have closed before the
  // drain, and every assertion here holds all the same.
  with_definitions(fault_definitions(), dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "10000"],
      smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        let start = @async.now()
        raw.send([raw.get(1, "/close")])
        let goaway = raw.frames_until(start, is_goaway)
        smock.terminate()
        let after = raw.frames_until(start, _ => false)
        inspect(
          [
            ..goaway.shown,
            "SIGTERM, then: \{after.shown.length()} frames, \{after.how}, about a second after the GOAWAY: \{about_a_second(goaway.end_ms, after.end_ms, earliest=0)}",
            "exit status \{smock.exited()}",
          ].join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|GOAWAY last=1 NO_ERROR
            #|SIGTERM, then: 0 frames, a FIN, about a second after the GOAWAY: true
            #|exit status 0
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
/// `lines`, which `RawH2::unblock_huge` returned, without each line of
/// `early` that comes before the line `last`. A run of DATA that only such
/// lines parted is one line again.
fn without_before(
  lines : Array[String],
  early : Array[String],
  last : String,
) -> Array[String] {
  let end = lines.search(last).unwrap_or(0)
  let out = []
  for i, line in lines {
    if i >= end || !(early.contains(line) || out.last() == Some(line)) {
      out.push(line)
    }
  }
  out
}

///|
async test "h2c: a close Fault while the first GOAWAY of the drain waits for a client that does not read, or a connection error after that GOAWAY and before the final one is due, ends the connection with its own GOAWAY: once the client reads again, no other GOAWAY and no PING follow it, and the connection closes" {
  // docs/http2.md, The drain, step 1: "A connection that is already closing
  // after a GOAWAY gets no other GOAWAY and no PING, since no GOAWAY may
  // name a higher stream ID than one before it". The same document, Faults,
  // `close`: "GOAWAY with NO_ERROR, naming the highest stream the client has
  // opened, then nothing more"; and Connection errors: "smock then sends
  // GOAWAY with the error code RFC 9113 gives, and closes the connection".
  // RFC 9113, section 6.9, of a WINDOW_UPDATE with an increment of 0:
  // "errors on the connection flow-control window MUST be treated as a
  // connection error", of type PROTOCOL_ERROR.
  //
  // Two clients do not read, each while stream 1's task writes to it:
  //
  // - `faulted` stops before SIGTERM, so the first GOAWAY of the drain
  //   waits for that write, and so does that of the Fault it asks for then;
  // - `failed` has the first GOAWAY and the PING, stops after them, and
  //   sends a WINDOW_UPDATE of 0, whose GOAWAY waits for that write. A
  //   second after the PING, which it does not answer, the final GOAWAY is
  //   due on a connection that has failed.
  //
  // That needs the socket's buffers to take less than each client grants.
  // Where they take it all, or smock is slow, GOAWAYs of the drain go out
  // before that of the Fault or of the error. That is as right, so they are
  // left out of what the test shows when they come before it.
  let close =
    #|{ "id": "close", "mock": "m", "request": { "path": "/close" },
    #|  "response": { "status": 200, "body": "never sent" },
    #|  "fault": { "connection": { "kind": "close" } } }
  with_definitions(huge_definitions([close]), dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "10000"],
      smock => {
        let faulted = smock.raw_h2(settings=false)
        defer faulted.close()
        let failed = smock.raw_h2(settings=false)
        defer failed.close()
        let on_faulted = [faulted.begin_huge([faulted.get(1, "/huge")])]
        let on_failed = [failed.begin_huge([failed.get(1, "/huge")])]
        let faulted_granted = faulted.block_huge()
        @async.sleep(300)
        smock.terminate()
        // smock starts the drain of all its connections at once, so it has
        // started that of `faulted` once `failed` has its PING.
        on_failed.push(failed.runs_until(is_ping))
        faulted.send([faulted.get(3, "/close")])
        let failed_granted = failed.block_huge()
        @async.sleep(300)
        failed.send([WindowUpdate(stream_id=0, increment=0)])
        // Until more than a second after the PING.
        @async.sleep(1000)
        on_faulted.append(
          without_before(
            faulted.unblock_huge(faulted_granted, frame => {
              frame is GoAway(last_stream_id=3, ..)
            }),
            ["GOAWAY last=2147483647 NO_ERROR", "PING"],
            "GOAWAY last=3 NO_ERROR",
          ),
        )
        let after = faulted.frames_until(@async.now(), _ => false)
        on_faulted.push("then: \{after.shown.length()} frames, \{after.how}")
        on_failed.append(
          without_before(
            failed.unblock_huge(failed_granted, _ => false),
            ["GOAWAY last=1 NO_ERROR"],
            "GOAWAY last=1 PROTOCOL_ERROR",
          ),
        )
        inspect(
          [
            "a close Fault while the first GOAWAY waits:",
            ..on_faulted,
            "a connection error, then the final GOAWAY due:",
            ..on_failed,
            "exit status \{smock.exited()}",
          ].join("\n"),
          content=(
            #|a close Fault while the first GOAWAY waits:
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 9000000]
            #|DATA 1: 4 frames, 65535 octets
            #|DATA 1: whole frames, some of the 8000000 octets granted
            #|GOAWAY last=3 NO_ERROR
            #|then: 0 frames, a FIN
            #|a connection error, then the final GOAWAY due:
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, date: <now>, content-length: 9000000]
            #|DATA 1: 4 frames, 65535 octets
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|DATA 1: whole frames, some of the 8000000 octets granted
            #|GOAWAY last=1 PROTOCOL_ERROR
            #|closed
            #|exit status 0
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
async test "h2c: the drain sends no GOAWAY and no PING after the GOAWAY of an error or a defence, though its client does not read for a while: not its first GOAWAY, which waits when a WINDOW_UPDATE of 0 or a flood of PRIORITY frames comes, nor the final one, which comes due after a frame that is too large (#558)" {
  // RFC 9113, section 6.8: "Endpoints MUST NOT increase the value they send
  // in the last stream identifier". docs/http2.md, The drain, step 1: "A
  // connection that is already closing after a GOAWAY gets no other GOAWAY
  // and no PING, since no GOAWAY may name a higher stream ID than one before
  // it".
  //
  // The GOAWAY each connection gets is from the same document, Connection
  // errors: "smock then sends GOAWAY with the error code RFC 9113 gives, and
  // closes the connection", which for a WINDOW_UPDATE of 0 on the connection
  // is PROTOCOL_ERROR (RFC 9113, section 6.9); "A frame larger than 16,384
  // octets [...] gets `FRAME_SIZE_ERROR`"; and "A connection that a defence
  // closes with GOAWAY gets `ENHANCE_YOUR_CALM`", as for more than 100
  // frames that do no work in one second, PRIORITY frames among them
  // (Defences).
  //
  // Three clients do not read, each while stream 1's task writes to it:
  //
  // - `broken` and `flooding` stop before SIGTERM, so the first GOAWAY of the
  //   drain waits for that write, and then so does that of the WINDOW_UPDATE
  //   of 0 or of the 101 PRIORITY frames;
  // - `oversized` has the first GOAWAY and the PING, stops after them, and
  //   sends the header of a frame of 16,385 octets, whose GOAWAY waits for
  //   that write. The final GOAWAY is due a second after the PING, which it
  //   does not answer.
  //
  // That needs the socket's buffers to take less than each client grants.
  // Where they take it all, or smock is slow, GOAWAYs of the drain go out
  // before that of the error or the defence. That is as right, so they are
  // left out of what the test shows when they come before it. Nothing comes
  // after it, no more of the body either: "The connection's streams in
  // progress end with that GOAWAY" (Defences, #561).
  with_definitions(huge_definitions([]), dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "10000"],
      smock => {
        let broken = smock.raw_h2(settings=false)
        defer broken.close()
        let flooding = smock.raw_h2(settings=false)
        defer flooding.close()
        let oversized = smock.raw_h2(settings=false)
        defer oversized.close()
        for raw in [broken, flooding, oversized] {
          let _ = raw.begin_huge([raw.get(1, "/huge")])
        }
        let broken_granted = broken.block_huge()
        let flooding_granted = flooding.block_huge()
        @async.sleep(300)
        smock.terminate()
        // smock starts the drain of all its connections at once, so it has
        // started those of the other two once `oversized` has its PING.
        let warned = oversized.runs_until(is_ping)
        let oversized_granted = oversized.block_huge()
        broken.send([WindowUpdate(stream_id=0, increment=0)])
        let priority : @http2.Frame = Priority(stream_id=1, priority={
          exclusive: false,
          stream_dependency: 0,
          weight: 16,
        })
        flooding.send(times(priority, 101))
        @async.sleep(300)
        let head : @http2.FrameHeader = {
          length: 16385,
          ftype: @http2.frame_data,
          flags: 0,
          stream_id: 1,
        }
        oversized.send_bytes(head.encode())
        // Until more than a second after the PING.
        @async.sleep(1000)
        // What `raw` gets once its client reads again, whose own GOAWAY is
        // the line `own`.
        let rest = async fn(raw : RawH2, granted : String, own : String) {
          without_before(
            raw.unblock_huge(granted, _ => false),
            [
              "GOAWAY last=2147483647 NO_ERROR", "PING", "GOAWAY last=1 NO_ERROR",
            ],
            own,
          )
        }
        inspect(
          [
            "a WINDOW_UPDATE of 0 while the first GOAWAY waits:",
            ..rest(broken, broken_granted, "GOAWAY last=1 PROTOCOL_ERROR"),
            "a flood of PRIORITY frames while the first GOAWAY waits:",
            ..rest(
              flooding, flooding_granted, "GOAWAY last=1 ENHANCE_YOUR_CALM",
            ),
            "the first GOAWAY, then a frame that is too large, then the final GOAWAY due:",
            warned,
            ..rest(
              oversized, oversized_granted, "GOAWAY last=1 FRAME_SIZE_ERROR",
            ),
            "exit status \{smock.exited()}",
          ].join("\n"),
          content=(
            #|a WINDOW_UPDATE of 0 while the first GOAWAY waits:
            #|DATA 1: whole frames, some of the 8000000 octets granted
            #|GOAWAY last=1 PROTOCOL_ERROR
            #|closed
            #|a flood of PRIORITY frames while the first GOAWAY waits:
            #|DATA 1: whole frames, some of the 8000000 octets granted
            #|GOAWAY last=1 ENHANCE_YOUR_CALM
            #|closed
            #|the first GOAWAY, then a frame that is too large, then the final GOAWAY due:
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|DATA 1: whole frames, some of the 8000000 octets granted
            #|GOAWAY last=1 FRAME_SIZE_ERROR
            #|closed
            #|exit status 0
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
async test "h2c: a close Fault on a request that ends after the final GOAWAY of the drain sends its own GOAWAY NO_ERROR, which names the same stream, and the connection closes with a FIN a second later" {
  with_definitions(fault_definitions(), dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--drain-timeout-ms", "10000"],
      smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        // A request still arriving when the drain starts.
        raw.send([
          headers_frame(
            1,
            raw.block(request_fields("POST", "/close", "localhost")),
            end_stream=false,
          ),
          fence,
        ])
        let _ = raw.frames_until_ping_ack()
        let start = @async.now()
        smock.terminate()
        let warned = raw.frames_until_ping_acked(start)
        let told = raw.frames_until(start, is_goaway)
        // docs/http2.md, The drain, step 3: "The streams up to that ID
        // finish". The same document, Faults, `close`: "GOAWAY with
        // NO_ERROR, naming the highest stream the client has opened, then
        // nothing more", and the connection closes "after a second".
        raw.send([Data(stream_id=1, data=b"late", end_stream=true, padding=0)])
        let fault = raw.frames_until(start, is_goaway)
        let after = raw.frames_until(start, _ => false)
        inspect(
          [
            ..warned.shown,
            ..told.shown,
            "--- the request ends",
            ..fault.shown,
            "then: \{after.shown.length()} frames, \{after.how}, about a second after that GOAWAY: \{about_a_second(fault.end_ms, after.end_ms, earliest=told.end_ms)}",
            "exit status \{smock.exited()}",
          ].join("\n"),
          content=(
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|GOAWAY last=1 NO_ERROR
            #|--- the request ends
            #|GOAWAY last=1 NO_ERROR
            #|then: 0 frames, a FIN, about a second after that GOAWAY: true
            #|exit status 0
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
async test "h2c: a request that reaches its read timeout between the drain's PING, which the client does not acknowledge, and the final GOAWAY is reset with CANCEL, alone: the final GOAWAY still comes a second after the PING, and the connection closes with a FIN a second later" {
  with_definitions([("m.json", drain_defs)], dir => {
    let stopped = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "200", "--drain-timeout-ms",
        "10000",
      ],
      smock => {
        let raw = smock.raw_h2()
        defer raw.close()
        // A request that never ends.
        raw.send([
          headers_frame(
            1,
            raw.block(request_fields("POST", "/fast", "localhost")),
            end_stream=false,
          ),
          fence,
        ])
        let _ = raw.frames_until_ping_ack()
        let start = @async.now()
        smock.terminate()
        let warned = raw.frames_until(start, is_ping)
        let told = raw.frames_until(start, frame => {
          frame is GoAway(last_stream_id=1, ..)
        })
        let after = raw.frames_until(start, _ => false)
        // docs/http2.md, Timeouts: a stream whose request has not all
        // arrived within the read timeout "gets RST_STREAM CANCEL"; and The
        // drain, step 2: "When no answer comes, it sends it a second after
        // the first."
        //
        // The read timeout began before that second, and ends at least 800 ms
        // before it does, so the reset comes before the final GOAWAY, even
        // where a busy machine holds smock up for a while (#293). Were
        // SIGTERM later than the read timeout, the reset would come before
        // the first GOAWAY too, which is as right, so it is shown apart.
        let frames = [..warned.shown, ..told.shown]
        let reset = "RST_STREAM 1 CANCEL"
        inspect(
          [
            "the connection:",
            ..frames.filter(shown => shown != reset),
            "the stream, before the final GOAWAY:",
            ..frames.filter(shown => shown == reset),
            "the final GOAWAY about a second after the PING: \{about_a_second(warned.end_ms, told.end_ms, earliest=0)}",
            "then: \{after.shown.length()} frames, \{after.how}, about a second after the final GOAWAY: \{about_a_second(told.end_ms, after.end_ms, earliest=1000)}",
            "exit status \{smock.exited()}",
          ].join("\n"),
          content=(
            #|the connection:
            #|GOAWAY last=2147483647 NO_ERROR
            #|PING
            #|GOAWAY last=1 NO_ERROR
            #|the stream, before the final GOAWAY:
            #|RST_STREAM 1 CANCEL
            #|the final GOAWAY about a second after the PING: true
            #|then: 0 frames, a FIN, about a second after the final GOAWAY: true
            #|exit status 0
          ),
        )
      },
    )
    inspect(
      drain_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}
