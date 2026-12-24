// Tests of the helpers that read the pinned Unicode data (`uppercase`,
// `lowercase` and `trim`), through the template package's public
// interface. They run on native and on wasm-gc, and give the same output on
// both.

///|
/// A request whose query and body hold text with White_Space beyond ASCII,
/// text without case, and the other kinds of JSON values.
let spaced : @template.Input = {
  meth: "GET",
  path: "/",
  query: [
    ("n", "42"),
    ("name", "\u{3000}Ann "),
    ("lines", "\t\n Ann Lee \r\n"),
    ("nbsp", "\u{A0}Ann\u{A0}"),
    (
      "others", "\u{85}\u{1680}\u{2000}\u{200A}\u{2028}\u{2029}\u{202F}\u{205F}x\u{B}\u{C}",
    ),
    ("zero", "\u{200B}x\u{FEFF}"),
    ("mongolian", "\u{180E}x"),
    ("blank", " \u{3000}\t"),
    ("emoji", " 👍🏽 "),
  ],
  headers: [],
  body: @utf8.encode(
    (
      #|{ "code": "straße-ç", "cjk": "日本語", "emoji": "👍🏽", "list": ["a"],
      #|  "none": null, "object": { "a": 1 }, "big": 12345678901234567890 }
    ),
  ),
}

///|
test "uppercase and lowercase map each code point to its simple case, one to one, so ß, which has no upper case of one code point, stays" {
  // docs/definition-files/template-helpers.md, Strings: "Case mapping is
  // the simple one in the Unicode Character Database: each code point maps
  // to one code point", so "`ß`, whose upper case is two letters, stays
  // `ß`, and `İ` becomes `i`". The mappings are fields 12 and 13 (the
  // simple uppercase and lowercase mappings) of UnicodeData.txt of Unicode
  // 18.0.0, where ß, ŉ, ﬀ and ǰ have no uppercase. (#338)
  inspect(
    [
      rendered(
        "${uppercase(body.code)} ${lowercase('STRASSE-Ç')} ${uppercase('ß')}",
        input=spaced,
      ),
      rendered("${uppercase('ŉ ﬀ ǰ')} ${lowercase('İ')}", input=spaced),
    ].join("\n"),
    content=(
      #|STRAßE-Ç strasse-ç ß
      #|ŉ ﬀ ǰ i
    ),
  )
  // UnicodeData.txt of Unicode 18.0.0, fields 12 and 13 (the simple
  // uppercase and lowercase mappings): 0061 a and 007A z, the first and
  // the last small letter of ASCII, have the uppercase 0041 A and 005A Z
  // and no lowercase (its lines 98 and 123); 0041 A and 005A Z have the
  // lowercase 0061 a and 007A z and no uppercase (lines 66 and 91); 0060
  // GRAVE ACCENT and 007B LEFT CURLY BRACKET, beside the small letters,
  // and 0040 COMMERCIAL AT and 005B LEFT SQUARE BRACKET, beside the
  // capitals, have neither (lines 97, 124, 65 and 92). (#338)
  inspect(
    rendered("${uppercase('`azAZ{')} ${lowercase('@AZaz[')}", input=spaced),
    content="`AZAZ{ @azaz[",
  )
  // On both sides of the end of ASCII, 007F DELETE and 0080, controls,
  // have neither mapping (UnicodeData.txt of Unicode 18.0.0, lines 128
  // and 129), so they stay as they are. (#338)
  let ascii_end = { ..spaced, query: [("edge", "\u{7F}\u{80}")], }
  inspect(
    rendered(
      "${uppercase(query.edge)} ${lowercase(query.edge)}",
      input=ascii_end,
    ),
    content="\u{7F}\u{80} \u{7F}\u{80}",
  )
}

///|
test "uppercase and lowercase map letters beyond Latin, in the BMP and beyond it, and leave characters without case as they are" {
  inspect(
    [
      rendered(
        "${uppercase('αβγ ς')} ${lowercase('ΟΔΥΣΣΕΥΣ')}",
        input=spaced,
      ),
      rendered(
        "${uppercase('привет')} ${lowercase('МОСКВА')}",
        input=spaced,
      ),
      rendered(
        "${uppercase('ａｂｃ')} ${lowercase('ＡＢＣ')}",
        input=spaced,
      ),
      rendered(
        "${uppercase('ĀāĂă')} ${lowercase('ĀāĂă')} ${uppercase('ѠѡѢѣ')} ${lowercase('ѠѡѢѣ')}",
        input=spaced,
      ),
      rendered("${uppercase('𐐨')} ${lowercase('𐐀')}", input=spaced),
      rendered(
        "${uppercase('ǅ')} ${lowercase('ǅ')} ${lowercase('K')} ${uppercase('ƛ')}",
        input=spaced,
      ),
      rendered(
        "${uppercase(body.cjk)} ${lowercase(body.emoji)} ${uppercase('123 -_ ½')}",
        input=spaced,
      ),
    ].join("\n"),
    content=(
      #|ΑΒΓ Σ οδυσσευσ
      #|ПРИВЕТ москва
      #|ＡＢＣ ａｂｃ
      #|ĀĀĂĂ āāăă ѠѠѢѢ ѡѡѣѣ
      #|𐐀 𐐨
      #|Ǆ ǆ k Ƛ
      #|日本語 👍🏽 123 -_ ½
    ),
  )
}

