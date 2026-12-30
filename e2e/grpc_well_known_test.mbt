// Seam 2 tests of the well-known types Timestamp and Duration, which
// ProtoJSON prints in forms of their own, over h2c: requests journaled and
// matched in their printed forms, and replies read in other forms that
// ProtoJSON reads. The set is fixtures/protobuf/wellknown/wellknown.proto
// with protobuf's files beside it, and the requests and the replies
// compared are what protoc encodes from the .txtpb files there
// (scripts/gen-protobuf-fixtures.sh), so the codec is never checked against
// itself.

///|
async test "the ticket's example: a Timestamp 1.5 s after the epoch and a Duration of 1.5 s are journaled in their printed forms and meet a condition written so; a reply in other forms has protoc's bytes" {
  let stubs =
    #|  - id: example
    #|    mock: leases
    #|    request:
    #|      path: /wellknown.Leases/Open
    #|      body: { json: { createdAt: "1970-01-01T00:00:01.500Z", ttl: "1.500s" } }
    #|    response: { json: { created_at: "1970-01-01T09:00:01.5+09:00", ttl: 1.5s } }
  with_leases(stubs, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let reply = client.call(
        "/wellknown.Leases/Open",
        body=wellknown_message("lease"),
      )
      inspect(
        "\{reply.status()} \{reply.data == [wellknown_message("lease")]}",
        content="0 true",
      )
      inspect(
        smock.bodies(),
        content=(
          #|"example": {"createdAt":"1970-01-01T00:00:01.500Z","ttl":"1.500s"}
        ),
      )
    })
  })
}

///|
async test "a templated reply renders a request's Timestamp and Duration and is read in any form; one out of its type's range gets INTERNAL template failed, with templateError; a request out of range does not decode" {
  let stubs =
    #|  - id: echo
    #|    mock: leases
    #|    request: { path: /wellknown.Leases/Open, headers: { x-case: echo } }
    #|    response: { template: true, json: { createdAt: "${body.createdAt}", ttl: "${header.x-ttl}" } }
  with_leases(stubs, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let echo = client.call(
        "/wellknown.Leases/Open",
        headers=[("x-case", "echo"), ("x-ttl", "1.5s")],
        body=wellknown_message("lease"),
      )
      let too_long = client.call(
        "/wellknown.Leases/Open",
        headers=[("x-case", "echo"), ("x-ttl", "315576000001s")],
        body=wellknown_message("lease"),
      )
      let too_late = client.call(
        "/wellknown.Leases/Open",
        headers=[("x-case", "echo"), ("x-ttl", "1s")],
        body=wellknown_message("lease-too-late"),
      )
      inspect(
        [
          "echo: \{echo.status()} \{echo.data == [wellknown_message("lease")]}",
          "too long: \{too_long.render()}",
          "too late: \{too_late.render()}",
        ].join("\n"),
        content=(
          #|echo: 0 true
          #|too long: HEADERS
          #|  :status: 200
          #|  content-type: application/grpc
          #|  grpc-status: 13
          #|  grpc-message: template failed
          #|  smock-mock: leases; via=default
          #|  date: <now>
          #|(end)
          #|too late: HEADERS
          #|  :status: 200
          #|  content-type: application/grpc
          #|  grpc-status: 13
          #|  grpc-message: the request message cannot be decoded
          #|  date: <now>
          #|(end)
        ),
      )
      let (_, page) = smock.journal()
      inspect(
        answers(page),
        content=(
          #|"echo" 200 "OK"
          #|"echo" 200 "INTERNAL" templateError={"at":"/response/json/ttl","message":"must be a duration from \"-315576000000.999999999s\" to \"315576000000.999999999s\": seconds, with at most 9 fractional digits, then \"s\", such as \"1.500s\": the field ttl of wellknown.Lease has the type google.protobuf.Duration"}
        ),
      )
    })
  })
}
