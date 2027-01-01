// Seam 2 tests of HTTP/2 on the plain port by prior knowledge (h2c): the
// preface check, the mapping of a stream onto the engine's request, the
// response written on the stream, and what stays HTTP/1.1.

///|
async test "h2c: a request is answered by the Stub of the Mock its :authority names, and is in the Journal as HTTP/2, with its target and Host and no pseudo-header fields, once the response is read" {
  with_definitions(two_mocks(default=false), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let out = []
      for host in ["orders.example.com", "users.example.com"] {
        let response = client.request("GET", "/x?a=1", authority=host, headers=[
          ("accept", "text/plain"),
        ])
        out.push(response.render())
        let (status, journal) = smock.journal()
        out.push("journal: \{status}")
        guard journal is Object({ "entries": Array([.., last]), .. }) else {
          fail("no entries: \{journal.stringify()}")
        }
        out.push(journal_shown(last).stringify())
      }
      inspect(
        out.join("\n"),
        content=(
          #|200
          #|date: <now>
          #|content-length: 11
          #|
          #|from orders
          #|journal: 200
          #|{"seq":1,"receivedAt":"<time>","durationMs":"<ms>","session":null,"host":"orders.example.com","mock":"orders","viaDefault":false,"digest":"<digest>","request":{"method":"GET","target":"/x?a=1","version":"HTTP/2","headers":[{"name":"accept","value":"text/plain"}],"body":{"encoding":"utf-8","data":"","size":0,"truncated":false}},"stub":"orders-x","stubSource":"file","scenario":null,"responseIndex":null,"crud":null,"variablesWritten":[],"dataWritten":[],"dataError":null,"nearMiss":null,"status":200,"fault":null,"templateError":null}
          #|200
          #|date: <now>
          #|content-length: 10
          #|
          #|from users
          #|journal: 200
          #|{"seq":2,"receivedAt":"<time>","durationMs":"<ms>","session":null,"host":"users.example.com","mock":"users","viaDefault":false,"digest":"<digest>","request":{"method":"GET","target":"/x?a=1","version":"HTTP/2","headers":[{"name":"accept","value":"text/plain"}],"body":{"encoding":"utf-8","data":"","size":0,"truncated":false}},"stub":"users-x","stubSource":"file","scenario":null,"responseIndex":null,"crud":null,"variablesWritten":[],"dataWritten":[],"dataError":null,"nearMiss":null,"status":200,"fault":null,"templateError":null}
        ),
      )
    })
  })
}

///|
async test "h2c: a request body larger than the initial windows arrives in full, since smock hands back the DATA octets it takes" {
  with_definitions([("files.json", uploads)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let body = Bytes::make(100_000, b'a')
      let response = client.request(
        "POST",
        "/upload",
        authority="localhost",
        body~,
      )
      let (_, journal) = smock.journal()
      guard journal
        is Object(
          {
            "entries": [
              Object(
                {
                  "request": Object(
                    { "body": Object({ "size": size, .. }), .. },
                  ),
                  ..
                },
              ),
            ],
            ..
          },
        ) else {
        fail("not one entry: \{journal.stringify()}")
      }
      inspect(
        "\{response.render()}\nsize in the Journal: \{size.stringify()}",
        content=(
          #|201
          #|smock-mock: files; via=default
          #|date: <now>
          #|content-length: 6
          #|
          #|stored
          #|size in the Journal: 100000
        ),
      )
    })
  })
}

///|
async test "h2c: a preface split across reads is still HTTP/2" {
  with_definitions(two_mocks(default=false), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c(preface_in=5)
      defer client.close()
      let response = client.request("GET", "/x", authority="orders.example.com")
      inspect(
        response.render(),
        content=(
          #|200
          #|date: <now>
          #|content-length: 11
          #|
          #|from orders
        ),
      )
    })
  })
}

