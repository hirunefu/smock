// Seam 1 tests of the template rules beyond the worked examples: what
// `template` turns on, the grammar, the request fields, structured
// templates, loops, conditionals, helpers, escaping, numbers, missing
// values and the bounds.

///|
/// A harness with one Mock `m` whose only Stub, `s`, has `response`, given
/// as JSON, and answers every request.
fn one_response(
  response : String,
  body_files~ : Array[(String, Bytes)] = [],
  fault? : String,
) -> Harness {
  let fault = match fault {
    Some(fault) => ", \"fault\": \{fault}"
    None => ""
  }
  harness(
    [
      (
        "m.json",
        "{ \"mocks\": [{ \"name\": \"m\", \"hosts\": [\"m.example\"] }], \"stubs\": [{ \"id\": \"s\", \"mock\": \"m\", \"response\": \{response}\{fault} }] }",
      ),
    ],
    body_files~,
  )
}

///|
/// The body of the response to `GET target` with `headers` and `body`, as
/// text, after its status when that is not 200.
fn Harness::body(
  self : Harness,
  target : String,
  headers~ : Array[(String, String)] = [],
  body~ : String = "",
  meth~ : String = "GET",
) -> String {
  let outcome = self.send(
    meth,
    target,
    headers=[("Host", "m.example"), ..headers],
    body~,
  )
  let text = match outcome.plan.body {
    Bytes(bytes) => @utf8.decode_lossy(bytes)
    Events(events) => events.iter().map(sse_event).collect().join("\n")
    Grpc(_) => "(gRPC)"
  }
  if outcome.plan.status == 200 {
    text
  } else {
    "\{outcome.plan.status} \{text}"
  }
}

///|
/// The body of the response to `GET target` of a Stub whose response is a
/// `json` template, `json`.
fn json_body(
  json : String,
  target~ : String = "/",
  headers~ : Array[(String, String)] = [],
  body~ : String = "",
) -> String {
  one_response("{ \"status\": 200, \"template\": true, \"json\": \{json} }").body(
    target,
    headers~,
    body~,
  )
}

///|
test "with template off, nothing is parsed or rendered: ${ is plain text and $each a plain key" {
  let h = one_response(
    (
      #|{ "status": 200,
      #|  "headers": { "X-Raw": "${query.a}", "Content-Type": "text/plain; ${x}" },
      #|  "body": "${query.a} $${ ${unknown.helper()} ${" }
    ),
  )
  inspect(
    response(h.send("GET", "/?a=1", headers=[("Host", "m.example")])),
    content=(
      #|200
      #|X-Raw: ${query.a}
      #|Content-Type: text/plain; ${x}
      #|${query.a} $${ ${unknown.helper()} ${
    ),
  )
  inspect(
    one_response(
      (
        #|{ "status": 200, "template": false,
        #|  "json": { "$each": "body.items", "as": "item", "$$x": "${item}",
        #|    "price": 9.90, "big": 12345678901234567890, "e": 1e3 } }
      ),
    ).body("/"),
    content=(
      #|{"$each":"body.items","as":"item","$$x":"${item}","price":9.9,"big":12345678901234567890,"e":1000}
    ),
  )
}

///|
test "a json body is sent as compact JSON with Content-Type application/json, unless the Stub gives a Content-Type" {
  let h = one_response(
    (
      #|{ "status": 200, "json": { "a": [1, 2.50, "x"], "b": { "c": null, "d": true } } }
    ),
  )
  inspect(
    response(h.send("GET", "/", headers=[("Host", "m.example")])),
    content=(
      #|200
      #|Content-Type: application/json
      #|{"a":[1,2.5,"x"],"b":{"c":null,"d":true}}
    ),
  )
  let h = one_response(
    (
      #|{ "status": 200, "headers": { "content-type": "application/problem+json" },
      #|  "json": "text" }
    ),
  )
  inspect(
    response(h.send("GET", "/", headers=[("Host", "m.example")])),
    content=(
      #|200
      #|content-type: application/problem+json
      #|"text"
    ),
  )
}

///|
test "an event's json, templated or not, is sent as one line of compact JSON" {
  let h = one_response(
    (
      #|{ "status": 200, "events": [
      #|  { "json": { "text": "two\nlines", "n": 1.0 } },
      #|  { "event": "e", "json": ["${x}"] } ] }
    ),
  )
  inspect(
    h.body("/"),
    content=(
      #|after 0 ms: event -, id -, data "{\"text\":\"two\\nlines\",\"n\":1}"
      #|after 0 ms: event "e", id -, data "[\"${x}\"]"
    ),
  )
  let h = one_response(
    (
      #|{ "status": 200, "template": true, "events": [
      #|  { "json": { "text": "${query.t}", "n": "${number(query.n)}" } } ] }
    ),
  )
  inspect(
    h.body("/?t=two%0Alines&n=2.50"),
    content=(
      #|after 0 ms: event -, id -, data "{\"text\":\"two\\nlines\",\"n\":2.5}"
    ),
  )
}

///|
test "in a text template, ${ } inserts a value, $${ writes ${, and a $ before anything else is text" {
  let h = one_response(
    (
      #|{ "status": 200, "template": true,
      #|  "body": "a $b $${c} $$d ${ query.x } $ ${'it\\'s'}${\"q\\\"\"}${'\\'\\\\'} ${1.50} ${-2e1} ${true} ${false} ${null} ${query.none ?? query.x ?? 'z'}$" }
    ),
  )
  inspect(
    h.body("/?x=X"),
    content=(
      #|a $b ${c} $$d X $ it'sq"'\ 1.5 -20 true false null X$
    ),
  )
  // templates.md, Inserting values: "White space (spaces, tabs, line feeds
  // and carriage returns) may stand ... after a call's `(`, ... and inside
  // the `[ ]` of a step, around its index or quoted name", the sentence
  // that the maintainer chose on 2026-12-17 (#332). So the spaces inside each
  // `[ ]` below are taken, around the index 0 and after the quoted name
  // 'items', and `fake.uuid( )` is the call `fake.uuid()`: under the same
  // seed, a Stub whose body is the one gives what a Stub whose body is the
  // other gives.
  let steps = one_response(
    (
      #|{ "status": 200, "template": true, "body": "${body.items[ 0 ]} ${body['items' ][1]}" }
    ),
  ).body("/", body="{\"items\": [10, 20], \"a\": true}")
  let uuid = (call : String) => {
    one_response(
      "{ \"status\": 200, \"template\": true, \"body\": \"${\{call}}\" }",
      fault="{ \"seed\": 42 }",
    ).body("/")
  }
  inspect(
    "\{steps}\nfake.uuid( ) as fake.uuid(): \{uuid("fake.uuid( )") == uuid("fake.uuid()")}",
    content=(
      #|10 20
      #|fake.uuid( ) as fake.uuid(): true
    ),
  )
}

///|
test "templates read the method, the decoded path and its segments, the query, the headers and the body" {
  let fields = json_body(
    (
      #|{ "method": "${method}", "path": "${path}", "p0": "${path[0]}",
      #|  "p2": "${path[2]}", "past": "${path[9] ?? 'none'}",
      #|  "tag": "${query.tag}", "odd": "${query['naïve name']}",
      #|  "trace": "${header.x-trace}", "TRACE": "${header.X-TRACE}",
      #|  "ab": "${body.a.b}", "first": "${body.items[0]}", "dotted": "${body['odd.key']}",
      #|  "text": "${bodyText}" }
    ),
    target="/files/a%2Fb/caf%C3%A9?tag=one&tag=two&na%C3%AFve+name=Zo%C3%AB",
    headers=[("X-Trace", "t1"), ("x-trace", "t2, t3")],
    body="{\"a\": {\"b\": \"x\"}, \"items\": [1, 2], \"odd.key\": true}",
  )
  inspect(
    fields,
    content=(
      #|{"method":"GET","path":"/files/a/b/café","p0":"files","p2":"b","past":"none","tag":"one","odd":"Zoë","trace":"t1","TRACE":"t1","ab":"x","first":1,"dotted":true,"text":"{\"a\": {\"b\": \"x\"}, \"items\": [1, 2], \"odd.key\": true}"}
    ),
  )
}

