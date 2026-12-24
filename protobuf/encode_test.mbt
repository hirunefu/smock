// Replies encoded from ProtoJSON through the public interface, for every
// proto3 field type; well_known_test.mbt has the well-known types. The
// bytes they are compared with are protoc's encodings of the same
// messages, written in protobuf's text format (fixtures/protobuf/replies/),
// so the encoder is never checked against itself.

///|
/// The Descriptor set of fixtures/protobuf/replies/replies.proto.
fn replies() -> @protobuf.DescriptorSet {
  @protobuf.read_descriptor_set(fixture(replies_set)) catch {
    err => abort("not a set: \{err}")
  }
}

///|
/// `json` encoded as a message of `name`, a type of fixtures/protobuf/
/// replies/replies.proto, in hex, or the error that stops it.
fn reply(name : String, json : Json) -> String {
  let set = replies()
  guard set.find_message("replies.\{name}") is Some(message) else {
    abort("no message \{name}")
  }
  @hex.encode(set.encode_json(message, json)) catch {
    err => "error: \{err}"
  }
}

///|
test "a reply with an int64 written as a string, an enum by its number and a repeated string has protoc's bytes" {
  assert_eq(
    reply("User", { "user_id": "42", "status": 1, "tags": ["a", "b"] }),
    @hex.encode(fixture(user_reply)),
  )
  assert_eq(
    reply("User", { "userId": 42, "status": "ACTIVE", "tags": ["a", "b"] }),
    @hex.encode(fixture(user_reply)),
  )
}

///|
/// `text`, JSON text, encoded as a message of `name`, a type of
/// fixtures/protobuf/replies/replies.proto, in hex, or the error that stops
/// it. JSON text keeps the digits of an integer that a double does not
/// hold, as a template's rendered reply does.
fn reply_text(name : String, text : String) -> String {
  let json = @json.parse(text) catch { err => abort("not JSON: \{err}") }
  reply(name, json)
}

///|
test "every scalar type at its largest value, in either spelling and either form of a number, has protoc's bytes" {
  let expected = @hex.encode(fixture(everything_maxima))
  assert_eq(
    reply_text(
      "Everything",
      (
        #|{"aDouble": 1.7976931348623157e308, "aFloat": 3.4028235e38,
        #| "anInt32": 2147483647, "anInt64": "9223372036854775807",
        #| "aUint32": 4294967295, "aUint64": "18446744073709551615",
        #| "aSint32": 2147483647, "aSint64": "9223372036854775807",
        #| "aFixed32": 4294967295, "aFixed64": "18446744073709551615",
        #| "anSfixed32": 2147483647, "anSfixed64": "9223372036854775807",
        #| "aBool": true, "aString": "\"\\ é ☺ 😈", "someBytes": "AAH7/w==",
        #| "status": "SUSPENDED", "alias": "r"}
      ),
    ),
    expected,
  )
  // Proto names, numbers as strings, 64-bit integers as numbers whose
  // digits JSON text keeps, URL-safe base64 without padding, an enum by
  // its number, and fields in another order.
  assert_eq(
    reply_text(
      "Everything",
      (
        #|{"renamed": "r", "status": 2, "some_bytes": "AAH7_w",
        #| "a_string": "\"\\ é ☺ 😈", "a_bool": true,
        #| "an_sfixed64": 9223372036854775807, "an_sfixed32": "2147483647",
        #| "a_fixed64": 18446744073709551615, "a_fixed32": "4294967295",
        #| "a_sint64": 9223372036854775807, "a_sint32": "2147483647",
        #| "a_uint64": 18446744073709551615, "a_uint32": "4294967295",
        #| "an_int64": 9223372036854775807, "an_int32": "2147483647",
        #| "a_float": "3.4028235e38", "a_double": "1.7976931348623157e308"}
      ),
    ),
    expected,
  )
  // A code point above U+FFFF, which a String holds as a surrogate pair,
  // then one of U+E000 to U+FFFF: U+10000, U+E000, U+10FFFF and U+FFFF,
  // each its own UTF-8 (RFC 3629, section 3): f0 90 80 80, ee 80 80,
  // f4 8f bf bf and ef bf bf, 14 (0x0e) octets in a LEN record of
  // a_string, field 14.
  inspect(
    reply("Everything", { "aString": "\u{10000}\u{E000}\u{10FFFF}\u{FFFF}" }),
    content="720ef0908080ee8080f48fbfbfefbfbf",
  )
  // A string of the first and the last code point of each length of UTF-8,
  // and U+D7FF and U+E000 on either side of the surrogates: U+007F, U+0080,
  // U+07FF, U+0800, U+D7FF, U+E000, U+FFFF, U+10000 and U+10FFFF. A string
  // is a LEN record: the tag, "(field_number << 3) | wire_type", here 0x72
  // for a_string, field 14; then "the int32 varint" of its length in
  // octets, and "the UTF-8 encoding" of the string (the encoding guide,
  // "Message Structure" and "Length-Delimited Records"). Each code point's
  // octets are RFC 3629's, section 3: 7f, c2 80, df bf, e0 a0 80, ed 9f bf,
  // ee 80 80, ef bf bf, f0 90 80 80 and f4 8f bf bf, 25 (0x19) in all.
  inspect(
    reply("Everything", {
      "aString": "\u{7F}\u{80}\u{7FF}\u{800}\u{D7FF}\u{E000}\u{FFFF}\u{10000}\u{10FFFF}",
    }),
    content="72197fc280dfbfe0a080ed9fbfee8080efbfbff0908080f48fbfbf",
  )
  // Every character of base64's alphabets, once and in order: A to Z, a to
  // z, 0 to 9, + and / are the values 0 to 63 (RFC 4648, section 4, Table
  // 1), and the URL-safe alphabet has - and _ for 62 and 63 (section 5,
  // Table 2). "Each 6-bit group is used as an index into an array of 64
  // printable characters", and "24-bit groups of input bits" are "output
  // strings of 4 encoded characters" (section 4), so the 64 characters are
  // the 6-bit groups 0 to 63 in order, 48 octets, with "no "=" padding":
  // 000000 000001 000010 000011 are 00 10 83, and so on to f3 df bf. A LEN
  // record of some_bytes, field 15 (the encoding guide, as above): the tag
  // 0x7a and the length 0x30.
  let standard = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  let url_safe = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
  inspect(
    [
      reply("Everything", { "someBytes": Json::string(standard) }),
      reply("Everything", { "someBytes": Json::string(url_safe) }),
    ].join("\n"),
    content=(
      #|7a3000108310518720928b30d38f41149351559761969b71d79f8218a39259a7a29aabb2dbafc31cb3d35db7e39ebbf3dfbf
      #|7a3000108310518720928b30d38f41149351559761969b71d79f8218a39259a7a29aabb2dbafc31cb3d35db7e39ebbf3dfbf
    ),
  )
}

