// Seam 1 tests of a gRPC Stub's reply in the plan: its message comes
// encoded, for a reply as written and for a templated one alike. The set is
// gRPC's helloworld.proto (greeter_set_test.mbt); `Harness::call`,
// `Harness::reply` and `grpc_part` come from grpc_calls_test.mbt.

///|
test "the plan of a reply, as written or templated, carries its message encoded with the method's output type" {
  let yaml =
    #|mocks:
    #|  - name: greeter
    #|    grpc: { descriptorSet: greeter.binpb }
    #|stubs:
    #|  - id: templated
    #|    mock: greeter
    #|    request: { path: /helloworld.Greeter/SayHello, headers: { x-templated: "yes" } }
    #|    response: { template: true, json: { message: "Hello ${body.name}" } }
    #|  - id: static
    #|    mock: greeter
    #|    request: { path: /helloworld.Greeter/SayHello }
    #|    response: { json: { message: Hi } }
  let h = harness([("greeter.yaml", yaml)], body_files=greeter_body_files())
  let written = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"Tom\"}",
    octets=10,
  )
  // HelloReply { message: "Hi" }: field 1, length-delimited, 2 octets.
  debug_inspect(
    call_answer(written).reply,
    content="Some(<Bytes: [0x0a, 0x02, 0x48, 0x69]>)",
  )
  inspect(grpc_part(written), content="OK")
  debug_inspect(call_answer(written).details, content="None")
  inspect(call_answer(written).own, content="false")
  let templated = h.call(
    "/helloworld.Greeter/SayHello",
    "{\"name\":\"Tom\"}",
    octets=10,
    headers=[("content-type", "application/grpc"), ("x-templated", "yes")],
  )
  inspect(
    h.reply("/helloworld.Greeter/SayHello", templated),
    content=(
      #|{"message":"Hello Tom"}
    ),
  )
  inspect(grpc_part(templated), content="OK")
  debug_inspect(call_answer(templated).details, content="None")
  inspect(call_answer(templated).own, content="false")
}