///|
/// Two Mocks, `api`, whose Host is `api.example.com`, and the Default Mock
/// `other`, each with one Stub that answers every request with `host`.
fn host_echo() -> Harness {
  let stub = (mock : String) => {
    (
      "\{mock}.yaml",
      (
        $|stubs:
        $|  - id: \{mock}
        $|    mock: \{mock}
        $|    response: { status: 200, template: true, body: "\{mock} ${host ?? '(none)'}" }
      ),
    )
  }
  harness([
    (
      "mocks.yaml",
      (
        #|mocks:
        #|  - { name: api, hosts: [api.example.com] }
        #|  - { name: other, default: true }
      ),
    ),
    stub("api"),
    stub("other"),
  ])
}

///|
test "host is the Host that picks the Mock, as the client sent it: :authority, else an absolute-form target's authority without user information, else the Host field" {
  let h = host_echo()
  let body = (outcome : @engine.Outcome) => {
    guard outcome.plan.body is Bytes(body) else { abort("a body of bytes") }
    @utf8.decode_lossy(body)
  }
  let http1 = (target : String, host : String?) => {
    let headers = match host {
      Some(host) => [("Host", host)]
      None => []
    }
    body(h.send("GET", target, headers~))
  }
  let http2 = (authority : String?, host : String?) => {
    body(h.send_http2("/", authority?, host?))
  }
  inspect(
    [
      "HTTP/1.1",
      http1("/", Some("Api.Example.com:8080")),
      http1("/", Some("API.example.com.")),
      http1("/", Some("Unlisted.example.com:80")),
      http1("http://user:pw@Api.Example.com:81/x?q=1", Some("b.example.com")),
      http1("/", None),
      // Neither names a Host: the Default Mock answers, as without one.
      http1("/", Some("")),
      http1("/", Some(":8080")),
      "HTTP/2",
      http2(Some("Api.Example.com:8443"), None),
      http2(Some("Api.Example.com:8443"), Some("api.example.com")),
      http2(None, Some("Api.Example.com")),
      http2(None, None),
    ].join("\n"),
    content=(
      #|HTTP/1.1
      #|api Api.Example.com:8080
      #|api API.example.com.
      #|other Unlisted.example.com:80
      #|api Api.Example.com:81
      #|other (none)
      #|other (none)
      #|other (none)
      #|HTTP/2
      #|api Api.Example.com:8443
      #|api Api.Example.com:8443
      #|api Api.Example.com
      #|other (none)
    ),
  )
}

///|
test "host works in every template of a Stub: a header, json, a Variable and a data write; without a Host and without ?? it is a render error" {
  let h = harness([
    (
      "m.yaml",
      (
        #|mocks:
        #|  - name: m
        #|data:
        #|  - { mock: m, name: seen, json: [] }
        #|stubs:
        #|  - id: s
        #|    mock: m
        #|    variables: { last: "${host}" }
        #|    dataWrites:
        #|      - { op: append, bucket: seen, value: { from: "${host}" } }
        #|    response:
        #|      status: 200
        #|      template: true
        #|      headers: { Location: "http://${host}/orders/1" }
        #|      json: { host: "${host}", last: "${vars.last}", seen: "${data.seen}" }
      ),
    ),
  ])
  inspect(
    [
      response(h.send("GET", "/", headers=[("Host", "Api.Example.com:8080")])),
      response(h.send("GET", "/")),
    ].join("\n"),
    content=(
      #|200
      #|Location: http://Api.Example.com:8080/orders/1
      #|Content-Type: application/json
      #|Smock-Mock: m; via=default
      #|{"host":"Api.Example.com:8080","last":"Api.Example.com:8080","seen":[{"from":"Api.Example.com:8080"}]}
      #|500
      #|Content-Type: application/json
      #|Smock-Mock: m; via=default
      #|{"error":"template failed","stub":"s","at":"/variables/last","message":"host is missing"}
    ),
  )
}

///|
test "a rendering takes host from the sample's Host header" {
  let h = host_echo()
  let rendered = (headers : Json) => {
    let rendering = render_with(
      h,
      "api",
      { "headers": headers },
      now=fixed_now,
      seed=1,
    )
    guard @json.parse(rendering)
      is { "response": { "body": { "data": String(body), .. }, .. }, .. } else {
      fail("the rendering has no body in text")
    }
    body
  }
  inspect(
    [rendered({ "Host": "Api.Example.com:8080" }), rendered({})].join("\n"),
    content=(
      #|api Api.Example.com:8080
      #|api (none)
    ),
  )
}

///|
/// A Stub that echoes the request's cookies, as the cookie root's ticket
/// shows it.
let cookie_echo : String =
  #|  - id: cookies
  #|    mock: m
  #|    response:
  #|      status: 200
  #|      template: true
  #|      json:
  #|        session: ${cookie.session ?? null}
  #|        themes: { $each: cookie.theme, as: t, do: "${t}" }

///|
/// A request's `Cookie` fields: `theme` twice in the first and once in the
/// second, and a quoted `session`.
let two_cookie_fields : Array[(String, String)] = [
  ("Cookie", "theme=dark; session=\"s1\""),
  ("Cookie", "theme=light"),
]

///|
test "cookie.NAME is the first value of the cookie from every Cookie field, quotes kept; $each walks every value; a part without = holds no cookie" {
  let h = harness([("m.yaml", "mocks:\n  - name: m\nstubs:\n\{cookie_echo}")])
  inspect(
    [
      response(h.send("GET", "/", headers=two_cookie_fields)),
      response(h.send("GET", "/", headers=[("Cookie", "session; theme")])),
    ].join("\n"),
    content=(
      #|200
      #|Content-Type: application/json
      #|Smock-Mock: m; via=default
      #|{"session":"\"s1\"","themes":["dark","light"]}
      #|200
      #|Content-Type: application/json
      #|Smock-Mock: m; via=default
      #|{"session":null,"themes":[]}
    ),
  )
}

///|
test "an Ephemeral Stub and a rendering read cookies as a request's template does; a sample's cookies come from its headers.Cookie" {
  let h = harness([("m.yaml", "mocks:\n  - name: m\nstubs:\n\{cookie_echo}")])
  let added = h.engine.add_ephemeral_stub(
    mock="m",
    session=Some("test-a"),
    @json.parse(
      (
        #|{ "response": { "status": 200, "template": true,
        #|  "json": { "session": "${cookie.session ?? null}",
        #|    "themes": { "$each": "cookie.theme", "as": "t", "do": "${t}" } } } }
      ),
    ),
  )
  inspect(added.id, content="eph-1")
  let ephemeral = h.send(
    "GET",
    "/",
    headers=two_cookie_fields,
    session="test-a",
  )
  guard @json.parse(
      render_with(
        h,
        "cookies",
        {
          "path": "/",
          "headers": { "Cookie": ["theme=dark; session=\"s1\"", "theme=light"] },
        },
        now=fixed_now,
        seed=1,
      ),
    )
    is { "response": { "body": { "data": String(rendered), .. }, .. }, .. } else {
    fail("the rendering has no body in text")
  }
  inspect(
    "matched \{matched_id(ephemeral).unwrap_or("none")}:\n\{response(ephemeral)}\nrendering: \{rendered}",
    content=(
      #|matched eph-1:
      #|200
      #|Content-Type: application/json
      #|Smock-Mock: m; via=default
      #|{"session":"\"s1\"","themes":["dark","light"]}
      #|rendering: {"session":"\"s1\"","themes":["dark","light"]}
    ),
  )
}

