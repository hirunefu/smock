// Seam 2 test of gRPC replies: a gRPC Stub's `json` reply is read as
// ProtoJSON and encoded with its method's output type when the files load.
// The set is fixtures/protobuf/replies/replies.proto, and the reply bytes
// are compared with protoc's encoding of the same message, which
// scripts/gen-protobuf-fixtures.sh writes, so the encoder is never checked
// against itself.

///|
/// The framed reply that protoc encodes from
/// fixtures/protobuf/replies/<name>.txtpb.
async fn protoc_reply(name : String) -> Bytes {
  framed(@fs.read_file("fixtures/protobuf/replies/\{name}.binpb").binary())
}

///|
/// Runs `f` with a definitions directory holding `replies.yaml`, which
/// declares the Mock `accounts`, the Default Mock, whose set is
/// replies.proto's, then holds `stubs`, the lines of its `stubs` array; and
/// with the set at `files/replies.binpb`.
async fn with_accounts(stubs : String, f : async (String) -> Unit) -> Unit {
  let yaml =
    #|mocks:
    #|  - name: accounts
    #|    default: true
    #|    grpc: { descriptorSet: replies.binpb }
    #|stubs:
    #|
  with_definitions([("replies.yaml", yaml + stubs)], dir => {
    @fs.mkdir("\{dir}/files")
    write_bytes(
      dir,
      "files/replies.binpb",
      @fs.read_file(replies_set_path).binary(),
    )
    f(dir)
  })
}

///|
async test "the gRPC Stubs' example: a static reply with an int64 as a string, an enum by its number and a repeated string has the bytes protoc encodes" {
  let stubs =
    #|  - id: user
    #|    mock: accounts
    #|    request: { path: /replies.Accounts/GetUser }
    #|    response: { json: { user_id: "42", status: 1, tags: [a, b] } }
  with_accounts(stubs, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let reply = client.call("/replies.Accounts/GetUser")
      inspect(
        reply.render(),
        content=(
          #|HEADERS
          #|  :status: 200
          #|  content-type: application/grpc
          #|  smock-mock: accounts; via=default
          #|  date: <now>
          #|DATA 000000000a082a10011a01611a0162
          #|TRAILERS
          #|  grpc-status: 0
          #|(end)
        ),
      )
      // protoc's encoding of {userId: 42, status: ACTIVE, tags: [a, b]}.
      inspect(reply.data == [protoc_reply("user")], content="true")
    })
  })
}
