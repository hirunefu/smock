// proto2 types through the public interface: presence, required fields,
// closed enums, packing and strings that are not UTF-8, decoded and
// encoded. The set is fixtures/protobuf/shipping/shipping.proto, and the
// messages are what protoc encodes from the .txtpb files beside it
// (scripts/gen-protobuf-fixtures.sh), so the codec is never checked
// against itself.

///|
test "the ticket's example: an Order with the id 7 and no note decodes as {\"id\":7}" {
  // id 7, as protoc encodes order.txtpb.
  inspect(
    decoded(shipping_set, "shipping.Order", b"\x08\x07"),
    content=(
      #|{"id":7}
    ),
  )
}

///|
test "a message without a required field does not parse, nested ones and a map's values included, as protobuf's parsers refuse it" {
  // An Order without its id, as protoc encodes draft.txtpb.
  inspect(
    decoded(shipping_set, "shipping.Order", b"\x12\x05no id"),
    content="error: octet 0: the message shipping.Order lacks its required field id",
  )
  // A Parcel whose order lacks its id, as protoc encodes
  // parcel-without-ids.txtpb: the error is at the nested message.
  inspect(
    decoded(shipping_set, "shipping.Parcel", b"\x2a\x08\x12\x06nested"),
    content="error: octet 2: the message shipping.Order lacks its required field id",
  )
  // The same in an element of orders, and in a value of by_id.
  inspect(
    decoded(shipping_set, "shipping.Parcel", b"\x32\x02\x08\x01\x32\x00"),
    content="error: octet 6: the message shipping.Order lacks its required field id",
  )
  inspect(
    decoded(shipping_set, "shipping.Parcel", b"\x7a\x04\x08\x01\x12\x00"),
    content="error: octet 6: the message shipping.Order lacks its required field id",
  )
  // An entry of by_id without a value holds an Order without an id too.
  // DecodeError's doc comment and the README's "The wire format": "A
  // problem in a message that is not sent, such as the message of an Any
  // that names its type and sends no value, or the message value that a
  // map's entry leaves out, is at the first octet of the message that
  // holds it." So the error is at the entry's first octet, 2. The
  // maintainer chose it on 2026-12-20 (#331).
  inspect(
    decoded(shipping_set, "shipping.Parcel", b"\x7a\x02\x08\x01"),
    content="error: octet 2: the message shipping.Order lacks its required field id",
  )
  // Each one with its id parses.
  inspect(
    decoded(
      shipping_set, "shipping.Parcel", b"\x2a\x02\x08\x01\x32\x02\x08\x02\x7a\x06\x08\x01\x12\x02\x08\x03",
    ),
    content=(
      #|{"history":[],"weights":[],"sizes":[],"order":{"id":1},"orders":[{"id":2}],"states":{},"tags":[],"notes":{},"byId":{"1":{"id":3}}}
    ),
  )
}

///|
test "proto2 fields print only when set, at their defaults too, and repeated fields and maps print [] and {}" {
  inspect(
    decoded(shipping_set, "shipping.Parcel", fixture(shipping_parcel)),
    content=(
      #|{"state":"SHIPPED","history":["NEW","DELIVERED"],"weights":[1,300],"sizes":[3,4],"order":{"id":7},"orders":[{"id":8,"note":""},{"id":-1}],"states":{"a":"NEW","b":"DELIVERED"},"label":"","tags":["x",""],"notes":{"k":"v"},"fragile":false,"count":0,"carrierName":"post","byId":{"2":{"id":2}}}
    ),
  )
  inspect(
    decoded(shipping_set, "shipping.Parcel", b""),
    content=(
      #|{"history":[],"weights":[],"sizes":[],"orders":[],"states":{},"tags":[],"notes":{},"byId":{}}
    ),
  )
  // parcel-unpacked.binpb: sizes, which a Parcel declares packed, unpacked.
  inspect(
    decoded(shipping_set, "shipping.Parcel", b"\x20\x03\x20\x04"),
    content=(
      #|{"history":[],"weights":[],"sizes":[3,4],"orders":[],"states":{},"tags":[],"notes":{},"byId":{}}
    ),
  )
}

