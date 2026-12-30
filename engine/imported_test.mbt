// Seam 1 tests of files that `smock import-openapi` writes: what the engine
// answers from them. The texts of the files are importopenapi's own tests;
// these show that a request gets what the import guide says
// (docs/importing-openapi.md).

///|
/// The Definition file that importing `document`, a JSON OpenAPI document,
/// for the Mock `petstore` writes, as (name, text), with the Hosts, the
/// `--declare-mock` and the `--base-path` given. Fails the test when the
/// import gives a problem, a warning included.
fn imported(
  document : String,
  hosts? : Array[String],
  declare_mock? : Bool,
  base_path? : String,
) -> (String, String) raise {
  let options = @importopenapi.Options(
    root="petstore.json",
    mock="petstore",
    output="defs/petstore.yaml",
    hosts?,
    declare_mock?,
    base_path?,
  )
  match
    @importopenapi.convert([("petstore.json", @utf8.encode(document))], options) {
    Converted(file~, problems=[], ..) => ("petstore.yaml", @utf8.decode(file))
    outcome =>
      fail(
        "not a clean import: \{outcome.problems().map(p => p.to_string()).join("\n")}",
      )
  }
}

///|
/// An engine that serves `files`, given as (name, text) pairs, which must
/// load without a warning, as `smock check` would give.
fn without_warnings(files : Array[(String, String)]) -> Harness raise {
  let set : @definitions.DefinitionSet = {
    files: files.map(file => (file.0, @utf8.encode(file.1))),
    body_files: [],
  }
  guard @definitions.load(set) is Ok(snapshot) else { fail("does not load") }
  inspect(
    snapshot.warnings().map(warning => warning.to_string()).join("\n"),
    content="",
  )
  harness(files)
}

///|
/// What each of `requests`, a GET given as its target and its header
/// fields, gets: the status, the Mock, the Stub from a Definition file that
/// answered, and the body unless it is empty, one per line.
fn Harness::gets(
  self : Harness,
  requests : Array[(String, Array[(String, String)])],
) -> String raise {
  let lines = []
  for request in requests {
    let (target, headers) = request
    let outcome = self.send("GET", target, headers~)
    guard outcome.journal is Some(entry) else { fail("no Journal entry") }
    let stub = match outcome.matched {
      Some(FromFile(id)) => id
      Some(Ephemeral(id)) => "Ephemeral Stub \{id}"
      None => "no Stub"
    }
    guard outcome.plan.body is Bytes(body) else { fail("not a byte body") }
    let sent = [target, ..headers.map(header => "[\{header.0}: \{header.1}]")]
    let mock = entry.mock.unwrap_or("no Mock")
    let body = if body.is_empty() { "" } else { ": \{@utf8.decode(body)}" }
    lines.push(
      "\{sent.join(" ")} -> \{outcome.plan.status} \{mock}, \{stub}\{body}",
    )
  }
  lines.join("\n")
}

