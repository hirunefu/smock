// gRPC Stubs' `json` body conditions at load: checked against the input
// type of the Stub's method, and normalised to smock's decoded form, the
// form in which a call's message reaches the Stubs. The set is
// fixtures/protobuf/users/users.proto (users_set_test.mbt), and, for a
// field whose JSON name is `pattern` and one whose JSON name starts with
// `$`, fixtures/protobuf/users/filter.proto (filter_set_test.mbt), which
// scripts/gen-protobuf-fixtures.sh builds with protoc.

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
            Ordinary({ request: { body: Some(Json(condition)), .. }, .. }) =>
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
  // the field given by both its names (at the key that gives it again, as
  // in the Stub `twice` above), and a string for an int32. Only the places
  // are shown.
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
  // (#483's decision, the fifty-fifth round of #275's answers, point 7);
  // one that names no field of the type at its place still is. So a
  // pattern on the int32 limit that does not compile is a problem at its
  // `pattern` field (matching.md, "Pattern conditions"); in filters.Tagged,
  // whose field tag has the JSON name `$tag`, a key `$nope` is no operator,
  // and `$not` beside the field count is an operator beside another key,
  // reported at that key (matching.md, "Operators in json conditions":
  // "an operator beside another key"); and a pattern inside the message an
  // Any holds, under a key given by its proto name, is reported where the
  // file has it (grpc.md: "Each problem is reported at the JSON Pointer of
  // the value at fault"). Each condition has no other fault. Only the
  // places are shown.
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
  // "Negation and presence"; round 55 of #275's answers, point 70). `abc`
  // is no value of the int64 user_id, a string for a number (grpc.md, "gRPC
  // Stub conditions"), and an operator's condition is checked as the value
  // in its place (the same section). So `$not: abc` beside `x` has the one
  // problem of `x`, and without `x` the problem of `abc`, at `$not`, the
  // JSON Pointer of the value at fault. Only the places are shown.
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
            is Ordinary({ request: { body: Some(Json(condition)), .. }, .. }) else {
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
test "a key that names a field is a condition on that field, never a pattern or an operator: with filters.Filter, whose field text has the JSON name pattern, { text: abc } and { pattern: abc } hold for a message whose text is abc, and { text: \"(\" } loads" {
  // The decision of #483 (the fifty-fifth round of #275's answers, point
  // 7): a gRPC condition's object whose only member is a field whose JSON
  // name is `pattern`, or starts with `$`, is a condition on that field, as
  // the documents say; naming a field never makes a pattern or an operator
  // of its object. Each key names a field by its proto name or its JSON
  // name, and becomes its JSON name (docs/definition-files/grpc.md, "gRPC
  // Stub conditions"); the condition is then matched as any `json`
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
  // that names a field is never a pattern or an operator (#483's decision,
  // the fifty-fifth round of #275's answers, point 7): in filter.proto,
  // filters.Filter's field text has the JSON name `pattern`, and
  // filters.Tagged's field tag the JSON name `$tag`. `$eq` is no operator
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
