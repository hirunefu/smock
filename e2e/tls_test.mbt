// HTTPS on the TLS port. The clients trust only the test root CA, so a
// handshake succeeds only when smock sends the intermediate CA along with
// its leaf certificate.

///|
async test "with a certificate chain and its key, smock serves HTTPS on the TLS port with the same responses as on the plain port, for RSA and ECDSA keys" {
  with_definitions([("users.json", users)], dir => {
    with_certificates(certs => {
      let out = []
      let pairs = [
        ("RSA", certs.rsa_chain, certs.rsa_key),
        ("ECDSA", certs.ecdsa_chain, certs.ecdsa_key),
      ]
      for pair in pairs {
        let (kind, cert, key) = pair
        let _ = with_smock(
          ["--dir", dir, "--port", "0", ..certs.args(cert~, key~)],
          smock => {
            let plain = smock.exchange(Plain, get_user)
            let tls = smock.exchange(Tls(certs), get_user)
            out.push(
              "\{kind}, same as on the plain port: \{tls == plain}\n\{tls}",
            )
          },
        )
      }
      inspect(
        out.join("\n---\n"),
        content=(
          #|RSA, same as on the plain port: true
          #|HTTP/1.1 200 OK
          #|Content-Type: application/json
          #|X-Source: smock
          #|Smock-Mock: users; via=default
          #|Date: <now>
          #|Connection: close
          #|Content-Length: 23
          #|
          #|{"id":1,"name":"Alice"}
          #|---
          #|ECDSA, same as on the plain port: true
          #|HTTP/1.1 200 OK
          #|Content-Type: application/json
          #|X-Source: smock
          #|Smock-Mock: users; via=default
          #|Date: <now>
          #|Connection: close
          #|Content-Length: 23
          #|
          #|{"id":1,"name":"Alice"}
        ),
      )
    })
  })
}

///|
async test "smock serve refuses to start when only one TLS file is set, a file cannot be read or parsed, or the key does not match the certificate" {
  with_certificates(certs => {
    let missing = "\{certs.dir}/missing.pem"
    let not_pem = "\{certs.dir}/notes.txt"
    write(certs.dir, "notes.txt", "not PEM\n")
    // A directory, such as a Secret volume, instead of a file in it.
    let secret_dir = "\{certs.dir}/secret"
    @fs.mkdir(secret_dir)
    let runs : Array[(Array[String], Map[String, String])] = [
      (["--tls-cert-file", certs.rsa_chain], Map([])),
      ([], { "SMOCK_TLS_KEY_FILE": certs.rsa_key }),
      (["--tls-cert-file", "", "--tls-key-file", certs.rsa_key], Map([])),
      (certs.args(cert=missing), Map([])),
      (certs.args(key=missing), Map([])),
      (certs.args(cert=secret_dir), Map([])),
      (certs.args(cert=not_pem), Map([])),
      (certs.args(cert=certs.rsa_key), Map([])),
      (certs.args(key=not_pem), Map([])),
      (certs.args(key=certs.rsa_chain), Map([])),
      (certs.args(key=certs.other_key), Map([])),
      (certs.args(key=certs.ecdsa_key), Map([])),
      (certs.args(cert=certs.ecdsa_chain), Map([])),
    ]
    let out = []
    for run in runs {
      let (args, env) = run
      let stopped = run_smock(["serve", "--port", "0", ..args], env~)
      out.push(
        hide_dir(
          "status \{stopped.status}\n\{log_entries(stopped.logs)}",
          certs,
        ),
      )
    }
    inspect(
      out.join("\n---\n"),
      content=(
        #|status 2
        #|not JSON: smock serve: invalid value "$CERTS/rsa-chain.pem" for --tls-cert-file (SMOCK_TLS_CERT_FILE): needs --tls-key-file (SMOCK_TLS_KEY_FILE) as well
        #|---
        #|status 2
        #|not JSON: smock serve: invalid value "$CERTS/rsa-key.pem" for --tls-key-file (SMOCK_TLS_KEY_FILE): needs --tls-cert-file (SMOCK_TLS_CERT_FILE) as well
        #|---
        #|status 2
        #|not JSON: smock serve: invalid value "" for --tls-cert-file (SMOCK_TLS_CERT_FILE): must not be empty
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/missing.pem","keyFile":"*/rsa-key.pem","error":"cannot read the certificate file: no such file"}
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/rsa-chain.pem","keyFile":"*/missing.pem","error":"cannot read the key file: no such file"}
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/secret","keyFile":"*/rsa-key.pem","error":"cannot read the certificate file: is a directory"}
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/notes.txt","keyFile":"*/rsa-key.pem","error":"certificate file: no PEM certificate found"}
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/rsa-key.pem","keyFile":"*/rsa-key.pem","error":"certificate file: no PEM certificate found"}
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/rsa-chain.pem","keyFile":"*/notes.txt","error":"key file: no PEM private key found"}
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/rsa-chain.pem","keyFile":"*/rsa-chain.pem","error":"key file: no PEM private key found"}
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/rsa-chain.pem","keyFile":"*/other-key.pem","error":"the private key does not match the leaf certificate"}
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/rsa-chain.pem","keyFile":"*/ecdsa-key.pem","error":"the private key does not match the leaf certificate"}
        #|---
        #|status 1
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"error","msg":"cannot load the TLS certificate","mock":"","certFile":"*/ecdsa-chain.pem","keyFile":"*/rsa-key.pem","error":"the private key does not match the leaf certificate"}
      ),
    )
  })
}