///|
async test "h2c: a near-preface, any other first octets and Upgrade: h2c stay HTTP/1.1 on the plain port, and the preface on the admin port gets 505" {
  with_definitions([("users.json", any_method)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let out = []
      let exchange = async fn(label : String, parts : Array[String]) {
        let conn = smock.connect()
        defer conn.close()
        for i, part in parts {
          if i > 0 {
            @async.sleep(50)
          }
          conn.write(part)
        }
        out.push("\{label}: \{status_line(read_response(conn))}")
      }
      // Proper prefixes of the preface, then octets that differ: the HTTP/1.1
      // codec answers them, here refusing PRI with an asterisk-form target,
      // which only OPTIONS may have.
      exchange("PRI * HTTP/1.1, in two reads", [
        "PRI * HTTP/", "1.1\r\nHost: localhost\r\n\r\n",
      ])
      exchange("the preface with its last octet changed", [
        "PRI * HTTP/2.0\r\n\r\nSM\r\n\r", "X",
      ])
      // Requests whose first octet is P, and any other.
      exchange("PUT", ["PUT /users/1 HTTP/1.1\r\nHost: localhost\r\n\r\n"])
      exchange("POST", [
        "POST /users/1 HTTP/1.1\r\nHost: localhost\r\nContent-Length: 0\r\n\r\n",
      ])
      exchange("GET", ["GET /users/1 HTTP/1.1\r\nHost: localhost\r\n\r\n"])
      // The upgrade is ignored, and the connection stays HTTP/1.1.
      let conn = smock.connect()
      defer conn.close()
      conn.write(
        "GET /users/1 HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade, HTTP2-Settings\r\nUpgrade: h2c\r\nHTTP2-Settings: AAMAAABkAARAAAAAAAIAAAAA\r\n\r\n",
      )
      out.push("Upgrade: h2c: \{status_line(read_response(conn))}")
      conn.write("GET /users/1 HTTP/1.1\r\nHost: localhost\r\n\r\n")
      out.push(
        "then on the same connection: \{status_line(read_response(conn))}",
      )
      // The admin port never looks for the preface.
      let admin = PlainConn(
        @socket.Tcp::connect(
          @socket.Addr::parse("127.0.0.1:\{smock.admin_port}"),
        ),
      )
      defer admin.close()
      admin.write(
        @http2.preface + @http2.Frame::Settings(params=[], ack=false).encode(),
      )
      let response = read_response(admin)
      guard response.split_once("\n\n") is Some((_, body)) else {
        fail("no response to the preface on the admin port: \{response}")
      }
      out.push(
        "the preface on the admin port: \{status_line(response)}, \{body}",
      )
      inspect(
        out.join("\n"),
        content=(
          #|PRI * HTTP/1.1, in two reads: HTTP/1.1 400 Bad Request
          #|the preface with its last octet changed: HTTP/1.1 505 HTTP Version Not Supported
          #|PUT: HTTP/1.1 200 OK
          #|POST: HTTP/1.1 200 OK
          #|GET: HTTP/1.1 200 OK
          #|Upgrade: h2c: HTTP/1.1 200 OK
          #|then on the same connection: HTTP/1.1 200 OK
          #|the preface on the admin port: HTTP/1.1 505 HTTP Version Not Supported, {"error":"http_version_not_supported","message":"the request is not HTTP/1.0 or HTTP/1.1","warnings":[]}
        ),
      )
    })
  })
}

///|
async test "h2c: a lone P, and a proper prefix of the preface, then a stall, are cut at the read timeout, which runs from the first octet" {
  with_definitions([("users.json", any_method)], dir => {
    let _ = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "300", "--idle-timeout-ms",
        "10000",
      ],
      smock => {
        let out = []
        // From the first octet, the preface "has the read timeout instead"
        // of the idle timeout (docs/http2.md, Timeouts), so the connection
        // ends before the idle timeout, the competing event, timed from
        // before the connection opened, could end it.
        let idle = 10000L
        for first in ["P", "PRI * HTTP/2.0\r\n\r\nSM\r\n"] {
          let opened = @async.now()
          let conn = smock.connect()
          defer conn.close()
          let since = @async.now()
          conn.write(first)
          let (elapsed, rest) = ended(conn, since)
          out.push(
            "\{first.escape()}: \{rest.escape()}, ended after at least 300 ms: \{elapsed >= 300}, before the idle timeout: \{since - opened + elapsed < idle}",
          )
        }
        inspect(
          out.join("\n"),
          content=(
            #|"P": "", ended after at least 300 ms: true, before the idle timeout: true
            #|"PRI * HTTP/2.0\r\n\r\nSM\r\n": "", ended after at least 300 ms: true, before the idle timeout: true
          ),
        )
      },
    )
  })
}

