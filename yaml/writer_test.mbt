///|
/// Writes `value` as YAML and returns the text, or the error as
/// `error <pointer>: <message>`.
fn written(
  value : Json,
  comment~ : Array[String] = [],
  item_comments~ : Map[String, Array[String]] = {},
) -> String {
  try @yaml.write(value, comment~, item_comments~) catch {
    @yaml.WriteError(pointer~, message~) => "error \{pointer}: \{message}"
  } noraise {
    bytes => @utf8.decode(bytes) catch { _ => "error: not UTF-8" }
  }
}

///|
/// The pointer of the error `write` raises for `value`, or `None` when it
/// writes `value`. The message is left out: `write`'s doc names each error
/// and says it comes with the pointer of the value, but words no message.
fn error_pointer(value : Json) -> String? {
  try @yaml.write(value) catch {
    @yaml.WriteError(pointer~, ..) => Some(pointer)
  } noraise {
    _ => None
  }
}

///|
test "a tree is written in block style, two spaces per level, quoting only what needs it" {
  let stub = @json.parse(
    (
      #|{ "request": { "method": "GET", "path": { "pattern": "/v1/pets/[^/]+" },
      #|               "headers": { "Smock-Status": "404" } },
      #|  "response": { "status": 404,
      #|                "json": { "on": "yes", "born": "2000-01-01", "tags": [] } } }
    ),
  )
  inspect(
    written(stub),
    content=(
      #|request:
      #|  method: GET
      #|  path:
      #|    pattern: /v1/pets/[^/]+
      #|  headers:
      #|    Smock-Status: "404"
      #|response:
      #|  status: 404
      #|  json:
      #|    "on": "yes"
      #|    born: "2000-01-01"
      #|    tags: []
      #|
    ),
  )
}

///|
test "a sequence's items start with -; a mapping or sequence item starts on the same line" {
  let tree = @json.parse(
    (
      #|{ "mocks": [{ "name": "petstore", "hosts": ["a.example", "b.example"] }],
      #|  "matrix": [[1, 2], [[3], []], [{}], [{ "a": [true, null] }]],
      #|  "empty": {} }
    ),
  )
  inspect(
    written(tree),
    content=(
      #|mocks:
      #|  - name: petstore
      #|    hosts:
      #|      - a.example
      #|      - b.example
      #|matrix:
      #|  - - 1
      #|    - 2
      #|  - - - 3
      #|    - []
      #|  - - {}
      #|  - - a:
      #|        - true
      #|        - null
      #|empty: {}
      #|
    ),
  )
  inspect(
    written(@json.parse("[{\"a\": 1, \"b\": {\"c\": 2}}, \"x\"]")),
    content=(
      #|- a: 1
      #|  b:
      #|    c: 2
      #|- x
      #|
    ),
  )
}

///|
test "a scalar or an empty collection is a document of one line" {
  inspect(written(Json::string("x")), content="x\n")
  inspect(written(Json::string("yes")), content="\"yes\"\n")
  inspect(written(Json::number(1.5)), content="1.5\n")
  inspect(written(Json::null()), content="null\n")
  inspect(written(Json::boolean(false)), content="false\n")
  inspect(written(Json::object({})), content="{}\n")
  inspect(written(Json::array([])), content="[]\n")
}

///|
/// Strings that need quotes in some place, and some that look as if they
/// did but do not.
let quoting_cases : Array[String] = [
  "GET", "/v1/pets/[^/]+", "404", "1.5", "1e3", "0x1F", "1_000", ".inf", "yes", "on",
  "No", "null", "Null", "true", "~", "<<", "=", "", "2000-01-01", " lead", "trail ",
  "a: b", "a:b", "a:", "http://example.com", "a #b", "a#b", "- x", "-", "-x", "-1",
  "? x", "?", "?x", ": x", ":", ":x", "&a", "*a", "!a", "#a", "|", ">", "%a", "@a",
  "`a", "[a]", "{a}", ",a", "\"a", "'a", "a\"b", "a'b", "---", "--- x", "---x", "...",
  "... x", "café", "日本語", "😀",
]

///|
test "strings and keys are double-quoted unless the parser reads them back plain, in that place" {
  // As values: items of a sequence.
  inspect(
    written(Json::array(quoting_cases.map(Json::string))),
    content=(
      #|- GET
      #|- /v1/pets/[^/]+
      #|- "404"
      #|- "1.5"
      #|- "1e3"
      #|- "0x1F"
      #|- "1_000"
      #|- ".inf"
      #|- "yes"
      #|- "on"
      #|- "No"
      #|- "null"
      #|- "Null"
      #|- "true"
      #|- "~"
      #|- "<<"
      #|- "="
      #|- ""
      #|- "2000-01-01"
      #|- " lead"
      #|- "trail "
      #|- "a: b"
      #|- a:b
      #|- "a:"
      #|- http://example.com
      #|- "a #b"
      #|- a#b
      #|- "- x"
      #|- "-"
      #|- -x
      #|- "-1"
      #|- "? x"
      #|- "?"
      #|- ?x
      #|- ": x"
      #|- ":"
      #|- :x
      #|- "&a"
      #|- "*a"
      #|- "!a"
      #|- "#a"
      #|- "|"
      #|- ">"
      #|- "%a"
      #|- "@a"
      #|- "`a"
      #|- "[a]"
      #|- "{a}"
      #|- ",a"
      #|- "\"a"
      #|- "'a"
      #|- a"b
      #|- a'b
      #|- ---
      #|- --- x
      #|- ---x
      #|- ...
      #|- ... x
      #|- café
      #|- 日本語
      #|- 😀
      #|
    ),
  )
  // As keys of the top mapping, at the start of a line. A key is followed
  // by `:`, so `a:`, `-`, `?`, `:` and `---` need no quotes there.
  let keys = Map::from_array(quoting_cases.map(s => (s, Json::number(1))))
  inspect(
    written(Json::object(keys)),
    content=(
      #|GET: 1
      #|/v1/pets/[^/]+: 1
      #|"404": 1
      #|"1.5": 1
      #|"1e3": 1
      #|"0x1F": 1
      #|"1_000": 1
      #|".inf": 1
      #|"yes": 1
      #|"on": 1
      #|"No": 1
      #|"null": 1
      #|"Null": 1
      #|"true": 1
      #|"~": 1
      #|"<<": 1
      #|"=": 1
      #|"": 1
      #|"2000-01-01": 1
      #|" lead": 1
      #|"trail ": 1
      #|"a: b": 1
      #|a:b: 1
      #|a:: 1
      #|http://example.com: 1
      #|"a #b": 1
      #|a#b: 1
      #|"- x": 1
      #|-: 1
      #|-x: 1
      #|"-1": 1
      #|"? x": 1
      #|?: 1
      #|?x: 1
      #|": x": 1
      #|:: 1
      #|:x: 1
      #|"&a": 1
      #|"*a": 1
      #|"!a": 1
      #|"#a": 1
      #|"|": 1
      #|">": 1
      #|"%a": 1
      #|"@a": 1
      #|"`a": 1
      #|"[a]": 1
      #|"{a}": 1
      #|",a": 1
      #|"\"a": 1
      #|"'a": 1
      #|a"b: 1
      #|a'b: 1
      #|---: 1
      #|"--- x": 1
      #|---x: 1
      #|...: 1
      #|"... x": 1
      #|café: 1
      #|日本語: 1
      #|😀: 1
      #|
    ),
  )
  // A document that is one string starts at the start of a line too.
  inspect(written(Json::string("---")), content="\"---\"\n")
  inspect(written(Json::string("...")), content="\"...\"\n")
  inspect(written(Json::string("--- x")), content="\"--- x\"\n")
  inspect(written(Json::string("---x")), content="---x\n")
  // A YAML 1.1 float with `_` after its point, such as `685.230_15e+03`,
  // yaml.org/type/float.html's example, is rejected by `parse` with "quote
  // this value", as a value and as a key (#438), so it is quoted in both
  // places.
  inspect(
    written(Json::object({ "685.230_15e+03": Json::string("1._5") })),
    content=(
      #|"685.230_15e+03": "1._5"
      #|
    ),
  )
}