///|
async test "the TLS settings can come from SMOCK_ environment variables, and the listening entry of the TLS port names its certificate files" {
  with_certificates(certs => {
    let stopped = with_smock(
      [],
      env={
        "SMOCK_PORT": "0",
        "SMOCK_TLS_PORT": "0",
        "SMOCK_TLS_CERT_FILE": certs.ecdsa_chain,
        "SMOCK_TLS_KEY_FILE": certs.ecdsa_key,
      },
      smock => {
        let response = smock.exchange(Tls(certs), get_user)
        inspect(response.has_prefix("HTTP/1.1 404 Not Found"), content="true")
      },
    )
    inspect(
      log_entries(stopped.logs),
      content=(
        #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
        #|{"level":"info","msg":"random seed","seed":"*"}
        #|{"level":"info","msg":"journal byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"state byte bound","maxBytes":"*","source":"*","memoryLimit":"*"}
        #|{"level":"info","msg":"listening","listener":"admin","address":"0.0.0.0:*","protocols":["http/1.1"]}
        #|{"level":"info","msg":"listening","listener":"plain","address":"0.0.0.0:*","protocols":["http/1.1","h2c"]}
        #|{"level":"info","msg":"listening","listener":"tls","address":"0.0.0.0:*","protocols":["h2","http/1.1"],"certFile":"*/ecdsa-chain.pem","keyFile":"*/ecdsa-key.pem"}
        #|{"level":"info","msg":"drain started","timeoutMs":20000}
        #|{"level":"info","msg":"drain ended","connectionsCut":0}
      ),
    )
  })
}

///|
async test "ALPN: a client offering h2 and http/1.1, or h2 alone, gets h2 and is served over HTTP/2; one offering http/1.1 alone, or no ALPN, gets HTTP/1.1; one offering neither fails the handshake" {
  with_definitions([("users.json", users)], dir => {
    with_certificates(certs => {
      let _ = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        let out = []
        let offers = [
          ["h2", "http/1.1"],
          ["h2"],
          ["http/1.1"],
          [],
          ["spdy/3.1"],
        ]
        for offer in offers {
          out.push("offers [\{offer.join(", ")}]: \{smock.alpn_offer(offer)}")
        }
        inspect(
          out.join("\n"),
          content=(
            #|offers [h2, http/1.1]: ALPN h2, HTTP/2 200
            #|offers [h2]: ALPN h2, HTTP/2 200
            #|offers [http/1.1]: ALPN http/1.1, HTTP/1.1 200 OK
            #|offers []: ALPN none, HTTP/1.1 200 OK
            #|offers [spdy/3.1]: handshake failed: smock sent alert no_application_protocol
          ),
        )
      })
    })
  })
}