///|
test "bits after the last octet of base64 are ignored" {
  // A reply's bytes are "A string in base64, standard or URL-safe, with or
  // without its padding. Bits after its last octet are ignored, so
  // `"QR=="` gives the octet of `"QQ=="`" (docs/grpc/messages.md, "The
  // reply"). The maintainer confirmed it on 2026-12-17 (the sixty-first
  // round of #275's answers, point 11, #331). Q is 16 and R 17 (RFC 4648,
  // section 4, Table 1), so the 12 bits of "QR" are 010000 010001: the
  // octet 0x41, then the bits 0001, ignored. In the URL-safe alphabet - is
  // 62 and _ 63 (section 5, Table 2), so "-_" is 111110 111111: the octet
  // 0xfb, then the bits 1111, ignored; protobuf's conformance suite reads
  // "-_" as "\xfb" too (BytesFieldBase64Url). Each is a LEN record of
  // some_bytes, field 15: the tag 0x7a, the length 1, then the octet.
  inspect(
    [
      reply("Everything", { "someBytes": "QR==" }),
      reply("Everything", { "someBytes": "-_" }),
    ].join("\n"),
    content=(
      #|7a0141
      #|7a01fb
    ),
  )
}

///|
test "every signed scalar type at its smallest value, and the smallest positive double and float, have protoc's bytes" {
  assert_eq(
    reply_text(
      "Everything",
      (
        #|{"aDouble": 5e-324, "aFloat": 1e-45,
        #| "anInt32": -2147483648, "anInt64": -9223372036854775808,
        #| "aSint32": "-2147483648", "aSint64": "-9223372036854775808",
        #| "anSfixed32": -2.147483648e9, "anSfixed64": "-9.223372036854775808e18"}
      ),
    ),
    @hex.encode(fixture(everything_minima)),
  )
  // Every integer as a number, the 64-bit ones as -9.223372036854775808e18,
  // which is -2^63, a number that a double holds: "Either numbers or
  // strings are accepted", and "Exponent notation (such as `1e2`) is
  // accepted in both quoted and unquoted forms" (ProtoJSON, int64).
  assert_eq(
    reply_text(
      "Everything",
      (
        #|{"aDouble": 5e-324, "aFloat": 1e-45,
        #| "anInt32": -2147483648, "anInt64": -9.223372036854775808e18,
        #| "aSint32": -2147483648, "aSint64": -9.223372036854775808e18,
        #| "anSfixed32": -2147483648, "anSfixed64": -9.223372036854775808e18}
      ),
    ),
    @hex.encode(fixture(everything_minima)),
  )
  // Every integer as a string with an exponent that has a sign: "An
  // exponent part begins with the letter E in uppercase or lowercase,
  // which may be followed by a plus or minus sign" (RFC 8259, section 6),
  // so -214748364800e-2 is -2147483648 and -2.147483648e+9 is too. "An
  // exponent or a fraction of zeros is fine", and a 64-bit integer is
  // "The same, exact at any size" (docs/grpc/messages.md, "The reply").
  assert_eq(
    reply_text(
      "Everything",
      (
        #|{"aDouble": 5e-324, "aFloat": 1e-45,
        #| "anInt32": "-214748364800e-2", "anInt64": "-922337203685477580800e-2",
        #| "aSint32": "-2.147483648e+9", "aSint64": "-9.223372036854775808e+18",
        #| "anSfixed32": "-21474836480e-1", "anSfixed64": "-92233720368547758080E-1"}
      ),
    ),
    @hex.encode(fixture(everything_minima)),
  )
}

///|
test "NaN, the infinities and -0 have protoc's bytes" {
  assert_eq(
    reply_text(
      "Everything",
      (
        #|{"aDouble": -0.0, "aFloat": "NaN",
        #| "doubles": ["Infinity", "NaN", "-Infinity"],
        #| "floats": ["-Infinity", 0.1, "-0", "Infinity"]}
      ),
    ),
    @hex.encode(fixture(everything_specials)),
  )
}

///|
test "repeated fields are packed, unless a field says packed = false, and strings, bytes and messages are not" {
  assert_eq(
    reply_text(
      "Everything",
      (
        #|{"int32s": [1, -1, 300], "unpackedInt32s": [1, -2],
        #| "doubles": [0.5, 1e100], "floats": [0.1, 9.99],
        #| "int64s": ["9223372036854775807", -1],
        #| "uint64s": [18446744073709551615, "0"],
        #| "sint32s": [-1, 1, -2147483648],
        #| "sint64s": ["-9223372036854775808"],
        #| "fixed32s": [1, 4294967295], "sfixed64s": [-1],
        #| "bools": [true, false, true],
        #| "statuses": ["ACTIVE", 0, "SUSPENDED", 7],
        #| "strings": ["", "x"], "byteStrings": ["/w==", ""],
        #| "nesteds": [{"label": "a"}, {}]}
      ),
    ),
    @hex.encode(fixture(everything_lists)),
  )
  inspect(reply("Everything", { "int32s": [], "strings": [] }), content="")
}

///|
test "map entries are sorted by key, each with its key and its value, as protoc writes them" {
  assert_eq(
    reply_text(
      "Everything",
      (
        #|{"counts": {"b": 2, "a": 1, "": 0},
        #| "names": {"10": "ten", "-1": "minus one", "2": ""},
        #| "byFlag": {"true": {"label": "yes"}, "false": {}},
        #| "byId": {"7": "STATUS_UNSPECIFIED", "-9223372036854775808": "ACTIVE"},
        #| "blobs": {"18446744073709551615": "AQ=="},
        #| "bySint": {"-2": 1.5}, "byFixed": {"1": true}}
      ),
    ),
    @hex.encode(fixture(everything_maps)),
  )
  // Four entries of names, the keys 0 to 3 given in no order, go in key
  // order ("Map entries are sorted by key, each with its key and its
  // value", docs/grpc/messages.md): each a record of field 41 that holds
  // the key, then the value, as protoc writes `names {key: 2 value: ""}`
  // in the fixture above, ca0204 0802 1200.
  inspect(
    reply("Everything", { "names": { "1": "a", "0": "", "3": "c", "2": "b" } }),
    content="ca020408001200ca02050801120161ca02050802120162ca02050803120163",
  )
  // String keys go in the order of their code points: a reply's map
  // entries "are sorted by key, each with its key and its value: ..., and
  // string keys in the order of Unicode code points, as in a message's
  // text" (docs/grpc/messages.md, "The reply"), as the maintainer
  // confirmed on 2026-12-17 (the sixty-first round of #275's answers,
  // point 8, #331). The same guide puts string keys "by their text, in
  // the order of Unicode code points" in a message's text ("The request
  // message as JSON"; protobuf/README.mbt.md: "by their octets"), one
  // order: "The byte-value lexicographic sorting order of UTF-8 strings is
  // the same as if ordered by character numbers" (RFC 3629, section 1).
  // So U+E000 to U+FFFF go before U+10000 and up, whose first UTF-16 code
  // unit, a surrogate from 0xD800, is the lower. Six keys of counts, given
  // in no order: U+D7FF, U+E000, U+FFFF, U+10000, U+103FF and U+10FFFF,
  // valued 1 to 6 in that order. Each is a record of field 40 that holds
  // the key, its UTF-8 (RFC 3629, section 3), then the value, as protoc
  // writes `counts {key: "a" value: 1}` in the fixture above, c202 05
  // 0a0161 1001.
  inspect(
    reply("Everything", {
      "counts": {
        "\u{10FFFF}": 6,
        "\u{E000}": 2,
        "\u{103FF}": 5,
        "\u{FFFF}": 3,
        "\u{10000}": 4,
        "\u{D7FF}": 1,
      },
    }),
    content="c202070a03ed9fbf1001c202070a03ee80801002c202070a03efbfbf1003c202080a04f09080801004c202080a04f0908fbf1005c202080a04f48fbfbf1006",
  )
  inspect(reply("Everything", { "counts": {} }), content="")
}

