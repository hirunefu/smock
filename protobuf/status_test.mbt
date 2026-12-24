// google.rpc.Status, gRPC's richer error model, encoded with error details
// through the public interface. The set and the expected messages are
// protoc's, built from fixtures/protobuf/details/ with googleapis'
// status.proto (scripts/gen-protobuf-fixtures.sh), so the encoder is never
// checked against itself. The depth case alone uses the set of
// fixtures/protobuf/wellknown/, and the length it expects is counted by
// hand from protobuf's encoding. The set holds error_details.proto, not
// status.proto.

///|
/// google.rpc.Status with `code`, `message` and `details`, encoded with the
/// details set, in hex, or the error that stops it.
fn status_of(code : Int32, message : String, details : Array[Json]) -> String {
  let set = hex_set(details_set)
  @hex.encode(set.encode_status(code, message, details[:])) catch {
    err => "error: \{err}"
  }
}

///|
/// google.rpc.Status with the code 5, no message and `details`, encoded
/// with the set of fixtures/protobuf/wellknown/dynamic.proto, which holds
/// struct.proto: its length in octets, or the error that stops it.
fn well_known_status_of(details : Array[Json]) -> String {
  let set = hex_set(dynamic_set)
  let status = set.encode_status(5, "", details[:]) catch {
    err => return "error: \{err}"
  }
  "\{status.length()} octets"
}

///|
/// A Value's JSON: `count` arrays, each the only element of the one
/// before, around `last`.
fn nested_lists(count : Int32, last : Json) -> Json {
  let mut json = last
  for _ in 0..<count {
    json = Json::array([json])
  }
  json
}

///|
test "the ticket's example: NOT_FOUND, its message and an ErrorInfo, as protoc encodes them" {
  assert_eq(
    status_of(5, "no user called Ann", [
      {
        "@type": "type.googleapis.com/google.rpc.ErrorInfo",
        "reason": "USER_UNKNOWN",
        "domain": "greeter.svc",
      },
    ]),
    @hex.encode(fixture(error_info_status)),
  )
}

///|
test "a RetryInfo's Duration and a BadRequest's list are read as ProtoJSON reads them, in either spelling" {
  assert_eq(
    status_of(14, "try again", [
      {
        "@type": "type.googleapis.com/google.rpc.RetryInfo",
        "retryDelay": "1.5s",
      },
    ]),
    @hex.encode(fixture(retry_info_status)),
  )
  assert_eq(
    status_of(14, "try again", [
      {
        "@type": "type.googleapis.com/google.rpc.RetryInfo",
        "retry_delay": "1.500s",
      },
    ]),
    @hex.encode(fixture(retry_info_status)),
  )
  assert_eq(
    status_of(3, "the request is not valid", [
      {
        "@type": "type.googleapis.com/google.rpc.BadRequest",
        "fieldViolations": [
          { "field": "name", "description": "must not be empty" },
          {
            "reason": "NOT_A_NUMBER",
            "field": "version",
            "description": "must be a number",
          },
        ],
      },
    ]),
    @hex.encode(fixture(bad_request_status)),
  )
}

///|
test "details go in the order given, a map's entries sorted, and any type of the set is a detail; the message is UTF-8" {
  assert_eq(
    status_of(8, "try again ☺", [
      {
        "@type": "type.googleapis.com/google.rpc.ErrorInfo",
        "reason": "QUOTA",
        "domain": "greeter.svc",
        "metadata": { "limit": "10", "burst": "2" },
      },
      {
        "@type": "type.googleapis.com/google.rpc.RetryInfo",
        "retryDelay": "30s",
      },
      {
        "@type": "type.googleapis.com/helloworld.HelloReply",
        "message": "later",
      },
    ]),
    @hex.encode(fixture(several_status)),
  )
  // docs/grpc/metadata-and-status.md, "Error details": "A detail nests
  // as a reply of type `google.protobuf.Any` does: up to 100 levels in
  // its Any, counted as the decoder's limits count them, and a deeper
  // one is a problem at the value at fault." The maintainer chose it on
  // 2026-12-20 (the sixty-sixth round of #275's answers, point 20, #331)
  // and kept it on 2026-12-23 (the sixty-seventh round, point 2). The words
  // `nests messages deeper than 100` are encoded_well_known's, which the
  // maintainer confirmed as the code has them on 2026-12-17 (the
  // sixty-first round of #275's answers, point 1, #331).
  // The length is counted by hand from protobuf's encoding.
  inspect(
    well_known_status_of([
      {
        "@type": "type.googleapis.com/google.protobuf.Value",
        "value": nested_lists(49, Json::array([])),
      },
    ]),
    content="284 octets",
  )
}