///|
test "an imported file answers with the main response, with the response that Smock-Status names and with the example that Smock-Example names; a value that no Stub names falls through" {
  // The document and the answers of docs/importing-openapi.md, Selecting
  // examples; 503, which no Stub names, is that of Selecting responses.
  let document =
    #|{
    #|  "openapi": "3.1.0",
    #|  "info": { "title": "Petstore", "version": "1.0.0" },
    #|  "paths": {
    #|    "/pets/mine": {
    #|      "get": {
    #|        "operationId": "getPet",
    #|        "responses": {
    #|          "200": { "content": { "application/json": { "examples": {
    #|            "cat": { "value": { "name": "Tom" } },
    #|            "dog": { "value": { "name": "Rex" } } } } } },
    #|          "404": { "content": { "application/json": { "examples": {
    #|            "missing": { "value": { "message": "Pet not found" } },
    #|            "gone": { "value": { "message": "Pet gone" } } } } } }
    #|        }
    #|      }
    #|    }
    #|  }
    #|}
  let h = without_warnings([imported(document)])
  let status = (key : String) => ("Smock-Status", key)
  let example = (name : String) => ("Smock-Example", name)
  inspect(
    h.gets([
      ("/pets/mine", []),
      ("/pets/mine", [status("404")]),
      ("/pets/mine", [status("503")]),
      ("/pets/mine", [example("dog")]),
      ("/pets/mine", [status("404"), example("gone")]),
      ("/pets/mine", [status("404"), example("lost")]),
      ("/pets/mine", [example("lost")]),
      ("/pets/mine", [example("gone")]),
    ]),
    content=(
      #|/pets/mine -> 200 petstore, petstore.getPet.200: {"name":"Tom"}
      #|/pets/mine [Smock-Status: 404] -> 404 petstore, petstore.getPet.404: {"message":"Pet not found"}
      #|/pets/mine [Smock-Status: 503] -> 200 petstore, petstore.getPet.200: {"name":"Tom"}
      #|/pets/mine [Smock-Example: dog] -> 200 petstore, petstore.getPet.200.dog: {"name":"Rex"}
      #|/pets/mine [Smock-Status: 404] [Smock-Example: gone] -> 404 petstore, petstore.getPet.404.gone: {"message":"Pet gone"}
      #|/pets/mine [Smock-Status: 404] [Smock-Example: lost] -> 404 petstore, petstore.getPet.404: {"message":"Pet not found"}
      #|/pets/mine [Smock-Example: lost] -> 200 petstore, petstore.getPet.200: {"name":"Tom"}
      #|/pets/mine [Smock-Example: gone] -> 200 petstore, petstore.getPet.200: {"name":"Tom"}
    ),
  )
}

///|
test "an imported file answers under its server's path, or under --base-path instead: a concrete path from its own Stub, and a parameter for one segment" {
  // docs/openapi/what-is-generated.md, Paths: "GET /pets/mine gets its own
  // Stub, and GET /pets/7 the pattern's", and "A value with an encoded /,
  // as in /pets/a%2Fb, never fills one segment". Servers and base paths:
  // the path of the server, or --base-path, comes first.
  let document =
    #|{
    #|  "openapi": "3.1.0",
    #|  "servers": [{ "url": "https://api.example.com/v1" }],
    #|  "paths": {
    #|    "/pets/{petId}": {
    #|      "get": { "operationId": "getPetById", "responses": { "200": {} } }
    #|    },
    #|    "/pets/mine": {
    #|      "get": { "operationId": "getMyPet", "responses": { "200": {} } }
    #|    }
    #|  }
    #|}
  let served = without_warnings([imported(document)])
  let based = without_warnings([imported(document, base_path="/mock/petstore")])
  inspect(
    [
      served.gets([
        ("/v1/pets/mine", []),
        ("/v1/pets/7", []),
        ("/v1/pets/a%2Fb", []),
        ("/pets/7", []),
      ]),
      "with --base-path /mock/petstore:",
      based.gets([
        ("/mock/petstore/pets/mine", []),
        ("/mock/petstore/pets/7", []),
        ("/v1/pets/7", []),
      ]),
    ].join("\n"),
    content=(
      #|/v1/pets/mine -> 200 petstore, petstore.getMyPet.200
      #|/v1/pets/7 -> 200 petstore, petstore.getPetById.200
      #|/v1/pets/a%2Fb -> 404 petstore, no Stub: {"error":"no Stub matched"}
      #|/pets/7 -> 404 petstore, no Stub: {"error":"no Stub matched"}
      #|with --base-path /mock/petstore:
      #|/mock/petstore/pets/mine -> 200 petstore, petstore.getMyPet.200
      #|/mock/petstore/pets/7 -> 200 petstore, petstore.getPetById.200
      #|/v1/pets/7 -> 404 petstore, no Stub: {"error":"no Stub matched"}
    ),
  )
}

