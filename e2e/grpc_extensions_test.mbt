// Seam 2 test of gRPC Stubs on proto2 types with extensions, over h2c:
// extensions in requests, conditions and replies under their `[full.name]`
// keys, and an extension that is a group in a request. The set is
// fixtures/protobuf/extensions/shop.proto, and the messages are what
// protoc encodes from the .txtpb files beside it
// (scripts/gen-protobuf-fixtures.sh), so the codec is never checked
// against itself.

///|
/// The directory of the extensions fixtures.
let extensions_dir : String = "fixtures/protobuf/extensions"

///|
/// The message that protoc encoded from `<name>.txtpb` in the extensions
/// fixtures, unframed.
async fn shop_message(name : String) -> Bytes {
  @fs.read_file("\{extensions_dir}/\{name}.binpb").binary()
}

///|
/// Runs `f` with a definitions directory holding `shop.yaml`, which
/// declares the Mock `shop`, whose set is shop.proto's, then holds `stubs`,
/// the lines of its `stubs` array; and with the set at `files/shop.binpb`.
async fn with_shop(stubs : String, f : async (String) -> Unit) -> Unit {
  let yaml =
    #|mocks:
    #|  - name: shop
    #|    grpc: { descriptorSet: shop.binpb }
    #|stubs:
    #|
  with_definitions([("shop.yaml", yaml + stubs)], dir => {
    @fs.mkdir("\{dir}/files")
    write_bytes(
      dir,
      "files/shop.binpb",
      @fs.read_file("\{extensions_dir}/shop.binpb").binary(),
    )
    f(dir)
  })
}

///|
async test "the ticket's example: an Order with shop.priority set to 3 is journaled as {\"id\":7,\"[shop.priority]\":3} and meets the condition {\"[shop.priority]\": 3}; a reply sets the same key, with protoc's bytes" {
  let stubs =
    #|  - id: example
    #|    mock: shop
    #|    request: { path: /shop.Orders/Place, body: { json: { "[shop.priority]": 3 } } }
    #|    response: { json: { id: 7, "[shop.priority]": 3 } }
    #|  - id: templated
    #|    mock: shop
    #|    request: { path: /shop.Orders/Place, headers: { x-case: templated } }
    #|    response: { template: true, json: { id: "${body.id}", "[shop.priority]": "${body['[shop.priority]']}" } }
  with_shop(stubs, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let reply = client.call(
        "/shop.Orders/Place",
        body=framed(shop_message("order")),
      )
      inspect(
        reply.render(),
        content=(
          #|HEADERS
          #|  :status: 200
          #|  content-type: application/grpc
          #|  smock-mock: shop; via=default
          #|  date: <now>
          #|DATA 00000000050807a00603
          #|TRAILERS
          #|  grpc-status: 0
          #|(end)
        ),
      )
      // The reply is protoc's encoding of order.txtpb.
      inspect(reply.data == [framed(shop_message("order"))], content="true")
      // order-full.txtpb sets shop.priority to -2, so it meets the
      // templated Stub alone, whose reply sets the key from the call's own:
      // id 8, then field 100 holding -2.
      let templated = client.call(
        "/shop.Orders/Place",
        headers=[("x-case", "templated")],
        body=framed(shop_message("order-full")),
      )
      inspect(
        templated.data.map(hex).join(" "),
        content="000000000e0808a006feffffffffffffffff01",
      )
      // Without the header, it meets no Stub.
      let unmatched = client.call(
        "/shop.Orders/Place",
        body=framed(shop_message("order-full")),
      )
      inspect(unmatched.status(), content="12")
      inspect(
        smock.bodies(),
        content=(
          #|"example": {"id":7,"[shop.priority]":3}
          #|"templated": {"id":8,"note":"gift","[shop.priority]":-2,"[shop.codes]":["a",""],"[shop.label]":{"text":"fragile"},"[shop.Gift.gift]":{"wrap":"red"},"urgent":true}
          #|null: {"id":8,"note":"gift","[shop.priority]":-2,"[shop.codes]":["a",""],"[shop.label]":{"text":"fragile"},"[shop.Gift.gift]":{"wrap":"red"},"urgent":true}
        ),
      )
      let (_, journal) = smock.journal()
      guard journal
        is Object(
          { "entries": [_, _, Object({ "nearMiss": near_miss, .. })], .. },
        ) else {
        fail("not three entries: \{journal.stringify()}")
      }
      inspect(
        near_miss.stringify(),
        content=(
          #|{"stub":"example","stubSource":"file","failed":[{"condition":"body","expected":{"json":{"[shop.priority]":3}},"actual":["{\"id\":8,\"note\":\"gift\",\"[shop.priority]\":-2,\"[shop.codes]\":[\"a\",\"\"],\"[shop.label]\":{\"text\":\"fragile\"},\"[shop.Gift.gift]\":{\"wrap\":\"red\"},\"urgent\":true}"]}]}
        ),
      )
    })
  })
}