///|
test "body is missing when the request body is not JSON, and bodyText has U+FFFD for bytes that are not UTF-8" {
  let h = one_response(
    (
      #|{ "status": 200, "template": true,
      #|  "body": "${body ?? 'not JSON'} ${body.a ?? 'no a'} ${bodyText}" }
    ),
  )
  let outcome = h.engine.handle(
    {
      meth: "POST",
      target: "/",
      version: "HTTP/1.1",
      headers: [("Host", "m.example")],
      body: b"x\xff\xfey",
    },
    session=None,
    now=h.now,
    rand=h.rand,
  )
  inspect(
    response(outcome),
    content=(
      #|200
      #|not JSON no a x��y
    ),
  )
  inspect(h.body("/", body="7"), content="7 no a 7")
  // An array cannot be written as text.
  inspect(
    h.body("/", body="[1]"),
    content=(
      #|500 {"error":"template failed","stub":"s","at":"/response/body","message":"an object or an array cannot be written as text; write it with json(…)"}
    ),
  )
}

///|
test "in json, a string that is exactly one ${ } gives the value with its own type, and any other string gives a string" {
  inspect(
    json_body(
      (
        #|{ "object": "${body.a}", "number": "${body.n}", "text": "n=${body.n}",
        #|  "array": "${body.items}", "boolean": "${body.t}", "null": "${body.z}",
        #|  "spaced": " ${body.n}", "literal": 7, "$$each": "a key $each",
        #|  "list": ["${body.n}", { "$if": "body.no", "then": 1 }, 2, "$${body.n}"] }
      ),
      body="{\"a\": {\"b\": \"x\"}, \"n\": 1.50, \"items\": [true, null], \"t\": true, \"z\": null}",
    ),
    content=(
      #|{"object":{"b":"x"},"number":1.5,"text":"n=1.5","array":[true,null],"boolean":true,"null":null,"spaced":" 1.5","literal":7,"$each":"a key $each","list":[1.5,2,"${body.n}"]}
    ),
  )
}

///|
test "a $if without else leaves out its member or element when false, and gives then or else otherwise" {
  inspect(
    json_body(
      (
        #|{ "a": { "$if": "body.no", "then": 1 }, "b": 2,
        #|  "c": { "$if": "body.yes", "then": "yes" },
        #|  "d": { "$if": "body.no", "then": "yes", "else": "no" },
        #|  "e": { "$if": "body.yes", "then": { "$if": "body.no", "then": 1 } },
        #|  "f": [{ "$if": "body.no", "then": 1 }, { "$if": "body.yes", "then": 2 }] }
      ),
      body="{\"yes\": 1}",
    ),
    content=(
      #|{"b":2,"c":"yes","d":"no","f":[2]}
    ),
  )
}

///|
test "$each walks an array, every value of a query parameter or header, or a range; loop.index counts from 0 in the innermost loop" {
  inspect(
    json_body(
      (
        #|{ "items": { "$each": "body.items", "as": "item", "do": "${loop.index}:${item.name}" },
        #|  "tags": { "$each": "query.tag", "as": "t", "do": "${t}" },
        #|  "absent": { "$each": "query.none", "as": "t", "do": "${t}" },
        #|  "headers": { "$each": "header.x-v", "as": "v", "do": "${v}" },
        #|  "range": { "$each": "range(1, 3)", "as": "n", "do": "${n}" },
        #|  "empty": { "$each": "range(3, 1)", "as": "n", "do": "${n}" },
        #|  "count": { "$each": "range(number(query.from), 2)", "as": "n", "do": "${n}" },
        #|  "nested": { "$each": "body.items", "as": "item", "do":
        #|    { "$each": "item.parts", "as": "part",
        #|      "do": "${item.name}.${part}#${loop.index}" } },
        #|  "filtered": { "$each": "body.items", "as": "item",
        #|    "do": { "$if": "item.parts[0]", "then": "${item.name}" } } }
      ),
      target="/?tag=a&tag=b&from=0",
      headers=[("X-V", "1"), ("x-v", "2")],
      body="{\"items\": [{\"name\": \"p\", \"parts\": [\"x\", \"y\"]}, {\"name\": \"q\", \"parts\": []}]}",
    ),
    content=(
      #|{"items":["0:p","1:q"],"tags":["a","b"],"absent":[],"headers":["1","2"],"range":[1,2,3],"empty":[],"count":[0,1,2],"nested":[["p.x#0","p.y#1"],[]],"filtered":["p"]}
    ),
  )
}

