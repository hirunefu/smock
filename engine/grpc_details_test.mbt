// Seam 1 tests of a gRPC reply's error details in its plan: the answer
// carries them, as written or rendered, encoded in google.rpc.Status, as the
// value of `grpc-status-details-bin`. A detail that fails to render is a
// template failure at its pointer. The set is details.binpb, gRPC's
// helloworld.proto with googleapis' error_details.proto
// (details_set_test.mbt); `Harness::call` and `grpc_part` come from
// grpc_calls_test.mbt.

///|
/// The body files of the Mock `greeter`: details.binpb.
fn details_body_files() -> Array[(String, Bytes)] raise {
  [("details.binpb", @hex.decode(details_set.replace_all(old="\n", new="")))]
}

///|
/// The value of `grpc-status-details-bin` in the answer of `outcome`: `none`
/// for an answer without details.
fn details_value(outcome : @engine.Outcome) -> String raise {
  match call_answer(outcome).details {
    Some(value) => @utf8.decode(value)
    None => "none"
  }
}

///|
/// The details in the answer of `outcome`, a call to a method of `set`, each
/// an Any in ProtoJSON: read from the google.rpc.Status of its
/// `grpc-status-details-bin`, whose field 3 holds them, each with its type's
/// URL in field 1 and its message in field 2. A field at its default, which
/// the encoding of the message does not tell from one left out, is left out.
fn answer_details(
  set : @protobuf.DescriptorSet,
  outcome : @engine.Outcome,
) -> Array[Json] raise {
  guard call_answer(outcome).details is Some(value) else { return [] }
  let value = @utf8.decode(value)
  let status = @base64.decode(value + "=".repeat((4 - value.length() % 4) % 4))
  let details = []
  for any in fields(status, 3) {
    let url = @utf8.decode(fields(any, 1)[0])
    guard @protobuf.type_name_of_url(url) is Some(name) &&
      set.find_message(name) is Some(message) else {
      fail("no type \{url} in the set")
    }
    let json = @protobuf.decode_json(
      set,
      message,
      fields(any, 2)[0],
      limit=@engine.default_body_limit,
    )
    guard without_defaults(@json.parse(@utf8.decode(json))) is Object(members) else {
      fail("a message is a JSON object")
    }
    let detail : Map[String, Json] = { "@type": Json::string(url) }
    for name, value in members {
      detail[name] = value
    }
    details.push(Json::object(detail))
  }
  details
}

///|
/// The values of the length-delimited fields numbered `number` of
/// `message`, in protobuf's binary encoding, in order.
fn fields(message : BytesView, number : Int32) -> Array[BytesView] raise {
  let reader = @protobuf.Reader(message)
  let values = []
  while !reader.at_end() {
    if reader.tag() == number {
      values.push(reader.length_delimited())
    } else {
      reader.skip()
    }
  }
  values
}

///|
/// `json` without the members of its objects that are an empty string, array
/// or object, at any depth.
fn without_defaults(json : Json) -> Json {
  match json {
    Object(members) => {
      let kept = Map([])
      for name, value in members {
        if !(value is (String("") | Array([]))) &&
          !(value is Object(members) && members.is_empty()) {
          kept[name] = without_defaults(value)
        }
      }
      Json::object(kept)
    }
    Array(items) => Json::array(items.map(without_defaults))
    _ => json
  }
}

///|
/// The details in the answer of `outcome`, as `answer_details` reads them
/// with the set of `self`, one line each.
fn Harness::details(self : Harness, outcome : @engine.Outcome) -> String raise {
  guard self.descriptor_set("/helloworld.Greeter/SayHello") is Some(set) else {
    fail("the Mock has no set")
  }
  answer_details(set, outcome).map(detail => detail.stringify()).join("\n")
}

///|
/// The Mock `greeter`, the Default Mock, with the details set, and Stubs
/// on SayHello, told apart by `x-case`: the ticket's example, its details
/// written or templated, and a templated detail that renders a missing
/// value.
let details_greeter : String =
  #|mocks:
  #|  - name: greeter
  #|    default: true
  #|    grpc: { descriptorSet: details.binpb }
  #|stubs:
  #|  - id: written
  #|    mock: greeter
  #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: written } }
  #|    response:
  #|      grpc:
  #|        status: NOT_FOUND
  #|        message: no user called Ann
  #|        details:
  #|          - "@type": type.googleapis.com/google.rpc.ErrorInfo
  #|            reason: USER_UNKNOWN
  #|            domain: greeter.svc
  #|  - id: hello-unknown
  #|    mock: greeter
  #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: rendered } }
  #|    response:
  #|      template: true
  #|      grpc:
  #|        status: NOT_FOUND
  #|        message: no user called ${body.name}
  #|        trailers: { x-trace: abc }
  #|        details:
  #|          - "@type": type.googleapis.com/google.rpc.ErrorInfo
  #|            reason: USER_UNKNOWN
  #|            domain: greeter.svc
  #|            metadata: { name: "${body.name}" }
  #|          - "@type": "type.googleapis.com/${header.x-type}"
  #|            fieldViolations: [{ field: name, description: "no user called ${body.name}" }]
  #|  - id: missing
  #|    mock: greeter
  #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: missing } }
  #|    response:
  #|      template: true
  #|      grpc:
  #|        status: NOT_FOUND
  #|        details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo, reason: "${body.nothing}" }]

