// Seam 1 tests of form conditions, `body: { form: … }`: the fields of an
// application/x-www-form-urlencoded body, decoded as query parameters are,
// matched by name with the value conditions and operators of a query
// parameter, only when the request says the body is a form.

///|
/// The media type of a form body.
let form_type : String = "application/x-www-form-urlencoded"

///|
/// The ID of the Stub that answered each `POST /`, or `none`, one per line,
/// after the request's Content-Type, if any, and body. A request is given
/// as (Content-Type, body).
fn posted(h : Harness, requests : Array[(String?, String)]) -> String {
  requests
  .map(r => {
    let (content_type, body) = r
    let headers = match content_type {
      Some(value) => [("Content-Type", value)]
      None => []
    }
    let winner = match matched_id(h.send("POST", "/", headers~, body~)) {
      Some(id) => id
      None => "none"
    }
    let shown = match content_type {
      Some(value) => "[\{value}] "
      None => ""
    }
    "\{shown}\{body.escape()} -> \{winner}"
  })
  .join("\n")
}

///|
test "a form condition holds for the fields of a form body, decoded as query parameters are, whatever their order" {
  let h = stubs([
    (
      #|{ "id": "login", "mock": "m",
      #|  "request": { "body": { "form": { "username": "alice smith", "note": "a+b=c&d" } } },
      #|  "response": { "status": 200 } }
    ),
  ])
  let form = Some(form_type)
  inspect(
    posted(h, [
      (form, "username=alice+smith&note=a%2Bb%3Dc%26d"),
      (form, "note=a%2bb%3dc%26d&username=alice%20smith"),
      (form, "user%6Eame=alice+smith&&note=a%2Bb%3Dc%26d&"),
      (form, "username=alice+smith&note=a+b=c&d"),
      (form, "username=alice+smith"),
      (form, "username=alice&note=a%2Bb%3Dc%26d"),
    ]),
    content=(
      #|[application/x-www-form-urlencoded] "username=alice+smith&note=a%2Bb%3Dc%26d" -> login
      #|[application/x-www-form-urlencoded] "note=a%2bb%3dc%26d&username=alice%20smith" -> login
      #|[application/x-www-form-urlencoded] "user%6Eame=alice+smith&&note=a%2Bb%3Dc%26d&" -> login
      #|[application/x-www-form-urlencoded] "username=alice+smith&note=a+b=c&d" -> none
      #|[application/x-www-form-urlencoded] "username=alice+smith" -> none
      #|[application/x-www-form-urlencoded] "username=alice&note=a%2Bb%3Dc%26d" -> none
    ),
  )
  // Characters outside the BMP, and U+FFFF, the last one inside it, in a
  // name or a value. The WHATWG URL Standard's
  // application/x-www-form-urlencoded parser percent-decodes the name and
  // the value and runs "UTF-8 decode without BOM" on them, and RFC 3629,
  // section 3, gives each character's octets ("0000 0800-0000 FFFF |
  // 1110xxxx 10xxxxxx 10xxxxxx", "0001 0000-0010 FFFF | 11110xxx 10xxxxxx
  // 10xxxxxx 10xxxxxx"): U+FFFF is EF BF BF, U+10000 F0 90 80 80, U+10400
  // F0 90 90 80, U+1F600 F0 9F 98 80 and U+1F601 F0 9F 98 81. Names and
  // values are compared exactly (matching.md, "Form fields": "Names are
  // compared exactly, case and all"; "an exact value"), so another
  // character is no match, nor is a name with one more character. The
  // Stubs write the characters as JSON escapes, a character outside the
  // BMP as its UTF-16 surrogate pair (RFC 8259, section 7).
  let wide = stubs([
    (
      #|{ "id": "u10000", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\ud800\udc00" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "uffff", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\uffff" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "u1f600", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\ud83d\ude00" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "named", "mock": "m",
      #|  "request": { "body": { "form": { "\ud83d\ude00": "x" } } },
      #|  "response": { "status": 200 } }
    ),
  ])
  inspect(
    posted(wide, [
      (form, "v=%F0%90%80%80"),
      (form, "v=%EF%BF%BF"),
      (form, "v=%F0%9F%98%80"),
      (form, "%F0%9F%98%80=x"),
      (form, "v=%F0%9F%98%81"),
      (form, "v=%F0%90%90%80"),
      (form, "v%F0%9F%98%80=x"),
    ]),
    content=(
      #|[application/x-www-form-urlencoded] "v=%F0%90%80%80" -> u10000
      #|[application/x-www-form-urlencoded] "v=%EF%BF%BF" -> uffff
      #|[application/x-www-form-urlencoded] "v=%F0%9F%98%80" -> u1f600
      #|[application/x-www-form-urlencoded] "%F0%9F%98%80=x" -> named
      #|[application/x-www-form-urlencoded] "v=%F0%9F%98%81" -> none
      #|[application/x-www-form-urlencoded] "v=%F0%90%90%80" -> none
      #|[application/x-www-form-urlencoded] "v%F0%9F%98%80=x" -> none
    ),
  )
  // Sequences that are not UTF-8, and characters at the edges of what UTF-8
  // allows. The parser's "UTF-8 decode without BOM" runs the WHATWG
  // Encoding Standard's UTF-8 decoder (section 8.1.1) in replacement mode,
  // which pushes U+FFFD for each error (section 4.1, "process an item"). A
  // byte that starts no sequence, as 80 or C0, is an error alone
  // ("Otherwise, return error"). After E0 the next byte must be from A0,
  // after F0 from 90, after ED up to 9F, after F4 up to 8F, and any other
  // continuation byte from 80 to BF;
  // a byte out of that range is an error and is read again ("Restore byte
  // to ioQueue"). So E0 80 80, an overlong U+0000, and ED A0 80, the
  // surrogate U+D800, are three U+FFFD, F4 90 80 80, above U+10FFFF, is
  // four, C2 C0 and E2 82 C0 are two, and C3 41 is U+FFFD and `A`. A
  // sequence cut short at the end of the value is one ("If byte is
  // end-of-queue and UTF-8 bytes needed is not 0, then set UTF-8 bytes
  // needed to 0 and return error"). E0 A0 80 is U+0800 and ED 9F BF is
  // U+D7FF (RFC 3629, section 4: "%xE0 %xA0-BF UTF8-tail", "%xED %x80-9F
  // UTF8-tail").
  //
  // The other edges of RFC 3629's table (section 3): U+007F is 7F, the
  // last character of one octet, and U+0080 and U+07FF are C2 80 and DF BF,
  // the first and the last of two ("0000 0080-0000 07FF | 110xxxxx
  // 10xxxxxx"). Just past the edges, by the decoder's steps above: C1 and
  // F5 start no sequence, so C1 BF, an overlong U+007F, is two U+FFFD and
  // F5 80 80 80, above U+10FFFF, is four; F0 8F BF BF, an overlong U+FFFF,
  // is four, ED BF BF, the surrogate U+DFFF, is three, and F0 90 80, cut
  // short at the end, is one.
  let ill = stubs([
    (
      #|{ "id": "fffd1", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\ufffd" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "fffd2", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\ufffd\ufffd" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "fffd3", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\ufffd\ufffd\ufffd" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "fffd4", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\ufffd\ufffd\ufffd\ufffd" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "fffd-a", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\ufffdA" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "u0800", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\u0800" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "ud7ff", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\ud7ff" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "u007f", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\u007f" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "u0080", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\u0080" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "u07ff", "mock": "m",
      #|  "request": { "body": { "form": { "v": "\u07ff" } } },
      #|  "response": { "status": 200 } }
    ),
  ])
  inspect(
    posted(ill, [
      (form, "v=%80"),
      (form, "v=%C3"),
      (form, "v=%C3A"),
      (form, "v=%C2%C0"),
      (form, "v=%E2%82%C0"),
      (form, "v=%E0%80%80"),
      (form, "v=%ED%A0%80"),
      (form, "v=%F4%90%80%80"),
      (form, "v=%E0%A0%80"),
      (form, "v=%ED%9F%BF"),
      (form, "v=%7F"),
      (form, "v=%C2%80"),
      (form, "v=%DF%BF"),
      (form, "v=%C1%BF"),
      (form, "v=%F5%80%80%80"),
      (form, "v=%F0%8F%BF%BF"),
      (form, "v=%ED%BF%BF"),
      (form, "v=%F0%90%80"),
    ]),
    content=(
      #|[application/x-www-form-urlencoded] "v=%80" -> fffd1
      #|[application/x-www-form-urlencoded] "v=%C3" -> fffd1
      #|[application/x-www-form-urlencoded] "v=%C3A" -> fffd-a
      #|[application/x-www-form-urlencoded] "v=%C2%C0" -> fffd2
      #|[application/x-www-form-urlencoded] "v=%E2%82%C0" -> fffd2
      #|[application/x-www-form-urlencoded] "v=%E0%80%80" -> fffd3
      #|[application/x-www-form-urlencoded] "v=%ED%A0%80" -> fffd3
      #|[application/x-www-form-urlencoded] "v=%F4%90%80%80" -> fffd4
      #|[application/x-www-form-urlencoded] "v=%E0%A0%80" -> u0800
      #|[application/x-www-form-urlencoded] "v=%ED%9F%BF" -> ud7ff
      #|[application/x-www-form-urlencoded] "v=%7F" -> u007f
      #|[application/x-www-form-urlencoded] "v=%C2%80" -> u0080
      #|[application/x-www-form-urlencoded] "v=%DF%BF" -> u07ff
      #|[application/x-www-form-urlencoded] "v=%C1%BF" -> fffd2
      #|[application/x-www-form-urlencoded] "v=%F5%80%80%80" -> fffd4
      #|[application/x-www-form-urlencoded] "v=%F0%8F%BF%BF" -> fffd4
      #|[application/x-www-form-urlencoded] "v=%ED%BF%BF" -> fffd3
      #|[application/x-www-form-urlencoded] "v=%F0%90%80" -> fffd1
    ),
  )
  // A `%` that starts no escape is itself. The WHATWG URL Standard's
  // percent-decode (section 1.3) appends the `%` as it is "if byte is 0x25
  // (%) and the next two bytes after byte in input are not" ASCII hex
  // digits, then the bytes after it as they are; so `%4` at the end of a
  // value, `%Z1` and `%1Z` are decoded to themselves (matching.md, "Form
  // fields": "Fields are decoded as query parameters are").
  let percent = stubs([
    (
      #|{ "id": "pct-4", "mock": "m",
      #|  "request": { "body": { "form": { "v": "%4" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "pct-z1", "mock": "m",
      #|  "request": { "body": { "form": { "v": "%Z1" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "pct-1z", "mock": "m",
      #|  "request": { "body": { "form": { "v": "%1Z" } } },
      #|  "response": { "status": 200 } }
    ),
  ])
  inspect(
    posted(percent, [(form, "v=%4"), (form, "v=%Z1"), (form, "v=%1Z")]),
    content=(
      #|[application/x-www-form-urlencoded] "v=%4" -> pct-4
      #|[application/x-www-form-urlencoded] "v=%Z1" -> pct-z1
      #|[application/x-www-form-urlencoded] "v=%1Z" -> pct-1z
    ),
  )
}

