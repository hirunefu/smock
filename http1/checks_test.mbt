// Adversarial input for the public checks that HTTP/2 shares with the
// HTTP/1.1 parser: the request target's form and characters, the Host
// value, the token and the field value.

///|
/// The octets from 0x00 to 0xFF for which `accepts` holds, as ranges such
/// as `21-7e`. Each octet is given as the character with its value.
fn accepted_octets(accepts : (Int32) -> Bool) -> String {
  let ranges = []
  let mut first : Int32? = None
  for octet in 0..<=256 {
    let ok = octet < 256 && accepts(octet)
    match (first, ok) {
      (None, true) => first = Some(octet)
      (Some(from), false) => {
        let to = octet - 1
        ranges.push(
          if from == to {
            from.to_string(radix=16)
          } else {
            "\{from.to_string(radix=16)}-\{to.to_string(radix=16)}"
          },
        )
        first = None
      }
      _ => ()
    }
  }
  ranges.join(" ")
}

///|
/// The character with the value `octet`.
fn octet_char(octet : Int32) -> String {
  Int32::unsafe_to_char(octet).to_string()
}

///|
test "the visible-ASCII rule accepts the octets 0x21 to 0x7e alone, wherever they are" {
  inspect(
    accepted_octets(octet => @http1.is_visible_ascii(octet_char(octet))),
    content="21-7e",
  )
  inspect(
    accepted_octets(octet => {
      @http1.is_visible_ascii("/users/1?x=\{octet_char(octet)}&y=abcdefghijk")
    }),
    content="21-7e",
  )
}

///|
/// Whether the parser takes out a request with the method `meth`, GET by
/// default, whose target is `target`, written as one byte per character.
fn parses_target(target : String, meth~ : String = "GET") -> Bool {
  let head = @buffer.Buffer()
  head.write_bytesview(@utf8.encode("\{meth} "))
  for i in 0..<target.length() {
    head.write_byte(target[i].to_byte())
  }
  head.write_bytesview(b" HTTP/1.1\r\nHost: a.example\r\n\r\n")
  let parser = @http1.Parser()
  parser.feed(head.to_bytes())
  parser.next() is Complete(_)
}

///|
test "the parser takes every visible octet in a target but `#`, short or long, and refuses the others" {
  // A space ends the target, and `#` starts a fragment, which no target
  // has.
  inspect(
    accepted_octets(octet => parses_target("/\{octet_char(octet)}")),
    content="21-22 24-7e",
  )
  // Past the first eight bytes, where the head scan takes eight at a time.
  inspect(
    accepted_octets(octet => {
      parses_target("/users/1?x=abcdefghijk\{octet_char(octet)}lmnopqrstu")
    }),
    content="21-22 24-7e",
  )
}

