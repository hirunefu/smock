// Messages decoded into smock's decoded form through the public interface,
// for singular fields of every scalar type, enums and nested messages. The
// messages are protoc-encoded fixtures (scripts/gen-protobuf-fixtures.sh),
// so the codec is never checked against itself.

///|
/// The bytes of a fixture the script wrote in hex.
fn fixture(hex : String) -> Bytes {
  @hex.decode(hex.replace_all(old="\n", new="")) catch {
    _ => abort("not hex")
  }
}

///|
/// The set the script wrote in `hex`.
fn hex_set(hex : String) -> @protobuf.DescriptorSet {
  @protobuf.read_descriptor_set(fixture(hex)) catch {
    err => abort("not a set: \{err}")
  }
}

///|
/// A limit of the JSON that no test message's JSON reaches.
let no_limit : Int32 = 0x7FFF_FFFF

///|
/// `input` decoded as a message of the type whose full name is `name` in
/// the set the script wrote in `hex`, as text, or the error that stops it.
fn decoded(hex : String, name : String, input : Bytes) -> String {
  let set = hex_set(hex)
  guard set.find_message(name) is Some(message) else {
    abort("no message \{name}")
  }
  @utf8.decode(@protobuf.decode_json(set, message, input[:], limit=no_limit)) catch {
    err => "error: \{err}"
  }
}

///|
test "the ticket's example: an int64, a float, an enum, an empty string and a nested message" {
  inspect(
    decoded(scalars_set, "scalars.Order", fixture(order)),
    content=(
      #|{"id":9223372036854775807,"price":9.99,"status":"ACTIVE","note":"","address":{"city":"Kyoto"}}
    ),
  )
}

///|
test "each scalar type at its largest value, and the enum through its alias" {
  inspect(
    decoded(scalars_set, "scalars.Every", fixture(every_max)),
    content=(
      #|{"aDouble":1.7976931348623157e+308,"aFloat":3.4028235e+38,"anInt64":9223372036854775807,"aUint64":18446744073709551615,"anInt32":2147483647,"aFixed64":18446744073709551615,"aFixed32":4294967295,"aBool":true,"aString":"Kyōto \"quoted\"\n","aBytes":"AAH7/w==","aUint32":4294967295,"anSfixed32":2147483647,"anSfixed64":9223372036854775807,"anSint32":2147483647,"anSint64":9223372036854775807,"aStatus":"ACTIVE"}
    ),
  )
}

///|
test "each signed scalar type at its smallest value, and the others at their defaults" {
  inspect(
    decoded(scalars_set, "scalars.Every", fixture(every_min)),
    content=(
      #|{"aDouble":-1.7976931348623157e+308,"aFloat":-3.4028235e+38,"anInt64":-9223372036854775808,"aUint64":0,"anInt32":-2147483648,"aFixed64":0,"aFixed32":0,"aBool":false,"aString":"","aBytes":"YQ==","aUint32":0,"anSfixed32":-2147483648,"anSfixed64":-9223372036854775808,"anSint32":-2147483648,"anSint64":-9223372036854775808,"aStatus":"STATUS_UNSPECIFIED"}
    ),
  )
}

///|
test "fields without presence are printed at their defaults, an enum as its value 0; proto3 optional and message fields only when set" {
  inspect(
    decoded(scalars_set, "scalars.Every", b""),
    content=(
      #|{"aDouble":0,"aFloat":0,"anInt64":0,"aUint64":0,"anInt32":0,"aFixed64":0,"aFixed32":0,"aBool":false,"aString":"","aBytes":"","aUint32":0,"anSfixed32":0,"anSfixed64":0,"anSint32":0,"anSint64":0,"aStatus":"STATUS_UNSPECIFIED"}
    ),
  )
  // The nested message and the two optional fields set, each at its
  // default.
  let message = nested(w => {
    message_field(w, 21, b"")
    varint_field(w, 22, 0)
    string_field(w, 23, "")
  })
  let text = decoded(scalars_set, "scalars.Every", message)
  inspect(
    text[text.find(",\"aStatus\"").unwrap():],
    content=(
      #|,"aStatus":"STATUS_UNSPECIFIED","anAddress":{"city":""},"maybeCount":0,"maybeName":""}
    ),
  )
}

///|
/// The member `key` of `json`, an object whose members are scalars, as
/// `json` writes it.
fn member_text(json : String, key : String) -> String {
  guard json.find("\"\{key}\":") is Some(start) else { return "no \{key}" }
  let rest = json[start + key.length() + 3:]
  let end = match rest.find(",\"") {
    Some(end) => end
    None => rest.length() - 1
  }
  rest[:end].to_owned()
}

///|
/// What an Every holding only `write`'s records prints for the member
/// `key`.
fn printed(key : String, write : (@protobuf.Writer) -> Unit) -> String {
  member_text(decoded(scalars_set, "scalars.Every", nested(write)), key)
}

///|
test "sint32 and sint64 are read in zigzag encoding, and a varint past 32 bits keeps its low 32 bits" {
  let sint32 = [0UL, 1, 2, 3, 0xFFFF_FFFE, 0xFFFF_FFFF].map(bits => {
    printed("anSint32", w => varint_field(w, 17, bits))
  })
  inspect(sint32.join(" "), content="0 -1 1 -2 2147483647 -2147483648")
  let sint64 = [1UL, 4, 0xFFFF_FFFF_FFFF_FFFE, 0xFFFF_FFFF_FFFF_FFFF].map(bits => {
    printed("anSint64", w => varint_field(w, 18, bits))
  })
  inspect(
    sint64.join(" "),
    content="-1 2 9223372036854775807 -9223372036854775808",
  )
  let low = 0x7_0000_0005UL
  inspect(
    [
      printed("anInt32", w => varint_field(w, 5, low)),
      printed("aUint32", w => varint_field(w, 13, 0x1_FFFF_FFFFUL)),
      printed("anSint32", w => varint_field(w, 17, low)),
      printed("anInt32", w => varint_field(w, 5, 0xFFFF_FFFF_FFFF_FFFFUL)),
    ].join(" "),
    content="5 4294967295 -3 -1",
  )
}

