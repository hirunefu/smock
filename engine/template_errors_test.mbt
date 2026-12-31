// Seam 1 tests of template errors found when a definition set is loaded or
// an Ephemeral Stub is added: what `smock check` prints, what stops
// `smock serve` at startup, and what keeps a reload from swapping.

///|
/// The problems in a definition set of one file `m.yaml`, holding Mock `m`
/// and the Stubs `stubs` (YAML, each indented as an element of `stubs`),
/// with the body files `body_files`, one per line as `smock check` prints
/// them; or `valid`.
fn template_problems(
  stubs : String,
  body_files~ : Array[(String, Bytes)] = [],
) -> String {
  let set : @definitions.DefinitionSet = {
    files: [("m.yaml", @utf8.encode("mocks:\n  - name: m\nstubs:\n\{stubs}"))],
    body_files,
  }
  match @definitions.load(set) {
    Ok(_) => "valid"
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
}

///|
/// A Stub `s<i>` with `template` on and the response members `members`,
/// given in YAML flow style.
fn templated(i : Int32, members : String) -> String {
  "  - { id: s\{i}, mock: m, response: { status: 200, template: true, \{members} } }\n"
}

///|
test "a text template that does not parse is reported with the file, the JSON Pointer of the field and the column of the problem" {
  // The last three bodies hold literals that are not JSON numbers
  // (templates.md: a literal is "a JSON number"), with the messages #281's
  // acceptance criteria name. Their columns, and those of the other
  // malformed literals (`${007}`, `${1.}`) and of every message that says
  // what it found, follow templates.md, Errors when loading: "For a literal
  // that is not well-formed, such as the number `1e` in `${1e}`, the column
  // is the literal's first character. For a message that says what it
  // found, such as `expected } to end the ${, found "q"`, it is the
  // character found." The maintainer confirmed that rule on 2026-11-17
  // (#275). The columns of the unknown names and helpers, and of the
  // references and calls that are wrong as a whole (`${fake.int(1)}`,
  // `${path.x}`, `${query.a.b}`, `${method.x}`, ...), follow the next
  // sentence there: "For an unknown name or helper, or a reference or a
  // call that is wrong as a whole, such as `${path.x}` or `${fake.int(1)}`,
  // it is the first character of the reference or the call", which the
  // maintainer confirmed too.
  let bodies = [
    "abc ${query.x", "${}", "${ }", "${query.}", "${query.x query.y}", "${user.id}",
    "${item.sku}", "${fake.phone()}", "${fake.int(1)}", "${now(1, 2)}", "${fake.int('a', 2)}",
    "${fake.int(5, 1)}", "${fake.int(1.5, 2)}", "${fake.int(query.a, 2)}", "${fake.hex(65)}",
    "${fake.decimal(1, 2, 7)}", "${fake.decimal(-1000000001, 0, 2)}", "${fake.pick()}",
    "${fake.pick(query.a)}", "${fake.words(0)}", "${for x in body.items}", "${if body.a}",
    "${params.id}", "${loop.index}", "${path.x}", "${path[1].x}", "${query}", "${query.a.b}",
    "${header[0]}", "${method.x}", "${bodyText[0]}", "${'open}", "${'a\\nb'}", "${007}",
    "${1.}", "${body.a == 1}", "${!body.a}", "${range('1', 3)}", "${range(1, 1001)}",
    "${number()}", "${json(body, 1)}", "${body[01]}", "${body[}", "${query['a'}",
    "${-x}", "${1e}", "${1x}",
  ]
  inspect(
    template_problems(
      bodies
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 5: the ${ is not closed
      #|m.yaml: /stubs/1/response/body: template: column 1: the ${ } is empty
      #|m.yaml: /stubs/2/response/body: template: column 1: the ${ } is empty
      #|m.yaml: /stubs/3/response/body: template: column 9: expected a name after .
      #|m.yaml: /stubs/4/response/body: template: column 11: expected } to end the ${, found "q"
      #|m.yaml: /stubs/5/response/body: template: column 3: unknown name "user": not a request field, a loop variable or a helper
      #|m.yaml: /stubs/6/response/body: template: column 3: unknown name "item": not a request field, a loop variable or a helper
      #|m.yaml: /stubs/7/response/body: template: column 3: unknown helper "fake.phone": not one of the helpers smock has
      #|m.yaml: /stubs/8/response/body: template: column 3: fake.int() takes 2 arguments, not 1
      #|m.yaml: /stubs/9/response/body: template: column 3: now() takes 0 or 1 argument, not 2
      #|m.yaml: /stubs/10/response/body: template: column 12: fake.int(): argument 1 must be an integer literal from -9007199254740991 to 9007199254740991
      #|m.yaml: /stubs/11/response/body: template: column 3: fake.int(): the minimum 5 exceeds the maximum 1
      #|m.yaml: /stubs/12/response/body: template: column 12: fake.int(): argument 1 must be an integer literal from -9007199254740991 to 9007199254740991
      #|m.yaml: /stubs/13/response/body: template: column 12: fake.int(): argument 1 must be an integer literal from -9007199254740991 to 9007199254740991
      #|m.yaml: /stubs/14/response/body: template: column 12: fake.hex(): argument 1 must be an integer literal from 1 to 64
      #|m.yaml: /stubs/15/response/body: template: column 22: fake.decimal(): argument 3 must be an integer literal from 1 to 6
      #|m.yaml: /stubs/16/response/body: template: column 16: fake.decimal(): argument 1 must be an integer literal from -1000000000 to 1000000000
      #|m.yaml: /stubs/17/response/body: template: column 3: fake.pick() takes 1 to 100 literals, not 0
      #|m.yaml: /stubs/18/response/body: template: column 13: fake.pick() takes literals: strings, numbers, true, false or null
      #|m.yaml: /stubs/19/response/body: template: column 14: fake.words(): argument 1 must be an integer literal from 1 to 100
      #|m.yaml: /stubs/20/response/body: template: column 3: for is reserved
      #|m.yaml: /stubs/21/response/body: template: column 3: if is reserved
      #|m.yaml: /stubs/22/response/body: template: column 3: params is reserved
      #|m.yaml: /stubs/23/response/body: template: column 3: loop.index is only inside $each
      #|m.yaml: /stubs/24/response/body: template: column 3: path.x: path takes a segment number only, such as path[1]
      #|m.yaml: /stubs/25/response/body: template: column 3: path[1].x: path takes a segment number only, such as path[1]
      #|m.yaml: /stubs/26/response/body: template: column 3: query: query takes exactly one name, such as query.x or query['x y']
      #|m.yaml: /stubs/27/response/body: template: column 3: query.a.b: query takes exactly one name, such as query.x or query['x y']
      #|m.yaml: /stubs/28/response/body: template: column 3: header[0]: header takes exactly one name, such as header.x or header['x y']
      #|m.yaml: /stubs/29/response/body: template: column 3: method.x: method has no parts to name
      #|m.yaml: /stubs/30/response/body: template: column 3: bodyText[0]: bodyText has no parts to name
      #|m.yaml: /stubs/31/response/body: template: column 3: the string is not closed
      #|m.yaml: /stubs/32/response/body: template: column 5: a string has only the escapes \', \" and \\
      #|m.yaml: /stubs/33/response/body: template: column 3: a number has no leading zeros
      #|m.yaml: /stubs/34/response/body: template: column 3: expected digits after the decimal point
      #|m.yaml: /stubs/35/response/body: template: column 10: == and != are allowed only in the condition of $if
      #|m.yaml: /stubs/36/response/body: template: column 3: !, == and != are allowed only in the condition of $if
      #|m.yaml: /stubs/37/response/body: template: column 9: range() takes integers from -9007199254740991 to 9007199254740991, not "1"
      #|m.yaml: /stubs/38/response/body: template: column 3: range(1, 1001) gives 1001 values; range gives at most 1000
      #|m.yaml: /stubs/39/response/body: template: column 3: number() takes 1 argument, not 0
      #|m.yaml: /stubs/40/response/body: template: column 3: json() takes 1 argument, not 2
      #|m.yaml: /stubs/41/response/body: template: column 8: an index is an integer from 0 to 999999999
      #|m.yaml: /stubs/42/response/body: template: column 8: expected an index or a quoted name in [ ], found "}"
      #|m.yaml: /stubs/43/response/body: template: column 12: expected ], found "}"
      #|m.yaml: /stubs/44/response/body: template: column 3: expected a number
      #|m.yaml: /stubs/45/response/body: template: column 3: expected digits in the exponent
      #|m.yaml: /stubs/46/response/body: template: column 4: expected the number to end, found "x"
    ),
  )
  // range() with one argument and with three, as number() with none and
  // json() with two above: templates.md, Errors when loading, checks "the
  // number of arguments of each call" when the files are loaded, and
  // template-helpers.md, Conversions, gives range two, `range(a, b)`. The
  // column is the call's first character, by the sentence quoted above.
  // (#502)
  // The words of `<helper>() takes <n> arguments, not <m>`, here as in the
  // lines above, are the code's, which the maintainer confirmed as the
  // code has them on 2026-12-17 (#332).
  inspect(
    template_problems(
      ["${range(1)}", "${range(1, 2, 3)}"]
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 3: range() takes 2 arguments, not 1
      #|m.yaml: /stubs/1/response/body: template: column 3: range() takes 2 arguments, not 3
    ),
  )
  // number() of a literal that is no number, alone and as the alternative
  // of a fallback, as the other helpers that take a number report it:
  // template-helpers.md, How helpers read their arguments. (#552)
  inspect(
    template_problems(
      ["${number('abc')}", "${number(query.n ?? true)}", "${number('7')}"]
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 10: number(): argument 1 must be a number, or a string that is one, not "abc"
      #|m.yaml: /stubs/1/response/body: template: column 10: number(): argument 1 must be a number, or a string that is one, not true
    ),
  )
  // A call of a fake helper that smock does not have, whose name after the
  // dot is one letter, is an unknown helper as `${fake.phone()}` is above:
  // templates.md, Errors when loading, checks "every name, loop variable
  // and helper" when the files are loaded, and gives the line
  // `template: column 3: unknown helper "fake.phone": not one of the
  // helpers smock has`, at the call's first character by the sentence
  // quoted above. template-helpers.md, Fake data, has no `fake.x`. (#508)
  inspect(
    template_problems(
      templated(0, "body: \{Json::string("${fake.x()}").stringify()}"),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 3: unknown helper "fake.x": not one of the helpers smock has
    ),
  )
  // A fake helper called with one argument too many or too few is a load
  // error: templates.md, Errors when loading, checks "the number of
  // arguments of each call" when the files are loaded, at the call's first
  // character by the sentence quoted above. template-helpers.md, Fake
  // data, gives fake.uuid(), fake.bool(), fake.word(), fake.firstName(),
  // fake.lastName(), fake.name() and fake.email() no argument, fake.hex(n)
  // and fake.words(n) one, and fake.decimal(min, max, places) three.
  // (#509)
  // No document gives the words of these messages, `<helper>() takes
  // <what>, not <n>`: each line is whole, as the code has it, since the
  // maintainer confirmed the words on 2026-12-17 (#332).
  inspect(
    template_problems(
      [
        "${fake.uuid(1)}", "${fake.bool(true)}", "${fake.word(1)}", "${fake.firstName('a')}",
        "${fake.lastName('a')}", "${fake.name(null)}", "${fake.email('a')}", "${fake.hex()}",
        "${fake.hex(8, 9)}", "${fake.words()}", "${fake.words(2, 3)}", "${fake.decimal(1, 2)}",
        "${fake.decimal(1, 2, 2, 4)}",
      ]
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 3: fake.uuid() takes no arguments, not 1
      #|m.yaml: /stubs/1/response/body: template: column 3: fake.bool() takes no arguments, not 1
      #|m.yaml: /stubs/2/response/body: template: column 3: fake.word() takes no arguments, not 1
      #|m.yaml: /stubs/3/response/body: template: column 3: fake.firstName() takes no arguments, not 1
      #|m.yaml: /stubs/4/response/body: template: column 3: fake.lastName() takes no arguments, not 1
      #|m.yaml: /stubs/5/response/body: template: column 3: fake.name() takes no arguments, not 1
      #|m.yaml: /stubs/6/response/body: template: column 3: fake.email() takes no arguments, not 1
      #|m.yaml: /stubs/7/response/body: template: column 3: fake.hex() takes 1 argument, not 0
      #|m.yaml: /stubs/8/response/body: template: column 3: fake.hex() takes 1 argument, not 2
      #|m.yaml: /stubs/9/response/body: template: column 3: fake.words() takes 1 argument, not 0
      #|m.yaml: /stubs/10/response/body: template: column 3: fake.words() takes 1 argument, not 2
      #|m.yaml: /stubs/11/response/body: template: column 3: fake.decimal() takes 3 arguments, not 2
      #|m.yaml: /stubs/12/response/body: template: column 3: fake.decimal() takes 3 arguments, not 4
    ),
  )
  // fake.decimal(min, max, places) gives "A number from `min` to `max`"
  // (template-helpers.md, Fake data), so a minimum above the maximum is a
  // load error, as `${fake.int(5, 1)}` is above, at the call's first
  // character: the call is wrong as a whole. A minimum equal to the
  // maximum loads. templates.md, Errors when loading, checks "the kinds
  // and bounds of its literal arguments" when the files are loaded.
  // (#509)
  // Fake data states the rule since the maintainer chose its sentence on
  // 2026-12-17 (#332): "For `fake.int` and `fake.decimal`, `min` must not
  // exceed `max`: a call where it does, such as `fake.int(5, 1)`, is an error
  // when the files are loaded." No document gives the message's words,
  // `<helper>(): the minimum <min> exceeds the maximum <max>`: the line is
  // whole, as the code has it, since the maintainer confirmed the words on
  // the same day.
  inspect(
    template_problems(
      ["${fake.decimal(1, 1, 2)}", "${fake.decimal(5, 1, 2)}"]
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/1/response/body: template: column 3: fake.decimal(): the minimum 5 exceeds the maximum 1
    ),
  )
  // fake.pick takes "1 to 100 literals" (template-helpers.md, Fake data):
  // a call of 100 loads, and one of 101 is a load error at the call's
  // first character, as `${fake.pick()}` is above; templates.md, Errors
  // when loading, checks "the number of arguments of each call" when the
  // files are loaded. (#509)
  // No document gives the message's words, `fake.pick() takes 1 to 100
  // literals, not <n>`: the line is whole, as the code has it, since the
  // maintainer confirmed the words on 2026-12-17 (#332).
  let pick = (n : Int32) => {
    "${fake.pick(\{Array::makei(n, i => i.to_string()).join(", ")})}"
  }
  inspect(
    template_problems(
      [pick(100), pick(101)]
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/1/response/body: template: column 3: fake.pick() takes 1 to 100 literals, not 101
    ),
  )
  // Two load errors whose words and columns no document gives, which the
  // maintainer confirmed as the code has them on 2026-12-17 (#332). A number
  // with a leading zero is reported at its first character, as templates.md,
  // Errors when loading, has it: "For a literal that is not well-formed,
  // such as the number `1e` in `${1e}`, the column is the literal's first
  // character". A `.` with no name after it, also when `(` follows, is
  // reported at the character after the dot.
  inspect(
    template_problems(
      ["${01}", "${body.(1)}", "${body. (1)}"]
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 3: a number has no leading zeros
      #|m.yaml: /stubs/1/response/body: template: column 8: expected a name after .
      #|m.yaml: /stubs/2/response/body: template: column 8: expected a name after .
    ),
  )
  // The value past an end of each range of integers that a fake helper's
  // literal arguments take and that the lines above leave out. templates.md,
  // Errors when loading, checks "the kinds and bounds of its literal
  // arguments" when the files are loaded, and gives the column of such a
  // problem, here as in the lines above: "For an argument of the wrong kind
  // or out of its bounds, such as the `0` in `${fake.hex(0)}`, it is the
  // argument's first character", a sentence that the maintainer added on
  // 2026-12-24 (#332). template-helpers.md, Fake data, gives the ranges:
  // - `fake.hex(n)`, "`n` from 1 to 64": 0 (65 is above).
  // - `fake.words(n)`, "`n` from 1 to 100": 101 (0 is above).
  // - `fake.int(min, max)`, "integer literals from -(2^53 - 1) to
  //   2^53 - 1": -2^53 and 2^53.
  // - `fake.decimal(min, max, places)`, "integer literals from -10^9
  //   to 10^9": 10^9 + 1 (-10^9 - 1 is above).
  // - its "`places` from 1 to 6": 0 (7 is above).
  // The words of `<helper>(): argument <n> must be an integer literal from
  // <min> to <max>` are the code's, a form which the maintainer confirmed
  // as the code has it on 2026-12-17, for toFixed's places (#332).
  inspect(
    template_problems(
      [
        "${fake.hex(0)}", "${fake.words(101)}", "${fake.int(-9007199254740992, 0)}",
        "${fake.int(0, 9007199254740992)}", "${fake.decimal(0, 1000000001, 2)}",
        "${fake.decimal(1, 2, 0)}",
      ]
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 12: fake.hex(): argument 1 must be an integer literal from 1 to 64
      #|m.yaml: /stubs/1/response/body: template: column 14: fake.words(): argument 1 must be an integer literal from 1 to 100
      #|m.yaml: /stubs/2/response/body: template: column 12: fake.int(): argument 1 must be an integer literal from -9007199254740991 to 9007199254740991
      #|m.yaml: /stubs/3/response/body: template: column 15: fake.int(): argument 2 must be an integer literal from -9007199254740991 to 9007199254740991
      #|m.yaml: /stubs/4/response/body: template: column 19: fake.decimal(): argument 2 must be an integer literal from -1000000000 to 1000000000
      #|m.yaml: /stubs/5/response/body: template: column 22: fake.decimal(): argument 3 must be an integer literal from 1 to 6
    ),
  )
  // A `)` where an expression starts, and a call that the text ends in.
  // templates.md: "`${ expr }` inserts a value" (Inserting values), and
  // Errors when loading: "For a message that says what it found, such as
  // `expected } to end the ${, found "q"`, it is the character found",
  // column 3 of the first. The second finds no character, and no document
  // says at what column that is: here the one after the last character, as
  // in the line of `body.a ==`, `expected a value, found the end`, in the
  // test of structured templates below.
  // No document gives the words of `expected a value, found ")"` and
  // `expected , or ), found the end` either. They and that column are the
  // code's, which the maintainer confirmed as the code has them on
  // 2026-12-24 (#332).
  inspect(
    template_problems(
      ["${)}", "${len(body.a"]
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 3: expected a value, found ")"
      #|m.yaml: /stubs/1/response/body: template: column 13: expected , or ), found the end
    ),
  )
  // A character that is not ASCII where the `}` of `${body.one}`, the end
  // of a condition or a value is expected. templates.md, Errors when
  // loading: "After a character that is not ASCII, a message that says
  // what it found gives its code point, as in `found "あ" (U+3042)`".
  // The maintainer decided the form on 2026-12-24 (#332) for the bug #545:
  // `U+` and at least four upper-case hexadecimal digits. The characters are
  // the bug's, but for U+000C, with U+3042, the sentence's, U+0080, the first
  // that is not ASCII, and U+1F600, whose code point has five digits. U+0085
  // and U+2028 keep the escape that a problem's line has for them; U+007F,
  // the last ASCII character, and U+000B are written as before, by their
  // escape alone. The column is the character's. Each character is shown here
  // as <c>, and is given by a YAML escape.
  let found = [
    ("\\xA0", '\u{a0}'),
    ("\\u3042", '\u{3042}'),
    ("\\u3000", '\u{3000}'),
    ("\\uFEFF", '\u{feff}'),
    ("\\u200B", '\u{200b}'),
    ("\\x80", '\u{80}'),
    ("\\x9B", '\u{9b}'),
    ("\\U0001F600", '\u{1f600}'),
    ("\\x85", '\u{85}'),
    ("\\u2028", '\u{2028}'),
    ("\\x7F", '\u{7f}'),
    ("\\x0B", '\u{b}'),
  ]
  let line = (members : String, c : Char) => {
    template_problems(templated(0, members)).replace_all(
      old=c.to_string(),
      new="<c>",
    )
  }
  inspect(
    found
    .map(entry => line("body: \"${body.one\{entry.0}}\"", entry.1))
    .join("\n"),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "<c>" (U+00A0)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "<c>" (U+3042)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "<c>" (U+3000)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "<c>" (U+FEFF)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "<c>" (U+200B)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "<c>" (U+0080)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "<c>" (U+009B)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "<c>" (U+1F600)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "\u{85}" (U+0085)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "\u{2028}" (U+2028)
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "\u{7f}"
      #|m.yaml: /stubs/0/response/body: template: column 11: expected } to end the ${, found "\u{0b}"
    ),
  )
  inspect(
    [
      line("json: { $if: \"body.one\\xA0== 1\", then: 1, else: 2 }", '\u{a0}'),
      line("body: \"${\\u3042}\"", '\u{3042}'),
    ].join("\n"),
    content=(
      #|m.yaml: /stubs/0/response/json/$if: template: column 9: expected the expression to end, found "<c>" (U+00A0)
      #|m.yaml: /stubs/0/response/body: template: column 3: expected a value, found "<c>" (U+3042)
    ),
  )
}

///|
test "a string helper with a wrong number of arguments, or a literal argument of the wrong kind, is reported when loading; so is a bad step after a call" {
  let bodies = [
    "${concat(query.a)}", "${padStart(query.n, 'six')}", "${concat(null, 'a')}",
    "${len()}", "${len(null)}", "${padEnd(query.n, 1.5)}", "${padStart(query.n, 6, null)}",
    "${padStart(query.n, query.w ?? true)}", "${len('a', 'b')}", "${range(1, 3)[x]}",
    "${concat('a', 'b').}", "${len(query.a)}",
  ]
  inspect(
    template_problems(
      bodies
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 3: concat() takes 2 to 100 arguments, not 1
      #|m.yaml: /stubs/1/response/body: template: column 21: padStart(): argument 2 must be an integer, or a string that is one, not "six"
      #|m.yaml: /stubs/2/response/body: template: column 10: concat(): argument 1 must be a string, a number or a boolean, not null
      #|m.yaml: /stubs/3/response/body: template: column 3: len() takes 1 argument, not 0
      #|m.yaml: /stubs/4/response/body: template: column 7: len(): argument 1 must be a string, a number, a boolean or an array, not null
      #|m.yaml: /stubs/5/response/body: template: column 19: padEnd(): argument 2 must be an integer, or a string that is one, not 1.5
      #|m.yaml: /stubs/6/response/body: template: column 24: padStart(): argument 3 must be a string, a number or a boolean, not null
      #|m.yaml: /stubs/7/response/body: template: column 21: padStart(): argument 2 must be an integer, or a string that is one, not true
      #|m.yaml: /stubs/8/response/body: template: column 3: len() takes 1 argument, not 2
      #|m.yaml: /stubs/9/response/body: template: column 15: expected an index or a quoted name in [ ], found "x"
      #|m.yaml: /stubs/10/response/body: template: column 20: expected a name after .
    ),
  )
}

///|
test "substr, indexOf, includes, replace, replaceAll, split and join with a wrong number of arguments, or a literal argument of the wrong kind, are reported when loading" {
  let bodies = [
    "${substr('abc')}", "${substr('abc', 'x')}", "${indexOf('abc', 'b', 1.5)}", "${includes('abc')}",
    "${replace('abc', null, 'B')}", "${replaceAll('abc', 'b')}", "${split(query.ids)}",
    "${split(query.ids, null)}", "${join('a,b', ',')}", "${join(body.tags ?? 'none', ',')}",
    "${join(body.tags, ',', '|')}", "${json(split(query.ids, ','))}",
  ]
  inspect(
    template_problems(
      bodies
      .mapi((i, body) => templated(i, "body: \{Json::string(body).stringify()}"))
      .join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: column 3: substr() takes 2 or 3 arguments, not 1
      #|m.yaml: /stubs/1/response/body: template: column 17: substr(): argument 2 must be an integer, or a string that is one, not "x"
      #|m.yaml: /stubs/2/response/body: template: column 23: indexOf(): argument 3 must be an integer, or a string that is one, not 1.5
      #|m.yaml: /stubs/3/response/body: template: column 3: includes() takes 2 arguments, not 1
      #|m.yaml: /stubs/4/response/body: template: column 18: replace(): argument 2 must be a string, a number or a boolean, not null
      #|m.yaml: /stubs/5/response/body: template: column 3: replaceAll() takes 3 arguments, not 2
      #|m.yaml: /stubs/6/response/body: template: column 3: split() takes 2 arguments, not 1
      #|m.yaml: /stubs/7/response/body: template: column 20: split(): argument 2 must be a string, a number or a boolean, not null
      #|m.yaml: /stubs/8/response/body: template: column 8: join(): argument 1 must be an array, not "a,b"
      #|m.yaml: /stubs/9/response/body: template: column 8: join(): argument 1 must be an array, not "none"
      #|m.yaml: /stubs/10/response/body: template: column 3: join() takes 2 arguments, not 3
    ),
  )
}

///|
test "a template of several lines is reported with the line and the column of the problem, and a body file with the pointer of bodyFile" {
  inspect(
    template_problems(
      (
        #|  - id: inline
        #|    mock: m
        #|    response:
        #|      status: 200
        #|      template: true
        #|      body: |
        #|        Hello,
        #|          ${query.name ?? 'guest}
        #|  - id: from-file
        #|    mock: m
        #|    response: { status: 200, template: true, bodyFile: pages/hello.html }
        #|  - id: binary
        #|    mock: m
        #|    response: { status: 200, template: true, bodyFile: logo.png }
        #|  - id: binary-static
        #|    mock: m
        #|    response: { status: 200, bodyFile: logo.png }
      ),
      body_files=[
        (
          "pages/hello.html", b"<h1>\n  ${fake.name()}\n  ${fake.nickname()}\n</h1>\n",
        ),
        ("logo.png", b"\x89PNG\r\n\x1a\n${x}"),
      ],
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: line 2, column 19: the string is not closed
      #|m.yaml: /stubs/1/response/bodyFile: template: line 3, column 5: unknown helper "fake.nickname": not one of the helpers smock has
      #|m.yaml: /stubs/2/response/bodyFile: template: the body file is not UTF-8, so it cannot be a template
    ),
  )
  // templates.md, Errors when loading: the message "gives the column of
  // the problem in a text with no line feed, or its line and column in a
  // text with one"; for an unknown helper the column "is the first
  // character of ... the call", as in its example `template: column 3:
  // unknown helper "fake.phone": not one of the helpers smock has`. A
  // text of two lines, written with \n in a YAML string, has a line feed,
  // whichever of its lines the problem is on. (#514)
  inspect(
    template_problems(
      (
        #|  - { id: s0, mock: m, response: { status: 200, template: true, body: "Hello,\n${fake.phone()}" } }
        #|  - { id: s1, mock: m, response: { status: 200, template: true, body: "${fake.phone()}\nHello," } }
      ),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: line 2, column 3: unknown helper "fake.phone": not one of the helpers smock has
      #|m.yaml: /stubs/1/response/body: template: line 1, column 3: unknown helper "fake.phone": not one of the helpers smock has
    ),
  )
  // templates.md, Errors when loading: "A line feed is the last character
  // of the line it ends, so a problem at a line feed, such as a `.`
  // followed by one, is on that line, at the line feed's own column.",
  // the sentence that the maintainer chose on 2026-12-20 (#332). The body,
  // written with \n in a YAML string, is `${body.`, a line feed and `}`, and
  // its problem is at that line feed, the eighth character of line 1: a `.`
  // with no name after it is reported at the character after the dot, as the
  // maintainer confirmed on 2026-12-17 (#332).
  inspect(
    template_problems(
      (
        #|  - { id: s0, mock: m, response: { status: 200, template: true, body: "${body.\n}" } }
      ),
    ),
    content=(
      #|m.yaml: /stubs/0/response/body: template: line 1, column 8: expected a name after .
    ),
  )
}

///|
test "a header value is a text template, but Content-Type is never templated" {
  inspect(
    template_problems(
      [
        templated(0, "headers: { X-A: \"${query.}\", X-B: \"${query.b}\" }"),
        templated(1, "headers: { Content-Type: \"text/${query.type}\" }"),
        templated(2, "headers: { content-type: \"text/plain; a=$${b}\" }"),
        templated(
          3, "headers: { Content-Type: text/plain }, body: \"$x ${query.x}\"",
        ),
      ].join(""),
    ),
    content=(
      #|m.yaml: /stubs/0/response/headers/X-A: template: column 9: expected a name after .
      #|m.yaml: /stubs/1/response/headers/Content-Type: template: Content-Type is never templated, so it cannot contain ${
      #|m.yaml: /stubs/2/response/headers/content-type: template: Content-Type is never templated, so it cannot contain ${
    ),
  )
}

///|
test "each value of a header given an array is its own text template, reported at its own JSON Pointer" {
  inspect(
    template_problems(
      templated(
        0, "headers: { Set-Cookie: [\"a=${query.a}\", \"b=${query.}\", \"c=${\"] }",
      ),
    ),
    content=(
      #|m.yaml: /stubs/0/response/headers/Set-Cookie/1: template: column 11: expected a name after .
      #|m.yaml: /stubs/0/response/headers/Set-Cookie/2: template: column 3: the ${ is not closed
    ),
  )
}

///|
test "a structured template that does not parse is reported at the JSON Pointer of the value, every problem in it" {
  // `x` and `z` give two messages #281's acceptance criteria name: only
  // `loop.index` is under `loop` (templates.md), and `as` is a name. `x`'s
  // message has the form of a reference's error, `<reference>: <reason>`,
  // as `path.x` and `query.a.b` have in the text-template test: the code's
  // form, which the maintainer confirmed on 2026-11-17 (#275). Its column,
  // 3, is where the reference starts, as templates.md, Errors when loading,
  // says: "For an unknown name or helper, or a reference or a call that is
  // wrong as a whole, ..., it is the first character of the reference or
  // the call".
  // `j2` gives a literal as the name in `as`, which templates.md refuses
  // there too: "or `true`, `false` or `null`, which are literals" (#553). No
  // document states the words of its text.
  // Nor does one state the words of 14 more texts below. templates.md and
  // template-helpers.md give the condition of each, such as "Other keys
  // that start with `$` are reserved" and, for `k`, "The name in `as` is
  // ASCII letters, digits, `_` and `-`, starting with a letter or `_`"
  // (Structured templates). The maintainer confirmed the 14 as the code has
  // them on 2026-12-26 (#332):
  // - `a $each needs "as" and "do"`: `b` and `c`;
  // - `an object with "$each" has only ...`: `d`, and `f` for "$if";
  // - `a $if needs "then"`: `e`;
  // - `write the expression of $each without ${ }, ...`: `g`;
  // - `"<name>" cannot be a loop variable: ...`: `h`, `i` and `j`;
  // - `a loop variable is a name of letters, digits, ...`: `k`;
  // - `unknown name "<name>": ...`: `m`, `n1` and the event's `id` and
  //   `data`;
  // - `"$foo" is reserved; ...`: the first key of `o`;
  // - `${ in a key: keys are never templated`: its two keys with a `${`;
  // - `json() is for text templates; ...`: `p`, and `q` for raw();
  // - `== compares with a literal: ...`: `s`;
  // - `expected the expression to end, found "b"`: `t`;
  // - `range(1, 1001) gives 1001 values; ...`: `u`;
  // - `a $if at the root of json needs "else", ...`: the Stubs `root-if`
  //   and `root-if-nested`, and the second event.
  inspect(
    template_problems(
      (
        #|  - id: s
        #|    mock: m
        #|    response:
        #|      status: 200
        #|      template: true
        #|      json:
        #|        a: ${query.}
        #|        b: { $each: body.items, do: 1 }
        #|        c: { $each: body.items, as: i }
        #|        d: { $each: body.items, as: i, do: 1, where: x }
        #|        e: { $if: body.a }
        #|        f: { $if: body.a, then: 1, otherwise: 2 }
        #|        g: { $each: "${body.items}", as: i, do: 1 }
        #|        h: { $each: body.items, as: body, do: 1 }
        #|        i: { $each: body.items, as: loop, do: 1 }
        #|        j: { $each: body.items, as: for, do: 1 }
        #|        j2: { $each: body.items, as: "true", do: 1 }
        #|        k: { $each: body.items, as: "a b", do: 1 }
        #|        l: { $each: 7, as: i, do: 1 }
        #|        m: { $each: body.items, as: i, do: "${i.x} ${j.x}" }
        #|        n1: "${i.x}"
        #|        o: { $foo: 1, $$bar: 2, "a${b}": 3, "$${c}": 4 }
        #|        p: "${json(body)}"
        #|        q: "x ${raw(query.a)}"
        #|        r: { $if: "body.a ==", then: 1 }
        #|        s: { $if: "body.a == body.b", then: 1 }
        #|        t: { $if: "body.a b", then: 1 }
        #|        u: { $each: "range(1, 1001)", as: i, do: 1 }
        #|        v: [ { $if: body.a, then: 1 } ]
        #|        w: { $each: body.items, as: i, do: { $if: "loop.index == 0", then: "${loop.index}" } }
        #|        x: { $each: body.items, as: i, do: "${loop.count}" }
        #|        z: { $each: body.items, as: 5, do: 1 }
        #|  - id: root-if
        #|    mock: m
        #|    response:
        #|      status: 200
        #|      template: true
        #|      json: { $if: body.a, then: 1 }
        #|  - id: root-if-nested
        #|    mock: m
        #|    response:
        #|      status: 200
        #|      template: true
        #|      json: { $if: body.a, then: { $if: body.b, then: 1 }, else: 2 }
        #|  - id: event
        #|    mock: m
        #|    response:
        #|      status: 200
        #|      template: true
        #|      events:
        #|        - { event: "${query.}", id: "${x}", data: "${y}" }
        #|        - { json: { $if: body.a, then: 1 } }
        #|  - id: too-many-iterations
        #|    mock: m
        #|    response:
        #|      status: 200
        #|      template: true
        #|      json:
        #|        $each: range(1, 101)
        #|        as: i
        #|        do: { $each: "range(1, 100)", as: j, do: "${i}.${j}" }
      ),
    ),
    content=(
      #|m.yaml: /stubs/0/response/json/a: template: column 9: expected a name after .
      #|m.yaml: /stubs/0/response/json/b: template: a $each needs "as" and "do"
      #|m.yaml: /stubs/0/response/json/c: template: a $each needs "as" and "do"
      #|m.yaml: /stubs/0/response/json/d/where: template: an object with "$each" has only "$each", "as", "do"
      #|m.yaml: /stubs/0/response/json/e: template: a $if needs "then"
      #|m.yaml: /stubs/0/response/json/f/otherwise: template: an object with "$if" has only "$if", "then", "else"
      #|m.yaml: /stubs/0/response/json/g/$each: template: column 1: write the expression of $each without ${ }, such as $each: body.items
      #|m.yaml: /stubs/0/response/json/h/as: template: "body" cannot be a loop variable: it is a request field, env, vars, data, loop or a reserved word
      #|m.yaml: /stubs/0/response/json/i/as: template: "loop" cannot be a loop variable: it is a request field, env, vars, data, loop or a reserved word
      #|m.yaml: /stubs/0/response/json/j/as: template: "for" cannot be a loop variable: it is a request field, env, vars, data, loop or a reserved word
      #|m.yaml: /stubs/0/response/json/j2/as: template: "true" cannot be a loop variable: in an expression it is a literal
      #|m.yaml: /stubs/0/response/json/k/as: template: a loop variable is a name of letters, digits, _ and -, starting with a letter or _
      #|m.yaml: /stubs/0/response/json/l/$each: template: "$each" must be a string
      #|m.yaml: /stubs/0/response/json/m/do: template: column 10: unknown name "j": not a request field, a loop variable or a helper
      #|m.yaml: /stubs/0/response/json/n1: template: column 3: unknown name "i": not a request field, a loop variable or a helper
      #|m.yaml: /stubs/0/response/json/o/$foo: template: "$foo" is reserved; write $$foo for a key that starts with $
      #|m.yaml: /stubs/0/response/json/o/a${b}: template: ${ in a key: keys are never templated
      #|m.yaml: /stubs/0/response/json/o/$${c}: template: ${ in a key: keys are never templated
      #|m.yaml: /stubs/0/response/json/p: template: column 3: json() is for text templates; in json, smock writes and escapes every value itself
      #|m.yaml: /stubs/0/response/json/q: template: column 5: raw() is for text templates; in json, smock writes and escapes every value itself
      #|m.yaml: /stubs/0/response/json/r/$if: template: column 10: expected a value, found the end
      #|m.yaml: /stubs/0/response/json/s/$if: template: column 11: == compares with a literal: a string, a number, true, false or null
      #|m.yaml: /stubs/0/response/json/t/$if: template: column 8: expected the expression to end, found "b"
      #|m.yaml: /stubs/0/response/json/u/$each: template: column 1: range(1, 1001) gives 1001 values; range gives at most 1000
      #|m.yaml: /stubs/0/response/json/x/do: template: column 3: loop.count: loop has only loop.index
      #|m.yaml: /stubs/0/response/json/z/as: template: "as" must be a string
      #|m.yaml: /stubs/1/response/json: template: a $if at the root of json needs "else", so that it always gives a value
      #|m.yaml: /stubs/2/response/json/then: template: a $if at the root of json needs "else", so that it always gives a value
      #|m.yaml: /stubs/3/response/events/0/event: template: column 9: expected a name after .
      #|m.yaml: /stubs/3/response/events/0/id: template: column 3: unknown name "x": not a request field, a loop variable or a helper
      #|m.yaml: /stubs/3/response/events/0/data: template: column 3: unknown name "y": not a request field, a loop variable or a helper
      #|m.yaml: /stubs/3/response/events/1/json: template: a $if at the root of json needs "else", so that it always gives a value
      #|m.yaml: /stubs/4/response/json: template: its loops run at least 10201 times; one response runs at most 10000 loop iterations
    ),
  )
  // A loop over an empty literal range runs no iteration (template-helpers.md,
  // Conversions: range gives "none when `a > b`"). So beside one, loops over
  // literal ranges that always run 10,000 times in all, 1000 outer
  // iterations and 9 inner ones in each, are within the bound, and one
  // iteration more is past it, when the files are loaded (templates.md:
  // "one response runs at most 10,000 loop iterations in all", and "Bounds
  // that literals give are checked when the files are loaded"). (#502)
  // The words of `template: its loops run at least <n> times; one
  // response runs at most 10000 loop iterations`, here as for 10201
  // above, are the code's, which the maintainer confirmed as the code has
  // them on 2026-12-17 (#332).
  let empty = "{ $each: \"range(3, 1)\", as: i, do: 1 }"
  let ten_thousand = "{ $each: \"range(1, 1000)\", as: i, do: { $each: \"range(1, 9)\", as: j, do: 1 } }"
  let one = "{ $each: \"range(1, 1)\", as: i, do: 1 }"
  inspect(
    [
      template_problems(templated(0, "json: [\{empty}, \{ten_thousand}]")),
      template_problems(
        templated(0, "json: [\{empty}, \{ten_thousand}, \{one}]"),
      ),
    ].join("\n"),
    content=(
      #|valid
      #|m.yaml: /stubs/0/response/json: template: its loops run at least 10001 times; one response runs at most 10000 loop iterations
    ),
  )
  // templates.md: `loop.index` is "The position in the innermost `$each`",
  // so outside every `$each` it names nothing, in a value as in a `$if`'s
  // condition. Errors when loading: "These are checked when the files are
  // loaded: every name, loop variable and helper", at "the first character
  // of the reference": column 3 of "${loop.index}", and column 1 of a
  // condition, written without ${ }. (#513)
  // The words of the message, `loop.index is only inside $each`, as in a
  // text template in the first test, are the code's, which the maintainer
  // confirmed as the code has them on 2026-12-17 (#332).
  inspect(
    template_problems(
      templated(
        0, "json: { a: \"${loop.index}\", b: { $if: \"loop.index == 0\", then: 1 } }",
      ),
    ),
    content=(
      #|m.yaml: /stubs/0/response/json/a: template: column 3: loop.index is only inside $each
      #|m.yaml: /stubs/0/response/json/b/$if: template: column 1: loop.index is only inside $each
    ),
  )
  // A $if without else whose `then` holds no loop runs no loop iteration,
  // whichever way its condition goes (templates.md, Structured templates:
  // "Without `else`, a false condition leaves the member or the array
  // element out"). So beside loops over literal ranges that always run
  // 10,000 times in all, every response runs exactly 10,000, within "one
  // response runs at most 10,000 loop iterations in all", and the file
  // loads. (#513)
  inspect(
    template_problems(
      templated(0, "json: [{ $if: body.a, then: 1 }, \{ten_thousand}]"),
    ),
    content="valid",
  )
  // A condition "is true when the value is present and neither `null` nor
  // `false`" (templates.md, Structured templates), so the literal `true`
  // always is, and a $if on it always gives `then`. With `then` holding no
  // loop, every response runs no loop iteration, though `else` holds loops
  // over literal ranges of 10,001 iterations in all: no response passes
  // "at most 10,000 loop iterations in all", and the file loads. (#513)
  // Missing values and render errors says how loops count when the files
  // are loaded since the maintainer chose its sentence on 2026-12-17 (#332):
  // "a `$if` counts its branch with fewer iterations, whatever its condition,
  // or none without `else`". Here `then` counts none, so the $if counts none.
  inspect(
    template_problems(
      templated(
        0,
        "json: { $if: \"true\", then: 1, else: [\{ten_thousand}, \{one}] }",
      ),
    ),
    content="valid",
  )
  // Loops over literal ranges that always run, nested seven deep, 10
  // iterations of the outer one and 1000 of each of the six inside it, run
  // more than 10^19 iterations in all: past "one response runs at most
  // 10,000 loop iterations in all", which "Bounds that literals give are
  // checked when the files are loaded" makes a load error, at the `json`
  // whose loops they are. (#513)
  // The count stops growing at 2^40, so the message gives at least
  // 1099511627776 times: the whole line as the code has it, which the
  // maintainer confirmed on 2026-12-17 (#332).
  let mut nested = "1"
  for name in ["g", "f", "e", "d", "c", "b"] {
    nested = "{ $each: \"range(1, 1000)\", as: \{name}, do: \{nested} }"
  }
  let problems = template_problems(
    templated(0, "json: { $each: \"range(1, 10)\", as: a, do: \{nested} }"),
  )
  inspect(
    problems,
    content=(
      #|m.yaml: /stubs/0/response/json: template: its loops run at least 1099511627776 times; one response runs at most 10000 loop iterations
    ),
  )
}

///|
test "cookie takes exactly one name, as query does, and a loop variable cannot be named cookie" {
  inspect(
    template_problems(
      (
        #|  - id: s
        #|    mock: m
        #|    response:
        #|      status: 200
        #|      template: true
        #|      headers: { X-Session: "${cookie}" }
        #|      json:
        #|        a: ${cookie.a.b}
        #|        b: ${cookie[0]}
        #|        c: "${cookie['a'] ?? cookie}"
        #|        d: { $each: cookie, as: c, do: "${c}" }
        #|        e: { $each: cookie.theme, as: cookie, do: "${cookie}" }
        #|        f: { $each: body.items, as: Cookie, do: "${Cookie.name}" }
        #|        g: "${cookie.a} ${cookie['a b']} ${cookie.A-b_1}"
      ),
    ),
    content=(
      #|m.yaml: /stubs/0/response/headers/X-Session: template: column 3: cookie: cookie takes exactly one name, such as cookie.x or cookie['x y']
      #|m.yaml: /stubs/0/response/json/a: template: column 3: cookie.a.b: cookie takes exactly one name, such as cookie.x or cookie['x y']
      #|m.yaml: /stubs/0/response/json/b: template: column 3: cookie[0]: cookie takes exactly one name, such as cookie.x or cookie['x y']
      #|m.yaml: /stubs/0/response/json/c: template: column 18: cookie: cookie takes exactly one name, such as cookie.x or cookie['x y']
      #|m.yaml: /stubs/0/response/json/d/$each: template: column 1: cookie: cookie takes exactly one name, such as cookie.x or cookie['x y']
      #|m.yaml: /stubs/0/response/json/e/as: template: "cookie" cannot be a loop variable: it is a request field, env, vars, data, loop or a reserved word
    ),
  )
}

///|
/// A response whose templates have a problem in each kind of field.
let broken_response : String =
  #|{ "status": 200, "template": true,
  #|  "headers": { "X-A": "${query.}", "Content-Type": "text/${x}" },
  #|  "json": { "a": "${fake.nope()}", "b": { "$each": "body.items" },
  #|    "c": "${concat(query.a)}", "d": "${padStart(query.n, 'six')}" } }

///|
test "an Ephemeral Stub's templates are parsed when it is added, with the messages a Stub in a Definition file gets" {
  let file_problems = template_problems(
    "  - { id: s, mock: m, response: \{broken_response.replace_all(old="\n", new="")} }\n",
  )
  let h = harness([("m.yaml", "mocks:\n  - name: m\n")])
  let ephemeral_problems = try
    h.engine.add_ephemeral_stub(
      mock="m",
      session=None,
      @json.parse("{ \"response\": \{broken_response} }"),
    )
  catch {
    @engine.AdminError::InvalidStub(problems) =>
      problems.map(problem => problem.to_string()).join("\n")
    err => @debug.to_string(err)
  } noraise {
    added => "added \{added.id}"
  }
  inspect(
    "Definition file:\n\{file_problems}\nEphemeral Stub:\n\{ephemeral_problems}",
    content=(
      #|Definition file:
      #|m.yaml: /stubs/0/response/headers/X-A: template: column 9: expected a name after .
      #|m.yaml: /stubs/0/response/headers/Content-Type: template: Content-Type is never templated, so it cannot contain ${
      #|m.yaml: /stubs/0/response/json/a: template: column 3: unknown helper "fake.nope": not one of the helpers smock has
      #|m.yaml: /stubs/0/response/json/b: template: a $each needs "as" and "do"
      #|m.yaml: /stubs/0/response/json/c: template: column 3: concat() takes 2 to 100 arguments, not 1
      #|m.yaml: /stubs/0/response/json/d: template: column 21: padStart(): argument 2 must be an integer, or a string that is one, not "six"
      #|Ephemeral Stub:
      #|/response/headers/X-A: template: column 9: expected a name after .
      #|/response/headers/Content-Type: template: Content-Type is never templated, so it cannot contain ${
      #|/response/json/a: template: column 3: unknown helper "fake.nope": not one of the helpers smock has
      #|/response/json/b: template: a $each needs "as" and "do"
      #|/response/json/c: template: column 3: concat() takes 2 to 100 arguments, not 1
      #|/response/json/d: template: column 21: padStart(): argument 2 must be an integer, or a string that is one, not "six"
    ),
  )
}

///|
test "an Ephemeral Stub with templates renders them for each request of its Session" {
  let h = harness([("m.yaml", "mocks:\n  - name: m\n")])
  let added = h.engine.add_ephemeral_stub(
    mock="m",
    session=Some("test-a"),
    @json.parse(
      (
        #|{ "response": { "status": 200, "template": true,
        #|  "json": { "hello": "${query.name ?? 'world'}", "session": "${header.baggage}" } } }
      ),
    ),
  )
  inspect(added.id, content="eph-1")
  inspect(
    response(
      h.send(
        "GET",
        "/?name=Ada",
        headers=[("baggage", "smock-session=test-a")],
        session="test-a",
      ),
    ),
    content=(
      #|200
      #|Content-Type: application/json
      #|Smock-Mock: m; via=default
      #|{"hello":"Ada","session":"smock-session=test-a"}
    ),
  )
}

///|
test "a reload whose new set has a template error keeps the current snapshot and reports the error" {
  let h = harness([get_user_example])
  let served = h.engine.status().digest
  let result = h.engine.reload(
    {
      files: [
        (
          "users.yaml",
          @utf8.encode(
            get_user_example.1.replace(old="${path[1]}", new="${path[}"),
          ),
        ),
      ],
      body_files: [],
    },
    at=1_791_815_460_000L,
  )
  inspect(
    "\{@debug.to_string(result.result)}, serving \{h.engine.status().digest == served}\n\{result.errors.map(e => e.to_string()).join("\n")}",
    content=(
      #|Failed, serving true
      #|users.yaml: /stubs/0/response/json/id: template: column 8: expected an index or a quoted name in [ ], found "}"
    ),
  )
  inspect(
    response(h.send("GET", "/users/7")),
    content=(
      #|200
      #|X-Request-Id: none
      #|Content-Type: application/json
      #|Smock-Mock: users; via=default
      #|{"id":"7","lang":"en","requestId":"none"}
    ),
  )
}