///|
/// Every string of one to three characters from an alphabet of indicators,
/// white space and characters that start numbers, then `quoting_cases`.
fn quoting_corpus() -> Array[String] {
  let alphabet = " :#-?.a0n\"',[{&!|>%@`~<="
  let strings = []
  for c1 in alphabet {
    strings.push(c1.to_string())
    for c2 in alphabet {
      strings.push("\{c1}\{c2}")
      for c3 in alphabet {
        strings.push("\{c1}\{c2}\{c3}")
      }
    }
  }
  strings + quoting_cases
}

///|
/// Whether `text` parses as `expected`.
fn reads_as(text : String, expected : Json) -> Bool {
  try @yaml.parse(text) catch {
    _ => false
  } noraise {
    tree => tree == expected
  }
}

///|
test "a string is written plain exactly when the parser reads it back plain, in each place" {
  for s in quoting_corpus() {
    let value = Json::string(s)
    // A value in a mapping.
    let in_mapping = "k: \{s}\n"
    let tree = Json::object({ "k": value })
    assert_eq(written(tree) == in_mapping, reads_as(in_mapping, tree), msg=s)
    // A document of one string.
    let document = "\{s}\n"
    assert_eq(written(value) == document, reads_as(document, value), msg=s)
    // A key at the start of a line, and a nested one.
    let top_key = "\{s}: 1\n"
    let tree = Json::object(Map::from_array([(s, Json::number(1))]))
    assert_eq(written(tree) == top_key, reads_as(top_key, tree), msg=s)
    let nested_key = "k:\n  \{s}: 1\n"
    let tree = Json::object({ "k": tree })
    assert_eq(written(tree) == nested_key, reads_as(nested_key, tree), msg=s)
  }
}

///|
test "inside double quotes, quotes, backslashes, line breaks, tabs and other control characters are escapes" {
  let strings = [
    "line 1\nline 2", "\ttab", "a\tb", "a\r\nb", "\"q\" \\ back", "\u{0}\u{7}\u{8}\u{b}\u{c}\u{1b}",
    "\u{1}\u{1f}\u{7f}", "\u{80}\u{85}\u{9f}", "\u{2028}\u{2029}", "\u{feff}bom",
    "\u{fffe}\u{ffff}", "😀\n", "\n",
  ]
  let tree = Json::array(strings.map(Json::string))
  let text = written(tree)
  inspect(
    text,
    content=(
      #|- "line 1\nline 2"
      #|- "\ttab"
      #|- "a\tb"
      #|- "a\r\nb"
      #|- "\"q\" \\ back"
      #|- "\0\a\b\v\f\e"
      #|- "\x01\x1F\x7F"
      #|- "\x80\N\x9F"
      #|- "\L\P"
      #|- "\uFEFFbom"
      #|- "\uFFFE\uFFFF"
      #|- "😀\n"
      #|- "\n"
      #|
    ),
  )
  assert_eq(@yaml.parse(text), tree)
  // Keys too.
  let tree = Json::object(Map::from_array(strings.map(s => (s, Json::null()))))
  assert_eq(@yaml.parse(written(tree)), tree)
  // Every C0 control character, then DEL and every C1 control character:
  // none is in YAML 1.2.2's c-printable (production 1), and "all
  // non-printable characters must be escaped" (section 5.7). Each is the
  // escape of section 5.7's table where it has one (`\0`, `\a`, `\b`, `\t`,
  // `\n`, `\v`, `\f`, `\r`, `\e`, `\N`), else `\x` and two hexadecimal
  // digits (production 59), in upper case as `write`'s doc writes `\x01`
  // and `\uFEFF`.
  let c0 = StringBuilder()
  for code in 0x00..<0x20 {
    c0.write_char(code.unsafe_to_char())
  }
  let c1 = StringBuilder()
  for code in 0x7F..<0xA0 {
    c1.write_char(code.unsafe_to_char())
  }
  let tree = Json::array([
    Json::string(c0.to_string()),
    Json::string(c1.to_string()),
  ])
  let text = written(tree)
  inspect(
    text,
    content=(
      #|- "\0\x01\x02\x03\x04\x05\x06\a\b\t\n\v\f\r\x0E\x0F\x10\x11\x12\x13\x14\x15\x16\x17\x18\x19\x1A\e\x1C\x1D\x1E\x1F"
      #|- "\x7F\x80\x81\x82\x83\x84\N\x86\x87\x88\x89\x8A\x8B\x8C\x8D\x8E\x8F\x90\x91\x92\x93\x94\x95\x96\x97\x98\x99\x9A\x9B\x9C\x9D\x9E\x9F"
      #|
    ),
  )
  assert_eq(@yaml.parse(text), tree)
  // The first and the last character of each range of c-printable above
  // U+009F, U+00A0 to U+D7FF, U+E000 to U+FFFD and U+10000 to U+10FFFF,
  // are written as themselves ("every other character", in `write`'s doc).
  // The leading space puts the string in double quotes.
  let edges = " \u{A0}\u{D7FF}\u{E000}\u{FFFD}\u{10000}\u{10FFFF}"
  let tree = Json::array([Json::string(edges)])
  let text = written(tree)
  assert_eq(text, "- \"\{edges}\"\n")
  assert_eq(@yaml.parse(text), tree)
}

