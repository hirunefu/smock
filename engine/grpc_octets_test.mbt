// Seam 1 tests of what a gRPC call is in and out of the engine: the octets of
// its message, decoded with the set of the Mock that answers it, and the
// octets of its answer, ready to frame. The sets are gRPC's helloworld.proto
// (greeter_set_test.mbt) and its second version, whose messages have one more
// field, `version` (greeter_v2_set_test.mbt), details.binpb
// (details_set_test.mbt), wide.proto (wide_set_test.mbt) and notes.binpb
// (notes_set_test.mbt).

///|
/// The method these tests call.
let hello_path : String = "/helloworld.Greeter/SayHello"

///|
/// Sends a gRPC call to `path` whose message is `message`, as received, with
/// the metadata `headers` and without a Session.
fn Harness::call_octets(
  self : Harness,
  path : String,
  message : Bytes,
  headers~ : Array[(String, String)] = [],
) -> @engine.Outcome raise @protobuf.DecodeError {
  self.engine.handle_call(
    self.engine.find_call({
      path,
      metadata: headers,
      message,
      octets: 5 + message.length(),
    }),
    session=None,
    now=self.now,
    rand=self.rand,
  )
}

///|
/// The whole answer to the call of `outcome`: how it ends (`grpc_part`), its
/// message in hex and the value of its `grpc-status-details-bin`, those it
/// has; then, for smock's own answer in place of a reply that does not fit
/// its types, the status of that reply and why it does not fit.
fn answer_octets(outcome : @engine.Outcome) -> String raise {
  let lines = [grpc_part(outcome)]
  match call_answer(outcome).kind {
    Reply(message~, ..) => lines.push("message: \{@hex.encode(message)}")
    Error(details=Some(details), ..) =>
      lines.push("details: \{@utf8.decode(details)}")
    Own(unfit=Some({ planned, error, })) =>
      lines.push("in place of \{planned.name()}: \{error.at}: \{error.message}")
    Error(details=None, ..) | Own(unfit=None) => ()
  }
  lines.join("\n")
}

///|
/// The status, `grpcStatus` and `templateError` that the Journal entry of
/// `outcome` has now.
fn entry_status(outcome : @engine.Outcome) -> String {
  answer_members(outcome).stringify()
}

///|
/// The Mock `greeter`, the Default Mock, with the set `set`, and gRPC Stubs on
/// SayHello, told apart by `x-case`.
fn octets_greeter(set : String) -> Array[(String, String)] {
  [
    (
      "greeter.yaml",
      (
        $|mocks:
        $|  - name: greeter
        $|    default: true
        $|    grpc: { descriptorSet: \{set} }
        $|
      ) +
      (
        #|stubs:
        #|  - id: empty
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: empty } }
        #|    response: { headers: { x-trace: abc } }
        #|  - id: rendered-empty
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: rendered-empty } }
        #|    response: { template: true, headers: { x-trace: "${body.name}" } }
        #|  - id: templated
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: templated } }
        #|    response:
        #|      template: true
        #|      headers: { x-trace: abc }
        #|      grpc:
        #|        status: NOT_FOUND
        #|        message: no user called ${body.name}
        #|        trailers: { x-took: "3" }
        #|        details:
        #|          - "@type": type.googleapis.com/google.rpc.ErrorInfo
        #|            reason: USER_UNKNOWN
        #|            domain: greeter.svc
        #|            metadata: { name: "${body.name}" }
        #|          - "@type": "type.googleapis.com/${header.x-type}"
        #|            fieldViolations: [{ field: name, description: "no user called ${body.name}" }]
        #|  - id: misfit-detail
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: misfit-detail } }
        #|    responses:
        #|      - template: true
        #|        grpc:
        #|          status: NOT_FOUND
        #|          details:
        #|            - { "@type": type.googleapis.com/google.rpc.RetryInfo, retryDelay: "${body.name}" }
        #|  - id: misfit
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: misfit } }
        #|    response:
        #|      template: true
        #|      headers: { x-trace: abc }
        #|      json: { version: "${body.name}" }
        #|      grpc: { message: fine, trailers: { x-took: "3" } }
        #|  - id: misfits
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: misfits } }
        #|    responses: [{ template: true, json: { version: "${body.name}" } }]
      ),
    ),
  ]
}

