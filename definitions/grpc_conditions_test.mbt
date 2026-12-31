// gRPC Stubs' `json` body conditions at load: checked against the input
// type of the Stub's method, and normalised to smock's decoded form, the
// form in which a call's message reaches the Stubs. The set is
// fixtures/protobuf/users/users.proto (users_set_test.mbt), and, for a
// field whose JSON name is `pattern` and one whose JSON name starts with
// `$`, fixtures/protobuf/users/filter.proto (filter_set_test.mbt), which
// scripts/gen-protobuf-fixtures.sh builds with protoc. For type names
// without their leading dot, which protoc never writes, the set is built
// by hand (`undotted_set`).

///|
/// Loads `a.yaml`, which declares the Mock `users`, whose set is
/// users.proto, and the Mock `plain`, with no set, and then `stubs`, the
/// lines of its `stubs` array. Renders what the loader makes of them: every
/// problem, one per line, as `smock check` prints it; or, for a valid set,
/// each Stub's `json` body condition as matching sees it, then each
/// warning.
fn conditions(stubs : String) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: users, grpc: { descriptorSet: users.binpb } }
    #|  - { name: plain }
    #|stubs:
    #|
  match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml + stubs))],
      body_files: [("users.binpb", set_bytes(users_set))],
    }) {
    Ok(snapshot) => {
      let lines = []
      for mock in snapshot.mocks {
        for stub in mock.stubs {
          let condition = match stub.serves {
            Http({ request: { body: Some(Json(condition)), .. }, .. })
            | Grpc({ request: { body: Some(Json(condition)), .. }, .. }, ..) =>
              condition.to_json().stringify()
            _ => "no json condition"
          }
          lines.push("\{stub.id}: \{condition}")
        }
      }
      for warning in snapshot.warnings() {
        lines.push(warning.to_string())
      }
      lines.join("\n")
    }
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
}

///|
test "the ticket's example: a proto name becomes its JSON name and an enum number its name; a misspelt key, and an int64 written as a string, are problems, the second suggesting the number" {
  inspect(
    conditions(
      (
        #|  - id: example
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { user_id: 42, status: 1 } } }
        #|    response: { json: { id: found } }
      ),
    ),
    content=(
      #|example: {"userId":42,"status":"ACTIVE"}
    ),
  )
  inspect(
    conditions(
      (
        #|  - id: misspelt
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { usr_id: 42 } } }
        #|    response: { json: { id: found } }
        #|  - id: a-string
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { user_id: "42" } } }
        #|    response: { json: { id: found } }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/usr_id: is not a field of users.Query
      #|a.yaml: /stubs/1/request/body/json/user_id: must be written 42, as smock prints it: the field user_id of users.Query has the type int64
    ),
  )
}

