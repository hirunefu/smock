// A gRPC Stub's `response.grpc.details` at load: error details in ProtoJSON
// with `@type`, whose types are looked up in the Mock's set, and which go
// out in google.rpc.Status, encoded from a static reply when the files are
// loaded. The sets are details.binpb (gRPC's helloworld.proto and
// googleapis' error_details.proto, details_set_test.mbt) and shipping.proto
// (shipping_set_test.mbt), whose types reach an editions file and a
// MessageSet.

///|
/// Loads `a.yaml`, which declares the Mock `greeter`, whose set is
/// details.binpb, and the Mock `shipping`, whose set is shipping.proto,
/// then `stubs`, the lines of its `stubs` array, with the header size limit
/// `header_size_limit`. Shows the details of each response of each Stub,
/// one Stub per line: how many it has, and the value of
/// `grpc-status-details-bin` encoded at load, or `template` for templated
/// ones; `-` for a response without any. Or every problem, one per line.
fn grpc_details(
  stubs : String,
  header_size_limit~ : Int32 = 16384,
) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: greeter, grpc: { descriptorSet: details.binpb } }
    #|  - { name: shipping, grpc: { descriptorSet: shipping.binpb } }
    #|stubs:
    #|
  match
    @definitions.load(
      {
        files: [("a.yaml", @utf8.encode(yaml + stubs))],
        body_files: [
          ("details.binpb", set_bytes(details_set)),
          ("shipping.binpb", set_bytes(shipping_set)),
        ],
      },
      header_size_limit~,
    ) {
    Ok(snapshot) => {
      let lines = []
      for mock in snapshot.mocks {
        for stub in mock.stubs {
          guard stub.serves is Ordinary(ordinary) else { continue }
          let replies = []
          for weighted in ordinary.responses {
            replies.push(
              match weighted.response.content {
                Written(
                  {
                    grpc: Some({ details, encoded_status: Some(status), .. }),
                    ..
                  }
                ) => "\{details.length()} \{@utf8.decode(status.value)}"
                Templated({ grpc: Some({ details, .. }), .. }) =>
                  "\{details.length()} template"
                _ => "-"
              },
            )
          }
          lines.push("\{stub.id}: \{replies.join(" | ")}")
        }
      }
      lines.join("\n")
    }
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
}

///|
test "the ticket's example: an error's details as written go out in google.rpc.Status, encoded at load, in base64 without padding; templated ones are kept to render" {
  inspect(
    grpc_details(
      (
        #|  - id: hello-unknown
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello }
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
        #|  - id: hello-ann
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello }
        #|    responses:
        #|      - grpc:
        #|          status: NOT_FOUND
        #|          message: no user called Ann
        #|          details:
        #|            - "@type": type.googleapis.com/google.rpc.ErrorInfo
        #|              reason: USER_UNKNOWN
        #|              domain: greeter.svc
        #|      - grpc: { status: UNAVAILABLE, details: [] }
        #|      - json: { message: Hello }
      ),
    ),
    // The value is fixtures/protobuf/details/error-info.binpb, protoc's
    // encoding of the same status, in base64 without padding.
    content=(
      #|hello-unknown: 1 template
      #|hello-ann: 1 CAUSEm5vIHVzZXIgY2FsbGVkIEFubhpHCih0eXBlLmdvb2dsZWFwaXMuY29tL2dvb2dsZS5ycGMuRXJyb3JJbmZvEhsKDFVTRVJfVU5LTk9XThILZ3JlZXRlci5zdmM | - | -
    ),
  )
  // The status is encoded with the set that the Mock serves itself, not an
  // equal set decoded again: details as written are encoded when the files
  // load (docs/definition-files/grpc.md, "gRPC error details"), and the
  // reply sends that encoding only while the set it was encoded with is
  // served (the doc comment of EncodedStatus's `set`); the Mock serves the
  // set its `descriptor_set` holds (that field's doc comment).
  let yaml =
    #|mocks:
    #|  - { name: greeter, grpc: { descriptorSet: details.binpb } }
    #|stubs:
    #|  - id: hello-ann
    #|    mock: greeter
    #|    request: { path: /helloworld.Greeter/SayHello }
    #|    response:
    #|      grpc:
    #|        status: NOT_FOUND
    #|        details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo, reason: USER_UNKNOWN }]
  let snapshot = match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml))],
      body_files: [("details.binpb", set_bytes(details_set))],
    }) {
    Ok(snapshot) => snapshot
    Err(problems) =>
      fail(problems.map(problem => problem.to_string()).join("\n"))
  }
  let mock = snapshot.mocks[0]
  guard mock.descriptor_set is Some(set) &&
    mock.stubs[0].serves is Ordinary(ordinary) &&
    ordinary.responses[0].response.content
    is Written({ grpc: Some({ encoded_status: Some(status), .. }), .. }) else {
    fail("no status encoded at load")
  }
  inspect(physical_equal(status.set, set), content="true")
}

