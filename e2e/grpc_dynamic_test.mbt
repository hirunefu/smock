// Seam 2 test of the well-known types whose JSON forms hold any JSON value
// or a message of another type, Struct, Value, ListValue, NullValue and
// Any, over h2c: requests journaled and matched in their printed forms, an
// Any with the type its URL names in the set, and replies read as
// ProtoJSON, `null` setting a Value and a NullValue.
// The set is fixtures/protobuf/wellknown/dynamic.proto with protobuf's
// files and gRPC's helloworld.proto beside it, and the requests and the
// replies compared are what protoc encodes from the .txtpb files there
// (scripts/gen-protobuf-fixtures.sh), so the codec is never checked
// against itself.

///|
/// Runs `f` with a definitions directory holding `documents.yaml`, which
/// declares the Mock `documents`, the Default Mock, whose set is
/// dynamic.proto's, then holds `stubs`, the lines of its `stubs` array;
/// and with the set at `files/dynamic.binpb`.
async fn with_documents(stubs : String, f : async (String) -> Unit) -> Unit {
  let yaml =
    #|mocks:
    #|  - name: documents
    #|    default: true
    #|    grpc: { descriptorSet: dynamic.binpb }
    #|stubs:
    #|
  with_definitions([("documents.yaml", yaml + stubs)], dir => {
    @fs.mkdir("\{dir}/files")
    write_bytes(
      dir,
      "files/dynamic.binpb",
      @fs.read_file("\{wellknown_dir}/dynamic.binpb").binary(),
    )
    f(dir)
  })
}

///|
async test "every type, from protoc-encoded requests: a Struct in key order, Values, ListValues, NullValues as null and Anys are journaled and meet conditions written so; replies in other spellings, and null in a Value and a Struct entry, have protoc's bytes" {
  let stubs =
    #|  - id: document
    #|    mock: documents
    #|    request:
    #|      path: /dynamic.Documents/Put
    #|      headers: { x-case: document }
    #|      body:
    #|        json:
    #|          labels: { count: 3.0, team: { pattern: "co.*" }, nested: { sizes: { $includes: 1.5 } }, none: null }
    #|          value: ["x", null, []]
    #|          nothing: NULL_VALUE
    #|          by_name: { a: null }
    #|          attachment: { "@type": type.googleapis.com/helloworld.HelloRequest, name: Tom }
    #|          attachments: { $includes: { "@type": type.googleapis.com/google.protobuf.Value, value: 2.0 } }
    #|          none: 0
    #|          nothings: [null, null]
    #|    response:
    #|      json:
    #|        nothings: [NULL_VALUE, 0]
    #|        maybe: null
    #|        none: NULL_VALUE
    #|        attachments:
    #|          - { "@type": type.googleapis.com/google.protobuf.Duration, value: 1.5s }
    #|          - { "@type": type.googleapis.com/google.protobuf.Empty }
    #|          - { "@type": type.googleapis.com/google.protobuf.Value, value: 2 }
    #|          - { "@type": type.googleapis.com/google.protobuf.Struct, value: { k: true } }
    #|          - { "@type": type.googleapis.com/google.protobuf.Any, value: { name: Ann, "@type": type.googleapis.com/helloworld.HelloRequest } }
    #|        attachment: { "@type": type.googleapis.com/helloworld.HelloRequest, name: Tom }
    #|        byName: { b: B, a: null }
    #|        values: ["a\"b", 0]
    #|        nothing: null
    #|        list: [-0.25, false]
    #|        value: ["x", null, []]
    #|        labels: { team: core, "on": true, none: null, nested: { sizes: [1.5, 1e21], empty: {} }, count: 3 }
    #|  - id: nulls
    #|    mock: documents
    #|    request:
    #|      path: /dynamic.Documents/Put
    #|      headers: { x-case: nulls }
    #|      body: { json: { value: null, labels: { gone: null }, list: [null], maybe: null } }
    #|    response:
    #|      json: { labels: { gone: null }, value: null, list: [null], nothing: null, values: [null], by_name: { gone: null }, attachment: null, none: null, maybe: null, nothings: [null] }
    #|  - id: describe
    #|    mock: documents
    #|    request: { path: /dynamic.Documents/Describe, body: { json: { name: Tom, age: 42 } } }
    #|    response: { json: { age: 42.0, name: Tom } }
    #|  - id: echo
    #|    mock: documents
    #|    request: { path: /dynamic.Documents/Echo, body: { json: { ok: true } } }
    #|    response: { json: { ok: true } }
    #|  - id: list
    #|    mock: documents
    #|    request: { path: /dynamic.Documents/List, body: { json: [Tom, null, 7] } }
    #|    response: { json: [Tom, null, 7.0] }
  with_documents(stubs, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let out = []
      for
        case in [
          ("Put", "document", "document"),
          ("Put", "document-nulls", "nulls"),
          ("Describe", "struct", ""),
          ("Echo", "value", ""),
          ("List", "list", ""),
        ] {
        let (rpc, name, case_) = case
        let reply = client.call(
          "/dynamic.Documents/\{rpc}",
          headers=if case_ == "" { [] } else { [("x-case", case_)] },
          body=wellknown_message(name),
        )
        let same = reply.data == [wellknown_message(name)]
        out.push(
          "\{name}: \{reply.status()} \{if same { "protoc's bytes" } else { reply.render() }}",
        )
      }
      inspect(
        out.join("\n"),
        content=(
          #|document: 0 protoc's bytes
          #|document-nulls: 0 protoc's bytes
          #|struct: 0 protoc's bytes
          #|value: 0 protoc's bytes
          #|list: 0 protoc's bytes
        ),
      )
      inspect(
        smock.bodies(),
        content=(
          #|"document": {"labels":{"count":3,"nested":{"empty":{},"sizes":[1.5,1e+21]},"none":null,"on":true,"team":"core"},"value":["x",null,[]],"list":[-0.25,false],"nothing":null,"values":["a\"b",0],"byName":{"a":null,"b":"B"},"attachment":{"@type":"type.googleapis.com/helloworld.HelloRequest","name":"Tom"},"attachments":[{"@type":"type.googleapis.com/google.protobuf.Duration","value":"1.500s"},{"@type":"type.googleapis.com/google.protobuf.Empty"},{"@type":"type.googleapis.com/google.protobuf.Value","value":2},{"@type":"type.googleapis.com/google.protobuf.Struct","value":{"k":true}},{"@type":"type.googleapis.com/google.protobuf.Any","value":{"@type":"type.googleapis.com/helloworld.HelloRequest","name":"Ann"}}],"none":null,"maybe":null,"nothings":[null,null]}
          #|"nulls": {"labels":{"gone":null},"value":null,"list":[null],"nothing":null,"values":[null],"byName":{"gone":null},"attachments":[],"none":null,"maybe":null,"nothings":[null]}
          #|"describe": {"age":42,"name":"Tom"}
          #|"echo": {"ok":true}
          #|"list": ["Tom",null,7]
        ),
      )
    })
  })
}