///|
test "each key must name a field of the type at its place, by its proto name or its JSON name, once; patterns and operators are allowed in any place, their operands checked" {
  inspect(
    conditions(
      (
        #|  - id: keys
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body:
        #|        json:
        #|          userId: { $not: 7 }
        #|          profile: { display_name: { pattern: "T.*" }, scores: { $exists: true } }
        #|          history: { $includes: 2 }
        #|          labels: { $not: { "7": { $exists: false } } }
        #|          token: { pattern: ".*" }
        #|    response: { json: { id: found } }
        #|  - id: patterns-anywhere
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body: { json: { profile: { pattern: x }, history: { $last: ENABLED }, status: { $not: { $not: 2 } } } }
        #|    response: { json: { id: found } }
        #|  - id: a-pattern
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { pattern: "\\{.*" } } }
        #|    response: { json: { id: found } }
        #|  - id: not-empty
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { history: { $not: [] } } } }
        #|    response: { json: { id: found } }
        #|  - id: not-these
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { history: { $not: [ENABLED, 2] } } } }
        #|    response: { json: { id: found } }
      ),
    ),
    // `$not` on the repeated field history is checked as the value in its
    // place, an array, and only `$includes` and `$last` take one of its
    // elements (docs/definition-files/grpc.md, "gRPC Stub conditions";
    // docs/grpc/messages.md, "Conditions on the message"). So "not empty",
    // `{ "$not": [] }` (docs/definition-files/matching.md, "Operators in
    // json conditions"), stays as written, and the elements of an array
    // under `$not` become the enum's first names, as the field's own
    // elements do (ENABLED is an alias of ACTIVE, 2 is SUSPENDED).
    content=(
      #|keys: {"userId":{"$not":7},"profile":{"displayName":{"pattern":"T.*"},"scores":{"$exists":true}},"history":{"$includes":"SUSPENDED"},"labels":{"$not":{"7":{"$exists":false}}},"token":{"pattern":".*"}}
      #|patterns-anywhere: {"profile":{"pattern":"x"},"history":{"$last":"ACTIVE"},"status":{"$not":{"$not":"SUSPENDED"}}}
      #|a-pattern: {"pattern":"\\{.*"}
      #|not-empty: {"history":{"$not":[]}}
      #|not-these: {"history":{"$not":["ACTIVE","SUSPENDED"]}}
    ),
  )
  inspect(
    conditions(
      (
        #|  - id: unknown
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body:
        #|        json:
        #|          profile: { displayName: Tom, display: Tom, scores: { math: 1 } }
        #|          "[users.extra]": 1
        #|          $$user_id: 42
        #|          status: { $not: { name: ACTIVE } }
        #|          history: { $includes: { user_id: 42 } }
        #|    response: { json: { id: found } }
        #|  - id: twice
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body: { json: { user_id: 42, userId: 42, profile: { displayName: a, display_name: b } } }
        #|    response: { json: { id: found } }
      ),
    ),
    // The Stub `twice` gives user_id by its proto name, then by its JSON
    // name, and display_name by its JSON name, then by its proto name: each
    // is a problem at the key that comes later
    // (docs/definition-files/grpc.md, "gRPC Stub conditions": "as is a
    // field given by both its names in one object, at the key that comes
    // later"; docs/grpc/messages.md, "Conditions on the message"). The
    // maintainer confirmed this as the code has it on 2026-12-11 (#334).
    content=(
      #|a.yaml: /stubs/0/request/body/json/profile/display: is not a field of users.Profile
      #|a.yaml: /stubs/0/request/body/json/[users.extra]: is not an extension of users.Query: the Descriptor set has no extension users.extra
      #|a.yaml: /stubs/0/request/body/json/$$user_id: is not a field of users.Query
      #|a.yaml: /stubs/0/request/body/json/status/$not: must be the name of a value of users.Status, or an integer from -2147483648 to 2147483647: the field status of users.Query has the type users.Status
      #|a.yaml: /stubs/0/request/body/json/history/$includes: must be the name of a value of users.Status, or an integer from -2147483648 to 2147483647: the elements of the field history of users.Query have the type users.Status
      #|a.yaml: /stubs/1/request/body/json/userId: names the field user_id of users.Query, as "user_id" does: give a field once, by its proto name or its JSON name
      #|a.yaml: /stubs/1/request/body/json/profile/display_name: names the field display_name of users.Profile, as "displayName" does: give a field once, by its proto name or its JSON name
    ),
  )
  // In filter.proto, the field text of filters.Filter has the JSON name
  // `pattern`. An object of a json condition whose only member is
  // `pattern`, with a string, is a pattern, and any other object needs each
  // listed key (docs/definition-files/matching.md, "A json condition is a
  // subset match"). So `pattern: "("` beside another key is the field
  // text, given by its JSON name, with a string, a value of its type, and
  // not a pattern; and each object below has the one problem of its other
  // key (docs/definition-files/grpc.md, "gRPC Stub conditions"): a key that
  // names no field, a key in brackets that names no extension of the set,
  // the field given by both its names, at `text`, the key that comes later
  // (docs/definition-files/grpc.md, "gRPC Stub conditions": "at the key
  // that comes later", which the maintainer confirmed as the code has it
  // on 2026-12-11, #334), and a string for an int32. Only the places are
  // shown.
  inspect(
    filter_problem_places(
      (
        #|  - id: not-a-field
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { pattern: "(", nope: 1 } } }
        #|    response: {}
        #|  - id: no-extension
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { pattern: "(", "[filters.nope]": 1 } } }
        #|    response: {}
        #|  - id: twice
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { pattern: "(", text: "(" } } }
        #|    response: {}
        #|  - id: wrong-type
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { pattern: "(", limit: x } } }
        #|    response: {}
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/nope
      #|a.yaml: /stubs/1/request/body/json/[filters.nope]
      #|a.yaml: /stubs/2/request/body/json/text
      #|a.yaml: /stubs/3/request/body/json/limit
    ),
  )
  // A key that names a field is never read as a pattern or an operator
  // (#483's decision); one that names no field of the type at its place still
  // is. So a pattern on the int32 limit that does not compile is a problem at
  // its `pattern` field (matching.md, "Pattern conditions"); in
  // filters.Tagged, whose field tag has the JSON name `$tag`, a key `$nope`
  // is no operator, and `$not` beside the field count is an operator beside
  // another key, reported at that key (matching.md, "Operators in json
  // conditions": "an operator beside another key"); and a pattern inside the
  // message an Any holds, under a key given by its proto name, is reported
  // where the file has it (grpc.md: "Each problem is reported at the JSON
  // Pointer of the value at fault"). Each condition has no other fault. Only
  // the places are shown.
  inspect(
    filter_problem_places(
      (
        #|  - id: pattern-on-a-number
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { limit: { pattern: "(" } } } }
        #|    response: {}
        #|  - id: no-such-field
        #|    mock: filters
        #|    request: { path: /filters.Filters/Tag, body: { json: { $nope: x } } }
        #|    response: {}
        #|  - id: beside-an-operator
        #|    mock: filters
        #|    request: { path: /filters.Filters/Tag, body: { json: { $not: { count: 1 }, count: 2 } } }
        #|    response: {}
        #|  - id: in-an-any
        #|    mock: filters
        #|    request:
        #|      path: /filters.Filters/Tag
        #|      body: { json: { held: { "@type": type.googleapis.com/filters.Filter, text: { pattern: "(" } } } }
        #|    response: {}
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/limit/pattern
      #|a.yaml: /stubs/1/request/body/json/$nope
      #|a.yaml: /stubs/2/request/body/json/count
      #|a.yaml: /stubs/3/request/body/json/held/text/pattern
    ),
  )
  // A condition with a pattern that does not compile and a key that names
  // no field has both problems, each at the JSON Pointer of the value at
  // fault (grpc.md, "gRPC Stub conditions"), in the order the file gives
  // them: the pattern on the field text, given by its proto name, then the
  // key.
  inspect(
    filter_problem_places(
      (
        #|  - id: two-faults
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { text: { pattern: "(" }, nope: 1 } } }
        #|    response: {}
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/text/pattern
      #|a.yaml: /stubs/0/request/body/json/nope
    ),
  )
  // A pattern that does not compile is one problem, at the JSON Pointer of
  // its `pattern` field in the file (docs/definition-files/matching.md,
  // "Pattern conditions": "with the JSON Pointer of the `pattern` field"), wherever
  // it is in a gRPC Stub's condition: as a field's value, as an element of
  // a repeated field, and inside a message that is one
  // (docs/definition-files/grpc.md, "gRPC Stub conditions": "Patterns and
  // operators are allowed in any place"; "Each problem is reported at the
  // JSON Pointer of the value at fault"). So is an operator beside another
  // key, at that key, whatever the order of the keys (matching.md,
  // "Negation and presence"; "Operators in json conditions", whose example
  // reports `tags/length` beside `$includes`). Each condition has no other
  // fault. Only the places are shown.
  inspect(
    condition_problem_places(
      (
        #|  - id: field
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { user_id: { pattern: "(" } } } }
        #|    response: { json: { id: found } }
        #|  - id: element
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { history: [ACTIVE, { pattern: "(" }] } } }
        #|    response: { json: { id: found } }
        #|  - id: inside-an-element
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { friends: [{ display_name: { pattern: "(" } }] } } }
        #|    response: { json: { id: found } }
        #|  - id: beside-an-operator
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { user_id: { $exists: true, x: 1 } } } }
        #|    response: { json: { id: found } }
        #|  - id: before-an-operator
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { status: { x: 1, $exists: false } } } }
        #|    response: { json: { id: found } }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/user_id/pattern
      #|a.yaml: /stubs/1/request/body/json/history/1/pattern
      #|a.yaml: /stubs/2/request/body/json/friends/0/display_name/pattern
      #|a.yaml: /stubs/3/request/body/json/user_id/x
      #|a.yaml: /stubs/4/request/body/json/status/x
    ),
  )
  // An operator beside another key is read no further: a problem in its
  // condition is reported only once that key is removed (matching.md,
  // "Negation and presence"). `abc` is no value of the int64 user_id, a
  // string for a number (grpc.md, "gRPC Stub conditions"), and an operator's
  // condition is checked as the value in its place (the same section). So
  // `$not: abc` beside `x` has the one problem of `x`, and without `x` the
  // problem of `abc`, at `$not`, the JSON Pointer of the value at fault. Only
  // the places are shown.
  inspect(
    condition_problem_places(
      (
        #|  - id: beside
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { user_id: { $not: abc, x: 1 } } } }
        #|    response: { json: { id: found } }
        #|  - id: removed
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { user_id: { $not: abc } } } }
        #|    response: { json: { id: found } }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/user_id/x
      #|a.yaml: /stubs/1/request/body/json/user_id/$not
    ),
  )
}