///|
test "a form condition holds only when the media type of the Content-Type is a form's, in any case and with any parameters; otherwise every form condition fails, $not included" {
  let h = stubs([
    (
      #|{ "id": "alice", "mock": "m",
      #|  "request": { "body": { "form": { "username": "alice" } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "not-remembered", "mock": "m",
      #|  "request": { "body": { "form": { "remember": { "$not": "1" } } } },
      #|  "response": { "status": 200 } }
    ),
  ])
  let form = Some(form_type)
  inspect(
    posted(h, [
      (form, "username=alice"),
      (
        Some("Application/X-WWW-Form-URLEncoded;charset=UTF-8"),
        "username=alice",
      ),
      (
        Some("application/x-www-form-urlencoded ; charset=utf-8"),
        "username=alice",
      ),
      (form, "username=bob"),
      (form, ""),
      (Some("application/json"), "username=alice"),
      (Some("text/plain"), "username=bob"),
      (Some("multipart/form-data; boundary=x"), "username=bob"),
      (Some("application/x-www-form-urlencoded-x"), "username=bob"),
      (Some(""), "username=bob"),
      (None, "username=alice"),
    ]),
    content=(
      #|[application/x-www-form-urlencoded] "username=alice" -> alice
      #|[Application/X-WWW-Form-URLEncoded;charset=UTF-8] "username=alice" -> alice
      #|[application/x-www-form-urlencoded ; charset=utf-8] "username=alice" -> alice
      #|[application/x-www-form-urlencoded] "username=bob" -> not-remembered
      #|[application/x-www-form-urlencoded] "" -> not-remembered
      #|[application/json] "username=alice" -> none
      #|[text/plain] "username=bob" -> none
      #|[multipart/form-data; boundary=x] "username=bob" -> none
      #|[application/x-www-form-urlencoded-x] "username=bob" -> none
      #|[] "username=bob" -> none
      #|"username=alice" -> none
    ),
  )
}

