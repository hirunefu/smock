// Tests of the template package through its public interface: parsing,
// rendering for a request, escaping and writing JSON. They run on native
// and on wasm-gc, and give the same output on both.

///|
/// A request for `/users/42?lang=ja&tag=a&tag=b`, with a JSON body.
let request : @template.Input = {
  meth: "POST",
  host: None,
  path: "/users/42",
  query: [("lang", "ja"), ("tag", "a"), ("tag", "b")],
  headers: [("X-Request-Id", "req-7"), ("Content-Type", "application/json")],
  body: b"{\"name\":\"<Ada>\",\"items\":[{\"qty\":2},{\"qty\":0}],\"price\":9.90}",
}

///|
/// 2026-10-13T09:00:00Z, in milliseconds since the Unix epoch.
let nine : Int64 = 1_791_882_000_000L

///|
test "a text template inserts request values, escaped as its kind says" {
  let render = (source : String, kind : @template.TextKind) => {
    match @template.Text::parse(source, pointer="/response/body", kind~) {
      Ok(text) =>
        text.render(
          @template.Context::new(
            request,
            now=nine,
            rand=@template.helper_generator(1),
          ),
        ) catch {
          RenderError(at~, message~) => "error at \{at}: \{message}"
        }
      Err(problem) => "problem at \{problem.pointer}: \{problem.message}"
    }
  }
  inspect(
    [
      render("${method} ${path[1]} ${query.lang} ${body.name}", Body(Plain)),
      render(
        "{\"name\": \"${body.name}\", \"raw\": ${json(body.items)}}",
        Body(JsonString),
      ),
      render("<b>${body.name}</b>${raw(body.name)}", Body(Markup)),
      render("${body.price} $${literal} ${now(1)}", HeaderValue),
      render("${query.missing}", Body(Plain)),
      render("${query.}", Body(Plain)),
    ].join("\n"),
    content=(
      #|POST 42 ja <Ada>
      #|{"name": "<Ada>", "raw": [{"qty":2},{"qty":0}]}
      #|<b>&lt;Ada&gt;</b><Ada>
      #|9.9 ${literal} 2026-10-13T09:00:01.000Z
      #|error at /response/body: query.missing is missing
      #|problem at /response/body: template: column 9: expected a name after .
    ),
  )
}

///|
test "a structured template keeps the types of single values, loops and branches, and draws the same fake data from the same seed on every target" {
  let template = @json.parse(
    (
      #|{ "id": "${path[1]}", "items": "${body.items}",
      #|  "tags": { "$each": "query.tag", "as": "t", "do": "${loop.index}=${t}" },
      #|  "lines": { "$each": "body.items", "as": "item",
      #|    "do": { "$if": "item.qty == 0", "then": "none", "else": "${item.qty}" } },
      #|  "id2": "${fake.uuid()}", "pick": "${fake.pick(1, 'two', null)}",
      #|  "price": "${fake.decimal(1, 2, 3)}", "who": "${fake.email()}" }
    ),
  )
  guard @template.Structured::parse(template, pointer="/response/json")
    is Ok(structured) else {
    fail("the template does not parse")
  }
  let render = (draw : UInt64) => {
    @utf8.decode(
      structured.render(
        @template.Context::new(
          request,
          now=nine,
          rand=@template.helper_generator(draw),
        ),
      ),
    )
  }
  inspect(
    render(42),
    content=(
      #|{"id":"42","items":[{"qty":2},{"qty":0}],"tags":["0=a","1=b"],"lines":[2,"none"],"id2":"a4ebd216-188f-4ed5-8e96-bd47b1192b9b","pick":"two","price":1.320,"who":"abigail.reed85@example.com"}
    ),
  )
  inspect(render(42) == render(42), content="true")
  inspect(render(42) != render(43), content="true")
}