///|
test "numbers read back the same: big integers keep their digits, others take the shortest form" {
  let tree = @json.parse(
    (
      #|{ "big": [9007199254740993, -12345678901234567890123, 1e400],
      #|  "short": [1.50, 1E3, 0.1, 1e21, 5e-324, -0.0, 100, 1.7976931348623157e308, 1.23e-18] }
    ),
  )
  let text = written(tree)
  inspect(
    text,
    content=(
      #|big:
      #|  - 9007199254740993
      #|  - -12345678901234567890123
      #|  - 1e400
      #|short:
      #|  - 1.5
      #|  - 1000
      #|  - 0.1
      #|  - 1e+21
      #|  - 5e-324
      #|  - 0
      #|  - 100
      #|  - 1.7976931348623157e+308
      #|  - 1.23e-18
      #|
    ),
  )
  assert_eq(@yaml.parse(text).stringify(), tree.stringify())
}

///|
test "a number with no text in JSON syntax is an error at its pointer" {
  let nan = 0.0 / 0.0
  let infinity = 1.0 / 0.0
  inspect(
    written(
      Json::object({ "a": Json::array([Json::number(1), Json::number(nan)]) }),
    ),
    content="error /a/1: a number must be finite, or keep the text it was read from",
  )
  inspect(
    written(Json::number(-infinity)),
    content="error : a number must be finite, or keep the text it was read from",
  )
  inspect(
    written(Json::object({ "a~b/c": Json::number(16, repr="0x10") })),
    content="error /a~0b~1c: \"0x10\" is not a number in JSON syntax",
  )
  // In JSON a point needs a digit after it (RFC 8259, section 6: `frac =
  // decimal-point 1*DIGIT`), so `1.` is not a JSON number. `write` promises
  // a document whose numbers `parse` reads back as `@json.parse` reads the
  // text written for them, `@json.parse` reads no `1.`, and `parse`
  // refuses a plain `1.` as a number to quote, so it is an error here.
  inspect(
    written(Json::array([Json::number(1, repr="1.")])),
    content="error /0: \"1.\" is not a number in JSON syntax",
  )
  inspect(written(Json::number(infinity, repr="-1e999")), content="-1e999\n")
}

///|
test "a string with an unpaired surrogate is an error at its pointer" {
  let lone = StringBuilder()
  lone.write_string("a")
  lone.write_char((0xDC00).unsafe_to_char())
  let lone = lone.to_string()
  inspect(
    written(Json::object({ "k": Json::array([Json::string(lone)]) })),
    content="error /k/0: U+DC00 is half of a surrogate pair; UTF-8 cannot hold it alone",
  )
  inspect(
    written(
      Json::object({
        "k": Json::object(Map::from_array([(lone, Json::null())])),
      }),
    ),
    content=(
      $|error /k/\{lone}: U+DC00 is half of a surrogate pair; UTF-8 cannot hold it alone
    ),
  )
  // U+D800 and U+DFFF, the first and the last code unit of the surrogate
  // range, are halves of a pair too (YAML 1.2.2's c-printable, production
  // 1, skips U+D800 to U+DFFF), in a value or a key, alone or at the end of
  // a string. U+D7FF and U+E000 around the range are characters, written
  // as themselves (the test of escapes inside double quotes).
  for unit in [0xD800, 0xDFFF] {
    let lone = StringBuilder()
    lone.write_char(unit.unsafe_to_char())
    let lone = lone.to_string()
    let tree = Json::array([Json::string("a"), Json::string(lone)])
    assert_eq(error_pointer(tree), Some("/1"))
    let tree = Json::object(Map::from_array([("a" + lone, Json::null())]))
    assert_eq(error_pointer(tree), Some("/a\{lone}"))
  }
  // Code units at the edges of the surrogate ranges, after `a`: U+D7FF, the
  // last unit before them; U+D800 and U+DBFF, the first and the last high
  // half; U+DC00 and U+DFFF, the first and the last low half; U+E000, the
  // first unit after them. In UTF-16 a high half followed by a low half is
  // one character, U+10000 + (high - U+D800) * 0x400 + (low - U+DC00), and
  // any other half is in error (RFC 2781, section 2.2, steps 2 to 5). Such a
  // character, and U+D7FF and U+E000, are in YAML 1.2.2's c-printable
  // (production 1), so they are an ns-char (production 34), which a plain
  // scalar holds (productions 126 and 130). `write` writes them plain ("plain
  // when `parse` reads it back, in that place, as the same string", its
  // doc), in a value and in a key. A half alone is the error, at the pointer
  // of the value or of the key (`write`'s doc: "a string or key with half of
  // a surrogate pair, which UTF-8 cannot hold").
  let cases : Array[(Array[Int32], String?)] = [
    ([0xD7FF, 0xDBFF], None),
    ([0xD7FF, 0xDC00], None),
    ([0xD7FF, 0xDFFF], None),
    ([0xD7FF, 0xE000], Some("a\u{D7FF}\u{E000}")),
    ([0xD800, 0xDBFF], None),
    ([0xD800, 0xDC00], Some("a\u{10000}")),
    ([0xD800, 0xDFFF], Some("a\u{103FF}")),
    ([0xD800, 0xE000], None),
    ([0xDBFF, 0xDBFF], None),
    ([0xDBFF, 0xDC00], Some("a\u{10FC00}")),
    ([0xDBFF, 0xDFFF], Some("a\u{10FFFF}")),
    ([0xDBFF, 0xE000], None),
    ([0xDC00, 0xDBFF], None),
    ([0xDC00, 0xDC00], None),
    ([0xDC00, 0xDFFF], None),
    ([0xDC00, 0xE000], None),
    // A high half before a pair that starts with a high half, and a low half
    // after a pair: alone each time.
    ([0xD800, 0xDBFF, 0xDC00], None),
    ([0xDBFF, 0xDBFF, 0xDFFF], None),
    ([0xD800, 0xDC00, 0xDC00], None),
  ]
  for row in cases {
    let (codes, expected) = row
    let s = StringBuilder()
    s.write_char('a')
    for code in codes {
      s.write_char(code.unsafe_to_char())
    }
    let s = s.to_string()
    let label = codes
      .map(code => "U+" + code.to_string(radix=16).to_upper())
      .join(" ")
    let value = Json::object({ "k": Json::string(s) })
    let key = Json::object(Map::from_array([(s, Json::number(1))]))
    match expected {
      Some(text) => {
        assert_eq(s, text)
        assert_eq(written(value), "k: \{text}\n", msg=label)
        assert_eq(written(key), "\{text}: 1\n", msg=label)
      }
      None => {
        assert_eq(error_pointer(value), Some("/k"), msg=label)
        assert_eq(error_pointer(key), Some("/\{s}"), msg=label)
      }
    }
  }
}

