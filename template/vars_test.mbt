// Tests of the `vars` root and of the values of Variables: `vars.NAME`
// reads the Variables a rendering is given, and `render_value` renders a
// Variable's value as JSON. They run on native and on wasm-gc, and give
// the same output on both.

///|
/// The Variables the tests below read.
let stored : Map[String, Json] = {
  "user": "ann",
  "cart": { "items": [{ "sku": "a-1", "qty": 2 }], "total": 12.5 },
  "nothing": null,
  "tags": ["x", "y"],
}

///|
/// A request with the body `{"user":"bob"}` and the cookie `id=7`.
let with_body : @template.Input = {
  meth: "POST",
  path: "/",
  query: [],
  headers: [("Cookie", "id=7")],
  body: b"{\"user\":\"bob\"}",
}

///|
/// Parses `source` as a structured template at `/variables/v`, as the value
/// of a Variable when `variable`, or gives its problems, one per line.
fn parsed(
  source : String,
  variable~ : Bool = true,
) -> Result[@template.Structured, String] {
  let json = @json.parse(source) catch { _ => panic() }
  match
    @template.Structured::parse(
      json,
      pointer="/variables/v",
      role?=if variable { Some("a Variable's value") } else { None },
    ) {
    Ok(template) => Ok(template)
    Err(problems) =>
      Err(problems.map(p => "\{p.pointer}: \{p.message}").join("\n"))
  }
}

///|
/// Renders the structured template `source` reading `vars`, as a response's
/// `json`, or gives its problems or the render error.
fn with_vars(source : String, vars? : Map[String, Json]) -> String {
  match parsed(source, variable=false) {
    Ok(template) => {
      let context = @template.Context::new(
        with_body,
        now=0,
        rand=@template.helper_generator(1),
        vars?,
      )
      @utf8.decode_lossy(template.render(context)) catch {
        RenderError(at~, message~) => "error at \{at}: \{message}"
      }
    }
    Err(problems) => problems
  }
}

///|
test "vars.NAME reads a Variable, and steps go into its value; an unset name, or a step that leads nowhere, is missing" {
  let template =
    #|{ "user": "${vars.user}", "sku": "${vars.cart.items[0].sku}",
    #|  "total": "${vars['cart'].total}", "nothing": "${vars.nothing ?? 'unset'}",
    #|  "tags": { "$each": "vars.tags", "as": "t", "do": "${t}" },
    #|  "unset": "${vars.unset ?? 'unset'}", "nowhere": "${vars.user.x ?? 'nowhere'}",
    #|  "known": { "$if": "vars.user == 'ann'", "then": true, "else": false } }
  inspect(
    [
      with_vars(template, vars=stored),
      with_vars(template),
      with_vars("\"${vars.unset}\"", vars=stored),
    ].join("\n"),
    content=(
      #|{"user":"ann","sku":"a-1","total":12.5,"nothing":null,"tags":["x","y"],"unset":"unset","nowhere":"nowhere","known":true}
      #|error at /variables/v/user: vars.user is missing
      #|error at /variables/v: vars.unset is missing
    ),
  )
}

///|
test "vars takes the name of a Variable first, and cannot be a loop variable" {
  let problems = (source : String) => {
    match parsed(source) {
      Ok(_) => "parses"
      Err(problems) => problems
    }
  }
  inspect(
    [
      problems("\"${vars}\""),
      problems("\"${vars[0]}\""),
      problems("\"${vars ?? 1}\""),
      problems("{ \"$each\": \"range(1, 2)\", \"as\": \"vars\", \"do\": 1 }"),
      problems("\"${vars['any name'] ?? vars.x-1.y[2] ?? 0}\""),
    ].join("\n"),
    content=(
      #|/variables/v: template: column 3: vars: vars takes the name of a Variable first, such as vars.count or vars.cart.items[0]
      #|/variables/v: template: column 3: vars[0]: vars takes the name of a Variable first, such as vars.count or vars.cart.items[0]
      #|/variables/v: template: column 3: vars: vars takes the name of a Variable first, such as vars.count or vars.cart.items[0]
      #|/variables/v/as: template: "vars" cannot be a loop variable: it is a request field, env, vars, data, loop or a reserved word
      #|parses
    ),
  )
}

