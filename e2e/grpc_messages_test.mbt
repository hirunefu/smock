// Seam 2 test of request messages over h2c: singular fields, an enum and a
// nested message, decoded into smock's decoded form, which the Journal
// records and conditions match. The set is
// fixtures/protobuf/scalars/scalars.proto, and the messages are what
// protoc encodes from the .txtpb files beside it
// (scripts/gen-protobuf-fixtures.sh), so the codec is never checked
// against itself.

///|
/// The directory of the scalars fixtures.
let scalars_dir : String = "fixtures/protobuf/scalars"

///|
/// The framed message that protoc encoded from `<name>.txtpb` in the
/// scalars fixtures.
async fn scalars_message(name : String) -> Bytes {
  framed(@fs.read_file("\{scalars_dir}/\{name}.binpb").binary())
}

///|
/// Runs `f` with a definitions directory holding `orders.yaml`, whose text
/// is `yaml`, and the set of scalars.proto at `files/scalars.binpb`.
async fn with_scalars_set(yaml : String, f : async (String) -> Unit) -> Unit {
  with_definitions([("orders.yaml", yaml)], dir => {
    @fs.mkdir("\{dir}/files")
    write_bytes(
      dir,
      "files/scalars.binpb",
      @fs.read_file("\{scalars_dir}/scalars.binpb").binary(),
    )
    f(dir)
  })
}

///|
async test "the ticket's example: an Order with the largest int64, a float of 9.99, an enum, an empty string and a nested message is journaled in smock's decoded form, meets a Stub whose condition is written so, never one whose int64 is one less, and is what templates and the Near miss read" {
  let yaml =
    #|mocks:
    #|  - name: orders
    #|    grpc: { descriptorSet: scalars.binpb }
    #|stubs:
    #|  - id: one-less
    #|    mock: orders
    #|    request: { path: /scalars.Orders/Place, body: { json: { id: 9223372036854775806 } } }
    #|    response: { json: { id: one-less } }
    #|  - id: pending
    #|    mock: orders
    #|    request: { path: /scalars.Orders/Place, body: { json: { status: PENDING } } }
    #|    response: { json: { id: pending } }
    #|  - id: active-at-9.99
    #|    mock: orders
    #|    request: { path: /scalars.Orders/Place, body: { json: { price: 9.99, status: ACTIVE } } }
    #|    response: { template: true, json: { id: "order ${body.id}" } }
  with_scalars_set(yaml, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let reply = client.call(
        "/scalars.Orders/Place",
        body=scalars_message("order"),
      )
      // Placed { id: "order 9223372036854775807" }: field 1, 25 octets,
      // framed.
      inspect(
        reply.render(),
        content=(
          #|HEADERS
          #|  :status: 200
          #|  content-type: application/grpc
          #|  smock-mock: orders; via=default
          #|  date: <now>
          #|DATA 000000001b0a196f726465722039323233333732303336383534373735383037
          #|TRAILERS
          #|  grpc-status: 0
          #|(end)
        ),
      )
      inspect(
        smock.last_entry(),
        content=(
          #|{"seq":1,"receivedAt":"<time>","durationMs":"<ms>","session":null,"host":"localhost","mock":"orders","viaDefault":true,"digest":"<digest>","request":{"method":"POST","target":"/scalars.Orders/Place","version":"HTTP/2","headers":[{"name":"content-type","value":"application/grpc"},{"name":"te","value":"trailers"}],"body":{"encoding":"utf-8","data":"{\"id\":9223372036854775807,\"price\":9.99,\"status\":\"ACTIVE\",\"note\":\"\",\"address\":{\"city\":\"Kyoto\"}}","size":31,"truncated":false}},"stub":"active-at-9.99","stubSource":"file","scenario":null,"responseIndex":null,"crud":null,"variablesWritten":[],"dataWritten":[],"dataError":null,"nearMiss":null,"status":200,"grpcStatus":"OK","fault":null,"templateError":null}
        ),
      )
      // An Order with the id 42 and the status of value 0 meets no Stub.
      // Its Near miss is the first Stub that fails one condition.
      let _ = client.call(
        "/scalars.Orders/Place",
        body=scalars_message("order-twice"),
      )
      let (_, journal) = smock.journal()
      guard journal
        is Object({ "entries": [_, Object({ "nearMiss": near_miss, .. })], .. }) else {
        fail("not two entries: \{journal.stringify()}")
      }
      inspect(
        near_miss.stringify(),
        content=(
          #|{"stub":"one-less","stubSource":"file","failed":[{"condition":"body","expected":{"json":{"id":9223372036854775806}},"actual":["{\"id\":42,\"price\":0,\"status\":\"STATUS_UNSPECIFIED\",\"note\":\"\"}"]}]}
        ),
      )
    })
  })
}