///|
test "uppercase and lowercase use no locale: i is I and ı is I, as everywhere" {
  inspect(
    rendered(
      "${uppercase('i')} ${uppercase('ı')} ${lowercase('I')} ${lowercase('İ')}",
      input=spaced,
    ),
    content=(
      #|I I i i
    ),
  )
}

///|
test "trim removes White_Space at both ends, beyond ASCII too, and keeps what is between" {
  inspect(
    [
      rendered(
        "[${trim(query.name)}] [${trim(query.lines)}] [${trim(query.nbsp)}] [${trim(query.others)}]",
        input=spaced,
      ),
      rendered(
        "[${trim(query.blank)}] [${trim('')}] [${trim(query.emoji)}] [${trim(' a b ')}]",
        input=spaced,
      ),
    ].join("\n"),
    content=(
      #|[Ann] [Ann Lee] [Ann] [x]
      #|[] [] [👍🏽] [a b]
    ),
  )
  // template-helpers.md, Strings: `trim(s)` gives "`s` without
  // White_Space at either end", so White_Space at one end alone goes as
  // well: a space (0020) or a tab (0009) before the text, an ideographic
  // space (3000) or a line feed (000A) after it, each White_Space in
  // PropList.txt of Unicode 18.0.0. (#512)
  let one_end = {
    ..spaced,
    query: [
      ("before", " Ann"),
      ("tab", "\tAnn Lee"),
      ("after", "Ann\u{3000}"),
      ("lf", "Ann Lee\n"),
    ],
  }
  inspect(
    rendered(
      "[${trim(query.before)}] [${trim(query.tab)}] [${trim(query.after)}] [${trim(query.lf)}]",
      input=one_end,
    ),
    content=(
      #|[Ann] [Ann Lee] [Ann] [Ann Lee]
    ),
  )
  // What trim keeps stays whole on both sides of the edge between one
  // and two UTF-16 code units (RFC 2781, section 2.1: "If U < 0x10000,
  // encode U as a 16-bit unsigned integer"): FFFF, a noncharacter, and
  // 10000 LINEAR B SYLLABLE B008 A are not White_Space (PropList.txt of
  // Unicode 18.0.0 gives neither that property), so trim gives each alone
  // from between the White_Space around it. (#512)
  let edges = {
    ..spaced,
    query: [("ffff", " \u{FFFF} "), ("linear_b", "\t\u{10000}\u{3000}")],
  }
  inspect(
    rendered("[${trim(query.ffff)}] [${trim(query.linear_b)}]", input=edges),
    content="[\u{FFFF}] [\u{10000}]",
  )
}

///|
test "trim keeps what only looks like space: ZERO WIDTH SPACE, ZERO WIDTH NO-BREAK SPACE and MONGOLIAN VOWEL SEPARATOR are not White_Space" {
  inspect(
    rendered(
      "${len(trim(query.zero))} ${len(trim(query.mongolian))}",
      input=spaced,
    ),
    content=(
      #|3 2
    ),
  )
}