///|
test "an unknown value of a closed enum is kept as an unknown field: the field keeps its value, a list drops it, a map drops its entry, and a oneof keeps its member" {
  // parcel-unknown.txtpb, then carrier-unknown.txtpb, which protobuf's
  // parsers read as one message: state 1 then 9, a packed history of 0,
  // 9, 2 and -1, entries a: 1, a: 9 and b: 9, carrier_name, then
  // carrier_state 7.
  inspect(
    decoded(
      shipping_set,
      "shipping.Parcel",
      fixture(shipping_unknown) + b"\x68\x07",
    ),
    content=(
      #|{"state":"SHIPPED","history":["NEW","DELIVERED"],"weights":[],"sizes":[],"orders":[],"states":{"a":"SHIPPED"},"tags":[],"notes":{},"carrierName":"post","byId":{}}
    ),
  )
  // An unpacked history, 9 then 1; a state that is unknown alone; an entry
  // of 9 alone; carrier_state 7 alone.
  inspect(
    decoded(
      shipping_set, "shipping.Parcel", b"\x10\x09\x10\x01\x08\x09\x3a\x05\x0a\x01c\x10\x09\x68\x07",
    ),
    content=(
      #|{"history":["SHIPPED"],"weights":[],"sizes":[],"orders":[],"states":{},"tags":[],"notes":{},"byId":{}}
    ),
  )
  // An entry left out leaves nothing to the next one: an entry b: 9, left
  // out, then one without a key, SHIPPED, which takes the key "", then one
  // that writes "", DELIVERED, which replaces it. docs/grpc/messages.md,
  // "proto2 types": "a map leaves the entry out"; "A map entry without a
  // key or a value takes the default. When a key comes twice, the last
  // entry wins."
  inspect(
    decoded(
      shipping_set, "shipping.Parcel", b"\x3a\x05\x0a\x01b\x10\x09\x3a\x02\x10\x01\x3a\x04\x0a\x00\x10\x02",
    ),
    content=(
      #|{"history":[],"weights":[],"sizes":[],"orders":[],"states":{"":"DELIVERED"},"tags":[],"notes":{},"byId":{}}
    ),
  )
  // The same with integer keys, in board_set's map from sint64 to the
  // closed enum Mark: 5: 7 (the key 10 in zigzag encoding), left out, then
  // SET without a key, which takes the key 0, then 0: NONE, which replaces
  // it.
  inspect(
    board(
      nested(w => {
        message_field(w, 1, entry(10, 7))
        message_field(w, 1, nested(w => varint_field(w, 2, 1)))
        message_field(w, 1, entry(0, 0))
      }),
    ),
    content=(
      #|{"marks":{"0":"NONE"}}
    ),
  )
}

///|
test "a proto2 string that is not UTF-8 is valid protobuf, and prints with U+FFFD for each bad sequence, as smock reads header values" {
  // parcel-not-utf8.txtpb: label a, C3 28, b; tags FF FE and ok; notes
  // FF: F0 9F 98, the first three octets of a four-octet sequence.
  inspect(
    decoded(shipping_set, "shipping.Parcel", fixture(shipping_not_utf8)),
    content=(
      #|{"history":[],"weights":[],"sizes":[],"orders":[],"states":{},"label":"a�(b","tags":["��","ok"],"notes":{"�":"�"},"byId":{}}
    ),
  )
  // Two keys that print alike are one key, and the last entry wins.
  inspect(
    decoded(
      shipping_set, "shipping.Parcel", b"\x52\x06\x0a\x01\xff\x12\x011\x52\x06\x0a\x01\xfe\x12\x012\x52\x05\x0a\x01a\x12\x00",
    ),
    content=(
      #|{"history":[],"weights":[],"sizes":[],"orders":[],"states":{},"tags":[],"notes":{"a":"","�":"2"},"byId":{}}
    ),
  )
}