///|
test "two map keys of one value are two entries, in the object's order" {
  // smock's gRPC guide (docs/grpc/messages.md, "The reply"): "An integer
  // key may be written as its type's values are, such as `"1.0"` or
  // `"1e0"` for 1", and "Two keys of one value, such as `"1"` and `"1.0"`,
  // are two entries of that key, in the object's order, as protoc writes
  // two entries of one key that a message's text gives it". The
  // maintainer confirmed it on 2026-12-17 (the sixty-first round of #275's
  // answers, point 2, #331), and these words on 2026-12-20 (the
  // sixty-sixth round, point 2). So names' keys "1" and "1.0" give two
  // entries of the key 1, "a" first, each a record of field 41 that holds
  // the key, then the value, as protoc writes `names {key: 2 value: ""}`
  // in the test above. protoc 36.2, run as scripts/gen-protobuf-fixtures.sh
  // runs it, writes `names {key: 1 value: "a"} names {key: 1 value: "b"}`
  // of replies.Everything as these octets.
  inspect(
    reply("Everything", { "names": { "1": "a", "1.0": "b" } }),
    content="ca02050801120161ca02050801120162",
  )
}

///|
test "a message, a proto3 optional field and a oneof member are written at their defaults, and null leaves a field unset" {
  assert_eq(
    reply("Everything", { "nested": {}, "maybe": 0, "word": "" }),
    @hex.encode(fixture(everything_choice)),
  )
  assert_eq(
    reply("Everything", {
      "nested": {},
      "maybe": 0,
      "number": null,
      "word": "",
      "aString": null,
      "strings": null,
    }),
    @hex.encode(fixture(everything_choice)),
  )
  // Fields without presence are left out at their defaults.
  inspect(
    reply("Everything", {
      "aDouble": 0,
      "aString": "",
      "someBytes": "",
      "aBool": false,
      "status": "STATUS_UNSPECIFIED",
      "anInt64": "0",
    }),
    content="",
  )
}

///|
test "a oneof member that is a message holds a message of the type that holds it" {
  assert_eq(
    reply("Everything", {
      "inner": {
        "label": "outer",
        "recursive": { "anInt32": 1, "inner": { "label": "inner" } },
      },
    }),
    @hex.encode(fixture(everything_inner)),
  )
}

///|
/// `json` encoded as a message of `name`, a type of the set in `hex`, a
/// set the script wrote in hex, in hex, or the error that stops it.
fn encoded(hex : String, name : String, json : Json) -> String {
  let set = @protobuf.read_descriptor_set(fixture(hex)) catch {
    err => abort("not a set: \{err}")
  }
  guard set.find_message(name) is Some(message) else {
    abort("no message \{name}")
  }
  @hex.encode(set.encode_json(message, json)) catch {
    err => "error: \{err}"
  }
}

///|
/// Where encoding `json` as a message of `name`, a type of `set`, is
/// stopped: `error at` and the JSON Pointer of its error, or `encoded`.
/// The error's words are left out.
fn fault(set : @protobuf.DescriptorSet, name : String, json : Json) -> String {
  guard set.find_message(name) is Some(message) else {
    abort("no message \{name}")
  }
  try set.encode_json(message, json) catch {
    @protobuf.EncodeError(pointer~, ..) => "error at \{pointer}"
  } noraise {
    _ => "encoded"
  }
}

///|
test "messages of other sets have protoc's bytes, whatever the order of their keys" {
  assert_eq(
    encoded(greeter_set, "helloworld.HelloReply", { "message": "Hello Tom" }),
    @hex.encode(fixture(hello_reply)),
  )
  assert_eq(
    encoded(catalog_set, "catalog.CountReply", {
      "count": -5,
      "exact": true,
      "shelf": "A1",
    }),
    @hex.encode(fixture(count_reply)),
  )
  assert_eq(
    encoded(catalog_set, "catalog.CountReply", {
      "shelf": "A1",
      "exact": true,
      "count": -5,
    }),
    @hex.encode(fixture(count_reply)),
  )
  inspect(
    encoded(catalog_set, "catalog.CountRequest", { "in_stock": true }),
    content="1001",
  )
  inspect(
    encoded(catalog_set, "catalog.CountRequest", { "inStock": true }),
    content="1001",
  )
}