///|
test "a condition is true when its value is present and neither null nor false; == and != compare with a literal, and ! negates" {
  let conditions = [
    "body.zero", "body.empty", "body.null", "body.false", "body.missing", "!body.missing",
    "!body.zero", "body.s == 'a'", "body.s == \\\"a\\\"", "body.s != 'b'", "body.one == 1",
    "body.one == 1.0", "body.one == 1e0", "body.s1 == 1", "body.one != '1'", "body.null == null",
    "body.false == false", "body.missing == null", "body.missing != 'a'", "!body.s == 'a'",
    "body.obj == 1", "method == 'GET'",
  ]
  let json = conditions
    .map(cond => "{ \"$if\": \"\{cond}\", \"then\": true, \"else\": false }")
    .join(", ")
  let results = json_body(
    "[\{json}]",
    body="{\"zero\": 0, \"empty\": \"\", \"null\": null, \"false\": false, \"s\": \"a\", \"one\": 1, \"s1\": \"1\", \"obj\": {}}",
  )
  inspect(
    results,
    content=(
      #|[true,true,false,false,false,true,false,true,true,true,true,true,true,false,true,true,true,false,true,false,false,true]
    ),
  )
  // templates.md, Structured templates: "A condition is an expression,
  // optionally negated with `!` and compared with a literal with `==` or
  // `!=`", and "Without `else`, a false condition leaves the member or the
  // array element out". `!n==false` negates a loop variable of one letter
  // written right against `==`: it holds for true and not for false,
  // whether `!` negates `n` or `n==false`, so of true and false it keeps
  // true, which "${n}" alone gives with its own type. (#508)
  inspect(
    json_body(
      "{ \"$each\": \"body.bs\", \"as\": \"n\", \"do\": { \"$if\": \"!n==false\", \"then\": \"${n}\" } }",
      body="{\"bs\": [true, false]}",
    ),
    content="[true]",
  )
  // templates.md, Structured templates, in the sentence that the
  // maintainer chose on 2026-12-17 (#332): "`!` negates the whole condition,
  // its comparison included: for the body `{"s": "a"}`, `!body.s == 'b'`
  // holds."
  inspect(
    json_body(
      "[{ \"$if\": \"!body.s == 'b'\", \"then\": true, \"else\": false }]",
      body="{\"s\": \"a\"}",
    ),
    content="[true]",
  )
  // templates.md, Structured templates: in a condition "strings compare
  // exactly and numbers by value". The literal 9007199254740993.0, written
  // with a fraction, has the value of the integer 9007199254740993 that the
  // body writes in digits (matching.md, of json conditions: "`1` and `1.0`
  // are equal"), so == holds and != does not. (#508)
  inspect(
    json_body(
      "[{ \"$if\": \"body.id == 9007199254740993.0\", \"then\": true, \"else\": false }, { \"$if\": \"body.id != 9007199254740993.0\", \"then\": true, \"else\": false }]",
      body="{\"id\": 9007199254740993}",
    ),
    content="[true,false]",
  )
  // The same body against 9007199254740992.0, one less as written: numbers
  // compare "by value, as `json` conditions compare them" (templates.md,
  // Structured templates), and of those, matching.md says "Against a
  // number written with a fraction or an exponent, such as
  // `9007199254740992.0`, such an integer is compared as a 64-bit float
  // holds it, so those two are equal". The maintainer chose these words on
  // 2026-12-17 (#332).
  inspect(
    json_body(
      "[{ \"$if\": \"body.id == 9007199254740992.0\", \"then\": true, \"else\": false }]",
      body="{\"id\": 9007199254740993}",
    ),
    content="[true]",
  )
  // templates.md: "A condition is an expression" (Structured templates),
  // and an expression may be "a helper call" (Inserting values).
  // fake.decimal(1, 1, 2) is the number 1 written with two decimals, 1.00,
  // and fake.decimal(-2, -2, 1) is -2.0 (template-helpers.md, Fake data: "A
  // number from `min` to `max` in steps of 10^-places, ..., written with
  // exactly `places` decimals"). In a condition "strings compare exactly and
  // numbers by value" (Structured templates), so each equals the literal
  // of its integer, and != does not hold. (#509)
  inspect(
    json_body(
      "[{ \"$if\": \"fake.decimal(1, 1, 2) == 1\", \"then\": true, \"else\": false }, { \"$if\": \"fake.decimal(1, 1, 2) != 1\", \"then\": true, \"else\": false }, { \"$if\": \"fake.decimal(-2, -2, 1) == -2\", \"then\": true, \"else\": false }]",
    ),
    content="[true,false,true]",
  )
  // templates.md writes an expression with white space around it, "`${
  // expr }` inserts a value" (Inserting values), and a condition with white
  // space between its parts, `$if: item.qty == 0` (Structured templates).
  // So a condition may end in white space after the literal it is compared
  // with, as an expression may before `}`: it holds as it does without the
  // space. (#513)
  // Inserting values says so since the maintainer chose its sentence on
  // 2026-12-17 (#332): "White space (spaces, tabs, line feeds and carriage
  // returns) may stand ... at the start and the end of the expression of
  // `$each` and `$if`".
  inspect(
    json_body(
      "[{ \"$if\": \"body.s == 'a' \", \"then\": true, \"else\": false }, { \"$if\": \"body.s != 'b' \", \"then\": true, \"else\": false }]",
      body="{\"s\": \"a\"}",
    ),
    content="[true,true]",
  )
  // The same sentence: white space may stand "before and after ... a
  // condition's `!`". So ` !body.a` negates `body.a`, which is true, and
  // the $if gives its else, 2.
  inspect(
    json_body(
      "{ \"$if\": \" !body.a\", \"then\": 1, \"else\": 2 }",
      body="{\"items\": [10, 20], \"a\": true}",
    ),
    content="2",
  )
  // An integer past 2^53, compared with itself and with 2^53, each written
  // in digits alone. In a condition numbers compare "by value, as `json`
  // conditions compare them" (templates.md, Structured templates), and of
  // those matching.md, How a Stub matches a request, says "Integers are
  // compared exactly however many digits they have, so a 64-bit ID such as
  // `9007199254740993` matches only itself": not 9007199254740992, which a
  // 64-bit float does not tell from it.
  inspect(
    json_body(
      "[{ \"$if\": \"body.id == 9007199254740993\", \"then\": true, \"else\": false }, { \"$if\": \"body.id == 9007199254740992\", \"then\": true, \"else\": false }]",
      body="{\"id\": 9007199254740993}",
    ),
    content="[true,false]",
  )
  // A number beyond a 64-bit float's range, compared with itself, with the
  // same value written in two other ways, and with another value. Numbers
  // compare "by value, as `json` conditions compare them" (templates.md,
  // Structured templates), and of those matching.md, How a Stub matches a
  // request, says "A number beyond a 64-bit float's range is compared
  // exactly too, by its value: `1e400` matches `10e399` ..., but not
  // `1e401`". So the first three hold, != does not for the second, and
  // 1e401 does not equal it. toFixed(9007199254740993, 2), last, is that
  // integer written with two decimals (template-helpers.md, Arithmetic),
  // so by value it equals the integer's literal. The first three are the
  // conditions of the bug #539, whose fix the maintainer decided on
  // 2026-12-24 (#332).
  inspect(
    json_body(
      "[{ \"$if\": \"body.huge == 1e400\", \"then\": true, \"else\": false }, { \"$if\": \"body.huge == 10e399\", \"then\": true, \"else\": false }, { \"$if\": \"body.huge == 1E400\", \"then\": true, \"else\": false }, { \"$if\": \"body.huge != 10e399\", \"then\": true, \"else\": false }, { \"$if\": \"body.huge == 1e401\", \"then\": true, \"else\": false }, { \"$if\": \"toFixed(9007199254740993, 2) == 9007199254740993\", \"then\": true, \"else\": false }]",
      body="{\"huge\": 1e400}",
    ),
    content="[true,true,true,false,false,true]",
  )
}

///|
/// A Stub whose `json` template calls every helper, with the seed 42.
let every_helper : String =
  #|{ "status": 200, "template": true,
  #|  "json": { "uuid": "${fake.uuid()}", "int": "${fake.int(-3, 3)}",
  #|    "wide": "${fake.int(-9007199254740991, 9007199254740991)}",
  #|    "decimal": "${fake.decimal(-1, 1, 3)}", "price": "${fake.decimal(90, 110, 2)}",
  #|    "bool": "${fake.bool()}", "pick": "${fake.pick('a', 2, true, null)}",
  #|    "hex": "${fake.hex(20)}", "word": "${fake.word()}", "words": "${fake.words(3)}",
  #|    "first": "${fake.firstName()}", "last": "${fake.lastName()}",
  #|    "name": "${fake.name()}", "email": "${fake.email()}",
  #|    "now": "${now()}", "later": "${now(90)}", "earlier": "${now(-1)}",
  #|    "millis": "${nowMillis()}", "millisLater": "${nowMillis(2)}",
  #|    "number": "${number('12.50')}", "same": "${number(7)}" } }

