// Seam 2 tests of HTTP/2 on the TLS port by ALPN (h2): which protocol a
// connection gets, what each port says it serves, and requests over h2,
// which go through the connection's one writer like every TLS record. The
// clients are the OpenSSL bindings' client side, which offers ALPN, and,
// for a client that asks to renegotiate, `openssl s_client` through a relay
// that keeps what smock answers (`Relay`).

///|
async test "each listening entry names the protocols its port serves: http/1.1 and h2c on the plain port, h2 and http/1.1 on the TLS port, http/1.1 on the admin port" {
  with_certificates(certs => {
    let stopped = with_smock(["--port", "0", ..certs.args()], _ => ())
    inspect(
      log_entries(
        stopped.logs.filter(line => line.contains("\"msg\":\"listening\"")),
      ),
      content=(
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"info","msg":"listening","listener":"plain","address":"0.0.0.0:*","protocols":["http/1.1","h2c"]}
        #|{"level":"info","msg":"listening","listener":"tls","address":"0.0.0.0:*","protocols":["h2","http/1.1"],"certFile":"*/rsa-chain.pem","keyFile":"*/rsa-key.pem"}
      ),
    )
  })
}

///|
/// What smock sent until it closed the connection, as text, with `\r\n`
/// shown as `\n` and the current Date masked (`mask_date`).
fn shown_text(received : Bytes) -> String {
  mask_date(@utf8.decode_lossy(received).replace_all(old="\r\n", new="\n"))
}

///|
async test "the TLS port never looks for the preface: on a connection that negotiated http/1.1, or no ALPN, the preface is HTTP/1.1 and gets 505" {
  with_certificates(certs => {
    let _ = with_smock(["--port", "0", ..certs.args()], smock => {
      let out = []
      for offer in [["http/1.1"], []] {
        let tls = smock.tls(alpn=offer)
        defer tls.close()
        tls.write(@http2.preface)
        out.push("ALPN \{tls.protocol()}:\n\{shown_text(tls.read_all())}")
      }
      inspect(
        out.join("\n---\n"),
        content=(
          #|ALPN http/1.1:
          #|HTTP/1.1 505 HTTP Version Not Supported
          #|Date: <now>
          #|Connection: close
          #|Content-Length: 0
          #|
          #|
          #|---
          #|ALPN none:
          #|HTTP/1.1 505 HTTP Version Not Supported
          #|Date: <now>
          #|Connection: close
          #|Content-Length: 0
          #|
          #|
        ),
      )
    })
  })
}

///|
async test "h2 on the TLS port: part of the preface, then a stall, gets GOAWAY NO_ERROR at the read timeout, which runs from the first octet, long before the idle timeout, as on the plain port" {
  with_certificates(certs => {
    let _ = with_smock(
      [
        "--port",
        "0",
        "--read-timeout-ms",
        "300",
        "--idle-timeout-ms",
        "10000",
        ..certs.args(),
      ],
      smock => {
        // From the first octet, the preface "has the read timeout instead"
        // of the idle timeout (docs/http2.md, Timeouts), so the GOAWAY comes
        // before the idle timeout, the competing event, timed from before
        // the connection opened, could end it.
        let idle = 10000L
        let opened = @async.now()
        let raw = smock.raw_h2(tls=true, preface=false)
        defer raw.close()
        let since = @async.now()
        raw.send_bytes(@http2.preface[0:8].to_owned())
        let frames = raw.frames_until(since, is_goaway)
        let elapsed = frames.end_ms
        inspect(
          [
            ..frames.shown,
            "after at least 300 ms: \{elapsed >= 300}, before the idle timeout: \{since - opened + elapsed < idle}",
          ].join("\n"),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|GOAWAY last=0 NO_ERROR
            #|after at least 300 ms: true, before the idle timeout: true
          ),
        )
      },
    )
  })
}