///|
/// An engine that serves `octets_greeter` with details.binpb.
fn octets_harness() -> Harness raise {
  harness(octets_greeter("details.binpb"), body_files=details_body_files())
}

///|
test "a call's message is decoded with the method's input type: the Stubs and the Journal see its JSON, and a message of no octets is one with every field at its default" {
  let h = octets_harness()
  let shown = (message : Bytes) => {
    let outcome = h.call_octets(hello_path, message, headers=[
      ("x-case", "empty"),
    ])
    guard outcome.journal is Some(entry) else { fail("no entry") }
    let { meth, target, version, body, .. } = entry.request
    "\{meth} \{target} \{version} \{@utf8.decode(body)}, \{entry.body_size} octets"
  }
  inspect(
    [shown(b"\x0a\x03Tom"), shown(b"")].join("\n"),
    content=(
      #|POST /helloworld.Greeter/SayHello HTTP/2 {"name":"Tom"}, 10 octets
      #|POST /helloworld.Greeter/SayHello HTTP/2 {"name":""}, 5 octets
    ),
  )
}

///|
test "a Stub without json answers an empty message, with OK, as written or with template on" {
  // "A Stub without `json` answers an empty message, with every field at its
  // default" (grpc/messages.md, The reply): no octets.
  let h = octets_harness()
  let answer = (case_ : String) => {
    let outcome = h.call_octets(hello_path, b"\x0a\x03Tom", headers=[
      ("x-case", case_),
    ])
    head(outcome) + answer_octets(outcome)
  }
  inspect(
    [answer("empty"), answer("rendered-empty")].join("\n"),
    content=(
      #|200
      #|x-trace: abc
      #|Smock-Mock: greeter; via=default
      #|OK
      #|message: 
      #|200
      #|x-trace: Tom
      #|Smock-Mock: greeter; via=default
      #|OK
      #|message: 
    ),
  )
}

///|
test "an error with rendered details carries protoc's google.rpc.Status, beside its initial and trailing metadata, and no message" {
  let h = octets_harness()
  let outcome = h.call_octets(hello_path, b"\x0a\x03Ann", headers=[
    ("x-case", "templated"),
    ("x-type", "google.rpc.BadRequest"),
  ])
  // The value is fixtures/protobuf/details/templated.binpb in base64.
  inspect(
    head(outcome) + answer_octets(outcome),
    content=(
      #|200
      #|x-trace: abc
      #|Smock-Mock: greeter; via=default
      #|NOT_FOUND
      #|grpc-message: no user called Ann
      #|x-took: 3
      #|details: CAUSEm5vIHVzZXIgY2FsbGVkIEFubhpUCih0eXBlLmdvb2dsZWFwaXMuY29tL2dvb2dsZS5ycGMuRXJyb3JJbmZvEigKDFVTRVJfVU5LTk9XThILZ3JlZXRlci5zdmMaCwoEbmFtZRIDQW5uGkkKKXR5cGUuZ29vZ2xlYXBpcy5jb20vZ29vZ2xlLnJwYy5CYWRSZXF1ZXN0EhwKGgoEbmFtZRISbm8gdXNlciBjYWxsZWQgQW5u
    ),
  )
}