///|
test "an enum number or alias becomes the enum's first name and a float literal the nearest 32-bit float, as smock prints them; map keys are data, never rewritten" {
  inspect(
    conditions(
      (
        #|  - id: enums
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body: { json: { status: ENABLED, history: [1, ENABLED, SUSPENDED, 7, ACTIVE] } }
        #|    response: { json: { id: found } }
        #|  - id: tenth
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { ratio: 0.1 } } }
        #|    response: { json: { id: found } }
        #|  - id: nine-ninety-nine
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { ratio: 9.99 } } }
        #|    response: { json: { id: found } }
        #|  - id: rounded
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { ratio: 16777217 } } }
        #|    response: { json: { id: found } }
        #|  - id: specials
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { ratio: { $not: NaN }, user_id: 1e3 } } }
        #|    response: { json: { id: found } }
        #|  - id: map-keys
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body:
        #|        json:
        #|          labels: { "-7": seven, "10": ten }
        #|          profile: { display_name: Tom, scores: { math_score: 90, mathScore: 80, $$cash: 1 } }
        #|    response: { json: { id: found } }
      ),
    ),
    content=(
      #|enums: {"status":"ACTIVE","history":["ACTIVE","ACTIVE","SUSPENDED",7,"ACTIVE"]}
      #|tenth: {"ratio":0.1}
      #|nine-ninety-nine: {"ratio":9.99}
      #|rounded: {"ratio":16777216}
      #|specials: {"ratio":{"$not":"NaN"},"userId":1000}
      #|map-keys: {"labels":{"-7":"seven","10":"ten"},"profile":{"displayName":"Tom","scores":{"math_score":90,"mathScore":80,"$$cash":1}}}
    ),
  )
  // `$$7` is the key `$7` (a key that starts with `$` is written `$$` and
  // the rest: docs/definition-files/matching.md, docs/grpc/messages.md,
  // "Conditions on the message"), which is no int32, the type of labels'
  // keys, so it can never match: a problem at its JSON Pointer
  // (docs/definition-files/grpc.md, "gRPC Stub conditions"), while `$$7`
  // among scores' string keys is data, kept as written. Only the places
  // are shown: no document words the problem.
  inspect(
    condition_problem_places(
      (
        #|  - id: dollar-keys
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body: { json: { labels: { $$7: seven }, profile: { scores: { $$7: 7 } } } }
        #|    response: { json: { id: found } }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/labels/$$7
    ),
  )
  // The condition shows a key `$$cash` of scores as written, and matches it
  // as the key `$cash` (matching.md: `{ "$$ref": "#/a" }` matches a body
  // with the key `$ref`; messages.md, "Conditions on the message": a map
  // key that starts with `$` is written `$$`, as in any `json` condition).
  // The messages are printed as smock prints a call's message, its fields
  // in field-number order, a field without presence at its default, `[]`
  // for a repeated field and `{}` for a map, and the message field profile
  // only when it is set (messages.md): scores with the key `$cash`, then
  // with the key `$$cash`.
  inspect(
    grpc_verdicts(
      "users",
      users_set,
      (
        #|  - id: dollar-key
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { profile: { scores: { $$cash: 1 } } } } }
        #|    response: { json: { id: found } }
      ),
      [
        "{\"userId\":0,\"status\":\"STATUS_UNSPECIFIED\",\"ratio\":0,\"token\":\"\",\"labels\":{},\"history\":[],\"profile\":{\"displayName\":\"\",\"scores\":{\"$cash\":1}},\"friends\":[]}",
        "{\"userId\":0,\"status\":\"STATUS_UNSPECIFIED\",\"ratio\":0,\"token\":\"\",\"labels\":{},\"history\":[],\"profile\":{\"displayName\":\"\",\"scores\":{\"$$cash\":1}},\"friends\":[]}",
      ],
    ),
    content=(
      #|dollar-key: {"profile":{"scores":{"$$cash":1}}} true false
    ),
  )
}

///|
/// Loads `stubs` as `conditions` does, and renders where each problem is:
/// its file and its JSON Pointer, one per line, in the order the load
/// reports them; or `loaded`, for a valid set.
fn condition_problem_places(stubs : String) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: users, grpc: { descriptorSet: users.binpb } }
    #|  - { name: plain }
    #|stubs:
    #|
  match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml + stubs))],
      body_files: [("users.binpb", set_bytes(users_set))],
    }) {
    Ok(_) => "loaded"
    Err(problems) =>
      problems.map(problem => "\{problem.file}: \{problem.pointer}").join("\n")
  }
}

///|
/// Loads `a.yaml`, which declares the Mock `filters`, whose set is
/// filter.proto, and then `stubs`, the lines of its `stubs` array, and
/// renders where each problem is, as `condition_problem_places` does.
fn filter_problem_places(stubs : String) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: filters, grpc: { descriptorSet: filter.binpb } }
    #|stubs:
    #|
  match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml + stubs))],
      body_files: [("filter.binpb", set_bytes(filter_set))],
    }) {
    Ok(_) => "loaded"
    Err(problems) =>
      problems.map(problem => "\{problem.file}: \{problem.pointer}").join("\n")
  }
}

///|
/// Loads `stubs` as `filter_problem_places` does, and renders what the
/// loader makes of them, as `grpc_verdicts` says.
fn filter_verdicts(stubs : String, messages : Array[String]) -> String raise {
  grpc_verdicts("filters", filter_set, stubs, messages)
}