///|
test "a float prints in the shortest form that reads back as the same 32-bit float, a double as it prints, and NaN and the infinities as strings" {
  let floats = [
    0.1,
    9.99,
    1.0 / 3.0,
    16777217.0,
    2147483648.0,
    1.0e-7,
    1.0e21,
    1.0e-45,
    -0.0,
    -2.5,
  ].map(value => {
    printed("aFloat", w => {
      w.tag(2, I32)
      w.fixed32(Float::from_double(value).reinterpret_as_uint())
    })
  })
  inspect(
    floats.join(" "),
    content="0.1 9.99 0.33333334 16777216 2147483600 1e-7 1e+21 1e-45 0 -2.5",
  )
  let doubles = [0.1, 9.99, 1.0 / 3.0, 1.0e21, 5.0e-324, -0.0].map(value => {
    printed("aDouble", w => {
      w.tag(1, I64)
      w.fixed64(value.reinterpret_as_uint64())
    })
  })
  inspect(
    doubles.join(" "),
    content="0.1 9.99 0.3333333333333333 1e+21 5e-324 0",
  )
  let specials = [0.0 / 0.0, 1.0 / 0.0, -1.0 / 0.0]
  inspect(
    specials
    .map(value => {
      printed("aFloat", w => {
        w.tag(2, I32)
        w.fixed32(Float::from_double(value).reinterpret_as_uint())
      }) +
      " " +
      printed("aDouble", w => {
        w.tag(1, I64)
        w.fixed64(value.reinterpret_as_uint64())
      })
    })
    .join(" | "),
    content=(
      #|"NaN" "NaN" | "Infinity" "Infinity" | "-Infinity" "-Infinity"
    ),
  )
}

///|
test "an enum prints its value's name, the first name of an alias, or the number of a value the enum does not define" {
  inspect(
    [1UL, 2, 7, 0xFFFF_FFFF_FFFF_FFFF]
    .map(bits => printed("aStatus", w => varint_field(w, 20, bits)))
    .join(" "),
    content=(
      #|"PENDING" "ACTIVE" 7 -1
    ),
  )
}

///|
test "bytes are standard base64 with padding" {
  inspect(
    [b"", b"f", b"fo", b"foo", b"foob", b"\xfb\xff\xbf"]
    .map(octets => {
      printed("aBytes", w => {
        w.tag(12, Len)
        w.length_delimited(octets)
      })
    })
    .join(" "),
    content=(
      #|"" "Zg==" "Zm8=" "Zm9v" "Zm9vYg==" "+/+/"
    ),
  )
  // The last two of RFC 4648's test vectors (section 10): BASE64("fooba")
  // = "Zm9vYmE=" and BASE64("foobar") = "Zm9vYmFy". Five octets are a
  // group of three, then two octets with one "=" (section 4, case 3).
  // docs/grpc/messages.md: bytes print as "a string of standard base64,
  // with padding".
  inspect(
    [b"fooba", b"foobar"]
    .map(octets => {
      printed("aBytes", w => {
        w.tag(12, Len)
        w.length_delimited(octets)
      })
    })
    .join(" "),
    content=(
      #|"Zm9vYmE=" "Zm9vYmFy"
    ),
  )
}

///|
test "the values of a nested message are merged, its fields' last values winning" {
  let address = (city : String) => nested(w => string_field(w, 1, city))
  let order = (write : (@protobuf.Writer) -> Unit) => {
    decoded(scalars_set, "scalars.Order", nested(write))
  }
  inspect(
    order(w => {
      message_field(w, 5, address("Kyoto"))
      varint_field(w, 1, 7)
      message_field(w, 5, b"")
    }),
    content=(
      #|{"id":7,"price":0,"status":"STATUS_UNSPECIFIED","note":"","address":{"city":"Kyoto"}}
    ),
  )
  inspect(
    order(w => {
      message_field(w, 5, address("Kyoto"))
      message_field(w, 5, address("Osaka"))
    }),
    content=(
      #|{"id":0,"price":0,"status":"STATUS_UNSPECIFIED","note":"","address":{"city":"Osaka"}}
    ),
  )
}

///|
/// A Node nested `depth` deep: each holds the next as its child.
fn node(depth : Int32) -> Bytes {
  let mut message = b""
  for _ in 0..<depth {
    message = nested(w => message_field(w, 2, message))
  }
  message
}

///|
test "messages may nest 100 deep, and no deeper" {
  // 101 Nodes, each `{"name":""` and `}`, and 100 of them `,"child":`.
  let text = decoded(scalars_set, "scalars.Node", node(100))
  inspect(
    "\{text.length()} \{text[:40]}",
    content=(
      #|2011 {"name":"","child":{"name":"","child":{"
    ),
  )
  // The 101st nested Node is empty, at the end of the 239 octets: 64 tags
  // and lengths of 2 octets, then 37 of 3, once the lengths pass 127.
  inspect(
    decoded(scalars_set, "scalars.Node", node(101)),
    content="error: octet 239: messages nest deeper than 100",
  )
  // Canonical ProtoJSON nests as deep: decode_canonical_json's doc comment
  // says "Everything else is as `decode_json` prints it, and so are the
  // errors it raises", and the README "Everything else is the same in
  // both: ... the errors". 101 Nodes, each `{` and `}`, and 100 of them
  // `"child":`, the name left out at its default, as canonical ProtoJSON
  // leaves out "A field without presence ... at its default".
  let text = canonical(scalars_set, "scalars.Node", node(100))
  inspect(
    "\{text.length()} \{text[:40]}",
    content=(
      #|1002 {"child":{"child":{"child":{"child":{"ch
    ),
  )
  inspect(
    canonical(scalars_set, "scalars.Node", node(101)),
    content="error: octet 239: messages nest deeper than 100",
  )
}