///|
async test "h2 on the TLS port: a preface that has begun holds off the idle timeout, so the rest of it may come within the read timeout, and a request after it is answered" {
  // The idle timeout runs while the client owes smock the handshake, then
  // the preface's first octets, and, once the preface is whole, the request.
  // It is a second, so that a busy machine that holds the test or smock up
  // there does not end the connection (#293).
  with_definitions([("m.json", delays)], dir => {
    with_certificates(certs => {
      let _ = with_smock(
        [
          "--dir",
          dir,
          "--port",
          "0",
          "--read-timeout-ms",
          "3000",
          "--idle-timeout-ms",
          "1000",
          ..certs.args(),
        ],
        smock => {
          let raw = smock.raw_h2(tls=true, preface=false)
          defer raw.close()
          let since = @async.now()
          raw.send_bytes(@http2.preface[0:8].to_owned())
          // Past the idle timeout, within the read timeout.
          @async.sleep(1500)
          raw.send_bytes(@http2.preface[8:].to_owned())
          raw.send([Settings(params=[], ack=false), raw.get(1, "/fast")])
          let frames = raw.frames_until_stream_ends(1)
          let elapsed = @async.now() - since
          inspect(
            "\{frames}\nanswered past the idle timeout: \{elapsed >= 1500}",
            content=(
              #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
              #|SETTINGS ACK
              #|HEADERS 1 END_HEADERS [:status: 200, smock-mock: m; via=default, date: <now>, content-length: 4]
              #|DATA 1 END_STREAM 4 octets
              #|answered past the idle timeout: true
            ),
          )
        },
      )
    })
  })
}

///|
async test "h2 on the TLS port: requests on one connection are answered, a delayed stream does not hold a fast one, and each is in the Journal as HTTP/2" {
  with_definitions([("m.json", delays)], dir => {
    with_certificates(certs => {
      let _ = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        let client = smock.h2()
        defer client.close()
        let out = []
        for path in ["/fast", "/fast"] {
          out.push(client.request("GET", path, authority="localhost").render())
        }
        let start = @async.now()
        let slow = client.send("GET", "/slow", authority="localhost")
        let fast = client.send("GET", "/fast?after=slow", authority="localhost")
        let fast_response = client.response(fast)
        // A delay "delays only its own stream" (docs/http2.md, Streams that
        // wait): events of the delayed stream read meanwhile would be kept
        // for later.
        let early = client.kept_for(slow)
        let slow_response = client.response(slow)
        let slow_ms = @async.now() - start
        out.push("nothing of the delayed stream came before: \{early == 0}")
        out.push("delayed answered after at least 1000 ms: \{slow_ms >= 1000}")
        out.push(fast_response.render())
        out.push(slow_response.render())
        let (status, journal) = smock.journal()
        guard journal is Object({ "entries": Array([.., last] as entries), .. }) else {
          fail("no entries: \{journal.stringify()}")
        }
        out.push("journal: \{status}, \{entries.length()} entries")
        out.push(journal_shown(last).stringify())
        inspect(
          out.join("\n---\n"),
          content=(
            #|200
            #|smock-mock: m; via=default
            #|date: <now>
            #|content-length: 4
            #|
            #|fast
            #|---
            #|200
            #|smock-mock: m; via=default
            #|date: <now>
            #|content-length: 4
            #|
            #|fast
            #|---
            #|nothing of the delayed stream came before: true
            #|---
            #|delayed answered after at least 1000 ms: true
            #|---
            #|200
            #|smock-mock: m; via=default
            #|date: <now>
            #|content-length: 4
            #|
            #|fast
            #|---
            #|200
            #|smock-mock: m; via=default
            #|date: <now>
            #|content-length: 4
            #|
            #|slow
            #|---
            #|journal: 200, 4 entries
            #|---
            #|{"seq":4,"receivedAt":"<time>","durationMs":"<ms>","session":null,"host":"localhost","mock":"m","viaDefault":true,"digest":"<digest>","request":{"method":"GET","target":"/slow","version":"HTTP/2","headers":[],"body":{"encoding":"utf-8","data":"","size":0,"truncated":false}},"stub":"slow","stubSource":"file","scenario":null,"responseIndex":null,"crud":null,"variablesWritten":[],"dataWritten":[],"dataError":null,"nearMiss":null,"status":200,"fault":null,"templateError":null}
          ),
        )
      })
    })
  })
}

///|
async test "h2 on the TLS port with the self-signed certificate, and with a Mock's own certificate chosen by SNI" {
  with_definitions(users_and_orders, dir => {
    with_pair(@testcerts.users_chain, @testcerts.users_key, users_dir => {
      with_scratch(scratch => {
        let _ = with_smock(
          [
            "--dir",
            dir,
            "--port",
            "0",
            "--tls-mock-certs",
            mock_certs([("users", users_dir)]),
          ],
          smock => {
            let presented = smock.presented_certificate(scratch)
            let self_signed = @fs.read_file(presented.file).text()
            let out = []
            let cases = [
              (
                "self-signed, SNI orders.example.com", "orders.example.com", self_signed,
              ),
              (
                "users' own, SNI users.example.com", "users.example.com", @testcerts.root_ca,
              ),
            ]
            for case in cases {
              let (label, name, trusted) = case
              let client = smock.h2(server_name=name, trusted~)
              defer client.close()
              let response = client.request("GET", "/x", authority=name)
              out.push(
                "\{label}: \{response.status} \{@utf8.decode_lossy(response.body)}",
              )
            }
            inspect(
              out.join(""),
              content=(
                #|self-signed, SNI orders.example.com: 200 from orders
                #|users' own, SNI users.example.com: 200 from users
                #|
              ),
            )
          },
        )
      })
    })
  })
}