///|
test "every helper gives its documented form, and a seeded Stub gives the same sequence of responses on every run" {
  let run = () => {
    let h = one_response(every_helper, fault="{ \"seed\": 42 }")
    Array::makei(3, _ => h.body("/")).join("\n")
  }
  let first_run = run()
  // The 14 members of fake data, `uuid` to `email`, in three responses: no
  // document gives these 42 values, only the form and the range of each
  // (template-helpers.md, Fake data). They are regression values, which the
  // maintainer confirmed as the code has them on 2026-12-26 (#332). #2 and
  // #25 are why they may not change: helpers draw "from a generator seeded
  // with `u` XOR a fixed 64-bit constant written in the code", and the word
  // and name lists "do not change within format version 1" (#2's decision);
  // with a seed, "a fixed sequence of requests gives the same responses on
  // every run, on native and on `wasm-gc`" (#25's acceptance criteria).
  inspect(
    first_run,
    content=(
      #|{"uuid":"967d85fe-343d-4cc0-9b49-c024af3b3103","int":2,"wide":-1536172956905732,"decimal":0.301,"price":101.49,"bool":true,"pick":true,"hex":"bb16c726af08237bc9b2","word":"winter","words":"summit cedar cloud","first":"Noah","last":"Stewart","name":"Adrian Patel","email":"ingrid.duncan78@example.com","now":"2026-10-12T14:30:05.123Z","later":"2026-10-12T14:31:35.123Z","earlier":"2026-10-12T14:30:04.123Z","millis":1791815405123,"millisLater":1791815407123,"number":12.5,"same":7}
      #|{"uuid":"bb468c1b-68bb-4082-8d7b-aae65078e215","int":-2,"wide":4962910357813796,"decimal":-0.801,"price":92.23,"bool":true,"pick":true,"hex":"c6e4e874a7024bf54f90","word":"diamond","words":"pepper lantern magnet","first":"Isabel","last":"Suzuki","name":"Emily Holmes","email":"ava.lopez44@example.com","now":"2026-10-12T14:30:05.123Z","later":"2026-10-12T14:31:35.123Z","earlier":"2026-10-12T14:30:04.123Z","millis":1791815405123,"millisLater":1791815407123,"number":12.5,"same":7}
      #|{"uuid":"1354aacd-d385-4b03-a0d1-40e5777918b1","int":-3,"wide":6668624500655258,"decimal":0.176,"price":92.53,"bool":false,"pick":"a","hex":"6182bfff9dc736e67954","word":"satin","words":"castle rocket salmon","first":"Ahmed","last":"Collins","name":"Hannah Wright","email":"emily.peters02@example.com","now":"2026-10-12T14:30:05.123Z","later":"2026-10-12T14:31:35.123Z","earlier":"2026-10-12T14:30:04.123Z","millis":1791815405123,"millisLater":1791815407123,"number":12.5,"same":7}
    ),
  )
  inspect(run() == first_run, content="true")
  // template-helpers.md, Fake data: fake.hex(n) gives "`n` lower-case hex
  // digits", `n` from 1 to 64. 1 and 64 are its ends, and 15, 16 and 17
  // stand on either side of 16 digits. (#509)
  let widths = [1, 15, 16, 17, 64]
  let calls = widths.map(n => "\"${fake.hex(\{n})}\"").join(", ")
  let drawn = one_response(
    "{ \"status\": 200, \"template\": true, \"json\": [\{calls}] }",
    fault="{ \"seed\": 42 }",
  ).body("/")
  guard @json.parse(drawn) is Array(digits) else { fail("not an array") }
  inspect(
    widths
    .mapi((i, n) => {
      guard digits[i] is String(s) else {
        return "fake.hex(\{n}): not a string"
      }
      let lower_hex = s.iter().all(c => c is ('0'..<='9' | 'a'..<='f'))
      "fake.hex(\{n}): length \{s.length()}, all lower-case hex digits: \{lower_hex}"
    })
    .join("\n"),
    content=(
      #|fake.hex(1): length 1, all lower-case hex digits: true
      #|fake.hex(15): length 15, all lower-case hex digits: true
      #|fake.hex(16): length 16, all lower-case hex digits: true
      #|fake.hex(17): length 17, all lower-case hex digits: true
      #|fake.hex(64): length 64, all lower-case hex digits: true
    ),
  )
  // template-helpers.md, Fake data: fake.decimal(min, max, places) gives "A
  // number from `min` to `max` in steps of 10^-places, ..., written with
  // exactly `places` decimals". The same document writes a zero with no
  // minus: toFixed writes its numbers "as `fake.decimal` writes its
  // numbers", and writes `toFixed(-0.001, 2)` as `0.00` (Arithmetic). So
  // fake.decimal(0, 0, 1) is 0.0, and every draw of fake.decimal(-1, 0, 1)
  // is one of the eleven steps from -1.0 to 0.0; 1000 draws show each of
  // them. (#509)
  // The row says that each step is equally likely, and how zero is
  // written, since the maintainer chose its words on 2026-12-17 (#332): "A
  // number from `min` to `max` in steps of 10^-places, each equally likely,
  // written with exactly `places` decimals, such as `104.30`; zero is
  // written without a minus, so `fake.decimal(0, 0, 2)` is `0.00`."
  let steps = [
    "-1.0", "-0.9", "-0.8", "-0.7", "-0.6", "-0.5", "-0.4", "-0.3", "-0.2", "-0.1",
    "0.0",
  ]
  let zero = one_response(
    "{ \"status\": 200, \"template\": true, \"json\": \"${fake.decimal(0, 0, 1)}\" }",
    fault="{ \"seed\": 42 }",
  ).body("/")
  let draws = one_response(
    "{ \"status\": 200, \"template\": true, \"json\": { \"$each\": \"range(1, 1000)\", \"as\": \"i\", \"do\": \"${fake.decimal(-1, 0, 1)}\" } }",
    fault="{ \"seed\": 42 }",
  ).body("/")
  // The body is a JSON array of numbers, so its texts lie between its
  // brackets and commas.
  let texts : Set[String] = Set([])
  for text in draws[1:draws.length() - 1].split(",") {
    texts.insert(text.to_owned())
  }
  let others = texts.iter().filter(text => !steps.contains(text)).collect()
  inspect(
    [
      "fake.decimal(0, 0, 1): \{zero}",
      "steps drawn: \{steps.filter(step => texts.contains(step)).join(" ")}",
      "other texts: \{if others.is_empty() { "none" } else { others.join(" ") }}",
    ].join("\n"),
    content=(
      #|fake.decimal(0, 0, 1): 0.0
      #|steps drawn: -1.0 -0.9 -0.8 -0.7 -0.6 -0.5 -0.4 -0.3 -0.2 -0.1 0.0
      #|other texts: none
    ),
  )
  // template-helpers.md, Fake data: fake.words(n), "`n` from 1 to 100",
  // gives "One word, or `n` words separated by spaces, from a built-in list
  // of 256 lower-case English words". 1 and 100 are its ends.
  let counts = [1, 100]
  let calls = counts.map(n => "\"${fake.words(\{n})}\"").join(", ")
  let drawn = one_response(
    "{ \"status\": 200, \"template\": true, \"json\": [\{calls}] }",
    fault="{ \"seed\": 42 }",
  ).body("/")
  guard @json.parse(drawn) is Array(texts) else { fail("not an array") }
  inspect(
    counts
    .mapi((i, n) => {
      guard texts[i] is String(s) else {
        return "fake.words(\{n}): not a string"
      }
      let words = s.split(" ").collect()
      let lower_case = words
        .iter()
        .all(word => !word.is_empty() && word.iter().all(c => c is ('a'..<='z')))
      "fake.words(\{n}): words \{words.length()}, all of lower-case letters: \{lower_case}"
    })
    .join("\n"),
    content=(
      #|fake.words(1): words 1, all of lower-case letters: true
      #|fake.words(100): words 100, all of lower-case letters: true
    ),
  )
  // template-helpers.md, Fake data: fake.decimal(min, max, places), of
  // "integer literals from -10^9 to 10^9", gives "A number from `min` to
  // `max` in steps of 10^-places, each equally likely, written with exactly
  // `places` decimals". With `min` equal to `max` there is one step, so
  // each end of the range gives itself. The places are the ends of "`places`
  // from 1 to 6".
  inspect(
    json_body(
      "[\"${fake.decimal(1000000000, 1000000000, 6)}\", \"${fake.decimal(-1000000000, -1000000000, 1)}\"]",
    ),
    content="[1000000000.000000,-1000000000.0]",
  )
  // template-helpers.md, Fake data: fake.pick takes "1 to 100 literals"
  // and gives "One of them, with its type". Of a single literal, the
  // fewest it takes, it gives that one.
  inspect(
    json_body("\"${fake.pick('a')}\""),
    content=(
      #|"a"
    ),
  )
}