///|
test "the value of a Variable is rendered as JSON, its numbers keeping their text, and its root $if needs else" {
  let value = (source : String) => {
    match parsed(source) {
      Ok(template) => {
        let context = @template.Context::new(
          with_body,
          now=0,
          rand=@template.helper_generator(1),
          vars=stored,
        )
        let json = template.render_value(context) catch {
          RenderError(at~, message~) => return "error at \{at}: \{message}"
        }
        @template.compact_json(json) + " (" + @debug.to_string(json) + ")"
      }
      Err(problems) => problems
    }
  }
  inspect(
    [
      value("\"${fake.decimal(1, 1, 2)}\""),
      value("12345678901234567890"),
      value("\"$${not a template} ${body.user}\""),
      value(
        "{ \"was\": \"${vars.user}\", \"now\": \"${body.user}\", \"quote\": \"\\\"\\t\\u0001é\" }",
      ),
      value("{ \"$if\": \"body.user\", \"then\": [1, true, null] }"),
      value(
        "{ \"$if\": \"body.user\", \"then\": [1, true, null], \"else\": [] }",
      ),
    ].join("\n"),
    content=(
      #|1.00 (Number(1, repr=Some("1.00")))
      #|12345678901234567890 (Number(12345678901234567000, repr=Some("12345678901234567890")))
      #|"${not a template} bob" (String("${not a template} bob"))
      #|{"was":"ann","now":"bob","quote":"\"\t\u0001é"} (Object(
      #|  {
      #|    "was": String("ann"),
      #|    "now": String("bob"),
      #|    "quote": String("\"\t\u{01}é"),
      #|  },
      #|))
      #|/variables/v: template: a $if at the root of a Variable's value needs "else", so that it always gives a value
      #|[1,true,null] (Array([Number(1), True, Null]))
    ),
  )
  // variables.md: "A value is any JSON. It is always a structured
  // template", and templates.md, Structured templates: "A string that is
  // exactly one `${expr}` gives the value with its own type". So false
  // before and after another value stays false. (#509)
  inspect(
    value("[false, \"${body.user}\", false]"),
    content=(
      #|[false,"bob",false] (Array([False, String("bob"), False]))
    ),
  )
  // A string of U+0010 and U+0019, control characters that RFC 8259,
  // section 7, says "MUST be escaped" and gives no two-character escape:
  // each is written as "a reverse solidus, followed by the lowercase
  // letter u, followed by four hexadecimal digits that encode the
  // character's code point", \u0010 and \u0019, digits only. The value
  // read back is the same string. (#509)
  inspect(
    value("\"\\u0010\\u0019\""),
    content=(
      #|"\u0010\u0019" (String("\u{10}\u{19}"))
    ),
  )
  // A string of a backspace, a form feed and a carriage return, U+0008,
  // U+000C and U+000D ("A value is any JSON", variables.md). The value read
  // back is the same string: RFC 8259, section 7, gives `\b`, `\f` and `\r`
  // as the escapes of the three ("backspace U+0008", "form feed U+000C",
  // "carriage return U+000D"). It allows \u0008 for the first too, and so
  // on; the doc comment of `@log.write_json_escaped`, with which template
  // writes its JSON strings, says which form smock writes: "`\b`, `\f`,
  // `\n`, `\r` and `\t` by name".
  inspect(
    value("\"\\b\\f\\r\""),
    content=(
      #|"\b\f\r" (String("\b\u{0c}\r"))
    ),
  )
}

