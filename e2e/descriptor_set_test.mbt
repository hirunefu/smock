// Seam 2 test of a Mock's Descriptor set: the set its grpc.descriptorSet
// names in the body-file subdirectory, read and checked with the
// Definition files by smock check. The sets are those
// scripts/gen-protobuf-fixtures.sh builds with protoc.

///|
/// The Mock `greeter`, whose set is `files/<path>`.
fn greeter_mock(path : String) -> String {
  "{ \"mocks\": [{ \"name\": \"greeter\", \"grpc\": { \"descriptorSet\": \{path.escape()} } }] }"
}

///|
async test "smock check passes a set with source info and custom options, and the image that buf build writes with its defaults" {
  let out = []
  for
    path in [
      "fixtures/protobuf/annotated/annotated.binpb", "fixtures/protobuf/buf-image/greeter.binpb",
    ] {
    with_definitions(
      [("greeter.json", greeter_mock("set.binpb")), ("files/README", "")],
      dir => {
        write_bytes(dir, "files/set.binpb", @fs.read_file(path).binary())
        out.push(check([dir]))
      },
    )
  }
  inspect(
    out.join("---\n"),
    content=(
      #|status 0
      #|---
      #|status 0
      #|
    ),
  )
}