///|
/// `depth` arrays, or objects with the key `a`, nested around `inner`.
fn nested(depth : Int32, inner : Json, objects~ : Bool = false) -> Json {
  let mut tree = inner
  for _ in 0..<depth {
    tree = if objects {
      Json::object({ "a": tree })
    } else {
      Json::array([tree])
    }
  }
  tree
}

///|
test "a tree nested deeper than the parser accepts is an error, never written" {
  // The parser accepts 1024 nested collections, empty ones included.
  // The message's words are the parser's for the same limit, "nesting is
  // deeper than 1024 levels", which no document states; the maintainer
  // confirmed them as the code has them on 2026-11-26 (the twenty-seventh
  // round of #275's answers, #323).
  for objects in [false, true] {
    for inner in [Json::number(1), Json::array([]), Json::object({})] {
      let tree = nested(1023, inner, objects~)
      assert_eq(@yaml.parse(written(tree)), tree)
    }
    let tree = nested(1024, Json::string("x"), objects~)
    assert_eq(@yaml.parse(written(tree)), tree)
  }
  let segments = (segment : String, n : Int32) => "/\{segment}".repeat(n)
  inspect(
    written(nested(1025, Json::null())) ==
    "error \{segments("0", 1024)}: nesting is deeper than 1024 levels",
    content="true",
  )
  inspect(
    written(nested(1024, Json::object({}), objects=true)) ==
    "error \{segments("a", 1024)}: nesting is deeper than 1024 levels",
    content="true",
  )
  inspect(
    written(nested(100_000, Json::array([]))) ==
    "error \{segments("0", 1024)}: nesting is deeper than 1024 levels",
    content="true",
  )
  // Leaving a collection gives its level back (`write`'s doc: the limit is
  // 1024 nested collections, empty ones included, the limit of `parse`).
  // After a mapping, a sequence, `{}` or `[]`, the next item nests as deep
  // as the first could: 1024 collections with the sequence around both,
  // and the 1025th is the error, at its pointer.
  for
    before in [
      Json::object({ "a": Json::number(1) }),
      Json::array([Json::number(1)]),
      Json::object({}),
      Json::array([]),
    ] {
    let tree = Json::array([before, nested(1023, Json::number(1))])
    assert_eq(@yaml.parse(written(tree)), tree)
    let tree = Json::array([before, nested(1024, Json::number(1))])
    assert_eq(error_pointer(tree), Some("/1\{segments("0", 1023)}"))
  }
}

///|
test "a comment can head the document and precede any item of a sequence" {
  let tree = @json.parse(
    (
      #|{ "version": 1,
      #|  "mocks": [{ "name": "petstore" }],
      #|  "stubs": [
      #|    { "id": "petstore.getPetById.404", "mock": "petstore",
      #|      "request": { "method": "GET", "path": { "pattern": "/v1/pets/[^/]+" },
      #|                   "headers": { "Smock-Status": "404" } },
      #|      "response": { "status": 404, "json": { "message": "Pet not found" } } },
      #|    { "id": "petstore.listPets.200", "mock": "petstore",
      #|      "request": { "method": "GET", "path": "/v1/pets" },
      #|      "response": { "status": 200, "json": [] } } ] }
    ),
  )
  let text = written(
    tree,
    comment=[
      "Generated by smock import-openapi from petstore.yaml", "(Petstore 1.0.0, OpenAPI 3.1.0), with --mock petstore.",
      "Do not edit: the next import replaces this file.",
    ],
    item_comments={
      "/stubs/0": ["GET /pets/{petId}, 404: Find a pet by ID"],
      "/stubs/1": ["GET /pets, 200: List all pets", "deprecated"],
    },
  )
  inspect(
    text,
    content=(
      #|# Generated by smock import-openapi from petstore.yaml
      #|# (Petstore 1.0.0, OpenAPI 3.1.0), with --mock petstore.
      #|# Do not edit: the next import replaces this file.
      #|version: 1
      #|mocks:
      #|  - name: petstore
      #|stubs:
      #|  # GET /pets/{petId}, 404: Find a pet by ID
      #|  - id: petstore.getPetById.404
      #|    mock: petstore
      #|    request:
      #|      method: GET
      #|      path:
      #|        pattern: /v1/pets/[^/]+
      #|      headers:
      #|        Smock-Status: "404"
      #|    response:
      #|      status: 404
      #|      json:
      #|        message: Pet not found
      #|  # GET /pets, 200: List all pets
      #|  # deprecated
      #|  - id: petstore.listPets.200
      #|    mock: petstore
      #|    request:
      #|      method: GET
      #|      path: /v1/pets
      #|    response:
      #|      status: 200
      #|      json: []
      #|
    ),
  )
  assert_eq(@yaml.parse(text), tree)
}

///|
test "a comment before the first item of a sequence inside a sequence starts the sequence on its own line" {
  let tree = @json.parse("[[[1, 2], 3], {\"a/b\": [4]}, 5]")
  let text = written(tree, comment=["top"], item_comments={
    "/0": ["outer"],
    "/0/0": ["middle"],
    "/0/0/1": ["inner"],
    "/1/a~1b/0": ["escaped"],
    "/2": [],
  })
  inspect(
    text,
    content=(
      #|# top
      #|# outer
      #|-
      #|  # middle
      #|  - - 1
      #|    # inner
      #|    - 2
      #|  - 3
      #|- a/b:
      #|    # escaped
      #|    - 4
      #|- 5
      #|
    ),
  )
  assert_eq(@yaml.parse(text), tree)
  // The pointer of the empty key is `/`.
  inspect(
    written(@json.parse("{\"\": [1]}"), item_comments={ "//0": ["empty key"] }),
    content=(
      #|"":
      #|  # empty key
      #|  - 1
      #|
    ),
  )
}