///|
test "a rendered reply or detail that does not fit its type gets smock's own INTERNAL template failed, with none of the Stub's metadata; its entry keeps the status the Stub planned until the answer is sent, and a rendering shows the same answer" {
  let h = octets_harness()
  let answer = (id : String, x_type : String) => {
    let outcome = h.call_octets(hello_path, b"\x0a\x03Ann", headers=[
      ("x-case", id),
      ("x-type", x_type),
    ])
    guard call_answer(outcome).kind is Own(unfit~) else {
      fail("not smock's own")
    }
    guard unfit is Some({ error, .. }) else {
      fail("nothing that does not fit")
    }
    // A client that cancels the call before its answer is sent leaves the
    // entry with "the `grpcStatus` that its Stub's reply planned"
    // (grpc/state-and-faults.md, A client that resets at its deadline).
    let planned = entry_status(outcome)
    outcome.journal.unwrap().set_grpc_status(Internal, template_error=error)
    let sample : Json = {
      "path": hello_path,
      "headers": { "x-type": Json::string(x_type) },
      "body": "{\"name\":\"Ann\"}",
    }
    guard @json.parse(h.render(id, sample))
      is { "response": { "grpc": grpc, .. }, "templateError": shown, .. } else {
      fail("no rendering")
    }
    [
      "\{id}:",
      head(outcome) + answer_octets(outcome),
      "planned \{planned}",
      "sent \{entry_status(outcome)}",
      "rendered \{grpc.stringify()}, the same error: \{shown == ToJson::to_json(error)}",
    ].join("\n")
  }
  inspect(
    [
      answer("misfit", "-"),
      answer("misfits", "-"),
      answer("templated", "google.rpc.Status"),
      answer("misfit-detail", "-"),
    ].join("\n---\n"),
    content=(
      #|misfit:
      #|200
      #|Smock-Mock: greeter; via=default
      #|INTERNAL
      #|grpc-message: template failed
      #|in place of OK: /response/json/version: is not a field of helloworld.HelloReply
      #|planned {"stub":"misfit","status":200,"grpcStatus":"OK","templateError":null}
      #|sent {"stub":"misfit","status":200,"grpcStatus":"INTERNAL","templateError":{"at":"/response/json/version","message":"is not a field of helloworld.HelloReply"}}
      #|rendered {"status":"INTERNAL","message":"template failed","trailers":[],"details":[]}, the same error: true
      #|---
      #|misfits:
      #|200
      #|Smock-Mock: greeter; via=default
      #|INTERNAL
      #|grpc-message: template failed
      #|in place of OK: /responses/0/json/version: is not a field of helloworld.HelloReply
      #|planned {"stub":"misfits","status":200,"grpcStatus":"OK","templateError":null}
      #|sent {"stub":"misfits","status":200,"grpcStatus":"INTERNAL","templateError":{"at":"/responses/0/json/version","message":"is not a field of helloworld.HelloReply"}}
      #|rendered {"status":"INTERNAL","message":"template failed","trailers":[],"details":[]}, the same error: true
      #|---
      #|templated:
      #|200
      #|Smock-Mock: greeter; via=default
      #|INTERNAL
      #|grpc-message: template failed
      #|in place of NOT_FOUND: /response/grpc/details/1/@type: names the type google.rpc.Status, which the Descriptor set does not define
      #|planned {"stub":"templated","status":200,"grpcStatus":"NOT_FOUND","templateError":null}
      #|sent {"stub":"templated","status":200,"grpcStatus":"INTERNAL","templateError":{"at":"/response/grpc/details/1/@type","message":"names the type google.rpc.Status, which the Descriptor set does not define"}}
      #|rendered {"status":"INTERNAL","message":"template failed","trailers":[],"details":[]}, the same error: true
      #|---
      #|misfit-detail:
      #|200
      #|Smock-Mock: greeter; via=default
      #|INTERNAL
      #|grpc-message: template failed
      #|in place of NOT_FOUND: /responses/0/grpc/details/0/retryDelay: must be a duration from "-315576000000.999999999s" to "315576000000.999999999s": seconds, with at most 9 fractional digits, then "s", such as "1.500s": the field retry_delay of google.rpc.RetryInfo has the type google.protobuf.Duration
      #|planned {"stub":"misfit-detail","status":200,"grpcStatus":"NOT_FOUND","templateError":null}
      #|sent {"stub":"misfit-detail","status":200,"grpcStatus":"INTERNAL","templateError":{"at":"/responses/0/grpc/details/0/retryDelay","message":"must be a duration from \"-315576000000.999999999s\" to \"315576000000.999999999s\": seconds, with at most 9 fractional digits, then \"s\", such as \"1.500s\": the field retry_delay of google.rpc.RetryInfo has the type google.protobuf.Duration"}}
      #|rendered {"status":"INTERNAL","message":"template failed","trailers":[],"details":[]}, the same error: true
    ),
  )
}