///|
test "the origin-form check takes a path and query, or `*` alone for OPTIONS, and refuses the other forms" {
  let targets = [
    "/", "/users/1", "/users/1?x=y", "/?", "//a.example/users", "/*", "/a#b", "/#",
    "", "?x=y", "users/1", "*", "**", "*/", "* ", " *", "*?x", "*#", "x*", "http://a.example/users/1",
    "https://a.example", "a.example:443", "[::1]:8080", "a.example", "urn:x",
  ]
  let lines = []
  for target in targets {
    let verdicts = ["GET", "OPTIONS", "CONNECT"].map(meth => {
      "\{meth} \{@http1.is_origin_or_asterisk_form(target, meth~)}"
    })
    lines.push("\{shown(target)}: \{verdicts.join(", ")}")
  }
  inspect(
    lines.join("\n"),
    content=(
      #|"/": GET true, OPTIONS true, CONNECT false
      #|"/users/1": GET true, OPTIONS true, CONNECT false
      #|"/users/1?x=y": GET true, OPTIONS true, CONNECT false
      #|"/?": GET true, OPTIONS true, CONNECT false
      #|"//a.example/users": GET true, OPTIONS true, CONNECT false
      #|"/*": GET true, OPTIONS true, CONNECT false
      #|"/a#b": GET false, OPTIONS false, CONNECT false
      #|"/#": GET false, OPTIONS false, CONNECT false
      #|"": GET false, OPTIONS false, CONNECT false
      #|"?x=y": GET false, OPTIONS false, CONNECT false
      #|"users/1": GET false, OPTIONS false, CONNECT false
      #|"*": GET false, OPTIONS true, CONNECT false
      #|"**": GET false, OPTIONS false, CONNECT false
      #|"*/": GET false, OPTIONS false, CONNECT false
      #|"* ": GET false, OPTIONS false, CONNECT false
      #|" *": GET false, OPTIONS false, CONNECT false
      #|"*?x": GET false, OPTIONS false, CONNECT false
      #|"*#": GET false, OPTIONS false, CONNECT false
      #|"x*": GET false, OPTIONS false, CONNECT false
      #|"http://a.example/users/1": GET false, OPTIONS false, CONNECT false
      #|"https://a.example": GET false, OPTIONS false, CONNECT false
      #|"a.example:443": GET false, OPTIONS false, CONNECT false
      #|"[::1]:8080": GET false, OPTIONS false, CONNECT false
      #|"a.example": GET false, OPTIONS false, CONNECT false
      #|"urn:x": GET false, OPTIONS false, CONNECT false
    ),
  )
}

///|
test "the authority-form check takes a host and a port, as the parser does for a CONNECT's target, and refuses the other forms" {
  let targets = [
    "a.example:443", "127.0.0.1:8080", "[::1]:80", "[v1.x]:80", "a.example:", ":443",
    "a.example", "[::1]", "a.example:https", "a.example:443/", "/a.example:443",
    "http://a.example:443", "*", "", "a example:443", "a@b.example:443", "a.example:80:80",
    "caf\u{e9}.example:443",
  ]
  inspect(
    targets
    .map(target => {
      "\{shown(target)}: \{@http1.is_authority_form(target)}, parser \{parses_target(target, meth="CONNECT")}"
    })
    .join("\n"),
    content=(
      #|"a.example:443": true, parser true
      #|"127.0.0.1:8080": true, parser true
      #|"[::1]:80": true, parser true
      #|"[v1.x]:80": true, parser true
      #|"a.example:": true, parser true
      #|":443": true, parser true
      #|"a.example": false, parser false
      #|"[::1]": false, parser false
      #|"a.example:https": false, parser false
      #|"a.example:443/": false, parser false
      #|"/a.example:443": false, parser false
      #|"http://a.example:443": false, parser false
      #|"*": false, parser false
      #|"": false, parser false
      #|"a example:443": false, parser false
      #|"a@b.example:443": false, parser false
      #|"a.example:80:80": false, parser false
      #|"caf\u{e9}.example:443": false, parser false
    ),
  )
}

///|
test "`*` with any other octet before or after it is no target, but `/*` is a path" {
  inspect(
    accepted_octets(octet => {
      @http1.is_origin_or_asterisk_form("*\{octet_char(octet)}", meth="OPTIONS")
    }),
    content="",
  )
  inspect(
    accepted_octets(octet => {
      @http1.is_origin_or_asterisk_form("\{octet_char(octet)}*", meth="OPTIONS")
    }),
    content="2f",
  )
}

///|
test "a token takes the octets of RFC 9110's tchar alone, and a field value all but the controls other than tab, and DEL" {
  inspect(
    accepted_octets(octet => @http1.is_token(octet_char(octet))),
    content="21 23-27 2a-2b 2d-2e 30-39 41-5a 5e-7a 7c 7e",
  )
  inspect(
    accepted_octets(octet => @http1.is_token("Content-\{octet_char(octet)}Type")),
    content="21 23-27 2a-2b 2d-2e 30-39 41-5a 5e-7a 7c 7e",
  )
  // Octets above 0x7f stand for characters beyond ASCII, which a field
  // value takes and writes as UTF-8.
  inspect(
    accepted_octets(octet => @http1.is_field_value(octet_char(octet))),
    content="9 20-7e 80-ff",
  )
  inspect(
    accepted_octets(octet => {
      @http1.is_field_value("text/plain; \{octet_char(octet)}charset=utf-8")
    }),
    content="9 20-7e 80-ff",
  )
}

