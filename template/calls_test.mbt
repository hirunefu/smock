// Tests of calls through the template package's public interface: steps
// after a call, the bounds of range, the rules of the new helpers'
// arguments, and the bound on what a helper gives. They run on native and
// on wasm-gc, and give the same output on both.

///|
/// What the body template `source` renders for `input`, or its problem or
/// render error, on one line.
fn rendered(source : String, input~ : @template.Input = request) -> String {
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

///|
/// What the `json` template `source`, given as JSON, renders for `input`,
/// or its problems or render error, on one line.
fn rendered_json(source : String, input~ : @template.Input = request) -> String {
  let source = @json.parse(source) catch { _ => abort("not JSON: \{source}") }
  match @template.Structured::parse(source, pointer="/response/json") {
    Ok(structured) => {
      let context = @template.Context::new(
        input,
        now=nine,
        rand=@template.helper_generator(1),
      )
      @utf8.decode_lossy(structured.render(context)) catch {
        RenderError(at~, message~) => "error at \{at}: \{message}"
      }
    }
    Err(problems) =>
      problems
      .map(problem => "problem at \{problem.pointer}: \{problem.message}")
      .join("; ")
  }
}

///|
test "a call may be followed by steps, as a reference may; a step into what is not an object or an array, or past its end, gives a missing value" {
  // templates.md, Inserting values: "A helper call can be followed by steps
  // into what it gives, as `body` can: `.name`, `[n]` and `['name']`", and
  // the `[ ]` of a step holds "its index or quoted name". No document
  // states the words of `expected an index or a quoted name in [ ], found
  // "}"`; the maintainer confirmed them as the code has them on 2026-12-26
  // (#332).
  inspect(
    [
      rendered("${range(1, 3)[1]}"),
      rendered("${range(1, 3)[1] } ${ range (1, 3)[2] }"),
      rendered("${range(1, 3)[5] ?? 'past the end'}"),
      rendered("${range(1, 3).size ?? 'not an object'}"),
      rendered("${range(1, 3)['0'] ?? 'not an object'}"),
      rendered("${number(body.price).x ?? 'not an object'}"),
      rendered("${range(1, 3)[5]}"),
      rendered("${number(query.missing)[0]}"),
      rendered("${range(1, 3)[}"),
      rendered("${range(1, 3).}"),
      rendered_json("{ \"second\": \"${range(1, 3)[1]}\" }"),
      rendered_json(
        "{ \"$each\": \"range(1, 3)[0]\", \"as\": \"n\", \"do\": \"${n}\" }",
      ),
    ].join("\n"),
    content=(
      #|2
      #|2 3
      #|past the end
      #|not an object
      #|not an object
      #|not an object
      #|error at /response/body: range(1, 3)[5] is missing
      #|error at /response/body: query.missing is missing
      #|problem at /response/body: template: column 15: expected an index or a quoted name in [ ], found "}"
      #|problem at /response/body: template: column 15: expected a name after .
      #|{"second":2}
      #|error at /response/json/$each: $each walks an array, not a number
    ),
  )
  // templates.md, Errors when loading, checks "an index in `[ ]`, an
  // integer from 0 to 999999999 without leading zeros" when the files are
  // loaded: the bound that the maintainer confirmed on 2026-12-17 (#332). At
  // the bound the template loads, and the step past the end of the request's
  // two `body.items` gives a missing value, so `??` applies (Missing values
  // and render errors: "a body path that leads nowhere"). One past it is a
  // load error at the index's first character, column 14, with the line that
  // the same answer gives.
  inspect(
    [
      rendered("${body.items[999999999] ?? 'none'}"),
      rendered("${body.items[1000000000] ?? 'none'}"),
    ].join("\n"),
    content=(
      #|none
      #|problem at /response/body: template: column 14: an index is an integer from 0 to 999999999
    ),
  )
}

///|
test "a bound of range may be any expression giving an integer, checked when rendering; literal bounds and the limit of 1000 values are checked when loading" {
  let each = (expr : String) => {
    rendered_json(
      "{ \"$each\": \{Json::string(expr).stringify()}, \"as\": \"n\", \"do\": \"${n}\" }",
    )
  }
  inspect(
    [
      each("range(body.items[0].qty, 3)"),
      each("range(body.items[1].qty ?? 5, body.items[0].qty)"),
      each("range(range(4, 6)[1], 6)"),
      each("range(number(query.n) ?? 1, 2)"),
      each("range(body.missing, 3)"),
      each("range(query.lang, 3)"),
      each("range(body.price, 10)"),
      each("range(1, body)"),
      each("range(1, number('9007199254740992'))"),
      each("range(body.items[0].qty, 1002)"),
      each("range('1', 3)"),
      each("range(1.5, 3)"),
      each("range(true, 3)"),
      each("range(1, -9007199254740992)"),
      each("range(body.x ?? null, 3)"),
      each("range(1, 1001)"),
      // Each bound at either end of its range, -(2^53 - 1) and 2^53 - 1
      // (template-helpers.md, Conversions: `range(a, b)` takes "integers
      // from -(2^53 - 1) to 2^53 - 1" and gives "The integers from `a` to
      // `b`"), as literals, checked when loading, and from number(),
      // checked when rendering. Each is written as its integer (responses.md,
      // JSON bodies: "the shortest form that reads back as the same 64-bit
      // float"). (#502)
      each("range(9007199254740991, 9007199254740991)"),
      each("range(-9007199254740991, -9007199254740991)"),
      each("range(number('9007199254740991'), number('9007199254740991'))"),
      each("range(number('-9007199254740991'), number('-9007199254740991'))"),
    ].join("\n"),
    content=(
      #|[2,3]
      #|[0,1,2]
      #|[5,6]
      #|[1,2]
      #|error at /response/json/$each: body.missing is missing
      #|error at /response/json/$each: range() takes integers from -9007199254740991 to 9007199254740991, not "ja"
      #|error at /response/json/$each: range() takes integers from -9007199254740991 to 9007199254740991, not 9.9
      #|error at /response/json/$each: range() takes integers from -9007199254740991 to 9007199254740991, not an object
      #|error at /response/json/$each: range() takes integers from -9007199254740991 to 9007199254740991, not 9007199254740992
      #|error at /response/json/$each: range(2, 1002) gives 1001 values; range gives at most 1000
      #|problem at /response/json/$each: template: column 7: range() takes integers from -9007199254740991 to 9007199254740991, not "1"
      #|problem at /response/json/$each: template: column 7: range() takes integers from -9007199254740991 to 9007199254740991, not 1.5
      #|problem at /response/json/$each: template: column 7: range() takes integers from -9007199254740991 to 9007199254740991, not true
      #|problem at /response/json/$each: template: column 10: range() takes integers from -9007199254740991 to 9007199254740991, not -9007199254740992
      #|problem at /response/json/$each: template: column 7: range() takes integers from -9007199254740991 to 9007199254740991, not null
      #|problem at /response/json/$each: template: column 1: range(1, 1001) gives 1001 values; range gives at most 1000
      #|[9007199254740991]
      #|[-9007199254740991]
      #|[9007199254740991]
      #|[-9007199254740991]
    ),
  )
}

///|
test "a literal argument of number() that is not a number, nor a string that is one, is a load error, in a fallback too; the same literals elsewhere are not" {
  // template-helpers.md, How helpers read their arguments: "A literal of the
  // wrong kind ... is an error when the files are loaded, and so is a literal
  // alternative of a fallback", and "A numeric argument is a number, or a
  // string that is a JSON number, as `number(x)` reads it." The column is the
  // argument's first character (templates.md, Errors when loading). (#552)
  inspect(
    [
      rendered("${number('abc')}"),
      rendered("${number('')}"),
      rendered("${number(true)}"),
      rendered("${number(null)}"),
      rendered("${number(query.missing ?? ' 2')}"),
      rendered_json(
        "{ \"$if\": \"query.missing\", \"then\": \"${number('abc')}\", \"else\": 0 }",
      ),
      // Literals that are numbers, and a wrong kind that the request gives.
      rendered(
        "${number(7)} ${number('12.50')} ${number(query.missing ?? '-1e2')}",
      ),
      rendered("${number(query.lang)}"),
      rendered(
        "${number(query.missing) ?? 'abc'} ${true} ${query.missing ?? null} ${json('abc')} ${raw(true)} ${concat('abc', true)}",
      ),
    ].join("\n"),
    content=(
      #|problem at /response/body: template: column 10: number(): argument 1 must be a number, or a string that is one, not "abc"
      #|problem at /response/body: template: column 10: number(): argument 1 must be a number, or a string that is one, not ""
      #|problem at /response/body: template: column 10: number(): argument 1 must be a number, or a string that is one, not true
      #|problem at /response/body: template: column 10: number(): argument 1 must be a number, or a string that is one, not null
      #|problem at /response/body: template: column 10: number(): argument 1 must be a number, or a string that is one, not " 2"
      #|problem at /response/json/then: template: column 10: number(): argument 1 must be a number, or a string that is one, not "abc"
      #|7 12.5 -100
      #|error at /response/body: number(): "ja" is not a JSON number
      #|abc true null "abc" true abctrue
    ),
  )
}

///|
/// A request whose body is `n` bytes of `x`.
fn of_size(n : Int32) -> @template.Input {
  { ..request, body: @utf8.encode("x".repeat(n)), }
}

///|
test "a helper whose result takes more than 1 MiB of UTF-8 is a render error" {
  let half = 512 * 1024
  let length = (source : String, input : @template.Input) => {
    let out = rendered(source, input~)
    if out.has_prefix("error") {
      out
    } else {
      "\{out.length()} characters"
    }
  }
  inspect(
    [
      length("${concat(bodyText, bodyText)}", of_size(half)),
      length("${concat(bodyText, bodyText, 'x')}", of_size(half)),
      length("${len(concat(bodyText, bodyText, 'x'))}", of_size(half)),
      length("${padStart('x', 1048576)}", request),
      length("${padEnd('x', 1048577)}", request),
      length("${padStart('', 1048576, 'ab')}", request),
      length("${padEnd('x', 349526, '日')}", request),
      length("${padStart('x', 349527, '日')}", request),
      length("${padEnd(bodyText, 1)}", of_size(1024 * 1024)),
      length("${padEnd(bodyText, 1)}", of_size(1024 * 1024 + 1)),
    ].join("\n"),
    content=(
      #|1048576 characters
      #|error at /response/body: concat(): the result takes more than 1 MiB
      #|error at /response/body: concat(): the result takes more than 1 MiB
      #|1048576 characters
      #|error at /response/body: padEnd(): the result takes more than 1 MiB
      #|1048576 characters
      #|349526 characters
      #|error at /response/body: padStart(): the result takes more than 1 MiB
      #|1048576 characters
      #|error at /response/body: padEnd(): the result takes more than 1 MiB
    ),
  )
  // The pad's last copy, cut to fit, counts with the others.
  // template-helpers.md, Strings: padStart and padEnd pad "to `length`
  // code points, the pad repeated and cut to fit"; "How helpers read
  // their arguments": "A helper's result may take at most 1 MiB of UTF-8
  // ... A larger one is an error, found before it is built". abc 349,525
  // times takes 1,048,575 bytes: with its a, 1 MiB, which len() counts in
  // code points; with its ab, one byte more, an error. (#511)
  // The words after the pointer, `<helper>(): the result takes more than 1
  // MiB`, here and in the two inspects below, are the code's, which the
  // maintainer confirmed as the code has them on 2026-12-17 (#332).
  inspect(
    [
      rendered("${len(padStart('', 1048576, 'abc'))}"),
      rendered("${len(padEnd('', 1048577, 'abc'))}"),
    ].join("\n"),
    content=(
      #|1048576
      #|error at /response/body: padEnd(): the result takes more than 1 MiB
    ),
  )
  // So is substr's: template-helpers.md, Strings: substr gives "The code
  // points of `s` from `from`, `length` of them", by default the rest. Of
  // a body of 1 MiB and one byte, those from 1 take 1 MiB, and those from
  // 0 one byte more, an error. (#511)
  inspect(
    [
      rendered("${len(substr(bodyText, 1))}", input=of_size(1024 * 1024 + 1)),
      rendered("${len(substr(bodyText, 0))}", input=of_size(1024 * 1024 + 1)),
    ].join("\n"),
    content=(
      #|1048576
      #|error at /response/body: substr(): the result takes more than 1 MiB
    ),
  )
  // And so is the text that replace and replaceAll give back unchanged:
  // template-helpers.md, Strings: "An empty search leaves `s` unchanged".
  // A body of 1 MiB comes back whole; one of 1 MiB and one byte is an
  // error. (#511)
  inspect(
    [
      rendered("${len(replace(bodyText, '', 'y'))}", input=of_size(1024 * 1024)),
      rendered(
        "${len(replace(bodyText, '', 'y'))}",
        input=of_size(1024 * 1024 + 1),
      ),
      rendered(
        "${len(replaceAll(bodyText, '', 'y'))}",
        input=of_size(1024 * 1024 + 1),
      ),
    ].join("\n"),
    content=(
      #|1048576
      #|error at /response/body: replace(): the result takes more than 1 MiB
      #|error at /response/body: replaceAll(): the result takes more than 1 MiB
    ),
  )
}

///|
/// A request whose body is the integer `n` digits long, 1 then 0s.
fn of_digits(n : Int32) -> @template.Input {
  { ..request, body: @utf8.encode("1" + "0".repeat(n - 1)), }
}

///|
test "json(), number() and raw() are held to the 1 MiB result bound, in a header value as in a body" {
  let mib = 1024 * 1024
  let length = (out : String) => {
    if out.has_prefix("error") {
      out
    } else {
      "\{out.length()} characters"
    }
  }
  let header = (source : String, input : @template.Input) => {
    match
      @template.Text::parse(
        source,
        pointer="/response/headers/X",
        kind=HeaderValue,
      ) {
      Ok(text) =>
        length(
          text.render(
            @template.Context::new(
              input,
              now=nine,
              rand=@template.helper_generator(1),
            ),
          ) catch {
            RenderError(at~, message~) => "error at \{at}: \{message}"
          },
        )
      Err(problem) => problem.message
    }
  }
  let body = (source : String, input : @template.Input) => {
    length(rendered(source, input~))
  }
  inspect(
    [
      header("${json(bodyText)}", of_size(mib - 2)),
      header("${json(bodyText)}", of_size(mib - 1)),
      body("${json(bodyText)}", of_size(mib - 1)),
      header("${raw(bodyText)}", of_size(mib)),
      header("${raw(bodyText)}", of_size(mib + 1)),
      body("${raw(bodyText)}", of_size(mib + 1)),
      header("${number(bodyText)}", of_digits(mib)),
      header("${number(bodyText)}", of_digits(mib + 1)),
      header("${number(body)}", of_digits(mib + 1)),
      body("${number(bodyText)}", of_digits(mib + 1)),
    ].join("\n"),
    content=(
      #|1048576 characters
      #|error at /response/headers/X: json(): the result takes more than 1 MiB
      #|error at /response/body: json(): the result takes more than 1 MiB
      #|1048576 characters
      #|error at /response/headers/X: raw(): the result takes more than 1 MiB
      #|error at /response/body: raw(): the result takes more than 1 MiB
      #|1048576 characters
      #|error at /response/headers/X: number(): the result takes more than 1 MiB
      #|error at /response/headers/X: number(): the result takes more than 1 MiB
      #|error at /response/body: number(): the result takes more than 1 MiB
    ),
  )
  // The bound counts octets of UTF-8, whichever characters they write.
  // template-helpers.md, How helpers read their arguments: "A helper's
  // result may take at most 1 MiB of UTF-8, an array or an object counted
  // as its compact JSON. A larger one is an error, found before it is
  // built." RFC 3629, section 3, writes the characters U+0000 to U+007F in
  // one octet, U+0080 to U+07FF in two, U+0800 to U+FFFF in three and
  // U+10000 to U+10FFFF in four. So a text of x and, last, the last
  // character of one length or the first of the next is within the bound
  // when it takes 1 MiB, 1,048,576 octets, and past it when it takes one
  // octet more.
  // A lone surrogate, U+D800 to U+DFFF, is not among them: UTF-8 has no
  // form for it (RFC 3629, section 3), and no request brings one, so the
  // doc comments of `Input` and `Context::new` leave it out. The bound
  // counts it as three octets, as it counts U+FFFD; the maintainer
  // confirmed that on 2026-12-24, with no test (#332).
  // raw(x) gives "`x` without escaping" (Conversions). (#332)
  // The words of `<helper>(): the result takes more than 1 MiB`, here and
  // above, are the code's, which the maintainer confirmed as the code has
  // them on 2026-12-17 (#332).
  let edges = [
    ("U+007F", "\u{7F}", 1),
    ("U+0080", "\u{80}", 2),
    ("U+07FF", "\u{7FF}", 2),
    ("U+0800", "\u{800}", 3),
    ("U+FFFF", "\u{FFFF}", 3),
    ("U+10000", "\u{10000}", 4),
  ]
  // What `source` renders for a request whose body is `text`: `as
  // expected` for `result`, when that takes `size` octets.
  let outcome = (source : String, text : String, result : String, size : Int32) => {
    let out = rendered(source, input={ ..request, body: @utf8.encode(text), })
    if out.has_prefix("error") {
      out
    } else if out == result && @utf8.encode(out).length() == size {
      "as expected"
    } else {
      "another result"
    }
  }
  let texts = []
  for edge in edges {
    let (name, last, octets) = edge
    for size in [mib, mib + 1] {
      let text = "x".repeat(size - octets) + last
      let result = outcome("${raw(bodyText)}", text, text, size)
      texts.push("\{name} last, \{size} octets: \{result}")
    }
  }
  inspect(
    texts.join("\n"),
    content=(
      #|U+007F last, 1048576 octets: as expected
      #|U+007F last, 1048577 octets: error at /response/body: raw(): the result takes more than 1 MiB
      #|U+0080 last, 1048576 octets: as expected
      #|U+0080 last, 1048577 octets: error at /response/body: raw(): the result takes more than 1 MiB
      #|U+07FF last, 1048576 octets: as expected
      #|U+07FF last, 1048577 octets: error at /response/body: raw(): the result takes more than 1 MiB
      #|U+0800 last, 1048576 octets: as expected
      #|U+0800 last, 1048577 octets: error at /response/body: raw(): the result takes more than 1 MiB
      #|U+FFFF last, 1048576 octets: as expected
      #|U+FFFF last, 1048577 octets: error at /response/body: raw(): the result takes more than 1 MiB
      #|U+10000 last, 1048576 octets: as expected
      #|U+10000 last, 1048577 octets: error at /response/body: raw(): the result takes more than 1 MiB
    ),
  )
  // json(x) gives "`x` written as JSON" (Conversions), so the bound counts
  // a string's two quotes and its escapes too. RFC 8259, section 7: "All
  // Unicode characters may be placed within the quotation marks, except
  // for the characters that MUST be escaped: quotation mark, reverse
  // solidus, and the control characters (U+0000 through U+001F)". So the
  // six characters above, U+007F among them, may stand as themselves, in
  // the octets of RFC 3629, and U+0001, a quote, a backslash and a line
  // feed take an escape, one octet for each of its characters. Where the
  // RFC allows more than one form, the doc comment of
  // `@log.write_json_escaped`, with which template writes its JSON strings,
  // says which one smock writes: "`"` and `\` with a backslash; `\b`,
  // `\f`, `\n`, `\r` and `\t` by name; the other code units below U+0020
  // as `\u00xx`, in lower-case hex. Every other code unit is copied as it
  // is". (#332)
  let in_json = edges.map(edge => (edge.0, edge.1, edge.1, edge.2))
  in_json.append([
    ("U+0001", "\u{1}", "\\u0001", 6),
    ("quote", "\"", "\\\"", 2),
    ("backslash", "\\", "\\\\", 2),
    ("line feed", "\n", "\\n", 2),
  ])
  let strings = []
  for character in in_json {
    let (name, last, written, octets) = character
    for size in [mib, mib + 1] {
      let before = "x".repeat(size - 2 - octets)
      let result = outcome(
        "${json(bodyText)}",
        before + last,
        "\"\{before}\{written}\"",
        size,
      )
      strings.push("\{name} last, \{size} octets: \{result}")
    }
  }
  inspect(
    strings.join("\n"),
    content=(
      #|U+007F last, 1048576 octets: as expected
      #|U+007F last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
      #|U+0080 last, 1048576 octets: as expected
      #|U+0080 last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
      #|U+07FF last, 1048576 octets: as expected
      #|U+07FF last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
      #|U+0800 last, 1048576 octets: as expected
      #|U+0800 last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
      #|U+FFFF last, 1048576 octets: as expected
      #|U+FFFF last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
      #|U+10000 last, 1048576 octets: as expected
      #|U+10000 last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
      #|U+0001 last, 1048576 octets: as expected
      #|U+0001 last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
      #|quote last, 1048576 octets: as expected
      #|quote last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
      #|backslash last, 1048576 octets: as expected
      #|backslash last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
      #|line feed last, 1048576 octets: as expected
      #|line feed last, 1048577 octets: error at /response/body: json(): the result takes more than 1 MiB
    ),
  )
}