///|
test "a loop variable cannot be named true, false or null, which an expression reads as literals; the literals work inside a loop, and a name may start with one" {
  // templates.md, Structured templates: "The name in `as` cannot be ...
  // `true`, `false` or `null`, which are literals." No document states the
  // words of the message. (#553)
  let each = (name : String, body : String) => {
    rendered_json(
      "{ \"$each\": \"range(1, 2)\", \"as\": \"\{name}\", \"do\": \{body} }",
    )
  }
  inspect(
    [
      each("true", "\"${true}\""),
      each("false", "\"${loop.index}\""),
      each("n", "{ \"$each\": \"range(1, 2)\", \"as\": \"null\", \"do\": 1 }"),
      each(
        "n", "[true, \"${false}\", \"${query.missing ?? null}\", { \"$if\": \"n != true\", \"then\": \"${n}\" }]",
      ),
      each("true-1", "\"${true-1}\""),
      each("nullable", "\"${nullable}\""),
      each("False", "\"${False}\""),
    ].join("\n"),
    content=(
      #|problem at /response/json/as: template: "true" cannot be a loop variable: in an expression it is a literal
      #|problem at /response/json/as: template: "false" cannot be a loop variable: in an expression it is a literal
      #|problem at /response/json/do/as: template: "null" cannot be a loop variable: in an expression it is a literal
      #|[[true,false,null,1],[true,false,null,2]]
      #|[1,2]
      #|[1,2]
      #|[1,2]
    ),
  )
}

///|
test "a value as written parses nothing: what looks like a template is its text, and it renders to itself" {
  let context = @template.Context::as_written()
  let text = (source : String) => {
    @template.Text::as_written(source, pointer="/response/body").render(context) catch {
      _ => "an error"
    }
  }
  let json = (source : Json) => {
    let json = @template.Structured::as_written(
      source,
      pointer="/response/json",
    )
    let rendered = @utf8.decode(json.render(context)) catch { _ => "an error" }
    "\{rendered}, the value itself \{json.written() == Some(source)}"
  }
  inspect(
    [
      text("${path} $${literal} ${"),
      json({ "$if": "${nothing}", "id": "${path}" }),
      json([{ "$each": 1 }]),
    ].join("\n"),
    content=(
      #|${path} $${literal} ${
      #|{"$if":"${nothing}","id":"${path}"}, the value itself true
      #|[{"$each":1}], the value itself true
    ),
  )
}

///|
test "the output of values as written has no bound, as a rendering for a request has" {
  let text = @template.Text::as_written(
    "a".repeat(@template.max_output + 1),
    pointer="/response/body",
  )
  let length = (context : @template.Context) => {
    text.render(context).length().to_string() catch {
      RenderError(at~, message~) => "error at \{at}: \{message}"
    }
  }
  inspect(length(@template.Context::as_written()), content="1048577")
  inspect(
    length(
      @template.Context::new(
        request,
        now=nine,
        rand=@template.helper_generator(1),
      ),
    ),
    content="error at /response/body: the rendered body or events take more than 1 MiB",
  )
}

///|
test "a parsed structured template is as written only when it is one value with nothing to render" {
  let written = (source : Json) => {
    match @template.Structured::parse(source, pointer="/response/json") {
      Ok(json) => json.written() is Some(_)
      Err(_) => abort("not a template")
    }
  }
  inspect(
    [written(1), written({ "id": 1 }), written("${path}")]
    .map(Bool::to_string)
    .join(" "),
    content="true false false",
  )
}

///|
test "structured templates are equal when they are written the same, for the same field" {
  // The doc comment of Structured's Eq: "Structured templates are equal
  // when they are written the same, for the same field." So the same
  // template for another field differs, and so does another template for
  // the same field. (#513)
  let parse = (source : String, pointer : String) => {
    let json = @json.parse(source) catch { _ => panic() }
    @template.Structured::parse(json, pointer~).unwrap()
  }
  let id = "{ \"id\": \"${path[1]}\" }"
  let template = parse(id, "/response/json")
  inspect(
    [
      template == parse(id, "/response/json"),
      template == parse(id, "/response/events/0/json"),
      template == parse("{ \"id\": \"${path[2]}\" }", "/response/json"),
    ]
    .map(equal => equal.to_string())
    .join(" "),
    content="true false false",
  )
}

