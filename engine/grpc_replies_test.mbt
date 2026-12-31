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
    reply_message(written),
    content="Some(<Bytes: [0x0a, 0x02, 0x48, 0x69]>)",
  )
  inspect(grpc_part(written), content="OK")
  debug_inspect(status_details(written), content="None")
  inspect(is_own(written), content="false")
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
  debug_inspect(status_details(templated), content="None")
  inspect(is_own(templated), content="false")
}

///|
test "a gRPC Stub's template reads the call's Host as host, from :authority or else the host field; without a Host and without ?? the call gets INTERNAL" {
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
          #|    response:
          #|      template: true
          #|      json: { message: "Hello ${host}" }
          #|      grpc: { trailers: { x-host: "${host}" } }
        ),
      ),
    ],
    body_files=greeter_body_files(),
  )
  let path = "/helloworld.Greeter/SayHello"
  let shown = (outcome : @engine.Outcome) => {
    "\{grpc_part(outcome)}\n\{h.reply(path, outcome)}"
  }
  let content_type = ("content-type", "application/grpc")
  inspect(
    [
      shown(h.call(path, "{}", octets=5, authority="Greeter.svc:50051")),
      shown(
        h.call(path, "{}", octets=5, headers=[
          content_type,
          ("host", "Field.svc"),
        ]),
      ),
      shown(h.call(path, "{}", octets=5)),
    ].join("\n---\n"),
    content=(
      #|OK
      #|x-host: Greeter.svc:50051
      #|{"message":"Hello Greeter.svc:50051"}
      #|---
      #|OK
      #|x-host: Field.svc
      #|{"message":"Hello Field.svc"}
      #|---
      #|INTERNAL
      #|grpc-message: template failed
      #|
    ),
  )
}