///|
test "a message of an editions file, and a MessageSet, are not decoded" {
  inspect(
    decoded(shipping_set, "labels.Label", b"\x0a\x01a"),
    content="error: octet 0: the message labels.Label is a type of an editions file, which smock does not decode",
  )
  // A Crate whose bag, a MessageSet, is set; and one without it.
  inspect(
    decoded(shipping_set, "shipping.Crate", b"\x0a\x00"),
    content="error: octet 2: the message shipping.Bag is a MessageSet, which smock does not decode",
  )
  inspect(
    decoded(shipping_set, "shipping.Crate", b""),
    content=(
      #|{}
    ),
  )
}

///|
/// `text`, JSON text, encoded as a message of `name`, a type of
/// fixtures/protobuf/shipping/shipping.proto, in hex, or the error that
/// stops it.
fn shipped(name : String, text : String) -> String {
  let set = hex_set(shipping_set)
  guard set.find_message(name) is Some(message) else {
    abort("no message \{name}")
  }
  let json = @json.parse(text) catch { err => abort("not JSON: \{err}") }
  @hex.encode(set.encode_json(message, json)) catch {
    err => "error: \{err}"
  }
}

///|
test "a Parcel has protoc's bytes: proto2 fields written whenever set, at their defaults too, and repeated scalars packed only with packed = true" {
  assert_eq(
    shipped(
      "shipping.Parcel",
      (
        #|{"state": "SHIPPED", "history": ["NEW", 2], "weights": [1, 300],
        #| "sizes": [3, 4], "order": {"id": 7}, "orders": [{"id": "8", "note": ""}, {"id": -1}],
        #| "states": {"b": "DELIVERED", "a": "NEW"}, "label": "", "tags": ["x", ""],
        #| "notes": {"k": "v"}, "fragile": false, "count": 0, "carrier_name": "post",
        #| "byId": {"2": {"id": 2}}}
      ),
    ),
    @hex.encode(fixture(shipping_parcel)),
  )
  // null leaves a field unset.
  inspect(
    shipped("shipping.Order", "{\"id\": 7, \"note\": null}"),
    content="0807",
  )
}

