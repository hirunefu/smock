// Seam 1 tests of gRPC calls: `find_call`, which finds a call's Mock and its
// method, and `handle_call`. A gRPC call is matched only against its Mock's
// gRPC Stubs on its method, in matching order, its Near miss is chosen among
// every gRPC Stub of the Mock, and its Journal entry records the decoded JSON
// body with the octets its DATA frames brought as its size. The set is
// gRPC's helloworld.proto (greeter_set_test.mbt).

///|
/// The body files of these tests: the set of helloworld.proto.
fn greeter_body_files() -> Array[(String, Bytes)] raise {
  [("greeter.binpb", @hex.decode(greeter_set.replace_all(old="\n", new="")))]
}

///|
/// Sends a gRPC call to the method `path` names, such as
/// `/helloworld.Greeter/SayHello`, whose message is `json`, encoded as a
/// client that holds the set encodes it, received in `octets` octets of
/// DATA, by default without a Session, and returns the engine's outcome. A
/// call to no unary method of its Mock's set goes without its message, as
/// the server answers one.
fn Harness::call(
  self : Harness,
  path : String,
  json : String,
  octets~ : Int32,
  authority? : String,
  headers~ : Array[(String, String)] = [("content-type", "application/grpc")],
  session? : String,
) -> @engine.Outcome {
  let call : @engine.Call = { path, metadata: headers, message: b"", octets, }
  let message = match self.engine.find_call(call, authority?).mock {
    Some({ descriptor_set: Some(set), .. }) if set.unary_method(path)
      is Some(rpc) =>
      set.encode_json(set.input_of(rpc), @json.parse(json)) catch {
        error => abort("\{json} is not a message of \{path}: \{error}")
      }
    _ => b""
  }
  self.engine.handle_call(
    self.engine.find_call({ ..call, message, }, authority?),
    session~,
    now=self.now,
    rand=self.rand,
  ) catch {
    error => abort("a message that was encoded decodes: \{error}")
  }
}

///|
/// The answer in the plan of `outcome`, a gRPC call's.
fn call_answer(outcome : @engine.Outcome) -> @engine.CallAnswer {
  guard outcome.plan.body is Grpc(answer) else {
    abort("a gRPC call gets a gRPC answer")
  }
  answer
}

///|
/// The reply message in the answer of `outcome`, encoded, if it has one.
fn reply_message(outcome : @engine.Outcome) -> Bytes? {
  match call_answer(outcome).kind {
    Reply(message~, ..) => Some(message)
    Error(_) | Own(_) => None
  }
}

///|
/// The value of `grpc-status-details-bin` in the answer of `outcome`, if it
/// has one.
fn status_details(outcome : @engine.Outcome) -> Bytes? {
  match call_answer(outcome).kind {
    Error(details~, ..) => details
    Reply(_) | Own(_) => None
  }
}

///|
/// Whether the answer of `outcome` is smock's own.
fn is_own(outcome : @engine.Outcome) -> Bool {
  call_answer(outcome).kind is Own(_)
}

///|
/// The reply message of `outcome`, a call to `path` that `self` answered,
/// decoded with the method's output type into JSON, as a client that holds
/// the set decodes it. Empty for an answer without one.
fn Harness::reply(
  self : Harness,
  path : String,
  outcome : @engine.Outcome,
) -> String raise {
  guard reply_message(outcome) is Some(reply) else { return "" }
  guard self.descriptor_set(path) is Some(set) &&
    set.unary_method(path) is Some(rpc) else {
    fail("no set with the method")
  }
  let json = @protobuf.decode_json(
    set,
    set.output_of(rpc),
    reply,
    limit=@engine.default_body_limit,
  )
  @utf8.decode(json)
}

///|
/// The Descriptor set that has the method at `path`, of the Mock that answers
/// a call to it without a Host.
fn Harness::descriptor_set(
  self : Harness,
  path : String,
) -> @protobuf.DescriptorSet? {
  let call : @engine.Call = { path, metadata: [], message: b"", octets: 0, }
  self.engine.find_call(call).mock.bind(mock => mock.descriptor_set)
}