///|
test "a message is decoded into compact JSON, each field under its JSON name" {
  inspect(
    decoded(greeter_set, "helloworld.HelloRequest", fixture(hello_request)),
    content="{\"name\":\"Tom\"}",
  )
  // in_stock's JSON name is inStock, as protoc writes it in the set.
  inspect(
    decoded(catalog_set, "catalog.CountRequest", fixture(count_request)),
    content=(
      #|{"shelf":"A\"1\\é\n","inStock":true}
    ),
  )
  // A json_name is the key as the .proto file gives it, whatever its
  // characters. The ProtoJSON format (protobuf.dev, "Field names as JSON
  // keys"): "If the json_name field option is specified, the specified
  // value will be used as the key instead." protoc keeps a json_name as
  // its string literal spells it, and writes it into the set. Its checks
  // of a json_name (protobuf's descriptor.cc at v36.2, the pinned
  // protoc's) refuse only one that holds a NUL ("json_name cannot have
  // embedded null characters."), one that starts with "[" and ends with
  // "]", and one that another field's JSON name has. A set written field
  // by field, as protoc writes this proto3 file in package n:
  //   message Named {
  //     string quoted = 1 [json_name = "\"q"];
  //     string slashed = 2 [json_name = "a\\b"];
  //     string unit = 3 [json_name = "u\x1f"];
  //     string accented = 4 [json_name = "é"];
  //   }
  // A quote first, a backslash, U+001F (the last character that JSON must
  // escape) and a letter past ASCII. The text is JSON (decode_json's doc
  // comment: "compact JSON text in UTF-8, an object with one member per
  // field, in field-number order, under the field's JSON name"), so a
  // JSON parser reads it back (RFC 8259, section 7: "the characters that
  // MUST be escaped: quotation mark, reverse solidus, and the control
  // characters (U+0000 through U+001F)"), and its keys are the four JSON
  // names, in field-number order. Each field is at its default, "".
  let named = (name : String, number : UInt64, json_name : String) => {
    nested(w => {
      string_field(w, 1, name)
      varint_field(w, 3, number)
      varint_field(w, 4, 1)
      varint_field(w, 5, 9)
      string_field(w, 10, json_name)
    })
  }
  let named_set = @protobuf.read_descriptor_set(
    set_of([
      file_proto("named.proto", package_name="n", body=w => {
        message_field(
          w,
          4,
          message_proto("Named", body=w => {
            message_field(w, 2, named("quoted", 1, "\"q"))
            message_field(w, 2, named("slashed", 2, "a\\b"))
            message_field(w, 2, named("unit", 3, "u\u{1f}"))
            message_field(w, 2, named("accented", 4, "é"))
          }),
        )
      }),
    ]),
  ) catch {
    err => abort("not a set: \{err}")
  }
  guard named_set.find_message("n.Named") is Some(message) else {
    abort("no Named")
  }
  let text = @utf8.decode(
    @protobuf.decode_json(named_set, message, b""[:], limit=no_limit),
  ) catch {
    err => fail("not UTF-8: \{err}")
  }
  let json = @json.parse(text) catch { err => fail("not JSON: \{err}") }
  guard json is Object(members) else { fail("not an object: \{text}") }
  assert_eq(members.keys().collect(), ["\"q", "a\\b", "u\u{1f}", "é"])
  assert_true(members.values().all(value => value is String("")))
}

///|
test "an int32 is a number, a negative one read from its 10-octet varint, and a bool true or false" {
  inspect(
    decoded(catalog_set, "catalog.CountReply", fixture(count_reply)),
    content=(
      #|{"count":-5,"exact":true,"shelf":"A1"}
    ),
  )
  // A varint past 32 bits keeps its low 32 bits, and any bool but 0 is
  // true, as protobuf's parsers read them.
  let message = nested(w => {
    varint_field(w, 1, 0x1_0000_0007UL)
    varint_field(w, 2, 2)
  })
  inspect(
    decoded(catalog_set, "catalog.CountReply", message),
    content=(
      #|{"count":7,"exact":true,"shelf":""}
    ),
  )
}

///|
test "fields the message leaves out are printed at their defaults, in field-number order" {
  inspect(
    decoded(catalog_set, "catalog.CountReply", b""),
    content=(
      #|{"count":0,"exact":false,"shelf":""}
    ),
  )
  // Fields written in another order still print in field-number order.
  let message = nested(w => {
    string_field(w, 3, "B2")
    varint_field(w, 1, 4)
  })
  inspect(
    decoded(catalog_set, "catalog.CountReply", message),
    content=(
      #|{"count":4,"exact":false,"shelf":"B2"}
    ),
  )
}

///|
test "the last value of a field wins, and unknown fields, and fields sent with another wire type, are skipped" {
  let message = nested(w => {
    string_field(w, 1, "Ann")
    varint_field(w, 9, 1)
    // Field 1 as a varint: protobuf keeps it as an unknown field.
    varint_field(w, 1, 5)
    string_field(w, 1, "Tom")
    w.tag(2, I32)
    w.fixed32(0)
  })
  inspect(
    decoded(greeter_set, "helloworld.HelloRequest", message),
    content="{\"name\":\"Tom\"}",
  )
  // A well-known type is read the same way. A FieldMask is `repeated string
  // paths = 1` (field_mask.proto), "encoded as a single string where paths
  // are separated by a comma" (its "JSON Encoding of Field Masks"). Beside
  // the paths "a" and "b", this one sends field 2 as a varint, field 1 as a
  // varint, and field 3 as a string, none of which is a path. decode_json's
  // doc comment: "Unknown fields, and fields sent with another wire type
  // than their type's, are skipped"; the ProtoJSON format page: "ProtoJSON
  // implementations generally do not propagate unknown fields."
  let mask = nested(w => {
    string_field(w, 1, "a")
    varint_field(w, 2, 5)
    varint_field(w, 1, 7)
    string_field(w, 3, "x")
    string_field(w, 1, "b")
  })
  inspect(
    decoded(wellknown_set, "google.protobuf.FieldMask", mask),
    content="\"a,b\"",
  )
  // So are a Timestamp, `int64 seconds = 1` and `int32 nanos = 2`, in
  // "seconds of UTC time since Unix epoch 1970-01-01T00:00:00Z"
  // (timestamp.proto), and an Any, `string type_url = 1` and `bytes value =
  // 2` (any.proto). Beside a second after the epoch, the Timestamp sends
  // field 3 as a varint and field 1 as a string. Beside a HelloRequest, the
  // Any sends field 3 and field 1 as varints. docs/grpc/messages.md, "The
  // request message as JSON": "Fields the type does not have, such as
  // those a newer client sends, are skipped." The forms are that guide's
  // ("Well-known types", and "Any", which prints this HelloRequest).
  let second = nested(w => {
    varint_field(w, 1, 1)
    varint_field(w, 3, 5)
    string_field(w, 1, "x")
  })
  let hello = nested(w => {
    string_field(w, 1, "type.googleapis.com/helloworld.HelloRequest")
    varint_field(w, 3, 5)
    message_field(w, 2, nested(w => string_field(w, 1, "Tom")))
    varint_field(w, 1, 7)
  })
  inspect(
    [
      decoded(wellknown_set, "google.protobuf.Timestamp", second),
      decoded(dynamic_set, "google.protobuf.Any", hello),
    ].join("\n"),
    content=(
      #|"1970-01-01T00:00:01Z"
      #|{"@type":"type.googleapis.com/helloworld.HelloRequest","name":"Tom"}
    ),
  )
}