///|
test "a structured template's Debug text shows the template as it is written" {
  // Source: the doc comment of `impl Debug for Structured`, "Shows the
  // template as it is written." No document of smock gives the text's
  // shape: it is core's rendering of `Repr::ctor` with the template, a JSON
  // value, as its one positional argument, `Structured(<the template>)`.
  // (#332)
  let json = @json.parse("{ \"id\": \"${path[1]}\" }")
  let template = @template.Structured::parse(json, pointer="/response/json").unwrap()
  debug_inspect(
    template,
    content=(
      #|Structured(Object({ "id": String("${path[1]}") }))
    ),
  )
}

///|
test "text templates are equal when they are written the same, for the same field and kind" {
  // The doc comment of Text's Eq: "Text templates are equal when they are
  // written the same, for the same field and kind." So the same template
  // for another field (a body file's, whose pointer is bodyFile's), another
  // template for the same field, and the same template of another kind
  // each differ. (#514)
  let parse = (source : String, pointer : String, kind : @template.TextKind) => {
    @template.Text::parse(source, pointer~, kind~).unwrap()
  }
  let hello = "Hello, ${query.lang}"
  let template = parse(hello, "/response/body", Body(Plain))
  inspect(
    [
      template == parse(hello, "/response/body", Body(Plain)),
      template == parse(hello, "/response/bodyFile", Body(Plain)),
      template == parse("Bye, ${query.lang}", "/response/body", Body(Plain)),
      template == parse(hello, "/response/body", Body(JsonString)),
    ]
    .map(equal => equal.to_string())
    .join(" "),
    content="true false false false",
  )
}

///|
test "a text template's Debug text shows the template as it is written" {
  // Source: the doc comment of `impl Debug for Text`, "Shows the template
  // as it is written." No document of smock gives the text's shape: it is
  // core's rendering of `Repr::ctor` with the template, a string, as its
  // one positional argument, `Text(<the template>)`. (#332)
  let template = @template.Text::parse(
    "Hello, ${query.lang}",
    pointer="/response/body",
    kind=Body(Plain),
  ).unwrap()
  debug_inspect(
    template,
    content=(
      #|Text("Hello, ${query.lang}")
    ),
  )
}

///|
test "the renderings for one request share its helper generator: each draws on from where the one before stopped, as one rendering of both would" {
  let parse = (source : String) => {
    @template.Text::parse(source, pointer="/response/body", kind=Body(Plain))
  }
  guard parse("${fake.int(1, 1000000)}") is Ok(one) &&
    parse("${fake.int(1, 1000000)} ${fake.int(1, 1000000)}") is Ok(both) else {
    fail("the templates do not parse")
  }
  let rand = @template.helper_generator(42)
  let first = one.render(@template.Context::new(request, now=nine, rand~))
  let second = one.render(@template.Context::new(request, now=nine, rand~))
  inspect(
    "\{first} \{second}",
    content=(
      #|352342 297692
    ),
  )
  inspect(
    both.render(
      @template.Context::new(
        request,
        now=nine,
        rand=@template.helper_generator(42),
      ),
    ),
    content=(
      #|352342 297692
    ),
  )
}

///|
test "escaping is chosen by the media type of the Content-Type, case-insensitively and without its parameters" {
  inspect(
    [
      None,
      Some("application/json"),
      Some("Application/JSON; charset=utf-8"),
      Some("application/vnd.api+json"),
      Some("text/html;charset=utf-8"),
      Some("text/xml"),
      Some("application/xml"),
      Some("image/svg+xml"),
      Some("text/plain"),
      Some("application/jsonl"),
      Some("json"),
    ]
    .map(content_type => @debug.to_string(@template.escaping_for(content_type)))
    .join(" "),
    content="Plain JsonString JsonString JsonString Markup Markup Markup Markup Plain Plain Plain",
  )
}

///|
test "compact JSON keeps member order and writes each number in its shortest form, or as it kept its text" {
  inspect(
    @template.compact_json(
      @json.parse(
        "{\"b\": [1.50, 1e3, -0, 0.1, 12345678901234567890, 1e400], \"a\": \"\\u0001\\\"\\n\"}",
      ),
    ),
    content=(
      #|{"b":[1.5,1000,0,0.1,12345678901234567890,1e400],"a":"\u0001\"\n"}
    ),
  )
}