///|
test "an empty form condition holds only when the Content-Type says the body is a form, as an empty json condition needs JSON; its failure counts once, as body" {
  let h = stubs([
    (
      #|{ "id": "any-form", "mock": "m", "request": { "body": { "form": {} } },
      #|  "response": { "status": 200 } }
    ),
  ])
  inspect(
    posted(h, [
      (Some(form_type), "a=1"),
      (Some(form_type), ""),
      (Some("Application/X-WWW-Form-URLEncoded; charset=UTF-8"), "a=1"),
      (Some("application/json"), "{}"),
      (None, "a=1"),
    ]),
    content=(
      #|[application/x-www-form-urlencoded] "a=1" -> any-form
      #|[application/x-www-form-urlencoded] "" -> any-form
      #|[Application/X-WWW-Form-URLEncoded; charset=UTF-8] "a=1" -> any-form
      #|[application/json] "{}" -> none
      #|"a=1" -> none
    ),
  )
  json_inspect(
    explanation(
      h,
      "POST",
      "/",
      headers=[("Content-Type", "application/json")],
      body="{}",
    ),
    content={
      "stub": "any-form",
      "stubSource": "file",
      "failed": [
        { "condition": "body", "expected": { "form": {} }, "actual": ["{}"] },
      ],
    },
  )
}