///|
test "details with OK are a load error, since gRPC sends them only with an error, and so are details that are not Anys of the set's types" {
  // The last two responses give an empty array with OK, left out and given,
  // and are no problem: with OK the JSON Schema lets `details` hold no
  // element (schema/v1/definitions.json, `grpc`'s `if` and `then`:
  // `maxItems: 0`), and "An empty array sends no details"
  // (docs/definition-files/grpc.md, "gRPC error details").
  //
  // Its problems `must be an array` take a form that many fields share
  // (docs/definition-files.md, "Checking a definitions directory"; the
  // use-case ledger's row M139). The maintainer confirmed its words as the
  // code has them on 2026-12-11 (the fifty-seventh round of #275's
  // answers, point 14, #334).
  inspect(
    grpc_details(
      (
        #|  - id: hello
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello }
        #|    responses:
        #|      - grpc: { details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo }] }
        #|      - grpc: { status: OK, message: fine, details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo }] }
        #|      - grpc: { status: NOT_FOUND, details: { "@type": type.googleapis.com/google.rpc.ErrorInfo } }
        #|      - grpc: { status: NOT_FOUND, details: [ErrorInfo] }
        #|      - grpc: { status: NOT_FOUND, details: [{ reason: USER_UNKNOWN }] }
        #|      - grpc: { status: NOT_FOUND, details: [{ "@type": 5 }] }
        #|      - grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/google.rpc.Status }] }
        #|      - grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo, reasons: USER_UNKNOWN }] }
        #|      - grpc: { status: UNAVAILABLE, details: [{ "@type": type.googleapis.com/google.rpc.RetryInfo }, { "@type": type.googleapis.com/google.rpc.RetryInfo, retryDelay: 1.5 }] }
        #|      - grpc: { details: [] }
        #|      - grpc: { status: OK, details: [] }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/responses/0/grpc/details: is not allowed with the gRPC status OK: gRPC sends error details only with an error
      #|a.yaml: /stubs/0/responses/1/grpc/details: is not allowed with the gRPC status OK: gRPC sends error details only with an error
      #|a.yaml: /stubs/0/responses/2/grpc/details: must be an array
      #|a.yaml: /stubs/0/responses/3/grpc/details/0: must be an object: a detail is an Any, the fields of its message beside "@type"
      #|a.yaml: /stubs/0/responses/4/grpc/details/0: must give "@type", the type URL of the detail's message, such as "type.googleapis.com/google.rpc.ErrorInfo"
      #|a.yaml: /stubs/0/responses/5/grpc/details/0/@type: must be a type URL: / and the full name of a type of the set at its end, such as "type.googleapis.com/helloworld.HelloRequest"
      #|a.yaml: /stubs/0/responses/6/grpc/details/0/@type: names the type google.rpc.Status, which the Descriptor set does not define
      #|a.yaml: /stubs/0/responses/7/grpc/details/0/reasons: is not a field of google.rpc.ErrorInfo
      #|a.yaml: /stubs/0/responses/8/grpc/details/1/retryDelay: must be a duration from "-315576000000.999999999s" to "315576000000.999999999s": seconds, with at most 9 fractional digits, then "s", such as "1.500s": the field retry_delay of google.rpc.RetryInfo has the type google.protobuf.Duration
    ),
  )
}