///|
test "control characters are escaped as JSON escapes them" {
  // The form is smock's: "In the text, a string, a member's name included,
  // escapes `"` and `\` as `\"` and `\\`, a backspace, form feed, line
  // feed, carriage return and tab as `\b`, `\f`, `\n`, `\r` and `\t`, and
  // any other character below U+0020 as `\u00` and two lower-case hex
  // digits, such as `\u001f`. Every other character, U+007F, U+2028,
  // U+2029 and `/` included, is written as itself in UTF-8"
  // (docs/grpc/messages.md, "The request message as JSON"; decode_json's
  // doc comment says the same), as the maintainer decided on 2026-12-20
  // (the sixty-sixth round of #275's answers, point 16, #331).
  let message = nested(w => string_field(w, 1, "a\u{0}\u{1f}\t\r\u{8}\u{c}/z"))
  inspect(
    decoded(greeter_set, "helloworld.HelloRequest", message),
    content=(
      #|{"name":"a\u0000\u001f\t\r\b\f/z"}
    ),
  )
  // Every control character, U+0000 to U+001F, between two letters. A
  // string is a JSON string (decode_json's doc comment: "compact JSON text
  // in UTF-8", and "a string is a JSON string"; the ProtoJSON format page,
  // protobuf.dev: a string field's JSON is a string). RFC 8259, section 7:
  // "All Unicode characters may be placed within the quotation marks,
  // except for the characters that MUST be escaped: quotation mark,
  // reverse solidus, and the control characters (U+0000 through U+001F)",
  // and such a character "may be represented as a six-character sequence:
  // a reverse solidus, followed by the lowercase letter u, followed by four
  // hexadecimal digits that encode the character's code point". So a JSON
  // parser reads the name back as it was sent. No form of the digits is
  // pinned: "The hexadecimal letters A through F can be uppercase or
  // lowercase."
  let controls = StringBuilder()
  controls.write_char('a')
  for code in 0..<0x20 {
    controls.write_char(code.unsafe_to_char())
  }
  controls.write_char('z')
  let controls = controls.to_string()
  let text = decoded(
    greeter_set,
    "helloworld.HelloRequest",
    nested(w => string_field(w, 1, controls)),
  )
  let json = @json.parse(text) catch { err => fail("not JSON: \{err}") }
  guard json is Object(members) && members.get("name") is Some(String(name)) else {
    fail("no name: \{text}")
  }
  assert_eq(name, controls)
  // A proto2 string need not be UTF-8, and is printed repaired, "with
  // U+FFFD for each bad sequence" (decode_json's doc comment), but it is a
  // JSON string all the same: its quotation mark, reverse solidus and
  // control characters are escaped as any string's (RFC 8259, section 7,
  // above). A shipping.Parcel, proto2, holds such a string as its label
  // (field 8), as its one tag (field 9, repeated) and as the key and the
  // value of its one note (field 10, a map<string, string>), each of which
  // a JSON parser reads back as it was sent.
  let proto2 = "q\"b\\" + controls
  let text = decoded(
    shipping_set,
    "shipping.Parcel",
    nested(w => {
      string_field(w, 8, proto2)
      string_field(w, 9, proto2)
      message_field(
        w,
        10,
        nested(w => {
          string_field(w, 1, proto2)
          string_field(w, 2, proto2)
        }),
      )
    }),
  )
  let json = @json.parse(text) catch { err => fail("not JSON: \{err}") }
  guard json is Object(members) &&
    members.get("label") is Some(String(label)) &&
    members.get("tags") is Some(Array([String(tag)])) &&
    members.get("notes") is Some(Object(notes)) else {
    fail("no label, tag or notes: \{text}")
  }
  assert_eq(label, proto2)
  assert_eq(tag, proto2)
  assert_eq(notes.keys().collect(), [proto2])
  assert_true(notes.get(proto2) is Some(String(note)) && note == proto2)
}

///|
test "a message that does not parse is an error at the octet where it breaks" {
  let request = "helloworld.HelloRequest"
  inspect(
    decoded(greeter_set, request, b"\x0a\x05Tom"),
    content="error: octet 1: a length of 5 runs past the end of the input, which has 3 octets left",
  )
  // The words are the template `the field <name> holds octets that are not
  // UTF-8`, which the maintainer confirmed as the code has them on
  // 2026-12-20, as one text with all its instances (the sixty-sixth round
  // of #275's answers, point 25, #331).
  inspect(
    decoded(greeter_set, request, b"\x0a\x02\xc3\x28"),
    content="error: octet 1: the field name holds octets that are not UTF-8",
  )
  inspect(
    decoded(greeter_set, request, b"\x02\x00"),
    content="error: octet 0: field number 0 is not a field number",
  )
  inspect(
    decoded(greeter_set, request, b"\x0f"),
    content="error: octet 0: wire type 7 is not a protobuf wire type",
  )
}

// A message value where a set gives a type another shape than protobuf's.
// decode_json's doc comment: "A message value prints as `{}` in two places
// where a set gives a type another shape: the value of a map field's entry,
// when the entry holds it and its type's value field is a repeated message
// or group, which protoc refuses; and a type named `google.protobuf.Value`
// whose last held field by number is a repeated message or group." The
// maintainer confirmed it on 2026-12-17 (the sixty-second round of #275's
// answers, point 3, #331), then with a third place, a type named as a
// wrapper whose field 1 is a message, which #546's fix took away on
// 2026-12-24 (the sixty-eighth round, point 13): such a type is an object
// of its fields. Each set is written field by field, and each message is
// decoded in both forms, as decode_canonical_json prints the rest "as
// `decode_json` prints it".

///|
/// A FieldDescriptorProto named `name`, numbered `number`, with the label
/// `label` (1 optional, 3 repeated) and the type `type_` (9 string, 11
/// message), naming `type_name` if it is not empty.
fn shaped_field(
  name : String,
  number : UInt64,
  label : UInt64,
  type_ : UInt64,
  type_name~ : String = "",
) -> Bytes {
  nested(w => {
    string_field(w, 1, name)
    varint_field(w, 3, number)
    varint_field(w, 4, label)
    varint_field(w, 5, type_)
    if type_name != "" {
      string_field(w, 6, type_name)
    }
  })
}