///|
test "the ticket's example: an error's details as written are in its answer, encoded in google.rpc.Status" {
  let h = harness(
    [("greeter.yaml", details_greeter)],
    body_files=details_body_files(),
  )
  let written = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"Ann\"}",
    octets=5,
    headers=[("content-type", "application/grpc"), ("x-case", "written")],
  )
  inspect(
    grpc_part(written),
    content=(
      #|NOT_FOUND
      #|grpc-message: no user called Ann
    ),
  )
  inspect(
    h.details(written),
    content=(
      #|{"@type":"type.googleapis.com/google.rpc.ErrorInfo","reason":"USER_UNKNOWN","domain":"greeter.svc"}
    ),
  )
  // The value is fixtures/protobuf/details/error-info.binpb in base64.
  inspect(
    details_value(written),
    content=(
      #|CAUSEm5vIHVzZXIgY2FsbGVkIEFubhpHCih0eXBlLmdvb2dsZWFwaXMuY29tL2dvb2dsZS5ycGMuRXJyb3JJbmZvEhsKDFVTRVJfVU5LTk9XThILZ3JlZXRlci5zdmM
    ),
  )
}

///|
test "with template on, each detail renders after the trailers, as a structured template, and is encoded" {
  let h = harness(
    [("greeter.yaml", details_greeter)],
    body_files=details_body_files(),
  )
  let rendered = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"Ann\"}",
    octets=5,
    headers=[
      ("content-type", "application/grpc"),
      ("x-case", "rendered"),
      ("x-type", "google.rpc.BadRequest"),
    ],
  )
  inspect(
    grpc_part(rendered),
    content=(
      #|NOT_FOUND
      #|grpc-message: no user called Ann
      #|x-trace: abc
    ),
  )
  inspect(
    h.details(rendered),
    content=(
      #|{"@type":"type.googleapis.com/google.rpc.ErrorInfo","reason":"USER_UNKNOWN","domain":"greeter.svc","metadata":{"name":"Ann"}}
      #|{"@type":"type.googleapis.com/google.rpc.BadRequest","fieldViolations":[{"field":"name","description":"no user called Ann"}]}
    ),
  )
  // Each detail is "rendered after the trailing metadata"
  // (definition-files/grpc.md, gRPC error details), and the helpers draw
  // from one generator per request "in render order" (template-helpers.md,
  // The random source and the time of a request). Two Stubs with the same
  // seed take the same one output on their first match (faults.md, Seeds),
  // so a trailer and a detail that each draw a value get the two values
  // that one trailer drawing twice gets.
  let seeded = harness(
    [
      (
        "greeter.yaml",
        (
          #|mocks:
          #|  - name: greeter
          #|    grpc: { descriptorSet: details.binpb }
          #|stubs:
          #|  - id: trailer-then-detail
          #|    mock: greeter
          #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: apart } }
          #|    response:
          #|      template: true
          #|      grpc:
          #|        status: NOT_FOUND
          #|        trailers: { x-trace: "${fake.uuid()}" }
          #|        details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo, reason: "${fake.uuid()}" }]
          #|    fault: { seed: 7 }
          #|  - id: one-trailer
          #|    mock: greeter
          #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: together } }
          #|    response:
          #|      template: true
          #|      grpc: { status: NOT_FOUND, trailers: { x-trace: "${fake.uuid()} ${fake.uuid()}" } }
          #|    fault: { seed: 7 }
        ),
      ),
    ],
    body_files=details_body_files(),
  )
  let draw = (case_ : String) => {
    let outcome = seeded.call(
      "/helloworld.Greeter/SayHello",
      "{\"name\":\"Ann\"}",
      octets=5,
      headers=[("content-type", "application/grpc"), ("x-case", case_)],
    )
    guard call_answer(outcome).trailers
      .iter()
      .find_first(field => field.0 == "x-trace")
      is Some((_, trace)) else {
      return "no trailer"
    }
    match seeded.details(outcome) {
      "" => trace
      details => {
        guard @json.parse(details) is { "reason": String(reason), .. } else {
          return "no reason"
        }
        "\{trace} \{reason}"
      }
    }
  }
  let apart = draw("apart")
  let together = draw("together")
  let values = apart.split(" ").collect()
  inspect(
    "trailer, then detail: two values, not the same: \{values.length() == 2 && values[0] != values[1]}; those of one trailer drawing twice: \{apart == together}",
    content="trailer, then detail: two values, not the same: true; those of one trailer drawing twice: true",
  )
}

///|
test "a detail that fails to render is a template failure at its pointer" {
  let h = harness(
    [("greeter.yaml", details_greeter)],
    body_files=details_body_files(),
  )
  let outcome = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"Ann\"}",
    octets=5,
    headers=[("content-type", "application/grpc"), ("x-case", "missing")],
  )
  inspect(
    match outcome.content_error {
      Some({ failure: Template(error), .. }) => "\{error.at}: \{error.message}"
      _ => "no template failure: \{grpc_part(outcome)}"
    },
    content="/response/grpc/details/0/reason: body.nothing is missing",
  )
}