///|
test "with several Content-Type fields, the first one says whether the body is a form" {
  let h = stubs([
    (
      #|{ "id": "alice", "mock": "m",
      #|  "request": { "body": { "form": { "username": "alice" } } },
      #|  "response": { "status": 200 } }
    ),
  ])
  inspect(
    winners(h, [
      (
        "POST",
        "/",
        [("Content-Type", form_type), ("Content-Type", "application/json")],
        "username=alice",
      ),
      (
        "POST",
        "/",
        [("Content-Type", "application/json"), ("content-type", form_type)],
        "username=alice",
      ),
    ]),
    content=(
      #|POST / [Content-Type: application/x-www-form-urlencoded] [Content-Type: application/json] "username=alice" -> alice
      #|POST / [Content-Type: application/json] [content-type: application/x-www-form-urlencoded] "username=alice" -> none
    ),
  )
}

///|
test "a form field takes patterns, $not and $exists as a query parameter does: a repeated field matches when any value does, and $not when none does" {
  let one = (stub : String) => {
    stubs([
      "{ \"id\": \"s\", \"mock\": \"m\", \"request\": { \"body\": { \"form\": \{stub} } }, \"response\": { \"status\": 200 } }",
    ])
  }
  let form = Some(form_type)
  let out = []
  for
    case in [
      (
        "{ \"tag\": { \"pattern\": \"urgent|high\" } }",
        [
          "tag=low&tag=high", "tag=high&tag=low", "tag=low&tag=normal", "tag", "",
        ],
      ),
      (
        "{ \"role\": { \"$not\": \"admin\" } }",
        [
          "role=user&role=admin", "role=user&role=guest", "role=", "", "roles=admin",
        ],
      ),
      (
        "{ \"coupon\": { \"$exists\": true } }",
        ["coupon=SAVE10", "coupon=", "coupon", "coupons=SAVE10", ""],
      ),
      (
        "{ \"coupon\": { \"$exists\": false } }",
        ["coupon", "coupons=SAVE10", ""],
      ),
      (
        "{ \"$filter\": { \"$not\": { \"$not\": \"a\" } } }",
        ["$filter=a", "%24filter=b&%24filter=a", "filter=a"],
      ),
    ] {
    let (condition, bodies) = case
    out.push(condition)
    out.push(posted(one(condition), bodies.map(body => (form, body))))
  }
  inspect(
    out.join("\n"),
    content=(
      #|{ "tag": { "pattern": "urgent|high" } }
      #|[application/x-www-form-urlencoded] "tag=low&tag=high" -> s
      #|[application/x-www-form-urlencoded] "tag=high&tag=low" -> s
      #|[application/x-www-form-urlencoded] "tag=low&tag=normal" -> none
      #|[application/x-www-form-urlencoded] "tag" -> none
      #|[application/x-www-form-urlencoded] "" -> none
      #|{ "role": { "$not": "admin" } }
      #|[application/x-www-form-urlencoded] "role=user&role=admin" -> none
      #|[application/x-www-form-urlencoded] "role=user&role=guest" -> s
      #|[application/x-www-form-urlencoded] "role=" -> s
      #|[application/x-www-form-urlencoded] "" -> s
      #|[application/x-www-form-urlencoded] "roles=admin" -> s
      #|{ "coupon": { "$exists": true } }
      #|[application/x-www-form-urlencoded] "coupon=SAVE10" -> s
      #|[application/x-www-form-urlencoded] "coupon=" -> s
      #|[application/x-www-form-urlencoded] "coupon" -> s
      #|[application/x-www-form-urlencoded] "coupons=SAVE10" -> none
      #|[application/x-www-form-urlencoded] "" -> none
      #|{ "coupon": { "$exists": false } }
      #|[application/x-www-form-urlencoded] "coupon" -> none
      #|[application/x-www-form-urlencoded] "coupons=SAVE10" -> s
      #|[application/x-www-form-urlencoded] "" -> s
      #|{ "$filter": { "$not": { "$not": "a" } } }
      #|[application/x-www-form-urlencoded] "$filter=a" -> s
      #|[application/x-www-form-urlencoded] "%24filter=b&%24filter=a" -> s
      #|[application/x-www-form-urlencoded] "filter=a" -> none
    ),
  )
}