///|
async test "with --tls-http2 off, or SMOCK_TLS_HTTP2=off, ALPN offers http/1.1 alone: h2 and http/1.1 get HTTP/1.1, h2 alone fails the handshake, the TLS port's listening entry names http/1.1 alone, and the plain port still serves h2c" {
  with_definitions([("users.json", users)], dir => {
    with_certificates(certs => {
      let out = []
      let runs : Array[(String, Array[String], Map[String, String])] = [
        ("--tls-http2 off", ["--tls-http2", "off"], Map([])),
        ("SMOCK_TLS_HTTP2=off", [], { "SMOCK_TLS_HTTP2": "off" }),
        (
          "--tls-http2 on over SMOCK_TLS_HTTP2=off",
          ["--tls-http2", "on"],
          { "SMOCK_TLS_HTTP2": "off" },
        ),
      ]
      for run in runs {
        let (label, args, env) = run
        out.push("\{label}:")
        let stopped = with_smock(
          ["--dir", dir, "--port", "0", ..args, ..certs.args()],
          env~,
          smock => {
            let offers = [["h2", "http/1.1"], ["h2"], ["http/1.1"], []]
            for offer in offers {
              out.push(
                "offers [\{offer.join(", ")}]: \{smock.alpn_offer(offer)}",
              )
            }
            let client = smock.h2c()
            defer client.close()
            let response = client.request(
              "GET",
              "/users/1",
              authority="localhost",
            )
            out.push("h2c on the plain port: HTTP/2 \{response.status}")
          },
        )
        out.push(
          log_entries(
            stopped.logs.filter(line => line.contains("\"listener\":\"tls\"")),
          ),
        )
      }
      inspect(
        out.join("\n"),
        content=(
          #|--tls-http2 off:
          #|offers [h2, http/1.1]: ALPN http/1.1, HTTP/1.1 200 OK
          #|offers [h2]: handshake failed: smock sent alert no_application_protocol
          #|offers [http/1.1]: ALPN http/1.1, HTTP/1.1 200 OK
          #|offers []: ALPN none, HTTP/1.1 200 OK
          #|h2c on the plain port: HTTP/2 200
          #|{"level":"info","msg":"listening","listener":"tls","address":"0.0.0.0:*","protocols":["http/1.1"],"certFile":"*/rsa-chain.pem","keyFile":"*/rsa-key.pem"}
          #|SMOCK_TLS_HTTP2=off:
          #|offers [h2, http/1.1]: ALPN http/1.1, HTTP/1.1 200 OK
          #|offers [h2]: handshake failed: smock sent alert no_application_protocol
          #|offers [http/1.1]: ALPN http/1.1, HTTP/1.1 200 OK
          #|offers []: ALPN none, HTTP/1.1 200 OK
          #|h2c on the plain port: HTTP/2 200
          #|{"level":"info","msg":"listening","listener":"tls","address":"0.0.0.0:*","protocols":["http/1.1"],"certFile":"*/rsa-chain.pem","keyFile":"*/rsa-key.pem"}
          #|--tls-http2 on over SMOCK_TLS_HTTP2=off:
          #|offers [h2, http/1.1]: ALPN h2, HTTP/2 200
          #|offers [h2]: ALPN h2, HTTP/2 200
          #|offers [http/1.1]: ALPN http/1.1, HTTP/1.1 200 OK
          #|offers []: ALPN none, HTTP/1.1 200 OK
          #|h2c on the plain port: HTTP/2 200
          #|{"level":"info","msg":"listening","listener":"tls","address":"0.0.0.0:*","protocols":["h2","http/1.1"],"certFile":"*/rsa-chain.pem","keyFile":"*/rsa-key.pem"}
        ),
      )
    })
  })
}

