// The size of a static gRPC reply's metadata at load: its header block and
// its trailers, or its one Trailers-Only block, each count against
// `--header-size-limit` as RFC 7541 counts a header list, each field's name
// and value plus 32 octets, smock's own fields included. The sizes the
// tests expect are worked out by hand from that rule, field by field:
//
// - `:status: 200`, 7 + 3 + 32 = 42;
// - `content-type: application/grpc`, 12 + 16 + 32 = 60;
// - `date`, 4 + 29 + 32 = 65;
// - `grpc-status: 5` or `grpc-status: 0`, 11 + 1 + 32 = 44;
// - a metadata field, its name, its value and 32.
//
// The set is gRPC's helloworld.proto (greeter_set_test.mbt).

///|
/// Loads `a.yaml`, which declares the Mock `greeter`, whose set is gRPC's
/// helloworld.proto, then `stubs`, the lines of its `stubs` array, with the
/// header size limit `header_size_limit`, or, without one, the default that
/// `load` takes. Renders every problem, one per line, or, for a valid set,
/// `loaded` and then each warning.
fn sized_replies(stubs : String, header_size_limit? : Int32) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: greeter, grpc: { descriptorSet: greeter.binpb } }
    #|stubs:
    #|
  let set : @definitions.DefinitionSet = {
    files: [("a.yaml", @utf8.encode(yaml + stubs))],
    body_files: [("greeter.binpb", set_bytes(greeter_set))],
  }
  let loaded = match header_size_limit {
    Some(limit) => @definitions.load(set, header_size_limit=limit)
    None => @definitions.load(set)
  }
  match loaded {
    Ok(snapshot) =>
      ["loaded", ..snapshot.warnings().map(warning => warning.to_string())].join(
        "\n",
      )
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
}

///|
/// A gRPC Stub `id` on SayHello whose reply is `response`, as a line of
/// `stubs`.
fn sized_stub(id : String, response : String) -> String {
  (
    $|  - id: \{id}
    $|    mock: greeter
    $|    request: { path: /helloworld.Greeter/SayHello }
    $|    response: \{response}
    $|
  )
}