///|
test "a type of an editions file, and a MessageSet, are not encoded" {
  // The README, "Messages", gives the conditions: encode_json raises "for
  // what it does not encode: message types and extensions of editions files,
  // not yet, and MessageSets". No document states the words of `smock does
  // not encode <name> yet: it is a type of an editions file` and `smock
  // does not encode <name>: it is a MessageSet, whose extensions use
  // another wire form`, here and in the lines below; the maintainer
  // confirmed them as the code has them on 2026-12-26 (#331).
  inspect(
    shipped("labels.Label", "{\"text\": \"a\"}"),
    content="error: smock does not encode labels.Label yet: it is a type of an editions file",
  )
  inspect(
    shipped("shipping.Crate", "{\"bag\": {}}"),
    content="error: /bag: smock does not encode shipping.Bag: it is a MessageSet, whose extensions use another wire form",
  )
  // Nor is an Any that holds one. encode_json's doc comment: "an Any's
  // type is the type of this set that its `@type` names", and "It also
  // raises for a type it does not encode: a message type of an editions
  // file, not yet, and a MessageSet, at the value of that type, or at the
  // `@type` of an Any that holds one". The maintainer chose that JSON Pointer
  // on 2026-12-20 (#331). The set holds the files of shipping.proto's set and of
  // dynamic.proto's, both protoc's, which share no file, so it holds
  // google.protobuf.Any beside labels.Label and shipping.Bag.
  let both = hex_set(shipping_set + dynamic_set)
  guard both.find_message("google.protobuf.Any") is Some(any) else {
    abort("no message google.protobuf.Any")
  }
  for name in ["labels.Label", "shipping.Bag"] {
    let json = Json::object(
      Map::from_array([("@type", Json::string("type.googleapis.com/\{name}"))]),
    )
    let refused = try both.encode_json(any, json) catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
    assert_eq(fault(both, "google.protobuf.Any", json), "error at /@type")
  }
  // Nor is a value whose type has a ProtoJSON form of its own, as a field's
  // value, a list's element, a map's value or a field of the message an Any
  // holds: "at the value of that type". The bug #549: such a value was
  // encoded in its form. "Such a value is then refused at its JSON Pointer,
  // such as `/v`, `/vs/0` or `/t`, with the words of `not_encoded`" (#549's
  // "A fix"; the maintainer's answer of 2026-12-24). The words are those for
  // labels.Label and shipping.Bag above. The issue's set, written field by
  // field, with a map: a wrappers.proto of an editions file in
  // google.protobuf with `Int32Value { int32 value = 1; }` and `Timestamp {
  // int64 seconds = 1; int32 nanos = 2; }`, a proto3 any.proto, and a proto3
  // h.proto with `Holder { Int32Value v = 1; repeated Int32Value vs = 2;
  // Timestamp t = 3; map<string, Int32Value> m = 4; }`.
  let repeated = (name, number, type_name) => {
    nested(w => {
      string_field(w, 1, name)
      varint_field(w, 3, number)
      varint_field(w, 4, 3)
      varint_field(w, 5, 11)
      string_field(w, 6, type_name)
    })
  }
  let editions = @protobuf.read_descriptor_set(
    set_of([
      file_proto(
        "google/protobuf/wrappers.proto",
        package_name="google.protobuf",
        syntax="editions",
        body=w => {
          message_field(
            w,
            4,
            message_proto("Int32Value", body=w => {
              message_field(w, 2, field_proto("value", 1, 5))
            }),
          )
          message_field(
            w,
            4,
            message_proto("Timestamp", body=w => {
              message_field(w, 2, field_proto("seconds", 1, 3))
              message_field(w, 2, field_proto("nanos", 2, 5))
            }),
          )
        },
      ),
      file_proto("google/protobuf/any.proto", package_name="google.protobuf", body=w => {
        message_field(
          w,
          4,
          message_proto("Any", body=w => {
            message_field(w, 2, field_proto("type_url", 1, 9))
            message_field(w, 2, field_proto("value", 2, 12))
          }),
        )
      }),
      file_proto(
        "h.proto",
        package_name="h",
        dependencies=["google/protobuf/wrappers.proto"],
        body=w => {
          let int32_value = ".google.protobuf.Int32Value"
          message_field(
            w,
            4,
            message_proto("Holder", body=w => {
              message_field(
                w,
                2,
                field_proto("v", 1, 11, type_name=int32_value),
              )
              message_field(w, 2, repeated("vs", 2, int32_value))
              message_field(
                w,
                2,
                field_proto("t", 3, 11, type_name=".google.protobuf.Timestamp"),
              )
              message_field(w, 2, repeated("m", 4, ".h.Holder.MEntry"))
              message_field(
                w,
                3,
                message_proto("MEntry", body=w => {
                  message_field(w, 2, field_proto("key", 1, 9))
                  message_field(
                    w,
                    2,
                    field_proto("value", 2, 11, type_name=int32_value),
                  )
                  message_field(w, 7, nested(w => varint_field(w, 7, 1)))
                }),
              )
            }),
          )
        },
      ),
    ]),
  )
  let refused = (set : @protobuf.DescriptorSet, name : String, json : Json) => {
    guard set.find_message(name) is Some(message) else {
      abort("no message \{name}")
    }
    @hex.encode(set.encode_json(message, json)) catch {
      err => "error: \{err}"
    }
  }
  inspect(
    [
      refused(editions, "google.protobuf.Int32Value", 5),
      refused(editions, "h.Holder", { "v": 5 }),
      refused(editions, "h.Holder", { "vs": [5] }),
      refused(editions, "h.Holder", { "t": "1970-01-01T00:00:01Z" }),
      refused(editions, "h.Holder", { "m": { "a": 5 } }),
      refused(editions, "google.protobuf.Any", {
        "@type": "type.googleapis.com/h.Holder",
        "v": 5,
      }),
    ].join("\n"),
    content=(
      #|error: smock does not encode google.protobuf.Int32Value yet: it is a type of an editions file
      #|error: /v: smock does not encode google.protobuf.Int32Value yet: it is a type of an editions file
      #|error: /vs/0: smock does not encode google.protobuf.Int32Value yet: it is a type of an editions file
      #|error: /t: smock does not encode google.protobuf.Timestamp yet: it is a type of an editions file
      #|error: /m/a: smock does not encode google.protobuf.Int32Value yet: it is a type of an editions file
      #|error: /v: smock does not encode google.protobuf.Int32Value yet: it is a type of an editions file
    ),
  )
  // The same for a MessageSet named as a type with a form of its own: a
  // proto2 google.protobuf.Any with the option message_set_wire_format, in
  // a field of `Box { optional Any a = 1; }`, given an empty Any.
  let message_set = @protobuf.read_descriptor_set(
    set_of([
      file_proto(
        "google/protobuf/any.proto",
        package_name="google.protobuf",
        syntax="proto2",
        body=w => {
          message_field(
            w,
            4,
            message_proto("Any", body=w => {
              // MessageOptions (7): message_set_wire_format (1), true.
              message_field(w, 7, nested(w => varint_field(w, 1, 1)))
            }),
          )
          message_field(
            w,
            4,
            message_proto("Box", body=w => {
              message_field(
                w,
                2,
                field_proto("a", 1, 11, type_name=".google.protobuf.Any"),
              )
            }),
          )
        },
      ),
    ]),
  )
  inspect(
    refused(message_set, "google.protobuf.Box", { "a": {} }),
    content="error: /a: smock does not encode google.protobuf.Any: it is a MessageSet, whose extensions use another wire form",
  )
}