///|
async test "over TLS 1.2, a client that asks to renegotiate its idle HTTP/1.1 connection gets the no_renegotiation alert at once, long before the idle timeout" {
  // docs/running.md, HTTPS: "smock never renegotiates a TLS 1.2 connection.
  // Over HTTP/1.1, a client that asks for it gets the `no_renegotiation`
  // alert (RFC 5246, section 7.2.2)." By that section, the server sends it
  // "in response to a client hello after initial handshaking", and it "is
  // always a warning": the octets 1 (warning) and 100 (no_renegotiation),
  // 01 64 in hexadecimal (section 7.2). A client waits for the answer
  // before it sends anything more, so nothing else would bring the alert
  // out. The idle timeout is a minute, by default. The other client offers
  // no ALPN either, so it gets HTTP/1.1 (HTTPS), and the 200 of its Stub.
  with_definitions([("users.json", users)], dir => {
    with_certificates(certs => {
      let _ = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        // s_client asks to renegotiate when it reads a line that starts
        // with R, once its handshake is done, and `-msg` shows each message
        // it sends or receives, with its octets. It offers no ALPN.
        write(certs.dir, "renegotiate.txt", "R\n")
        let (_, messages) = run_openssl(
          [
            "s_client",
            "-connect",
            "127.0.0.1:\{smock.tls_port}",
            "-tls1_2",
            "-msg",
          ],
          stdin="\{certs.dir}/renegotiate.txt",
        )
        inspect(
          (
            $|the first alert from smock: \{line_following(messages, "<<< TLS 1.2, Alert")}
            $|another client: \{status_line(smock.exchange(Tls(certs), get_user))}
          ),
          content=(
            #|the first alert from smock: 01 64
            #|another client: HTTP/1.1 200 OK
          ),
        )
      })
    })
  })
}

///|
async test "SNI never chooses the Mock: a request whose SNI names one Mock's Host and whose Host header names another's is answered by the Mock of its Host header" {
  with_definitions(users_and_orders, dir => {
    with_certificates(certs => {
      let _ = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        let out = []
        let cases = [
          ("orders.example.com", "users.example.com"),
          ("users.example.com", "orders.example.com"),
          ("unknown.example.com", "orders.example.com"),
        ]
        for case in cases {
          let (sni, host) = case
          let request = "GET /x HTTP/1.1\r\nHost: \{host}\r\nConnection: close\r\n\r\n"
          out.push(
            "SNI \{sni}, Host \{host}:\n" +
            smock.s_client(certs, ["-servername", sni], request, show=[
              ["Verify return code:"],
              ["HTTP/"],
              ["from "],
            ]),
          )
        }
        inspect(
          out.join("\n---\n"),
          content=(
            #|SNI orders.example.com, Host users.example.com:
            #|status 0
            #|Verify return code: 0 (ok)
            #|HTTP/1.1 200 OK
            #|from users
            #|---
            #|SNI users.example.com, Host orders.example.com:
            #|status 0
            #|Verify return code: 0 (ok)
            #|HTTP/1.1 200 OK
            #|from orders
            #|---
            #|SNI unknown.example.com, Host orders.example.com:
            #|status 0
            #|Verify return code: 0 (ok)
            #|HTTP/1.1 200 OK
            #|from orders
          ),
        )
      })
    })
  })
}

///|
/// Reads from `tcp` until smock closes the connection, ignoring what it
/// sends first, such as a TLS alert. Returns whether it closed in time.
async fn ends(tcp : @socket.Tcp) -> Bool {
  let closed = @async.with_timeout_opt(patience_ms, () => {
    while tcp.read_some() is Some(_) {

    }
  })
  closed is Some(_)
}

///|
async test "a stalled or failed handshake affects only its own connection, and the idle timeout ends a stalled one" {
  with_definitions([("users.json", users)], dir => {
    with_certificates(certs => {
      let _ = with_smock(
        [
          "--dir",
          dir,
          "--port",
          "0",
          "--idle-timeout-ms",
          "1500",
          ..certs.args(),
        ],
        smock => {
          let address = @socket.Addr::parse("127.0.0.1:\{smock.tls_port}")
          // The first bytes of a TLS record, then nothing more.
          let since = @async.now()
          let stalled = @socket.Tcp::connect(address)
          defer stalled.close()
          stalled.write(b"\x16\x03\x01\x02\x00\x01")
          // Plain HTTP on the TLS port: the handshake fails.
          let failed = @socket.Tcp::connect(address)
          defer failed.close()
          failed.write(get_user)
          let out = [
            "the failed handshake's connection is closed: \{ends(failed)}",
            "HTTPS meanwhile: " +
            status_line(smock.exchange(Tls(certs), get_user)),
            "HTTP meanwhile: " + status_line(smock.exchange(Plain, get_user)),
          ]
          let stalled_closed = ends(stalled)
          let elapsed = @async.now() - since
          out.push(
            "the stalled handshake's connection is closed after the idle timeout: \{stalled_closed && elapsed >= 1500}",
          )
          inspect(
            out.join("\n"),
            content=(
              #|the failed handshake's connection is closed: true
              #|HTTPS meanwhile: HTTP/1.1 200 OK
              #|HTTP meanwhile: HTTP/1.1 200 OK
              #|the stalled handshake's connection is closed after the idle timeout: true
            ),
          )
        },
      )
    })
  })
}