///|
test "the value of a Variable is bounded as a rendered body is, and says so" {
  let value = (source : String) => {
    match parsed(source) {
      Ok(template) => {
        let context = @template.Context::new(
          { ..with_body, query: [("n", "11"), ("text", "x".repeat(1100))], },
          now=0,
          rand=@template.helper_generator(1),
        )
        ignore(
          template.render_value(context) catch {
            RenderError(at~, message~) => return "error at \{at}: \{message}"
          },
        )
        "rendered"
      }
      Err(problems) => problems
    }
  }
  // variables.md, When Variables are written: "Each value is bounded as a
  // rendered body is, on its own, ...: at most 1 MiB of compact JSON". No
  // document states the words of `the rendered value takes more than 1
  // MiB`; the maintainer confirmed them as the code has them on 2026-12-26
  // (the seventieth round of #275's answers, point 5, #332).
  inspect(
    [
      value(
        "{ \"$each\": \"range(1, 1000)\", \"as\": \"i\", \"do\": \"${query.text}\" }",
      ),
      value(
        "{ \"$each\": \"range(1, number(query.n))\", \"as\": \"i\", \"do\": { \"$each\": \"range(1, 1000)\", \"as\": \"j\", \"do\": 1 } }",
      ),
      value(
        "{ \"$each\": \"range(1, 1000)\", \"as\": \"i\", \"do\": { \"$each\": \"range(1, 11)\", \"as\": \"j\", \"do\": 1 } }",
      ),
    ].join("\n"),
    content=(
      #|error at /variables/v/do: the rendered value takes more than 1 MiB
      #|error at /variables/v/do/$each: the loops of one value run at most 10000 iterations
      #|/variables/v: template: its loops run at least 12000 times; one value runs at most 10000 loop iterations
    ),
  )
  // variables.md: "Each value is bounded as a rendered body is, on its
  // own, apart from the other values and the response: at most 1 MiB of
  // compact JSON". A string with text beside its ${...} gives a
  // string too (templates.md, Structured templates: "Any other string
  // gives a string, each value written as text"), which counts as any
  // string does: 1,000 strings of x and the 1,100 x of query.text take
  // more than 1 MiB. The error is at the same field as the first line's;
  // its words are not pinned here. (#510)
  let field = (line : String) => {
    match line.find(": ") {
      Some(i) => line[:i].to_owned()
      None => line
    }
  }
  inspect(
    field(
      value(
        "{ \"$each\": \"range(1, 1000)\", \"as\": \"i\", \"do\": \"x${query.text}\" }",
      ),
    ),
    content="error at /variables/v/do",
  )
  // Loops over literal ranges that always run are counted when the value
  // is parsed, as the third line above shows (templates.md, Missing values
  // and render errors: "Bounds that literals give are checked when the
  // files are loaded"). A loop of 1000 iterations over an array of 8,389
  // loops nested five deep, each over 1000 values, runs more than 10^21
  // iterations in all, past "at most 10,000 loop iterations" (variables.md:
  // "Each value is bounded as a rendered body is"), so it is a problem of
  // the value. (#513)
  // The count stops growing at 2^40, so the message gives at least
  // 1099511627776 times: the whole line as the code has it, which the
  // maintainer confirmed on 2026-12-17 (the fifty-ninth round of #275's
  // answers, point 5, #332).
  let mut nest : Json = Json::number(1)
  for name in ["e", "d", "c", "b", "a"] {
    nest = Json::object({
      "$each": Json::string("range(1, 1000)"),
      "as": Json::string(name),
      "do": nest,
    })
  }
  let many = Json::object({
    "$each": Json::string("range(1, 1000)"),
    "as": Json::string("i"),
    "do": Json::array(Array::make(8389, nest)),
  })
  let problems = match
    @template.Structured::parse(
      many,
      pointer="/variables/v",
      role="a Variable's value",
    ) {
    Ok(_) => "valid"
    Err(problems) => problems.map(p => "\{p.pointer}: \{p.message}").join("\n")
  }
  inspect(
    problems,
    content=(
      #|/variables/v: template: its loops run at least 1099511627776 times; one value runs at most 10000 loop iterations
    ),
  )
}