///|
/// Loads `a.yaml`, which declares the Mock `mock`, whose set is `set`, in
/// hex as a `_set_test.mbt` file holds it, and then `stubs`, the lines of
/// its `stubs` array. Renders what the loader makes of them: every
/// problem, one per line, as `smock check` prints it; or, for a valid set,
/// each Stub's `json` body condition as matching sees it, then whether it
/// holds for each of `messages`, JSON texts, in order, then each warning.
fn grpc_verdicts(
  mock : String,
  set : String,
  stubs : String,
  messages : Array[String],
) -> String raise {
  let yaml = "mocks:\n  - { name: \{mock}, grpc: { descriptorSet: \{mock}.binpb } }\nstubs:\n"
  let messages = messages.map(message => @json.parse(message))
  match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml + stubs))],
      body_files: [("\{mock}.binpb", set_bytes(set))],
    }) {
    Ok(snapshot) => {
      let lines = []
      for mock in snapshot.mocks {
        for stub in mock.stubs {
          guard stub.serves
            is Grpc({ request: { body: Some(Json(condition)), .. }, .. }, ..) else {
            lines.push("\{stub.id}: no json condition")
            continue
          }
          let verdicts = messages.map(message => condition.matches(message))
          lines.push(
            "\{stub.id}: \{condition.to_json().stringify()} \{verdicts.map(verdict => verdict.to_string()).join(" ")}",
          )
        }
      }
      for warning in snapshot.warnings() {
        lines.push(warning.to_string())
      }
      lines.join("\n")
    }
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
}

///|
/// The message that protoc encoded as `octets`, in hex, a `message` of the set
/// `set`, as smock prints it: the JSON text that a call's Stubs see.
fn printed_message(
  set : String,
  message : String,
  octets : String,
) -> String raise {
  let set = @protobuf.read_descriptor_set(set_bytes(set))
  guard set.find_message(message) is Some(type_) else {
    fail("no type \{message}")
  }
  let json = @protobuf.decode_json(
    set,
    type_,
    @hex.decode(octets),
    limit=1024 * 1024,
  )
  @utf8.decode(json)
}

///|
test "a condition inside an Any, by a field's proto name or by a pattern, holds for the message that a call sends, as smock decodes it" {
  // A filters.Tagged whose held, field 3, is an Any of a Tagged whose tag,
  // field 1, is `inner`, and then one whose tag is `outer`. The JSON name
  // of tag is `$tag`.
  let messages = [
    b"\x1a\x2d\x0a\x22type.googleapis.com/filters.Tagged\x12\x07\x0a\x05inner", b"\x1a\x2d\x0a\x22type.googleapis.com/filters.Tagged\x12\x07\x0a\x05outer",
  ].map(octets => {
    printed_message(filter_set, "filters.Tagged", @hex.encode(octets))
  })
  inspect(
    filter_verdicts(
      (
        #|  - id: by-proto-name
        #|    mock: filters
        #|    request:
        #|      path: /filters.Filters/Tag
        #|      body: { json: { held: { "@type": type.googleapis.com/filters.Tagged, tag: inner } } }
        #|    response: {}
        #|  - id: by-pattern
        #|    mock: filters
        #|    request:
        #|      path: /filters.Filters/Tag
        #|      body: { json: { held: { "@type": type.googleapis.com/filters.Tagged, tag: { pattern: "ou.*" } } } }
        #|    response: {}
      ),
      messages,
    ),
    content=(
      #|by-proto-name: {"held":{"@type":"type.googleapis.com/filters.Tagged","$tag":"inner"}} true false
      #|by-pattern: {"held":{"@type":"type.googleapis.com/filters.Tagged","$tag":{"pattern":"ou.*"}}} false true
    ),
  )
}

///|
test "conditions by proto names, enum numbers and aliases, on a map's integer keys and on floats hold for the messages protoc encodes, as smock decodes them" {
  // fixtures/protobuf/users/query.binpb, ratio-9-99.binpb and
  // ratio-16777217.binpb, which protoc encodes from the .txtpb files beside
  // them.
  let messages = [
    "082a10011dcdcccc3d2202fbff2a0908071205736576656e320201023a150a03546f6d120e0a0a6d6174685f73636f7265105a42050a03416e6e",
    "082a1d0ad71f41", "082a1d0000804b",
  ].map(octets => printed_message(users_set, "users.Query", octets))
  inspect(
    messages.join("\n"),
    content=(
      #|{"userId":42,"status":"ACTIVE","ratio":0.1,"token":"+/8=","labels":{"7":"seven"},"history":["ACTIVE","SUSPENDED"],"profile":{"displayName":"Tom","scores":{"math_score":90}},"friends":[{"displayName":"Ann","scores":{}}]}
      #|{"userId":42,"status":"STATUS_UNSPECIFIED","ratio":9.99,"token":"","labels":{},"history":[],"friends":[]}
      #|{"userId":42,"status":"STATUS_UNSPECIFIED","ratio":16777216,"token":"","labels":{},"history":[],"friends":[]}
    ),
  )
  inspect(
    grpc_verdicts(
      "users",
      users_set,
      (
        #|  - id: proto-names
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body: { json: { user_id: 42, profile: { display_name: Tom, scores: { math_score: 90 } } } }
        #|    response: { json: { id: found } }
        #|  - id: enum-numbers
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { status: 1, history: [1, 2] } } }
        #|    response: { json: { id: found } }
        #|  - id: enum-alias
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body: { json: { status: ENABLED, history: { $includes: ENABLED } } }
        #|    response: { json: { id: found } }
        #|  - id: data-keys
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body: { json: { labels: { "7": seven }, friends: { $includes: { displayName: Ann } }, token: "+/8=" } }
        #|    response: { json: { id: found } }
        #|  - id: tenth
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { ratio: 0.1 } } }
        #|    response: { json: { id: found } }
        #|  - id: nine-ninety-nine
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { ratio: 9.99 } } }
        #|    response: { json: { id: found } }
        #|  - id: rounded
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { ratio: 16777217 } } }
        #|    response: { json: { id: found } }
      ),
      messages,
    ),
    content=(
      #|proto-names: {"userId":42,"profile":{"displayName":"Tom","scores":{"math_score":90}}} true false false
      #|enum-numbers: {"status":"ACTIVE","history":["ACTIVE","SUSPENDED"]} true false false
      #|enum-alias: {"status":"ACTIVE","history":{"$includes":"ACTIVE"}} true false false
      #|data-keys: {"labels":{"7":"seven"},"friends":{"$includes":{"displayName":"Ann"}},"token":"+/8="} true false false
      #|tenth: {"ratio":0.1} true false false
      #|nine-ninety-nine: {"ratio":9.99} false true false
      #|rounded: {"ratio":16777216} false false true
    ),
  )
}