///|
test "a number is written in its shortest form, or as the text it kept" {
  let text = (json : Json) => {
    match json {
      Number(n, repr~) => @template.number_text(n, repr)
      _ => "not a number"
    }
  }
  guard @json.parse("[1.50, 1e3, -0, 0.1, 12345678901234567890, 1e400]")
    is Array(numbers) else {
    fail("not an array")
  }
  inspect(
    numbers.map(text).join(" "),
    content="1.5 1000 0 0.1 12345678901234567890 1e400",
  )
  // A helper's output, such as `fake.decimal`, keeps its decimals.
  inspect(text(Json::number(1.5, repr="1.50")), content="1.50")
}

///|
test "indented JSON keeps member order, indents two spaces per level, and writes numbers and strings as compact JSON does" {
  let indented = (json : Json) => {
    @utf8.decode(@template.indented_json_bytes(json))
  }
  inspect(
    indented(
      @json.parse(
        "{\"big\": 12345678901234567890, \"float\": 1.50, \"text\": \"a\\\"b\\\\c\\n\\u0001é/\", \"empty\": {}, \"none\": [], \"list\": [1e3, [], {\"x\": null}, true, false, -0.25]}",
      ),
    ),
    content=(
      #|{
      #|  "big": 12345678901234567890,
      #|  "float": 1.5,
      #|  "text": "a\"b\\c\n\u0001é/",
      #|  "empty": {},
      #|  "none": [],
      #|  "list": [
      #|    1000,
      #|    [],
      #|    {
      #|      "x": null
      #|    },
      #|    true,
      #|    false,
      #|    -0.25
      #|  ]
      #|}
    ),
  )
  // A value that is not a collection, or an empty one, takes one line.
  inspect(
    [Json::number(0.1), Json::string("a\tb"), Json::object({}), Json::array([])]
    .map(indented)
    .join(" "),
    content="0.1 \"a\\tb\" {} []",
  )
}

///|
test "compact_length gives the length of a string as compact JSON writes it, quotes and escapes included, and stops past its limit" {
  for
    s in [
      "", "plain", "\"quoted\" \\ back", "\n\r\t\u{08}\u{0c}", "\u{01}\u{1f}", "é",
      "日本", "😀", "\u{7f}\u{2028}",
    ] {
    let bytes = @template.compact_json_bytes(Json::string(s))
      .length()
      .to_int64()
    assert_eq(@template.compact_length(Json::string(s), limit=1000), bytes)
  }
  let long = "a".repeat(100)
  assert_true(@template.compact_length(Json::string(long), limit=10) > 10)
  assert_true(@template.compact_length(Json::string(long), limit=10) < 102)
}

///|
/// The last field starts with `=`. The first `=` of a part separates the
/// name from the value (docs/definition-files/templates.md, Inserting
/// values, and the cookie rules of docs/definition-files/matching.md), so
/// its first part is the cookie with the empty name and the value `x`,
/// which `cookie['']` reads. RFC 6265's grammar has no empty cookie name,
/// so the documents are the source here. The field after it is one as RFC
/// 6265 (section 4.2.1) has a user agent send it, its pairs joined by
/// `; `, and its first value empty (`cookie-value = *cookie-octet`), so
/// `blank` is the empty string, up to the `;` that ends its part, and `z`
/// is the next part's value.
test "cookie.NAME is the first value of the cookie, read from every Cookie field as sent, and missing when absent" {
  let input : @template.Input = {
    ..request,
    headers: [
      ("Cookie", "theme=dark; session=\"s1\";flag; a=b=c ;empty="),
      ("X-Cookie", "other=1"),
      ("cookie", " \ttheme=light\t; pct=a%20b"),
      ("Cookie", "=x; a=1"),
      ("Cookie", "blank=; z=1"),
    ],
  }
  let render = (source : String) => {
    match
      @template.Text::parse(source, pointer="/response/body", kind=Body(Plain)) {
      Ok(text) =>
        text.render(
          @template.Context::new(
            input,
            now=nine,
            rand=@template.helper_generator(1),
          ),
        ) catch {
          RenderError(at~, message~) => "error at \{at}: \{message}"
        }
      Err(problem) => "problem at \{problem.pointer}: \{problem.message}"
    }
  }
  inspect(
    [
      render(
        "${cookie.theme} ${cookie.session} ${cookie.a} [${cookie.empty}] ${cookie.pct} ${cookie['pct']}",
      ),
      render(
        "${cookie.flag ?? 'no flag'}, ${cookie.Theme ?? 'no Theme'}, ${cookie.other ?? 'no other'}",
      ),
      render("${cookie.none}"),
      render("[${cookie[''] ?? 'no empty name'}]"),
      render("[${cookie.blank}] ${cookie.z}"),
    ].join("\n"),
    content=(
      #|dark "s1" b=c [] a%20b a%20b
      #|no flag, no Theme, no other
      #|error at /response/body: cookie.none is missing
      #|[x]
      #|[] 1
    ),
  )
}