///|
test "a templated detail is a structured template, whose @type is looked up at load when it is written without an expression" {
  inspect(
    grpc_details(
      (
        #|  - id: hello
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello }
        #|    responses:
        #|      - template: true
        #|        grpc:
        #|          status: NOT_FOUND
        #|          details:
        #|            - { "@type": type.googleapis.com/google.rpc.ErrorInfo, reason: "${body.name}" }
        #|            - { "@type": "type.googleapis.com/${body.name}", reason: "${body.name}" }
        #|      - template: true
        #|        grpc:
        #|          status: NOT_FOUND
        #|          details: [{ "@type": type.googleapis.com/google.rpc.Status, reason: "${body.name}" }]
        #|      - template: true
        #|        grpc:
        #|          status: NOT_FOUND
        #|          details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo, reason: "${body.name" }]
        #|      - template: true
        #|        grpc:
        #|          status: NOT_FOUND
        #|          details: [{ reason: "${body.name}" }]
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/responses/1/grpc/details/0/@type: names the type google.rpc.Status, which the Descriptor set does not define
      #|a.yaml: /stubs/0/responses/2/grpc/details/0/reason: template: column 1: the ${ is not closed
      #|a.yaml: /stubs/0/responses/3/grpc/details/0: must give "@type", the type URL of the detail's message, such as "type.googleapis.com/google.rpc.ErrorInfo"
    ),
  )
  // Each detail is an Any in ProtoJSON, an object whose "@type" is a type
  // URL, and the type is the one the URL names after its last `/`; with
  // `template: true`, a "@type" written without `${` must still name a type
  // of the set when the files load (docs/definition-files/grpc.md, "gRPC
  // error details"). So a templated detail that is a string is a problem at
  // the detail, and one whose "@type" is a number, a name without `/` or a
  // URL with nothing after its last `/` is a problem at "@type", the value
  // at fault. Only the places are shown: no document words these problems.
  inspect(
    detail_problem_places(
      (
        #|  - id: hello
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello }
        #|    responses:
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: [ErrorInfo] }
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: [{ "@type": 5, reason: "${body.name}" }] }
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: [{ "@type": google.rpc.ErrorInfo }] }
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: [{ "@type": "type.googleapis.com/" }] }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/responses/0/grpc/details/0
      #|a.yaml: /stubs/0/responses/1/grpc/details/0/@type
      #|a.yaml: /stubs/0/responses/2/grpc/details/0/@type
      #|a.yaml: /stubs/0/responses/3/grpc/details/0/@type
    ),
  )
  // A templated detail whose shape or "@type" is a problem is not read as a
  // template until that problem is fixed (docs/definition-files/grpc.md,
  // "gRPC error details"), so a template in it that does not parse, here
  // an unclosed `${`, is no problem of its own yet. The maintainer
  // confirmed this as the code has it on 2026-12-05 (the fifty-fourth round
  // of #275's answers, point 35, #469). Each detail below has one such
  // problem: it is a string, it has no "@type", its "@type" names a type
  // the set lacks, or it is no type URL. So each gives one problem, at the
  // detail or at its "@type", and none at the template. The last response
  // is the same detail with a "@type" that names a type of the set, whose
  // template is read and is the problem.
  inspect(
    detail_problem_places(
      (
        #|  - id: hello
        #|    mock: greeter
        #|    request: { path: /helloworld.Greeter/SayHello }
        #|    responses:
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: ["${body.name"] }
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: [{ reason: "${body.name" }] }
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/google.rpc.Status, reason: "${body.name" }] }
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: [{ "@type": google.rpc.ErrorInfo, reason: "${body.name" }] }
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo, reason: "${body.name" }] }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/responses/0/grpc/details/0
      #|a.yaml: /stubs/0/responses/1/grpc/details/0
      #|a.yaml: /stubs/0/responses/2/grpc/details/0/@type
      #|a.yaml: /stubs/0/responses/3/grpc/details/0/@type
      #|a.yaml: /stubs/0/responses/4/grpc/details/0/reason
    ),
  )
}

///|
/// Loads `stubs` as `grpc_details` does, and renders where each problem
/// is: its file and its JSON Pointer, one per line, in the order the load
/// reports them; or `loaded`, for a valid set.
fn detail_problem_places(stubs : String) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: greeter, grpc: { descriptorSet: details.binpb } }
    #|  - { name: shipping, grpc: { descriptorSet: shipping.binpb } }
    #|stubs:
    #|
  match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml + stubs))],
      body_files: [
        ("details.binpb", set_bytes(details_set)),
        ("shipping.binpb", set_bytes(shipping_set)),
      ],
    }) {
    Ok(_) => "loaded"
    Err(problems) =>
      problems.map(problem => "\{problem.file}: \{problem.pointer}").join("\n")
  }
}