///|
/// What a call to `path` with the message `message` and the `x-case` `empty`
/// gets: how it ends, or why its message is refused.
fn Harness::taken(self : Harness, path : String, message : Bytes) -> String {
  try self.call_octets(path, message, headers=[("x-case", "empty")]) catch {
    TooLarge(limit~) => "over \{limit} octets"
    TooManyValues(limit~) => "over \{limit} values"
    DecodeError(..) => "does not decode"
  } noraise {
    outcome => grpc_part(outcome)
  }
}

///|
test "a message that does not decode raises before anything is decided: no Stub is tried and no number is drawn" {
  let h = octets_harness()
  // A name of 5 octets, of which 1 is there.
  inspect(h.taken(hello_path, b"\x0a\x05T"), content="does not decode")
  // A call that a Stub answers takes one number.
  let fresh = octets_harness()
  let _ = fresh.taken(hello_path, b"")
  let first = octets_harness().rand.uint64()
  assert_eq(h.rand.uint64(), first)
  assert_not_eq(fresh.rand.uint64(), first)
  // The message of a call to a method that streams is never read.
  inspect(
    h.taken("/helloworld.Greeter/SayHelloStreamReply", b"\x0a\x05T"),
    content=(
      #|UNIMPLEMENTED
      #|grpc-message: streaming methods are not served yet
      #|smock-near-miss: empty; failed=path
    ),
  )
}

///|
test "the bounds on a decoded message are those of its JSON: --body-limit octets, and 32,768 values and 4 more for each octet of the message" {
  // `{"name":""}` takes 11 octets, so with a body limit of 16 a name of 5
  // letters fits, and one of 6 does not.
  let small = harness(
    octets_greeter("details.binpb"),
    body_files=details_body_files(),
    body_limit=16,
  )
  let tables = harness(
    [
      (
        "tables.yaml",
        (
          #|mocks:
          #|  - name: tables
          #|    grpc: { descriptorSet: wide.binpb }
          #|stubs:
          #|  - id: load
          #|    mock: tables
          #|    request: { path: /wide.Tables/Load }
          #|    response: { json: {} }
        ),
      ),
    ],
    body_files=[
      ("wide.binpb", @hex.decode(wide_set.replace_all(old="\n", new=""))),
    ],
  )
  // 619 empty Rows of 2 octets, each printed with its 60 fields at their
  // default, hold 37,762 values with the Table, its `rows` and its `note`. A
  // note of 8 letters takes the message to 1,248 octets, which may print
  // 37,760 values, and one of 9 letters to 1,249, which may print 37,764.
  let rows = Bytes::from_array(
    Array::makei(619 * 2, i => if i % 2 == 0 { b'\x0a' } else { b'\x00' }),
  )
  inspect(
    [
      "5 letters: \{small.taken(hello_path, b"\x0a\x05Annie")}",
      "6 letters: \{small.taken(hello_path, b"\x0a\x06Annika")}",
      "1,248 octets: \{tables.taken("/wide.Tables/Load", rows + b"\x12\x08abcdefgh")}",
      "1,249 octets: \{tables.taken("/wide.Tables/Load", rows + b"\x12\x09abcdefghi")}",
    ].join("\n"),
    content=(
      #|5 letters: OK
      #|6 letters: over 16 octets
      #|1,248 octets: over 37760 values
      #|1,249 octets: OK
    ),
  )
}