///|
/// Mock `m`, for `localhost`, with `count` Stubs, each on a path of its
/// own: `/a/0`, `/a/1` and so on. The Near miss of a request that none
/// matches looks at them all, so many of them keep smock busy for some
/// milliseconds with each such request, for a short answer.
fn many_stubs(count : Int32) -> Array[(String, String)] {
  let stubs = Array::makei(count, i => {
    "{\"id\":\"s\{i}\",\"mock\":\"m\",\"request\":{\"path\":\"/a/\{i}\"},\"response\":{\"status\":200}}"
  })
  [
    (
      "m.json",
      "{\"mocks\":[{\"name\":\"m\",\"hosts\":[\"localhost\"]}],\"stubs\":[\{stubs.join(",\n")}]}",
    ),
  ]
}

///|
async test "h2c: a preface that comes one octet at a time is cut at the read timeout, which runs from its first octet, while smock is busy with the requests of another connection" {
  // docs/http2.md, Timeouts, of the idle timeout: "It also bounds the wait
  // for a connection's first octet, as over HTTP/1.1. From that octet, the
  // rest of the preface has the read timeout instead, on either port".
  //
  // The read timeout may pass while smock waits for an octet or while it is
  // busy, and so be over once smock has read an octet that was there. The
  // 200 requests that no Stub matches make the second likely: each keeps
  // smock busy for longer than the 2 ms between two octets. Whichever it
  // is, the client sees the same.
  let requests = 200
  with_definitions(many_stubs(20_000), dir => {
    let _ = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "10", "--idle-timeout-ms",
        "10000",
      ],
      smock => {
        let idle = 10000L
        let preface = @http2.preface
        let busy = smock.connect()
        defer busy.close()
        let opened = @async.now()
        let trickled : Array[Conn] = []
        defer (for conn in trickled {
          conn.close()
        })
        for _ in 0..<10 {
          trickled.push(smock.connect())
        }
        let ends : Map[String, Int32] = Map([])
        let mut unmatched = 0
        @async.with_task_group(group => {
          group.spawn_bg(() => {
            busy.write(
              raw_request("GET", "/none", host="localhost").repeat(requests),
            )
            for _ in 0..<requests {
              if status_line(read_response(busy)) == "HTTP/1.1 404 Not Found" {
                unmatched += 1
              }
            }
          })
          for conn in trickled {
            group.spawn_bg(() => {
              let since = @async.now()
              @async.with_task_group(sending => {
                // All of the preface but its last octet. A write fails once
                // smock has closed the connection.
                sending.spawn_bg(no_wait=true, () => {
                  for i in 0..<(preface.length() - 1) {
                    conn.write(preface[i:i + 1]) catch {
                      _ => return
                    }
                    @async.sleep(2)
                  }
                })
                let (elapsed, rest) = ended(conn, since)
                let end = "\{rest.escape()}, ended after at least 10 ms: \{elapsed >= 10}, before the idle timeout: \{since - opened + elapsed < idle}"
                ends[end] = ends.get_or_default(end, 0) + 1
              })
            })
          }
        })
        let out = []
        for end, count in ends {
          out.push("\{count} connections: \{end}")
        }
        out.push("404 to \{unmatched} of \{requests} requests")
        let fresh = smock.exchange(
          Plain,
          raw_request("GET", "/a/0", host="localhost"),
        )
        out.push("then a fresh connection: \{status_line(fresh)}")
        inspect(
          out.join("\n"),
          content=(
            #|10 connections: "", ended after at least 10 ms: true, before the idle timeout: true
            #|404 to 200 of 200 requests
            #|then a fresh connection: HTTP/1.1 200 OK
          ),
        )
      },
    )
  })
}