///|
/// How the answer to the call of `outcome` ends, one item per line: its
/// status, its `grpc-message` if any, then its trailers. `none` when the plan
/// is not one of a gRPC call.
fn grpc_part(outcome : @engine.Outcome) -> String {
  guard outcome.plan.body is Grpc(answer) else { return "none" }
  let lines = [answer.status.name()]
  if answer.message is Some(message) {
    lines.push("grpc-message: \{message}")
  }
  for trailer in answer.trailers {
    lines.push("\{trailer.0}: \{trailer.1}")
  }
  lines.join("\n")
}

///|
/// Two Mocks: `greeter`, for the Host `greeter.svc`, with the set, and
/// `plain`, the Default Mock, without one.
let two_mocks : String =
  #|mocks:
  #|  - name: greeter
  #|    hosts: [greeter.svc]
  #|    grpc: { descriptorSet: greeter.binpb }
  #|  - name: plain
  #|    default: true

///|
test "a call's Mock is the Mock that lists its Host, or else the Default Mock, each with its set; without either there is none" {
  let h = harness([("mocks.yaml", two_mocks)], body_files=greeter_body_files())
  let shown = (authority : String) => {
    let call : @engine.Call = {
      path: "/helloworld.Greeter/SayHello",
      metadata: [],
      message: b"",
      octets: 0,
    }
    match h.engine.find_call(call, authority~).mock {
      Some(mock) =>
        "\{authority}: \{mock.name}, set: \{mock.descriptor_set is Some(_)}"
      None => "\{authority}: no Mock"
    }
  }
  inspect(
    [shown("greeter.svc"), shown("GREETER.svc:8080"), shown("other.svc")].join(
      "\n",
    ),
    content=(
      #|greeter.svc: greeter, set: true
      #|GREETER.svc:8080: greeter, set: true
      #|other.svc: plain, set: false
    ),
  )
  // An answer that no Stub gives, such as the health service's, carries
  // `smock-mock` with the Mock's name and `via=default` when the Default
  // Mock answers, and nothing when a Mock lists the Host: "The service
  // answers on the plain and TLS ports alike, through the Default Mock
  // too, with `smock-mock` in its answer" (grpc/services-and-connections.md,
  // Health); "When no Mock lists the Host, the Default Mock answers the
  // call, ..., and the answer carries `smock-mock` with the Mock's name and
  // `via=default`, as on HTTP" (grpc.md, "The call's Mock"); "Every
  // response the Default Mock sends because no Host matched ... carries a
  // header that says so", `Smock-Mock: users; via=default`
  // (definition-files.md, "Hosts and the Default Mock").
  let field = (authority : String) => {
    let call : @engine.Call = {
      path: "/grpc.health.v1.Health/Check",
      metadata: [],
      message: b"",
      octets: 0,
    }
    let value = h.engine.find_call(call, authority~).default_mock_field()
    "\{authority}: \{value.unwrap_or("none")}"
  }
  inspect(
    [field("greeter.svc"), field("GREETER.svc:8080"), field("other.svc")].join(
      "\n",
    ),
    content=(
      #|greeter.svc: none
      #|GREETER.svc:8080: none
      #|other.svc: plain; via=default
    ),
  )
  let no_default = harness(
    [
      (
        "mocks.yaml",
        (
          #|mocks:
          #|  - name: greeter
          #|    hosts: [greeter.svc]
          #|    grpc: { descriptorSet: greeter.binpb }
          #|  - name: other
          #|    hosts: [other.svc]
        ),
      ),
    ],
    body_files=greeter_body_files(),
  )
  let call : @engine.Call = {
    path: "/helloworld.Greeter/SayHello",
    metadata: [("host", "nowhere.svc")],
    message: b"",
    octets: 0,
  }
  let nowhere = no_default.engine.find_call(call)
  inspect(nowhere.mock is None, content="true")
  // No Default Mock answers, so no answer carries the field.
  inspect(nowhere.default_mock_field() is None, content="true")
  // Without :authority, the host field gives the Host, as for `handle_call`.
  let by_field = no_default.engine.find_call({
    ..call,
    metadata: [("host", "other.svc")],
  })
  inspect(
    by_field.mock.map(mock => mock.name).unwrap_or("none"),
    content="other",
  )
  // With neither :authority nor a host field the call has no Host: "A
  // request with neither has no Host, and the Default Mock answers it"
  // (http2.md, "What a Stub sees"). Without a Default Mock no Mock answers
  // it: "With neither, the call gets UNIMPLEMENTED `no Mock for this Host`"
  // (grpc.md, "The call's Mock").
  let no_host : @engine.Call = { ..call, metadata: [], }
  let answers = (h : Harness) => {
    h.engine.find_call(no_host).mock.map(mock => mock.name).unwrap_or("no Mock")
  }
  inspect(
    [
      "with the Default Mock: \{answers(h)}",
      "without one: \{answers(no_default)}",
    ].join("\n"),
    content=(
      #|with the Default Mock: plain
      #|without one: no Mock
    ),
  )
}