///|
test "a field without presence meets a condition on its default, and one with presence $exists only when the message sets it; an enum's number that its type lacks stays a number" {
  // "A field without presence, such as a plain proto3 `string` or `int32`,
  // prints even when the message leaves it out", "at its default", and "A
  // proto3 `optional` field, a member of a oneof, a message field and every
  // singular field of a proto2 message print only when the message holds
  // them, even at their default" (docs/grpc/messages.md, "The request message
  // as JSON"). The messages are an empty one,
  // fixtures/protobuf/scalars/every-presence.binpb, which sets three fields
  // with presence at their defaults, order-twice.binpb, which gives its id
  // twice, and order-newer.binpb, whose status is 7 and which has fields that
  // an Order lacks.
  let messages = [
    printed_message(scalars_set, "scalars.Every", ""),
    printed_message(scalars_set, "scalars.Every", "aa0100b00100ba0100"),
    printed_message(scalars_set, "scalars.Order", "0801082a"),
    printed_message(
      scalars_set, "scalars.Order", "080518072a070a054b796f746f3206535052494e473a08010000000200000042070a054f73616b61",
    ),
  ]
  inspect(
    "\{messages[2]}\n\{messages[3]}",
    content=(
      #|{"id":42,"price":0,"status":"STATUS_UNSPECIFIED","note":""}
      #|{"id":5,"price":0,"status":7,"note":"","address":{"city":"Kyoto"}}
    ),
  )
  inspect(
    grpc_verdicts(
      "orders",
      scalars_set,
      (
        #|  - id: optional-set
        #|    mock: orders
        #|    request: { path: /scalars.Orders/Check, body: { json: { maybeCount: { $exists: true } } } }
        #|    response: { json: {} }
        #|  - id: at-defaults
        #|    mock: orders
        #|    request:
        #|      path: /scalars.Orders/Check
        #|      body: { json: { aDouble: 0, aString: "", aStatus: STATUS_UNSPECIFIED, anAddress: { $exists: false } } }
        #|    response: { json: {} }
        #|  - id: unknown-status
        #|    mock: orders
        #|    request: { path: /scalars.Orders/Place, body: { json: { status: 7 } } }
        #|    response: { json: {} }
      ),
      messages,
    ),
    content=(
      #|optional-set: {"maybeCount":{"$exists":true}} false true false false
      #|at-defaults: {"aDouble":0,"aString":"","aStatus":"STATUS_UNSPECIFIED","anAddress":{"$exists":false}} true false false false
      #|unknown-status: {"status":7} false false false true
    ),
  )
}

///|
test "a key that names a field is a condition on that field, never a pattern or an operator: with filters.Filter, whose field text has the JSON name pattern, { text: abc } and { pattern: abc } hold for a message whose text is abc, and { text: \"(\" } loads" {
  // The decision of #483: a gRPC condition's object whose only member is a
  // field whose JSON name is `pattern`, or starts with `$`, is a condition on
  // that field, as the documents say; naming a field never makes a pattern or
  // an operator of its object. Each key names a field by its proto name or
  // its JSON name, and becomes its JSON name (docs/definition-files/grpc.md,
  // "gRPC Stub conditions"); the condition is then matched as any `json`
  // condition is, as a subset (docs/definition-files/matching.md, "A json
  // condition is a subset match"): each listed key with a value that
  // matches, a string exactly, a pattern that matches the whole string,
  // `$not` when the value does not meet its condition. The messages are
  // printed as smock prints a call's message, its fields in field-number
  // order and a field without presence at its default
  // (docs/grpc/messages.md): the issue's call `{"pattern":"abc"}`, as
  // `smock render` gave it in the issue, then one whose limit is 1, then
  // one whose text is `(`. Two Stubs whose conditions are the same once
  // rewritten get the warning about a Stub that can never match
  // (grpc.md: "Two gRPC Stubs' conditions are compared once rewritten").
  inspect(
    filter_verdicts(
      (
        #|  - id: by-proto-name
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { text: abc } } }
        #|    response: {}
        #|  - id: by-json-name
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { pattern: abc } } }
        #|    response: {}
        #|  - id: with-limit
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { text: abc, limit: 1 } } }
        #|    response: {}
        #|  - id: parenthesis
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { text: "(" } } }
        #|    response: {}
        #|  - id: parenthesis-by-json-name
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { pattern: "(" } } }
        #|    response: {}
        #|  - id: a-pattern-on-the-field
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { text: { pattern: "a.*" } } } }
        #|    response: {}
        #|  - id: an-operator-on-the-field
        #|    mock: filters
        #|    request: { path: /filters.Filters/Find, body: { json: { pattern: { $not: abc } } } }
        #|    response: {}
      ),
      [
        "{\"pattern\":\"abc\",\"limit\":0}", "{\"pattern\":\"abc\",\"limit\":1}",
        "{\"pattern\":\"(\",\"limit\":0}",
      ],
    ),
    content=(
      #|by-proto-name: {"pattern":"abc"} true true false
      #|by-json-name: {"pattern":"abc"} true true false
      #|with-limit: {"pattern":"abc","limit":1} false true false
      #|parenthesis: {"pattern":"("} false false true
      #|parenthesis-by-json-name: {"pattern":"("} false false true
      #|a-pattern-on-the-field: {"pattern":{"pattern":"a.*"}} true true false
      #|an-operator-on-the-field: {"pattern":{"$not":"abc"}} false false true
      #|a.yaml: /stubs/1: warning: the Stub "by-json-name" can never match: the Stub "by-proto-name" at a.yaml: /stubs/0 is tried first and matches every request this one would
      #|a.yaml: /stubs/4: warning: the Stub "parenthesis-by-json-name" can never match: the Stub "parenthesis" at a.yaml: /stubs/3 is tried first and matches every request this one would
    ),
  )
  // The same holds for a key that starts with `$`, which a `json` condition
  // reads as an operator (matching.md, "Operators in json conditions"): in
  // filters.Tagged, the field tag has the JSON name `$tag`. It is a field
  // by either name, beside another field, and in the message that an Any
  // holds, whose other members are the fields of the type its `"@type"`
  // names (docs/grpc/messages.md, "Any"). `$not`, which names no field, is
  // still an operator, and its condition a condition on the message. The
  // field note has the JSON name `$$note`, which a `json` condition reads as
  // the literal key `$note` (matching.md, "Operators in json conditions");
  // as a key that names a field, it is that field, as written. In the
  // repeated field filters, `{ pattern: abc }` is a pattern, which an array
  // never meets (matching.md: "objects and arrays never meet a pattern"),
  // while the condition of `$includes` is one of its elements, a
  // filters.Filter, whose key `pattern` is the field text (grpc.md, "gRPC
  // Stub conditions": "In a repeated field or a map, an object is a
  // pattern or an operator as anywhere else; `$includes` and `$last` on a
  // repeated field take an element, whose keys name its fields when it is
  // a message"). The messages: tag x, then tag x, count 1, note memo and
  // one filter whose text is abc, then a message whose held Any holds a
  // Tagged whose tag is inner, printed as `"@type"` and then the fields of
  // the message it holds (messages.md, "Any"); filters, a repeated field,
  // prints `[]` when it is empty.
  inspect(
    filter_verdicts(
      (
        #|  - id: by-proto-name
        #|    mock: filters
        #|    request: { path: /filters.Filters/Tag, body: { json: { tag: x } } }
        #|    response: {}
        #|  - id: by-json-name-with-count
        #|    mock: filters
        #|    request: { path: /filters.Filters/Tag, body: { json: { $tag: x, count: 1 } } }
        #|    response: {}
        #|  - id: in-an-any
        #|    mock: filters
        #|    request:
        #|      path: /filters.Filters/Tag
        #|      body: { json: { held: { "@type": type.googleapis.com/filters.Tagged, $tag: inner } } }
        #|    response: {}
        #|  - id: under-not
        #|    mock: filters
        #|    request: { path: /filters.Filters/Tag, body: { json: { $not: { $tag: x } } } }
        #|    response: {}
        #|  - id: note-by-json-name
        #|    mock: filters
        #|    request: { path: /filters.Filters/Tag, body: { json: { $$note: memo } } }
        #|    response: {}
        #|  - id: element-of-a-repeated-field
        #|    mock: filters
        #|    request: { path: /filters.Filters/Tag, body: { json: { filters: { $includes: { pattern: abc } } } } }
        #|    response: {}
        #|  - id: pattern-on-a-repeated-field
        #|    mock: filters
        #|    request: { path: /filters.Filters/Tag, body: { json: { filters: { pattern: abc } } } }
        #|    response: {}
      ),
      [
        "{\"$tag\":\"x\",\"count\":0,\"$$note\":\"\",\"filters\":[]}", "{\"$tag\":\"x\",\"count\":1,\"$$note\":\"memo\",\"filters\":[{\"pattern\":\"abc\",\"limit\":0}]}",
        "{\"$tag\":\"\",\"count\":0,\"held\":{\"@type\":\"type.googleapis.com/filters.Tagged\",\"$tag\":\"inner\",\"count\":0,\"$$note\":\"\",\"filters\":[]},\"$$note\":\"\",\"filters\":[]}",
      ],
    ),
    content=(
      #|by-proto-name: {"$tag":"x"} true true false
      #|by-json-name-with-count: {"$tag":"x","count":1} false true false
      #|in-an-any: {"held":{"@type":"type.googleapis.com/filters.Tagged","$tag":"inner"}} false false true
      #|under-not: {"$not":{"$tag":"x"}} false false true
      #|note-by-json-name: {"$$note":"memo"} false true false
      #|element-of-a-repeated-field: {"filters":{"$includes":{"pattern":"abc"}}} false true false
      #|pattern-on-a-repeated-field: {"filters":{"pattern":"abc"}} false false false
    ),
  )
}