///|
async test "h2c: a client that closes its connection after part of the preface leaves nothing in flight: a drain that begins then ends at once, with no connection cut" {
  // docs/running.md, The drain: "smock exits with status 0 as soon as
  // nothing is in flight, and at the latest when the drain timeout
  // (`--drain-timeout-ms`) expires: what is still running then is cut", and
  // `connectionsCut` is "the number of connections still open when the
  // timeout expired". Neither the read timeout nor the idle timeout ends
  // the connection in the time of this test.
  with_definitions([("users.json", any_method)], dir => {
    let stopped = with_smock(
      [
        "--dir", dir, "--port", "0", "--read-timeout-ms", "60000", "--idle-timeout-ms",
        "60000", "--drain-timeout-ms", "10000",
      ],
      smock => {
        let conn = smock.connect()
        conn.write("PRI * HTTP/2.0\r\n")
        @async.sleep(settle_ms)
        conn.close()
        @async.sleep(settle_ms)
      },
    )
    inspect(
      "exit status \{stopped.status}\n\{drain_entries(stopped.logs)}",
      content=(
        #|exit status 0
        #|{"level":"info","msg":"drain started","timeoutMs":10000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
async test "h2c: a stream the client resets after HEADERS and part of its body never reaches the engine: no Journal entry, and its Scenario does not move" {
  with_definitions([("payments.json", checkout)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let pay = client.send(
        "POST",
        "/orders/42/pay",
        authority="localhost",
        headers=[("content-length", "10")],
        body=b"01234",
        end=false,
      )
      client.conn.reset(pay, code=@http2.error_cancel)
      client.flush()
      let order = client.request("GET", "/orders/42", authority="localhost")
      let (_, journal) = smock.journal()
      guard journal is Object({ "entries": Array(entries), .. }) else {
        fail("no entries: \{journal.stringify()}")
      }
      let shown = entries.map(entry => {
        guard entry
          is Object(
            { "request": Object({ "method": meth, "target": target, .. }), .. },
          ) else {
          return entry.stringify()
        }
        "\{meth.stringify()} \{target.stringify()}"
      })
      inspect(
        "\{order.render()}\nJournal: \{shown.join(", ")}",
        content=(
          #|200
          #|content-type: application/json
          #|smock-mock: payments; via=default
          #|date: <now>
          #|content-length: 20
          #|
          #|{"status":"pending"}
          #|Journal: "GET" "/orders/42"
        ),
      )
    })
  })
}

///|
async test "h2c: a frame larger than the 16,384 octets smock advertises ends the connection with GOAWAY FRAME_SIZE_ERROR, after the streams before it are answered" {
  with_definitions(two_mocks(default=false), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2()
      defer raw.close()
      let request = raw.block([
        (":method", "GET"),
        (":scheme", "http"),
        (":path", "/x"),
        (":authority", "orders.example.com"),
      ])
      raw.send([
        Headers(
          stream_id=1,
          fragment=request,
          end_stream=true,
          end_headers=true,
          priority=None,
          padding=0,
        ),
      ])
      let head : @http2.FrameHeader = {
        length: 16385,
        ftype: @http2.frame_headers,
        flags: @http2.flag_end_headers,
        stream_id: 3,
      }
      raw.send_bytes(head.encode())
      inspect(
        raw.frames_until_end(),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, date: <now>, content-length: 11]
          #|DATA 1 END_STREAM 11 octets
          #|GOAWAY last=1 FRAME_SIZE_ERROR
          #|closed
        ),
      )
    })
  })
}

///|
async test "h2c: a GOAWAY from the client leaves the stream it has opened to be answered, and a PUSH_PROMISE from the client ends the connection with GOAWAY PROTOCOL_ERROR, after which a fresh connection is served" {
  with_definitions([("m.json", faults)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      // RFC 9113, section 6.8: "GOAWAY allows an endpoint to gracefully stop
      // accepting new streams while still finishing processing of previously
      // established streams"; docs/http2.md, Connection errors: "smock still
      // answers the streams that the client has opened." The response is due
      // 1500 ms after the GOAWAY. The connection is still open after it, so
      // a PING is answered (RFC 9113, section 6.7).
      let leaving = smock.raw_h2()
      defer leaving.close()
      leaving.send([
        leaving.get(1, "/slow"),
        GoAway(last_stream_id=0, error_code=@http2.error_no_error, debug=b""),
      ])
      let out = ["a GOAWAY while a response waits for its delay:"]
      out.push(leaving.frames_until_stream_ends(1))
      leaving.send([fence])
      out.push(leaving.runs_until(frame => frame is Ping(ack=true, ..)))
      // RFC 9113, section 8.4: "A client cannot push. Thus, servers MUST
      // treat the receipt of a PUSH_PROMISE frame as a connection error
      // (Section 5.4.1) of type PROTOCOL_ERROR." docs/http2.md, Connection
      // errors: the "other connection errors of RFC 9113 [...] get the code
      // it gives them", and "The streams answered before it stay answered".
      let pushing = smock.raw_h2()
      defer pushing.close()
      pushing.send([pushing.get(1, "/fast")])
      out.push("a PUSH_PROMISE after a response:")
      out.push(pushing.frames_until_stream_ends(1))
      pushing.send([
        PushPromise(
          stream_id=1,
          promised_id=2,
          fragment=pushing.block(request_fields("GET", "/fast", "localhost")),
          end_headers=true,
          padding=0,
        ),
      ])
      out.push(pushing.runs_until_closed())
      out.push(smock.fresh())
      inspect(
        out.join("\n"),
        content=(
          #|a GOAWAY while a response waits for its delay:
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, smock-mock: m; via=default, date: <now>, content-length: 4]
          #|DATA 1 END_STREAM 4 octets
          #|PING ACK
          #|a PUSH_PROMISE after a response:
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, smock-mock: m; via=default, date: <now>, content-length: 4]
          #|DATA 1 END_STREAM 4 octets
          #|GOAWAY last=1 PROTOCOL_ERROR
          #|then a FIN
          #|then a fresh connection: 200 fast
        ),
      )
    })
  })
}