///|
test "a template draws from its own generator: the Stub's source still advances once per matched request, so its Fault decisions do not change" {
  let with_template = harness([
    faults_file([
      (
        #|{ "id": "seeded", "mock": "m", "request": { "path": "/seeded" },
        #|  "response": { "status": 200, "template": true,
        #|    "body": "${fake.uuid()} ${fake.words(100)} ${fake.hex(64)}" },
        #|  "fault": { "delay": { "uniform": { "min": 1, "max": 1000 }, "probability": 0.5 },
        #|    "connection": { "kind": "close", "probability": 0.5 }, "seed": 42 } }
      ),
    ]),
  ])
  // The decisions of seed 42 from its first request on, as a Stub without
  // a template gets them (faults_test.mbt).
  inspect(
    decisions(with_template, "/seeded", 8).join("\n"),
    content=(
      #|delay 0, Close
      #|delay 0
      #|delay 395
      #|delay 572
      #|delay 818
      #|delay 0, Close
      #|delay 594, Close
      #|delay 0
    ),
  )
}

///|
test "every matched request takes exactly one output from the process generator, with or without Faults or a template" {
  let file = faults_file([
    coin_flips("/flips"),
    (
      #|{ "id": "plain", "mock": "m", "request": { "path": "/plain" },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "templated", "mock": "m", "request": { "path": "/templated" },
      #|  "response": { "status": 200, "template": true, "body": "${fake.words(50)}" } }
    ),
  ])
  let alone = decisions(harness([file]), "/flips", 6)
  // A request that matches nothing takes no output; a matched one takes
  // one, however many values its template draws.
  let mixed = harness([file])
  let interleaved = [decision(mixed.send("GET", "/flips"))]
  for other in ["/nothing", "/plain", "/templated"] {
    ignore(mixed.send("GET", other))
    interleaved.push(decision(mixed.send("GET", "/flips")))
  }
  inspect(
    "alone: \{alone.join(" | ")}\ninterleaved: \{interleaved.join(" | ")}",
    content=(
      #|alone: delay 913, Close | delay 0 | delay 75 | delay 0 | delay 542 | delay 348, Close
      #|interleaved: delay 913, Close | delay 0 | delay 0 | delay 348, Close
    ),
  )
  inspect(
    interleaved == [alone[0], alone[1], alone[3], alone[5]],
    content="true",
  )
}

///|
test "fake.int and fake.bool draw each value about equally often" {
  let h = one_response(
    (
      #|{ "status": 200, "template": true,
      #|  "json": { "$each": "range(1, 1000)", "as": "i",
      #|    "do": ["${fake.int(1, 4)}", "${fake.bool()}"] } }
    ),
  )
  let counts = Map([])
  for _ in 0..<4 {
    guard @json.parse(h.body("/")) is Array(draws) else { fail("not an array") }
    for draw in draws {
      guard draw is Array([n, b]) else { fail("not a pair") }
      for value in [n, b] {
        let key = value.stringify()
        counts[key] = counts.get(key).unwrap_or(0) + 1
      }
    }
  }
  let shares = counts
    .to_array()
    .map(entry => {
      let p = if entry.0 is ("true" | "false") { 0.5 } else { 0.25 }
      "\{entry.0}: \{plausible(entry.1, 4000, p)}"
    })
  shares.sort()
  inspect(
    shares.join("\n"),
    content=(
      #|1: true
      #|2: true
      #|3: true
      #|4: true
      #|true: true
      #|false: true
    ),
  )
}

///|
/// The body of a templated text body `body`, sent with the Content-Type
/// `content_type`, for `GET target` with the request body `request_body`.
fn escaped(
  content_type : String?,
  body : String,
  target : String,
  request_body~ : String = "",
) -> String {
  let headers = match content_type {
    Some(value) => "\"headers\": { \"Content-Type\": \"\{value}\" }, "
    None => ""
  }
  one_response(
    "{ \"status\": 200, \"template\": true, \{headers}\"body\": \{Json::string(body).stringify()} }",
  ).body(target, body=request_body)
}

///|
test "a text body escapes inserted values by the media type of its Content-Type; raw(x) is never escaped, and json(x) writes JSON" {
  let n = "?n=%3Ca%20href%3D%27x%27%3E%26%22%5C%0A"
  let json = "{\"name\": \"${query.n}\", \"raw\": \"${raw(query.n)}\", \"json\": ${json(query.n)}, \"body\": ${json(body)}}"
  let markup = "<p title=\"${query.n}\">${raw(query.n)} ${json(query.n)}</p>"
  let request_body = "{\"a\": [1.50, \"<\\\"\"]}"
  inspect(
    [
      escaped(Some("application/json"), json, n, request_body~),
      escaped(
        Some("application/problem+json; charset=utf-8"),
        json,
        n,
        request_body~,
      ),
      escaped(Some("TEXT/HTML; charset=UTF-8"), markup, n),
      escaped(Some("application/xml"), markup, n),
      escaped(Some("text/xml"), markup, n),
      escaped(Some("image/svg+xml"), markup, n),
      escaped(Some("text/plain"), markup, n),
      escaped(Some("application/jsonp"), markup, n),
      escaped(None, markup, n),
    ].join("\n---\n"),
    content=(
      #|{"name": "<a href='x'>&\"\\\n", "raw": "<a href='x'>&"\
      #|", "json": "<a href='x'>&\"\\\n", "body": {"a":[1.5,"<\""]}}
      #|---
      #|{"name": "<a href='x'>&\"\\\n", "raw": "<a href='x'>&"\
      #|", "json": "<a href='x'>&\"\\\n", "body": {"a":[1.5,"<\""]}}
      #|---
      #|<p title="&lt;a href=&#39;x&#39;&gt;&amp;&quot;\
      #|"><a href='x'>&"\
      #| &quot;&lt;a href=&#39;x&#39;&gt;&amp;\&quot;\\\n&quot;</p>
      #|---
      #|<p title="&lt;a href=&#39;x&#39;&gt;&amp;&quot;\
      #|"><a href='x'>&"\
      #| &quot;&lt;a href=&#39;x&#39;&gt;&amp;\&quot;\\\n&quot;</p>
      #|---
      #|<p title="&lt;a href=&#39;x&#39;&gt;&amp;&quot;\
      #|"><a href='x'>&"\
      #| &quot;&lt;a href=&#39;x&#39;&gt;&amp;\&quot;\\\n&quot;</p>
      #|---
      #|<p title="&lt;a href=&#39;x&#39;&gt;&amp;&quot;\
      #|"><a href='x'>&"\
      #| &quot;&lt;a href=&#39;x&#39;&gt;&amp;\&quot;\\\n&quot;</p>
      #|---
      #|<p title="<a href='x'>&"\
      #|"><a href='x'>&"\
      #| "<a href='x'>&\"\\\n"</p>
      #|---
      #|<p title="<a href='x'>&"\
      #|"><a href='x'>&"\
      #| "<a href='x'>&\"\\\n"</p>
      #|---
      #|<p title="<a href='x'>&"\
      #|"><a href='x'>&"\
      #| "<a href='x'>&\"\\\n"</p>
    ),
  )
  // An object or an array inserted into a text body is a render error
  // whatever the body's escaping (templates.md, Escaping and line breaks:
  // "an object or an array needs `json(x)`"), and its words, as the code
  // has them for every text template, are those that the maintainer
  // confirmed on 2026-12-17 (#332): in a body escaped as JSON and in one
  // escaped as markup, the message ends `write it with json(…)`.
  inspect(
    [
      escaped(Some("application/json"), "${body.a}", "/", request_body~),
      escaped(Some("text/html"), "${body.a}", "/", request_body~),
    ].join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"s","at":"/response/body","message":"an object or an array cannot be written as text; write it with json(…)"}
      #|500 {"error":"template failed","stub":"s","at":"/response/body","message":"an object or an array cannot be written as text; write it with json(…)"}
    ),
  )
}