///|
test "a character beyond ASCII is no visible ASCII and no token, whatever its low byte, and a field value takes it" {
  // Each of these has a low byte that is visible ASCII, a tab or LF.
  let texts = [
    "\u{121}", "\u{17e}", "\u{ff21}", "\u{109}", "\u{10a}", "\u{1f600}",
  ]
  inspect(
    texts
    .map(text => {
      "\{shown(text)}: visible \{@http1.is_visible_ascii(text)}, token \{@http1.is_token(text)}, field value \{@http1.is_field_value(text)}"
    })
    .join("\n"),
    content=(
      #|"\u{121}": visible false, token false, field value true
      #|"\u{17e}": visible false, token false, field value true
      #|"\u{ff21}": visible false, token false, field value true
      #|"\u{109}": visible false, token false, field value true
      #|"\u{10a}": visible false, token false, field value true
      #|"\u{1f600}": visible false, token false, field value true
    ),
  )
}

///|
test "empty input is a field value, a Host value and visible ASCII, but no token and no target" {
  inspect(
    [
      "visible \{@http1.is_visible_ascii("")}",
      "origin or asterisk \{@http1.is_origin_or_asterisk_form("", meth="GET")}",
      "token \{@http1.is_token("")}",
      "field value \{@http1.is_field_value("")}",
      "host \{@http1.is_host_value("")}",
    ].join(", "),
    content=(
      #|visible true, origin or asterisk false, token false, field value true, host true
    ),
  )
}