///|
test "JSON that is not a message of the type is an error at the JSON Pointer of the value at fault" {
  inspect(
    reply("User", [1]),
    content=(
      #|error: must be an object: the message is a replies.User
    ),
  )
  inspect(
    reply("User", { "userid": 1 }),
    content=(
      #|error: /userid: is not a field of replies.User
    ),
  )
  // A key's `~` and `/` are escaped in its JSON Pointer, as RFC 6901,
  // section 3, says: "'~' needs to be encoded as '~0' and '/' needs to be
  // encoded as '~1' when these characters appear in a reference token".
  // The key a~1/b reads back from a~01~1b: RFC 6901, section 4, turns
  // `~1` into `/`, then `~0` into `~`.
  inspect(
    reply("User", { "a~1/b": 1 }),
    content=(
      #|error: /a~01~1b: is not a field of replies.User
    ),
  )
  inspect(
    reply("User", { "user_id": 1, "userId": 2 }),
    content=(
      #|error: /userId: names the field user_id of replies.User, as "user_id" does: give a field once, by its proto name or its JSON name
    ),
  )
  // The other order, the JSON name first: "Giving both in one object is a
  // problem, at the key that comes later" (docs/grpc/messages.md, "The
  // reply", the row "Any field"), here the proto name. The words are the
  // case's above with the two names in each other's place, as the same
  // words of a condition have them: "`<other key>` is the one that comes
  // first, as written" (docs/ledgers/use-cases.md, M151).
  // The maintainer confirmed these words for a reply too, as the code has
  // them, on 2026-12-24 (the sixty-eighth round of #275's answers, point 8,
  // #331).
  inspect(
    reply("User", { "userId": 1, "user_id": 2 }),
    content=(
      #|error: /user_id: names the field user_id of replies.User, as "userId" does: give a field once, by its proto name or its JSON name
    ),
  )
  inspect(
    reply("Everything", { "word": "a", "number": 1 }),
    content=(
      #|error: /number: sets the oneof choice of replies.Everything, as "word" does: give one member of a oneof at most
    ),
  )
  // The same where the oneof's first member is the message's first field:
  // a set written field by field for `message Pick { oneof choice { string
  // word = 1; int32 number = 2; } }` in package p. Two members of a oneof
  // are a problem (docs/grpc/messages.md, "A oneof": "Two members in one
  // object are a problem"), at the second, the first value at fault; one
  // member is not.
  let pick = @protobuf.read_descriptor_set(
    set_of([
      file_proto("pick.proto", package_name="p", body=w => {
        message_field(
          w,
          4,
          message_proto("Pick", body=w => {
            message_field(w, 2, field_proto("word", 1, 9, oneof_index=0))
            message_field(w, 2, field_proto("number", 2, 5, oneof_index=0))
            message_field(w, 8, nested(w => string_field(w, 1, "choice")))
          }),
        )
      }),
    ]),
  ) catch {
    err => abort("not a set: \{err}")
  }
  inspect(
    fault(pick, "p.Pick", { "word": "a", "number": 1 }),
    content="error at /number",
  )
  inspect(fault(pick, "p.Pick", { "number": 1 }), content="encoded")
  // A map whose entry type, marked map_entry, has a key and no value: a
  // set written field by field for message M of package p with the field
  // `repeated CountsEntry counts = 1`, which protoc never writes, since
  // its entry types hold `key = 1` and `value = 2` (descriptor.proto,
  // MessageOptions' map_entry). The map's value cannot be written as such
  // a map: the error is at its JSON Pointer, as EncodeError's `pointer`
  // is "the JSON Pointer of the value at fault". encode_json's doc comment
  // names the error: it raises for "a map field whose entry type lacks its
  // key or its value, given a value other than `null`".
  // read_descriptor_set's doc comment reads such a set and promises
  // nothing for its definitions at fault, "except that `encode_json`
  // raises at a map field whose entry type lacks its key or its value,
  // given a value other than `null`". The maintainer confirmed both on
  // 2026-12-17 (the sixty-first round of #275's answers, point 4, #331),
  // and the words "given a value other than `null`" on 2026-12-20 (the
  // sixty-sixth round, point 4).
  let counts = nested(w => {
    string_field(w, 1, "counts")
    varint_field(w, 3, 1)
    varint_field(w, 4, 3)
    varint_field(w, 5, 11)
    string_field(w, 6, ".p.M.CountsEntry")
  })
  let entry = message_proto("CountsEntry", body=w => {
    message_field(w, 2, field_proto("key", 1, 9))
    message_field(w, 7, nested(w => varint_field(w, 7, 1)))
  })
  let keyed = @protobuf.read_descriptor_set(
    set_of([
      file_proto("m.proto", package_name="p", body=w => {
        message_field(
          w,
          4,
          message_proto("M", body=w => {
            message_field(w, 2, counts)
            message_field(w, 3, entry)
          }),
        )
      }),
    ]),
  ) catch {
    err => abort("not a set: \{err}")
  }
  inspect(
    fault(keyed, "p.M", { "counts": { "a": 1 } }),
    content="error at /counts",
  )
  // Its words name the key and the value, and the error is raised when the
  // entry type lacks either. The maintainer confirmed them as the code has
  // them on 2026-12-17 (the sixty-first round of #275's answers, point 1,
  // #331).
  guard keyed.find_message("p.M") is Some(m) else { abort("no message p.M") }
  inspect(
    try keyed.encode_json(m, { "counts": { "a": 1 } }) catch {
      err => err.to_string()
    } noraise {
      _ => "encoded"
    },
    content=(
      #|/counts: the map field counts of p.M has an entry type without a key and a value
    ),
  )
  inspect(
    reply("User", { "tags": ["a", null] }),
    content=(
      #|error: /tags/1: cannot be null: it is an element of the repeated field tags of replies.User
    ),
  )
  inspect(
    reply("Everything", { "counts": { "a": null } }),
    content=(
      #|error: /counts/a: cannot be null: it is a value of the map field counts of replies.Everything
    ),
  )
  inspect(
    reply("Everything", { "nesteds": [{ "lable": "a" }] }),
    content=(
      #|error: /nesteds/0/lable: is not a field of replies.Everything.Nested
    ),
  )
  inspect(
    reply("Everything", { "byFlag": { "true": { "label": 1 } } }),
    content=(
      #|error: /byFlag/true/label: must be a string of Unicode text: the field label of replies.Everything.Nested has the type string
    ),
  )
  inspect(
    reply("Everything", { "nested": "a" }),
    content=(
      #|error: /nested: must be an object: the field nested of replies.Everything has the type replies.Everything.Nested
    ),
  )
  // The same where a set built by hand names the type without its leading
  // dot: a proto3 file in no package with `message Item {}` and `message M
  // { Item item = 1; }`, whose field's type name is `Item`, not `.Item`. "A
  // type name without its leading dot, which buf and protoc never write
  // but a set put together by hand may, is read as a full name"
  // (docs/grpc.md, "What smock checks"), and an error names a field's type
  // by "the full name of a message or enum type, without a leading dot"
  // (type_of's doc comment): `Item`, as the set gives it. The other words
  // are the case's above.
  let undotted = @protobuf.read_descriptor_set(
    set_of([
      file_proto("m.proto", body=w => {
        message_field(w, 4, message_proto("Item"))
        message_field(
          w,
          4,
          message_proto("M", body=w => {
            message_field(w, 2, field_proto("item", 1, 11, type_name="Item"))
          }),
        )
      }),
    ]),
  ) catch {
    err => abort("not a set: \{err}")
  }
  guard undotted.find_message("M") is Some(holder) else {
    abort("no message M")
  }
  inspect(
    try undotted.encode_json(holder, { "item": 5 }) catch {
      err => err.to_string()
    } noraise {
      _ => "encoded"
    },
    content=(
      #|/item: must be an object: the field item of M has the type Item
    ),
  )
  inspect(
    reply("User", { "tags": "a" }),
    content=(
      #|error: /tags: must be an array: the field tags of replies.User is repeated
    ),
  )
  inspect(
    reply("Everything", { "counts": [] }),
    content=(
      #|error: /counts: must be an object: the field counts of replies.Everything is a map
    ),
  )
}

///|
test "null does not count as a member of a oneof" {
  inspect(
    reply("Everything", { "word": null, "number": 1 }),
    content=(
      #|980301
    ),
  )
}