///|
test "a detail type goes through a method's type checks: a type of an editions file, or one that reaches one, and a MessageSet are load errors" {
  inspect(
    grpc_details(
      (
        #|  - id: place
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Place }
        #|    responses:
        #|      - grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/labels.Label }] }
        #|      - grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/shipping.Sheet }] }
        #|      - grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/shipping.Bag }] }
        #|      - template: true
        #|        grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/shipping.Bag }] }
        #|      - grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/shipping.Draft, note: lost }] }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/responses/0/grpc/details/0/@type: the detail type labels.Label is not served yet: labels.proto, which defines it, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/responses/1/grpc/details/0/@type: the detail type shipping.Sheet is not served yet: labels.proto, which defines labels.Color, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/responses/1/grpc/details/0/@type: the detail type shipping.Sheet is not served yet: labels.proto, which defines labels.Label, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/responses/2/grpc/details/0/@type: the detail type shipping.Bag is not served: it is a MessageSet, whose extensions use another wire form, and smock serves no MessageSet types
      #|a.yaml: /stubs/0/responses/3/grpc/details/0/@type: the detail type shipping.Bag is not served: it is a MessageSet, whose extensions use another wire form, and smock serves no MessageSet types
    ),
  )
}

///|
test "static details count toward the trailers' size: google.rpc.Status in base64 without padding, beside the other fields" {
  // :status, content-type, grpc-status 5, date: 42 + 60 + 44 + 65 = 211;
  // grpc-message "no user called Ann": 12 + 18 + 32 = 62; the status of
  // error-info.binpb, 95 octets, in base64 without padding, 127 octets:
  // 23 + 127 + 32 = 182. So 455 in all.
  let stubs =
    #|  - id: hello-ann
    #|    mock: greeter
    #|    request: { path: /helloworld.Greeter/SayHello }
    #|    response:
    #|      grpc:
    #|        status: NOT_FOUND
    #|        message: no user called Ann
    #|        details:
    #|          - "@type": type.googleapis.com/google.rpc.ErrorInfo
    #|            reason: USER_UNKNOWN
    #|            domain: greeter.svc
  inspect(
    grpc_details(stubs, header_size_limit=455).has_prefix("hello-ann: 1 "),
    content="true",
  )
  inspect(
    grpc_details(stubs, header_size_limit=454),
    content="a.yaml: /stubs/0/response: the reply's Trailers-Only block would take 455 bytes, over --header-size-limit, 454: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
}

///|
test "encoded statuses are equal when they are encoded with the same set into the same value, and not with an equal set or into another value" {
  // Source: the doc comment of `impl Eq for EncodedStatus`: encoded
  // statuses are equal when they are encoded with the same set, not merely
  // an equal one, into the same value. The Stub's three responses are
  // encoded with its Mock's set, the first two from the same status and
  // detail, the third with another reason; a second load of the same files
  // decodes the set again, into an equal set.
  let yaml =
    #|mocks:
    #|  - { name: greeter, grpc: { descriptorSet: details.binpb } }
    #|stubs:
    #|  - id: hello-ann
    #|    mock: greeter
    #|    request: { path: /helloworld.Greeter/SayHello }
    #|    responses:
    #|      - grpc:
    #|          status: NOT_FOUND
    #|          details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo, reason: A }]
    #|      - grpc:
    #|          status: NOT_FOUND
    #|          details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo, reason: A }]
    #|      - grpc:
    #|          status: NOT_FOUND
    #|          details: [{ "@type": type.googleapis.com/google.rpc.ErrorInfo, reason: B }]
  fn statuses() -> Array[@definitions.EncodedStatus] raise {
    let snapshot = match
      @definitions.load({
        files: [("a.yaml", @utf8.encode(yaml))],
        body_files: [("details.binpb", set_bytes(details_set))],
      }) {
      Ok(snapshot) => snapshot
      Err(problems) =>
        fail(problems.map(problem => problem.to_string()).join("\n"))
    }
    guard snapshot.mocks[0].stubs[0].serves is Ordinary(ordinary) else {
      fail("not an ordinary Stub")
    }
    let out = []
    for weighted in ordinary.responses {
      guard weighted.response.content
        is Written({ grpc: Some({ encoded_status: Some(status), .. }), .. }) else {
        fail("no status encoded at load")
      }
      out.push(status)
    }
    out
  }
  let first = statuses()
  let again = statuses()
  // What each comparison stands on: the same set for one Mock's Stub, the
  // same value from the same status, and a set decoded again by the second
  // load.
  guard physical_equal(first[0].set, first[1].set) &&
    physical_equal(first[0].set, first[2].set) &&
    first[0].value == again[0].value &&
    !physical_equal(first[0].set, again[0].set) else {
    fail("the comparisons do not stand on what they say")
  }
  inspect(
    [
      "the same status: \{first[0] == first[0]}",
      "the same set and value: \{first[0] == first[1]}",
      "the same set, another value: \{first[0] == first[2]}",
      "an equal set, the same value: \{first[0] == again[0]}",
    ].join("\n"),
    content=(
      #|the same status: true
      #|the same set and value: true
      #|the same set, another value: false
      #|an equal set, the same value: false
    ),
  )
}

///|
test "an encoded status's Debug text shows its value, the octets of grpc-status-details-bin, and not its set" {
  // Source: the doc comment of `impl Debug for EncodedStatus`, "Shows the
  // value.": the value of grpc-status-details-bin, the status in standard
  // base64 without padding, as the octets of its ASCII (the doc comment of
  // EncodedStatus's `value`); the set it was encoded with is not shown. No
  // smock document gives the text's shape: it is core's rendering of
  // `Repr::ctor` with the value as the argument labelled `value`, and of
  // Bytes, each octet as 0x and two hex digits, one a line since they do
  // not fit on one. The status is NOT_FOUND, 5, with one detail, an empty
  // google.rpc.Help (docs/definition-files/grpc.md, "gRPC error details":
  // smock builds google.rpc.Status from the reply's status, its message
  // and its details, each packed in an Any). Its value,
  //   CAUaJQojdHlwZS5nb29nbGVhcGlzLmNvbS9nb29nbGUucnBjLkhlbHA,
  // was computed outside smock: protobuf's encoding written out by hand,
  // then Python's base64 without padding. The same steps give the value
  // that this file's first test pins for the ticket's example.
  let yaml =
    #|mocks:
    #|  - { name: greeter, grpc: { descriptorSet: details.binpb } }
    #|stubs:
    #|  - id: help
    #|    mock: greeter
    #|    request: { path: /helloworld.Greeter/SayHello }
    #|    response:
    #|      grpc:
    #|        status: NOT_FOUND
    #|        details: [{ "@type": type.googleapis.com/google.rpc.Help }]
  let snapshot = match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml))],
      body_files: [("details.binpb", set_bytes(details_set))],
    }) {
    Ok(snapshot) => snapshot
    Err(problems) =>
      fail(problems.map(problem => problem.to_string()).join("\n"))
  }
  guard snapshot.mocks[0].stubs[0].serves is Ordinary(ordinary) else {
    fail("not an ordinary Stub")
  }
  guard ordinary.responses[0].response.content
    is Written({ grpc: Some({ encoded_status: Some(status), .. }), .. }) else {
    fail("no status encoded at load")
  }
  debug_inspect(
    status,
    content=(
      #|EncodedStatus(
      #|  value=<Bytes:
      #|    [
      #|      0x43,
      #|      0x41,
      #|      0x55,
      #|      0x61,
      #|      0x4a,
      #|      0x51,
      #|      0x6f,
      #|      0x6a,
      #|      0x64,
      #|      0x48,
      #|      0x6c,
      #|      0x77,
      #|      0x5a,
      #|      0x53,
      #|      0x35,
      #|      0x6e,
      #|      0x62,
      #|      0x32,
      #|      0x39,
      #|      0x6e,
      #|      0x62,
      #|      0x47,
      #|      0x56,
      #|      0x68,
      #|      0x63,
      #|      0x47,
      #|      0x6c,
      #|      0x7a,
      #|      0x4c,
      #|      0x6d,
      #|      0x4e,
      #|      0x76,
      #|      0x62,
      #|      0x53,
      #|      0x39,
      #|      0x6e,
      #|      0x62,
      #|      0x32,
      #|      0x39,
      #|      0x6e,
      #|      0x62,
      #|      0x47,
      #|      0x55,
      #|      0x75,
      #|      0x63,
      #|      0x6e,
      #|      0x42,
      #|      0x6a,
      #|      0x4c,
      #|      0x6b,
      #|      0x68,
      #|      0x6c,
      #|      0x62,
      #|      0x48,
      #|      0x41,
      #|    ]>,
      #|)
    ),
  )
}