///|
test "a Host value is a host and an optional port: names, IPv4 and IPv6 literals, trailing dots and bad octets" {
  let ports = [
    "a.example:8080", "a.example:", "a.example:0", "a.example:65536", ":80", "a.example:80a",
    "a.example:-1", "a.example: 80", "a.example:80:80", "a.example::80",
  ]
  // An IPv4 address out of range, or with a leading zero, is still a
  // registered name.
  let ipv4 = ["192.0.2.1", "192.0.2.1:80", "192.0.2.256", "192.0.02.1"]
  let ip_literals = [
    "[::1]", "[::1]:8080", "[2001:db8::1]", "[2001:db8:0:0:0:0:0:1]", "[::ffff:192.0.2.1]:443",
    "[v1.x]", "[V7.a:b]", "[::]", "::1", "[::1", "::1]", "[::1]x", "[::1]:", "[::1]:x",
    "[1:2:3:4:5:6:7:8:9]", "[1::2::3]", "[12345::1]", "[g::1]", "[::256.1.1.1]",
    "[192.0.2.1]", "[]", "[v.x]", "[v1.]",
  ]
  let trailing_dots = ["a.example.", "a.example.:80", "a..example", ".", ".."]
  let percent_encoded = ["a%41.example", "a%4.example", "a%zz.example", "a%"]
  let bad_octets = [
    "a example", "a\texample", "a\u{0}example", "a/example", "a@example", "a\\example",
    "caf\u{e9}.example", "a.example\r\nX: 1",
  ]
  let hosts = [
    ..ports, ..ipv4, ..ip_literals, ..trailing_dots, ..percent_encoded, ..bad_octets,
  ]
  inspect(
    hosts
    .map(host => "\{shown(host)}: \{@http1.is_host_value(host)}")
    .join("\n"),
    content=(
      #|"a.example:8080": true
      #|"a.example:": true
      #|"a.example:0": true
      #|"a.example:65536": true
      #|":80": true
      #|"a.example:80a": false
      #|"a.example:-1": false
      #|"a.example: 80": false
      #|"a.example:80:80": false
      #|"a.example::80": false
      #|"192.0.2.1": true
      #|"192.0.2.1:80": true
      #|"192.0.2.256": true
      #|"192.0.02.1": true
      #|"[::1]": true
      #|"[::1]:8080": true
      #|"[2001:db8::1]": true
      #|"[2001:db8:0:0:0:0:0:1]": true
      #|"[::ffff:192.0.2.1]:443": true
      #|"[v1.x]": true
      #|"[V7.a:b]": true
      #|"[::]": true
      #|"::1": false
      #|"[::1": false
      #|"::1]": false
      #|"[::1]x": false
      #|"[::1]:": true
      #|"[::1]:x": false
      #|"[1:2:3:4:5:6:7:8:9]": false
      #|"[1::2::3]": false
      #|"[12345::1]": false
      #|"[g::1]": false
      #|"[::256.1.1.1]": false
      #|"[192.0.2.1]": false
      #|"[]": false
      #|"[v.x]": false
      #|"[v1.]": false
      #|"a.example.": true
      #|"a.example.:80": true
      #|"a..example": true
      #|".": true
      #|"..": true
      #|"a%41.example": true
      #|"a%4.example": false
      #|"a%zz.example": false
      #|"a%": false
      #|"a example": false
      #|"a\texample": false
      #|"a\u{00}example": false
      #|"a/example": false
      #|"a@example": false
      #|"a\\example": false
      #|"caf\u{e9}.example": false
      #|"a.example\r\nX: 1": false
    ),
  )
  // A registered name takes unreserved characters and sub-delims, and `%`
  // only before two hexadecimal digits.
  inspect(
    accepted_octets(octet => {
      @http1.is_host_value("a\{octet_char(octet)}b.example:443")
    }),
    content=(
      #|21 24 26-2e 30-39 3b 3d 41-5a 5f 61-7a 7e
    ),
  )
  // IP literals at the edges of RFC 3986, section 3.2.2. An IPv6 address is
  // eight groups of one to four hexadecimal digits, where an IPv4 address
  // may stand for the last two (`ls32`) and nowhere else, and one `::` for
  // one or more groups, so that the groups written around it are seven at
  // most. An IPv4 address is four numbers from 0 to 255 (`dec-octet`). An
  // IPvFuture is `v`, hexadecimal digits, `.`, then unreserved characters,
  // sub-delims and colons, at least one of each part.
  let edges = [
    "[1:2:3:4:5:6:192.0.2.1]", "[1:2:3:4:5:192.0.2.1]", "[1:2:3:4:5:6:7:192.0.2.1]",
    "[192.0.2.1::1]", "[::1:2:3:4:5:6:7]", "[1:2:3::4:5:6:7]", "[1:2:3:4:5:6:7::]",
    "[::1:2:3:4:5:6:7:8]", "[1:2:3:4::5:6:7:8]", "[1:2:3:4:5:6:7::8]", "[::1:2:3:4:5:192.0.2.1]",
    "[::1:2:3:4:5:6:192.0.2.1]", "[::0.0.0.0]", "[::255.255.255.255]", "[::255.255.255.256]",
    "[vf.x]", "[vF.x]", "[vg.x]", "[vG.x]", "[v1.!$&'()*+,;=:-._~aZ9]", "[v1.@]",
    "[v1.x/]", "[v1.%41]",
  ]
  inspect(
    edges
    .map(host => "\{shown(host)}: \{@http1.is_host_value(host)}")
    .join("\n"),
    content=(
      #|"[1:2:3:4:5:6:192.0.2.1]": true
      #|"[1:2:3:4:5:192.0.2.1]": false
      #|"[1:2:3:4:5:6:7:192.0.2.1]": false
      #|"[192.0.2.1::1]": false
      #|"[::1:2:3:4:5:6:7]": true
      #|"[1:2:3::4:5:6:7]": true
      #|"[1:2:3:4:5:6:7::]": true
      #|"[::1:2:3:4:5:6:7:8]": false
      #|"[1:2:3:4::5:6:7:8]": false
      #|"[1:2:3:4:5:6:7::8]": false
      #|"[::1:2:3:4:5:192.0.2.1]": true
      #|"[::1:2:3:4:5:6:192.0.2.1]": false
      #|"[::0.0.0.0]": true
      #|"[::255.255.255.255]": true
      #|"[::255.255.255.256]": false
      #|"[vf.x]": true
      #|"[vF.x]": true
      #|"[vg.x]": false
      #|"[vG.x]": false
      #|"[v1.!$&'()*+,;=:-._~aZ9]": true
      #|"[v1.@]": false
      #|"[v1.x/]": false
      #|"[v1.%41]": false
    ),
  )
}