///|
async test "h2c: a DATA frame whose padding is as long as its whole payload ends the connection with GOAWAY PROTOCOL_ERROR, the request it belongs to, which had not ended, never reaches the Mocks, and a fresh connection is served" {
  with_definitions([("m.json", faults)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let raw = smock.raw_h2()
      defer raw.close()
      raw.send([
        headers_frame(
          1,
          raw.block(request_fields("POST", "/fast", "localhost")),
          end_stream=false,
        ),
      ])
      // DATA on stream 1 with PADDED alone, a payload of 4 octets and a Pad
      // Length of 4, which leaves room for 3. RFC 9113, section 6.1: "If the
      // length of the padding is the length of the frame payload or greater,
      // the recipient MUST treat this as a connection error (Section 5.4.1)
      // of type PROTOCOL_ERROR." moonhttp's encoder writes no such frame.
      let head : @http2.FrameHeader = {
        length: 4,
        ftype: @http2.frame_data,
        flags: @http2.flag_padded,
        stream_id: 1,
      }
      raw.send_bytes(head.encode() + b"\x04xxx")
      let ended = raw.runs_until_closed()
      // A request "reaches the Mocks once the client has sent all of it"
      // (docs/http2.md, What a Stub sees).
      let entries = journaled(smock)
      inspect(
        "\{ended}\nin the Journal: \{entries.escape()}\n\{smock.fresh()}",
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|GOAWAY last=1 PROTOCOL_ERROR
          #|then a FIN
          #|in the Journal: ""
          #|then a fresh connection: 200 fast
        ),
      )
    })
  })
}

///|
async test "h2c: requests are counted in the request metrics with the same mock and stub labels as over HTTP/1.1" {
  with_definitions(two_mocks(default=false), dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let out = []
      for
        request in [
          ("orders.example.com", "/x"),
          ("users.example.com", "/x"),
          ("users.example.com", "/nope"),
          ("elsewhere.example.com", "/x"),
        ] {
        let (host, path) = request
        let response = client.request("GET", path, authority=host)
        out.push("\{host}\{path}: \{response.status}")
      }
      let (text, samples) = smock.metrics()
      out.push(traffic(text, samples))
      inspect(
        out.join("\n"),
        content=(
          #|orders.example.com/x: 200
          #|users.example.com/x: 200
          #|users.example.com/nope: 404
          #|elsewhere.example.com/x: 404
          #|# TYPE smock_requests_total counter
          #|# TYPE smock_request_duration_seconds histogram
          #|# TYPE smock_unmatched_requests_total counter
          #|smock_request_duration_seconds_count{mock="",stub=""} 1
          #|smock_request_duration_seconds_count{mock="orders",stub="orders-x"} 1
          #|smock_request_duration_seconds_count{mock="users",stub=""} 1
          #|smock_request_duration_seconds_count{mock="users",stub="users-x"} 1
          #|smock_requests_total{mock="",stub=""} 1
          #|smock_requests_total{mock="orders",stub="orders-x"} 1
          #|smock_requests_total{mock="users",stub=""} 1
          #|smock_requests_total{mock="users",stub="users-x"} 1
          #|smock_unmatched_requests_total{mock=""} 1
          #|smock_unmatched_requests_total{mock="users"} 1
          #|labels of smock_requests_total: mock, stub
          #|labels of smock_request_duration_seconds_bucket: mock, stub, le
          #|labels of smock_request_duration_seconds_sum: mock, stub
          #|labels of smock_request_duration_seconds_count: mock, stub
          #|labels of smock_unmatched_requests_total: mock
        ),
      )
    })
  })
}
