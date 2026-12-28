// Seam 2 tests of the mockoon log format for gRPC calls over h2c, as the
// gRPC guide's "The Journal and the metrics" says: a call that a Stub
// answers, or that no Stub matches, writes one Transaction recorded line,
// with POST, the method's path and the HTTP status 200, and no gRPC
// status; a call that a built-in service answers, and one that the
// protocol checks refuse, write none. Lines are compared whole, with only
// the value of `timestamp` masked.

///|
/// A Mock with the set of gRPC's helloworld.proto, the health service on
/// and one gRPC Stub, for the Host localhost, and a second Mock, so that a
/// call for any other Host reaches no Mock.
let mockoon_grpc_mocks : String =
  #|mocks:
  #|  - name: greeter
  #|    hosts: [localhost]
  #|    grpc: { descriptorSet: greeter.binpb, health: true }
  #|  - name: other
  #|    hosts: [other.svc]
  #|stubs:
  #|  - id: hello
  #|    mock: greeter
  #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: hello } }
  #|    response: { json: { message: Hello Tom } }

///|
/// The gRPC status of `reply`, from its trailers or its Trailers-Only
/// HEADERS, or its `:status` when it has none.
fn GrpcReply::outcome(self : GrpcReply) -> String {
  let fields = match self.trailers {
    Some(trailers) => trailers
    None => self.head
  }
  for field in fields {
    if field.0 == "grpc-status" {
      return "grpc-status \{field.1}"
    }
  }
  for field in self.head {
    if field.0 == ":status" {
      return ":status \{field.1}"
    }
  }
  "no status"
}

///|
async test "mockoon: a gRPC call that a Stub answers, one that no Stub matches and one for a Host no Mock answers each write a Transaction recorded line with POST, the path and 200; a health answer and a refused call write none" {
  with_greeter_set([("greeter.yaml", mockoon_grpc_mocks)], dir => {
    let env = { "SMOCK_LOG_FORMAT": "mockoon" }
    let _ = with_smock(["--dir", dir, "--port", "0"], env~, smock => {
      let client = smock.h2c()
      defer client.close()
      let path = "/helloworld.Greeter/SayHello"
      let check = "/grpc.health.v1.Health/Check"
      let out = []
      // docs/grpc/services-and-connections.md, Health, of its answers: "In
      // the `mockoon` log format, they get no line." So it is too for one
      // whose 7 octets wait for a window of 3, and for one that the client
      // resets while it waits. A line of either would come first below.
      let narrow = smock.h2c(
        settings=@http2.Settings::new(initial_window_size=3),
      )
      defer narrow.close()
      let slow = narrow.call(check, body=framed(b""))
      out.push(
        "health, over a narrow window: \{slow.outcome()}, in several DATA: \{slow.data.length() > 1}",
      )
      let raw = smock.raw_h2(settings=false)
      defer raw.close()
      raw.send([
        Settings(params=[(@http2.settings_initial_window_size, 3)], ack=false),
        headers_frame(
          1,
          raw.block(call_fields(check, "localhost")),
          end_stream=false,
        ),
        Data(stream_id=1, data=framed(b""), end_stream=true, padding=0),
      ])
      out.push(
        "health, reset while it waits:\n\{raw.runs_until(data_seen(1, 3))}",
      )
      raw.send([RstStream(stream_id=1, error_code=@http2.error_cancel), fence])
      let more = raw.frames_until_ping_ack()
      out.push(if more == "" { "(no frame after the reset)" } else { more })
      let hello = client.call(path, headers=[("x-case", "hello")])
      out.push("matched: \{hello.outcome()}")
      let health = client.call(check, body=framed(b""))
      out.push("health: \{health.outcome()}")
      let refused = client.call(path, content_type="application/grpc+json")
      out.push("refused: \{refused.outcome()}")
      let unmatched = client.call(path)
      out.push("unmatched: \{unmatched.outcome()}")
      let no_mock = client.call(path, authority="nobody.svc")
      out.push("no Mock: \{no_mock.outcome()}")
      // The lines come in the order the calls ended, so a line of the
      // health answer or of the refusal would come before the last two.
      out.push(masked_lines(smock.transaction_lines(3)))
      inspect(
        out.join("\n"),
        content=(
          #|health, over a narrow window: grpc-status 0, in several DATA: true
          #|health, reset while it waits:
          #|SETTINGS [MAX_CONCURRENT_STREAMS=100, MAX_HEADER_LIST_SIZE=32768]
          #|SETTINGS ACK
          #|HEADERS 1 END_HEADERS [:status: 200, content-type: application/grpc, date: <now>]
          #|DATA 1: 1 frames, 3 octets
          #|(no frame after the reset)
          #|matched: grpc-status 0
          #|health: grpc-status 0
          #|refused: grpc-status 12
          #|unmatched: grpc-status 12
          #|no Mock: grpc-status 12
          #|{"app":"smock","environmentName":"greeter","level":"info","message":"Transaction recorded","requestMethod":"POST","requestPath":"/helloworld.Greeter/SayHello","requestProxied":false,"responseStatus":200,"timestamp":"<timestamp>"}
          #|{"app":"smock","environmentName":"greeter","level":"info","message":"Transaction recorded","requestMethod":"POST","requestPath":"/helloworld.Greeter/SayHello","requestProxied":false,"responseStatus":200,"timestamp":"<timestamp>"}
          #|{"app":"smock","level":"info","message":"Transaction recorded","requestMethod":"POST","requestPath":"/helloworld.Greeter/SayHello","requestProxied":false,"responseStatus":200,"timestamp":"<timestamp>"}
        ),
      )
    })
  })
}