///|
/// The Mock `greeter`, the Default Mock, with the set `set`, and no Stubs.
fn greeter_alone(set : String) -> Array[(String, String)] {
  [
    (
      "greeter.yaml",
      (
        $|mocks:
        $|  - name: greeter
        $|    default: true
        $|    grpc: { descriptorSet: \{set} }
      ),
    ),
  ]
}

///|
test "once a reload swaps the Mock's set, calls are decoded with the new one, and an Ephemeral Stub's reply and details as written are encoded again with it, or get INTERNAL when they no longer fit" {
  let body_files = [
    ("v1.binpb", @hex.decode(greeter_set.replace_all(old="\n", new=""))),
    ("v2.binpb", @hex.decode(greeter_v2_set.replace_all(old="\n", new=""))),
    ..details_body_files(),
  ]
  let h = harness(greeter_alone("v2.binpb"), body_files~)
  let added = [
    h.add(
      "greeter",
      None,
      (
        #|{ "request": { "path": "/helloworld.Greeter/SayHello", "headers": { "x-case": "version" } },
        #|  "response": { "json": { "message": "Hi", "version": 2 } } }
      ),
    ),
    h.add(
      "greeter",
      None,
      (
        #|{ "request": { "path": "/helloworld.Greeter/SayHello", "headers": { "x-case": "hi" } },
        #|  "response": { "json": { "message": "Hi" } } }
      ),
    ),
  ]
  let lines = ["added \{added.join(" and ")}"]
  // HelloRequest { name: "Tom", version: 2 }.
  let call = (case_ : String) => {
    let outcome = h.call_octets(hello_path, b"\x0a\x03Tom\x10\x02", headers=[
      ("x-case", case_),
    ])
    let body = @utf8.decode(outcome.journal.unwrap().request.body)
    "\{case_}, \{body}: \{answer_octets(outcome)}"
  }
  lines.push("version 2:")
  lines.push(call("version"))
  lines.push(call("hi"))
  let _ = h.reload(greeter_alone("v1.binpb"), body_files~)
  lines.push("version 1:")
  lines.push(call("version"))
  lines.push(call("hi"))
  // details.binpb has version 1's messages and the types of error details,
  // which v1.binpb lacks.
  let _ = h.reload(greeter_alone("details.binpb"), body_files~)
  let _ = h.add(
    "greeter",
    None,
    (
      #|{ "request": { "path": "/helloworld.Greeter/SayHello", "headers": { "x-case": "unknown" } },
      #|  "response": { "grpc": { "status": "NOT_FOUND", "message": "no user called Ann", "details": [
      #|    { "@type": "type.googleapis.com/google.rpc.ErrorInfo", "reason": "USER_UNKNOWN", "domain": "greeter.svc" } ] } } }
    ),
  )
  lines.push("details.binpb:")
  lines.push(call("hi"))
  lines.push(call("unknown"))
  let _ = h.reload(greeter_alone("v1.binpb"), body_files~)
  lines.push("version 1 again:")
  lines.push(call("unknown"))
  inspect(
    lines.join("\n"),
    content=(
      #|added eph-1 and eph-2
      #|version 2:
      #|version, {"name":"Tom","version":2}: OK
      #|message: 0a0248691002
      #|hi, {"name":"Tom","version":2}: OK
      #|message: 0a024869
      #|version 1:
      #|version, {"name":"Tom"}: INTERNAL
      #|grpc-message: template failed
      #|in place of OK: /response/json/version: is not a field of helloworld.HelloReply
      #|hi, {"name":"Tom"}: OK
      #|message: 0a024869
      #|details.binpb:
      #|hi, {"name":"Tom"}: OK
      #|message: 0a024869
      #|unknown, {"name":"Tom"}: NOT_FOUND
      #|grpc-message: no user called Ann
      #|details: CAUSEm5vIHVzZXIgY2FsbGVkIEFubhpHCih0eXBlLmdvb2dsZWFwaXMuY29tL2dvb2dsZS5ycGMuRXJyb3JJbmZvEhsKDFVTRVJfVU5LTk9XThILZ3JlZXRlci5zdmM
      #|version 1 again:
      #|unknown, {"name":"Tom"}: INTERNAL
      #|grpc-message: template failed
      #|in place of NOT_FOUND: /response/grpc/details/0/@type: names the type google.rpc.ErrorInfo, which the Descriptor set does not define
    ),
  )
}

