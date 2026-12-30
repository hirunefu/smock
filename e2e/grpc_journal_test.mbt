// Seam 2 tests of gRPC calls in the Journal: each entry records the gRPC
// status the call got as `grpcStatus`, beside its HTTP status, 200 for a
// reply. Queries, verification and the unmatched list take gRPC calls by
// their Mock, `POST`, the method's path and their metadata as headers. The
// set is gRPC's helloworld.proto, and the messages are protoc-encoded
// fixtures (scripts/gen-protobuf-fixtures.sh). Every Admin API response is
// checked against the OpenAPI document (contract_test.mbt).

///|
async test "a call's entry records grpcStatus OK beside its HTTP status 200, an unmatched call's UNIMPLEMENTED, and queries, verification and the unmatched list take calls by Mock, POST, path and metadata" {
  let yaml =
    #|mocks:
    #|  - name: greeter
    #|    grpc: { descriptorSet: greeter.binpb }
    #|stubs:
    #|  - id: hello
    #|    mock: greeter
    #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-tenant: acme } }
    #|    response: { json: { message: Hello Tom } }
  with_greeter_set([("greeter.yaml", yaml)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let acme = [("x-tenant", "acme")]
      let call = client.call("/helloworld.Greeter/SayHello", headers=acme)
      debug_inspect(call.trailers, content="Some([(\"grpc-status\", \"0\")])")
      let by_path = "{\"mock\":\"greeter\",\"method\":\"POST\",\"path\":\"/helloworld.Greeter/SayHello\"}"
      let (_, page) = smock.journal(query="{\"filter\":\{by_path}}")
      inspect(answers(page), content="\"hello\" 200 \"OK\" x-tenant=acme")
      inspect(
        smock.call(
          "POST",
          "/v1/journal/verify",
          body="{\"filter\":\{by_path},\"exactly\":1}",
        ),
        content=(
          #|200 {"ok":true,"count":1,"evicted":0,"reason":null,"warnings":[]}
        ),
      )
      // Two calls that no Stub matches: smock answers UNIMPLEMENTED.
      for headers in [[], [("x-tenant", "other")]] {
        let reply = client.call("/helloworld.Greeter/SayHello", headers~)
        guard reply.head.contains(("grpc-status", "12")) else {
          fail("not UNIMPLEMENTED: \{reply.render()}")
        }
      }
      let (_, page) = smock.journal(query="{\"filter\":\{by_path}}")
      inspect(
        answers(page),
        content=(
          #|"hello" 200 "OK" x-tenant=acme
          #|null 200 "UNIMPLEMENTED"
          #|null 200 "UNIMPLEMENTED" x-tenant=other
        ),
      )
      // Metadata filters as headers do.
      let (_, page) = smock.journal(
        query="{\"filter\":{\"headers\":{\"x-tenant\":\"acme\"}}}",
      )
      inspect(answers(page), content="\"hello\" 200 \"OK\" x-tenant=acme")
      inspect(
        smock.call(
          "POST",
          "/v1/journal/verify",
          body="{\"filter\":\{by_path},\"exactly\":3}",
        ),
        content=(
          #|200 {"ok":true,"count":3,"evicted":0,"reason":null,"warnings":[]}
        ),
      )
      let unmatched = smock.admin("GET", "/v1/journal/unmatched")
      inspect(
        answers(unmatched.json()),
        content=(
          #|null 200 "UNIMPLEMENTED"
          #|null 200 "UNIMPLEMENTED" x-tenant=other
        ),
      )
    })
  })
}

///|
async test "with --journal off, a call whose rendered reply does not fit the output type, and one whose reply's metadata is too large for the client, get smock's INTERNAL as with the Journal on, and no entry is kept" {
  // Sources: docs/grpc/messages.md, "The reply": a rendered reply "that is
  // not a message of the output type gets Trailers-Only INTERNAL with the
  // message `template failed`"; docs/grpc/metadata-and-status.md, "Metadata
  // size": a block over the SETTINGS_MAX_HEADER_LIST_SIZE that the client
  // advertised gets "Trailers-Only INTERNAL `reply metadata too large`
  // instead"; docs/admin-api.md, "The Journal": "`--journal off` records
  // nothing", and a query meanwhile "gets 409 `journal_off`". An answer
  // says nothing of the entry's templateError, so it does not depend on
  // the Journal.
  let yaml =
    $|mocks:
    $|  - name: greeter
    $|    grpc: { descriptorSet: greeter.binpb }
    $|stubs:
    $|  - id: misfit
    $|    mock: greeter
    $|    request: { path: /helloworld.Greeter/SayHello, headers: { x-tenant: misfit } }
    $|    response: { template: true, json: { mesage: "${body.name}" } }
    $|  - id: large
    $|    mock: greeter
    $|    request: { path: /helloworld.Greeter/SayHello, headers: { x-tenant: large } }
    $|    response: { grpc: { status: NOT_FOUND, trailers: { x-trace: \{"a".repeat(2000)} } } }
  with_greeter_set([("greeter.yaml", yaml)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0", "--journal", "off"], smock => {
      let client = smock.h2c(
        settings=@http2.Settings::new(max_header_list_size=Some(1024)),
      )
      defer client.close()
      let out = []
      for tenant in ["misfit", "large"] {
        let reply = client.call("/helloworld.Greeter/SayHello", headers=[
          ("x-tenant", tenant),
        ])
        out.push("\{tenant}: \{reply.outline()}")
      }
      let (status, body) = smock.journal()
      out.push("query: \{status} \{body.stringify()}")
      inspect(
        out.join("\n"),
        content=(
          #|misfit: :status: 200, grpc-status: 13, grpc-message: template failed, 0 DATA (end)
          #|large: :status: 200, grpc-status: 13, grpc-message: reply metadata too large, 0 DATA (end)
          #|query: 409 {"error":"journal_off","message":"the Journal is off (--journal off): smock records no request","warnings":[]}
        ),
      )
    })
  })
}