///|
test "in a comment, control characters and the line breaks of YAML 1.1 become spaces, and trailing spaces are dropped" {
  let lone = StringBuilder()
  lone.write_char((0xD800).unsafe_to_char())
  let text = written(
    Json::array([Json::number(1)]),
    comment=[
      "a\nb\r\nc\td",
      "\u{0}\u{1f}\u{7f}\u{80}\u{85}\u{9f}|",
      "\u{2028}\u{2029}\u{feff}\u{fffe}\u{ffff}|",
      "\{lone.to_string()}|",
      "trailing \t ",
      "",
      "  ",
      "  indented",
      "😀 café",
    ],
    item_comments={ "/0": ["- not an item: \"quoted\" # 'and' {flow}\n- 2"] },
  )
  inspect(
    text,
    content=(
      #|# a b  c d
      #|#       |
      #|#      |
      #|#  |
      #|# trailing
      #|#
      #|#
      #|#   indented
      #|# 😀 café
      #|# - not an item: "quoted" # 'and' {flow} - 2
      #|- 1
      #|
    ),
  )
  assert_eq(@yaml.parse(text), Json::array([Json::number(1)]))
  // A half of a surrogate pair alone is no character YAML allows (YAML
  // 1.2.2's c-printable, production 1, skips U+D800 to U+DFFF), so it
  // becomes a space, as `write`'s doc says of "the other characters that
  // YAML does not allow": U+D800 and U+DBFF, the first and the last high
  // half, and U+DC00 and U+DFFF, the first and the last low half, each
  // before a `|`. The first and the last character of each range of
  // c-printable above U+009F, U+00A0 to U+D7FF, U+E000 to U+FFFD and U+10000
  // to U+10FFFF, are characters YAML allows in a comment (nb-char,
  // production 27, in c-nb-comment-text, production 75), and stay.
  let halves = StringBuilder()
  for code in [0xD800, 0xDBFF, 0xDC00, 0xDFFF] {
    halves.write_char(code.unsafe_to_char())
    halves.write_char('|')
  }
  let edges = "\u{A0}\u{D7FF}\u{E000}\u{FFFD}\u{10000}\u{10FFFF}|"
  let text = written(Json::array([Json::number(1)]), comment=[
    halves.to_string(),
    edges,
  ])
  assert_eq(text, "#  | | | |\n# \{edges}\n- 1\n")
  assert_eq(@yaml.parse(text), Json::array([Json::number(1)]))
}

///|
test "a comment for a pointer that names no sequence item is an error" {
  let tree = @json.parse("{\"stubs\": [{\"id\": \"a\"}], \"version\": 1}")
  for
    pointer in [
      "/stubs", "/stubs/1", "/version", "/stubs/0/id", "stubs/0", "", "/stubs/00",
    ] {
    inspect(
      written(
        tree,
        item_comments=Map::from_array([("/stubs/0", ["ok"]), (pointer, ["x"])]),
      ) ==
      "error \{pointer}: no sequence item for this comment",
      content="true",
    )
  }
}

///|
/// The seed of the property that `parse` reads what `write` writes back as
/// the same tree, with comments anywhere. The tests run with it on every
/// push, in mutation runs and in kill confirmations, so a failure
/// reproduces. Each week, `scripts/random-seeds.py` writes a random seed
/// here in a working copy and prints it (CONTRIBUTING.md, "Seeds").
const ROUND_TRIP_SEED : UInt64 = 14401179141198459411

///|
/// The keys, the string values and the lines of comments of the property,
/// those of the old random test: `quoting_cases`, then strings with a line
/// break, a tab, CR LF, quotes and a backslash, control characters, the
/// line breaks of YAML 1.1, a byte order mark, the characters that a JSON
/// Pointer escapes, an emoji, a document marker, `: `, `- - `, `#`, ` # `
/// and a timestamp. `--- x` and `😀` are in both lists, so each is drawn
/// twice as often as another string.
let round_trip_strings : Array[String] = quoting_cases +
  [
    "line 1\nline 2", "\ttab", "a\r\nb", "\"q\" \\ back", "\u{0}\u{1b}\u{7f}", "\u{85}\u{2028}",
    "\u{feff}", "~/a", "a/b", "😀", "--- x", "k: v", "- - x", "#", "a # b", "2001-12-14 21:59:43.10 -5",
  ]

///|
/// The numbers of the property, as JSON text. The JSON parser keeps the
/// text of an integer beyond 2^53 and of a number beyond the range of a
/// Double; the others are 64-bit floats, among them -0, the largest finite
/// one and the smallest positive one.
let round_trip_numbers : Array[String] = [
  "0", "-0", "1", "-7", "1.5", "1.50", "1e3", "-2.5E-7", "0.1", "9007199254740993",
  "-12345678901234567890123", "1e400", "-1e400", "1.7976931348623157e308", "5e-324",
]

///|
/// The comment at the top of a document that has one: its second line
/// starts with a line break and holds what would be a key.
let round_trip_header : Array[String] = ["header", "\n# not a key: 1"]

///|
/// A tree of the property as it was drawn, so that a failing tree shrinks
/// to a smaller one: a scalar or an empty collection, a mapping, or a
/// sequence whose items each have the lines of the comment written before
/// them, or `None`. A mapping without members or a sequence without items,
/// which a smaller tree may have, is an empty collection.
priv enum Tree {
  Leaf(Json)
  Mapping(Array[(String, Tree)])
  Sequence(Array[(Array[String]?, Tree)])
}

///|
/// One case of the property: a tree, and whether its document starts with
/// `round_trip_header`.
priv struct Case {
  tree : Tree
  header : Bool
}

///|
/// The index of a random one of `n` choices.
fn below(state : @quickcheck.RandomState, n : Int32) -> Int32 {
  state.next_uint(limit=n.reinterpret_as_uint()).reinterpret_as_int()
}

///|
/// One of `round_trip_strings`, each entry as likely.
fn random_string(state : @quickcheck.RandomState) -> String {
  round_trip_strings[below(state, round_trip_strings.length())]
}

///|
/// A random tree, `depth` levels of mappings and sequences deep at most, as
/// the old random test drew it. A node is drawn from ten shares: two for a
/// string, one each for a number, a boolean, null and an empty collection
/// (`[]` or `{}`, each as likely), two for a mapping of 1 to 4 members and
/// two for a sequence of 1 to 4 items; at `depth` 0, from the first six. A
/// mapping's keys are drawn as its members are, and a key drawn twice keeps
/// its first place and its last value, so a mapping may have fewer members
/// than it drew.
fn Tree::random(state : @quickcheck.RandomState, depth : Int32) -> Tree {
  let kind = if depth == 0 { below(state, 6) } else { below(state, 10) }
  match kind {
    0 | 1 => Leaf(Json::string(random_string(state)))
    2 =>
      Leaf(
        @json.parse(
          round_trip_numbers[below(state, round_trip_numbers.length())],
        ) catch {
          _ => Json::null()
        },
      )
    3 => Leaf(Json::boolean(below(state, 2) == 0))
    4 => Leaf(Json::null())
    5 =>
      Leaf(
        if below(state, 2) == 0 {
          Json::array([])
        } else {
          Json::object({})
        },
      )
    6 | 7 => {
      let members : Map[String, Tree] = Map([])
      for _ in 0..<(1 + below(state, 4)) {
        let key = random_string(state)
        members[key] = Tree::random(state, depth - 1)
      }
      Mapping(members.to_array())
    }
    _ =>
      Sequence(
        Array::makei(1 + below(state, 4), _ => {
          (None, Tree::random(state, depth - 1))
        }),
      )
  }
}