///|
test "a static reply's Trailers-Only block that takes more than --header-size-limit is a problem at the reply, and one that takes it exactly loads" {
  // :status, content-type, grpc-status, date: 42 + 60 + 44 + 65 = 211;
  // x-trace with a value of n octets: 7 + n + 32. So 250 + n in all.
  let error = (n : Int32) => {
    "{ grpc: { status: NOT_FOUND, trailers: { x-trace: \{"a".repeat(n)} } } }"
  }
  inspect(
    sized_replies(sized_stub("at-limit", error(50)), header_size_limit=300),
    content="loaded",
  )
  inspect(
    sized_replies(sized_stub("over", error(51)), header_size_limit=300),
    content="a.yaml: /stubs/0/response: the reply's Trailers-Only block would take 301 bytes, over --header-size-limit, 300: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
  // grpc-status carries the status's code in decimal, so its value takes
  // as many octets as the code has digits: `grpc-status: 14` counts 11 + 2
  // + 32 = 45 (docs/grpc/metadata-and-status.md, "Metadata size"). The
  // codes are those of "The status": FAILED_PRECONDITION is 9, one digit,
  // and ABORTED is 10, two. So FAILED_PRECONDITION's block takes 250 + n,
  // as NOT_FOUND's does, and ABORTED's 251 + n.
  let error_with = (status : String, n : Int32) => {
    "{ grpc: { status: \{status}, trailers: { x-trace: \{"a".repeat(n)} } } }"
  }
  inspect(
    sized_replies(
      sized_stub("nine-at-limit", error_with("FAILED_PRECONDITION", 50)),
      header_size_limit=300,
    ),
    content="loaded",
  )
  inspect(
    sized_replies(
      sized_stub("nine-over", error_with("FAILED_PRECONDITION", 51)),
      header_size_limit=300,
    ),
    content="a.yaml: /stubs/0/response: the reply's Trailers-Only block would take 301 bytes, over --header-size-limit, 300: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
  inspect(
    sized_replies(
      sized_stub("ten-at-limit", error_with("ABORTED", 49)),
      header_size_limit=300,
    ),
    content="loaded",
  )
  inspect(
    sized_replies(
      sized_stub("ten-over", error_with("ABORTED", 50)),
      header_size_limit=300,
    ),
    content="a.yaml: /stubs/0/response: the reply's Trailers-Only block would take 301 bytes, over --header-size-limit, 300: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
}

///|
test "an OK reply's header block, and the trailers of an error with initial metadata, each count on their own, the message percent-encoded" {
  // :status, content-type, date: 42 + 60 + 65 = 167; x-a with a value of n
  // octets: 3 + n + 32. So 202 + n in all.
  let ok = (n : Int32) => {
    "{ headers: { x-a: \{"a".repeat(n)} }, json: { message: Hi } }"
  }
  inspect(
    sized_replies(sized_stub("at-limit", ok(98)), header_size_limit=300),
    content="loaded",
  )
  inspect(
    sized_replies(sized_stub("over", ok(99)), header_size_limit=300),
    content="a.yaml: /stubs/0/response: the reply's header block would take 301 bytes, over --header-size-limit, 300: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
  // The header block: 167 + x-a: b, 3 + 1 + 32, so 203. The trailers:
  // grpc-status, 44; grpc-message, "☺" sent as %E2%98%BA, 12 + 9 + 32 =
  // 53; x-trace with a value of n octets, 7 + n + 32. So 136 + n.
  let error = (n : Int32) => {
    (
      $|    responses:
      $|      - { json: { message: Hi } }
      $|      - headers: { x-a: b }
      $|        grpc: { status: NOT_FOUND, message: "☺", trailers: { x-trace: \{"a".repeat(n)} } }
      $|
    )
  }
  let stub = (id : String, n : Int32) => {
    (
      $|  - id: \{id}
      $|    mock: greeter
      $|    request: { path: /helloworld.Greeter/SayHello }
      $|\{error(n)}
    )
  }
  inspect(
    sized_replies(stub("at-limit", 164), header_size_limit=300),
    content="loaded",
  )
  inspect(
    sized_replies(stub("over", 165), header_size_limit=300),
    content="a.yaml: /stubs/0/responses/1: the reply's trailers would take 301 bytes, over --header-size-limit, 300: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
  // A reply without `grpc` is OK, and its trailers hold grpc-status: 0
  // alone (docs/grpc/metadata-and-status.md, "The status": OK's message
  // goes "in the trailers, after grpc-status: 0"; "Metadata size" counts
  // smock's own fields), 44 octets: under a limit of 44 only its header
  // block, 167, is over.
  inspect(
    sized_replies(
      sized_stub("ok-trailers", "{ json: { message: Hi } }"),
      header_size_limit=44,
    ),
    content="a.yaml: /stubs/0/response: the reply's header block would take 167 bytes, over --header-size-limit, 44: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
}

///|
test "a date the metadata gives goes out in place of smock's, and values count once trimmed of spaces at either end" {
  // :status, content-type, grpc-status: 42 + 60 + 44 = 146; date with a
  // value of n octets once trimmed, 4 + n + 32, and no date of smock's. So
  // 182 + n.
  let error = (n : Int32) => {
    "{ grpc: { status: NOT_FOUND, trailers: { date: \"  \{"a".repeat(n)}  \" } } }"
  }
  inspect(
    sized_replies(sized_stub("at-limit", error(118)), header_size_limit=300),
    content="loaded",
  )
  inspect(
    sized_replies(sized_stub("over", error(119)), header_size_limit=300),
    content="a.yaml: /stubs/0/response: the reply's Trailers-Only block would take 301 bytes, over --header-size-limit, 300: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
  // One space at each end is trimmed as two are ("the spaces at either end
  // of a value are trimmed when it is sent", docs/grpc/metadata-and-status.md,
  // "Reply metadata"): the value still counts n octets.
  let one_space = (n : Int32) => {
    "{ grpc: { status: NOT_FOUND, trailers: { date: \" \{"a".repeat(n)} \" } } }"
  }
  inspect(
    sized_replies(
      sized_stub("one-space-at-limit", one_space(118)),
      header_size_limit=300,
    ),
    content="loaded",
  )
  inspect(
    sized_replies(
      sized_stub("one-space-over", one_space(119)),
      header_size_limit=300,
    ),
    content="a.yaml: /stubs/0/response: the reply's Trailers-Only block would take 301 bytes, over --header-size-limit, 300: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
}

///|
test "the ticket's example: under the default limit of 16 KiB, a static reply whose trailers hold 20 KiB of metadata is a problem, and one of 9 KiB loads with a warning" {
  let error = (n : Int32) => {
    "{ grpc: { status: NOT_FOUND, trailers: { x-trace: \{"a".repeat(n)} } } }"
  }
  inspect(
    sized_replies(sized_stub("large", error(20 * 1024))),
    content="a.yaml: /stubs/0/response: the reply's Trailers-Only block would take 20730 bytes, over --header-size-limit, 16384: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
  inspect(
    sized_replies(sized_stub("big", error(9 * 1024))),
    content=(
      #|loaded
      #|a.yaml: /stubs/0/response: warning: the reply's Trailers-Only block would take 9466 bytes, over 8192, the size gRPC lets a client limit each block of a reply's metadata to: such a client fails the call
    ),
  )
  // Without a limit of its own, a load counts against the default
  // --header-size-limit, 16384 bytes (docs/running.md, Settings;
  // docs/grpc/metadata-and-status.md, "Metadata size": "16 KiB by
  // default"; default_header_size_limit's doc comment). Trailers-Only
  // takes 250 + n octets (the first test): 16384 exactly loads, with the
  // warning over 8 KiB, and one octet more is a problem.
  inspect(
    sized_replies(sized_stub("at-16-kib", error(16134))),
    content=(
      #|loaded
      #|a.yaml: /stubs/0/response: warning: the reply's Trailers-Only block would take 16384 bytes, over 8192, the size gRPC lets a client limit each block of a reply's metadata to: such a client fails the call
    ),
  )
  inspect(
    sized_replies(sized_stub("over-16-kib", error(16135))),
    content="a.yaml: /stubs/0/response: the reply's Trailers-Only block would take 16385 bytes, over --header-size-limit, 16384: each block of a gRPC reply's metadata counts as RFC 7541 counts a header list, each field's name and value plus 32, smock's own fields included",
  )
  // Trailers-Only takes 250 + n octets (the first test): 8192 exactly
  // gets no warning, one octet more does.
  inspect(sized_replies(sized_stub("at-8-kib", error(7942))), content="loaded")
  inspect(
    sized_replies(
      (
        $|  - id: templated
        $|    mock: greeter
        $|    request: { path: /helloworld.Greeter/SayHello, headers: { x-case: t } }
        $|    responses:
        $|      - { json: { message: Hi } }
        $|      - { template: true, grpc: { status: NOT_FOUND, trailers: { x-trace: \{"a".repeat(9000)} } } }
        $|\{sized_stub("over-8-kib", error(7943))}
      ),
    ),
    content=(
      #|loaded
      #|a.yaml: /stubs/1/response: warning: the reply's Trailers-Only block would take 8193 bytes, over 8192, the size gRPC lets a client limit each block of a reply's metadata to: such a client fails the call
    ),
  )
}

///|
test "the load counts no block of a templated reply, also when its templates have a problem: under limits of 100 and 43 such a reply gets the problems it gets under the default limit" {
  // A static reply, "without `template: true`", with a larger block is a
  // problem when the files load, and smock counts a templated reply's
  // blocks "once a templated reply is rendered"
  // (docs/grpc/metadata-and-status.md, "Metadata size"). So a templated
  // reply loads under a limit of 100, below the 167 octets that :status,
  // content-type and date take on their own, and under a limit of 43,
  // below the 44 that grpc-status: 0, an OK reply's trailers, takes on
  // its own (the second test).
  let templated = sized_stub(
    "templated", "{ template: true, headers: { x-a: \"${query.a ?? 'b'}\" }, json: { message: \"${path}\" } }",
  )
  inspect(sized_replies(templated, header_size_limit=100), content="loaded")
  inspect(sized_replies(templated, header_size_limit=43), content="loaded")
  // Nor does the load count the blocks of a templated reply whose
  // templates have a problem (#481, decided in round 55 of #275's
  // answers, point 6). So each of the issue's first three replies gets,
  // under a limit of 100 and under a limit of 43, exactly the problems it
  // gets under the default limit, 16 KiB (docs/running.md, Settings),
  // which none of its blocks comes near: its template problems alone
  // (point 19 of the same round). A problem's words are not this test's.
  let with_problems = [
    // A template in the message that does not parse, a problem at load
    // (docs/definition-files/templates.md, "Errors when loading").
    ("in-json", "{ template: true, json: { message: \"${\" } }"),
    // The same template in a metadata value.
    ("in-metadata", "{ template: true, headers: { x-a: \"${\" } }"),
    // A content-type, which gRPC keeps for itself
    // (docs/definition-files/grpc.md, "gRPC reply metadata"), with `${`,
    // which is checked at load in Content-Type (templates.md, "Errors
    // when loading").
    (
      "content-type", "{ template: true, headers: { content-type: \"${query.a}\" } }",
    ),
  ]
  for row in with_problems {
    let (id, response) = row
    let under_default = sized_replies(sized_stub(id, response))
    // The set does not load: its problems are reported in place of
    // `loaded`.
    assert_false(
      under_default.has_prefix("loaded"),
      msg="\{id} loads under the default limit",
    )
    for limit in [100, 43] {
      let under_limit = sized_replies(
        sized_stub(id, response),
        header_size_limit=limit,
      )
      assert_eq(
        under_limit,
        under_default,
        msg=(
          $|\{id} under a limit of \{limit}:
          $|\{under_limit}
          $|under the default limit:
          $|\{under_default}
        ),
      )
    }
  }
}