///|
test "in text, numbers are written in their shortest form, and true, false and null as words; an integer beyond 2^53 keeps its digits" {
  let body = "[1.50, 1e3, 2.0, -0, 0.1, 1e21, 12345678901234567890, true, false, null, \"s\"]"
  let text = Array::makei(11, i => "${body[\{i}]}").join(" ")
  inspect(
    escaped(None, text, "/", request_body=body),
    content="1.5 1000 2 0 0.1 1e+21 12345678901234567890 true false null s",
  )
  inspect(
    json_body(
      "{ \"from the request\": \"${body}\", \"static\": [9.90, 1e3, 12345678901234567890] }",
      body~,
    ),
    content=(
      #|{"from the request":[1.5,1000,2,0,0.1,1e+21,12345678901234567890,true,false,null,"s"],"static":[9.9,1000,12345678901234567890]}
    ),
  )
}

///|
test "a templated header value never puts a line break into the head: every control character but tab becomes a space" {
  let h = one_response(
    (
      #|{ "status": 200, "template": true,
      #|  "headers": { "X-Echo": "<${query.v}>", "Content-Type": "text/plain" },
      #|  "body": "${query.v}" }
    ),
  )
  inspect(
    response(
      h.send("GET", "/?v=a%0D%0ASet-Cookie:%20x%09tab%00nul%7Fdel", headers=[
        ("Host", "m.example"),
      ]),
    )
    .replace_all(old="\u{7f}", new="<DEL>")
    .escape(),
    content=(
      #|"200\nX-Echo: <a  Set-Cookie: x\ttab nul del>\nContent-Type: text/plain\na\r\nSet-Cookie: x\ttab\u{00}nul<DEL>del"
    ),
  )
}

///|
test "each value of a header given an array renders on its own, as one field, in order; a render error names the value" {
  let h = one_response(
    (
      #|{ "status": 200, "template": true,
      #|  "headers": { "Set-Cookie": ["session=${query.s}; Path=/", "theme=${query.t ?? 'light'}"] } }
    ),
  )
  inspect(
    response(h.send("GET", "/?s=a%0D%0Ab", headers=[("Host", "m.example")])) +
    "---\n" +
    h.body("/"),
    content=(
      #|200
      #|Set-Cookie: session=a  b; Path=/
      #|Set-Cookie: theme=light
      #|---
      #|500 {"error":"template failed","stub":"s","at":"/response/headers/Set-Cookie/0","message":"query.s is missing"}
    ),
  )
}

///|
test "a templated event's data may give several lines, and every control character of its id and event becomes a space" {
  let h = one_response(
    (
      #|{ "status": 200, "template": true, "events": [
      #|  { "delay": 5, "event": "${query.v}", "id": "${query.v}", "data": "${query.v}" } ] }
    ),
  )
  inspect(
    h.body("/?v=a%0Ab%0D%0Ac%09d%00e"),
    content=(
      #|after 5 ms: event "a b  c d e", id "a b  c d e", data "a\nb\r\nc\td\u{00}e"
    ),
  )
}

///|
test "a missing value is a render error unless ?? gives a fallback; in $if it is false, and a loop over an absent query parameter runs zero times" {
  let cases = [
    ("{ \"body\": \"${query.x}\" }", "/"),
    ("{ \"body\": \"${query.x ?? 'fallback'} ${body.note ?? null}\" }", "/"),
    ("{ \"headers\": { \"X-A\": \"${header.x-a}\" } }", "/"),
    ("{ \"json\": { \"a\": [\"${path[3]}\"] } }", "/a/b"),
    (
      "{ \"json\": { \"$each\": \"body.items\", \"as\": \"i\", \"do\": 1 } }", "/",
    ),
    (
      "{ \"json\": { \"$each\": \"body.items ?? range(1, 2)\", \"as\": \"i\", \"do\": \"${i}\" } }",
      "/",
    ),
    ("{ \"json\": { \"$each\": \"query.x\", \"as\": \"i\", \"do\": 1 } }", "/"),
    (
      "{ \"json\": { \"$if\": \"body.missing.deeper\", \"then\": 1, \"else\": 2 } }",
      "/",
    ),
    ("{ \"json\": \"${number(query.n) ?? 0}\" }", "/"),
    (
      "{ \"json\": { \"$each\": \"range(1, number(query.n))\", \"as\": \"i\", \"do\": 1 } }",
      "/",
    ),
    (
      "{ \"events\": [{ \"data\": \"ok\" }, { \"id\": \"${query.id}\", \"data\": \"x\" }] }",
      "/",
    ),
  ]
  inspect(
    cases
    .map(c => {
      one_response("{ \"status\": 200, \"template\": true, \{c.0[1:]}").body(
        c.1,
      )
    })
    .join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"s","at":"/response/body","message":"query.x is missing"}
      #|fallback null
      #|500 {"error":"template failed","stub":"s","at":"/response/headers/X-A","message":"header.x-a is missing"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json/a/0","message":"path[3] is missing"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json/$each","message":"body.items is missing"}
      #|[1,2]
      #|[]
      #|2
      #|0
      #|500 {"error":"template failed","stub":"s","at":"/response/json/$each","message":"query.n is missing"}
      #|500 {"error":"template failed","stub":"s","at":"/response/events/1/id","message":"query.id is missing"}
    ),
  )
}

///|
test "type errors are render errors: a loop over what is not an array, number() of text that is not a number, raw() of an object, a range bound that is not an integer" {
  let cases = [
    ("{ \"json\": { \"$each\": \"body.n\", \"as\": \"i\", \"do\": 1 } }", "/"),
    ("{ \"json\": { \"$each\": \"path\", \"as\": \"i\", \"do\": 1 } }", "/"),
    ("{ \"json\": \"${number(query.n)}\" }", "/?n=abc"),
    ("{ \"json\": \"${number(query.n)}\" }", "/?n=%201"),
    ("{ \"json\": \"${number(body)}\" }", "/"),
    ("{ \"body\": \"${raw(body)}\" }", "/"),
    ("{ \"json\": \"x${body}\" }", "/"),
    (
      "{ \"json\": { \"$each\": \"range(number(query.n), 3)\", \"as\": \"i\", \"do\": 1 } }",
      "/?n=1.5",
    ),
    (
      "{ \"json\": { \"$each\": \"range(number(query.n), 3)\", \"as\": \"i\", \"do\": 1 } }",
      "/?n=-9007199254740992",
    ),
    ("{ \"body\": \"${now(-9007199254740)}\" }", "/"),
  ]
  inspect(
    cases
    .map(c => {
      one_response("{ \"status\": 200, \"template\": true, \{c.0[1:]}").body(
        c.1,
        body="{\"n\": 1}",
      )
    })
    .join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"s","at":"/response/json/$each","message":"$each walks an array, not a number"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json/$each","message":"$each walks an array, not a string"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json","message":"number(): \"abc\" is not a JSON number"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json","message":"number(): \" 1\" is not a JSON number"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json","message":"number() takes a string or a number, not an object"}
      #|500 {"error":"template failed","stub":"s","at":"/response/body","message":"raw() takes a string, a number, true, false or null, not an object or an array"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json","message":"an object or an array cannot be written as text; give the value alone in its string to keep it"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json/$each","message":"range() takes integers from -9007199254740991 to 9007199254740991, not 1.5"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json/$each","message":"range() takes integers from -9007199254740991 to 9007199254740991, not -9007199254740992"}
      #|500 {"error":"template failed","stub":"s","at":"/response/body","message":"now(): the time is outside the years 0 to 9999"}
    ),
  )
  // A boolean and a null, which are present and no arrays, in a loop, and
  // a boolean in number(). templates.md, Missing values and render errors:
  // "Type errors are errors as well: a loop over what is not an array,
  // ..., a helper argument of the wrong kind", and the 500's form,
  // `{"error":"template failed","stub":"<id>","at":"<JSON Pointer within
  // the Stub>","message":"<what>"}`. template-helpers.md, Conversions:
  // `number(x)` takes "a string or a number".
  // No document gives the words of `$each walks an array, not <kind>` and
  // `number() takes a string or a number, not <kind>`, here as in the
  // lines above: they are the code's, which the maintainer confirmed for
  // the three lines below as the code has them on 2026-12-24 (#332).
  let kinds = [
    "{ \"$each\": \"body.flag\", \"as\": \"i\", \"do\": 1 }", "{ \"$each\": \"body.none\", \"as\": \"i\", \"do\": 1 }",
    "\"${number(body.flag)}\"",
  ]
  inspect(
    kinds
    .map(json => json_body(json, body="{\"flag\": true, \"none\": null}"))
    .join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"s","at":"/response/json/$each","message":"$each walks an array, not a boolean"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json/$each","message":"$each walks an array, not null"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json","message":"number() takes a string or a number, not a boolean"}
    ),
  )
}