///|
/// The tree with a comment drawn for each item of each sequence, as the old
/// random test drew them: one item in three has one, of 0, 1 or 2 lines,
/// each as likely, each line one of `round_trip_strings`. An item's comment
/// is drawn before those inside the item.
fn Tree::with_comments(self : Tree, state : @quickcheck.RandomState) -> Tree {
  match self {
    Leaf(_) => self
    Mapping(members) =>
      Mapping(members.map(kv => (kv.0, kv.1.with_comments(state))))
    Sequence(items) =>
      Sequence(
        items.map(item => {
          let comment = if below(state, 3) == 0 {
            Some(Array::makei(below(state, 3), _ => random_string(state)))
          } else {
            None
          }
          (comment, item.1.with_comments(state))
        }),
      )
  }
}

///|
/// The tree as JSON.
fn Tree::to_json(self : Tree) -> Json {
  match self {
    Leaf(value) => value
    Mapping(members) =>
      Json::object(Map::from_array(members.map(kv => (kv.0, kv.1.to_json()))))
    Sequence(items) => Json::array(items.map(item => item.1.to_json()))
  }
}

///|
/// The comments before items, by the JSON Pointer of the item (RFC 6901: `~`
/// in a key is `~0` and `/` is `~1`), as `write` takes them, for the tree
/// at `pointer`.
fn Tree::item_comments(
  self : Tree,
  pointer : String,
  out : Map[String, Array[String]],
) -> Unit {
  match self {
    Leaf(_) => ()
    Mapping(members) =>
      for kv in members {
        let segment = kv.0
          .replace_all(old="~", new="~0")
          .replace_all(old="/", new="~1")
        kv.1.item_comments("\{pointer}/\{segment}", out)
      }
    Sequence(items) =>
      for i, item in items {
        if item.0 is Some(lines) {
          out["\{pointer}/\{i}"] = lines
        }
        item.1.item_comments("\{pointer}/\{i}", out)
      }
  }
}

///|
/// The case's comments before items, by pointer.
fn Case::item_comments(self : Case) -> Map[String, Array[String]] {
  let out = Map([])
  self.tree.item_comments("", out)
  out
}

///|
/// The size is not used: each case is drawn as the old random test drew
/// its trees, six levels of mappings and sequences deep at most, with a
/// comment before one item in three, and the header in one document in two.
impl @quickcheck.Arbitrary for Case with fn arbitrary(_size, state) {
  let tree = Tree::random(state, 6).with_comments(state)
  { tree, header: below(state, 2) == 0, }
}

///|
/// `s` without one of its characters, for each of them. A character beyond
/// U+FFFF goes whole, so that no half of a surrogate pair is left.
fn shorter_strings(s : String) -> Array[String] {
  let chars = s.to_array()
  Array::makei(chars.length(), i => {
    let out = StringBuilder()
    for j, c in chars {
      if j != i {
        out.write_char(c)
      }
    }
    out.to_string()
  })
}

///|
/// Smaller comments: each without one of its lines, and each with a line
/// without one of its characters.
fn smaller_comments(lines : Array[String]) -> Array[Array[String]] {
  let out = []
  for i in 0..<lines.length() {
    let rest = lines.copy()
    rest.remove(i) |> ignore
    out.push(rest)
  }
  for i, line in lines {
    for shorter in shorter_strings(line) {
      let changed = lines.copy()
      changed[i] = shorter
      out.push(changed)
    }
  }
  out
}

///|
/// Smaller trees: null in the tree's place; a collection's members or items
/// in its place; each without one of its members or items; each with a key
/// without one of its characters, unless another member has that key; each
/// item without its comment, or with a smaller one; each member or item
/// made smaller in place; and a string without one of its characters. Each
/// has a smaller weight (a node 2, null 1, and 1 for each character of a
/// key, a string or a line of a comment, each line and each comment), so
/// shrinking ends.
fn Tree::smaller(self : Tree) -> Array[Tree] {
  match self {
    Leaf(Null) => []
    Leaf(String(s)) =>
      [
        Leaf(Json::null()),
        ..shorter_strings(s).map(shorter => Leaf(Json::string(shorter))),
      ]
    Leaf(_) => [Leaf(Json::null())]
    Mapping(members) => {
      let out = [Leaf(Json::null()), ..members.map(kv => kv.1)]
      for i in 0..<members.length() {
        let rest = members.copy()
        rest.remove(i) |> ignore
        out.push(Mapping(rest))
      }
      for i, kv in members {
        let (key, value) = kv
        for shorter in shorter_strings(key) {
          if !members.iter().any(other => other.0 == shorter) {
            let changed = members.copy()
            changed[i] = (shorter, value)
            out.push(Mapping(changed))
          }
        }
        for smaller in value.smaller() {
          let changed = members.copy()
          changed[i] = (key, smaller)
          out.push(Mapping(changed))
        }
      }
      out
    }
    Sequence(items) => {
      let out = [Leaf(Json::null()), ..items.map(item => item.1)]
      for i in 0..<items.length() {
        let rest = items.copy()
        rest.remove(i) |> ignore
        out.push(Sequence(rest))
      }
      for i, item in items {
        let (comment, tree) = item
        if comment is Some(lines) {
          let changed = items.copy()
          changed[i] = (None, tree)
          out.push(Sequence(changed))
          for smaller in smaller_comments(lines) {
            let changed = items.copy()
            changed[i] = (Some(smaller), tree)
            out.push(Sequence(changed))
          }
        }
        for smaller in tree.smaller() {
          let changed = items.copy()
          changed[i] = (comment, smaller)
          out.push(Sequence(changed))
        }
      }
      out
    }
  }
}

///|
/// Smaller cases: without the header, then with a smaller tree.
impl @quickcheck.Shrink for Case with fn shrink(self) {
  let out : Array[Case] = []
  if self.header {
    out.push({ ..self, header: false, })
  }
  for tree in self.tree.smaller() {
    out.push({ ..self, tree, })
  }
  out.iter()
}

///|
/// A case as a failure shows it: the tree as JSON, the comments before
/// items by pointer as JSON, and whether it has the header, each on one
/// line and with every character that `is_control` names as an escape
/// (see `visible`).
impl @debug.Debug for Case with fn to_repr(self) {
  let header = if self.header { ", with the header" } else { "" }
  let comments = Json::object(
    Map::from_array(
      self
      .item_comments()
      .to_array()
      .map(kv => (kv.0, Json::array(kv.1.map(Json::string)))),
    ),
  )
  @debug.Repr::literal(
    visible(
      "tree \{self.tree.to_json().stringify()}, comments \{comments.stringify()}\{header}",
    ),
  )
}