///|
test "a value of the wrong type or out of its type's range is an error" {
  inspect(
    reply("Everything", { "anInt32": 2147483648 }),
    content=(
      #|error: /anInt32: must be an integer from -2147483648 to 2147483647: the field an_int32 of replies.Everything has the type int32
    ),
  )
  inspect(
    reply("Everything", { "anInt32": 1.5 }),
    content=(
      #|error: /anInt32: must be an integer from -2147483648 to 2147483647: the field an_int32 of replies.Everything has the type int32
    ),
  )
  inspect(
    reply("Everything", { "anInt32": "1e" }),
    content=(
      #|error: /anInt32: must be an integer from -2147483648 to 2147483647: the field an_int32 of replies.Everything has the type int32
    ),
  )
  inspect(
    reply("Everything", { "anInt32": "" }),
    content=(
      #|error: /anInt32: must be an integer from -2147483648 to 2147483647: the field an_int32 of replies.Everything has the type int32
    ),
  )
  inspect(
    reply("Everything", { "anInt32": " 1" }),
    content=(
      #|error: /anInt32: must be an integer from -2147483648 to 2147483647: the field an_int32 of replies.Everything has the type int32
    ),
  )
  // Strings that hold no number. protobuf's conformance suite refuses
  // "12 34" and "12,34" for an int32 under "Parser reject non-numeric
  // string values." (Int32FieldStringValuePartiallyNumericSpace and
  // ...Comma), and "3x3" under "Parser reject non-numeric values."
  // (Int32FieldNotNumber). Over " 1" and "1 " (Int32FieldLeadingSpace and
  // ...TrailingSpace) it says "String values must follow the same syntax
  // rule", the rule of the JSON numbers just before them. A JSON number
  // "contains an integer component that may be prefixed with an optional
  // minus sign", and in its exponent "The E and optional sign are followed
  // by one or more digits" (RFC 8259, section 6); smock's guide has a
  // number written as a string be "an optional `-`, one digit or more,
  // then optionally `.` and one digit or more, then optionally `e` or `E`,
  // an optional `+` or `-` and one digit or more, with nothing before or
  // after it" (docs/grpc/messages.md, "The reply"; the sixty-first round
  // of #275's answers, point 10, #331): "-" has no integer component and
  // "1e+" no exponent digit. Only the pointer.
  inspect(
    ["3x3", "12 34", "12,34", "-", "1e+"]
    .map(text => {
      fault(replies(), "replies.Everything", { "anInt32": Json::string(text) })
    })
    .join("\n"),
    content=(
      #|error at /anInt32
      #|error at /anInt32
      #|error at /anInt32
      #|error at /anInt32
      #|error at /anInt32
    ),
  )
  // A decimal point with no digit after it, at the end and before an
  // exponent, one with no digit before it, and a plus sign before the
  // digits: "A fraction part is a decimal point followed by one or more
  // digits" (RFC 8259, section 6), and a number written as a string "must
  // be written as JSON writes a number, but its digits may start with
  // zeros: an optional `-`, one digit or more, then optionally `.` and one
  // digit or more, ...", so that "`"1."`, `".5"`, `"+1"`, `" 1"` and `"1e"`
  // are problems" (docs/grpc/messages.md, "The reply"). The maintainer
  // confirmed it on 2026-12-17 (the sixty-first round of #275's answers,
  // point 10, #331). Only the pointer.
  inspect(
    ["1.", "1.e5", ".5", "+1"]
    .map(text => {
      fault(replies(), "replies.Everything", { "anInt32": Json::string(text) })
    })
    .join("\n"),
    content=(
      #|error at /anInt32
      #|error at /anInt32
      #|error at /anInt32
      #|error at /anInt32
    ),
  )
  // Digits that start with zeros are fine, by the same paragraph: "So
  // `"007"` is 7". an_int32 is field 3 of replies.Everything, a VARINT, so
  // its tag is 0x18, then the varint of 7.
  inspect(reply("Everything", { "anInt32": "007" }), content="1807")
  inspect(
    reply("Everything", { "aUint32": -1 }),
    content=(
      #|error: /aUint32: must be an integer from 0 to 4294967295: the field a_uint32 of replies.Everything has the type uint32
    ),
  )
  // One past the largest uint32 and fixed32, 4294967295 in protoc's
  // fixtures/protobuf/replies/maxima.txtpb ("Every singular scalar type at
  // its largest value"), as a number and as a string: a number that
  // "doesn't fit in the corresponding type" fails (ProtoJSON), and an
  // integer is "in its type's range" (docs/grpc/messages.md, "The reply").
  // Only the pointer.
  inspect(
    [
      fault(replies(), "replies.Everything", { "aUint32": 4294967296 }),
      fault(replies(), "replies.Everything", { "aFixed32": "4294967296" }),
    ].join("\n"),
    content=(
      #|error at /aUint32
      #|error at /aFixed32
    ),
  )
  inspect(
    reply_text("Everything", "{\"anInt64\": 9223372036854775808}"),
    content=(
      #|error: /anInt64: must be an integer from -9223372036854775808 to 9223372036854775807: the field an_int64 of replies.Everything has the type int64
    ),
  )
  // The same 2^63 as a number that a double holds, written with an
  // exponent, so read as "the float nearest it" (docs/grpc/messages.md,
  // "The reply"; the cases after these), 2^63 itself. It is one past the
  // largest int64, 9223372036854775807 (protoc's
  // fixtures/protobuf/replies/maxima.txtpb), so user_id gets the problem
  // that docs/grpc/messages.md shows for it ("The reply"). It is within a
  // uint64's range, so a_uint64 (field 6, VARINT: the tag 0x30) is its
  // varint, whose 7-bit payloads are "in little-endian order" (the
  // encoding guide, "Base 128 Varints"): nine of 0 and then 1, each but
  // the last with its continuation bit, 80 x 9 and 01.
  inspect(
    reply_text("User", "{\"userId\": 9.223372036854775808e18}"),
    content=(
      #|error: /userId: must be an integer from -9223372036854775808 to 9223372036854775807: the field user_id of replies.User has the type int64
    ),
  )
  inspect(
    reply_text("Everything", "{\"aUint64\": 9.223372036854775808e18}"),
    content="3080808080808080808001",
  )
  // "A number with a fraction or an exponent within a 64-bit float's range
  // is read as the float nearest it, as ProtoJSON reads a number for a
  // 64-bit integer, so past 2^53 it may give another integer:
  // `9007199254740993.0` gives 9007199254740992, and
  // `18446744073709551615.0` is out of range" (docs/grpc/messages.md, "The
  // reply"); for a 32-bit integer, "a fraction that the float does not
  // keep is lost: `1.0000000000000001` gives 1". The maintainer confirmed
  // it on 2026-12-17 (the sixty-first round of #275's answers, point 19,
  // #331). 9007199254740992 is 2^53, so an_int64 (field 4, VARINT: the
  // tag 0x20) is seven payloads of 0, each with its continuation bit, then
  // 0x10: 80 x 7 and 10. The float nearest 18446744073709551615.0 is 2^64,
  // one past the largest uint64. an_int32 is field 3: the tag 0x18, then 1.
  inspect(
    [
      reply_text("Everything", "{\"anInt64\": 9007199254740993.0}"),
      reply_text("Everything", "{\"aUint64\": 18446744073709551615.0}"),
      reply_text("Everything", "{\"anInt32\": 1.0000000000000001}"),
    ].join("\n"),
    content=(
      #|208080808080808010
      #|error: /aUint64: must be an integer from 0 to 18446744073709551615: the field a_uint64 of replies.Everything has the type uint64
      #|1801
    ),
  )
  // The same number, read with `preserve_number_repr=true`, keeps its
  // text: "A number whose `Json` keeps its text (`repr`), as `@json.parse`
  // keeps every number's with `preserve_number_repr=true`, is read by that
  // text, for an integer of any width" (encode_json's doc comment; the
  // README: "or by its text when its `Json` keeps it (`repr`)"), as the
  // maintainer decided on 2026-12-20 (the sixty-sixth round of #275's
  // answers, point 3, #331). So an_int64 is 9007199254740993 exactly,
  // 2^53 + 1: a first payload of 1 with its continuation bit, then six of
  // 0 with theirs, then 0x10: 81, 80 x 6 and 10.
  inspect(
    reply(
      "Everything",
      @json.parse(
        "{\"anInt64\": 9007199254740993.0}",
        preserve_number_repr=true,
      ),
    ),
    content="208180808080808010",
  )
  // A 64-bit integer is read "exact at any size", and "An exponent or a
  // fraction of zeros is fine" (docs/grpc/messages.md, "The reply"), so a
  // long text is read whole. 1 and 100000 zeros, times 10^-100000, is 1
  // (user_id, field 1, VARINT: 08 01). 1 and 99999 zeros, times
  // 10^-999990, is 10^-899991, and 1 and 1000000 zeros, times 10^-10000000,
  // is 10^-9000000: a fraction that is not zeros, so the problem the guide
  // shows for user_id.
  let zeros = fn(count : Int32, exponent : String) -> Json {
    Json::string("1" + "0".repeat(count) + exponent)
  }
  inspect(
    [
      reply("User", { "userId": zeros(100000, "e-100000") }),
      reply("User", { "userId": zeros(99999, "e-999990") }),
      reply("User", { "userId": zeros(1000000, "e-10000000") }),
    ].join("\n"),
    content=(
      #|0801
      #|error: /userId: must be an integer from -9223372036854775808 to 9223372036854775807: the field user_id of replies.User has the type int64
      #|error: /userId: must be an integer from -9223372036854775808 to 9223372036854775807: the field user_id of replies.User has the type int64
    ),
  )
  // An exponent in a long text is read whole too, by the same sentences:
  // the maintainer's answer of 2026-12-24 (the sixty-eighth round of
  // #275's answers, point 13, #543). In that issue's first example, 1 and
  // 100000 zeros, times 10^-1000000, is 10^-900000, a fraction that is not
  // zeros, so the guide's problem for user_id. In its second, 0.0...01 with
  // 999990 zeros after the point, times 10^1000000, is 10^9, whose 7-bit
  // payloads, the low one first, are 0x00, 0x14, 0x6b, 0x5c and 0x03: 80 94
  // eb dc 03 with their continuation bits. 1 times 10^(2^64) is an integer,
  // but far out of an int64's range, though 2^64 is 0 in 64 bits, and
  // 10^(-2^64) is a fraction: the guide's problem for both.
  inspect(
    [
      reply("User", { "userId": zeros(100000, "e-1000000") }),
      reply("User", {
        "userId": Json::string("0." + "0".repeat(999990) + "1e1000000"),
      }),
      reply("User", { "userId": "1e18446744073709551616" }),
      reply("User", { "userId": "1e-18446744073709551616" }),
    ].join("\n"),
    content=(
      #|error: /userId: must be an integer from -9223372036854775808 to 9223372036854775807: the field user_id of replies.User has the type int64
      #|088094ebdc03
      #|error: /userId: must be an integer from -9223372036854775808 to 9223372036854775807: the field user_id of replies.User has the type int64
      #|error: /userId: must be an integer from -9223372036854775808 to 9223372036854775807: the field user_id of replies.User has the type int64
    ),
  )
  inspect(
    reply("Everything", { "anInt64": "-9223372036854775809" }),
    content=(
      #|error: /anInt64: must be an integer from -9223372036854775808 to 9223372036854775807: the field an_int64 of replies.Everything has the type int64
    ),
  )
  inspect(
    reply("Everything", { "aUint64": "18446744073709551616" }),
    content=(
      #|error: /aUint64: must be an integer from 0 to 18446744073709551615: the field a_uint64 of replies.Everything has the type uint64
    ),
  )
  // The first multiple of ten above the largest uint64, 18446744073709551615
  // (protoc's fixtures/protobuf/replies/maxima.txtpb), and 10^20 written
  // with an exponent, as strings: neither fits a uint64. A number that
  // "doesn't fit in the corresponding type" fails to parse, and "Exponent
  // notation (such as `1e2`) is accepted in both quoted and unquoted forms"
  // (ProtoJSON); protobuf's conformance suite refuses "18446744073709551616"
  // and "1e536870000" for a uint64 (Uint64FieldTooLarge and
  // Uint64QuotedExponentFieldTooLarge). Only the pointer.
  inspect(
    [
      fault(replies(), "replies.Everything", {
        "aUint64": "18446744073709551620",
      }),
      fault(replies(), "replies.Everything", { "aUint64": "1e20" }),
    ].join("\n"),
    content=(
      #|error at /aUint64
      #|error at /aUint64
    ),
  )
  inspect(
    reply("Everything", { "aFloat": 3.5e38 }),
    content=(
      #|error: /aFloat: must be a number within the range of a float, or "NaN", "Infinity" or "-Infinity": the field a_float of replies.Everything has the type float
    ),
  )
  inspect(
    reply_text("Everything", "{\"aDouble\": 1e400}"),
    content=(
      #|error: /aDouble: must be a number, or "NaN", "Infinity" or "-Infinity": the field a_double of replies.Everything has the type double
    ),
  )
  // The same number as a string: a double is "A number or a string"
  // (docs/grpc/messages.md, "The reply"), so 1e400, beyond the range of a
  // 64-bit float, "about 1.8e308 either way" (the same table), is out of
  // it in either form. ProtoJSON: "Either numbers or strings are accepted"
  // for a double, and a number that "doesn't fit in the corresponding
  // type" fails to parse. encode_json's doc comment: it raises for a value
  // "out of its type's range". Only the pointer.
  inspect(
    fault(replies(), "replies.Everything", { "aDouble": "1e400" }),
    content="error at /aDouble",
  )
  // A Value given a number beyond the range of a double, which struct.proto
  // gives its numbers (`double number_value = 2`), as dynamic.Document's
  // value. The words for a Value are wanted_message's, which the
  // maintainer confirmed as the code has them on 2026-12-20 (the
  // sixty-sixth round of #275's answers, point 32, #331).
  let document = @json.parse("{\"value\": 1e400}") catch {
    err => abort("not JSON: \{err}")
  }
  inspect(
    encoded(dynamic_set, "dynamic.Document", document),
    content=(
      #|error: /value: must be a JSON value: null, a number within the range of a double, a string, true or false, an object or an array: the field value of dynamic.Document has the type google.protobuf.Value
    ),
  )
  inspect(
    reply("Everything", { "aDouble": "nan" }),
    content=(
      #|error: /aDouble: must be a number, or "NaN", "Infinity" or "-Infinity": the field a_double of replies.Everything has the type double
    ),
  )
  inspect(
    reply("Everything", { "aString": 1 }),
    content=(
      #|error: /aString: must be a string of Unicode text: the field a_string of replies.Everything has the type string
    ),
  )
  inspect(
    reply("Everything", { "aBool": "true" }),
    content=(
      #|error: /aBool: must be true or false: the field a_bool of replies.Everything has the type bool
    ),
  )
  inspect(
    reply("Everything", { "someBytes": "a" }),
    content=(
      #|error: /someBytes: must be a string in base64, standard or URL-safe, with or without padding: the field some_bytes of replies.Everything has the type bytes
    ),
  )
  inspect(
    reply("Everything", { "someBytes": "a*==" }),
    content=(
      #|error: /someBytes: must be a string in base64, standard or URL-safe, with or without padding: the field some_bytes of replies.Everything has the type bytes
    ),
  )
  // A value that is no string: bytes are "A string in base64, standard or
  // URL-safe, with or without its padding" (docs/grpc/messages.md, "The
  // reply"), and encode_json's doc comment says that it raises, "at the
  // JSON Pointer of the value at fault", for "a value of the wrong type".
  // Only the pointer.
  inspect(
    fault(replies(), "replies.Everything", { "someBytes": 5 }),
    content="error at /someBytes",
  )
  // A last unit of two characters with one "=" where its padding is two:
  // "the final unit of encoded output will be two characters followed by
  // two "=" padding characters" (RFC 4648, section 4, case 2), and bytes
  // are "A string in base64, standard or URL-safe, with or without its
  // padding" (docs/grpc/messages.md, "The reply"). "AQ=" and "AAAAAQ=",
  // the same after a whole group, are neither. Only the pointer.
  inspect(
    ["AQ=", "AAAAAQ="]
    .map(text => {
      fault(replies(), "replies.Everything", { "someBytes": Json::string(text) })
    })
    .join("\n"),
    content=(
      #|error at /someBytes
      #|error at /someBytes
    ),
  )
  inspect(
    reply("Everything", { "status": "GONE" }),
    content=(
      #|error: /status: must be the name of a value of replies.Status, or an integer from -2147483648 to 2147483647: the field status of replies.Everything has the type replies.Status
    ),
  )
  inspect(
    reply("Everything", { "status": 2147483648 }),
    content=(
      #|error: /status: must be the name of a value of replies.Status, or an integer from -2147483648 to 2147483647: the field status of replies.Everything has the type replies.Status
    ),
  )
  inspect(
    reply("Everything", { "names": { "x": "a" } }),
    content=(
      #|error: /names/x: must be an integer from -2147483648 to 2147483647: the keys of the map field names of replies.Everything have the type int32
    ),
  )
  inspect(
    reply("Everything", { "byFlag": { "yes": {} } }),
    content=(
      #|error: /byFlag/yes: must be "true" or "false": the keys of the map field by_flag of replies.Everything have the type bool
    ),
  )
  inspect(
    reply("Everything", { "counts": { "a": "1x" } }),
    content=(
      #|error: /counts/a: must be an integer from -2147483648 to 2147483647: the values of the map field counts of replies.Everything have the type int32
    ),
  )
  // The keys of collections.Maps' by_code, a map whose keys are uint32s:
  // "A map | An object whose keys are the map's keys as strings: integers
  // in decimal", and a uint32 "A number or a string, in its type's range"
  // (docs/grpc/messages.md). ProtoJSON: a number that "doesn't fit in the
  // corresponding type" fails to parse, "any negative number for
  // `uint32`" included. 4294967296 and -1 are out of its range; the
  // largest, 4294967295, is a key, its entry the one protoc writes for it
  // in fixtures/protobuf/collections/maps.binpb, a record of field 2.
  let maps = hex_set(collections_set)
  inspect(
    [
      fault(maps, "collections.Maps", { "byCode": { "4294967296": true } }),
      fault(maps, "collections.Maps", { "byCode": { "-1": true } }),
    ].join("\n"),
    content=(
      #|error at /byCode/4294967296
      #|error at /byCode/-1
    ),
  )
  inspect(
    encoded(collections_set, "collections.Maps", {
      "byCode": { "4294967295": true },
    }),
    content="120808ffffffff0f1001",
  )
  // An element of a packed list, int32s, that is no int32 (an int32 is "A
  // number or a string, in its type's range", docs/grpc/messages.md), at
  // its index: an array's reference token is "an unsigned base-10 integer
  // value" (RFC 6901, section 4).
  inspect(
    fault(replies(), "replies.Everything", { "int32s": [1, "x"] }),
    content="error at /int32s/1",
  )
  // Two code units that are not a surrogate pair. A pair is a first unit
  // "between 0xD800 and 0xDBFF", then one "between 0xDC00 and 0xDFFF";
  // otherwise "the sequence is in error" (RFC 2781, section 2.2, steps 2
  // and 3). So neither U+DC00 before U+DC00, nor U+D800 before `a`, nor
  // U+D800 before U+DBFF is a pair. A lone surrogate "has no UTF-8 form"
  // (docs/grpc/metadata-and-status.md; RFC 3629, section 3: "The
  // definition of UTF-8 prohibits encoding character numbers between
  // U+D800 and U+DFFF"), and a string "must always contain UTF-8 encoded
  // or 7-bit ASCII text" (the proto3 Language Guide, "Scalar Value
  // Types"): each is an error at the string. Only the pointer: no
  // document gives the error's words.
  // encode_json's doc comment names the case among the values it raises
  // for: "a value of the wrong type or out of its type's range, such as a
  // string that holds a surrogate not in a pair, which UTF-8 cannot
  // write", at "the JSON Pointer of the value at fault". The maintainer
  // confirmed it on 2026-12-17 (the sixty-first round of #275's answers,
  // point 9, #331).
  let broken = [
    [(0xDC00).unsafe_to_char(), (0xDC00).unsafe_to_char()],
    [(0xD800).unsafe_to_char(), 'a'],
    [(0xD800).unsafe_to_char(), (0xDBFF).unsafe_to_char()],
  ]
  inspect(
    broken
    .map(fn(units) {
      fault(replies(), "replies.Everything", {
        "aString": Json::string(String::from_array(units)),
      })
    })
    .join("\n"),
    content=(
      #|error at /aString
      #|error at /aString
      #|error at /aString
    ),
  )
  // The surrogates' upper ends: U+E000, the first unit after the low
  // surrogates, is not "between 0xDC00 and 0xDFFF" (step 3), so U+D800
  // before it is not a pair; and U+DFFF, the last low surrogate, is not
  // "between 0xD800 and 0xDBFF" (step 2), so alone it is no character.
  // Each is an error at the string, as above, and as encode_json's doc
  // comment says of "a string that holds a surrogate not in a pair" (the
  // sixty-first round of #275's answers, point 9, #331).
  let unpaired = [
    [(0xD800).unsafe_to_char(), '\u{E000}'],
    [(0xDFFF).unsafe_to_char()],
  ]
  inspect(
    unpaired
    .map(fn(units) {
      fault(replies(), "replies.Everything", {
        "aString": Json::string(String::from_array(units)),
      })
    })
    .join("\n"),
    content=(
      #|error at /aString
      #|error at /aString
    ),
  )
  // A surrogate that is not in a pair, which a JSON parser refuses, but a
  // string may hold. encode_json raises for "a string that holds a
  // surrogate not in a pair, which UTF-8 cannot write" (its doc comment;
  // the sixty-first round of #275's answers, point 9, #331).
  let lone = String::from_array([(0xD800).unsafe_to_char()])
  inspect(
    reply("Everything", { "aString": Json::string(lone) }),
    content=(
      #|error: /aString: must be a string of Unicode text: the field a_string of replies.Everything has the type string
    ),
  )
  // The key is in the error's JSON Pointer, which inspect cannot show.
  inspect(
    reply("Everything", {
      "counts": Json::object(Map::from_array([(lone, Json::number(1))])),
    }).has_suffix(
      ": must be a string of Unicode text: the keys of the map field counts of replies.Everything have the type string",
    ),
    content="true",
  )
}