///|
async test "SNI only chooses the certificate: streams of one TLS connection for several Mock Hosts each reach their own Host's Mock, and smock never answers 421" {
  with_definitions(users_and_orders, dir => {
    with_certificates(certs => {
      with_pair(@testcerts.users_chain, @testcerts.users_key, users_dir => {
        let _ = with_smock(
          [
            "--dir",
            dir,
            "--port",
            "0",
            "--tls-mock-certs",
            mock_certs([("users", users_dir)]),
            ..certs.args(),
          ],
          smock => {
            let out = []
            for sni in ["localhost", "users.example.com"] {
              let client = smock.h2(server_name=sni)
              defer client.close()
              let streams = []
              for
                host in [
                  "users.example.com", "orders.example.com", "users.example.com",
                ] {
                streams.push((host, client.send("GET", "/x", authority=host)))
              }
              for stream in streams {
                let (host, id) = stream
                let response = client.response(id)
                out.push(
                  "SNI \{sni}, :authority \{host}: \{response.status} \{@utf8.decode_lossy(response.body)}",
                )
              }
            }
            inspect(
              out.join(""),
              content=(
                #|SNI localhost, :authority users.example.com: 200 from users
                #|SNI localhost, :authority orders.example.com: 200 from orders
                #|SNI localhost, :authority users.example.com: 200 from users
                #|SNI users.example.com, :authority users.example.com: 200 from users
                #|SNI users.example.com, :authority orders.example.com: 200 from orders
                #|SNI users.example.com, :authority users.example.com: 200 from users
                #|
              ),
            )
          },
        )
      })
    })
  })
}

///|
async test "h2 on the TLS port: delayed responses queued at once, while the client reads nothing, sends PINGs and asks for a key update, all go out through the connection's one writer, the key update's answer first" {
  with_definitions([("m.json", big_delayed())], dir => {
    with_certificates(certs => {
      let _ = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        let raw = smock.raw_h2(settings=false, tls=true)
        defer raw.close()
        guard raw.wire is Encrypted(tls) else { fail("not over TLS") }
        // Windows wide open, so that each body fits them and is queued whole
        // once its delay is over.
        raw.send([
          Settings(params=[(0x4, 0x7fffffff)], ack=false),
          WindowUpdate(stream_id=0, increment=0x7fffffff - 65535),
        ])
        let streams = 32
        let requests = []
        for i in 0..<streams {
          requests.push(raw.get(2 * i + 1, "/big"))
        }
        raw.send(requests)
        let ping : @http2.Frame = Ping(
          payload=b"\x00\x00\x00\x00\x00\x00\x00\x01",
          ack=false,
        )
        // During the delays: smock's next write answers the key update.
        tls.tls.update_keys()
        raw.send([ping])
        // The delays end together, and the responses fill the socket long
        // before the client reads; the reader still reads the PINGs sent
        // meanwhile, while a task writes.
        @async.sleep(600)
        raw.send([ping, ping])
        @async.sleep(400)
        let received = Map([])
        let ended = []
        let others = []
        let mut acks = 0
        while ended.length() < streams || acks < 3 {
          guard raw.read_frame() is Some(frame) else {
            others.push("closed")
            break
          }
          match frame {
            Data(stream_id~, data~, end_stream~, ..) => {
              received[stream_id] = received.get(stream_id).unwrap_or(0) +
                data.length()
              if end_stream {
                ended.push(stream_id)
              }
            }
            Ping(ack=true, ..) => acks += 1
            Headers(..) | Settings(..) => ()
            _ => others.push(raw.render_frame(frame))
          }
        }
        let whole = ended.filter(stream => received.get(stream) == Some(65536))
        inspect(
          [
            "streams answered in full: \{whole.length()}",
            "PINGs acknowledged: \{acks}",
            ..others,
          ].join("\n"),
          content=(
            #|streams answered in full: 32
            #|PINGs acknowledged: 3
          ),
        )
      })
    })
  })
}