///|
/// Whether `value`, an Expect field value, asks for `100 Continue` as RFC
/// 9110 reads it, written with core's own string functions: one of the
/// elements of its comma-separated list, without the white space around
/// it, is `100-continue` in any case.
fn reference_expects_continue(value : String) -> Bool {
  value
  .split(",")
  .any(element => element.trim(char_set=" \t").to_lower() == "100-continue")
}

///|
test "the 100-continue check finds the expectation in any case, among other elements and with white space around it, and nothing else" {
  let values = [
    "100-continue", "100-Continue", "100-CONTINUE", " \t100-continue\t ", "x, 100-continue",
    "100-continue,x", ",,100-continue,,", "100-continue; x", "100-continuex", "100-continu",
    "x100-continue", "100 -continue", "100-cont\u{130}nue", "\u{130}", "", " , ",
  ]
  inspect(
    values
    .map(value => "\{shown(value)} \{@http1.expects_continue(value)}")
    .join("\n"),
    content=(
      #|"100-continue" true
      #|"100-Continue" true
      #|"100-CONTINUE" true
      #|" \t100-continue\t " true
      #|"x, 100-continue" true
      #|"100-continue,x" true
      #|",,100-continue,," true
      #|"100-continue; x" false
      #|"100-continuex" false
      #|"100-continu" false
      #|"x100-continue" false
      #|"100 -continue" false
      #|"100-cont\u{130}nue" false
      #|"\u{130}" false
      #|"" false
      #|" , " false
    ),
  )
  // Almost matches. RFC 9110, section 10.1.1: the one expectation is
  // `100-continue`, and the Expect field value is case-insensitive. An
  // expectation is a token, with an optional value and parameters after `=`
  // (section 10.1.1), and a token's characters are all US-ASCII (section
  // 5.6.2: tchar). So an element with a character beyond US-ASCII and no
  // `=` is no expectation, as in the rows of U+0130 above. In US-ASCII only
  // the letters have a case: the Unicode Character Database maps no other
  // character of it to another case. So an element with another first
  // character is not `100-continue`, nor is one with a code unit that
  // differs from a digit or the hyphen in bit 0x20 alone, as an upper-case
  // letter differs from its lower case: U+0011 for `1`, U+0010 for `0`, CR
  // for `-`.
  let almost = [
    "200-continue", "\u{11}00-continue", "1\u{10}0-continue", "10\u{10}-continue",
    "100\rcontinue",
  ]
  inspect(
    almost
    .map(value => "\{shown(value)} \{@http1.expects_continue(value)}")
    .join("\n"),
    content=(
      #|"200-continue" false
      #|"\u{11}00-continue" false
      #|"1\u{10}0-continue" false
      #|"10\u{10}-continue" false
      #|"100\rcontinue" false
    ),
  )
}

///|
test "the 100-continue check agrees with RFC 9110's reading for every value of up to four pieces" {
  let pieces = [
    "100-continue", "100-Continue", "100-continuE", "100-continu", "e", "x", "\u{130}",
    " ", "\t", ",", "\u{0}",
  ]
  let values = [""]
  let mut from = 0
  for _ in 0..<4 {
    let to = values.length()
    for i in from..<to {
      for piece in pieces {
        values.push(values[i] + piece)
      }
    }
    from = to
  }
  let mut differ = 0
  for value in values {
    if @http1.expects_continue(value) != reference_expects_continue(value) {
      differ += 1
    }
  }
  inspect(
    "\{values.length()} values, \{differ} differ",
    content=(
      #|16105 values, 0 differ
    ),
  )
}