///|
test "an Any whose type the set lacks: a call that sends one does not decode, and a rendered reply that names one gets INTERNAL template failed at its @type" {
  // notes.binpb has a method that takes and gives an Any.
  let h = harness(
    [
      (
        "calls.yaml",
        (
          #|mocks:
          #|  - name: calls
          #|    grpc: { descriptorSet: notes.binpb }
          #|stubs:
          #|  - id: echo
          #|    mock: calls
          #|    request: { path: /shop.calls.Calls/Place }
          #|    response: { template: true, json: { "@type": "type.googleapis.com/${header.x-type}", value: {} } }
        ),
      ),
    ],
    body_files=[
      ("notes.binpb", @hex.decode(notes_set.replace_all(old="\n", new=""))),
    ],
  )
  let place = "/shop.calls.Calls/Place"
  let reply = (type_ : String) => {
    let outcome = h.call_octets(place, b"", headers=[("x-type", type_)])
    "\{type_}: \{answer_octets(outcome)}"
  }
  // fixtures/protobuf/wellknown/any-missing.binpb: an Any that names
  // missing.Greeting.
  let missing = @hex.decode(
    "0a24747970652e676f6f676c65617069732e636f6d2f6d697373696e672e4772656574696e6712050a03546f6d",
  )
  inspect(
    [
      "a request of missing.Greeting: \{h.taken(place, missing)}",
      reply("missing.Greeting"),
      reply("google.protobuf.Any"),
    ].join("\n"),
    // The last reply holds an empty Any: field 1, the 39 octets of its type's
    // URL, and no field 2, which is at its default.
    content=(
      #|a request of missing.Greeting: does not decode
      #|missing.Greeting: INTERNAL
      #|grpc-message: template failed
      #|in place of OK: /response/json/@type: names the type missing.Greeting, which the Descriptor set does not define
      #|google.protobuf.Any: OK
      #|message: 0a27747970652e676f6f676c65617069732e636f6d2f676f6f676c652e70726f746f6275662e416e79
    ),
  )
}

///|
test "a call whose rendered reply nests deeper than 1024 levels, through a Variable, gets INTERNAL template failed at the reply's whole json" {
  // "A rendered reply that nests deeper than 1024 levels of objects and
  // arrays gets the same INTERNAL", its `templateError` "at the JSON Pointer
  // of the whole `json`, such as `/response/json`" (grpc/messages.md, The
  // reply), in the words the maintainer chose on 2026-12-24 (#333).
  let h = harness(
    [
      (
        "greeter.yaml",
        (
          #|mocks:
          #|  - name: greeter
          #|    grpc: { descriptorSet: greeter.binpb }
          #|stubs:
          #|  - id: deep
          #|    mock: greeter
          #|    request: { path: /helloworld.Greeter/SayHello }
          #|    response: { template: true, json: { message: ["${vars.deep}"] } }
        ),
      ),
    ],
    body_files=greeter_body_files(),
  )
  // 1,023 arrays, one in the other, which the reply holds in an array of its
  // object: 1,025 levels.
  let mut value = Json::array([])
  for _ in 0..<1022 {
    value = Json::array([value])
  }
  let _ = h.engine.set_variable(
    mock="greeter",
    session=None,
    name="deep",
    value,
  )
  let outcome = h.call_octets(hello_path, b"\x0a\x03Tom")
  inspect(
    answer_octets(outcome),
    content=(
      #|INTERNAL
      #|grpc-message: template failed
      #|in place of OK: /response/json: the rendered reply nests deeper than 1024 levels, the most smock reads
    ),
  )
}