///|
/// A relay on a port of its own (`Smock::relay`), which passes the octets of
/// one client's TLS connection on to smock's TLS port, and smock's back to
/// the client, whole TLS records at a time. It keeps what smock sends from
/// its first alert on, since OpenSSL's clients give a connection up at the
/// alert that answers a request to renegotiate, and read nothing after it.
struct Relay {
  port : Int32
  /// How many octets of the client's it has passed on.
  mut passed_on : Int32
  /// How many octets of smock's it has read.
  mut read : Int32
  /// How many octets of smock's it reads, or a few more, to the end of a
  /// record, before it reads no more of them, as a client that has stopped
  /// reading; all of them when `None` (`Relay::read_on`).
  mut stop_after : Int32?
  /// Signalled when `stop_after` changes.
  resumed : @async.CondVar
  /// Whether it still passes what smock sends on to the client.
  mut passes : Bool
  /// smock's first record, without its header: its ServerHello.
  mut hello : Bytes
  /// How many records of application data smock has sent.
  mut data_records : Int32
  /// smock's records from its first alert on: the content type of each, and
  /// what follows its header.
  last : Array[(Int32, Bytes)]
  /// How smock ended the connection, as `Frames` says it, once it has.
  mut ended : String?
}

///|
/// The content type of a TLS record that holds an alert (RFC 5246, section
/// 6.2.1).
const TLS_ALERT : Int32 = 21

///|
/// The content type of a TLS record that holds application data (RFC 5246,
/// section 6.2.1).
const TLS_DATA : Int32 = 23

///|
/// Starts a relay in `group`, which stops reading what smock sends after
/// `stop_after` octets, when given. It passes on what the client sends all
/// the while.
async fn[X] Smock::relay(
  self : Smock,
  group : @async.TaskGroup[X],
  stop_after? : Int32,
) -> Relay {
  let listener = @socket.TcpServer(@socket.Addr::parse("127.0.0.1:0"))
  let relay = {
    port: listener.addr.port(),
    passed_on: 0,
    read: 0,
    stop_after,
    resumed: @async.CondVar::Cond(),
    passes: true,
    hello: b"",
    data_records: 0,
    last: [],
    ended: None,
  }
  group.spawn_bg(no_wait=true, () => {
    defer listener.close()
    let (client, _) = listener.accept()
    defer client.close()
    let smock = @socket.Tcp::connect(
      @socket.Addr::parse("127.0.0.1:\{self.tls_port}"),
    )
    defer smock.close()
    @async.with_task_group(directions => {
      directions.spawn_bg(() => {
        while client.read_some() is Some(octets) {
          relay.passed_on += octets.length()
          smock.write(octets)
        }
      })
      for ;; {
        while relay.stop_after is Some(octets) && relay.read >= octets {
          relay.resumed.wait()
        }
        // A record's header is its type, its version and its length in two
        // octets (RFC 5246, section 6.2.1).
        let (header, content) = try {
          let header = smock.read_exactly(5)
          let length = (header[3].to_int() << 8) | header[4].to_int()
          (header, smock.read_exactly(length))
        } catch {
          err => {
            relay.ended = Some(
              if err is @io.ReaderClosed {
                "a FIN"
              } else {
                ended_by(err)
              },
            )
            break
          }
        }
        if relay.read == 0 {
          relay.hello = content
        }
        relay.read += header.length() + content.length()
        let content_type = header[0].to_int()
        if content_type == TLS_DATA {
          relay.data_records += 1
        }
        if content_type == TLS_ALERT || !relay.last.is_empty() {
          relay.last.push((content_type, content))
        }
        if relay.passes {
          client.write(header)
          client.write(content)
        }
      }
    })
  })
  relay
}

///|
/// Has the relay read all that smock sends, from now on.
fn Relay::read_on(self : Relay) -> Unit {
  self.stop_after = None
  self.resumed.broadcast()
}