///|
test "without details, the status holds its code and its message; an empty message is left out, and a lone surrogate is written as U+FFFD" {
  let high = (0xD800).unsafe_to_char()
  // A surrogate pair is one code point: RFC 2781, 2.2, "Construct a
  // 20-bit unsigned integer U', taking the 10 low-order bits of W1 as its
  // 10 high-order bits and the 10 low-order bits of W2 as its 10 low-order
  // bits." and "Add 0x10000 to U' to obtain the character value U." UTF-8
  // writes it in four octets (RFC 3629, section 3: "0001 0000-0010 FFFF |
  // 11110xxx 10xxxxxx 10xxxxxx 10xxxxxx"). gRPC's own test message goes
  // out as "%09%0Atest with whitespace%0D%0Aand Unicode BMP %E2%98%BA and
  // non-BMP %F0%9F%98%88%09%0A" (docs/grpc/metadata-and-status.md, "The
  // message"), and the Status "has the code and the message of
  // grpc-status and grpc-message" ("Error details"): these 62 octets,
  // U+1F608 (D83D DE08) among them. The Unicode Standard 16.0 says the
  // same. Its UTF-16 encoding form (section 3.9.2, D91) "assigns each
  // Unicode scalar value in the range U+10000..U+10FFFF to a surrogate
  // pair, according to Table 3-5": "000uuuuuxxxxxxxxxxxxxxxx |
  // 110110wwwwxxxxxx 110111xxxxxxxxxx", where "wwww = uuuuu - 1". Its
  // UTF-8 encoding form (section 3.9.3, D92) is "as specified in Table 3-6
  // and Table 3-7", and Table 3-6 gives "000uuuuu zzzzyyyy yyxxxxxx |
  // 11110uuu 10uuzzzz 10yyyyyy 10xxxxxx". U+1F608 is uuuuu 00001, zzzz
  // 1111, yyyyyy 011000 and xxxxxx 001000: f0 9f 98 88.
  inspect(
    status_of(
      14,
      "\t\ntest with whitespace\r\nand Unicode BMP ☺ and non-BMP 😈\t\n",
      [],
    ),
    content="080e123e090a74657374207769746820776869746573706163650d0a616e6420556e69636f646520424d5020e298ba20616e64206e6f6e2d424d5020f09f9888090a",
  )
  // The first and the last code points of four octets: U+10000 (D800
  // DC00) and U+10FFFF (DBFF DFFF), by RFC 3629's table. By the same row of
  // the Unicode Standard's Table 3-6, U+10000 is uuuuu 00001 and zeros, f0
  // 90 80 80, and U+10FFFF is uuuuu 10000 and ones, f4 8f bf bf.
  inspect(
    status_of(14, "\u{10000}\u{10FFFF}", []),
    content="080e1208f0908080f48fbfbf",
  )
  // The bounds of the table's shorter rows: U+007F, the last code point of
  // one octet ("0000 0000-0000 007F | 0xxxxxxx"), 7f; U+0080 and U+07FF,
  // the first and the last of two ("0000 0080-0000 07FF | 110xxxxx
  // 10xxxxxx"), c280 and dfbf; U+0800 and U+FFFF, the first and the last
  // of three ("0000 0800-0000 FFFF | 1110xxxx 10xxxxxx 10xxxxxx"), e0a080
  // and efbfbf. The Unicode Standard's UTF-8 encoding form gives the same
  // octets (section 3.9.3, D92: "as specified in Table 3-6 and Table 3-7";
  // Table 3-6, "UTF-8 Bit Distribution", "00000yyy yyxxxxxx | 110yyyyy
  // 10xxxxxx" and "zzzzyyyy yyxxxxxx | 1110zzzz 10yyyyyy 10xxxxxx"), and
  // its row "00000000 0xxxxxxx | 0xxxxxxx" gives U+007F's.
  inspect(
    [
      status_of(14, "\u{7F}", []),
      status_of(14, "\u{80}", []),
      status_of(14, "\u{7FF}", []),
      status_of(14, "\u{800}", []),
      status_of(14, "\u{FFFF}", []),
    ].join("\n"),
    content=(
      #|080e12017f
      #|080e1202c280
      #|080e1202dfbf
      #|080e1203e0a080
      #|080e1203efbfbf
    ),
  )
  // A surrogate not in a pair is written as U+FFFD, efbfbd (encode_status's
  // doc comment: "A surrogate of `message` that is not part of a pair,
  // which UTF-8 cannot hold, is written as U+FFFD"; the gRPC guide, "The
  // message": "A lone surrogate ... has no UTF-8 form, so smock encodes
  // U+FFFD in its place: it goes out as `%EF%BF%BD`"). What a pair is,
  // RFC 2781, 2.2: "2) Determine if W1 is between 0xD800 and 0xDBFF. If
  // not, the sequence is in error" and "3) If there is no W2 (that is, the
  // sequence ends with W1), or if W2 is not between 0xDC00 and 0xDFFF, the
  // sequence is in error." So a high surrogate before `a`, before a high
  // one and before U+E000 (ee8080) is not in a pair, nor is the first or
  // the last low surrogate alone, nor two low ones, nor the last high one
  // alone. The high one at the end comes last, as the older case's does.
  let last_high = (0xDBFF).unsafe_to_char()
  let low = (0xDC00).unsafe_to_char()
  let last_low = (0xDFFF).unsafe_to_char()
  inspect(
    [
      status_of(14, "\{high}a", []),
      status_of(14, "\{high}\{last_high}", []),
      status_of(14, "\{high}\u{E000}", []),
      status_of(14, "\{low}", []),
      status_of(14, "\{last_low}", []),
      status_of(14, "\{low}\{low}", []),
    ].join("\n"),
    content=(
      #|080e1204efbfbd61
      #|080e1206efbfbdefbfbd
      #|080e1206efbfbdee8080
      #|080e1203efbfbd
      #|080e1203efbfbd
      #|080e1206efbfbdefbfbd
    ),
  )
  inspect(status_of(14, "\{last_high}", []), content="080e1203efbfbd")
  // U+D7FF and U+E000, the code points on either side of the surrogates,
  // are themselves (RFC 2781, 2.2: "1) If W1 < 0xD800 or W1 > 0xDFFF, the
  // character value U is the value of W1."), in three octets (RFC 3629,
  // section 3: "0000 0800-0000 FFFF | 1110xxxx 10xxxxxx 10xxxxxx").
  inspect(status_of(14, "\u{D7FF}", []), content="080e1203ed9fbf")
  inspect(status_of(14, "\u{E000}", []), content="080e1203ee8080")
  // Field 1, the code 14; field 2, "a" and U+FFFD.
  inspect(status_of(14, "a\{high}", []), content="080e120461efbfbd")
  inspect(status_of(13, "", []), content="080d")
  // A code of 0 and an empty message are left out, "as fields at their
  // defaults are" (encode_status's doc comment), and only they.
  // status.proto, a proto3 file, has `int32 code = 1;` and
  // `string message = 2;`, and the proto3 Language Guide, "Default Field
  // Values", says "if a scalar message field is set to its default, the
  // value will not be serialized on the wire", the default being zero for
  // numeric types and the empty string for strings. A tag is
  // `(field_number << 3) | wire_type` (the encoding guide): 08 for field 1,
  // a VARINT, and 12 for field 2, a LEN. So OK without a message is the
  // empty Status, a message of one character is written, and so is the
  // code 1, CANCELLED.
  inspect(status_of(0, "", []), content="")
  inspect(status_of(0, "a", []), content="120161")
  inspect(status_of(1, "", []), content="0801")
}

