// Reading a Stub's `variables`: an object that maps the names of
// Variables to their values, each a structured template, parsed whether or
// not a response has `template` on.

///|
/// Loads the Definition file `a.yaml`, holding Mock `m` and the Stubs
/// `stubs`, given as YAML list items, and renders every diagnostic, one
/// per line, or `valid`.
fn variable_problems(stubs : String) -> String {
  let file = "mocks:\n  - name: m\nstubs:\n\{stubs}"
  let set : @definitions.DefinitionSet = {
    files: [("a.yaml", @utf8.encode(file))],
    body_files: [],
  }
  match @definitions.load(set) {
    Ok(_) => "valid"
    Err(diagnostics) => diagnostics.map(d => d.to_string()).join("\n")
  }
}

///|
test "variables beside response or responses take any JSON value, a template or not, and names of 1 to 128 name characters" {
  let long = "v".repeat(128)
  inspect(
    variable_problems(
      (
        $|  - id: a
        $|    mock: m
        $|    variables:
        $|      plain: text
        $|      number: 1.5
        $|      boolean: false
        $|      nothing: null
        $|      object: { a: [1, "${query.a}"] }
        $|      Name_with-9: ${vars.Name_with-9 ?? 0}
        $|      "9": $${not a template}
        $|      \{long}: ${body ?? null}
        $|    response: { status: 200 }
        $|  - id: b
        $|    mock: m
        $|    variables: {}
        $|    responses: [{ status: 200 }, { status: 503 }]
      ),
    ),
    content="valid",
  )
}