///|
/// Runs `steps` in `group` with what is typed to `openssl s_client`, which
/// connects through `relay` over TLS 1.2, with h2 by ALPN, and writes the
/// connection's secrets to the file `keys`. Its suite is the one that every
/// HTTP/2 deployment over TLS 1.2 must support (RFC 9113, section 9.2.2),
/// and that `shown_from_alert` decrypts.
///
/// s_client sends what is typed at once as it is, but for a line that starts
/// with one of its commands: at `R`, it asks to renegotiate.
async fn[X] Relay::with_s_client(
  self : Relay,
  group : @async.TaskGroup[X],
  keys : String,
  steps : async (@process.WriteToProcess) -> Unit,
) -> Unit {
  let (stdin, typed) = @process.write_to_process()
  defer typed.close()
  let (printed, output) = @process.read_from_process()
  let _ = @process.spawn(
    group,
    "openssl",
    [
      "s_client",
      "-connect",
      "127.0.0.1:\{self.port}",
      "-tls1_2",
      "-alpn",
      "h2",
      "-cipher",
      "ECDHE-RSA-AES128-GCM-SHA256",
      "-keylogfile",
      keys,
    ],
    stdin~,
    stdout=output,
    stderr=output,
    no_wait=true,
  )
  group.spawn_bg(no_wait=true, () => {
    defer printed.close()
    while printed.read_some() is Some(_) {

    }
  })
  steps(typed)
}

///|
/// Waits until `reached` holds, and fails when `what` does not come in time.
async fn until(what : String, reached : () -> Bool) -> Unit {
  let done = wait_for(patience_ms, () => if reached() { Some(()) } else { None })
  guard done is Some(_) else { fail("\{what} did not come in time") }
}

///|
/// Has s_client ask once to renegotiate, and waits until its ClientHello has
/// been passed on to smock. From then on the client gets nothing more: it
/// would give the connection up at smock's alert, and this way smock alone
/// ends the connection.
async fn Relay::ask_to_renegotiate(
  self : Relay,
  typed : @process.WriteToProcess,
) -> Unit {
  self.passes = false
  let before = self.passed_on
  typed.write("R\n")
  until("the second ClientHello", () => self.passed_on > before)
}

///|
/// What smock sent from its first alert on, a record a line, decrypted, then
/// how it ended the connection: an alert as its two octets in hexadecimal,
/// its level and its description (RFC 5246, section 7.2), and application
/// data as the HTTP/2 frames in it. `keys` is the file to which s_client
/// wrote the connection's secrets, and `dir` a directory for the records.
///
/// The suite is AES-128-GCM with the PRF of SHA-256. smock's keys come from
/// the master secret and the two randoms (RFC 5246, section 6.3): 16 octets
/// of the client's key, 16 of the server's, then 4 of the client's IV and 4
/// of the server's. A record holds 8 octets of its nonce, the ciphertext
/// and a tag of 16 octets (RFC 5288, section 3). GCM encrypts in counter
/// mode, and its first block of plaintext has the counter 2 (NIST SP
/// 800-38D, section 7.1), so `openssl enc` decrypts it in that mode.
async fn Relay::shown_from_alert(
  self : Relay,
  keys : String,
  dir : String,
) -> String {
  // `CLIENT_RANDOM <the client's random> <the master secret>`, in
  // hexadecimal.
  let secrets = line_after(@fs.read_file(keys).text(), "CLIENT_RANDOM ")
  guard secrets.split(" ").collect() is [client_random, master_secret] else {
    fail("s_client logged no master secret")
  }
  // A ServerHello has the type and length of its message in 4 octets and
  // its version in 2 before its random of 32 (RFC 5246, section 7.4.1.3).
  guard self.hello.length() >= 38 else { fail("smock sent no ServerHello") }
  let server_random = hex(self.hello[6:38].to_owned())
  let label = hex(b"key expansion")
  let (_, printed) = run_openssl([
    "kdf",
    "-keylen",
    "40",
    "-kdfopt",
    "digest:SHA256",
    "-kdfopt",
    "hexsecret:\{master_secret}",
    "-kdfopt",
    "hexseed:\{label}\{server_random}\{client_random}",
    "TLS1-PRF",
  ])
  let block = printed.trim().replace_all(old=":", new="")
  guard block.length() == 80 else { fail("openssl kdf gave no 40 octets") }
  let key = block[32:64]
  let salt = block[72:80]
  let out = []
  for record in self.last {
    let (content_type, content) = record
    guard content.length() >= 24 else { fail("a record is too short") }
    let nonce = hex(content[:8].to_owned())
    let file = "\{dir}/record"
    @fs.write_file(
      file,
      content[8:content.length() - 16].to_owned(),
      create_mode=CreateOrTruncate,
    )
    let (_, plain) = run_openssl([
      "enc",
      "-aes-128-ctr",
      "-K",
      "\{key}",
      "-iv",
      "\{salt}\{nonce}00000002",
      "-a",
      "-A",
      "-in",
      file,
    ])
    let octets = @base64.decode(plain.trim())
    if content_type == TLS_ALERT {
      out.push("alert \{hex(octets)}")
      continue
    }
    let mut rest = octets
    while !rest.is_empty() {
      let (frame, used) = @http2.decode(rest) catch {
        err => fail("smock sent no whole frame: \{err}")
      }
      rest = rest[used:].to_owned()
      out.push(
        match frame {
          GoAway(last_stream_id~, error_code~, ..) =>
            "GOAWAY last=\{last_stream_id} \{error_name(error_code)}"
          Data(data~, ..) => "DATA of \{data.length()} octets"
          _ => "another frame"
        },
      )
    }
  }
  out.push(self.ended.unwrap_or("open"))
  out.join("\n")
}