///|
test "a form pattern matches the decoded value, with U+FFFD for each byte that is not UTF-8" {
  let h = stubs([
    "{ \"id\": \"s\", \"mock\": \"m\", \"request\": { \"body\": { \"form\": { \"v\": { \"pattern\": \"caf. au lait|x.y\" } } } }, \"response\": { \"status\": 200 } }",
  ])
  let form = Some(form_type)
  inspect(
    posted(h, [
      (form, "v=caf%C3%A9+au+lait"),
      (form, "v=café%20au%20lait"),
      (form, "v=xzy"),
      (form, "v=x%FFy"),
      (form, "v=x%FF%FEy"),
      (form, "v=x+y"),
    ]),
    content=(
      #|[application/x-www-form-urlencoded] "v=caf%C3%A9+au+lait" -> s
      #|[application/x-www-form-urlencoded] "v=café%20au%20lait" -> s
      #|[application/x-www-form-urlencoded] "v=xzy" -> s
      #|[application/x-www-form-urlencoded] "v=x%FFy" -> s
      #|[application/x-www-form-urlencoded] "v=x%FF%FEy" -> none
      #|[application/x-www-form-urlencoded] "v=x+y" -> s
    ),
  )
  // Bytes that are not UTF-8 may also come unescaped.
  let raw = (body : Bytes) => {
    let outcome = h.engine.handle(
      {
        meth: "POST",
        target: "/",
        version: "HTTP/1.1",
        headers: [("Content-Type", form_type)],
        body,
      },
      session=None,
      now=h.now,
      rand=h.rand,
    )
    matched_id(outcome)
  }
  debug_inspect(
    [raw(b"v=x\xFFy"), raw(b"v=x\xFF\xFEy"), raw(b"v=caf\xC3\xA9 au lait")],
    content=(
      #|[Some("s"), None, Some("s")]
    ),
  )
  // An escape that is the value's first byte, with no other escape or `+`
  // after it, is decoded too: the WHATWG URL Standard's percent-decode
  // turns `%78` into the byte 0x78, `x`, so the value is `xzy`.
  inspect(
    posted(h, [(form, "v=%78zy")]),
    content=(
      #|[application/x-www-form-urlencoded] "v=%78zy" -> s
    ),
  )
  // A pattern "is matched against the same value as an exact condition"
  // (matching.md, "Pattern conditions"), so each character of RFC 3629's
  // table (section 3) is one character to it, and not U+FFFD, however many
  // octets it takes: the last of one octet, U+007F; the first and the last
  // of two, U+0080 and U+07FF, and of three, U+0800 and U+FFFF; and the
  // first of four, U+10000. ED A0 80, the surrogate U+D800, is three
  // U+FFFD, since the WHATWG Encoding Standard's UTF-8 decoder finds an
  // error at each of its bytes, as for an exact condition above.
  let edges = stubs([
    (
      #|{ "id": "one", "mock": "m",
      #|  "request": { "body": { "form": { "v": { "pattern": "[^\ufffd]" } } } },
      #|  "response": { "status": 200 } }
    ),
    (
      #|{ "id": "three", "mock": "m",
      #|  "request": { "body": { "form": { "v": { "pattern": "\ufffd{3}" } } } },
      #|  "response": { "status": 200 } }
    ),
  ])
  inspect(
    posted(edges, [
      (form, "v=%7F"),
      (form, "v=%C2%80"),
      (form, "v=%DF%BF"),
      (form, "v=%E0%A0%80"),
      (form, "v=%EF%BF%BF"),
      (form, "v=%F0%90%80%80"),
      (form, "v=%ED%A0%80"),
    ]),
    content=(
      #|[application/x-www-form-urlencoded] "v=%7F" -> one
      #|[application/x-www-form-urlencoded] "v=%C2%80" -> one
      #|[application/x-www-form-urlencoded] "v=%DF%BF" -> one
      #|[application/x-www-form-urlencoded] "v=%E0%A0%80" -> one
      #|[application/x-www-form-urlencoded] "v=%EF%BF%BF" -> one
      #|[application/x-www-form-urlencoded] "v=%F0%90%80%80" -> one
      #|[application/x-www-form-urlencoded] "v=%ED%A0%80" -> three
    ),
  )
}