///|
test "each literal must be a value of its field's type as smock prints it: one that can never match is a problem at its pointer, and one that ProtoJSON reads but smock never prints suggests the printed form" {
  // A literal for a value of a `string` field, a map's value included,
  // that is not a string, as `[Tom]` for display_name and 7 for a value of
  // labels are, gets `must be a string of Unicode text`, then what it is a
  // value of (docs/grpc/messages.md, "Conditions on the message"). The
  // maintainer confirmed these words as the code has them on 2026-12-11
  // (#334).
  inspect(
    conditions(
      (
        #|  - id: wrong-types
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body:
        #|        json:
        #|          user_id: 1.5
        #|          status: BOGUS
        #|          ratio: 3.5e38
        #|          token: "!!"
        #|          labels: [seven]
        #|          history: ACTIVE
        #|          profile: Tom
        #|    response: { json: { id: found } }
        #|  - id: deeper
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body:
        #|        json:
        #|          user_id: null
        #|          labels: { "7": 7, seven: seven }
        #|          history: [ACTIVE, null, "1"]
        #|          profile: { display_name: [Tom], scores: { math: "90" } }
        #|    response: { json: { id: found } }
        #|  - id: not-a-message
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: [42] } }
        #|    response: { json: { id: found } }
        #|  - id: printed-forms
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      body:
        #|        json:
        #|          user_id: "-42"
        #|          ratio: "0.1"
        #|          labels: { "007": seven, "+7": seven }
        #|    response: { json: { id: found } }
        #|  - id: unpadded
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { token: "+/8" } } }
        #|    response: { json: { id: found } }
        #|  - id: url-safe
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { token: "-_8=" } } }
        #|    response: { json: { id: found } }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/user_id: must be an integer from -9223372036854775808 to 9223372036854775807: the field user_id of users.Query has the type int64
      #|a.yaml: /stubs/0/request/body/json/status: must be the name of a value of users.Status, or an integer from -2147483648 to 2147483647: the field status of users.Query has the type users.Status
      #|a.yaml: /stubs/0/request/body/json/ratio: must be a number within the range of a float, or "NaN", "Infinity" or "-Infinity": the field ratio of users.Query has the type float
      #|a.yaml: /stubs/0/request/body/json/token: must be a string of standard base64, with padding: the field token of users.Query has the type bytes
      #|a.yaml: /stubs/0/request/body/json/labels: must be an object: the field labels of users.Query is a map
      #|a.yaml: /stubs/0/request/body/json/history: must be an array: the field history of users.Query is repeated
      #|a.yaml: /stubs/0/request/body/json/profile: must be an object: the field profile of users.Query has the type users.Profile
      #|a.yaml: /stubs/1/request/body/json/user_id: must be an integer from -9223372036854775808 to 9223372036854775807: the field user_id of users.Query has the type int64
      #|a.yaml: /stubs/1/request/body/json/labels/7: must be a string of Unicode text: the values of the map field labels of users.Query have the type string
      #|a.yaml: /stubs/1/request/body/json/labels/seven: must be an integer from -2147483648 to 2147483647: the keys of the map field labels of users.Query have the type int32
      #|a.yaml: /stubs/1/request/body/json/history/1: must be the name of a value of users.Status, or an integer from -2147483648 to 2147483647: the elements of the field history of users.Query have the type users.Status
      #|a.yaml: /stubs/1/request/body/json/history/2: must be the name of a value of users.Status, or an integer from -2147483648 to 2147483647: the elements of the field history of users.Query have the type users.Status
      #|a.yaml: /stubs/1/request/body/json/profile/display_name: must be a string of Unicode text: the field display_name of users.Profile has the type string
      #|a.yaml: /stubs/1/request/body/json/profile/scores/math: must be written 90, as smock prints it: the values of the map field scores of users.Profile have the type int32
      #|a.yaml: /stubs/2/request/body/json: must be an object: the message is a users.Query
      #|a.yaml: /stubs/3/request/body/json/user_id: must be written -42, as smock prints it: the field user_id of users.Query has the type int64
      #|a.yaml: /stubs/3/request/body/json/ratio: must be written 0.1, as smock prints it: the field ratio of users.Query has the type float
      #|a.yaml: /stubs/3/request/body/json/labels/007: must be written "7", as smock prints it: the keys of the map field labels of users.Query have the type int32
      #|a.yaml: /stubs/3/request/body/json/labels/+7: must be an integer from -2147483648 to 2147483647: the keys of the map field labels of users.Query have the type int32
      #|a.yaml: /stubs/4/request/body/json/token: must be written "+/8=", as smock prints it: the field token of users.Query has the type bytes
      #|a.yaml: /stubs/5/request/body/json/token: must be written "+/8=", as smock prints it: the field token of users.Query has the type bytes
    ),
  )
}