///|
test "an imported file serves the Hosts of --hosts beside a hand-written Default Mock, and with --declare-mock off, the Mock that a hand-written file declares" {
  // docs/importing-openapi.md, The Mock and its Hosts: with several Mocks,
  // "give the imported Mock its Hosts with --hosts", and "To set default,
  // noMatch or journal, declare the Mock by hand in another file".
  let document =
    #|{
    #|  "openapi": "3.1.0",
    #|  "paths": {
    #|    "/pets": {
    #|      "get": { "operationId": "listPets", "responses": { "200": {} } }
    #|    }
    #|  }
    #|}
  let beside = without_warnings([
    imported(document, hosts=["petstore.test", "pets.internal:8080"]),
    (
      "users.yaml",
      (
        #|mocks:
        #|  - { name: users, hosts: [users.test], default: true }
        #|stubs:
        #|  - id: users.pets
        #|    mock: users
        #|    request: { method: GET, path: /pets }
        #|    response: { status: 204 }
      ),
    ),
  ])
  let declared = without_warnings([
    imported(document, declare_mock=false),
    (
      "petstore-mock.yaml",
      (
        #|mocks:
        #|  - name: petstore
        #|    default: true
        #|    noMatch: { status: 501 }
      ),
    ),
  ])
  inspect(
    [
      beside.gets([
        ("/pets", [("Host", "petstore.test")]),
        ("/pets", [("Host", "PETS.internal:9090")]),
        ("/pets", [("Host", "users.test")]),
        ("/pets", [("Host", "other.test")]),
      ]),
      "with --declare-mock off:",
      declared.gets([("/pets", []), ("/owners", [])]),
    ].join("\n"),
    content=(
      #|/pets [Host: petstore.test] -> 200 petstore, petstore.listPets.200
      #|/pets [Host: PETS.internal:9090] -> 200 petstore, petstore.listPets.200
      #|/pets [Host: users.test] -> 204 users, users.pets
      #|/pets [Host: other.test] -> 204 users, users.pets
      #|with --declare-mock off:
      #|/pets -> 200 petstore, petstore.listPets.200
      #|/owners -> 501 petstore, no Stub: {"error":"no Stub matched"}
    ),
  )
}

///|
test "an imported response is sent with its documented headers, but not those smock sets itself, and with a sample of its body under its Content-Type" {
  // docs/openapi/what-is-generated.md: Bodies for the samples and the
  // Content-Type, and Response headers for each header's example or sample,
  // without Content-Length, which smock sets.
  let document =
    #|{
    #|  "openapi": "3.1.0",
    #|  "paths": {
    #|    "/pets/mine": {
    #|      "get": {
    #|        "responses": {
    #|          "200": {
    #|            "headers": {
    #|              "X-Rate-Limit": { "schema": { "type": "integer" } },
    #|              "X-Request-Id": { "example": "req-1" },
    #|              "Content-Length": { "schema": { "type": "integer" } }
    #|            },
    #|            "content": { "application/json": { "schema": {
    #|              "type": "object",
    #|              "properties": {
    #|                "id": { "type": "string", "format": "uuid" },
    #|                "tags": { "type": "array", "items": { "type": "string" } }
    #|              } } } }
    #|          },
    #|          "404": { "content": { "application/problem+json": { "schema": {
    #|            "type": "object",
    #|            "properties": { "title": { "const": "Not Found" } } } } } },
    #|          "429": { "headers": { "Retry-After": { "example": 60 } } }
    #|        }
    #|      }
    #|    },
    #|    "/version": {
    #|      "get": { "responses": { "200": {
    #|        "content": { "text/plain; charset=utf-8": { "schema": { "const": "1.2.3" } } }
    #|      } } }
    #|    }
    #|  }
    #|}
  let h = without_warnings([imported(document)])
  let status = (key : String) => [("Smock-Status", key)]
  inspect(
    [
      response(h.send("GET", "/pets/mine")),
      response(h.send("GET", "/pets/mine", headers=status("404"))),
      response(h.send("GET", "/pets/mine", headers=status("429"))),
      response(h.send("GET", "/version")),
    ].join("\n---\n"),
    content=(
      #|200
      #|X-Rate-Limit: 0
      #|X-Request-Id: req-1
      #|Content-Type: application/json
      #|Smock-Mock: petstore; via=default
      #|{"id":"00000000-0000-4000-8000-000000000000","tags":["string"]}
      #|---
      #|404
      #|Content-Type: application/problem+json
      #|Smock-Mock: petstore; via=default
      #|{"title":"Not Found"}
      #|---
      #|429
      #|Retry-After: 60
      #|Smock-Mock: petstore; via=default
      #|
      #|---
      #|200
      #|Content-Type: text/plain; charset=utf-8
      #|Smock-Mock: petstore; via=default
      #|1.2.3
    ),
  )
}