///|
test "a call is served, so that it waits for its message, only when the set of the Mock that answers it has a unary method at its path" {
  // "A call that cannot reach a gRPC Stub, since there is no such Mock, set
  // or unary method, is answered at once, without waiting for its message"
  // (grpc.md, "How smock serves a call").
  let h = harness([("mocks.yaml", two_mocks)], body_files=greeter_body_files())
  let shown = (authority : String, path : String) => {
    let call : @engine.Call = { path, metadata: [], message: b"", octets: 0, }
    "\{authority} \{path}: \{h.engine.find_call(call, authority~).is_served()}"
  }
  inspect(
    [
      shown("greeter.svc", "/helloworld.Greeter/SayHello"),
      shown("greeter.svc", "/helloworld.Greeter/SayHelloStreamReply"),
      shown("greeter.svc", "/helloworld.Greeter/SayGoodbye"),
      // The Default Mock, without a set.
      shown("other.svc", "/helloworld.Greeter/SayHello"),
    ].join("\n"),
    content=(
      #|greeter.svc /helloworld.Greeter/SayHello: true
      #|greeter.svc /helloworld.Greeter/SayHelloStreamReply: false
      #|greeter.svc /helloworld.Greeter/SayGoodbye: false
      #|other.svc /helloworld.Greeter/SayHello: false
    ),
  )
}

///|
/// The Mock `greeter`, the Default Mock, with the set: an HTTP Stub that
/// answers every POST, tried first, then two gRPC Stubs on SayHello, the
/// first for Ann, and an HTTP Stub whose path pattern takes every method of
/// the service.
let greeter_calls : String =
  #|mocks:
  #|  - name: greeter
  #|    grpc: { descriptorSet: greeter.binpb }
  #|stubs:
  #|  - id: any-post
  #|    mock: greeter
  #|    priority: 0
  #|    request: { method: POST }
  #|    response: { status: 200, body: http }
  #|  - id: hello-ann
  #|    mock: greeter
  #|    request:
  #|      path: /helloworld.Greeter/SayHello
  #|      body: { json: { name: Ann } }
  #|    response: { json: { message: Hello Ann } }
  #|  - id: hello
  #|    mock: greeter
  #|    request: { path: /helloworld.Greeter/SayHello }
  #|    response: { json: { message: Hello } }
  #|  - id: greeter-paths
  #|    mock: greeter
  #|    request: { method: POST, path: { pattern: "/helloworld\\.Greeter/.*" } }
  #|    response: { status: 200, body: pattern }