///|
/// The connection preface, then `frames`, as s_client gets them typed.
fn preface_and(frames : Array[@http2.Frame]) -> Bytes {
  let out = @buffer.Buffer()
  out.write_bytesview(@http2.preface)
  for frame in frames {
    out.write_bytesview(frame.encode())
  }
  out.to_bytes()
}

///|
async test "h2 over TLS 1.2: a client that asks to renegotiate an idle connection gets the alert no_renegotiation, then GOAWAY PROTOCOL_ERROR, and smock ends the connection, long before the idle timeout; smock then exits with status 0 on SIGTERM" {
  // docs/http2.md, Connection errors: "A client that asks to renegotiate its
  // TLS 1.2 connection gets `PROTOCOL_ERROR` (RFC 9113, section 9.2.1),
  // after the `no_renegotiation` alert that refuses it (RFC 5246, section
  // 7.2.2)." That alert is a warning, 01, with the description 100, 64 in
  // hexadecimal (RFC 5246, section 7.2). The
  // GOAWAY names stream 0, as no stream was opened (RFC 9113, section 6.8).
  // smock then closes the connection (The close after a GOAWAY): with
  // close_notify, a warning, 01, with the description 0, which each side
  // sends before it closes (RFC 5246, section 7.2.1), and a FIN, as it has
  // read all the client sent. The idle timeout is a minute, by default, and
  // ends a connection with NO_ERROR instead (Timeouts).
  //
  // A connection error ends the connection it occurs on: "After sending the
  // GOAWAY frame for an error condition, the endpoint MUST close the TCP
  // connection" (RFC 9113, section 5.4.1). So the other client, on a
  // connection of its own, gets the 200 of its Stub. On SIGTERM, "smock
  // exits with status 0 as soon as nothing is in flight" (docs/running.md,
  // The drain).
  with_definitions([("users.json", users)], dir => {
    with_certificates(certs => {
      let keys = "\{certs.dir}/keys.txt"
      let mut asking = ""
      let mut other = ""
      let stopped = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        @async.with_task_group(group => {
          let relay = smock.relay(group)
          relay.with_s_client(group, keys, typed => {
            // smock's SETTINGS come first, once the handshake is done.
            until("smock's SETTINGS", () => relay.data_records > 0)
            let before = relay.passed_on
            typed.write(preface_and([Settings(params=[], ack=false)]))
            // s_client looks for a command only at the start of what it
            // reads at once, so R is typed once it has sent this.
            until("the preface", () => relay.passed_on > before)
            relay.ask_to_renegotiate(typed)
            until("the end of the connection", () => relay.ended is Some(_))
          })
          asking = relay.shown_from_alert(keys, certs.dir)
          other = status_line(smock.exchange(Tls(certs), get_user))
        })
      })
      inspect(
        (
          $|\{asking}
          $|another client: \{other}
          $|exit status: \{stopped.status}
        ),
        content=(
          #|alert 0164
          #|GOAWAY last=0 PROTOCOL_ERROR
          #|alert 0100
          #|a FIN
          #|another client: HTTP/1.1 200 OK
          #|exit status: 0
        ),
      )
    })
  })
}

///|
/// Mock `m` with a Stub that answers `GET /late` with the large body file
/// after a delay of 100 ms, and one that answers `GET /small` at once.
fn late_and_small() -> Array[(String, String)] {
  [
    (
      "m.json",
      (
        #|{ "mocks": [{ "name": "m" }],
        #|  "stubs": [
        #|    { "id": "late", "mock": "m", "request": { "path": "/late" },
        #|      "response": { "status": 200, "bodyFile": "big.txt" },
        #|      "fault": { "delay": { "fixed": 100 } } },
        #|    { "id": "small", "mock": "m", "request": { "path": "/small" },
        #|      "response": { "status": 200, "body": "hello" } } ] }
      ),
    ),
    ("files/big.txt", big_text),
  ]
}