///|
/// How many sockets the process `pid` has open: those it listens on, its
/// connections and any of its own, but no file that it reads now and then.
async fn open_sockets(pid : Int32) -> Int32 {
  let fds = "/proc/\{pid}/fd"
  let mut sockets = 0
  for fd in @fs.readdir(fds) {
    // A file closed since the directory was read is no open socket.
    let kind = @fs.kind("\{fds}/\{fd}") catch { _ => continue }
    if kind is Socket {
      sockets += 1
    }
  }
  sockets
}

///|
/// Has a client connect to `port`, do `begin` once smock has taken the
/// connection, and close it; then waits until smock has closed its end,
/// which is when it has no more than `idle` sockets open again, as before
/// the first connection. The wait ends well before the idle timeout, 60 s
/// by default, could close the connection.
async fn client_leaves(
  smock : Smock,
  port : Int32,
  idle : Int32,
  begin : async (@socket.Tcp) -> Unit,
) -> String {
  let until = (reached : (Int32) -> Bool) => {
    let done = wait_for(patience_ms, () => {
      if reached(open_sockets(smock.pid)) {
        Some(())
      } else {
        None
      }
    })
    done is Some(_)
  }
  let ready = until(sockets => sockets <= idle)
  let tcp = @socket.Tcp::connect(@socket.Addr::parse("127.0.0.1:\{port}"))
  let taken = {
    defer tcp.close()
    let taken = until(sockets => sockets > idle)
    begin(tcp)
    taken
  }
  let closed = until(sockets => sockets <= idle)
  if ready && taken && closed {
    "smock closed its end"
  } else {
    "no other connection: \{ready}, taken: \{taken}, smock closed its end: \{closed}"
  }
}

///|
/// Drives the client's side of a TLS handshake over `tcp` until the client
/// is done, and does not send what it then owes: its last flight, which
/// smock waits for (TLS 1.3; RFC 8446, section 2). The client has read all
/// that smock sent, so closing `tcp` sends a FIN, not an RST.
async fn handshake_without_last_flight(tcp : @socket.Tcp) -> Unit {
  let tls = @openssl.ClientConfig(trusted=@utf8.encode(@testcerts.root_ca), alpn=[]).connect(
    server_name="localhost",
  )
  let input = FixedArray::make(16 * 1024, b'\x00')
  let handshake = @async.with_timeout_opt(patience_ms, () => {
    while !tls.handshake() {
      let output = tls.take_output()
      if output.length() > 0 {
        tcp.write(output)
      }
      let n = tcp.read(input)
      if n == 0 {
        fail("smock closed the connection during the handshake")
      }
      tls.receive(input.unsafe_reinterpret_as_bytes()[:n])
    }
  })
  guard handshake is Some(_) else { fail("no TLS handshake in time") }
}