///|
test "a gRPC call matches only the gRPC Stubs on its method, in matching order, never an HTTP Stub" {
  for match_index in [true, false] {
    let h = harness(
      [("greeter.yaml", greeter_calls)],
      body_files=greeter_body_files(),
      match_index~,
    )
    let ann = h.call(
      "/helloworld.Greeter/SayHello",
      "{\"name\":\"Ann\"}",
      octets=10,
    )
    let tom = h.call(
      "/helloworld.Greeter/SayHello",
      "{\"name\":\"Tom\"}",
      octets=10,
    )
    inspect(
      "\{matched_id(ann).unwrap_or("none")} \{matched_id(tom).unwrap_or("none")}",
      content="hello-ann hello",
    )
    inspect(
      head(tom) + h.reply("/helloworld.Greeter/SayHello", tom),
      content=(
        #|200
        #|Smock-Mock: greeter; via=default
        #|{"message":"Hello"}
      ),
    )
    inspect(grpc_part(tom), content="OK")
    // The same request, not a gRPC call, is an HTTP request.
    let http = h.send(
      "POST",
      "/helloworld.Greeter/SayHello",
      body="{\"name\":\"Tom\"}",
    )
    inspect(matched_id(http).unwrap_or("none"), content="any-post")
  }
}

///|
test "a call to a method without a gRPC Stub matches nothing, though HTTP Stubs would take its path, and its Near miss is a gRPC Stub on another method" {
  for match_index in [true, false] {
    let h = harness(
      [("greeter.yaml", greeter_calls)],
      body_files=greeter_body_files(),
      match_index~,
    )
    let outcome = h.call(
      "/helloworld.Greeter/SayHelloStreamReply",
      "{\"name\":\"Tom\"}",
      octets=10,
    )
    inspect(matched_id(outcome).unwrap_or("none"), content="none")
    // hello-ann fails the path and the body, hello the path alone.
    inspect(
      grpc_part(outcome),
      content=(
        #|UNIMPLEMENTED
        #|grpc-message: streaming methods are not served yet
        #|smock-near-miss: hello; failed=path
      ),
    )
  }
}

///|
/// The Near miss in the Journal entry of `outcome`, as the Admin API shows it.
fn near_miss_json(outcome : @engine.Outcome) -> String {
  guard outcome.journal is Some(entry) &&
    entry.to_json() is Object({ "nearMiss": near_miss, .. }) else {
    abort("no entry")
  }
  near_miss.stringify()
}

///|
test "an unmatched call's Near miss is chosen among the Mock's gRPC Stubs, never an HTTP Stub, and a Mock without gRPC Stubs has none" {
  let files = [
    (
      "greeter.yaml",
      (
        #|mocks:
        #|  - name: greeter
        #|    grpc: { descriptorSet: greeter.binpb }
        #|stubs:
        #|  - id: greeter-paths
        #|    mock: greeter
        #|    request: { method: POST, path: { pattern: "/helloworld\\.Greeter/.*" }, body: { json: { name: Tom } } }
        #|    response: { status: 200, body: pattern }
        #|  - id: hello-ann
        #|    mock: greeter
        #|    request:
        #|      path: /helloworld.Greeter/SayHello
        #|      headers: { x-tenant: acme }
        #|      body: { json: { name: Ann } }
        #|    response: { json: { message: Hello Ann } }
      ),
    ),
  ]
  for match_index in [true, false] {
    let h = harness(files, body_files=greeter_body_files(), match_index~)
    let outcome = h.call(
      "/helloworld.Greeter/SayHello",
      "{\"name\":\"Tom\"}",
      octets=10,
    )
    inspect(matched_id(outcome).unwrap_or("none"), content="none")
    guard outcome.near_miss is Some(near_miss) else { fail("no Near miss") }
    inspect(
      "\{near_miss.stub}: \{near_miss.failed.length()} failed",
      content="hello-ann: 2 failed",
    )
    inspect(
      grpc_part(outcome),
      content=(
        #|UNIMPLEMENTED
        #|grpc-message: no Stub matched
        #|smock-near-miss: hello-ann; failed=header:x-tenant,body
      ),
    )
    // The entry has "its full Near miss: each condition that the closest Stub
    // failed, with what it expects and what the call sent"
    // (grpc/unmatched-and-refused-calls.md, "Unmatched calls"): for the
    // message, its decoded JSON.
    inspect(
      near_miss_json(outcome),
      content=(
        #|{"stub":"hello-ann","stubSource":"file","failed":[{"condition":"header:x-tenant","expected":"acme","actual":[]},{"condition":"body","expected":{"json":{"name":"Ann"}},"actual":["{\"name\":\"Tom\"}"]}]}
      ),
    )
  }
  // A Mock without gRPC Stubs has none to name: no Near miss, and no trailer
  // for one, though an HTTP Stub takes the path.
  let http_only =
    #|mocks:
    #|  - name: greeter
    #|    grpc: { descriptorSet: greeter.binpb }
    #|stubs:
    #|  - id: greeter-paths
    #|    mock: greeter
    #|    request: { method: POST, path: { pattern: "/helloworld\\.Greeter/.*" } }
    #|    response: { status: 200, body: pattern }
  let h = harness(
    [("greeter.yaml", http_only)],
    body_files=greeter_body_files(),
  )
  let outcome = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"Tom\"}",
    octets=10,
  )
  inspect(
    "\{head(outcome)}\{grpc_part(outcome)}\nnearMiss \{near_miss_json(outcome)}",
    content=(
      #|200
      #|Smock-Mock: greeter; via=default
      #|UNIMPLEMENTED
      #|grpc-message: no Stub matched
      #|nearMiss null
    ),
  )
}