///|
/// A message `Inner` of one string field `s`, numbered 1.
fn inner_message() -> Bytes {
  nested(w => {
    string_field(w, 1, "Inner")
    message_field(w, 2, shaped_field("s", 1, 1, 9))
  })
}

///|
/// `input` decoded as a message of the type whose full name is `name` in
/// the set `bytes`, by decode_json, then by decode_canonical_json, a line
/// each, or the error that stops it.
fn in_both_forms(bytes : Bytes, name : String, input : Bytes) -> String {
  let set = @protobuf.read_descriptor_set(bytes) catch {
    err => abort("not a set: \{err}")
  }
  guard set.find_message(name) is Some(message) else {
    abort("no message \{name}")
  }
  let plain = @utf8.decode(
    @protobuf.decode_json(set, message, input[:], limit=no_limit),
  ) catch {
    err => "error: \{err}"
  }
  let canonical = @utf8.decode(
    @protobuf.decode_canonical_json(set, message, input[:], limit=no_limit),
  ) catch {
    err => "error: \{err}"
  }
  "\{plain}\n\{canonical}"
}

///|
test "a map entry's value that is a repeated message prints as {}, whatever it holds" {
  // t.M has `repeated E m = 1`, where E has the option map_entry, a string
  // key 1 and a repeated value 2 of t.Inner. One entry, with the key "a"
  // and a value whose s is "x" (0a 08, then 0a 01 61 and 12 03 0a 01 78).
  let entry = nested(w => {
    string_field(w, 1, "E")
    message_field(w, 2, shaped_field("key", 1, 1, 9))
    message_field(w, 2, shaped_field("value", 2, 3, 11, type_name=".t.Inner"))
    message_field(w, 7, nested(w => varint_field(w, 7, 1)))
  })
  let set = set_of([
    file_proto("m.proto", package_name="t", body=w => {
      message_field(w, 4, inner_message())
      message_field(
        w,
        4,
        nested(w => {
          string_field(w, 1, "M")
          message_field(w, 2, shaped_field("m", 1, 3, 11, type_name=".t.M.E"))
          message_field(w, 3, entry)
        }),
      )
    }),
  ])
  inspect(
    in_both_forms(set, "t.M", b"\x0a\x08\x0a\x01a\x12\x03\x0a\x01x"),
    content=(
      #|{"m":{"a":{}}}
      #|{"m":{"a":{}}}
    ),
  )
  // The same set and entry with E declaring its value, field 2, before
  // its key, field 1: the doc comment's first place sets no condition on
  // the order in which the entry type declares its fields, so the value
  // prints as {} all the same. The maintainer chose this case on
  // 2026-12-20 (the sixty-sixth round of #275's answers, point 37, #331).
  let value_first = nested(w => {
    string_field(w, 1, "E")
    message_field(w, 2, shaped_field("value", 2, 3, 11, type_name=".t.Inner"))
    message_field(w, 2, shaped_field("key", 1, 1, 9))
    message_field(w, 7, nested(w => varint_field(w, 7, 1)))
  })
  let value_first_set = set_of([
    file_proto("m.proto", package_name="t", body=w => {
      message_field(w, 4, inner_message())
      message_field(
        w,
        4,
        nested(w => {
          string_field(w, 1, "M")
          message_field(w, 2, shaped_field("m", 1, 3, 11, type_name=".t.M.E"))
          message_field(w, 3, value_first)
        }),
      )
    }),
  ])
  inspect(
    in_both_forms(value_first_set, "t.M", b"\x0a\x08\x0a\x01a\x12\x03\x0a\x01x"),
    content=(
      #|{"m":{"a":{}}}
      #|{"m":{"a":{}}}
    ),
  )
}

///|
test "a type named as a wrapper whose field 1 is a message prints as an object of its fields" {
  // decode_json's doc comment: "A type named as a wrapper, such as
  // `google.protobuf.Int64Value`, whose field 1 is missing, is repeated or
  // has another type than the one it wraps, such as `int64`, ... has no
  // form of its own: it prints as an object of its fields." The maintainer's
  // answer of 2026-12-24 (the sixty-eighth round of #275's answers, point
  // 13, #546).
  // A set whose google.protobuf.Int64Value has a message, a
  // google.protobuf.Inner, as field 1, given a message with no record,
  // whose message field is then not printed, and one whose field 1 holds an
  // s of "x" (0a 03 0a 01 78).
  let set = set_of([
    file_proto(
      "google/protobuf/wrappers.proto",
      package_name="google.protobuf",
      body=w => {
        message_field(w, 4, inner_message())
        message_field(
          w,
          4,
          nested(w => {
            string_field(w, 1, "Int64Value")
            message_field(
              w,
              2,
              shaped_field(
                "value",
                1,
                1,
                11,
                type_name=".google.protobuf.Inner",
              ),
            )
          }),
        )
      },
    ),
  ])
  inspect(
    in_both_forms(set, "google.protobuf.Int64Value", b"") +
    "\n" +
    in_both_forms(set, "google.protobuf.Int64Value", b"\x0a\x03\x0a\x01x"),
    content=(
      #|{}
      #|{}
      #|{"value":{"s":"x"}}
      #|{"value":{"s":"x"}}
    ),
  )
  // A set whose google.protobuf.Int64Value also has the option map_entry,
  // with a google.protobuf.Inner as field 1 and `int32 x = 2`, and whose
  // google.protobuf.M has `repeated Int64Value m = 1`, given one empty
  // element (0a 00). The doc comment leaves out no type for its options, so
  // the element prints as an object of its fields, in a list of m's
  // elements: x at its default, 0, which canonical ProtoJSON leaves out
  // (decode_canonical_json's doc comment: "A field without presence is left
  // out at its default"), and not the message field, which it does not
  // hold. The maintainer chose this case on 2026-12-20 (the sixty-sixth
  // round of #275's answers, point 37, #331), when it printed as {}.
  let entry_wrapper = nested(w => {
    string_field(w, 1, "Int64Value")
    message_field(
      w,
      2,
      shaped_field("value", 1, 1, 11, type_name=".google.protobuf.Inner"),
    )
    message_field(w, 2, shaped_field("x", 2, 1, 5))
    message_field(w, 7, nested(w => varint_field(w, 7, 1)))
  })
  let listed = set_of([
    file_proto(
      "google/protobuf/wrappers.proto",
      package_name="google.protobuf",
      body=w => {
        message_field(w, 4, inner_message())
        message_field(w, 4, entry_wrapper)
        message_field(
          w,
          4,
          nested(w => {
            string_field(w, 1, "M")
            message_field(
              w,
              2,
              shaped_field(
                "m",
                1,
                3,
                11,
                type_name=".google.protobuf.Int64Value",
              ),
            )
          }),
        )
      },
    ),
  ])
  inspect(
    in_both_forms(listed, "google.protobuf.M", b"\x0a\x00"),
    content=(
      #|{"m":[{"x":0}]}
      #|{"m":[{}]}
    ),
  )
}