///|
test "a detail that is not an Any of a type of the set is not encoded, with the JSON Pointer of the value at fault from the details" {
  let lines = [
    status_of(5, "", ["ErrorInfo"]),
    status_of(5, "", [{ "reason": "USER_UNKNOWN" }]),
    status_of(5, "", [{}]),
    status_of(5, "", [
      { "@type": "type.googleapis.com/google.rpc.ErrorInfo" },
      { "@type": "type.googleapis.com/google.rpc.Status" },
    ]),
    status_of(5, "", [{ "@type": "google.rpc.ErrorInfo" }]),
    status_of(5, "", [
      {
        "@type": "type.googleapis.com/google.rpc.ErrorInfo",
        "reasons": "USER_UNKNOWN",
      },
    ]),
    status_of(5, "", [
      { "@type": "type.googleapis.com/google.rpc.RetryInfo", "retryDelay": 1.5 },
    ]),
  ]
  inspect(
    lines.join("\n"),
    content=(
      #|error: /0: must be an object: a detail is an Any, the fields of its message beside "@type"
      #|error: /0: must give "@type", the type URL of the detail's message, such as "type.googleapis.com/google.rpc.ErrorInfo"
      #|error: /0: must give "@type", the type URL of the detail's message, such as "type.googleapis.com/google.rpc.ErrorInfo"
      #|error: /1/@type: names the type google.rpc.Status, which the Descriptor set does not define
      #|error: /0/@type: must be a type URL: / and the full name of a type of the set at its end, such as "type.googleapis.com/helloworld.HelloRequest"
      #|error: /0/reasons: is not a field of google.rpc.ErrorInfo
      #|error: /0/retryDelay: must be a duration from "-315576000000.999999999s" to "315576000000.999999999s": seconds, with at most 9 fractional digits, then "s", such as "1.500s": the field retry_delay of google.rpc.RetryInfo has the type google.protobuf.Duration
    ),
  )
  // docs/grpc/metadata-and-status.md, "Error details": "A detail nests
  // as a reply of type `google.protobuf.Any` does: up to 100 levels in
  // its Any, counted as the decoder's limits count them, and a deeper
  // one is a problem at the value at fault." The maintainer chose it on
  // 2026-12-20 (the sixty-sixth round of #275's answers, point 20, #331)
  // and kept it on 2026-12-23 (the sixty-seventh round, point 2). The words
  // `nests messages deeper than 100` are encoded_well_known's, which the
  // maintainer confirmed as the code has them on 2026-12-17 (the
  // sixty-first round of #275's answers, point 1, #331).
  inspect(
    well_known_status_of([
      {
        "@type": "type.googleapis.com/google.protobuf.Value",
        "value": nested_lists(50, Json::number(1.0)),
      },
    ]),
    content="error: /0/value/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0/0: nests messages deeper than 100",
  )
}