///|
async test "when a client closes its connection before a request or during the TLS handshake, smock closes its end too, long before the idle timeout, keeps serving and logs nothing" {
  // docs/running.md, Limits and timeouts: "When a client closes its
  // connection while smock waits for the TLS handshake, for a request or
  // for the rest of one, and no response is in progress, smock closes its
  // end too, without a response, and logs nothing." RFC 9112, section 9.5,
  // asks a server to respond to a closure, "since prompt closure of both
  // sides of a connection enables allocated system resources to be
  // reclaimed".
  with_definitions([("users.json", users)], dir => {
    with_certificates(certs => {
      let stopped = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        let idle = open_sockets(smock.pid)
        let out = [
          "nothing sent: \{client_leaves(smock, smock.port, idle, _ => ())}",
          "half a request head: " +
          client_leaves(smock, smock.port, idle, tcp => {
            tcp.write("GET /users/1 HTTP/1.1\r\nHost: local")
          }),
          // The first octets of a TLS record, as in the test above.
          "part of a ClientHello: " +
          client_leaves(smock, smock.tls_port, idle, tcp => {
            tcp.write(b"\x16\x03\x01\x02\x00\x01")
          }),
          "all of the handshake but the client's last flight: " +
          client_leaves(
            smock,
            smock.tls_port,
            idle,
            handshake_without_last_flight,
          ),
          "HTTPS after them: " +
          status_line(smock.exchange(Tls(certs), get_user)),
          "HTTP after them: " + status_line(smock.exchange(Plain, get_user)),
        ]
        inspect(
          out.join("\n"),
          content=(
            #|nothing sent: smock closed its end
            #|half a request head: smock closed its end
            #|part of a ClientHello: smock closed its end
            #|all of the handshake but the client's last flight: smock closed its end
            #|HTTPS after them: HTTP/1.1 200 OK
            #|HTTP after them: HTTP/1.1 200 OK
          ),
        )
      })
      inspect(log_entries(stopped.logs), content=startup_only)
    })
  })
}

///|
async test "over TLS, a close Fault whose client goes away during its delay is in the Journal once the delay is over; smock keeps serving and logs nothing" {
  // docs/definition-files/faults.md: "A Stub with both a delay and a
  // connection Fault waits first, then fails." docs/admin-api.md, The
  // Journal: a request ended by a connection Fault is in the Journal "when
  // the connection closes". docs/running.md, Logs: "It logs nothing per
  // request." When it closes the connection, smock attempts to send
  // close_notify, as RFC 9112, section 9.8, has a server do, and by then no
  // client is there to take it.
  let defs =
    #|{ "mocks": [{ "name": "m" }],
    #|  "stubs": [
    #|    { "id": "hello", "mock": "m", "request": { "path": "/hello" },
    #|      "response": { "status": 200, "body": "hello" } },
    #|    { "id": "late", "mock": "m", "request": { "path": "/late" },
    #|      "response": { "status": 200, "body": "never sent" },
    #|      "fault": { "delay": { "fixed": 1000 },
    #|        "connection": { "kind": "close" } } } ] }
  with_definitions([("m.json", defs)], dir => {
    with_certificates(certs => {
      let stopped = with_smock(["--dir", dir, "--port", "0", ..certs.args()], smock => {
        // When the Journal had the request for `path`, at the latest.
        let recorded = (path : String) => {
          wait_for(patience_ms, () => {
            if smock.journal_endings().contains("GET \{path}: ") {
              Some(@async.now())
            } else {
              None
            }
          })
        }
        let tls = smock.tls(alpn=["http/1.1"])
        let since = @async.now()
        {
          defer tls.close()
          tls.write(
            @utf8.encode(
              raw_request("GET", "/hello", host="localhost") +
              raw_request("GET", "/late", host="localhost"),
            ),
          )
          // Both requests came in one TLS record, so once the first is
          // recorded smock has both, and has written the first answer. The
          // client closes with that answer unread, which sends smock an
          // RST. Should all this take longer than the delay, close_notify
          // goes out before the client leaves, and all that follows holds.
          guard recorded("/hello") is Some(_) else {
            fail("/hello is not recorded")
          }
        }
        guard recorded("/late") is Some(at) else {
          fail("/late is not recorded")
        }
        inspect(
          (
            $|\{smock.journal_endings()}
            $|/late recorded once the delay was over: \{at - since >= 1000}
            $|a request after it: \{status_line(smock.exchange(Tls(certs), "GET /hello HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"))}
          ),
          content=(
            #|GET /hello: 200
            #|GET /late: fault close
            #|/late recorded once the delay was over: true
            #|a request after it: HTTP/1.1 200 OK
          ),
        )
      })
      inspect("exit status \{stopped.status}", content="exit status 0")
      inspect(log_entries(stopped.logs), content=startup_only)
    })
  })
}