///|
test "a Value whose held field is a repeated message prints as {}" {
  // A set whose google.protobuf.Value has one field, a repeated
  // google.protobuf.Inner numbered 1, given one record of it whose s is "x"
  // (0a 03 0a 01 78).
  let set = set_of([
    file_proto("google/protobuf/struct.proto", package_name="google.protobuf", body=w => {
      message_field(w, 4, inner_message())
      message_field(
        w,
        4,
        nested(w => {
          string_field(w, 1, "Value")
          message_field(
            w,
            2,
            shaped_field("items", 1, 3, 11, type_name=".google.protobuf.Inner"),
          )
        }),
      )
    }),
  ])
  inspect(
    in_both_forms(set, "google.protobuf.Value", b"\x0a\x03\x0a\x01x"),
    content=(
      #|{}
      #|{}
    ),
  )
  // Two sets whose google.protobuf.Value also has the option map_entry and
  // is the element type of google.protobuf.M's `repeated Value m = 1`: in
  // the first, Value has one field, a repeated google.protobuf.Inner
  // numbered 2, so it has no field 1; in the second, `int32 k = 1` and a
  // repeated google.protobuf.Inner numbered 3, so it has no field 2. Each
  // is given one element that holds one empty Inner (0a 02, then 12 00 or
  // 1a 00). The doc comment's second place leaves out no type for its
  // options, so the element, whose last held field by number is a
  // repeated message, prints as {}, in a list of m's elements. The
  // maintainer chose these cases on 2026-12-20 (the sixty-sixth round of
  // #275's answers, point 37, #331).
  let listed_value = (fields : (@protobuf.Writer) -> Unit) => {
    set_of([
      file_proto(
        "google/protobuf/struct.proto",
        package_name="google.protobuf",
        body=w => {
          message_field(w, 4, inner_message())
          message_field(
            w,
            4,
            nested(w => {
              string_field(w, 1, "Value")
              fields(w)
              message_field(w, 7, nested(w => varint_field(w, 7, 1)))
            }),
          )
          message_field(
            w,
            4,
            nested(w => {
              string_field(w, 1, "M")
              message_field(
                w,
                2,
                shaped_field("m", 1, 3, 11, type_name=".google.protobuf.Value"),
              )
            }),
          )
        },
      ),
    ])
  }
  let no_key = listed_value(w => {
    message_field(
      w,
      2,
      shaped_field("items", 2, 3, 11, type_name=".google.protobuf.Inner"),
    )
  })
  let no_value = listed_value(w => {
    message_field(w, 2, shaped_field("k", 1, 1, 5))
    message_field(
      w,
      2,
      shaped_field("items", 3, 3, 11, type_name=".google.protobuf.Inner"),
    )
  })
  inspect(
    in_both_forms(no_key, "google.protobuf.M", b"\x0a\x02\x12\x00") +
    "\n" +
    in_both_forms(no_value, "google.protobuf.M", b"\x0a\x02\x1a\x00"),
    content=(
      #|{"m":[{}]}
      #|{"m":[{}]}
      #|{"m":[{}]}
      #|{"m":[{}]}
    ),
  )
}

///|
test "a type named as a wrapper with no field 1, or as a Struct or a ListValue whose field 1 is not a repeated message, prints as an object of its fields" {
  // decode_json's doc comment: "A type named as a wrapper, such as
  // `google.protobuf.Int64Value`, whose field 1 is missing, is repeated or
  // has another type than the one it wraps, such as `int64`, and a type
  // named `google.protobuf.Struct` or `google.protobuf.ListValue` whose
  // field 1 is missing or is not a repeated message, has no form of its own:
  // it prints as an object of its fields." json_form's doc comment: "A type
  // named as a wrapper whose field 1 is missing, is repeated or has another
  // type than the one it wraps, or named `google.protobuf.Struct` or
  // `google.protobuf.ListValue` whose field 1 is missing or is not a
  // repeated message, is `Fields`." The maintainer chose both on 2026-12-20
  // (the sixty-sixth round of #275's answers, point 23, #331), and on
  // 2026-12-24 the type of a wrapper's field 1 (the sixty-eighth round,
  // point 13, #546) and that it is not repeated (the sixty-ninth round,
  // point 2).
  // A set of the package google.protobuf whose Int32Value has only a string
  // field `name` numbered 2, whose Struct has no field, and whose ListValue
  // has a string field `value` numbered 1, given a name of "x" (12 01 78),
  // nothing, and a value of "x" (0a 01 78).
  let bytes = set_of([
    file_proto("google/protobuf/shapes.proto", package_name="google.protobuf", body=w => {
      message_field(
        w,
        4,
        nested(w => {
          string_field(w, 1, "Int32Value")
          message_field(w, 2, shaped_field("name", 2, 1, 9))
        }),
      )
      message_field(w, 4, nested(w => string_field(w, 1, "Struct")))
      message_field(
        w,
        4,
        nested(w => {
          string_field(w, 1, "ListValue")
          message_field(w, 2, shaped_field("value", 1, 1, 9))
        }),
      )
    }),
  ])
  let set = @protobuf.read_descriptor_set(bytes) catch {
    err => abort("not a set: \{err}")
  }
  let forms = [
    "google.protobuf.Int32Value", "google.protobuf.Struct", "google.protobuf.ListValue",
  ].map(name => {
    guard set.find_message(name) is Some(message) else { abort("no \{name}") }
    let form = match message.json_form() {
      Fields => "Fields"
      _ => "a form of its own"
    }
    "\{name}: \{form}"
  })
  inspect(
    forms.join("\n"),
    content=(
      #|google.protobuf.Int32Value: Fields
      #|google.protobuf.Struct: Fields
      #|google.protobuf.ListValue: Fields
    ),
  )
  inspect(
    in_both_forms(bytes, "google.protobuf.Int32Value", b"\x12\x01x") +
    "\n" +
    in_both_forms(bytes, "google.protobuf.Struct", b"") +
    "\n" +
    in_both_forms(bytes, "google.protobuf.ListValue", b"\x0a\x01x"),
    content=(
      #|{"name":"x"}
      #|{"name":"x"}
      #|{}
      #|{}
      #|{"value":"x"}
      #|{"value":"x"}
    ),
  )
  // Each type named as a wrapper, with a field 1 of each type in turn, by
  // the numbers of descriptor.proto's FieldDescriptorProto.Type, TYPE_DOUBLE
  // 1 to TYPE_SINT64 18, a group (10) and a message (11) of Inner, and an
  // enum (14) of E: the types with which it is a wrapper, and not `Fields`.
  // The one of each is that of protobuf's wrappers.proto: double, float,
  // int64, uint64, int32, uint32, bool, string and bytes, the numbers 1, 2,
  // 3, 4, 5, 13, 8, 9 and 12.
  let wrapped = [
    "DoubleValue", "FloatValue", "Int64Value", "UInt64Value", "Int32Value", "UInt32Value",
    "BoolValue", "StringValue", "BytesValue",
  ].map(name => {
    let types = []
    for type_ in 1..<=18 {
      let type_name = match type_ {
        10 | 11 => ".google.protobuf.Inner"
        14 => ".google.protobuf.E"
        _ => ""
      }
      let bytes = set_of([
        file_proto(
          "google/protobuf/wrappers.proto",
          package_name="google.protobuf",
          body=w => {
            message_field(w, 4, inner_message())
            message_field(
              w,
              4,
              message_proto(name, body=w => {
                message_field(
                  w,
                  2,
                  field_proto("value", 1, type_.to_uint64(), type_name~),
                )
              }),
            )
            message_field(w, 5, enum_proto("E", [("ZERO", 0)]))
          },
        ),
      ])
      let set = @protobuf.read_descriptor_set(bytes) catch {
        err => abort("not a set: \{err}")
      }
      guard set.find_message("google.protobuf.\{name}") is Some(message) else {
        abort("no \{name}")
      }
      if !(message.json_form() is Fields) {
        types.push(type_)
      }
    }
    "\{name}: \{types.map(type_ => type_.to_string()).join(" ")}"
  })
  inspect(
    wrapped.join("\n"),
    content=(
      #|DoubleValue: 1
      #|FloatValue: 2
      #|Int64Value: 3
      #|UInt64Value: 4
      #|Int32Value: 5
      #|UInt32Value: 13
      #|BoolValue: 8
      #|StringValue: 9
      #|BytesValue: 12
    ),
  )
}