///|
test "a name that is empty, too long or has other characters, variables that are not an object, and a value that does not parse are load errors at their JSON Pointer" {
  // Its problems `must be an object` take a form that many fields share
  // (docs/definition-files.md, "Checking a definitions directory"; the
  // use-case ledger's row M138). The maintainer confirmed its words as the
  // code has them on 2026-12-11 (the fifty-seventh round of #275's
  // answers, point 14, #334).
  let long = "v".repeat(129)
  inspect(
    variable_problems(
      (
        $|  - id: names
        $|    mock: m
        $|    variables:
        $|      "": 1
        $|      \{long}: 2
        $|      a.b: 3
        $|      a b: 4
        $|      é: 5
        $|      ok: 6
        $|    response: { status: 200 }
        $|  - id: not-an-object
        $|    mock: m
        $|    variables: [a, b]
        $|    response: { status: 200 }
        $|  - id: templates
        $|    mock: m
        $|    variables:
        $|      syntax: ${query.a
        $|      helper: { at: "${fake.nope()}" }
        $|      root-if: { $if: query.a, then: 1 }
        $|      vars: ${vars}
        $|      vars-index: ${vars[0]}
        $|      loop: { $each: "range(1, 2)", as: vars, do: 1 }
        $|      loops: { $each: "range(1, 1000)", as: i, do: { $each: "range(1, 10)", as: j, do: 1 } }
        $|    response: { status: 200 }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/variables/: is not a Variable name: 1 to 128 ASCII letters, digits, _ and -
      #|a.yaml: /stubs/0/variables/vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv: is not a Variable name: 1 to 128 ASCII letters, digits, _ and -
      #|a.yaml: /stubs/0/variables/a.b: is not a Variable name: 1 to 128 ASCII letters, digits, _ and -
      #|a.yaml: /stubs/0/variables/a b: is not a Variable name: 1 to 128 ASCII letters, digits, _ and -
      #|a.yaml: /stubs/0/variables/é: is not a Variable name: 1 to 128 ASCII letters, digits, _ and -
      #|a.yaml: /stubs/1/variables: must be an object
      #|a.yaml: /stubs/2/variables/syntax: template: column 1: the ${ is not closed
      #|a.yaml: /stubs/2/variables/helper/at: template: column 3: unknown helper "fake.nope": not one of the helpers smock has
      #|a.yaml: /stubs/2/variables/root-if: template: a $if at the root of a Variable's value needs "else", so that it always gives a value
      #|a.yaml: /stubs/2/variables/vars: template: column 3: vars: vars takes the name of a Variable first, such as vars.count or vars.cart.items[0]
      #|a.yaml: /stubs/2/variables/vars-index: template: column 3: vars[0]: vars takes the name of a Variable first, such as vars.count or vars.cart.items[0]
      #|a.yaml: /stubs/2/variables/loop/as: template: "vars" cannot be a loop variable: it is a request field, env, vars, data, loop or a reserved word
      #|a.yaml: /stubs/2/variables/loops: template: its loops run at least 11000 times; one value runs at most 10000 loop iterations
    ),
  )
}

///|
test "a Stub writes Variables when its variables name one, and none without variables or with an empty object" {
  // Sources: Ordinary::writes_variables' doc comment (whether the Stub
  // writes any Variable), Ordinary's `variables` (none when the Stub has no
  // `variables`), and docs/definition-files/variables.md (a Stub's
  // `variables` maps the name of each Variable to its value, and writes
  // those Variables when the Stub matches): an empty object names none.
  let file =
    #|mocks:
    #|  - name: m
    #|stubs:
    #|  - id: one
    #|    mock: m
    #|    variables: { count: 1 }
    #|    response: { status: 200 }
    #|  - id: empty
    #|    mock: m
    #|    variables: {}
    #|    response: { status: 200 }
    #|  - id: none
    #|    mock: m
    #|    response: { status: 200 }
  let set : @definitions.DefinitionSet = {
    files: [("a.yaml", @utf8.encode(file))],
    body_files: [],
  }
  let snapshot = match @definitions.load(set) {
    Ok(snapshot) => snapshot
    Err(diagnostics) => fail(diagnostics.map(d => d.to_string()).join("\n"))
  }
  let out = []
  for stub in snapshot.mocks[0].stubs {
    guard stub.serves is Ordinary(ordinary) else {
      fail("\{stub.id} is not an ordinary Stub")
    }
    out.push("\{stub.id}: writes Variables \{ordinary.writes_variables()}")
  }
  inspect(
    out.join("\n"),
    content=(
      #|one: writes Variables true
      #|empty: writes Variables false
      #|none: writes Variables false
    ),
  )
}

///|
test "a response reads Variables when one of its templates reads vars: a header, the body, its json or an event" {
  let file =
    #|mocks:
    #|  - name: m
    #|stubs:
    #|  - id: static
    #|    mock: m
    #|    response: { status: 200, body: "${vars.x}" }
    #|  - id: plain
    #|    mock: m
    #|    variables: { x: "${vars.x ?? 0}" }
    #|    response:
    #|      status: 200
    #|      template: true
    #|      headers: { A: "${query.a ?? ''}" }
    #|      json: { a: "${path}", b: "$${vars.x}" }
    #|  - id: reads
    #|    mock: m
    #|    responses:
    #|      - { status: 200, template: true, headers: { A: "${vars.x ?? ''}" } }
    #|      - { status: 200, template: true, body: "${vars.x ?? ''}" }
    #|      - status: 200
    #|        template: true
    #|        json: { $each: "range(1, 2)", as: i, do: "${vars.x ?? i}" }
    #|      - status: 200
    #|        template: true
    #|        events: [{ data: "a" }, { id: "${vars.x ?? 1}", data: "b" }]
    #|      - status: 200
    #|        template: true
    #|        events: [{ json: { x: "${vars.x ?? 1}" } }]
    #|      - status: 200
    #|        template: true
    #|        events: [{ event: "${path}", data: "a" }]
    #|  - id: events
    #|    mock: m
    #|    responses:
    #|      - status: 200
    #|        events: [{ event: "${vars.x}", id: "${vars.x}", data: "${vars.x}" }]
    #|      - status: 200
    #|        template: true
    #|        events: [{ data: "a" }, { event: "${vars.x ?? 'e'}", data: "b" }]
  let set : @definitions.DefinitionSet = {
    files: [("a.yaml", @utf8.encode(file))],
    body_files: [],
  }
  let snapshot = match @definitions.load(set) {
    Ok(snapshot) => snapshot
    Err(diagnostics) => fail(diagnostics.map(d => d.to_string()).join("\n"))
  }
  let out = []
  for stub in snapshot.mocks[0].stubs {
    guard stub.serves is Ordinary(ordinary) else {
      fail("\{stub.id} is not an ordinary Stub")
    }
    for i, weighted in ordinary.responses {
      out.push("\{stub.id} \{i}: \{weighted.response.reads_variables}")
    }
  }
  // The Stub `events`: with `template` off, events are sent as written and
  // `${` is plain text, so they read nothing; with it on, an event's
  // `event`, like its `id` and `data`, is a text template
  // (docs/definition-files/templates.md, "What is a template with
  // `template: true`"), so the second event's type reads vars.
  inspect(
    out.join("\n"),
    content=(
      #|static 0: false
      #|plain 0: false
      #|reads 0: true
      #|reads 1: true
      #|reads 2: true
      #|reads 3: true
      #|reads 4: true
      #|reads 5: false
      #|events 0: false
      #|events 1: true
    ),
  )
}