///|
test "gRPC Stubs' conditions are compared once normalised: a later gRPC Stub whose conditions include all of an earlier one's gets the warning, however each spells them" {
  inspect(
    conditions(
      (
        #|  - id: by-proto-name
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { user_id: 42, status: 1 } } }
        #|    response: { json: { id: first } }
        #|  - id: by-json-name
        #|    mock: users
        #|    request:
        #|      path: /users.Users/Find
        #|      headers: { x-tenant: acme }
        #|      body: { json: { userId: 42, status: ENABLED } }
        #|    response: { json: { id: second } }
        #|  - id: rounded
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { ratio: 16777216 } } }
        #|    response: { json: { id: third } }
        #|  - id: as-written
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { ratio: 16777217 } } }
        #|    response: { json: { id: fourth } }
        #|  - id: another-user
        #|    mock: users
        #|    request: { path: /users.Users/Find, body: { json: { user_id: 43, status: 1 } } }
        #|    response: { json: { id: fifth } }
        #|  - id: http
        #|    mock: plain
        #|    request: { path: /users.Users/Find, body: { json: { user_id: 42, status: 1 } } }
        #|    response: { status: 200 }
        #|  - id: http-again
        #|    mock: plain
        #|    request: { path: /users.Users/Find, body: { json: { userId: 42, status: ACTIVE } } }
        #|    response: { status: 200 }
      ),
    ),
    content=(
      #|by-proto-name: {"userId":42,"status":"ACTIVE"}
      #|by-json-name: {"userId":42,"status":"ACTIVE"}
      #|rounded: {"ratio":16777216}
      #|as-written: {"ratio":16777216}
      #|another-user: {"userId":43,"status":"ACTIVE"}
      #|http: {"user_id":42,"status":1}
      #|http-again: {"userId":42,"status":"ACTIVE"}
      #|a.yaml: /stubs/1: warning: the Stub "by-json-name" can never match: the Stub "by-proto-name" at a.yaml: /stubs/0 is tried first and matches every request this one would
      #|a.yaml: /stubs/3: warning: the Stub "as-written" can never match: the Stub "rounded" at a.yaml: /stubs/2 is tried first and matches every request this one would
    ),
  )
}

///|
test "a sample request's message is normalised as a condition is: a key that names a field stays a field, even one that reads as a pattern or an operator, while patterns and operators are kept as written" {
  // `sample_message`'s doc comment: the message is checked and normalised
  // as a gRPC Stub's `json` condition is when the files load, so a key that
  // names a field by its proto name becomes its JSON name; a pattern or an
  // operator is kept as a condition's is, for the encoder to refuse. A key
  // that names a field is never a pattern or an operator (#483's decision):
  // in filter.proto, filters.Filter's field text has the JSON name `pattern`,
  // and filters.Tagged's field tag the JSON name `$tag`. `$eq` is no operator
  // of a condition, and its operand is checked as the value in its place,
  // an int32, as an operator's is (docs/definition-files/grpc.md, "gRPC
  // Stub conditions"). A pattern or an operator is kept, not read (the doc
  // comment again): so a pattern that does not compile, an `$exists` whose
  // operand is no boolean, and a pattern as an Any's `"@type"` are kept as
  // written, for the encoder to refuse, with no problem of their own.
  let set = @protobuf.read_descriptor_set(set_bytes(filter_set))
  let sample = (path : String, json : Json) => {
    guard set.find_method(path) is Some(rpc) else { "no method \{path}" }
    match @definitions.sample_message(set, set.input_of(rpc), json) {
      Ok(message) => message.stringify()
      Err(problems) => problems.map(problem => problem.to_string()).join("; ")
    }
  }
  inspect(
    [
      sample("/filters.Filters/Find", { "text": "abc" }),
      sample("/filters.Filters/Find", { "pattern": "abc" }),
      sample("/filters.Filters/Tag", { "$tag": "x", "count": 1 }),
      sample("/filters.Filters/Find", {
        "text": { "pattern": "a.*" },
        "limit": { "$eq": 1 },
      }),
      sample("/filters.Filters/Tag", {
        "count": { "$exists": true },
        "held": { "@type": { "pattern": "x" } },
      }),
      sample("/filters.Filters/Find", { "text": { "pattern": "(" } }),
      sample("/filters.Filters/Find", { "limit": { "$exists": 1 } }),
      sample("/filters.Filters/Tag", { "held": { "@type": { "pattern": "(" } } }),
    ].join("\n"),
    content=(
      #|{"pattern":"abc"}
      #|{"pattern":"abc"}
      #|{"$tag":"x","count":1}
      #|{"pattern":{"pattern":"a.*"},"limit":{"$eq":1}}
      #|{"count":{"$exists":true},"held":{"@type":{"pattern":"x"}}}
      #|{"pattern":{"pattern":"("}}
      #|{"limit":{"$exists":1}}
      #|{"held":{"@type":{"pattern":"("}}}
    ),
  )
}