///|
test "types named as wrappers whose field 1 leads back to them are objects of their fields, checked, encoded and decoded" {
  // The bug #546: a set that protoc 36.1 builds, whose
  // google.protobuf.Int64Value is `message Int64Value { Int64Value value =
  // 1; }` and whose Holder has `Int64Value w = 1`, on whose w a check of a
  // value never ended. "The load then ends, `{ w: 5 }` gets `must be an
  // object`, and the encoder and the decoder treat the type as an object"
  // (#546's "A fix"; the maintainer's answer of 2026-12-24, the sixty-eighth
  // round of #275's answers, point 13). The same for two types that name
  // each other, and for a BoolValue whose field 1 is a BoolValue, which the
  // issue names too. Each set is written field by field.
  //
  // Five is refused by both, in the words for a message
  // (docs/grpc/messages.md, "The reply", and the issue); `{}` is kept, since
  // a message's members are not checked there (printed_value's doc comment).
  // `{"w":{"value":{}}}` is Holder's field 1, of 2 octets (0a 02), that
  // holds field 1, of none (0a 00), and decodes to the same text: a message
  // field is printed when the message holds it.
  let holding = (types : Array[(String, String)]) => {
    let set = @protobuf.read_descriptor_set(
      set_of([
        file_proto("holder.proto", package_name="google.protobuf", body=w => {
          let message = (name, field, type_) => {
            message_field(
              w,
              4,
              message_proto(name, body=w => {
                message_field(
                  w,
                  2,
                  field_proto(
                    field,
                    1,
                    11,
                    type_name=".google.protobuf.\{type_}",
                  ),
                )
              }),
            )
          }
          for pair in types {
            message(pair.0, "value", pair.1)
          }
          message("Holder", "w", types[0].0)
        }),
      ]),
    ) catch {
      err => abort("not a set: \{err}")
    }
    guard set.find_message("google.protobuf.Holder") is Some(holder) &&
      holder.find_field_by_name("w") is Some(field) else {
      abort("no field w in Holder")
    }
    let printed = (json : Json) => {
      set.printed_value(field, json).stringify() catch {
        NotOfType(wanted~) => "must be \{wanted}"
        NotPrinted(printed~) => "must be written \{printed}"
      }
    }
    let encoded = (json : Json) => {
      @hex.encode(set.encode_json(holder, json)) catch {
        err => "error: \{err}"
      }
    }
    let decoded = @utf8.decode(
      @protobuf.decode_json(set, holder, b"\x0a\x02\x0a\x00", limit=no_limit),
    ) catch {
      err => "error: \{err}"
    }
    [
      printed(5),
      printed({}),
      encoded({ "w": 5 }),
      encoded({ "w": { "value": {} } }),
      decoded,
    ].join("\n")
  }
  inspect(
    [
      holding([("Int64Value", "Int64Value")]),
      holding([("Int64Value", "Int32Value"), ("Int32Value", "Int64Value")]),
      holding([("BoolValue", "BoolValue")]),
    ].join("\n"),
    content=(
      #|must be an object
      #|{}
      #|error: /w: must be an object: the field w of google.protobuf.Holder has the type google.protobuf.Int64Value
      #|0a020a00
      #|{"w":{"value":{}}}
      #|must be an object
      #|{}
      #|error: /w: must be an object: the field w of google.protobuf.Holder has the type google.protobuf.Int64Value
      #|0a020a00
      #|{"w":{"value":{}}}
      #|must be an object
      #|{}
      #|error: /w: must be an object: the field w of google.protobuf.Holder has the type google.protobuf.BoolValue
      #|0a020a00
      #|{"w":{"value":{}}}
    ),
  )
}