///|
/// What became of a case: the tree's JSON text; the document `write` wrote,
/// or its error; what `parse` read back from it, as JSON text, or its
/// error, in the default mode and in the mode for OpenAPI documents; and
/// whether writing the tree again gave the same bytes.
priv struct RoundTrip {
  expected : String
  text : Result[String, String]
  back : Result[String, String]
  back_openapi : Result[String, String]
  same_again : Bool
}

///|
/// Writes the case's tree with its comments, reads the document back in
/// both modes, and writes the tree again.
fn Case::round_trip(self : Case) -> RoundTrip {
  let tree = self.tree.to_json()
  let expected = tree.stringify()
  let comment = if self.header { round_trip_header } else { [] }
  let item_comments = self.item_comments()
  fn write() -> Bytes raise @yaml.WriteError {
    @yaml.write(tree, comment~, item_comments~)
  }

  fn failed(error : String) -> RoundTrip {
    {
      expected,
      text: Err(error),
      back: Err(""),
      back_openapi: Err(""),
      same_again: false,
    }
  }

  let bytes = write() catch { error => return failed("\{error}") }
  let text = @utf8.decode(bytes) catch { _ => return failed("not UTF-8") }
  let read = (openapi : Bool) => {
    try @yaml.parse(text, openapi~) catch {
      error => Err("\{error}")
    } noraise {
      back => Ok(back.stringify())
    }
  }
  let same_again = try write() catch {
    _ => false
  } noraise {
    again => again == bytes
  }
  {
    expected,
    text: Ok(text),
    back: read(false),
    back_openapi: read(true),
    same_again,
  }
}

///|
/// The property: `write` writes the tree, and `parse` reads the document
/// back as the same tree, with the same JSON text, by `write`'s doc: "one
/// YAML document ... that `parse` reads back with the same members in the
/// same order, and each number as `@json.parse` reads the text written for
/// it", and "a comment never changes the document". The paragraph after
/// that sentence, which the maintainer asked for on 2026-12-01 (the
/// forty-second round of #275's answers, #323), says when that is the same
/// JSON text, in the safe subset and in the mode for OpenAPI documents,
/// which reads it as the same tree too, as the old random test held: "In
/// both modes of `parse`, the safe subset and the mode for OpenAPI
/// documents (`openapi=true`), what `write` writes reads back as the same
/// value: a tree equal to `value` with the same JSON text, as `stringify`
/// writes it, when each number in `value` has no `repr` or has the `repr`
/// and the value that `@json.parse` gives for that text". That holds for
/// these trees, since each number is as `@json.parse` reads it. The same
/// tree written again gives the same bytes ("Writing does no I/O"), as the
/// old random test held too.
fn Case::holds(self : Case) -> Bool {
  let trip = self.round_trip()
  let expected = Ok(trip.expected)
  trip.text is Ok(_) &&
  trip.back == expected &&
  trip.back_openapi == expected &&
  trip.same_again
}

///|
/// What became of a failing case: the document, as an escaped string, and
/// what `parse` read back from it in each mode, with every character that
/// `is_control` names as an escape (see `visible`).
fn Case::describe(self : Case) -> String {
  let trip = self.round_trip()
  let shown = (result : Result[String, String]) => {
    match result {
      Ok(value) => visible(value)
      Err(error) => "error \{visible(error)}"
    }
  }
  guard trip.text is Ok(text) else { "write raised \{shown(trip.text)}" }
  let again = if trip.same_again { "the same bytes" } else { "other bytes" }
  "written \{visible(text.escape())}\nparse: \{shown(trip.back)}\nparse with openapi=true: \{shown(trip.back_openapi)}\nwritten again: \{again}"
}

///|
/// Whether `c` is a control character (C0, DEL or C1), U+2028, U+2029 or a
/// byte order mark.
fn is_control(c : Char) -> Bool {
  let code = c.to_int()
  code < 0x20 ||
  (code >= 0x7F && code <= 0x9F) ||
  code == 0x2028 ||
  code == 0x2029 ||
  code == 0xFEFF
}

///|
/// Whether `s` holds a character that `is_control` names: a string that
/// `write` quotes and escapes, or a line of a comment in which `write`
/// makes it a space.
fn has_control(s : String) -> Bool {
  s.iter().any(is_control)
}