///|
test "the next rendering for a request reads its own Variables, draws on from the helper generator and reads the same request" {
  let first = @template.Context::new(
    with_body,
    now=0,
    rand=@template.helper_generator(1),
    vars=stored,
  )
  let render = (source : String, context : @template.Context) => {
    let template = parsed(source, variable=false).unwrap()
    @utf8.decode_lossy(template.render(context)) catch {
      RenderError(at~, message~) => "error at \{at}: \{message}"
    }
  }
  let uuid = "\"${fake.uuid()} ${vars.user ?? 'none'} ${cookie.id}\""
  let both = render("[\{uuid}, \{uuid}]", first)
  let one = render(uuid, first.next(vars=stored))
  let fresh = @template.Context::new(
    with_body,
    now=0,
    rand=@template.helper_generator(1),
    vars=stored,
  )
  let a = render(uuid, fresh)
  let b = render(uuid, fresh.next())
  inspect(
    [both, one, "[\{a},\{b}]"].join("\n"),
    content=(
      #|["55c4f5c9-13b3-4f99-8767-9344f82c6c97 ann 7","487e8d42-6941-41db-9afa-a56527c48a1f ann 7"]
      #|"5794799f-26b1-4a04-be6e-abe069f6d1c0 ann 7"
      #|["55c4f5c9-13b3-4f99-8767-9344f82c6c97 ann 7","487e8d42-6941-41db-9afa-a56527c48a1f none 7"]
    ),
  )
  // Context::next starts a rendering that "has bounds of its own", and
  // templates.md, Missing values and render errors, says "one response
  // runs at most 10,000 loop iterations in all". So after a rendering that
  // ran 10,000 iterations, the next one runs 10,000 too, and one more is a
  // render error. The 1,000 iterations of the outer loop and the 9 of the
  // inner one in each make 10,000, and each value of the query parameter
  // `more` adds one. The error's words are not pinned. (#510)
  let loops = parsed(
    (
      #|[{ "$each": "range(1, 1000)", "as": "i",
      #|   "do": { "$each": "range(1, 9)", "as": "j", "do": 1 } },
      #| { "$each": "query.more", "as": "m", "do": 1 }]
    ),
    variable=false,
  ).unwrap()
  let iterations = (context : @template.Context) => {
    ignore(
      loops.render(context) catch {
        RenderError(..) => return "a render error"
      },
    )
    "rendered"
  }
  let counted = @template.Context::new(
    with_body,
    now=0,
    rand=@template.helper_generator(1),
  )
  let before_next = iterations(counted)
  let after_next = iterations(counted.next())
  let one_more = iterations(
    @template.Context::new(
      { ..with_body, query: [("more", "x")], },
      now=0,
      rand=@template.helper_generator(1),
    ).next(),
  )
  inspect(
    [before_next, after_next, one_more].join("\n"),
    content=(
      #|rendered
      #|rendered
      #|a render error
    ),
  )
  // templates.md, Missing values and render errors: "A response rendered
  // after a Stub's Variables or writes gives the same messages about its
  // bounds as any other response", the sentence that the maintainer chose
  // on 2026-12-17 (the fifty-ninth round of #275's answers, point 4, #332).
  // The engine renders such a response in a `next()`. So with `more=x`,
  // `loops` run past the bound in a `next()` gives the message it gives in
  // a `Context::new`. The words are not pinned.
  let message = (context : @template.Context) => {
    ignore(
      loops.render(context) catch {
        RenderError(message~, ..) => return message
      },
    )
    "rendered"
  }
  let more_x = { ..with_body, query: [("more", "x")], }
  let in_new = message(
    @template.Context::new(more_x, now=0, rand=@template.helper_generator(1)),
  )
  let in_next = message(
    @template.Context::new(more_x, now=0, rand=@template.helper_generator(1)).next(),
  )
  inspect("same message: \{in_new == in_next}", content="same message: true")
}