///|
test "a type named as a wrapper whose field 1 is repeated is an object of its fields, checked, encoded and decoded" {
  // decode_json's doc comment: "A type named as a wrapper, such as
  // `google.protobuf.Int64Value`, whose field 1 is missing, is repeated or
  // has another type than the one it wraps, such as `int64`, ... has no
  // form of its own: it prints as an object of its fields." json_form's doc
  // comment: such a type "is `Fields`". The maintainer's answer of
  // 2026-12-24 (the sixty-ninth round of #275's answers, point 2, #331).
  // Each of the nine wrappers of protobuf's wrappers.proto, with a field 1
  // of the type it wraps, by the numbers of descriptor.proto's
  // FieldDescriptorProto.Type, that is repeated, such as `message
  // Int64Value { repeated int64 value = 1; }`, and a Holder with a field w
  // of it.
  let set_with = (name : String, type_ : UInt64) => {
    set_of([
      file_proto(
        "google/protobuf/wrappers.proto",
        package_name="google.protobuf",
        body=w => {
          message_field(
            w,
            4,
            message_proto(name, body=w => {
              message_field(w, 2, shaped_field("value", 1, 3, type_))
            }),
          )
          message_field(
            w,
            4,
            message_proto("Holder", body=w => {
              message_field(
                w,
                2,
                shaped_field(
                  "w",
                  1,
                  1,
                  11,
                  type_name=".google.protobuf.\{name}",
                ),
              )
            }),
          )
        },
      ),
    ])
  }
  let named : Array[(String, UInt64)] = [
    ("DoubleValue", 1),
    ("FloatValue", 2),
    ("Int64Value", 3),
    ("UInt64Value", 4),
    ("Int32Value", 5),
    ("UInt32Value", 13),
    ("BoolValue", 8),
    ("StringValue", 9),
    ("BytesValue", 12),
  ]
  for pair in named {
    let (name, type_) = pair
    let set = @protobuf.read_descriptor_set(set_with(name, type_)) catch {
      err => abort("not a set: \{err}")
    }
    guard set.find_message("google.protobuf.\{name}") is Some(message) else {
      abort("no \{name}")
    }
    if !(message.json_form() is Fields) {
      fail("\{name} has a form of its own")
    }
  }
  // The values 5 and 6, packed (0a 02 05 06) and not (08 05 08 06), as
  // "repeated scalars are read packed or not", and in a Holder; and no
  // value, whose list decode_json prints as `[]` and canonical ProtoJSON
  // leaves out. Canonical ProtoJSON prints an int64 as a string.
  let ints = set_with("Int64Value", 3)
  inspect(
    [
      in_both_forms(ints, "google.protobuf.Int64Value", b"\x0a\x02\x05\x06"),
      in_both_forms(ints, "google.protobuf.Int64Value", b"\x08\x05\x08\x06"),
      in_both_forms(ints, "google.protobuf.Int64Value", b""),
      in_both_forms(ints, "google.protobuf.Holder", b"\x0a\x04\x0a\x02\x05\x06"),
    ].join("\n"),
    content=(
      #|{"value":[5,6]}
      #|{"value":["5","6"]}
      #|{"value":[5,6]}
      #|{"value":["5","6"]}
      #|{"value":[]}
      #|{}
      #|{"w":{"value":[5,6]}}
      #|{"w":{"value":["5","6"]}}
    ),
  )
  // A reply gives it as that object, which is encoded as protoc 36.2
  // encodes `w { value: 5 value: 6 }`. Neither a value nor a list of values
  // is one: both are refused in the words for a message
  // (docs/grpc/messages.md, "The reply"), by the encoder and by the check of
  // a value of w.
  let set = @protobuf.read_descriptor_set(ints) catch {
    err => abort("not a set: \{err}")
  }
  guard set.find_message("google.protobuf.Holder") is Some(holder) &&
    holder.find_field_by_name("w") is Some(field) else {
    abort("no field w in Holder")
  }
  let replies : Array[Json] = [{ "value": [5, 6] }, 5, [5]]
  let outcomes = replies.map(json => {
    let encoded = @hex.encode(set.encode_json(holder, { "w": json })) catch {
      err => "error: \{err}"
    }
    let printed = set.printed_value(field, json).stringify() catch {
        NotOfType(wanted~) => "must be \{wanted}"
        NotPrinted(printed~) => "must be written \{printed}"
      }
    "\{encoded}\n\{printed}"
  })
  inspect(
    outcomes.join("\n"),
    content=(
      #|0a040a020506
      #|{"value":[5,6]}
      #|error: /w: must be an object: the field w of google.protobuf.Holder has the type google.protobuf.Int64Value
      #|must be an object
      #|error: /w: must be an object: the field w of google.protobuf.Holder has the type google.protobuf.Int64Value
      #|must be an object
    ),
  )
}

///|
test "a type named google.protobuf.Value refuses a JSON value that it has no member for, as a value of the wrong type" {
  // encode_json's doc comment: "A type named `google.protobuf.Value` that
  // has no member for the kind of a JSON value, which only a set that gives
  // it another shape than protobuf's has, refuses that value as a value of
  // the wrong type." The maintainer chose it on 2026-12-20 (the
  // sixty-sixth round of #275's answers, point 29, #331).
  // The set of this file, which protoc 36.1 builds, written field by field:
  //   syntax = "proto3"; package google.protobuf;
  //   message Value { string string_value = 3; }
  //   message Holder { Value v = 1; }
  // An object is a Value's member 5, which this Value lacks, so `{}` is
  // refused at the Value: at Holder's /v, and at the empty pointer as the
  // whole reply. A string is its member 3, so "x" is field 3, length 1,
  // `x` (1a 01 78).
  let bytes = set_of([
    file_proto("google/protobuf/struct.proto", package_name="google.protobuf", body=w => {
      message_field(
        w,
        4,
        nested(w => {
          string_field(w, 1, "Value")
          message_field(w, 2, shaped_field("string_value", 3, 1, 9))
        }),
      )
      message_field(
        w,
        4,
        nested(w => {
          string_field(w, 1, "Holder")
          message_field(
            w,
            2,
            shaped_field("v", 1, 1, 11, type_name=".google.protobuf.Value"),
          )
        }),
      )
    }),
  ])
  let set = @protobuf.read_descriptor_set(bytes) catch {
    err => abort("not a set: \{err}")
  }
  assert_eq(fault(set, "google.protobuf.Holder", { "v": {} }), "error at /v")
  assert_eq(fault(set, "google.protobuf.Value", {}), "error at ")
  guard set.find_message("google.protobuf.Value") is Some(value) else {
    abort("no message google.protobuf.Value")
  }
  assert_eq(@hex.encode(set.encode_json(value, "x")), "1a0178")
}