///|
/// `text` with each character that `is_control` names written as `\u{...}`
/// with its code in hexadecimal, as `String::escape` writes a control
/// character below U+0020, so that a failure shows every character of the
/// counterexample. A terminal may show U+0085 or U+FEFF as nothing at all,
/// so that a key `\u{85}` would look like an empty one.
fn visible(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    if is_control(c) {
      out.write_string("\\u{\{c.to_int().to_string(radix=16)}}")
    } else {
      out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// Where `write` puts a string: as a value in a mapping or a sequence, as
/// the whole document, as a key of the top mapping, or as a key of another
/// mapping.
#derive(Eq, Hash)
priv enum Place {
  Value
  Document
  TopKey
  Key
}

///|
/// Whether `write` quotes `s` in `place`: whether it writes a tree of that
/// one string, in that place, otherwise than plain. `known` keeps each
/// answer, so that over a run each string is written alone once in each
/// place.
fn quoted(
  s : String,
  place : Place,
  known : Map[(Place, String), Bool],
) -> Bool {
  if known.get((place, s)) is Some(answer) {
    return answer
  }
  let keyed = Json::object(Map::from_array([(s, Json::number(1))]))
  let answer = match place {
    Value => written(Json::array([Json::string(s)])) != "- \{s}\n"
    Document => written(Json::string(s)) != "\{s}\n"
    TopKey => written(keyed) != "\{s}: 1\n"
    Key => written(Json::object({ "k": keyed })) != "k:\n  \{s}: 1\n"
  }
  known[(place, s)] = answer
  answer
}

///|
/// What a tree holds, for the property's input classes.
priv struct Kinds {
  /// The most collections around a value, empty ones included, as `write`
  /// and `parse` count nesting.
  mut depth : Int32
  mut mapping : Bool
  mut sequence : Bool
  mut mapping_item : Bool
  mut sequence_item : Bool
  mut empty : Bool
  mut number : Bool
  mut kept_text : Bool
  mut boolean : Bool
  mut nulls : Bool
  mut plain_string : Bool
  mut quoted_string : Bool
  mut plain_key : Bool
  mut quoted_key : Bool
  mut control : Bool
  /// How many items have a comment, an empty one included.
  mut commented : Int32
  mut comment_lines : Bool
  mut empty_comment : Bool
  mut first_inner_comment : Bool
  mut comment_control : Bool
  mut escaped_pointer : Bool
}

///|
/// Records in `kinds` what the tree holds. `level` is how many collections
/// are around it; `item` says that it is an item of a sequence; `escaped`
/// that a key on its way from the root has `~` or `/`. `known` keeps how
/// `write` quotes each string in each place (see `quoted`).
fn Tree::visit(
  self : Tree,
  kinds : Kinds,
  known : Map[(Place, String), Bool],
  level~ : Int32,
  item~ : Bool,
  escaped~ : Bool,
) -> Unit {
  let collection = match self {
    Leaf(Object(_)) | Leaf(Array(_)) => true
    Leaf(_) => false
    _ => true
  }
  if collection && level + 1 > kinds.depth {
    kinds.depth = level + 1
  }
  match self {
    Leaf(Null) => kinds.nulls = true
    Leaf(True) | Leaf(False) => kinds.boolean = true
    Leaf(Number(_, repr~)) => {
      kinds.number = true
      if repr is Some(_) {
        kinds.kept_text = true
      }
    }
    Leaf(String(s)) => {
      if quoted(s, if level == 0 { Document } else { Value }, known) {
        kinds.quoted_string = true
      } else {
        kinds.plain_string = true
      }
      if has_control(s) {
        kinds.control = true
      }
    }
    Leaf(_) | Mapping([]) | Sequence([]) => kinds.empty = true
    Mapping(members) => {
      kinds.mapping = true
      if item {
        kinds.mapping_item = true
      }
      for kv in members {
        let (key, value) = kv
        if quoted(key, if level == 0 { TopKey } else { Key }, known) {
          kinds.quoted_key = true
        } else {
          kinds.plain_key = true
        }
        if has_control(key) {
          kinds.control = true
        }
        value.visit(
          kinds,
          known,
          level=level + 1,
          item=false,
          escaped=escaped || key.contains("~") || key.contains("/"),
        )
      }
    }
    Sequence(items) => {
      kinds.sequence = true
      if item {
        kinds.sequence_item = true
      }
      for i, entry in items {
        let (comment, tree) = entry
        if comment is Some(lines) {
          kinds.commented += 1
          if lines.is_empty() {
            kinds.empty_comment = true
          } else {
            kinds.comment_lines = true
          }
          if item && i == 0 {
            kinds.first_inner_comment = true
          }
          if lines.iter().any(has_control) {
            kinds.comment_control = true
          }
          if escaped {
            kinds.escaped_pointer = true
          }
        }
        tree.visit(kinds, known, level=level + 1, item=true, escaped~)
      }
    }
  }
}

///|
/// What the case's tree holds. `known` keeps how `write` quotes each string
/// in each place (see `quoted`).
fn Case::kinds(self : Case, known : Map[(Place, String), Bool]) -> Kinds {
  let kinds = {
    depth: 0,
    mapping: false,
    sequence: false,
    mapping_item: false,
    sequence_item: false,
    empty: false,
    number: false,
    kept_text: false,
    boolean: false,
    nulls: false,
    plain_string: false,
    quoted_string: false,
    plain_key: false,
    quoted_key: false,
    control: false,
    commented: 0,
    comment_lines: false,
    empty_comment: false,
    first_inner_comment: false,
    comment_control: false,
    escaped_pointer: false,
  }
  self.tree.visit(kinds, known, level=0, item=false, escaped=false)
  kinds
}

///|
test "parse(write(v)) is v for generated trees, with comments anywhere" {
  // The classes are the kinds of node, depth, scalar and comment that the
  // old random test drew, and it drew each in about the same share. At
  // ROUND_TRIP_SEED, of 3,000 cases: the header 50%, a scalar alone 50%, a
  // string written quoted 43%, null, a number, a boolean and an empty
  // collection 34% or 35% each, a mapping 33%, a sequence 32%, a key
  // written quoted 31%, a key written plain 25%, a string written plain
  // 24%, 3 levels deep or more 23%, a comment before an item 22%, a mapping
  // as an item 19%, a string or key with a control character 19%, a
  // sequence as an item 17%, an empty comment before an item 16%, a number
  // that keeps its text 15%, 5 levels deep or more 15%, a comment before
  // the first item of a sequence as an item 10%, 7 levels deep 8%, a
  // comment with a control character 6%, and a comment under a key with `~`
  // or `/` 3%, the rarest: 66 to 100 cases in each of fifteen runs at
  // other seeds, five of the old generator and ten of this one.
  //
  // How many items had a comment, over the whole run.
  let mut commented = 0
  // How `write` quotes each string in each place, as the classes ask.
  let known = Map([])
  @quickcheck.check(
    (case : Case) => case.holds(),
    observe=case => {
      let kinds = case.kinds(known)
      commented += kinds.commented
      [
        @quickcheck.classify(kinds.depth == 0, "a scalar alone"),
        @quickcheck.classify(kinds.mapping, "a mapping"),
        @quickcheck.classify(kinds.sequence, "a sequence"),
        @quickcheck.classify(kinds.mapping_item, "a mapping as an item"),
        @quickcheck.classify(kinds.sequence_item, "a sequence as an item"),
        @quickcheck.classify(kinds.empty, "an empty collection"),
        @quickcheck.classify(kinds.depth >= 3, "3 levels deep or more"),
        @quickcheck.classify(kinds.depth >= 5, "5 levels deep or more"),
        @quickcheck.classify(kinds.depth == 7, "7 levels deep, the most"),
        @quickcheck.classify(kinds.number, "a number"),
        @quickcheck.classify(kinds.kept_text, "a number that keeps its text"),
        @quickcheck.classify(kinds.boolean, "a boolean"),
        @quickcheck.classify(kinds.nulls, "null"),
        @quickcheck.classify(kinds.plain_string, "a string written plain"),
        @quickcheck.classify(kinds.quoted_string, "a string written quoted"),
        @quickcheck.classify(kinds.plain_key, "a key written plain"),
        @quickcheck.classify(kinds.quoted_key, "a key written quoted"),
        @quickcheck.classify(
          kinds.control,
          "a string or key with a control character",
        ),
        @quickcheck.classify(case.header, "the header"),
        @quickcheck.classify(kinds.comment_lines, "a comment before an item"),
        @quickcheck.classify(
          kinds.empty_comment,
          "an empty comment before an item",
        ),
        @quickcheck.classify(
          kinds.first_inner_comment,
          "a comment before the first item of a sequence as an item",
        ),
        @quickcheck.classify(
          kinds.comment_control,
          "a comment with a control character",
        ),
        @quickcheck.classify(
          kinds.escaped_pointer,
          "a comment under a key with ~ or /",
        ),
      ]
    },
    counterexample_context=Case::describe,
    count=3000,
    max_shrinks=2000,
    seed=ROUND_TRIP_SEED,
  )
  // Many items had a comment, as in the old random test.
  assert_true(commented > 1000)
}