///|
/// A Mock `m` with one Stub, `login`, with query, header and form
/// conditions.
let form_login : String =
  #|{ "mocks": [{ "name": "m" }],
  #|  "stubs": [{ "id": "login", "mock": "m",
  #|    "request": { "method": "POST", "path": "/login",
  #|      "query": { "next": "/" }, "headers": { "X-Csrf": "t" },
  #|      "body": { "form": { "username": "alice", "pass word": { "pattern": ".{8,}" },
  #|        "remember": { "$not": "1" }, "é": { "$exists": true } } } },
  #|    "response": { "status": 200 } }] }

///|
test "the Near miss names each failed form field once, after the headers, as form:<name>, with the name escaped in the header as a query name is" {
  let h = harness([("m.json", form_login)])
  let form = ("Content-Type", form_type)
  inspect(
    near_misses(h, [
      (
        "POST",
        "/login?next=/",
        [form, ("X-Csrf", "t")],
        "username=alice&pass+word=12345678&%C3%A9",
      ),
      ("POST", "/login", [form], "username=bob&remember=1&pass%20word=1234"),
      (
        "POST",
        "/login?next=/",
        [("Content-Type", "application/json"), ("X-Csrf", "t")],
        "username=alice&pass+word=12345678&%C3%A9",
      ),
    ]),
    content=(
      #|POST /login?next=/ [Content-Type: application/x-www-form-urlencoded] [X-Csrf: t] "username=alice&pass+word=12345678&%C3%A9" -> none
      #|POST /login [Content-Type: application/x-www-form-urlencoded] "username=bob&remember=1&pass%20word=1234" -> login; failed=query:next,header:x-csrf,form:username,form:pass%20word,form:remember,form:%C3%A9
      #|POST /login?next=/ [Content-Type: application/json] [X-Csrf: t] "username=alice&pass+word=12345678&%C3%A9" -> login; failed=form:username,form:pass%20word,form:remember,form:%C3%A9
    ),
  )
}

