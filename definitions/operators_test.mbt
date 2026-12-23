// Reading the operators of value conditions: in a value position, an
// object whose only key starts with `$` is an operator, such as `$not` or
// `$exists`. Names stay literal.

///|
test "$not and $exists in query and header values are read as the Schema defines them, and nest" {
  inspect(
    stub_problems([
      stub_with(
        "a",
        (
          #|"request": {
          #|  "query": { "q": { "$not": "1" }, "r": { "$not": { "pattern": "[0-9]+" } },
          #|    "s": { "$exists": true }, "t": { "$exists": false } },
          #|  "headers": { "X-A": { "$not": { "$not": { "$exists": false } } },
          #|    "X-B": { "$not": { "$exists": true } } } }
        ),
      ),
      stub_with(
        "names",
        (
          #|"request": { "query": { "$filter": "x", "$$top": { "$exists": true } },
          #|  "headers": { "$X": { "pattern": ".*" } } }
        ),
      ),
    ]),
    content="valid",
  )
}

///|
test "a value condition meets one value as a name with that value alone: $not when its condition is not met, $exists: true always and $exists: false never, nested operators as the operator they make" {
  // Sources: ValueCondition::meets' doc comment (`value` is the one value of
  // a name; an operator holds as `holds` says for a name with this one
  // value) and docs/definition-files/matching.md, "Negation and presence":
  // `$not` holds exactly when its condition does not; `$exists: true` holds
  // when the name is present, with any value, and `$exists: false` when it
  // is absent; `{ "$not": { "$not": "a" } }` is `"a"`, and
  // `{ "$not": { "$exists": true } }` is `{ "$exists": false }`.
  let file =
    #|{ "mocks": [{ "name": "m" }],
    #|  "stubs": [{ "id": "a", "mock": "m", "response": { "status": 200 },
    #|    "request": {
    #|      "query": { "p": "1", "q": { "$not": "1" }, "r": { "$not": { "pattern": "[0-9]+" } },
    #|        "s": { "$exists": true }, "t": { "$exists": false } },
    #|      "headers": { "X-A": { "$not": { "$not": "a" } },
    #|        "X-B": { "$not": { "$not": { "$exists": false } } },
    #|        "X-C": { "$not": { "$exists": true } } } } }] }
  let set : @definitions.DefinitionSet = {
    files: [("a.json", @utf8.encode(file))],
    body_files: [],
  }
  let snapshot = match @definitions.load(set) {
    Ok(snapshot) => snapshot
    Err(diagnostics) => fail(diagnostics.map(d => d.to_string()).join("\n"))
  }
  guard snapshot.mocks[0].stubs[0].serves is Ordinary(ordinary) else {
    fail("not an ordinary Stub")
  }
  let out = []
  for conditions in [ordinary.request.query, ordinary.request.headers] {
    for named in conditions {
      let (name, condition) = named
      let met = ["1", "12", "a", "x"].map(value => {
        "\{value} \{condition.meets(value)}"
      })
      out.push((name, "\{name}: \{met.join(", ")}"))
    }
  }
  // In the order of the names, whatever order the conditions are kept in.
  out.sort_by_key(line => line.0)
  inspect(
    out.map(line => line.1).join("\n"),
    content=(
      #|p: 1 true, 12 false, a false, x false
      #|q: 1 false, 12 true, a true, x true
      #|r: 1 false, 12 false, a true, x true
      #|s: 1 true, 12 true, a true, x true
      #|t: 1 false, 12 false, a false, x false
      #|x-a: 1 false, 12 false, a true, x false
      #|x-b: 1 false, 12 false, a false, x false
      #|x-c: 1 false, 12 false, a false, x false
    ),
  )
}