///|
async test "h2 over TLS 1.2: a client that asks to renegotiate while it reads nothing of a response smock is writing gets GOAWAY PROTOCOL_ERROR and no more of the response, and smock ends the connection; smock then exits with status 0 on SIGTERM" {
  // The expected values come from where the test above takes them, and the
  // GOAWAY names stream 1, the last the client opened (RFC 9113, section
  // 6.8). docs/http2.md, The close after a GOAWAY: a GOAWAY for "a
  // connection error ends the connection: smock sends no frame after it", so
  // no DATA follows.
  //
  // The response waits for a delay, so a task of its own writes it, while
  // the connection's reader reads on and gets the ClientHello that asks to
  // renegotiate. The task's write waits by then: the client's windows are
  // wide open, and `big_size` octets are more than the sockets hold. Were
  // the sockets still taking octets when the ClientHello comes, as on a
  // machine that is held up, the test would pass without that wait.
  with_definitions(late_and_small(), dir => {
    with_certificates(certs => {
      let keys = "\{certs.dir}/keys.txt"
      let mut asking = ""
      let mut other = ""
      let stopped = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        @async.with_task_group(group => {
          // The handshake, smock's SETTINGS and the first of the response
          // take less.
          let before_stall = 65_536
          let relay = smock.relay(group, stop_after=before_stall)
          relay.with_s_client(group, keys, typed => {
            typed.write(
              preface_and([
                Settings(params=[(0x4, 0x7fffffff)], ack=false),
                WindowUpdate(stream_id=0, increment=0x7fffffff - 65535),
                Headers(
                  stream_id=1,
                  fragment=@hpack.Encoder::new().encode(
                    [
                      @header.Header::of(":method", "GET"),
                      @header.Header::of(":scheme", "https"),
                      @header.Header::of(":path", "/late"),
                      @header.Header::of(":authority", "localhost"),
                    ][:],
                  ),
                  end_stream=true,
                  end_headers=true,
                  priority=None,
                  padding=0,
                ),
              ]),
            )
            until("the response", () => relay.read >= before_stall)
            // smock's write fills the sockets, and then waits.
            @async.sleep(settle_ms)
            relay.ask_to_renegotiate(typed)
            other = status_line(
              smock.exchange(
                Tls(certs),
                "GET /small HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n",
              ),
            )
            relay.read_on()
            until("the end of the connection", () => relay.ended is Some(_))
          })
          asking = relay.shown_from_alert(keys, certs.dir)
        })
      })
      inspect(
        (
          $|\{asking}
          $|another client: \{other}
          $|exit status: \{stopped.status}
        ),
        content=(
          #|alert 0164
          #|GOAWAY last=1 PROTOCOL_ERROR
          #|alert 0100
          #|a FIN
          #|another client: HTTP/1.1 200 OK
          #|exit status: 0
        ),
      )
    })
  })
}

///|
/// Asks smock to update the keys it sends with, by updating the client's own
/// (`Connection::update_keys`), `times` times, each in a write of its own.
async fn TlsClient::update_keys(self : TlsClient, times~ : Int32) -> Unit {
  for _ in 0..<times {
    self.tls.update_keys()
    self.flush()
  }
}

///|
/// Waits for what smock sends next, and shows it: the length of its first TLS
/// record, without the record's header, and whether it brought any plaintext,
/// or how smock ended the connection.
async fn TlsClient::next_record(self : TlsClient) -> String {
  let read = @async.with_timeout_opt(patience_ms, () => self.read_tcp())
  guard read is Some(n) else { return "nothing in time" }
  guard n >= 5 else { return self.ended }
  // A record's header is its type, its version and its length in two octets
  // (RFC 8446, section 5.1).
  let length = (self.input[3].to_int() << 8) | self.input[4].to_int()
  self.tls.receive(self.input.unsafe_reinterpret_as_bytes()[:n])
  let buf = FixedArray::make(1024, b'\x00')
  let plaintext = match self.tls.read(buf, offset=0, max_len=buf.length()) {
    NeedInput => "no plaintext"
    Data(n) => "\{n} octets of plaintext"
    Closed => "close_notify"
  }
  "a record of \{length} octets, \{plaintext}"
}