///|
test "$each over cookie.NAME walks every value of the cookie in order, from every Cookie field, and none when it is absent" {
  let input : @template.Input = {
    ..request,
    headers: [
      ("Cookie", "theme=dark; session=\"s1\"; theme=dim"),
      ("Cookie", "theme=light"),
    ],
  }
  let template = @json.parse(
    (
      #|{ "session": "${cookie.session ?? null}",
      #|  "themes": { "$each": "cookie.theme", "as": "t", "do": "${loop.index}=${t}" },
      #|  "none": { "$each": "cookie.none", "as": "t", "do": "${t}" },
      #|  "fallback": { "$each": "cookie.none ?? cookie.session", "as": "s", "do": "${s}" } }
    ),
  )
  guard @template.Structured::parse(template, pointer="/response/json")
    is Ok(structured) else {
    fail("the template does not parse")
  }
  inspect(
    @utf8.decode(
      structured.render(
        @template.Context::new(
          input,
          now=nine,
          rand=@template.helper_generator(1),
        ),
      ),
    ),
    content=(
      #|{"session":"\"s1\"","themes":["0=dark","1=dim","2=light"],"none":[],"fallback":[]}
    ),
  )
}

///|
test "host is the Host as the client sent it, in text and in json, and missing without one, so ?? applies; it has no parts to name, and cannot be a loop variable" {
  let sent : @template.Input = {
    ..request,
    host: Some("Api.Example.com:8080"),
  }
  // The `host` field is another value: `host` never reads it.
  let without : @template.Input = {
    ..request,
    headers: [("Host", "field.example.com")],
  }
  let json =
    #|{ "host": "${host ?? null}", "url": "https://${host ?? 'none'}/",
    #|  "same": { "$if": "host == 'Api.Example.com:8080'", "then": true, "else": false } }
  inspect(
    [
      rendered("${host} ${lowercase(host)} ${split(host, ':')[0]}", input=sent),
      rendered("${host}", input=without),
      rendered("${host ?? 'no Host'} ${header.host}", input=without),
      rendered_json(json, input=sent),
      rendered_json(json, input=without),
      rendered("${host.name}", input=sent),
      rendered("${host[0]}", input=sent),
      rendered_json(
        "{ \"$each\": \"range(1, 2)\", \"as\": \"host\", \"do\": \"${host}\" }",
        input=sent,
      ),
    ].join("\n"),
    content=(
      #|Api.Example.com:8080 api.example.com:8080 Api.Example.com
      #|error at /response/body: host is missing
      #|no Host field.example.com
      #|{"host":"Api.Example.com:8080","url":"https://Api.Example.com:8080/","same":true}
      #|{"host":null,"url":"https://none/","same":false}
      #|problem at /response/body: template: column 3: host.name: host has no parts to name
      #|problem at /response/body: template: column 3: host[0]: host has no parts to name
      #|problem at /response/json/as: template: "host" cannot be a loop variable: it is a request field, env, vars, data, loop or a reserved word
    ),
  )
}