///|
test "a malformed operator in a query or header value is a diagnostic at its JSON Pointer" {
  // Its problems `must be true or false` and `needs "<name>"` take forms
  // that many fields share (docs/definition-files.md, "Checking a
  // definitions directory"; the use-case ledger's rows M141 and M143). The
  // maintainer confirmed their words as the code has them on 2026-12-11
  // (the fifty-seventh round of #275's answers, point 14, #334).
  inspect(
    stub_problems([
      stub_with(
        "unknown",
        (
          #|"request": { "query": { "q": { "$nto": "1" } },
          #|  "headers": { "X-A": { "$not": { "$regex": "a" } }, "X-B": { "$": "b" } } }
        ),
      ),
      stub_with(
        "beside",
        (
          #|"request": { "query": { "q": { "$not": "1", "pattern": "2" } },
          #|  "headers": { "X-A": { "pattern": "a", "$exists": true },
          #|    "X-B": { "$not": "b", "$exists": false } } }
        ),
      ),
      stub_with(
        "exists",
        (
          #|"request": { "query": { "q": { "$exists": "true" }, "r": { "$exists": null } },
          #|  "headers": { "X-A": { "$not": { "$exists": 1 } } } }
        ),
      ),
      stub_with(
        "includes", "\"request\": { \"query\": { \"tags\": { \"$includes\": \"a\" } } }",
      ),
      stub_with(
        "operand",
        (
          #|"request": { "query": { "q": { "$not": 1 }, "r": { "$not": {} } },
          #|  "headers": { "X-A": { "$not": { "pattern": "(" } } } }
        ),
      ),
    ]),
    content=(
      #|a.json: /stubs/0/request/query/q/$nto: is not an operator: the operators here are "$not" and "$exists"
      #|a.json: /stubs/0/request/headers/X-A/$not/$regex: is not an operator: the operators here are "$not" and "$exists"
      #|a.json: /stubs/0/request/headers/X-B/$: is not an operator: the operators here are "$not" and "$exists"
      #|a.json: /stubs/1/request/query/q/pattern: is not allowed beside "$not": an operator is the only key of its object
      #|a.json: /stubs/1/request/headers/X-A/pattern: is not allowed beside "$exists": an operator is the only key of its object
      #|a.json: /stubs/1/request/headers/X-B/$exists: is not allowed beside "$not": an operator is the only key of its object
      #|a.json: /stubs/2/request/query/q/$exists: must be true or false
      #|a.json: /stubs/2/request/query/r/$exists: must be true or false
      #|a.json: /stubs/2/request/headers/X-A/$not/$exists: must be true or false
      #|a.json: /stubs/3/request/query/tags/$includes: is allowed only in a json condition
      #|a.json: /stubs/4/request/query/q/$not: must be a string or an object
      #|a.json: /stubs/4/request/query/r/$not: needs "pattern"
      #|a.json: /stubs/4/request/headers/X-A/$not/pattern: is not a valid pattern: position 0: missing closing )
    ),
  )
  // An operator beside another key, or beside a key that is no operator
  // here, is read no further: a problem in its condition, such as an
  // `$exists` that is not `true` or `false` or a pattern that does not
  // compile, is reported only once that key is removed
  // (docs/definition-files/matching.md, "Negation and presence"; round 55
  // of #275's answers, point 70). So each object of the first Stub has the
  // one problem of its other key: `pattern`, a plain key; `$foo`, a key
  // that starts with `$` and is no operator; `$includes`, which is only
  // allowed in a `json` condition. The second Stub has the same objects
  // without that key, and each has the problem of its operator's
  // condition, at its JSON Pointer. Only the places are shown, in the order
  // the file gives them.
  inspect(
    stub_problem_places([
      stub_with(
        "beside",
        (
          #|"request": { "query": { "q": { "$exists": 1, "pattern": "a" } },
          #|  "headers": { "X-A": { "$not": { "pattern": "(" }, "$foo": 1 },
          #|    "X-B": { "$exists": 1, "$includes": "a" } } }
        ),
      ),
      stub_with(
        "removed",
        (
          #|"request": { "query": { "q": { "$exists": 1 } },
          #|  "headers": { "X-A": { "$not": { "pattern": "(" } },
          #|    "X-B": { "$exists": 1 } } }
        ),
      ),
    ]),
    content=(
      #|a.json: /stubs/0/request/query/q/pattern
      #|a.json: /stubs/0/request/headers/X-A/$foo
      #|a.json: /stubs/0/request/headers/X-B/$includes
      #|a.json: /stubs/1/request/query/q/$exists
      #|a.json: /stubs/1/request/headers/X-A/$not/pattern
      #|a.json: /stubs/1/request/headers/X-B/$exists
    ),
  )
}

///|
test "unknown $ keys, operators allowed only in json and keys beside an operator are reported the same whatever the order of the keys" {
  // Each object is given twice, its keys in one order and then the other.
  let objects = [
    (
      "query", "{ \"$foo\": 1, \"$not\": \"2\" }", "{ \"$not\": \"2\", \"$foo\": 1 }",
    ),
    (
      "query", "{ \"$foo\": 1, \"$includes\": \"2\" }", "{ \"$includes\": \"2\", \"$foo\": 1 }",
    ),
    (
      "query", "{ \"$exists\": true, \"$not\": \"2\" }", "{ \"$not\": \"2\", \"$exists\": true }",
    ),
    (
      "query", "{ \"pattern\": \"x\", \"$includes\": \"2\" }", "{ \"$includes\": \"2\", \"pattern\": \"x\" }",
    ),
    (
      "json", "{ \"$foo\": 1, \"$not\": 2, \"b\": 3 }", "{ \"b\": 3, \"$not\": 2, \"$foo\": 1 }",
    ),
    (
      "json", "{ \"$includes\": 1, \"$exists\": true }", "{ \"$exists\": true, \"$includes\": 1 }",
    ),
  ]
  let out = []
  for object in objects {
    let (place, first, second) = object
    let stub = (object : String) => {
      let request = if place == "query" {
        "\"request\": { \"query\": { \"q\": \{object} } }"
      } else {
        "\"request\": { \"body\": { \"json\": { \"q\": \{object} } } }"
      }
      stub_with("s", request)
    }
    // The problems come in the order of the keys, so they are compared as
    // sets.
    let problems = (object : String) => {
      let lines = stub_problems([stub(object)])
        .split("\n")
        .map(line => line.to_owned())
        .to_array()
      lines.sort()
      lines.join("\n")
    }
    let one = problems(first)
    let other = problems(second)
    out.push(
      if one == other {
        one
      } else {
        "\{one}\n  but reversed:\n\{other}"
      },
    )
  }
  inspect(
    out.join("\n"),
    content=(
      #|a.json: /stubs/0/request/query/q/$foo: is not an operator: the operators here are "$not" and "$exists"
      #|a.json: /stubs/0/request/query/q/$includes: is allowed only in a json condition
      #|a.json: /stubs/0/request/query/q/$foo: is not an operator: the operators here are "$not" and "$exists"
      #|a.json: /stubs/0/request/query/q/$exists: is not allowed beside "$not": an operator is the only key of its object
      #|a.json: /stubs/0/request/query/q/$includes: is allowed only in a json condition
      #|a.json: /stubs/0/request/query/q/pattern: is not allowed beside "$includes": an operator is the only key of its object
      #|a.json: /stubs/0/request/body/json/q/b: is not allowed beside "$not": an operator is the only key of its object
      #|a.json: /stubs/0/request/body/json/q/$foo: is not an operator: the operators here are "$not", "$exists", "$includes" and "$last"; write "$$foo" for the literal key "$foo"
      #|a.json: /stubs/0/request/body/json/q/$includes: is not allowed beside "$exists": an operator is the only key of its object
    ),
  )
}