///|
test "a reply without a required field is not a message of its type, nested ones, list elements and map values included" {
  inspect(
    shipped("shipping.Order", "{\"note\": \"x\"}"),
    content="error: lacks the required field id of shipping.Order",
  )
  inspect(
    shipped("shipping.Order", "{\"id\": null}"),
    content="error: lacks the required field id of shipping.Order",
  )
  inspect(
    shipped("shipping.Parcel", "{\"order\": {}}"),
    content="error: /order: lacks the required field id of shipping.Order",
  )
  inspect(
    shipped("shipping.Parcel", "{\"orders\": [{\"id\": 1}, {}]}"),
    content="error: /orders/1: lacks the required field id of shipping.Order",
  )
  inspect(
    shipped("shipping.Parcel", "{\"by_id\": {\"2\": {\"note\": \"\"}}}"),
    content="error: /by_id/2: lacks the required field id of shipping.Order",
  )
}

///|
test "a number that a closed enum does not define is not a value of it, singular, in a list, as a map's value or in a oneof" {
  inspect(shipped("shipping.Parcel", "{\"state\": 1}"), content="0801")
  inspect(
    shipped("shipping.Parcel", "{\"state\": 9}"),
    content="error: /state: must be the name or the number of a value of shipping.State: the field state of shipping.Parcel has the type shipping.State",
  )
  inspect(
    shipped("shipping.Parcel", "{\"history\": [0, -1]}"),
    content="error: /history/1: must be the name or the number of a value of shipping.State: the elements of the field history of shipping.Parcel have the type shipping.State",
  )
  inspect(
    shipped("shipping.Parcel", "{\"states\": {\"a\": 3}}"),
    content="error: /states/a: must be the name or the number of a value of shipping.State: the values of the map field states of shipping.Parcel have the type shipping.State",
  )
  inspect(
    shipped("shipping.Parcel", "{\"carrierState\": 7}"),
    content="error: /carrierState: must be the name or the number of a value of shipping.State: the field carrier_state of shipping.Parcel has the type shipping.State",
  )
}

///|
test "a condition on a closed enum takes the names and numbers it defines, as smock prints them, and no other number, which a call's message never shows" {
  let texts = ["\"SHIPPED\"", "1", "0", "9", "-1", "\"9\""]
  inspect(
    texts
    .map(text => {
      "\{text} -> \{printed_form(shipping_set, "shipping.Parcel", "state", text)}"
    })
    .join("\n"),
    content=(
      #|"SHIPPED" -> "SHIPPED"
      #|1 -> "SHIPPED"
      #|0 -> "NEW"
      #|9 -> must be the name or the number of a value of shipping.State
      #|-1 -> must be the name or the number of a value of shipping.State
      #|"9" -> must be the name or the number of a value of shipping.State
    ),
  )
}