///|
test "a template knows whether it reads vars, wherever it does" {
  let structured = (source : String) => {
    match parsed(source, variable=false) {
      Ok(template) => "\{template.reads_vars()} \{source}"
      Err(problems) => problems
    }
  }
  let text = (source : String) => {
    match @template.Text::parse(source, pointer="/h", kind=HeaderValue) {
      Ok(template) => "\{template.reads_vars()} \{source}"
      Err(problem) => problem.message
    }
  }
  inspect(
    [
      text("plain"),
      text("${query.a ?? 'none'} $${vars.x}"),
      text("${vars.x}"),
      text("${query.a ?? vars.x ?? 0}"),
      text("${len(concat('a', vars.x ?? ''))}"),
      structured("{ \"a\": \"${body.x}\", \"b\": [1, \"${len('x')}\"] }"),
      structured("{ \"a\": [1, { \"b\": \"${vars.x ?? 0}\" }] }"),
      structured(
        "{ \"$each\": \"vars.tags\", \"as\": \"t\", \"do\": \"${t}\" }",
      ),
      structured(
        "{ \"$each\": \"range(1, 2)\", \"as\": \"t\", \"do\": \"${vars.x}\" }",
      ),
      structured("{ \"$if\": \"vars.x == 1\", \"then\": 1, \"else\": 2 }"),
      structured(
        "{ \"$if\": \"query.x\", \"then\": 1, \"else\": \"${vars.x}\" }",
      ),
    ].join("\n"),
    content=(
      #|false plain
      #|false ${query.a ?? 'none'} $${vars.x}
      #|true ${vars.x}
      #|true ${query.a ?? vars.x ?? 0}
      #|true ${len(concat('a', vars.x ?? ''))}
      #|false { "a": "${body.x}", "b": [1, "${len('x')}"] }
      #|true { "a": [1, { "b": "${vars.x ?? 0}" }] }
      #|true { "$each": "vars.tags", "as": "t", "do": "${t}" }
      #|true { "$each": "range(1, 2)", "as": "t", "do": "${vars.x}" }
      #|true { "$if": "vars.x == 1", "then": 1, "else": 2 }
      #|true { "$if": "query.x", "then": 1, "else": "${vars.x}" }
    ),
  )
}

///|
test "a Variable's number is the decimal its kept text writes, exponent included, wherever an integer is taken" {
  let at = (text : String, float : Double) => {
    with_vars("\"${substr('abcdefghijklmnopqrstuvwxyz', vars.n)}\"", vars={
      "n": Json::number(float, repr=text),
    })
  }
  inspect(
    [
      at("1.5E+1", 15.0),
      at("-2.50e1", -25.0),
      at("1000e-3", 1.0),
      at("1.0000000000000000001e1", 10.0),
      at("100000000000000000001e-20", 1.0),
      with_vars(
        "{ \"$each\": \"range(1, vars.n)\", \"as\": \"i\", \"do\": \"${i}\" }",
        vars={ "n": Json::number(3.0, repr="3.0e0") },
      ),
      with_vars(
        "{ \"$each\": \"range(1, vars.n)\", \"as\": \"i\", \"do\": \"${i}\" }",
        vars={ "n": Json::number(3.0, repr="30000000000000000001e-19") },
      ),
    ].join("\n"),
    content=(
      #|"pqrstuvwxyz"
      #|"bcdefghijklmnopqrstuvwxyz"
      #|"bcdefghijklmnopqrstuvwxyz"
      #|error at /variables/v: substr(): argument 2 must be an integer, or a string that is one, not 1.0000000000000000001e1
      #|error at /variables/v: substr(): argument 2 must be an integer, or a string that is one, not 100000000000000000001e-20
      #|[1,2,3]
      #|error at /variables/v/$each: range() takes integers from -9007199254740991 to 9007199254740991, not 30000000000000000001e-19
    ),
  )
}