///|
/// A Descriptor set built by hand whose type names have no leading dot,
/// which protoc never writes. plain.proto, in no package, defines the
/// enum `State`, whose one value is `READY`, the message `Label`, whose one
/// field is `text`, and the message `Other`, which declares the field
/// numbers 100 to 199 for extensions. shop.proto, in the package `shop`,
/// imports plain.proto and defines the enum `shop.State`, whose one value
/// is `OPEN`; the message `shop.Label`, whose one field is `name`; the
/// message `shop.Order`, whose field `state` names the type `State` and
/// field `label` the type `Label`; the extension `shop.tag`, an int32
/// numbered 100 that names `Other` as the message it extends; and the
/// service `shop.Orders`, whose method `Get` takes and returns
/// `shop.Order`. Both files are proto2, as a file without `syntax` is, and
/// each field is optional.
fn undotted_set() -> Bytes {
  let message = (write : (@protobuf.Writer) -> Unit) => {
    let writer = @protobuf.Writer()
    write(writer)
    writer.to_bytes()
  }
  let text = (writer : @protobuf.Writer, number : Int32, value : String) => {
    writer.tag(number, Len)
    writer.length_delimited(@utf8.encode(value))
  }
  let varint = (writer : @protobuf.Writer, number : Int32, value : UInt64) => {
    writer.tag(number, Varint)
    writer.varint(value)
  }
  let embedded = (writer : @protobuf.Writer, number : Int32, value : Bytes) => {
    writer.tag(number, Len)
    writer.length_delimited(value)
  }
  // A FieldDescriptorProto: its name (1), the message an extension extends
  // (2), its number (3), its label (4), 1 for optional, its type (5), 5
  // for int32, 9 for string, 11 for a message and 14 for an enum, and the
  // name of its message or enum type (6).
  let field = (
    name : String,
    number : UInt64,
    type_ : UInt64,
    type_name : String,
    extendee : String,
  ) => {
    message(w => {
      text(w, 1, name)
      if extendee != "" {
        text(w, 2, extendee)
      }
      varint(w, 3, number)
      varint(w, 4, 1)
      varint(w, 5, type_)
      if type_name != "" {
        text(w, 6, type_name)
      }
    })
  }
  // An EnumDescriptorProto: its name (1) and one value (2), its name (1)
  // and its number (2).
  let enum_ = (name : String, value : String) => {
    message(w => {
      text(w, 1, name)
      embedded(
        w,
        2,
        message(v => {
          text(v, 1, value)
          varint(v, 2, 0)
        }),
      )
    })
  }
  // A FileDescriptorProto: its name (1), its package (2), the file it
  // imports (3), its messages (4), its enums (5), its services (6) and its
  // extensions (7); a DescriptorProto: its name (1), its fields (2) and its
  // extension ranges (5), each a start (1) and an end past the last (2).
  let plain = message(w => {
    text(w, 1, "plain.proto")
    embedded(
      w,
      4,
      message(m => {
        text(m, 1, "Label")
        embedded(m, 2, field("text", 1, 9, "", ""))
      }),
    )
    embedded(
      w,
      4,
      message(m => {
        text(m, 1, "Other")
        embedded(
          m,
          5,
          message(r => {
            varint(r, 1, 100)
            varint(r, 2, 200)
          }),
        )
      }),
    )
    embedded(w, 5, enum_("State", "READY"))
  })
  let shop = message(w => {
    text(w, 1, "shop.proto")
    text(w, 2, "shop")
    text(w, 3, "plain.proto")
    embedded(
      w,
      4,
      message(m => {
        text(m, 1, "Label")
        embedded(m, 2, field("name", 1, 9, "", ""))
      }),
    )
    embedded(
      w,
      4,
      message(m => {
        text(m, 1, "Order")
        embedded(m, 2, field("state", 1, 14, "State", ""))
        embedded(m, 2, field("label", 2, 11, "Label", ""))
      }),
    )
    embedded(w, 5, enum_("State", "OPEN"))
    // A ServiceDescriptorProto: its name (1) and a method (2), its name
    // (1), its input type (2) and its output type (3).
    embedded(
      w,
      6,
      message(s => {
        text(s, 1, "Orders")
        embedded(
          s,
          2,
          message(rpc => {
            text(rpc, 1, "Get")
            text(rpc, 2, "shop.Order")
            text(rpc, 3, "shop.Order")
          }),
        )
      }),
    )
    embedded(w, 7, field("tag", 100, 5, "", "Other"))
  })
  // A FileDescriptorSet: its files (1).
  message(w => {
    embedded(w, 1, plain)
    embedded(w, 1, shop)
  })
}

///|
test "a type name that a set built by hand gives without its leading dot is read as a full name, and a problem names it without a dot added" {
  // docs/grpc.md, "What smock checks": "A type name without its leading
  // dot, which buf and protoc never write but a set put together by hand
  // may, is read as a full name, not by protobuf's scoping rules". So in
  // shop.proto, `State` is plain.proto's enum State, which has no value
  // OPEN, and `Label` is plain.proto's message Label, which has no field
  // name; `Other` is plain.proto's message, not shop.Order. A problem
  // names a field's type as `type_text`'s doc comment says, "the full name
  // of a message or an enum type, without its leading dot", and the
  // message an extension extends as `without_dot`'s does, "the full name
  // of a type as a set gives it, without its leading dot": `State` and
  // `Other`, as the set gives them. The words are those of the documented
  // problems (docs/grpc/messages.md: a closed enum's value, as in "proto2
  // types", a key that names no field, as in "Conditions on the message",
  // and a key in brackets whose extension extends another type, as in
  // "Extensions"; #334).
  let yaml =
    #|mocks:
    #|  - { name: shop, grpc: { descriptorSet: shop.binpb } }
    #|stubs:
    #|  - id: state
    #|    mock: shop
    #|    request: { path: /shop.Orders/Get, body: { json: { state: OPEN } } }
    #|    response: { json: {} }
    #|  - id: label
    #|    mock: shop
    #|    request: { path: /shop.Orders/Get, body: { json: { label: { name: x } } } }
    #|    response: { json: {} }
    #|  - id: tag
    #|    mock: shop
    #|    request: { path: /shop.Orders/Get, body: { json: { "[shop.tag]": 1 } } }
    #|    response: { json: {} }
  let problems = match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml))],
      body_files: [("shop.binpb", undotted_set())],
    }) {
    Ok(_) => "loaded"
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
  inspect(
    problems,
    content=(
      #|a.yaml: /stubs/0/request/body/json/state: must be the name or the number of a value of State: the field state of shop.Order has the type State
      #|a.yaml: /stubs/1/request/body/json/label/name: is not a field of Label
      #|a.yaml: /stubs/2/request/body/json/[shop.tag]: is not an extension of shop.Order: shop.tag extends Other
    ),
  )
}