///|
test "the Near miss shows a failed form field as the Stub writes it, with every value the body carries for the field, none when it is absent or the body is not a form" {
  let h = harness([("m.json", form_login)])
  let csrf = ("X-Csrf", "t")
  json_inspect(
    explanation(
      h,
      "POST",
      "/login?next=/",
      headers=[("Content-Type", form_type), csrf],
      body="username=bob&remember=0&username=carol&remember=1&pass+word=a+b",
    ),
    content={
      "stub": "login",
      "stubSource": "file",
      "failed": [
        {
          "condition": "form:username",
          "expected": "alice",
          "actual": ["bob", "carol"],
        },
        {
          "condition": "form:pass word",
          "expected": { "pattern": ".{8,}" },
          "actual": ["a b"],
        },
        {
          "condition": "form:remember",
          "expected": { "$not": "1" },
          "actual": ["0", "1"],
        },
        {
          "condition": "form:é",
          "expected": { "$exists": true },
          "actual": [],
        },
      ],
    },
  )
  json_inspect(
    explanation(
      h,
      "POST",
      "/login?next=/",
      headers=[("Content-Type", "text/plain"), csrf],
      body="username=alice&pass+word=12345678&%C3%A9",
    ),
    content={
      "stub": "login",
      "stubSource": "file",
      "failed": [
        { "condition": "form:username", "expected": "alice", "actual": [] },
        {
          "condition": "form:pass word",
          "expected": { "pattern": ".{8,}" },
          "actual": [],
        },
        {
          "condition": "form:remember",
          "expected": { "$not": "1" },
          "actual": [],
        },
        {
          "condition": "form:é",
          "expected": { "$exists": true },
          "actual": [],
        },
      ],
    },
  )
  // An empty piece between two `&` is no field: the WHATWG URL Standard's
  // application/x-www-form-urlencoded parser splits the body on `&` and,
  // "If bytes is the empty byte sequence, then continue". So each value of
  // the field is shown once, in order (matching.md, "When no Stub
  // matches": "What the request sent is every value of the [...] form
  // field [...] in order").
  json_inspect(
    explanation(
      h,
      "POST",
      "/login?next=/",
      headers=[("Content-Type", form_type), csrf],
      body="username=bob&&username=carol&pass+word=12345678&%C3%A9",
    ),
    content={
      "stub": "login",
      "stubSource": "file",
      "failed": [
        {
          "condition": "form:username",
          "expected": "alice",
          "actual": ["bob", "carol"],
        },
      ],
    },
  )
}

///|
test "the Journal keeps the values of failed form fields up to its body limit in total, as it cuts the body, cutting the last one kept, and counts them as kept" {
  let h = harness(
    [("m.json", form_login)],
    journal=@engine.JournalSettings(body_limit=60),
  )
  let headers = [("Content-Type", form_type), ("X-Csrf", "t")]
  let body = (e : Int32) => {
    "username=" +
    "b".repeat(20) +
    "&remember=" +
    "%C3%A9".repeat(e) +
    "&remember=1"
  }
  let _ = h.record(
    "POST",
    "/login?next=/",
    headers~,
    body=body(50),
    session="s",
  )
  // The username takes 20 bytes and 32 more, which leaves 8 bytes, four é,
  // of the first remember value, and none for the second.
  json_inspect(h.answered(Some("s")), content={
    "host": null,
    "mock": "m",
    "viaDefault": true,
    "stub": null,
    "nearMiss": {
      "stub": "login",
      "stubSource": "file",
      "failed": [
        {
          "condition": "form:username",
          "expected": "alice",
          "actual": ["bbbbbbbbbbbbbbbbbbbb"],
        },
        {
          "condition": "form:pass word",
          "expected": { "pattern": ".{8,}" },
          "actual": [],
        },
        {
          "condition": "form:remember",
          "expected": { "$not": "1" },
          "actual": ["éééé"],
        },
        {
          "condition": "form:é",
          "expected": { "$exists": true },
          "actual": [],
        },
      ],
    },
    "status": 404,
    "fault": null,
  })
  let one = h.stats()
  let _ = h.record(
    "POST",
    "/login?next=/",
    headers~,
    body=body(500),
    session="s",
  )
  inspect(
    "\{one}\n\{h.stats()}",
    content=(
      #|1 entries, 596 bytes, 0 evicted
      #|2 entries, 1192 bytes, 0 evicted
    ),
  )
}