///|
test "uppercase, lowercase and trim take a number or a boolean as its text, and refuse null, an object or an array" {
  inspect(
    [
      rendered(
        "${uppercase(true)} ${lowercase(1.50)} ${uppercase(query.n)} ${lowercase(body.big)} ${trim(false)} ${trim(2.0)}",
        input=spaced,
      ),
      rendered("${uppercase(query.missing) ?? 'none'}", input=spaced),
      rendered_json(
        "{ \"code\": \"${uppercase(body.code)}\", \"name\": \"${trim(query.name)}\" }",
        input=spaced,
      ),
      rendered("${uppercase(body.none)}", input=spaced),
      rendered("${lowercase(body.list)}", input=spaced),
      rendered("${trim(body.object)}", input=spaced),
      rendered("${uppercase(null)}", input=spaced),
      rendered("${lowercase(body.x ?? null)}", input=spaced),
      rendered("${trim(null)}", input=spaced),
      rendered("${trim()}", input=spaced),
      rendered("${uppercase('a', 'b')}", input=spaced),
    ].join("\n"),
    content=(
      #|TRUE 1.5 42 12345678901234567890 false 2
      #|none
      #|{"code":"STRAßE-Ç","name":"Ann"}
      #|error at /response/body: uppercase(): argument 1 must be a string, a number or a boolean, not null
      #|error at /response/body: lowercase(): argument 1 must be a string, a number or a boolean, not an array
      #|error at /response/body: trim(): argument 1 must be a string, a number or a boolean, not an object
      #|problem at /response/body: template: column 13: uppercase(): argument 1 must be a string, a number or a boolean, not null
      #|problem at /response/body: template: column 13: lowercase(): argument 1 must be a string, a number or a boolean, not null
      #|problem at /response/body: template: column 8: trim(): argument 1 must be a string, a number or a boolean, not null
      #|problem at /response/body: template: column 3: trim() takes 1 argument, not 0
      #|problem at /response/body: template: column 3: uppercase() takes 1 argument, not 2
    ),
  )
  // template-helpers.md, Strings: `lowercase(s)` takes one text.
  // templates.md, Errors when loading: "the number of arguments of each
  // call" is checked when the files are loaded, and for "a call that is
  // wrong as a whole" the column "is the first character of the reference
  // or the call". So one argument renders (template-helpers.md: digits,
  // which have no case, "stay as they are"), and none or two are a
  // problem at column 3. (#511)
  // The words after the column, `lowercase() takes 1 argument, not <n>`,
  // are the code's, which the maintainer confirmed as the code has them on
  // 2026-12-17 (the fifty-ninth round of #275's answers, point 38, #332).
  inspect(
    [
      rendered("${lowercase('42')}", input=spaced),
      rendered("${lowercase()}", input=spaced),
      rendered("${lowercase('A', 'b')}", input=spaced),
    ].join("\n"),
    content=(
      #|42
      #|problem at /response/body: template: column 3: lowercase() takes 1 argument, not 0
      #|problem at /response/body: template: column 3: lowercase() takes 1 argument, not 2
    ),
  )
}

///|
/// A request whose body holds the text `text` as `s`.
fn holding(text : String) -> @template.Input {
  { ..spaced, body: @utf8.encode("{\"s\":\"\{text}\"}"), }
}

///|
test "a case mapping that takes more bytes of UTF-8 than its text, and a trimmed text, are bounded to 1 MiB, measured before they are built" {
  // ɐ takes two bytes and Ɐ, its upper case, three: 400,000 of them take
  // 800,000 bytes, and 1,200,000 in upper case.
  let small = holding("ɐ".repeat(400000))
  let large = holding("Ɐ".repeat(400000))
  // 1 MiB of text, and one byte more, between spaces and a tab, which
  // the JSON of the body writes as `\t`.
  let fits = holding(" ".repeat(300000) + "a".repeat(1048576) + "\\t")
  let beyond = holding(" ".repeat(300000) + "a".repeat(1048577) + "\\t")
  inspect(
    [
      rendered("${len(lowercase(body.s))}", input=small),
      rendered("${len(uppercase(body.s))}", input=small),
      rendered("${len(lowercase(body.s))}", input=large),
      rendered("${len(uppercase(body.s))}", input=large),
      rendered("${len(trim(body.s))}", input=fits),
      rendered("${len(trim(body.s))}", input=beyond),
      rendered("${len(trim(body.s))}", input=large),
    ].join("\n"),
    content=(
      #|400000
      #|error at /response/body: uppercase(): the result takes more than 1 MiB
      #|400000
      #|error at /response/body: uppercase(): the result takes more than 1 MiB
      #|1048576
      #|error at /response/body: trim(): the result takes more than 1 MiB
      #|error at /response/body: trim(): the result takes more than 1 MiB
    ),
  )
  // At exactly 1 MiB: in UnicodeData.txt of Unicode 18.0.0, 0250 LATIN
  // SMALL LETTER TURNED A has the simple uppercase 2C6F, and 0061 has
  // 0041; by RFC 3629, section 3, 0250 takes two octets, 2C6F three and
  // 0041 one. So 349,525 ɐ and then a take 699,051 bytes, and in upper
  // case 349,525 x 3 + 1 = 1,048,576, within 1 MiB; with one a more,
  // 1,048,577, an error. (#512)
  // The words after the pointer, `uppercase(): the result takes more than
  // 1 MiB`, as above, are the code's, which the maintainer confirmed as
  // the code has them on 2026-12-17 (the fifty-ninth round of #275's
  // answers, point 38, #332).
  let exact = holding("ɐ".repeat(349525) + "a")
  let over = holding("ɐ".repeat(349525) + "aa")
  inspect(
    [
      rendered("${len(uppercase(body.s))}", input=exact),
      rendered("${len(uppercase(body.s))}", input=over),
    ].join("\n"),
    content=(
      #|349526
      #|error at /response/body: uppercase(): the result takes more than 1 MiB
    ),
  )
}