///|
test "messages may nest 100 deep in the top one, and no deeper" {
  /// A chain of `count` messages, each in the one before, from an
  /// Everything, whose `inner` holds a Nested, whose `recursive` holds an
  /// Everything.
  fn chain(count : Int32) -> Json {
    let mut json = Json::empty_object()
    for i in 1..<count {
      json = if (count - i) % 2 == 1 {
        { "inner": json }
      } else {
        { "recursive": json }
      }
    }
    json
  }

  inspect(reply("Everything", chain(101)).has_prefix("error"), content="false")
  let error = reply("Everything", chain(102))
  // The words are those of a message nested too deep, which the
  // maintainer confirmed as the code has them on 2026-12-20 at
  // encoded_message's copy, which raises them here (the sixty-sixth round
  // of #275's answers, point 30, #331).
  inspect(error.has_suffix(": nests messages deeper than 100"), content="true")
  // A Value as the top message, its JSON `count` arrays, each the only
  // element of the one before, around `last`. A Value and the ListValue
  // of its array are two messages, each of its elements a Value ("each
  // list in a Value takes two, for the ListValue and the Value",
  // docs/grpc/unmatched-and-refused-calls.md, "The decoder's limits").
  fn lists(count : Int32, last : Json) -> Json {
    let mut json = last
    for _ in 0..<count {
      json = Json::array([json])
    }
    json
  }

  // 50 arrays around a number put its Value at depth 100: the message that
  // the decoder reads, 100 deep, in limits_test. 51 arrays, the innermost
  // empty, put its ListValue at depth 101: an error, at the JSON Pointer
  // of that array, the element 0 of each of the 50 around it.
  let dynamic = hex_set(dynamic_set)
  assert_eq(
    encoded(dynamic_set, "google.protobuf.Value", lists(50, Json::number(1.0))),
    @hex.encode(listed_values(50, number_value(1.0))),
  )
  let pointer = StringBuilder()
  for _ in 0..<50 {
    pointer.write_string("/0")
  }
  assert_eq(
    fault(dynamic, "google.protobuf.Value", lists(50, Json::array([]))),
    "error at \{pointer.to_string()}",
  )
  // Its words are those of a message nested too deep, which the
  // maintainer confirmed as the code has them on 2026-12-17 (the
  // sixty-first round of #275's answers, point 1, #331).
  assert_eq(
    encoded(dynamic_set, "google.protobuf.Value", lists(50, Json::array([]))),
    "error: \{pointer.to_string()}: nests messages deeper than 100",
  )
  // An Any is a level, and so is the message it holds ("Each nested message
  // is a level, and so is each group, each map entry and the message an Any
  // holds", docs/grpc/unmatched-and-refused-calls.md, "The decoder's
  // limits"). An Any that holds an Any gives it as "value", and one that
  // holds a HelloRequest gives its fields beside "@type" (the ProtoJSON
  // format page, "Any"). `levels` Anys of an Any around an Any of a
  // HelloRequest:
  fn anys_json(levels : Int32) -> Json {
    let mut json : Json = {
      "@type": "type.googleapis.com/helloworld.HelloRequest",
      "name": "Tom",
    }
    for _ in 0..<levels {
      json = {
        "@type": "type.googleapis.com/google.protobuf.Any",
        "value": json,
      }
    }
    json
  }

  // 100 Anys put the HelloRequest at depth 100: the message that the
  // decoder reads, 100 deep, in limits_test, whose octets the encoder
  // writes. 101 put it at depth 101: an error, at the JSON Pointer of the
  // 101st Any, whose members are the HelloRequest's fields, the value of
  // each of the 100 around it.
  let hello = any_of(
    "type.googleapis.com/helloworld.HelloRequest",
    nested(w => string_field(w, 1, "Tom")),
  )
  assert_eq(
    encoded(dynamic_set, "google.protobuf.Any", anys_json(99)),
    @hex.encode(anys(99, hello)),
  )
  let values = StringBuilder()
  for _ in 0..<100 {
    values.write_string("/value")
  }
  assert_eq(
    fault(dynamic, "google.protobuf.Any", anys_json(100)),
    "error at \{values.to_string()}",
  )
  // Its words are those of a message nested too deep, which the
  // maintainer confirmed as the code has them on 2026-12-17 (the
  // sixty-first round of #275's answers, point 1, #331), and on
  // 2026-12-20 at write_any's copy, which raises it here (the sixty-sixth
  // round of #275's answers, point 30, #331).
  assert_eq(
    encoded(dynamic_set, "google.protobuf.Any", anys_json(100)),
    "error: \{values.to_string()}: nests messages deeper than 100",
  )
  // The same through a dynamic.Document, whose attachment is an Any that
  // holds the next Document, which is no well-known type and gives its
  // fields beside "@type". `levels` Documents around an empty one:
  fn documents_json(levels : Int32) -> Json {
    let mut fields : Map[String, Json] = Map::from_array([])
    for _ in 0..<levels {
      let any : Map[String, Json] = Map::from_array([
        ("@type", Json::string("type.googleapis.com/dynamic.Document")),
      ])
      for key, value in fields {
        any[key] = value
      }
      fields = Map::from_array([("attachment", Json::object(any))])
    }
    Json::object(fields)
  }

  // 50 put the 50th Any at depth 99 and its Document at 100, as limits_test
  // decodes them; 51 put the 51st Any at depth 101: an error at its JSON
  // Pointer, the attachment of each of the 50 Documents around it and its
  // own.
  assert_eq(
    encoded(dynamic_set, "dynamic.Document", documents_json(50)),
    @hex.encode(documents(50, b"")),
  )
  let attachments = StringBuilder()
  for _ in 0..<51 {
    attachments.write_string("/attachment")
  }
  assert_eq(
    fault(dynamic, "dynamic.Document", documents_json(51)),
    "error at \{attachments.to_string()}",
  )
  // Each map entry is a level too: "each object in a Struct takes three
  // levels, for the Struct, its entry and the Value"
  // (docs/grpc/unmatched-and-refused-calls.md, "The decoder's limits").
  // That the encoder counts an entry as the decoder does is the
  // maintainer's answer of 2026-12-24 (the sixty-eighth round of #275's
  // answers, point 12, #542). `levels` objects of one member, `x`, around
  // `last`:
  fn objects(levels : Int32, last : Json) -> Json {
    let mut json = last
    for _ in 0..<levels {
      json = { "x": json }
    }
    json
  }

  // 33 objects around a number put the last Struct at depth 96 and its
  // Value at 98: the message that the decoder reads in limits_test. 34 put
  // the last Struct at depth 99, its entry at 100 and its Value at 101,
  // which the decoder refuses there: an error, at the JSON Pointer of that
  // Value, the member `x` of each of the 34.
  assert_eq(
    encoded(dynamic_set, "google.protobuf.Struct", objects(33, Json::number(1))),
    @hex.encode(structs(33, number_value(1.0))),
  )
  assert_eq(
    encoded(dynamic_set, "google.protobuf.Struct", objects(34, Json::number(1))),
    "error: \{"/x".repeat(34)}: nests messages deeper than 100",
  )
  // A map whose values are messages takes two levels, for its entry and
  // its value. `levels` Burrows, each in the `rooms` of the one before,
  // around an empty one:
  fn rooms(levels : Int32) -> Json {
    let mut json = Json::empty_object()
    for _ in 0..<levels {
      json = { "rooms": { "a": json } }
    }
    json
  }

  // 50 put the last Burrow at depth 100. 51 give that Burrow an entry, at
  // 101, "whatever it holds" (limits_test, "The map entry is the level past
  // 100"): an error, at the JSON Pointer of the entry.
  let limits = hex_set(limits_set)
  assert_eq(fault(limits, "limits.Burrow", rooms(50)), "encoded")
  assert_eq(
    encoded(limits_set, "limits.Burrow", rooms(51)),
    "error: \{"/rooms/a".repeat(51)}: nests messages deeper than 100",
  )
  // An entry whose value is a number is a level as well. An Everything with
  // `levels` messages around it, by turns a Nested, which holds it as
  // `recursive`, and an Everything, which holds that as `inner`; the
  // innermost holds `last` as its `counts`:
  fn counted(levels : Int32, last : Json) -> Json {
    let mut json : Json = { "counts": last }
    for i in 0..<levels {
      json = if i % 2 == 0 { { "recursive": json } } else { { "inner": json } }
    }
    json
  }

  // At depth 99, the entry of its `counts` is at 100. At depth 100, a map
  // without an entry nests nothing, and an entry is at 101: an error, at
  // the JSON Pointer of the entry.
  assert_eq(
    fault(replies(), "replies.Everything.Nested", counted(99, { "a": 1 })),
    "encoded",
  )
  assert_eq(reply("Everything", counted(100, {})).has_prefix("error"), false)
  assert_eq(
    reply("Everything", counted(100, { "a": 1 })),
    "error: \{"/inner/recursive".repeat(50)}/counts/a: nests messages deeper than 100",
  )
}