///|
test "a form value that decodes longer than the body, as each byte that is not UTF-8 becomes U+FFFD, is cut to the Journal body limit though the body is not" {
  let h = harness(
    [
      (
        "m.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [{ "id": "u", "mock": "m",
          #|    "request": { "body": { "form": { "u": "x" } } },
          #|    "response": { "status": 200 } }] }
        ),
      ),
    ],
    journal=@engine.JournalSettings(body_limit=20),
  )
  // 14 bytes, whose value decodes to twelve U+FFFD, 36 bytes in UTF-8.
  let body = b"u=\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff"
  let outcome = h.engine.handle(
    {
      meth: "POST",
      target: "/",
      version: "HTTP/1.1",
      headers: [("Content-Type", form_type)],
      body,
    },
    session=None,
    now=h.now,
    rand=h.rand,
  )
  guard outcome.journal is Some(entry) else { fail("no entry") }
  h.engine.commit(entry)
  json_inspect(h.answered(None), content={
    "host": null,
    "mock": "m",
    "viaDefault": true,
    "stub": null,
    "nearMiss": {
      "stub": "u",
      "stubSource": "file",
      "failed": [
        {
          "condition": "form:u",
          "expected": "x",
          "actual": ["������"],
        },
      ],
    },
    "status": 404,
    "fault": null,
  })
}

///|
test "render lists the failed form fields of a sample request as the Near miss does" {
  let h = harness([("m.json", form_login)])
  inspect(
    [
      h.failed("login", {
        "method": "POST",
        "path": "/login",
        "query": { "next": "/" },
        "headers": { "X-Csrf": "t", "Content-Type": form_type },
        "body": "username=alice&username=bob&pass+word=x&remember=1",
      }),
      h.failed("login", {
        "method": "POST",
        "path": "/login",
        "query": { "next": "/" },
        "headers": { "X-Csrf": "t" },
        "body": "username=alice&pass+word=12345678&%C3%A9",
      }),
    ].join("\n--\n"),
    content=(
      #|form:pass word: expected {"pattern":".{8,}"}, actual ["x"]
      #|form:remember: expected {"$not":"1"}, actual ["1"]
      #|form:é: expected {"$exists":true}, actual []
      #|--
      #|form:username: expected "alice", actual []
      #|form:pass word: expected {"pattern":".{8,}"}, actual []
      #|form:remember: expected {"$not":"1"}, actual []
      #|form:é: expected {"$exists":true}, actual []
    ),
  )
}

///|
test "an Ephemeral Stub may have a form condition, and a malformed one is rejected with the messages a Definition file gets" {
  let h = harness(shop)
  let added = h.add(
    "users",
    Some("s"),
    (
      #|{ "request": { "method": "POST", "path": "/login",
      #|    "body": { "form": { "username": "alice", "remember": { "$exists": false } } } },
      #|  "response": { "status": 204 } }
    ),
  )
  let headers = [("Host", "users.svc"), ("Content-Type", form_type)]
  let out = [added]
  for body in ["username=alice", "username=alice&remember=1", "username=bob"] {
    let outcome = h.send("POST", "/login", headers~, body~, session="s")
    out.push("\{body} -> \{matched_id(outcome).unwrap_or("none")}")
  }
  out.push(
    h.problems(
      (
        #|{ "request": { "body": { "form": { "a": { "$nto": "1" } }, "pattern": "a=1" } },
        #|  "response": { "status": 200 } }
      ),
    ),
  )
  inspect(
    out.join("\n"),
    content=(
      #|eph-1
      #|username=alice -> eph-1
      #|username=alice&remember=1 -> none
      #|username=bob -> none
      #|/request/body/form/a/$nto: is not an operator: the operators here are "$not" and "$exists"
      #|/request/body: has "pattern" and "form"; give only one of "json", "pattern", "form" or "xml"
    ),
  )
}