///|
/// The body of the Journal entry of `outcome`, as the Admin API shows it.
fn entry_body(outcome : @engine.Outcome) -> Json {
  guard outcome.journal is Some(entry) &&
    entry.to_json() is Object({ "request": Object({ "body": body, .. }), .. }) else {
    abort("no entry")
  }
  body
}

///|
test "a call's entry records the decoded JSON, with the octets received as its size" {
  let h = harness(
    [("greeter.yaml", greeter_calls)],
    body_files=greeter_body_files(),
  )
  let outcome = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"Tom\"}",
    octets=10,
  )
  json_inspect(entry_body(outcome), content={
    "encoding": "utf-8",
    "data": "{\"name\":\"Tom\"}",
    "size": 10,
    "truncated": false,
  })
  // The JSON is longer than the octets, or shorter: truncated says only
  // whether the JSON was cut.
  let unknown = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"\"}",
    octets=40,
  )
  json_inspect(entry_body(unknown), content={
    "encoding": "utf-8",
    "data": "{\"name\":\"\"}",
    "size": 40,
    "truncated": false,
  })
  guard unknown.journal is Some(entry) else { fail("no entry") }
  inspect(
    "\{entry.request.meth} \{entry.request.target} \{entry.request.version}",
    content="POST /helloworld.Greeter/SayHello HTTP/2",
  )
}

///|
test "a call's JSON is cut at the Journal's body limit, and its size is still the octets received" {
  let h = harness(
    [("greeter.yaml", greeter_calls)],
    body_files=greeter_body_files(),
    journal=@engine.JournalSettings(body_limit=5),
  )
  let outcome = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"Tom\"}",
    octets=10,
  )
  json_inspect(entry_body(outcome), content={
    "encoding": "utf-8",
    "data": "{\"nam",
    "size": 10,
    "truncated": true,
  })
}

///|
test "a gRPC Stub that fails to render its reply plans smock's own INTERNAL template failed, with the HTTP status 200" {
  let h = harness(
    [
      (
        "greeter.yaml",
        (
          #|mocks:
          #|  - name: greeter
          #|    grpc: { descriptorSet: greeter.binpb }
          #|stubs:
          #|  - id: hello
          #|    mock: greeter
          #|    request: { path: /helloworld.Greeter/SayHello }
          #|    response: { template: true, json: { message: "${body.missing.deeper}" } }
        ),
      ),
    ],
    body_files=greeter_body_files(),
  )
  let outcome = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"Tom\"}",
    octets=10,
  )
  inspect(matched_id(outcome).unwrap_or("none"), content="hello")
  inspect(outcome.plan.status, content="200")
  inspect(
    grpc_part(outcome),
    content=(
      #|INTERNAL
      #|grpc-message: template failed
    ),
  )
}