///|
/// The first 200 characters of `s`.
fn at_most_200(s : String) -> String {
  if s.length() > 200 {
    s[:200].to_owned()
  } else {
    s
  }
}

///|
test "bounds from the request are checked when rendering:range gives at most 1000 values, a response runs at most 10000 loop iterations, and a body or the events take at most 1 MiB" {
  let loops = one_response(
    (
      #|{ "status": 200, "template": true,
      #|  "json": { "$each": "range(1, number(query.outer))", "as": "i",
      #|    "do": { "$each": "range(1, number(query.inner))", "as": "j", "do": 0 } } }
    ),
  )
  let size = (target : String) => {
    let body = loops.body(target)
    if body.has_prefix("500") {
      body
    } else {
      "\{body.length()} characters"
    }
  }
  let kib = "x".repeat(1100)
  let big = "x".repeat(1024 * 1024)
  inspect(
    [
      size("/?outer=1000&inner=1"),
      size("/?outer=1001&inner=1"),
      size("/?outer=100&inner=99"),
      size("/?outer=100&inner=100"),
      one_response(
        (
          #|{ "status": 200, "template": true,
          #|  "json": { "$each": "range(1, 1000)", "as": "i", "do": "${bodyText}" } }
        ),
      ).body("/", body=kib)
      |> at_most_200,
      one_response(
        (
          #|{ "status": 200, "template": true, "body": "${bodyText}${bodyText}" }
        ),
      ).body("/", body=big)
      |> at_most_200,
      one_response(
        (
          #|{ "status": 200, "template": true,
          #|  "events": [{ "data": "${bodyText}" }, { "id": "${bodyText}", "data": "x" }] }
        ),
      ).body("/", body=big)
      |> at_most_200,
    ].join("\n"),
    content=(
      #|4001 characters
      #|500 {"error":"template failed","stub":"s","at":"/response/json/$each","message":"range(1, 1001) gives 1001 values; range gives at most 1000"}
      #|20001 characters
      #|500 {"error":"template failed","stub":"s","at":"/response/json/do/$each","message":"the loops of one response run at most 10000 iterations"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json/do","message":"the rendered body or events take more than 1 MiB"}
      #|500 {"error":"template failed","stub":"s","at":"/response/body","message":"the rendered body or events take more than 1 MiB"}
      #|500 {"error":"template failed","stub":"s","at":"/response/events/1/id","message":"the rendered body or events take more than 1 MiB"}
    ),
  )
  // templates.md, Missing values and render errors: "a rendered body, or
  // all the events of a response together, takes at most 1 MiB". Two
  // events whose `json` is the request's text as one string take its
  // length and two quotes each (RFC 8259, section 7: `string =
  // quotation-mark *char quotation-mark`, and `x` is among the characters
  // `unescaped`; templates.md writes request text as it is, as in
  // `{"id":"42","lang":"ja","requestId":"req-7"}`): for 500,000 x,
  // 1,000,004 bytes together, within 1 MiB
  // (1,048,576 bytes); for 600,000 x, 1,200,004, past it, though each
  // event alone is within it, at the second event's `json`. (#513)
  // The 500's message, `the rendered body or events take more than 1 MiB`,
  // as in the first inspect, has the code's words, which the maintainer
  // confirmed as the code has them on 2026-12-17 (#332).
  let events = one_response(
    (
      #|{ "status": 200, "template": true,
      #|  "events": [{ "json": "${bodyText}" }, { "json": "${bodyText}" }] }
    ),
  )
  let outcome = (text : String) => {
    let body = events.body("/", body=text)
    if body.has_prefix("500") {
      body
    } else {
      "\{body.split("\n").count()} events"
    }
  }
  inspect(
    [outcome("x".repeat(500_000)), outcome("x".repeat(600_000))].join("\n"),
    content=(
      #|2 events
      #|500 {"error":"template failed","stub":"s","at":"/response/events/1/json","message":"the rendered body or events take more than 1 MiB"}
    ),
  )
  // The same sentence, for a `json` that ends in static text after its last
  // insert: that text counts too. The compact JSON of { a: the request's
  // text, pad: ten x } takes 27 bytes beside the text: `{"a":"` is 6,
  // `","pad":"` 9, the pad 10 and `"}` 2. So a text of 1,048,549 bytes
  // gives a body of 1 MiB, 1,048,576 bytes, one of 1,048,550 bytes one
  // byte more, and one of 1,048,569 bytes 20 more. The three texts are
  // those of the bug #540; the maintainer decided its fix on 2026-12-24
  // (#332): the total is checked once more at the end, at the template's own
  // JSON Pointer.
  let padded = one_response(
    (
      #|{ "status": 200, "template": true,
      #|  "json": { "a": "${bodyText}", "pad": "xxxxxxxxxx" } }
    ),
  )
  let taken = (bytes : Int32) => {
    let body = padded.body("/", body="a".repeat(bytes))
    if body.has_prefix("500") {
      body
    } else {
      "\{@utf8.encode(body).length()} bytes"
    }
  }
  inspect(
    [taken(1_048_549), taken(1_048_550), taken(1_048_569)].join("\n"),
    content=(
      #|1048576 bytes
      #|500 {"error":"template failed","stub":"s","at":"/response/json","message":"the rendered body or events take more than 1 MiB"}
      #|500 {"error":"template failed","stub":"s","at":"/response/json","message":"the rendered body or events take more than 1 MiB"}
    ),
  )
}

///|
test "with a render error, a delay Fault still applies first and a connection Fault still replaces the 500; a stream gets the 500 and no events" {
  let delayed = one_response(
    "{ \"status\": 200, \"template\": true, \"body\": \"${query.x}\" }",
    fault="{ \"delay\": { \"fixed\": 250 }, \"connection\": { \"kind\": \"partial\" } }",
  )
  let plan = delayed.send("GET", "/", headers=[("Host", "m.example")]).plan
  inspect(
    "\{plan.status} after \{plan.delay_ms} ms, \{@debug.to_string(plan.fault)}",
    content="500 after 250 ms, Some(Partial)",
  )
  let stream = one_response(
    (
      #|{ "status": 200, "template": true, "headers": { "X-A": "a" },
      #|  "events": [{ "data": "first" }, { "delay": 100, "data": "${query.x}" }] }
    ),
  )
  inspect(
    response(stream.send("GET", "/", headers=[("Host", "m.example")])),
    content=(
      #|500
      #|Content-Type: application/json
      #|{"error":"template failed","stub":"s","at":"/response/events/1/data","message":"query.x is missing"}
    ),
  )
}