///|
async test "h2 over TLS 1.3: a client that updates its keys twice on an idle connection gets smock's answer, with no request and no other frame sent, long before the idle timeout, and the connection goes on" {
  // docs/running.md, HTTPS: "When OpenSSL has an answer to a client's TLS 1.3
  // key update (RFC 8446, section 4.6.3), smock sends it without waiting for
  // anything else from the client, even on an idle connection." OpenSSL has
  // the answer to the first once it reads the second (the bindings' test of
  // two key updates).
  //
  // The answer is a KeyUpdate of 5 octets, a handshake message (sections 4
  // and 4.6.3), in a record with its content type, 1 octet, and the tag of
  // the AEAD, 16 (section 5.2): 22 octets, which hold no HTTP/2 frame, whose
  // header alone has 9 (RFC 9113, section 4.1). The idle timeout is a minute,
  // by default, and this test waits for less (`patience_ms`).
  with_certificates(certs => {
    let stopped = with_smock(["--port", "0", ..certs.args()], smock => {
      let raw = smock.raw_h2(tls=true)
      defer raw.close()
      guard raw.wire is Encrypted(tls) else { fail("not over TLS") }
      let opening = raw.runs_until(frame => frame is Settings(ack=true, ..))
      tls.update_keys(times=2)
      let answer = tls.next_record()
      raw.send([fence])
      let after = raw.runs_until(frame => frame is Ping(..))
      inspect(
        (
          $|\{opening}
          $|two key updates: \{answer}
          $|\{after}
        ),
        content=(
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|two key updates: a record of 22 octets, no plaintext
          #|PING ACK
        ),
      )
    })
    inspect("exit status: \{stopped.status}", content="exit status: 0")
  })
}

///|
async test "h2 over TLS 1.3: a client that updates its keys twice while it reads nothing of a response smock is writing gets that response whole once it reads, and the connection goes on; smock then exits with status 0 on SIGTERM" {
  // docs/http2.md, The output bound: "A client that pauses and then reads
  // again gets every response." RFC 8446, section 4.6.3: a KeyUpdate changes
  // the keys of a connection, and nothing of its data. On SIGTERM, "smock
  // exits with status 0 as soon as nothing is in flight" (docs/running.md,
  // The drain).
  //
  // The response waits for a delay, so a task of its own writes it, while the
  // connection's reader reads on and gets the key updates. The task's write
  // waits by then: the client's windows are wide open, and `big_size` octets
  // are more than the sockets hold.
  with_definitions(late_and_small(), dir => {
    with_certificates(certs => {
      let stopped = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        let raw = smock.raw_h2(settings=false, tls=true)
        defer raw.close()
        guard raw.wire is Encrypted(tls) else { fail("not over TLS") }
        raw.send([
          Settings(params=[(0x4, 0x7fffffff)], ack=false),
          WindowUpdate(stream_id=0, increment=0x7fffffff - 65535),
          raw.get(1, "/late"),
        ])
        // smock writes the response from its HEADERS on.
        let opening = raw.runs_until(frame => frame is Headers(stream_id=1, ..))
        @async.sleep(settle_ms)
        tls.update_keys(times=2)
        @async.sleep(settle_ms)
        let body = @buffer.Buffer(size_hint=big_size)
        let others = []
        for ;; {
          guard raw.read_frame() is Some(frame) else {
            others.push("closed")
            break
          }
          if frame is Data(stream_id=1, data~, ..) {
            body.write_bytesview(data)
          } else {
            others.push(raw.render_frame(frame))
          }
          if ends_stream(frame, 1) {
            break
          }
        }
        let whole = body.to_bytes() == @utf8.encode(big_text)
        raw.send([raw.get(3, "/small")])
        inspect(
          (
            $|\{opening}
            $|the response is whole: \{whole}, with other frames: [\{others.join(", ")}]
            $|\{raw.frames_until_stream_ends(3)}
          ),
          content=(
            #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
            #|SETTINGS ACK
            #|HEADERS 1 END_HEADERS [:status: 200, accept-ranges: bytes, smock-mock: m; via=default, date: <now>, content-length: 16777216]
            #|the response is whole: true, with other frames: []
            #|HEADERS 3 END_HEADERS [:status: 200, smock-mock: m; via=default, date: <now>, content-length: 5]
            #|DATA 3 END_STREAM 5 octets
          ),
        )
      })
      inspect("exit status: \{stopped.status}", content="exit status: 0")
    })
  })
}
