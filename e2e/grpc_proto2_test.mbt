// Seam 2 test of gRPC Stubs on proto2 types over h2c: required fields in
// requests and replies, and presence. The set is
// fixtures/protobuf/shipping/shipping.proto, and the messages are what
// protoc encodes from the .txtpb files beside it
// (scripts/gen-protobuf-fixtures.sh), so the codec is never checked
// against itself.

///|
/// The directory of the shipping fixtures.
let shipping_dir : String = "fixtures/protobuf/shipping"

///|
/// The message that protoc encoded from `<name>.txtpb` in the shipping
/// fixtures, unframed.
async fn shipping_message(name : String) -> Bytes {
  @fs.read_file("\{shipping_dir}/\{name}.binpb").binary()
}

///|
/// Runs `f` with a definitions directory holding `shipping.yaml`, which
/// declares the Mock `shipping`, whose set is shipping.proto's, then holds
/// `stubs`, the lines of its `stubs` array; and with the set at
/// `files/shipping.binpb`.
async fn with_shipping(stubs : String, f : async (String) -> Unit) -> Unit {
  let yaml =
    #|mocks:
    #|  - name: shipping
    #|    grpc: { descriptorSet: shipping.binpb }
    #|stubs:
    #|
  with_definitions([("shipping.yaml", yaml + stubs)], dir => {
    @fs.mkdir("\{dir}/files")
    write_bytes(
      dir,
      "files/shipping.binpb",
      @fs.read_file("\{shipping_dir}/shipping.binpb").binary(),
    )
    f(dir)
  })
}

///|
async test "the ticket's example: an Order with the id 7 and no note is journaled as {\"id\":7}; one without the required id gets INTERNAL and is not journaled; a templated reply without it gets INTERNAL with templateError" {
  let stubs =
    #|  - id: templated
    #|    mock: shipping
    #|    request: { path: /shipping.Orders/Place, headers: { x-tenant: templated } }
    #|    response: { template: true, json: { note: "for ${body.id}" } }
    #|  - id: place
    #|    mock: shipping
    #|    request: { path: /shipping.Orders/Place, body: { json: { id: 7, note: { $exists: false } } } }
    #|    response: { json: { id: 7 } }
  with_shipping(stubs, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let reply = client.call(
        "/shipping.Orders/Place",
        body=framed(shipping_message("order")),
      )
      inspect(
        reply.render(),
        content=(
          #|HEADERS
          #|  :status: 200
          #|  content-type: application/grpc
          #|  smock-mock: shipping; via=default
          #|  date: <now>
          #|DATA 00000000020807
          #|TRAILERS
          #|  grpc-status: 0
          #|(end)
        ),
      )
      // The reply is protoc's encoding of order.txtpb, id 7.
      inspect(reply.data == [framed(shipping_message("order"))], content="true")
      inspect(
        smock.bodies(),
        content=(
          #|"place": {"id":7}
        ),
      )
      // draft.txtpb: an Order without its id.
      inspect(
        client
        .call("/shipping.Orders/Place", body=framed(shipping_message("draft")))
        .render(),
        content=(
          #|HEADERS
          #|  :status: 200
          #|  content-type: application/grpc
          #|  grpc-status: 13
          #|  grpc-message: the request message cannot be decoded
          #|  date: <now>
          #|(end)
        ),
      )
      inspect(
        smock.metric("smock_requests_total"),
        content=(
          #|smock_requests_total{mock="shipping",stub="place"} 1
          #|smock_requests_total{mock="",stub=""} 1
        ),
      )
      inspect(
        client
        .call(
          "/shipping.Orders/Place",
          headers=[("x-tenant", "templated")],
          body=framed(shipping_message("order")),
        )
        .render(),
        content=(
          #|HEADERS
          #|  :status: 200
          #|  content-type: application/grpc
          #|  grpc-status: 13
          #|  grpc-message: template failed
          #|  smock-mock: shipping; via=default
          #|  date: <now>
          #|(end)
        ),
      )
      let (_, page) = smock.journal()
      inspect(
        answers(page),
        content=(
          #|"place" 200 "OK"
          #|"templated" 200 "INTERNAL" x-tenant=templated templateError={"at":"/response/json","message":"lacks the required field id of shipping.Order"}
        ),
      )
    })
  })
}
