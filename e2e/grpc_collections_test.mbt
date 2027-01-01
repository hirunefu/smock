// Seam 2 test of request messages with a oneof and a message field over
// h2c, decoded into smock's decoded form, which the Journal records and
// conditions match. The set is
// fixtures/protobuf/collections/collections.proto, and the messages are
// what protoc encodes from the .txtpb files beside it
// (scripts/gen-protobuf-fixtures.sh), so the codec is never checked
// against itself. A call may send several of them joined: protobuf's
// parsers read joined messages as one message, merged, and so the test
// sends records in orders protoc never writes.

///|
/// The framed message that the messages protoc encoded from each
/// `<name>.txtpb` of `names` in the collections fixtures make, joined in
/// order.
async fn collections_message(names : Array[String]) -> Bytes {
  let out = @buffer.Buffer()
  for name in names {
    out.write_bytesview(
      @fs.read_file("\{collections_dir}/\{name}.binpb").binary(),
    )
  }
  framed(out.to_bytes())
}

///|
/// Calls `path` once with each message of `calls`, each the names of the
/// collections messages to join, and fails unless each gets
/// `grpc-status` 0.
async fn H2Client::call_each(
  self : H2Client,
  path : String,
  calls : Array[Array[String]],
) -> Unit {
  for names in calls {
    let reply = self.call(path, body=collections_message(names))
    let fields = match reply.trailers {
      Some(trailers) => trailers
      None => reply.head
    }
    guard fields.contains(("grpc-status", "0")) else {
      fail("\{names.join("+")}: \{reply.render()}")
    }
  }
}

///|
async test "a oneof member is journaled only when set, a later member replacing an earlier one, and the values of a message field are merged" {
  let yaml =
    #|mocks:
    #|  - name: shelf
    #|    grpc: { descriptorSet: collections.binpb }
    #|stubs:
    #|  - id: word
    #|    mock: shelf
    #|    request: { path: /collections.Shelf/Choose, body: { json: { word: { $exists: true } } } }
    #|    response: { json: {} }
    #|  - id: number
    #|    mock: shelf
    #|    request: { path: /collections.Shelf/Choose, body: { json: { number: 0 } } }
    #|    response: { json: {} }
    #|  - id: item
    #|    mock: shelf
    #|    request: { path: /collections.Shelf/Choose, body: { json: { item: { $exists: true } } } }
    #|    response: { json: {} }
    #|  - id: no-member
    #|    mock: shelf
    #|    request:
    #|      path: /collections.Shelf/Choose
    #|      body: { json: { word: { $exists: false }, number: { $exists: false }, item: { $exists: false } } }
    #|    response: { json: {} }
  with_collections_set(yaml, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      client.call_each("/collections.Shelf/Choose", [
        // Each member, set to its default but for the message.
        ["choice-word"],
        ["choice-number"],
        ["choice-item"],
        // Every member, the message last; the message, then the string.
        ["choice-every"],
        ["choice-item", "choice-word"],
        // The message twice, merged, and with another member between,
        // not merged.
        ["choice-item", "choice-item"],
        ["choice-item", "choice-number", "choice-item"],
        // Two values of a message field outside the oneof, merged.
        ["box-first", "box-second"],
      ])
      inspect(
        smock.bodies(),
        content=(
          #|"word": {"label":"w","word":""}
          #|"number": {"label":"","number":0}
          #|"item": {"label":"","item":{"name":"pen","sizes":[1],"stock":{}}}
          #|"item": {"label":"every","item":{"name":"pen","sizes":[],"stock":{}}}
          #|"word": {"label":"w","word":""}
          #|"item": {"label":"","item":{"name":"pen","sizes":[1,1],"stock":{}}}
          #|"item": {"label":"","item":{"name":"pen","sizes":[1],"stock":{}}}
          #|"no-member": {"label":"","box":{"name":"pen","sizes":[1,2],"stock":{"a":2,"b":5,"c":3}}}
        ),
      )
    })
  })
}
