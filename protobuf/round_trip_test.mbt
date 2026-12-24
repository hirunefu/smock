// The round trip of a message through the codec's public interface, as a
// property over messages drawn from the types of the committed fixtures and
// of `board_set`: a message given as ProtoJSON is encoded to protobuf's
// binary form, printed back as ProtoJSON, and encoded again.
//
// Each expected value is written here from the drawn message and its type,
// never read from the encoder or a printer:
//
// - the binary form, by the encoding guide
//   (https://protobuf.dev/programming-guides/encoding/) and by the list
//   "smock encodes the reply as protoc encodes it" of
//   docs/grpc/messages.md ("The reply");
// - the texts, by the table and the rules of docs/grpc/messages.md ("The
//   request message as JSON", "Well-known types", "JSON values" and "Any")
//   and, for canonical ProtoJSON, of the README ("Two forms of JSON").
//
// No case gives a Timestamp written in the year 0000, which `encode_json`
// refuses, as docs/grpc/messages.md says (`round_trip_days`). No case is
// filtered out.
//
// A float whose printed text reads back as the float next to it would fail
// the property. A `float` is "read as a 64-bit number, then rounded to the
// nearest 32-bit float" (docs/grpc/messages.md, "The reply", as the
// maintainer decided on 2026-12-24, the sixty-eighth round of #275's
// answers, point 18, #331), and the two roundings may give the next one:
// `7.038531e-26`, the text of the float whose bits are 0x15ae43fd, reads
// back as 0x15ae43fe. Only that float and its negative are so, as a run
// that printed every finite float and read its text back showed, and
// neither is drawn at the seed.

///|
/// The seed of the property that a message given as ProtoJSON, encoded,
/// printed and encoded again, gives the octets and the texts that the
/// guides say. The tests run with it on every push, in mutation runs and in
/// kill confirmations, so a failure reproduces. Each week,
/// `scripts/random-seeds.py` writes a random seed here in a working copy
/// and prints it (CONTRIBUTING.md, "Seeds").
const CODEC_ROUND_TRIP_SEED : UInt64 = 6805466198644370951

///|
/// The most messages around a message that is drawn with members of its own,
/// a Struct, a ListValue, a Value and an Any counting as messages. Each can
/// hold several, so this keeps a case small. `Drawing::deepened` then nests
/// some of the messages drawn as deep as `MOST_LEVELS`.
const MOST_NESTED : Int32 = 4

///|
/// The most levels that nest in a case's message:
/// docs/grpc/unmatched-and-refused-calls.md, "The decoder's limits":
/// "Messages may nest 100 deep."
const MOST_LEVELS : Int32 = 100

///|
/// The most zeros that most drawn integers are written with beyond their
/// digits, before them or after them, where an exponent takes them off
/// again. `Drawn::lengthened` then writes one integer of some cases with
/// `MOST_ZEROS`.
const FEW_ZEROS : Int32 = 6

///|
/// The most zeros that an integer of a case is written with after its
/// digits, where an exponent takes them off again. docs/grpc/messages.md,
/// "The reply": "An exponent or a fraction of zeros is fine", and a 64-bit
/// integer is read "exact at any size". A text this long takes some
/// milliseconds to read, so few cases hold one.
const MOST_ZEROS : Int32 = 1_000_000

///|
/// Which JSON text of a message is meant: the one that a case gives to
/// `encode_json`, the one that `decode_json` prints, or the one that
/// `decode_canonical_json` prints.
priv enum TextForm {
  Given
  Decoded
  Canonical
}

///|
/// How the digits of an integer end when it is given: as they are, with a
/// fraction of zeros, or with an exponent.
priv enum Ending {
  Digits
  Fraction
  Exponent
}

///|
/// How an integer is given: as a string or as a number, with `leading`
/// zeros before its digits, which only a string may have, and with an
/// ending written with `zeros` zeros. docs/grpc/messages.md, "The reply":
/// "`7` or `"7"`. An exponent or a fraction of zeros is fine, such as `1e3`
/// or `"100.0"`", and "`"007"` is 7".
priv struct Spelling {
  quoted : Bool
  leading : Int32
  ending : Ending
  zeros : Int32
}

///|
/// An integer given as a number in its digits alone.
let plain_spelling : Spelling = {
  quoted: false,
  leading: 0,
  ending: Digits,
  zeros: 0,
}

///|
/// A double or a float: the JSON it is given as, the texts it prints as in
/// each form, and its bits, a float's in the low 32.
priv struct DrawnReal {
  given : String
  decoded : String
  canonical : String
  bits : UInt64
}

///|
/// A value of a drawn message.
priv enum Drawn {
  /// An integer, by its 64 bits in two's complement.
  Integer(UInt64, Spelling)
  Real(DrawnReal)
  Boolean(Bool)
  /// A string, and the octets that the input holds in its place when they
  /// are not UTF-8: the string is then what they print as.
  Text(String, Bytes?)
  /// The octets of a bytes field, and how their base64 is given: bit 0 for
  /// the URL-safe alphabet, bit 1 for no padding.
  Octets(Bytes, Int32)
  /// An enum's number, and the JSON it is given as.
  Enumerated(Int32, String)
  /// A google.protobuf.NullValue, and the JSON it is given as.
  Nulled(String)
  Message(DrawnMessage)
  /// The message that an Any holds, in its field `value`. The Bool says
  /// that the Any is given with its `@type` last, and an Empty with
  /// `"value": {}`.
  Packed(DrawnMessage, Bool)
  List(Array[Drawn])
  /// A map's entries, in the order they are given.
  Entries(Array[(Drawn, Drawn)])
  /// `null`, which leaves the field unset.
  Unset
  /// A number that the field's closed enum does not define. ProtoJSON has
  /// no form for it, so only the input holds it.
  Undefined(Int32)
}

///|
/// A field of a drawn message with its value, given under the field's name
/// in the .proto file or under its JSON name.
priv struct DrawnMember {
  field : @protobuf.FieldDescriptor
  by_proto_name : Bool
  value : Drawn
}

///|
/// A drawn message: its members, in the order they are given. A Timestamp,
/// a Duration and a FieldMask have `texts`: the JSON they are given as, and
/// the one they print as.
priv struct DrawnMessage {
  type_ : @protobuf.MessageDescriptor
  members : Array[DrawnMember]
  texts : (String, String)?
}

///|
/// A record that the input holds beside the message's own, and that
/// printing drops: a field that the type does not declare, or, when
/// `number` is 0, a declared field sent with another wire type. It
/// goes into one of the input's messages, map entries included, as
/// `message` counts them, before the record that `at` counts. `field`
/// counts the declared fields, and `payload` the rows of
/// `extra_payloads`. Each count goes around past its end, so a smaller
/// message has a place for it too.
priv struct Extra {
  message : Int32
  at : Int32
  number : Int32
  field : Int32
  payload : Int32
}

///|
/// One case of the property: a message of a type of `set`; the keys by
/// which the input's records are sorted, none when they come as they are
/// encoded; and the extra records of the input.
priv struct Case {
  set : @protobuf.DescriptorSet
  message : DrawnMessage
  order : Array[Int32]
  extras : Array[Extra]
}

// The JSON texts.

///|
/// `text` as a JSON string. docs/grpc/messages.md, "The request message as
/// JSON": "In the text, a string, a member's name included, escapes `"` and
/// `\` as `\"` and `\\`, a backspace, form feed, line feed, carriage return
/// and tab as `\b`, `\f`, `\n`, `\r` and `\t`, and any other character
/// below U+0020 as `\u00` and two lower-case hex digits, such as `\u001f`.
/// Every other character, U+007F, U+2028, U+2029 and `/` included, is
/// written as itself in UTF-8."
fn guide_string(text : String) -> String {
  let out = StringBuilder()
  out.write_char('"')
  for c in text {
    match c {
      '"' => out.write_string("\\\"")
      '\\' => out.write_string("\\\\")
      '\u{8}' => out.write_string("\\b")
      '\u{c}' => out.write_string("\\f")
      '\n' => out.write_string("\\n")
      '\r' => out.write_string("\\r")
      '\t' => out.write_string("\\t")
      _ if c < ' ' => {
        out.write_string("\\u00")
        out.write_string(c.to_int().to_string(radix=16).pad_start(2, '0'))
      }
      _ => out.write_char(c)
    }
  }
  out.write_char('"')
  out.to_string()
}

///|
/// The digits of RFC 4648's Table 1, "The Base 64 Alphabet", and of its
/// Table 2, "The "URL and Filename safe" Base 64 Alphabet".
let rfc4648_alphabets : (String, String) = (
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_",
)

///|
/// `octets` in base64 (RFC 4648, section 4): each 24 bits as 4 digits, and
/// what is left filled with zero bits to whole digits, then with `=` to 4,
/// unless `padded` is false.
fn rfc4648(octets : Bytes, url_safe~ : Bool, padded~ : Bool) -> String {
  let digits = if url_safe { rfc4648_alphabets.1 } else { rfc4648_alphabets.0 }
  let out = StringBuilder()
  let mut written = 0
  let mut bits = 0
  let mut held = 0
  let digit = value => {
    out.write_char(digits[value].unsafe_to_char())
    written += 1
  }
  for octet in octets {
    bits = ((bits << 8) | octet.to_int()) & 0xFFFF
    held += 8
    while held >= 6 {
      held -= 6
      digit((bits >> held) & 63)
    }
  }
  if held > 0 {
    digit((bits << (6 - held)) & 63)
  }
  while padded && written % 4 != 0 {
    out.write_char('=')
    written += 1
  }
  out.to_string()
}

///|
/// Whether the integers of the type `type_` are signed.
fn is_signed(type_ : @protobuf.FieldType) -> Bool {
  type_ is (Int32 | Int64 | SInt32 | SInt64 | SFixed32 | SFixed64)
}

///|
/// Whether `type_` is a 64-bit integer type, which canonical ProtoJSON
/// writes as a string (README, "Two forms of JSON").
fn is_64_bit(type_ : @protobuf.FieldType) -> Bool {
  type_ is (Int64 | UInt64 | SInt64 | Fixed64 | SFixed64)
}

///|
/// The decimal digits of the integer of the type `type_` whose bits are
/// `bits`, after a `-` when it is negative.
fn decimal(type_ : @protobuf.FieldType, bits : UInt64) -> String {
  if is_signed(type_) {
    bits.reinterpret_as_int64().to_string()
  } else {
    bits.to_string()
  }
}

///|
/// The integer `decimal`, as this spelling writes it, without quotes.
fn Spelling::text(self : Spelling, decimal : String) -> String {
  let (sign, digits) = if decimal.has_prefix("-") {
    ("-", decimal[1:].to_owned())
  } else {
    ("", decimal)
  }
  let leading = "0".repeat(self.leading)
  let zeros = "0".repeat(self.zeros)
  match self.ending {
    Digits => "\{sign}\{leading}\{digits}"
    Fraction => "\{sign}\{leading}\{digits}.0\{zeros}"
    Exponent => {
      let kept = digits.trim_end(chars="0").to_owned()
      if self.zeros == 0 && kept != "" {
        // Such as 1e3 for 1000, and 7e0 for 7.
        "\{sign}\{leading}\{kept}e\{digits.length() - kept.length()}"
      } else {
        // Such as 7000e-3 for 7, and 0e-3 for 0, whose digits no digit may
        // follow in a JSON number.
        let zeros = if kept == "" { "" } else { zeros }
        "\{sign}\{leading}\{digits}\{zeros}e-\{self.zeros}"
      }
    }
  }
}

///|
/// The fields of messages of the type `type_` and the extensions that
/// extend it, in field-number order.
fn numbered(
  type_ : @protobuf.MessageDescriptor,
) -> Array[@protobuf.FieldDescriptor] {
  let fields = [..type_.fields.iter(), ..type_.extended_by().iter()]
  fields.sort_by((a, b) => a.number.compare(b.number))
  fields
}

///|
/// The field of `type_` numbered `number`.
fn numbered_field(
  type_ : @protobuf.MessageDescriptor,
  number : Int32,
) -> @protobuf.FieldDescriptor {
  for field in type_.fields {
    if field.number == number {
      return field
    }
  }
  abort("\{type_.full_name} has no field \{number}")
}

///|
/// The type of the message, group or map entry field `field`.
fn type_in(
  set : @protobuf.DescriptorSet,
  field : @protobuf.FieldDescriptor,
) -> @protobuf.MessageDescriptor {
  guard set.message_of(field) is Some(type_) else {
    abort("\{field.full_name} is no message field")
  }
  type_
}

///|
/// The type of the enum field `field`.
fn enum_in(
  set : @protobuf.DescriptorSet,
  field : @protobuf.FieldDescriptor,
) -> @protobuf.EnumDescriptor {
  guard set.enum_of(field) is Some(type_) else {
    abort("\{field.full_name} is no enum field")
  }
  type_
}

///|
/// Whether `field` is a map.
fn is_map(
  set : @protobuf.DescriptorSet,
  field : @protobuf.FieldDescriptor,
) -> Bool {
  field.label is Repeated &&
  field.type_ is Message &&
  type_in(set, field).map_entry
}

///|
/// Whether `field`, a field of a message of the type `type_` or an
/// extension of it, has presence. docs/grpc/messages.md, "The request
/// message as JSON": "A proto3 `optional` field, a member of a oneof, a
/// message field and every singular field of a proto2 message print only
/// when the message holds them, even at their default", and an extension
/// prints "only when the message holds it, a repeated one too"
/// ("Extensions").
fn has_presence(
  type_ : @protobuf.MessageDescriptor,
  field : @protobuf.FieldDescriptor,
) -> Bool {
  field.extendee != "" ||
  (
    !(field.label is Repeated) &&
    (
      type_.syntax is Proto2 ||
      field.oneof_index is Some(_) ||
      field.type_ is (Message | Group)
    )
  )
}

///|
/// What an enum's number prints as: "the name of its value, the first name
/// when aliases share the number, or the number of a value the enum does
/// not define, for an open enum" (docs/grpc/messages.md, "The request
/// message as JSON"), and `null` for a google.protobuf.NullValue.
fn enum_text(type_ : @protobuf.EnumDescriptor, number : Int32) -> String {
  if type_.full_name == "google.protobuf.NullValue" {
    return "null"
  }
  for value in type_.values {
    if value.number == number {
      return guide_string(value.name)
    }
  }
  number.to_string()
}

///|
/// Whether `type_` is a well-known type with a form of its own in ProtoJSON,
/// which every one that the sets hold has but Empty, an object of no fields.
/// A Timestamp, a Duration and a FieldMask are given with their `texts`, an
/// Any is an object, and a wrapper, a Struct, a ListValue and a Value print
/// as the one member that they are drawn with.
fn has_own_form(type_ : @protobuf.MessageDescriptor) -> Bool {
  type_.full_name.has_prefix("google.protobuf.") &&
  type_.full_name != "google.protobuf.Empty"
}

///|
/// How two keys of a map whose keys have the type `type_` compare:
/// "integer keys by their value, bool keys `false` then `true`, and string
/// keys by their text, in the order of Unicode code points"
/// (docs/grpc/messages.md, "The request message as JSON").
fn compare_drawn_keys(
  type_ : @protobuf.FieldType,
  a : Drawn,
  b : Drawn,
) -> Int32 {
  match (a, b) {
    (Integer(a, _), Integer(b, _)) =>
      if is_signed(type_) {
        a.reinterpret_as_int64().compare(b.reinterpret_as_int64())
      } else {
        a.compare(b)
      }
    (Boolean(a), Boolean(b)) => a.compare(b)
    (Text(a, _), Text(b, _)) => {
      let a = a.to_array()
      let b = b.to_array()
      for i, c in a {
        if i >= b.length() {
          return 1
        }
        if c != b[i] {
          return c.to_int().compare(b[i].to_int())
        }
      }
      a.length().compare(b.length())
    }
    _ => abort("no key of a map")
  }
}

///|
/// The entries of a map whose keys have the type `type_`, in key order.
fn in_key_order(
  type_ : @protobuf.FieldType,
  entries : Array[(Drawn, Drawn)],
) -> Array[(Drawn, Drawn)] {
  let sorted = entries.copy()
  sorted.sort_by((a, b) => compare_drawn_keys(type_, a.0, b.0))
  sorted
}

///|
/// The key of a map's member, as a JSON string.
fn key_text(
  type_ : @protobuf.FieldType,
  key : Drawn,
  form : TextForm,
) -> String {
  match key {
    Text(text, _) => guide_string(text)
    Boolean(value) => "\"\{value}\""
    Integer(bits, spelling) if form is Given =>
      "\"\{spelling.text(decimal(type_, bits))}\""
    Integer(bits, _) => "\"\{decimal(type_, bits)}\""
    _ => abort("no key of a map")
  }
}

///|
/// Whether the value holds nothing that a repeated field prints: no
/// element, or numbers alone that a closed enum does not define: "a repeated
/// field leaves the number out, a map leaves the entry out"
/// (docs/grpc/messages.md, "proto2 types").
fn Drawn::holds_nothing(self : Drawn) -> Bool {
  match self {
    List(values) => values.iter().all(value => value is Undefined(_))
    Entries(entries) => entries.iter().all(pair => pair.1 is Undefined(_))
    _ => false
  }
}

///|
/// Whether the value is its type's default: `0`, `false`, `""`, no octet,
/// or an enum's value numbered 0. Negative zero is none (README, "Two forms
/// of JSON").
fn Drawn::is_default(self : Drawn) -> Bool {
  match self {
    Integer(bits, _) => bits == 0
    Real(real) => real.bits == 0
    Boolean(value) => !value
    Text(text, _) => text == ""
    Octets(octets, _) => octets.length() == 0
    Enumerated(number, _) => number == 0
    Nulled(_) => true
    _ => false
  }
}

///|
/// Writes the JSON text of the value, a value of `field` or one of its
/// elements, in the form `form`.
fn Drawn::write(
  self : Drawn,
  out : StringBuilder,
  set : @protobuf.DescriptorSet,
  field : @protobuf.FieldDescriptor,
  form : TextForm,
) -> Unit {
  match self {
    Integer(bits, spelling) => {
      let digits = decimal(field.type_, bits)
      let (text, quoted) = match form {
        Given => (spelling.text(digits), spelling.quoted)
        Decoded => (digits, false)
        Canonical => (digits, is_64_bit(field.type_))
      }
      out.write_string(if quoted { "\"\{text}\"" } else { text })
    }
    Real(real) =>
      out.write_string(
        match form {
          Given => real.given
          Decoded => real.decoded
          Canonical => real.canonical
        },
      )
    Boolean(value) => out.write_string(value.to_string())
    Text(text, _) => out.write_string(guide_string(text))
    Octets(octets, how) => {
      let text = if form is Given {
        rfc4648(octets, url_safe=(how & 1) != 0, padded=(how & 2) == 0)
      } else {
        rfc4648(octets, url_safe=false, padded=true)
      }
      out.write_string("\"\{text}\"")
    }
    Enumerated(number, given) =>
      out.write_string(
        if form is Given {
          given
        } else {
          enum_text(enum_in(set, field), number)
        },
      )
    Nulled(given) =>
      out.write_string(if form is Given { given } else { "null" })
    Message(message) => message.write(out, set, form)
    List(values) => {
      out.write_char('[')
      let mut first = true
      for value in values {
        if value is Undefined(_) {
          continue
        }
        if !first {
          out.write_char(',')
        }
        first = false
        value.write(out, set, field, form)
      }
      out.write_char(']')
    }
    Entries(entries) => {
      let entry_type = type_in(set, field)
      let key_type = numbered_field(entry_type, 1).type_
      let value_field = numbered_field(entry_type, 2)
      let entries = if form is Given {
        entries
      } else {
        in_key_order(key_type, entries)
      }
      out.write_char('{')
      let mut first = true
      for pair in entries {
        let (key, value) = pair
        if value is Undefined(_) {
          continue
        }
        if !first {
          out.write_char(',')
        }
        first = false
        out.write_string(key_text(key_type, key, form))
        out.write_char(':')
        value.write(out, set, value_field, form)
      }
      out.write_char('}')
    }
    Unset => out.write_string("null")
    Packed(_) | Undefined(_) => abort("a value with no text of its own")
  }
}

///|
/// Writes the JSON text of the message in the form `form`.
fn DrawnMessage::write(
  self : DrawnMessage,
  out : StringBuilder,
  set : @protobuf.DescriptorSet,
  form : TextForm,
) -> Unit {
  if self.texts is Some((given, printed)) {
    out.write_string(if form is Given { given } else { printed })
  } else if self.type_.full_name == "google.protobuf.Any" {
    out.write_char('{')
    self.write_any(out, set, form)
    out.write_char('}')
  } else if has_own_form(self.type_) {
    let item = self.members[0]
    item.value.write(out, set, item.field, form)
  } else {
    out.write_char('{')
    self.write_members(out, set, form, first=true) |> ignore
    out.write_char('}')
  }
}

///|
/// Writes what an Any's object holds. It "prints as an object of the URL as
/// `"@type"`, then the message it holds: its fields, as any message prints,
/// or, for a well-known type with a form of its own, that form as
/// `"value"`. An Any that holds an Empty prints `"@type"` alone, and an
/// empty Any prints `{}`". Given, "an Empty may also be given `"value": {}`"
/// (docs/grpc/messages.md, "Any").
fn DrawnMessage::write_any(
  self : DrawnMessage,
  out : StringBuilder,
  set : @protobuf.DescriptorSet,
  form : TextForm,
) -> Unit {
  guard self.members
    is [{ value: Text(url, _), .. }, { value: Packed(held, last), .. }] else {
    return
  }
  let url = "\"@type\":\{guide_string(url)}"
  let last = form is Given && last
  if !last {
    out.write_string(url)
  }
  let wrote = if has_own_form(held.type_) ||
    (last && held.type_.full_name == "google.protobuf.Empty") {
    out.write_string(if last { "\"value\":" } else { ",\"value\":" })
    held.write(out, set, form)
    true
  } else {
    held.write_members(out, set, form, first=last)
  }
  if last {
    if wrote {
      out.write_char(',')
    }
    out.write_string(url)
  }
}

///|
/// The last value that the message holds for the field numbered `number`,
/// if it holds one that prints.
fn DrawnMessage::held(self : DrawnMessage, number : Int32) -> Drawn? {
  let mut held = None
  for item in self.members {
    if item.field.number == number &&
      !(item.value is (Unset | Undefined(_))) &&
      !item.value.holds_nothing() {
      held = Some(item.value)
    }
  }
  held
}

///|
/// Writes the members of the message's object, after a comma each but the
/// first when `first` says that none comes before, and returns whether it
/// wrote any. Those given are written as they were drawn. Those printed
/// come "in field-number order, each under its JSON name", an extension
/// "under its full name in brackets"; in the decoded form a field without
/// presence "prints even when the message leaves it out. It prints at its
/// default" (docs/grpc/messages.md, "The request message as JSON" and
/// "Extensions"), and in canonical ProtoJSON it "is left out at its
/// default, even when the message holds it, and so is a repeated field or a
/// map that holds no element" (README, "Two forms of JSON").
fn DrawnMessage::write_members(
  self : DrawnMessage,
  out : StringBuilder,
  set : @protobuf.DescriptorSet,
  form : TextForm,
  first~ : Bool,
) -> Bool {
  let mut first = first
  let mut wrote = false
  let write_key = (field : @protobuf.FieldDescriptor, by_proto_name) => {
    if !first {
      out.write_char(',')
    }
    first = false
    wrote = true
    let key = if field.extendee != "" {
      "[\{field.full_name}]"
    } else if by_proto_name {
      field.name
    } else {
      field.json_name
    }
    out.write_string(guide_string(key))
    out.write_char(':')
  }
  if form is Given {
    for item in self.members {
      if item.value is Undefined(_) {
        continue
      }
      write_key(item.field, item.by_proto_name)
      item.value.write(out, set, item.field, form)
    }
    return wrote
  }
  for field in numbered(self.type_) {
    let presence = has_presence(self.type_, field)
    match self.held(field.number) {
      Some(value) =>
        if !(form is Canonical && !presence && value.is_default()) {
          write_key(field, false)
          value.write(out, set, field, form)
        }
      None =>
        if form is Decoded && !presence {
          write_key(field, false)
          out.write_string(default_text(set, field))
        }
    }
  }
  wrote
}

///|
/// What `field`, a field without presence, prints as when the message
/// leaves it out: "`0`, `false`, `""`, or an enum's value numbered 0. A
/// repeated field prints `[]` and a map `{}`" (docs/grpc/messages.md, "The
/// request message as JSON").
fn default_text(
  set : @protobuf.DescriptorSet,
  field : @protobuf.FieldDescriptor,
) -> String {
  if is_map(set, field) {
    return "{}"
  }
  if field.label is Repeated {
    return "[]"
  }
  match field.type_ {
    String | Bytes => "\"\""
    Bool => "false"
    Enum => enum_text(enum_in(set, field), 0)
    _ => "0"
  }
}

///|
/// The message's JSON text in the form `form`.
fn DrawnMessage::text(
  self : DrawnMessage,
  set : @protobuf.DescriptorSet,
  form : TextForm,
) -> String {
  let out = StringBuilder()
  self.write(out, set, form)
  out.to_string()
}

// The binary form.

///|
/// Writes `value` as a varint: 7 bits an octet, the lowest first, each but
/// the last with its highest bit set (the encoding guide, "Base 128
/// Varints").
fn put_varint(out : @buffer.Buffer, value : UInt64) -> Unit {
  let mut rest = value
  while rest >= 0x80 {
    out.write_byte(((rest & 0x7F) | 0x80).to_byte())
    rest = rest >> 7
  }
  out.write_byte(rest.to_byte())
}

///|
/// Writes a record's tag: "(field_number << 3) | wire_type" (the encoding
/// guide, "Message Structure").
fn put_tag(out : @buffer.Buffer, number : Int32, wire_type : Int32) -> Unit {
  put_varint(
    out,
    ((number.reinterpret_as_uint() << 3) | wire_type.reinterpret_as_uint()).to_uint64(),
  )
}

///|
/// Writes `octets` after their length ("Length-Delimited Records").
fn put_octets(out : @buffer.Buffer, octets : BytesView) -> Unit {
  put_varint(out, octets.length().to_uint64())
  out.write_bytes(octets)
}

///|
/// The ID of the wire type that the encoding guide's table ("Message
/// Structure") gives for the type `type_`: 0 VARINT, 1 I64, 2 LEN, 3
/// SGROUP and 5 I32.
fn wire_id(type_ : @protobuf.FieldType) -> Int32 {
  match type_ {
    Fixed64 | SFixed64 | Double => 1
    String | Bytes | Message => 2
    Group => 3
    Fixed32 | SFixed32 | Float => 5
    Int32 | Int64 | UInt32 | UInt64 | SInt32 | SInt64 | Bool | Enum => 0
  }
}

///|
/// Whether a repeated field of the type `type_` may be packed: "Only
/// repeated fields of primitive numeric types can be declared "packed".
/// These are types that would normally use the VARINT, I32, or I64 wire
/// types" (the encoding guide, "Repeated Elements").
fn is_packable(type_ : @protobuf.FieldType) -> Bool {
  wire_id(type_) is (0 | 1 | 5)
}

///|
/// The payloads of extra records, by the ID of their wire type: varints of
/// one, two and ten octets; 8 and 4 octets; lengths of none, one and two
/// octets, of which the last would be a record; and groups, without their
/// end tags, empty, with a record, and with a group in them.
let extra_payloads : Array[(Int32, Bytes)] = [
  (0, b"\x00"),
  (0, b"\x96\x01"),
  (0, b"\xff\xff\xff\xff\xff\xff\xff\xff\xff\x01"),
  (1, b"\x01\x02\x03\x04\x05\x06\x07\x08"),
  (2, b"\x00"),
  (2, b"\x01x"),
  (2, b"\x02\x08\x01"),
  (3, b""),
  (3, b"\x08\x05"),
  (3, b"\x0b\x10\x07\x0c"),
  (5, b"\x01\x02\x03\x04"),
]

///|
/// The numbers of undeclared fields: one between the declared fields of
/// replies.Everything, two in the extension range of shop.Order that no
/// extension of the set has, one past the declared fields of every type,
/// and 2^29 - 1, the largest that a field may have.
let extra_numbers : Array[Int32] = [36, 150, 199, 1000, 536_870_911]

///|
/// A record of a message: its field's number; whether it is a value of a
/// list, whose records keep their order; and its octets, tag included.
priv struct SentRecord {
  number : Int32
  in_list : Bool
  octets : Bytes
}

///|
/// Writes a drawn message in the binary form: as `encode_json` writes it,
/// or, when `as_input` says so, as the case's input holds it, with its
/// records in the order drawn, with what only the input holds, and with the
/// extra records.
priv struct Sending {
  set : @protobuf.DescriptorSet
  as_input : Bool
  /// Whether a negative zero keeps its sign.
  signed_zeros : Bool
  order : Array[Int32]
  extras : Array[Extra]
  /// How many messages, map entries included, the input holds.
  total : Int32
  /// How many of the keys of `order` are used.
  mut keys : Int32
  /// How many messages are written.
  mut messages : Int32
}

///|
/// The next key of the order drawn, 0 when there is none.
fn Sending::key(self : Sending) -> Int32 {
  if self.order.is_empty() {
    return 0
  }
  let key = self.order[self.keys % self.order.length()]
  self.keys += 1
  key
}

///|
/// The value as it is written: negative zero as 0 when it loses its sign.
fn Sending::kept(self : Sending, value : Drawn) -> Drawn {
  match value {
    Real(real) if !self.signed_zeros && real.canonical == "-0" =>
      Real({ ..real, bits: 0, })
    _ => value
  }
}

///|
/// The octets of the message, without a length.
fn Sending::message(self : Sending, message : DrawnMessage) -> Bytes {
  let records = []
  for field in numbered(message.type_) {
    for item in message.members {
      if item.field.number == field.number {
        self.field(records, message.type_, field, self.kept(item.value))
      }
    }
  }
  self.assembled(message.type_, records)
}

///|
/// Adds to `records` those of `value`, the value of `field` in a message of
/// the type `type_`. docs/grpc/messages.md, "The reply": "A field without
/// presence is left out at its default. A message field, a member of a
/// oneof, a proto3 `optional` field and every singular field of a proto2
/// message are written whenever they are set." An input with an order drawn
/// may hold the default of a field without presence all the same, which
/// the texts do not show.
fn Sending::field(
  self : Sending,
  records : Array[SentRecord],
  type_ : @protobuf.MessageDescriptor,
  field : @protobuf.FieldDescriptor,
  value : Drawn,
) -> Unit {
  match value {
    Unset => ()
    Undefined(_) if !self.as_input => ()
    List(values) => self.list(records, field, values)
    Entries(entries) => self.entries(records, field, entries)
    Packed(held, _) => {
      let octets = self.message(held)
      if octets.length() > 0 || self.key() % 2 == 1 {
        records.push(self.record(field, Octets(octets, 0), in_list=false))
      }
    }
    _ =>
      if has_presence(type_, field) ||
        !value.is_default() ||
        self.key() % 2 == 1 {
        records.push(self.record(field, value, in_list=false))
      }
  }
}

///|
/// Adds to `records` those of `values`, the elements of the repeated field
/// `field`. docs/grpc/messages.md, "The reply": "Repeated scalars of a
/// proto3 message are packed, unless the field says `packed = false`. Those
/// of a proto2 message are packed only when the field says `packed = true`."
/// An input with an order drawn may hold them the other way, or in two
/// packed records: "A repeated number, bool or enum may come packed or not,
/// and the records of a packed field are joined" ("The request message as
/// JSON").
fn Sending::list(
  self : Sending,
  records : Array[SentRecord],
  field : @protobuf.FieldDescriptor,
  values : Array[Drawn],
) -> Unit {
  let values = values
    .iter()
    .filter(value => self.as_input || !(value is Undefined(_)))
    .map(value => self.kept(value))
    .collect()
  if values.is_empty() {
    return
  }
  let packed = field.packed is Some(true) ||
    (field.packed is None && field.syntax is Proto3)
  let how = if is_packable(field.type_) { self.key() % 3 } else { 0 }
  let packed = is_packable(field.type_) &&
    (match how {
      0 => packed
      1 => !packed
      _ => true
    })
  if !packed {
    for value in values {
      records.push(self.record(field, value, in_list=true))
    }
    return
  }
  let cut = if how == 2 { (values.length() + 1) / 2 } else { values.length() }
  for part in [values[:cut], values[cut:]] {
    if part.length() > 0 {
      let payload = @buffer.Buffer()
      for value in part {
        self.payload(payload, field, value)
      }
      let out = @buffer.Buffer()
      put_tag(out, field.number, 2)
      put_octets(out, payload.to_bytes())
      records.push({
        number: field.number,
        in_list: true,
        octets: out.to_bytes(),
      })
    }
  }
}

///|
/// Adds to `records` those of `entries`, the entries of the map `field`:
/// each a message of a key, field 1, and a value, field 2 (the encoding
/// guide, "Maps"). "Map entries are sorted by key, each with its key and
/// its value" (docs/grpc/messages.md, "The reply"), at their defaults too.
fn Sending::entries(
  self : Sending,
  records : Array[SentRecord],
  field : @protobuf.FieldDescriptor,
  entries : Array[(Drawn, Drawn)],
) -> Unit {
  let entry_type = type_in(self.set, field)
  let key_field = numbered_field(entry_type, 1)
  let value_field = numbered_field(entry_type, 2)
  for pair in in_key_order(key_field.type_, entries) {
    let (key, value) = pair
    if value is Undefined(_) && !self.as_input {
      continue
    }
    let entry = self.assembled(entry_type, [
      self.record(key_field, key, in_list=false),
      self.record(value_field, self.kept(value), in_list=false),
    ])
    let out = @buffer.Buffer()
    put_tag(out, field.number, 2)
    put_octets(out, entry)
    records.push({
      number: field.number,
      in_list: false,
      octets: out.to_bytes(),
    })
  }
}

///|
/// The record of `value`, one value of `field`.
fn Sending::record(
  self : Sending,
  field : @protobuf.FieldDescriptor,
  value : Drawn,
  in_list~ : Bool,
) -> SentRecord {
  let out = @buffer.Buffer()
  put_tag(out, field.number, wire_id(field.type_))
  self.payload(out, field, value)
  { number: field.number, in_list, octets: out.to_bytes(), }
}

///|
/// Writes what comes after the tag of `value`, one value of `field`, or one
/// element of a packed record. The encoding guide: "The intN types encode
/// negative numbers as two's complement", in ten octets, and "Bools and
/// enums are both encoded as if they were int32s"; for a sintN, "Positive
/// integers p are encoded as 2 * p (the even numbers), while negative
/// integers n are encoded as 2 * |n| - 1 (the odd numbers)" ("More Integer
/// Types"); I64 and I32 hold 8 and 4 octets, little-endian ("Condensed
/// Reference Card"); a submessage is encoded "exactly the same way as
/// strings are encoded" ("Submessages"); and an EGROUP tag of the field's
/// number ends a group ("Groups").
fn Sending::payload(
  self : Sending,
  out : @buffer.Buffer,
  field : @protobuf.FieldDescriptor,
  value : Drawn,
) -> Unit {
  match value {
    Integer(bits, _) | Real({ bits, .. }) =>
      match field.type_ {
        Fixed64 | SFixed64 | Double => out.write_uint64_le(bits)
        Fixed32 | SFixed32 | Float => out.write_uint_le(bits.to_uint())
        SInt32 | SInt64 => {
          let n = bits.reinterpret_as_int64()
          let encoded = if n >= 0 { 2L * n } else { -2L * n - 1 }
          put_varint(out, encoded.reinterpret_as_uint64())
        }
        _ => put_varint(out, bits)
      }
    Boolean(value) => out.write_byte(if value { b'\x01' } else { b'\x00' })
    Text(_, Some(octets)) if self.as_input => put_octets(out, octets)
    Text(text, _) => put_octets(out, @utf8.encode(text))
    Octets(octets, _) => put_octets(out, octets)
    Enumerated(number, _) | Undefined(number) =>
      put_varint(out, number.to_int64().reinterpret_as_uint64())
    Nulled(_) => out.write_byte(b'\x00')
    Message(message) if field.type_ is Group => {
      out.write_bytes(self.message(message))
      put_tag(out, field.number, 4)
    }
    Message(message) => put_octets(out, self.message(message))
    Packed(_) | List(_) | Entries(_) | Unset => abort("not one value")
  }
}

///|
/// The octets of a message of the type `type_`, a map entry included, whose
/// records are `records`, in field-number order, with the extra records
/// that go into it. An input with an order drawn holds them sorted by its
/// keys, but for a list's, which take the places that its records are
/// sorted to in their own order: "only the order of records for the same
/// field with respect to each other is preserved" (the encoding guide,
/// "Repeated Elements"), and "Protobuf parsers must be able to parse fields
/// in any order" ("Field Order"). A map's entries, each with a key of its
/// own, go anywhere: "Neither depends on the order in which a client
/// encodes them" (docs/grpc/messages.md, "The request message as JSON").
fn Sending::assembled(
  self : Sending,
  type_ : @protobuf.MessageDescriptor,
  records : Array[SentRecord],
) -> Bytes {
  let index = self.messages
  self.messages += 1
  let out = @buffer.Buffer()
  if !self.as_input {
    for record in records {
      out.write_bytes(record.octets)
    }
    return out.to_bytes()
  }
  let records = records.copy()
  for extra in self.extras {
    if self.total > 0 && extra.message % self.total == index {
      records.insert(extra.at % (records.length() + 1), extra.record(type_))
    }
  }
  if self.order.is_empty() {
    for record in records {
      out.write_bytes(record.octets)
    }
    return out.to_bytes()
  }
  let sorted = records.mapi((i, record) => (self.key(), i, record))
  sorted.sort_by((a, b) => {
    if a.0 != b.0 {
      a.0.compare(b.0)
    } else {
      a.1.compare(b.1)
    }
  })
  // The records of each list, in their order, not yet written.
  let waiting = records.filter(record => record.in_list)
  for place in sorted {
    let record = place.2
    if record.in_list {
      guard waiting.search_by(other => other.number == record.number)
        is Some(next) else {
        abort("a list has as many places as records")
      }
      out.write_bytes(waiting.remove(next).octets)
    } else {
      out.write_bytes(record.octets)
    }
  }
  out.to_bytes()
}

///|
/// The extra record in a message of the type `type_`. A declared field is
/// sent with the first payload, from the one drawn on, whose wire type it
/// does not take: its type's, and LEN for a list that may be packed.
fn Extra::record(
  self : Extra,
  type_ : @protobuf.MessageDescriptor,
) -> SentRecord {
  let fields = numbered(type_)
  let declared = if self.number == 0 && !fields.is_empty() {
    Some(fields[self.field % fields.length()])
  } else {
    None
  }
  let number = match declared {
    Some(field) => field.number
    // An Empty declares no field, so its field 1 is an unknown one.
    None if self.number == 0 => 1
    None => self.number
  }
  for i in 0..<extra_payloads.length() {
    let (wire_type, payload) = extra_payloads[(self.payload + i) %
      extra_payloads.length()]
    if declared is Some(field) &&
      (
        wire_type == wire_id(field.type_) ||
        (wire_type == 2 && field.label is Repeated && is_packable(field.type_))
      ) {
      continue
    }
    let out = @buffer.Buffer()
    put_tag(out, number, wire_type)
    out.write_bytes(payload)
    if wire_type == 3 {
      put_tag(out, number, 4)
    }
    return { number, in_list: false, octets: out.to_bytes(), }
  }
  abort("a field takes two wire types at most")
}

///|
/// The message in the binary form, as `encode_json` writes it: fields in
/// field-number order, extensions among them.
fn Case::encoded(self : Case, signed_zeros~ : Bool) -> Bytes {
  let sending = {
    set: self.set,
    as_input: false,
    signed_zeros,
    order: [],
    extras: [],
    total: 0,
    keys: 0,
    messages: 0,
  }
  sending.message(self.message)
}

///|
/// The input that is decoded: the message with its records in the order
/// drawn, and with what printing drops.
fn Case::input(self : Case) -> Bytes {
  let sending = (total : Int32) => {
    set: self.set,
    as_input: true,
    signed_zeros: true,
    order: self.order,
    extras: self.extras,
    total,
    keys: 0,
    messages: 0,
  }
  let first = sending(0)
  let octets = first.message(self.message)
  if self.extras.is_empty() {
    octets
  } else {
    sending(first.messages).message(self.message)
  }
}

// The property.

///|
/// One of the property's comparisons: what is compared, the octets
/// expected, and those the codec gave, or its error. `text` says that they
/// are JSON text.
priv struct Step {
  name : String
  text : Bool
  expected : Bytes
  got : Result[Bytes, String]
}

///|
/// What becomes of the case's message on its round trip.
///
/// 1. `encode_json` of the JSON given is the message in the binary form.
/// 2. `decode_json` of the input is the message's text in the decoded form:
///    "Each message gives one text" (docs/grpc/messages.md, "The request
///    message as JSON"), and "A message gives one text, whatever order its
///    records come in" (`decode_json`'s doc comment). What the guide says
///    is dropped is in the input and not in the text: "Fields the type does
///    not have, such as those a newer client sends, are skipped"; "A number
///    in an extension range that no extension of the set has is an unknown
///    field, and is skipped"; "Unknown fields, and fields sent with another
///    wire type than their type's, are skipped" (the doc comment); a number
///    that a closed enum does not define "never prints"; and a proto2
///    string that is not UTF-8 "prints with U+FFFD for each bad sequence".
/// 3. `decode_canonical_json` of the input is its text in canonical
///    ProtoJSON.
/// 4. `encode_json` of the text that step 2 printed is the message in the
///    binary form again, but with 0 for a negative zero: "The decoded form
///    prints `0`" (README, "Two forms of JSON").
/// 5. `encode_json` of the text that step 3 printed is the message in the
///    binary form again.
fn Case::steps(self : Case) -> Array[Step] {
  let { set, message, .. } = self
  let encoded = self.encoded(signed_zeros=true)
  let input = self.input()
  let encode = (text : Result[Bytes, String]) => {
    match text {
      Ok(text) =>
        try
          set.encode_json(message.type_, @json.parse(@utf8.decode(text)))
        catch {
          error => Err("\{error}")
        } noraise {
          octets => Ok(octets)
        }
      Err(_) => Err("nothing to encode")
    }
  }
  let decode = (canonical : Bool) => {
    try {
      if canonical {
        @protobuf.decode_canonical_json(
          set,
          message.type_,
          input,
          limit=no_limit,
        )
      } else {
        @protobuf.decode_json(set, message.type_, input, limit=no_limit)
      }
    } catch {
      error => Err("\{error}")
    } noraise {
      text => Ok(text)
    }
  }
  let decoded = decode(false)
  let canonical = decode(true)
  [
    {
      name: "encode_json of the JSON given",
      text: false,
      expected: encoded,
      got: encode(Ok(@utf8.encode(message.text(set, Given)))),
    },
    {
      name: "decode_json of the input",
      text: true,
      expected: @utf8.encode(message.text(set, Decoded)),
      got: decoded,
    },
    {
      name: "decode_canonical_json of the input",
      text: true,
      expected: @utf8.encode(message.text(set, Canonical)),
      got: canonical,
    },
    {
      name: "encode_json of the text of decode_json",
      text: false,
      expected: self.encoded(signed_zeros=false),
      got: encode(decoded),
    },
    {
      name: "encode_json of the text of decode_canonical_json",
      text: false,
      expected: encoded,
      got: encode(canonical),
    },
  ]
}

///|
/// The property: each step of the round trip gives what is expected.
fn Case::holds(self : Case) -> Bool {
  self
  .steps()
  .iter()
  .all(step => step.got is Ok(octets) && octets == step.expected)
}

///|
/// `text` with each character outside printable ASCII as `\u{...}`, so that
/// a failure shows every character on one line.
fn in_ascii(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    if c >= ' ' && c <= '~' {
      out.write_char(c)
    } else {
      out.write_string("\\u{\{c.to_int().to_string(radix=16)}}")
    }
  }
  out.to_string()
}

///|
/// The steps of a failing case: its input, then each step, and for one that
/// fails what is expected and what the codec gave.
fn Case::describe(self : Case) -> String {
  let lines = ["input \{@hex.encode(self.input())}"]
  for step in self.steps() {
    let show = (octets : Bytes) => {
      if step.text {
        in_ascii(@utf8.decode_lossy(octets))
      } else {
        @hex.encode(octets)
      }
    }
    if step.got is Ok(octets) && octets == step.expected {
      lines.push("\{step.name}: as expected")
    } else {
      let got = match step.got {
        Ok(octets) => show(octets)
        Err(error) => "error: \{in_ascii(error)}"
      }
      lines.push("\{step.name}: expected \{show(step.expected)}, got \{got}")
    }
  }
  lines.join("\n")
}

///|
/// A case as a failure shows it, on one line: the type, the JSON given, with
/// `MOST_ZEROS` zeros told and not written, the keys of the order and the
/// extra records.
impl @debug.Debug for Case with fn to_repr(self) {
  let extras = self.extras.map(extra => {
    "(message \{extra.message}, at \{extra.at}, number \{extra.number}, field \{extra.field}, payload \{extra.payload})"
  })
  let given = in_ascii(self.message.text(self.set, Given)).replace_all(
    old="0".repeat(MOST_ZEROS),
    new="<\{MOST_ZEROS} zeros>",
  )
  @debug.Repr::literal(
    "\{self.message.type_.full_name} \{given}, order \{@debug.to_string(self.order)}, extras [\{extras.join(", ")}]",
  )
}

// The cases.

///|
/// The sets that the cases are drawn from, those of the fixtures and then
/// `board_set`, read once, the first time a case is drawn.
let round_trip_sets : Array[@protobuf.DescriptorSet] = []

///|
/// The set numbered `index` among those of the cases.
fn round_trip_set(index : Int32) -> @protobuf.DescriptorSet {
  if round_trip_sets.is_empty() {
    for
      hex in [
        replies_set, collections_set, scalars_set, shipping_set, extensions_set,
        limits_set, wellknown_set, dynamic_set, details_set,
      ] {
      round_trip_sets.push(hex_set(hex))
    }
    round_trip_sets.push(board_set())
  }
  round_trip_sets[index]
}

///|
/// The types of the messages drawn, by the index of the set of each, one
/// drawn as often as it is named. Every scalar type is in
/// replies.Everything and scalars.Every. Maps keyed by strings, bools and
/// integers are in replies.Everything and collections.Maps, and by sint64,
/// fixed32 and sfixed32 in keys.Board and keys.Codes; sfixed64 is left to
/// the conformance suite, whose sets alone have such a map. The types of
/// shipping, shop, limits and keys are proto2's. Left out are the types
/// that reach an editions file or a MessageSet, which `encode_json`
/// refuses.
let round_trip_roots : Array[(Int32, String)] = [
  (0, "replies.Everything"),
  (0, "replies.Everything"),
  (0, "replies.Everything"),
  (0, "replies.Everything"),
  (0, "replies.Everything"),
  (0, "replies.Everything"),
  (0, "replies.User"),
  (1, "collections.Tagged"),
  (1, "collections.Lists"),
  (1, "collections.Maps"),
  (1, "collections.Maps"),
  (1, "collections.Choice"),
  (2, "scalars.Every"),
  (2, "scalars.Every"),
  (2, "scalars.Order"),
  (2, "scalars.Order"),
  (2, "scalars.Order"),
  (2, "scalars.Parcel"),
  (2, "scalars.Node"),
  (2, "scalars.Memo"),
  (3, "shipping.Order"),
  (3, "shipping.Parcel"),
  (3, "shipping.Itinerary"),
  (3, "shipping.Stamped"),
  (4, "shop.Order"),
  (4, "shop.Order"),
  (4, "shop.Itinerary"),
  (5, "limits.Burrow"),
  (6, "wellknown.Known"),
  (6, "wellknown.Known"),
  (6, "wellknown.Known"),
  (6, "wellknown.Lease"),
  (6, "google.protobuf.Timestamp"),
  (6, "google.protobuf.Duration"),
  (6, "google.protobuf.FieldMask"),
  (6, "google.protobuf.FloatValue"),
  (6, "google.protobuf.Empty"),
  (7, "dynamic.Document"),
  (7, "dynamic.Document"),
  (7, "dynamic.Document"),
  (7, "google.protobuf.Any"),
  (7, "google.protobuf.Struct"),
  (7, "google.protobuf.Value"),
  (7, "google.protobuf.ListValue"),
  (8, "google.rpc.BadRequest"),
  (8, "google.rpc.ErrorInfo"),
  (9, "keys.Board"),
  (9, "keys.Codes"),
]

///|
/// The well-known types, for half of the cases whose input holds unknown
/// fields, or fields with another wire type: their forms are read apart
/// from the fields of other messages.
let well_known_roots : Array[(Int32, String)] = [
  (6, "google.protobuf.Timestamp"),
  (6, "google.protobuf.Duration"),
  (6, "google.protobuf.FieldMask"),
  (6, "google.protobuf.Int32Value"),
  (7, "google.protobuf.Any"),
  (7, "google.protobuf.Any"),
  (7, "google.protobuf.Struct"),
  (7, "google.protobuf.Value"),
  (7, "google.protobuf.ListValue"),
]

///|
/// The types with a singular proto2 string, for the cases whose input holds
/// one that is not UTF-8.
let proto2_text_roots : Array[(Int32, String)] = [
  (3, "shipping.Parcel"),
  (3, "shipping.Parcel"),
  (3, "shipping.Order"),
  (4, "shop.Order"),
  (4, "shop.Itinerary"),
  (5, "limits.Burrow"),
]

///|
/// The pieces that strings are drawn from: words; the characters that the
/// guide's paragraph on escapes names; and the first and the last character
/// of each length in UTF-8, but for the surrogates (the Unicode Standard
/// 16.0, section 3.9.3, Table 3-7).
let text_pieces : Array[String] = [
  "a", "b", "Kyoto", "$", "[shop.priority]", "@type", "\"", "\\", "/", "\u{8}", "\u{c}",
  "\n", "\r", "\t", "\u{0}", "\u{1f}", " ", "\u{7f}", "\u{80}", "\u{7ff}", "\u{800}",
  "\u{2028}", "\u{2029}", "\u{d7ff}", "\u{e000}", "\u{ffff}", "\u{10000}", "\u{10ffff}",
]

///|
/// Octets that are not UTF-8, and what a proto2 string of them prints as,
/// "with U+FFFD for each bad sequence, as smock reads header values: the
/// octets `61 c3 28 62` print as `"a�(b"`" (docs/grpc/messages.md, "proto2
/// types"), then the examples of the Unicode Standard 16.0, section 3.9.6,
/// "U+FFFD Substitution of Maximal Subparts": Tables 3-8 (non-shortest
/// forms), 3-9 (surrogates), 3-10 (other ill-formed sequences) and 3-11
/// (truncated sequences), and one bad octet alone.
let repaired_texts : Array[(Bytes, String)] = [
  (b"a\xc3\x28b", "a\u{fffd}(b"),
  (
    b"\xc0\xaf\xe0\x80\xbf\xf0\x81\x82A", "\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}A",
  ),
  (
    b"\xed\xa0\x80\xed\xbf\xbf\xed\xafA", "\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}A",
  ),
  (
    b"\xf4\x91\x92\x93\xffA\x80\xbfB", "\u{fffd}\u{fffd}\u{fffd}\u{fffd}\u{fffd}A\u{fffd}\u{fffd}B",
  ),
  (b"\xe1\x80\xe2\xf0\x91\x92\xf1\xbfA", "\u{fffd}\u{fffd}\u{fffd}\u{fffd}A"),
  (b"\xff", "\u{fffd}"),
]

///|
/// A row of the table of doubles or floats: the JSON given, the text it
/// prints as in both forms, and its bits.
fn real_row(given : String, text : String, bits : UInt64) -> DrawnReal {
  { given, decoded: text, canonical: text, bits, }
}

///|
/// A negative zero, given as `given`: "A double or a float of negative zero
/// prints `-0`, and is not a default. The decoded form prints `0`" (README,
/// "Two forms of JSON").
fn negative_zero(given : String, bits : UInt64) -> DrawnReal {
  { given, decoded: "0", canonical: "-0", bits, }
}

///|
/// Doubles whose texts the guides give: `0.1` and `1e+21`
/// (docs/grpc/messages.md, "The request message as JSON"), `1e-7` (README,
/// "Two forms of JSON"), the largest and the smallest one
/// (fixtures/protobuf/replies/maxima.txtpb and minima.txtpb) in the
/// "shortest form that reads back as the same value" (README), and "the
/// strings `"NaN"`, `"Infinity"` and `"-Infinity"`". The bits are those of
/// IEEE 754, and a NaN's those that protoc writes
/// (fixtures/protobuf/replies/specials.binpb).
let double_table : Array[DrawnReal] = [
  real_row("0", "0", 0),
  real_row("0.1", "0.1", 0x3FB9_9999_9999_999A),
  real_row("\"0.1\"", "0.1", 0x3FB9_9999_9999_999A),
  real_row("1e21", "1e+21", 0x444B_1AE4_D6E2_EF50),
  real_row("1E3", "1000", 0x408F_4000_0000_0000),
  real_row("0.0000001", "1e-7", 0x3E7A_D7F2_9ABC_AF48),
  real_row(
    "1.7976931348623157e308", "1.7976931348623157e+308", 0x7FEF_FFFF_FFFF_FFFF,
  ),
  real_row("5e-324", "5e-324", 1),
  negative_zero("-0", 0x8000_0000_0000_0000),
  negative_zero("-0.0", 0x8000_0000_0000_0000),
  real_row("\"NaN\"", "\"NaN\"", 0x7FF8_0000_0000_0000),
  real_row("\"Infinity\"", "\"Infinity\"", 0x7FF0_0000_0000_0000),
  real_row("\"-Infinity\"", "\"-Infinity\"", 0xFFF0_0000_0000_0000),
]

///|
/// How many rows of `double_table`, from its start, a Value may hold: it
/// holds a JSON number, so neither NaN nor an infinity ("JSON values").
const FINITE_DOUBLES : Int32 = 10

///|
/// Floats whose texts the guides give: `9.99`, `0.1` and 16777217, "which a
/// float holds as 16777216" (docs/grpc/messages.md, "The request message as
/// JSON" and "Conditions on the message"), then the largest and the
/// smallest one and the special ones, as for the doubles.
let float_table : Array[DrawnReal] = [
  real_row("0", "0", 0),
  real_row("9.99", "9.99", 0x411F_D70A),
  real_row("\"0.1\"", "0.1", 0x3DCC_CCCD),
  real_row("16777217", "16777216", 0x4B80_0000),
  real_row("1e21", "1e+21", 0x6258_D727),
  real_row("3.4028235e38", "3.4028235e+38", 0x7F7F_FFFF),
  real_row("1e-45", "1e-45", 1),
  negative_zero("-0.0", 0x8000_0000),
  negative_zero("\"-0\"", 0x8000_0000),
  real_row("\"NaN\"", "\"NaN\"", 0x7FC0_0000),
  real_row("\"Infinity\"", "\"Infinity\"", 0x7F80_0000),
  real_row("\"-Infinity\"", "\"-Infinity\"", 0xFF80_0000),
]

///|
/// Days, two after each other each time, at the ends of a Timestamp's
/// range, at the epoch, at the end of February in years that 4, 100 and 400
/// divide, and at the end of a year, with the days from 1970-01-01 to each,
/// from Python's `datetime`, which counts in the proleptic Gregorian
/// calendar, as timestamp.proto does.
///
/// A time is in the range "From 0001-01-01T00:00:00Z to
/// 9999-12-31T23:59:59.999999999Z, once the offset is taken off", and "The
/// written year is 0001 to 9999" (docs/grpc/messages.md, "The reply"). So
/// no row is a day of the year 0000: `encode_json` refuses a time written
/// on one, also when its offset brings it into the range, which
/// well_known_test.mbt tests.
let round_trip_days : Array[(String, Int64)] = [
  ("0001-01-01", -719162),
  ("0001-01-02", -719161),
  ("1900-02-28", -25509),
  ("1900-03-01", -25508),
  ("1969-12-31", -1),
  ("1970-01-01", 0),
  ("2000-02-29", 11016),
  ("2000-03-01", 11017),
  ("2024-12-31", 20088),
  ("2025-01-01", 20089),
  ("9999-12-30", 2932895),
  ("9999-12-31", 2932896),
]

///|
/// Paths of a FieldMask as they print, in lowerCamelCase, and as the
/// message holds them, in the names of the .proto file ("Printed forms" and
/// field_mask.proto).
let round_trip_paths : Array[(String, String)] = [
  ("f", "f"),
  ("userName", "user_name"),
  ("address.city", "address.city"),
  ("a1B", "a1_b"),
]

///|
/// The type URLs' texts before the type's name. any.proto: the prefix is
/// arbitrary, up to the last `/`.
let round_trip_url_prefixes : Array[String] = [
  "type.googleapis.com/", "example.com/a/",
]

///|
/// The types that an Any holds, where the set has them.
let round_trip_any_types : Array[String] = [
  "helloworld.HelloRequest", "helloworld.HelloReply", "dynamic.Document", "google.protobuf.Duration",
  "google.protobuf.Empty", "google.protobuf.Any", "google.protobuf.Struct", "google.protobuf.Value",
  "google.protobuf.ListValue",
]

///|
/// Draws a case's message.
priv struct Drawing {
  state : @quickcheck.RandomState
  set : @protobuf.DescriptorSet
  /// Whether some proto2 strings are not UTF-8 in the input.
  bad_texts : Bool
}

///|
/// The index of a random one of `n` choices.
fn Drawing::below(self : Drawing, n : Int32) -> Int32 {
  self.state.next_uint(limit=n.reinterpret_as_uint()).reinterpret_as_int()
}

///|
/// A random one of `choices`.
fn[T] Drawing::pick(self : Drawing, choices : Array[T]) -> T {
  choices[self.below(choices.length())]
}

///|
/// A message of the type `type_` with `depth` messages around it.
fn Drawing::message(
  self : Drawing,
  type_ : @protobuf.MessageDescriptor,
  depth : Int32,
) -> DrawnMessage {
  match type_.full_name {
    "google.protobuf.Timestamp" => self.timestamp(type_)
    "google.protobuf.Duration" => self.duration(type_)
    "google.protobuf.FieldMask" => self.field_mask(type_)
    "google.protobuf.Any" => self.any(type_, depth)
    "google.protobuf.Value" => {
      // The member of the oneof `kind`, by its number: null_value 1,
      // number_value 2, string_value 3, bool_value 4, struct_value 5 and
      // list_value 6 (struct.proto).
      let nests = depth + 1 < MOST_NESTED
      let field = numbered_field(
        type_,
        1 + self.below(if nests { 6 } else { 4 }),
      )
      let value = match field.number {
        1 => Nulled("null")
        2 => Real(self.real(Double, finite=true))
        _ => self.value(field, depth)
      }
      one_member(type_, field, value)
    }
    _ if has_own_form(type_) => {
      // A wrapper, a Struct or a ListValue.
      let field = numbered_field(type_, 1)
      let value = if field.label is Repeated {
        self.repeated(field, depth)
      } else {
        self.value(field, depth)
      }
      one_member(type_, field, value)
    }
    _ => self.fields(type_, depth)
  }
}

///|
/// A message of the type `type_` that holds `value` for `field` alone.
fn one_member(
  type_ : @protobuf.MessageDescriptor,
  field : @protobuf.FieldDescriptor,
  value : Drawn,
) -> DrawnMessage {
  { type_, members: [{ field, by_proto_name: false, value, }], texts: None, }
}

///|
/// A message with some of the fields of `type_` and of the extensions that
/// extend it, in a random order: about 6 for a message with none around it,
/// fewer for a nested one, each required field, and one member of a oneof
/// at most. Here and there a field that takes no `null` is given as one,
/// which "leaves a field unset, but sets a Value or a NullValue field"
/// (docs/grpc/messages.md, "The reply"), also beside the member that its
/// oneof holds, since "a member that is `null` does not count".
fn Drawing::fields(
  self : Drawing,
  type_ : @protobuf.MessageDescriptor,
  depth : Int32,
) -> DrawnMessage {
  let fields = numbered(type_)
  for i = fields.length() - 1; i > 0; i = i - 1 {
    fields.swap(i, self.below(i + 1))
  }
  let wanted = match depth {
    0 => 6
    1 => 3
    _ => 2
  }
  let chosen : Array[Int32] = []
  let members = []
  for field in fields {
    if !(field.label is Required) && self.below(fields.length()) >= wanted {
      continue
    }
    let by_proto_name = self.below(2) == 0
    if !(field.label is Required) &&
      self.below(12) == 0 &&
      !self.takes_null(field) {
      members.push({ field, by_proto_name, value: Unset, })
      continue
    }
    if field.oneof_index is Some(oneof) && chosen.contains(oneof) {
      continue
    }
    if field.type_ is (Message | Group) &&
      !(field.label is Repeated) &&
      depth >= MOST_NESTED {
      continue
    }
    if field.oneof_index is Some(oneof) {
      chosen.push(oneof)
    }
    let value = if field.label is Repeated {
      self.repeated(field, depth)
    } else {
      self.value(field, depth)
    }
    members.push({ field, by_proto_name, value, })
  }
  { type_, members, texts: None, }
}

///|
/// Whether `null` is a value of `field` or of its elements.
fn Drawing::takes_null(
  self : Drawing,
  field : @protobuf.FieldDescriptor,
) -> Bool {
  match field.type_ {
    Message => type_in(self.set, field).full_name == "google.protobuf.Value"
    Enum => enum_in(self.set, field).full_name == "google.protobuf.NullValue"
    _ => false
  }
}

///|
/// The value of `field`, a list or a map: up to 4 elements, or 2 messages,
/// and none when they would nest too deep. No two keys of a map are one
/// value, however they are written, since "Two keys of one value, such as
/// `"1"` and `"1.0"`, are two entries of that key" (docs/grpc/messages.md,
/// "The reply"), of which one prints.
fn Drawing::repeated(
  self : Drawing,
  field : @protobuf.FieldDescriptor,
  depth : Int32,
) -> Drawn {
  let count = (element : @protobuf.FieldDescriptor) => {
    if element.type_ is (Message | Group) {
      if depth >= MOST_NESTED {
        0
      } else {
        self.below(3)
      }
    } else {
      self.below(5)
    }
  }
  if !is_map(self.set, field) {
    return List(Array::makei(count(field), _ => self.value(field, depth)))
  }
  let entry_type = type_in(self.set, field)
  let key_field = numbered_field(entry_type, 1)
  let value_field = numbered_field(entry_type, 2)
  let entries : Array[(Drawn, Drawn)] = []
  for _ in 0..<count(value_field) {
    let key = self.key(key_field)
    if !holds_key(key_field.type_, entries, key) {
      entries.push((key, self.value(value_field, depth)))
    }
  }
  Entries(entries)
}

///|
/// Whether one of `entries` has the key `key`, of the type `type_`.
fn holds_key(
  type_ : @protobuf.FieldType,
  entries : Array[(Drawn, Drawn)],
  key : Drawn,
) -> Bool {
  entries.iter().any(pair => compare_drawn_keys(type_, pair.0, key) == 0)
}

///|
/// A key of a map, whose field is `field`. An integer "may be written as
/// its type's values are, such as `"1.0"` or `"1e0"` for 1"
/// (docs/grpc/messages.md, "The reply"), as a string.
fn Drawing::key(self : Drawing, field : @protobuf.FieldDescriptor) -> Drawn {
  match self.value(field, 0) {
    Integer(bits, spelling) => Integer(bits, { ..spelling, quoted: true, })
    key => key
  }
}

///|
/// One value of `field`, in a message with `depth` messages around it.
fn Drawing::value(
  self : Drawing,
  field : @protobuf.FieldDescriptor,
  depth : Int32,
) -> Drawn {
  match field.type_ {
    Double | Float => Real(self.real(field.type_, finite=false))
    Bool => Boolean(self.below(2) == 0)
    String => self.string(field)
    Bytes =>
      Octets(
        Bytes::makei(self.below(10), _ => self.below(256).to_byte()),
        self.below(4),
      )
    Enum => self.enumerated(enum_in(self.set, field))
    Message | Group =>
      Message(self.message(type_in(self.set, field), depth + 1))
    _ => self.integer(field.type_)
  }
}

///|
/// An integer of the type `type_`: 0, 1, -1, the smallest or the largest of
/// the type (as in fixtures/protobuf/replies/minima.txtpb and
/// maxima.txtpb), a small one, or random bits. A number given "with a
/// fraction or an exponent within a 64-bit float's range is read as the
/// float nearest it", so an integer beyond 2^53 is given so as a string,
/// which is "exact at any size" (docs/grpc/messages.md, "The reply").
fn Drawing::integer(self : Drawing, type_ : @protobuf.FieldType) -> Drawn {
  let signed = is_signed(type_)
  let wide = is_64_bit(type_)
  let random = self.state.next_uint64()
  let bits : UInt64 = match self.below(8) {
    0 => 0
    1 => 1
    2 =>
      match (signed, wide) {
        (true, true) => 0x7FFF_FFFF_FFFF_FFFFUL
        (true, false) => 0x7FFF_FFFF
        (false, true) => 0xFFFF_FFFF_FFFF_FFFFUL
        (false, false) => 0xFFFF_FFFF
      }
    3 =>
      match (signed, wide) {
        (true, true) => 0x8000_0000_0000_0000UL
        (true, false) => (-0x8000_0000L).reinterpret_as_uint64()
        (false, _) => 0
      }
    4 if signed => 0xFFFF_FFFF_FFFF_FFFFUL
    5 if wide => random
    5 | 6 if signed =>
      random.to_uint().reinterpret_as_int().to_int64().reinterpret_as_uint64()
    5 | 6 => random & 0xFFFF_FFFF
    _ => self.below(2000).to_uint64()
  }
  if self.below(2) == 0 {
    return Integer(bits, plain_spelling)
  }
  let ending = match self.below(3) {
    0 => Digits
    1 => Fraction
    _ => Exponent
  }
  let beyond_double = if signed {
    let n = bits.reinterpret_as_int64()
    n > 0x20_0000_0000_0000 || n < -0x20_0000_0000_0000
  } else {
    bits > 0x20_0000_0000_0000
  }
  let quoted = self.below(2) == 0 || (beyond_double && !(ending is Digits))
  Integer(bits, {
    quoted,
    leading: if quoted {
      self.below(FEW_ZEROS + 1)
    } else {
      0
    },
    ending,
    zeros: self.below(FEW_ZEROS + 1),
  })
}

///|
/// A double or a float, one of a table, a decimal, or random bits; with
/// `finite`, one that a JSON number can be, given as a number.
///
/// A decimal has at most 15 digits for a double and 6 for a float, so it is
/// the shortest that reads back as its value (C's DBL_DIG and FLT_DIG), and
/// it prints as it is written. Of random bits, a double "is printed as
/// `Double::to_string` prints it, and a float in the shortest form that
/// reads back as the same 32-bit float" (`decode_json`'s doc comment), as
/// core's `Float::to_string` writes it.
fn Drawing::real(
  self : Drawing,
  type_ : @protobuf.FieldType,
  finite~ : Bool,
) -> DrawnReal {
  let double = type_ is Double
  let real = match self.below(4) {
    0 | 1 =>
      if !double {
        self.pick(float_table)
      } else if finite {
        double_table[self.below(FINITE_DOUBLES)]
      } else {
        self.pick(double_table)
      }
    2 => {
      let most = if self.below(2) == 0 {
        1000UL
      } else if double {
        1_000_000_000_000_000UL
      } else {
        1_000_000UL
      }
      let digits = self.state.next_uint64(limit=most)
      let text = decimal_text(digits, self.below(7), self.below(2) == 0)
      let value = number_of(text)
      let bits = if double {
        value.reinterpret_as_uint64()
      } else {
        Float::from_double(value).reinterpret_as_uint().to_uint64()
      }
      real_row(text, text, bits)
    }
    _ =>
      if double {
        let bits = self.state.next_uint64()
        // An exponent of all ones, an infinity's or a NaN's, loses one.
        let bits = if ((bits >> 52) & 0x7FF) == 0x7FF {
          bits ^ 0x4000_0000_0000_0000
        } else {
          bits
        }
        let text = bits.reinterpret_as_double().to_string()
        if bits << 1 == 0 {
          double_table[0]
        } else {
          real_row(text, text, bits)
        }
      } else {
        let bits = self.state.next_uint()
        let bits = if ((bits >> 23) & 0xFF) == 0xFF {
          bits ^ 0x4000_0000
        } else {
          bits
        }
        let text = Float::reinterpret_from_uint(bits).to_string()
        if bits << 1 == 0 {
          float_table[0]
        } else {
          real_row(text, text, bits.to_uint64())
        }
      }
  }
  if finite {
    // A string would be a string_value of the Value.
    if real.given.has_prefix("\"") {
      { ..real, given: real.canonical, }
    } else {
      real
    }
  } else if self.below(4) == 0 && !real.given.has_prefix("\"") {
    { ..real, given: "\"\{real.given}\"", }
  } else {
    real
  }
}

///|
/// `digits` with the last `scale` of them after a point, without zeros at
/// its end: the text of `digits` divided by 10 to `scale`, after a `-` when
/// `negative` says so and it is not 0.
fn decimal_text(digits : UInt64, scale : Int32, negative : Bool) -> String {
  let mut digits = digits
  let mut scale = scale
  while scale > 0 && digits % 10 == 0 {
    digits = digits / 10
    scale -= 1
  }
  let text = digits.to_string()
  let text = if scale == 0 {
    text
  } else {
    let text = text.pad_start(scale + 1, '0')
    let point = text.length() - scale
    "\{text[:point]}.\{text[point:]}"
  }
  if negative && digits != 0 {
    "-\{text}"
  } else {
    text
  }
}

///|
/// The double nearest the JSON number `text`.
fn number_of(text : String) -> Double {
  let json = @json.parse(text) catch { _ => abort("not JSON: \{text}") }
  guard json is Number(value, ..) else { abort("not a number: \{text}") }
  value
}

///|
/// A string of up to 4 pieces for `field`, or, for a proto2 one in a case
/// for it, one that is not UTF-8 in the input.
fn Drawing::string(self : Drawing, field : @protobuf.FieldDescriptor) -> Drawn {
  if self.bad_texts && field.syntax is Proto2 && self.below(2) == 0 {
    return self.bad_text()
  }
  Text(Array::makei(self.below(5), _ => self.pick(text_pieces)).join(""), None)
}

///|
/// A string that is not UTF-8 in the input.
fn Drawing::bad_text(self : Drawing) -> Drawn {
  let (octets, text) = self.pick(repaired_texts)
  Text(text, Some(octets))
}

///|
/// A value of the enum `type_`: "The name of a value, such as `ACTIVE`, or
/// a number, which may name no value, as an open enum allows. A closed
/// enum, as a proto2 enum is, takes only the numbers it defines"
/// (docs/grpc/messages.md, "The reply"), and for a NullValue "`null`, or
/// its name `NULL_VALUE`, or its number".
fn Drawing::enumerated(
  self : Drawing,
  type_ : @protobuf.EnumDescriptor,
) -> Drawn {
  if type_.full_name == "google.protobuf.NullValue" {
    return Nulled(self.pick(["null", "\"NULL_VALUE\"", "0"]))
  }
  if !(type_.syntax is Proto2) && self.below(5) == 0 {
    let number = self.pick([7, 100, -1, 0x7FFF_FFFF, -0x8000_0000])
    return Enumerated(number, number.to_string())
  }
  // The last value, an alias in scalars.Status, comes more often.
  let count = type_.values.length()
  let value = type_.values[if self.below(3) == 0 {
      count - 1
    } else {
      self.below(count)
    }]
  Enumerated(
    value.number,
    if self.below(3) == 0 {
      value.number.to_string()
    } else {
      guide_string(value.name)
    },
  )
}

///|
/// A Timestamp or a Duration of `seconds` and `nanos`, its fields 1 and 2
/// (timestamp.proto and duration.proto), given as the string `given` and
/// printed as `printed`.
fn moment(
  type_ : @protobuf.MessageDescriptor,
  seconds : Int64,
  nanos : Int64,
  given : String,
  printed : String,
) -> DrawnMessage {
  let item = (number, value : Int64) => {
    field: numbered_field(type_, number),
    by_proto_name: false,
    value: Integer(value.reinterpret_as_uint64(), plain_spelling),
  }
  {
    type_,
    members: [item(1, seconds), item(2, nanos)],
    texts: Some(("\"\{given}\"", "\"\{printed}\"")),
  }
}

///|
/// Nanoseconds from 0 to 999,999,999, with the fraction of a second they
/// are given as, with "0 to 9 fractional digits" (docs/grpc/messages.md,
/// "The reply"), and the one they print as: "the fewest fractional digits
/// of 0, 3, 6 and 9 that hold their nanoseconds" ("Well-known types").
/// Whole milliseconds and microseconds are among them, and fractions of 4
/// and of 7 digits, the shortest that 3 and 6 digits do not hold.
fn Drawing::nanos(self : Drawing) -> (Int64, String, String) {
  let nanos = match self.below(6) {
    0 => 0
    1 =>
      self.pick([1, 999_999_999, 500_000_000, 123_400_000, 120_000, 123_456_700])
    2 => self.below(1000) * 1_000_000
    3 | 4 => self.below(1_000_000) * 1000
    _ => self.below(1_000_000_000)
  }
  let digits = nanos.to_string().pad_start(9, '0')
  let needed = digits.trim_end(chars="0").length()
  let fraction = (count : Int32) => {
    if count == 0 {
      ""
    } else {
      ".\{digits[:count]}"
    }
  }
  let given = needed + self.below(10 - needed)
  (nanos.to_int64(), fraction(given), fraction((needed + 2) / 3 * 3))
}

///|
/// A Timestamp: a time on one of `round_trip_days`, given "in RFC 3339
/// form ... then `Z` or an offset such as `+09:00`" (docs/grpc/messages.md,
/// "The reply"), and printed as "a string of the date and time in UTC ...
/// then `Z`" ("The request message as JSON"). The time in UTC is the time
/// given less its offset. It may be on the day before or after, when that
/// has a row too; an offset that leads to another day is dropped.
fn Drawing::timestamp(
  self : Drawing,
  type_ : @protobuf.MessageDescriptor,
) -> DrawnMessage {
  let (day, days) = self.pick(round_trip_days)
  let (nanos, given_fraction, fraction) = self.nanos()
  let given_time = match self.below(4) {
    0 => 0
    1 => 86399
    _ => self.below(86400)
  }
  // Minutes east of UTC, up to 23:59 either way.
  let offset = if self.below(3) == 0 { 0 } else { self.below(2879) - 1439 }
  let since_epoch = (offset : Int32) => {
    days * 86400 + (given_time - offset * 60).to_int64()
  }
  let on_a_row = (seconds : Int64) => {
    round_trip_days
    .iter()
    .find_first(row => seconds >= row.1 * 86400 && seconds < (row.1 + 1) * 86400)
  }
  let (offset, date) = match on_a_row(since_epoch(offset)) {
    Some(row) => (offset, row.0)
    None => (0, day)
  }
  let two = (n : Int32) => n.to_string().pad_start(2, '0')
  let clock = (seconds : Int32) => {
    "\{two(seconds / 3600)}:\{two(seconds / 60 % 60)}:\{two(seconds % 60)}"
  }
  let zone = if offset == 0 {
    self.pick(["Z", "+00:00"])
  } else {
    let minutes = offset.abs()
    "\{if offset < 0 { "-" } else { "+" }}\{two(minutes / 60)}:\{two(minutes % 60)}"
  }
  moment(
    type_,
    since_epoch(offset),
    nanos,
    "\{day}T\{clock(given_time)}\{given_fraction}\{zone}",
    "\{date}T\{clock((given_time - offset * 60 + 86400) % 86400)}\{fraction}Z",
  )
}

///|
/// A Duration: "a string of seconds, with 0, 3, 6 or 9 fractional digits,
/// then `s`" (docs/grpc/messages.md, "The request message as JSON"), at
/// most "`315576000000.999999999s` either way" ("The reply"). Its nanos have
/// the sign of its seconds (duration.proto).
fn Drawing::duration(
  self : Drawing,
  type_ : @protobuf.MessageDescriptor,
) -> DrawnMessage {
  let seconds = match self.below(4) {
    0 => 0L
    1 => 315_576_000_000
    2 => self.below(100).to_int64()
    _ => self.state.next_uint64(limit=315_576_000_000).reinterpret_as_int64()
  }
  let (nanos, given_fraction, fraction) = self.nanos()
  let negative = self.below(2) == 0 && (seconds != 0 || nanos != 0)
  let sign = if negative { "-" } else { "" }
  moment(
    type_,
    if negative {
      -seconds
    } else {
      seconds
    },
    if negative {
      -nanos
    } else {
      nanos
    },
    "\{sign}\{seconds}\{given_fraction}s",
    "\{sign}\{seconds}\{fraction}s",
  )
}

///|
/// A FieldMask of up to 3 paths: "a string of its paths in lowerCamelCase,
/// joined by commas" (docs/grpc/messages.md, "The request message as JSON"),
/// "a FieldMask without paths `""`" ("Well-known types"). Its field 1 holds
/// the paths (field_mask.proto).
fn Drawing::field_mask(
  self : Drawing,
  type_ : @protobuf.MessageDescriptor,
) -> DrawnMessage {
  let paths = Array::makei(self.below(4), _ => self.pick(round_trip_paths))
  let text = "\"\{paths.map(path => path.0).join(",")}\""
  let values = List(paths.map(path => Text(path.1, None)))
  {
    ..one_member(type_, numbered_field(type_, 1), values),
    texts: Some((text, text)),
  }
}

///|
/// An Any with `depth` messages around it: empty, or with a type URL, its
/// field 1, and a message of the type that it names, whose octets are its
/// field 2 (any.proto).
fn Drawing::any(
  self : Drawing,
  type_ : @protobuf.MessageDescriptor,
  depth : Int32,
) -> DrawnMessage {
  if depth >= MOST_NESTED || self.below(8) == 0 {
    return { type_, members: [], texts: None, }
  }
  let types = round_trip_any_types
    .iter()
    .filter_map(name => self.set.find_message(name))
    .collect()
  self.packing(type_, self.message(self.pick(types), depth + 1))
}

///|
/// An Any, whose type is `type_`, that holds the message `held`: a type URL,
/// its field 1, that names the message's type, and the message's octets, its
/// field 2 (any.proto).
fn Drawing::packing(
  self : Drawing,
  type_ : @protobuf.MessageDescriptor,
  held : DrawnMessage,
) -> DrawnMessage {
  let url = self.pick(round_trip_url_prefixes) + held.type_.full_name
  let item = (number, value) => {
    field: numbered_field(type_, number),
    by_proto_name: false,
    value,
  }
  {
    type_,
    members: [
      item(1, Text(url, None)),
      item(2, Packed(held, self.below(2) == 0)),
    ],
    texts: None,
  }
}

///|
/// The largest of `values`, 0 when there is none.
fn largest(values : Iter[Int32]) -> Int32 {
  values.fold(init=0, (most, value) => if value > most { value } else { most })
}

///|
/// How many levels nest in the message.
/// docs/grpc/unmatched-and-refused-calls.md, "The decoder's limits": "Each
/// nested message is a level, and so is each group, each map entry and the
/// message an Any holds."
fn DrawnMessage::levels(self : DrawnMessage) -> Int32 {
  largest(self.members.iter().map(item => item.value.levels()))
}

///|
/// How many levels the value takes in the message that holds it.
fn Drawn::levels(self : Drawn) -> Int32 {
  match self {
    Message(message) | Packed(message, _) => 1 + message.levels()
    List(values) => largest(values.iter().map(value => value.levels()))
    Entries(entries) => largest(entries.iter().map(pair => 1 + pair.1.levels()))
    _ => 0
  }
}

///|
/// The types of `messages` and those nested in them, but the entries of
/// maps, that `encode_json` takes with one member: none of an editions file,
/// no MessageSet, and none with a required field.
fn collect_holders(
  messages : ReadOnlyArray[@protobuf.MessageDescriptor],
  out : Array[@protobuf.MessageDescriptor],
) -> Unit {
  for type_ in messages {
    if !type_.map_entry &&
      !type_.message_set_wire_format &&
      !(type_.syntax is Editions) &&
      numbered(type_)
      .iter()
      .all(field => !(field.syntax is Editions) && !(field.label is Required)) {
      out.push(type_)
    }
    collect_holders(type_.messages, out)
  }
}

///|
/// `message` in another one, that one in another, and so on, each holding
/// nothing else: in a message field, a group, a list, a map or an Any of
/// the case's set, as long as one has a place for it and no more than a
/// number of levels nest in the outermost, for half of the messages
/// `MOST_LEVELS` and for the others a random number up to that.
fn Drawing::deepened(self : Drawing, message : DrawnMessage) -> DrawnMessage {
  let most = if self.below(2) == 0 {
    MOST_LEVELS
  } else {
    1 + self.below(MOST_LEVELS)
  }
  let types = []
  for file in self.set.files {
    collect_holders(file.messages, types)
  }
  let mut message = message
  let mut levels = message.levels()
  for ;; {
    let name = message.type_.full_name
    // The fields that can hold the message, each with its message's type:
    // the field `value` of an Any too, though it is one of bytes.
    let places = []
    for type_ in types {
      for field in numbered(type_) {
        let held = if type_.full_name == "google.protobuf.Any" {
          field.number == 2
        } else if !(field.type_ is (Message | Group)) {
          false
        } else if is_map(self.set, field) {
          let value = numbered_field(type_in(self.set, field), 2)
          value.type_ is Message &&
          type_in(self.set, value).full_name == name &&
          levels + 2 <= most
        } else {
          type_in(self.set, field).full_name == name
        }
        if held {
          places.push((type_, field))
        }
      }
    }
    if places.is_empty() || levels >= most {
      return message
    }
    let (type_, field) = self.pick(places)
    message = if type_.full_name == "google.protobuf.Any" {
      self.packing(type_, message)
    } else if is_map(self.set, field) {
      levels += 1
      let key = self.key(numbered_field(type_in(self.set, field), 1))
      one_member(type_, field, Entries([(key, Message(message))]))
    } else if field.label is Repeated {
      one_member(type_, field, List([Message(message)]))
    } else {
      one_member(type_, field, Message(message))
    }
    levels += 1
  }
}

///|
/// `values` with the first that `change` changes in its place, or `None`
/// when it changes none.
fn[T] with_first_changed(values : Array[T], change : (T) -> T?) -> Array[T]? {
  for i, value in values {
    if change(value) is Some(changed) {
      let values = values.copy()
      values[i] = changed
      return Some(values)
    }
  }
  None
}

///|
/// The value with its first integer but 0, a map's keys and the integers of
/// nested messages included, given as a string with `MOST_ZEROS` zeros after
/// its digits and the exponent that takes them off, such as `"7000e-3"` with
/// 3; or `None` when it holds none.
fn Drawn::lengthened(self : Drawn) -> Drawn? {
  match self {
    Integer(bits, _) if bits != 0 =>
      Some(
        Integer(bits, {
          quoted: true,
          leading: 0,
          ending: Exponent,
          zeros: MOST_ZEROS,
        }),
      )
    Message(message) => message.lengthened().map(changed => Message(changed))
    Packed(message, last) =>
      message.lengthened().map(changed => Packed(changed, last))
    List(values) =>
      with_first_changed(values, value => value.lengthened()).map(values => {
        List(values)
      })
    Entries(entries) =>
      with_first_changed(entries, pair => {
        match pair.0.lengthened() {
          Some(key) => Some((key, pair.1))
          None => pair.1.lengthened().map(value => (pair.0, value))
        }
      }).map(entries => Entries(entries))
    _ => None
  }
}

///|
/// The message with the first integer but 0 that it is given lengthened, as
/// `Drawn::lengthened` does it, or `None` when it is given none. A
/// Timestamp and a Duration are given as a string, not as their integers.
fn DrawnMessage::lengthened(self : DrawnMessage) -> DrawnMessage? {
  if self.texts is Some(_) {
    return None
  }
  with_first_changed(self.members, item => {
    item.value.lengthened().map(value => { ..item, value, })
  }).map(members => { ..self, members, })
}

///|
/// Numbers that shipping.State, a closed enum of 0, 1 and 2, does not
/// define.
let undefined_states : Array[Int32] = [3, 100, -1, 0x7FFF_FFFF, -0x8000_0000]

///|
/// The message, a shipping.Parcel, whose input also holds 1 to 3 numbers
/// that shipping.State does not define: in the field state, in the list
/// history, as the value of an entry of the map states, whose key may be
/// that of another entry, or in carrier_state, a member of the oneof
/// carrier, each beside the value that the message holds or alone.
/// docs/grpc/messages.md, "proto2 types": "A singular field keeps the value
/// it had, a repeated field leaves the number out, a map leaves the entry
/// out, and a oneof keeps the member it had."
fn Drawing::with_undefined(
  self : Drawing,
  message : DrawnMessage,
) -> DrawnMessage {
  let mut members = message.members.copy()
  for _ in 0..<(1 + self.below(3)) {
    let number = Undefined(self.pick(undefined_states))
    // state is field 1, history 2, states 7 and carrier_state 13.
    let field = numbered_field(message.type_, self.pick([1, 2, 7, 13]))
    let fallback = match field.number {
      2 => List([])
      7 => Entries([])
      _ => number
    }
    // A list or a map is one member, so a `null` in its place goes.
    let (own, others) = if field.label is Repeated {
      (
        members.filter(item => {
          item.field.number == field.number && !(item.value is Unset)
        }),
        members.filter(item => item.field.number != field.number),
      )
    } else {
      ([], members)
    }
    let value = match own {
      [item, ..] => item.value
      _ => fallback
    }
    let value = match value {
      List(values) => {
        let values = values.copy()
        values.insert(self.below(values.length() + 1), number)
        List(values)
      }
      Entries(entries) => {
        let entries = entries.copy()
        let key = if !entries.is_empty() && self.below(2) == 0 {
          self.pick(entries).0
        } else {
          Text(self.pick(text_pieces), None)
        }
        entries.insert(self.below(entries.length() + 1), (key, number))
        Entries(entries)
      }
      value => value
    }
    members = [..others, { field, by_proto_name: false, value, }]
  }
  { ..message, members, }
}

///|
/// The message, of one of the types of `proto2_text_roots`, with a string
/// that is not UTF-8 in the input in its first singular string field that
/// is no member of a oneof.
fn Drawing::with_bad_text(
  self : Drawing,
  message : DrawnMessage,
) -> DrawnMessage {
  for field in message.type_.fields {
    if field.type_ is String &&
      field.oneof_index is None &&
      !(field.label is Repeated) {
      let members = message.members.filter(item => {
        item.field.number != field.number
      })
      members.push({ field, by_proto_name: false, value: self.bad_text(), })
      return { ..message, members, }
    }
  }
  message
}

///|
/// The size is not used. Of eight cases, three hold nothing but the
/// message, as it is encoded; two hold its records in a random order; and
/// one each, half of them in a random order too, hold what printing drops:
/// 1 to 3 records of unknown fields and of fields with another wire type,
/// 1 to 3 numbers that a closed enum does not define, and proto2 strings
/// that are not UTF-8.
impl @quickcheck.Arbitrary for Case with fn arbitrary(_size, state) {
  let below = (n : Int32) => {
    state.next_uint(limit=n.reinterpret_as_uint()).reinterpret_as_int()
  }
  let kind = below(8)
  let (index, name) = match kind {
    5 if below(2) == 0 => well_known_roots[below(well_known_roots.length())]
    6 => (3, "shipping.Parcel")
    7 => proto2_text_roots[below(proto2_text_roots.length())]
    _ => round_trip_roots[below(round_trip_roots.length())]
  }
  let set = round_trip_set(index)
  guard set.find_message(name) is Some(type_) else { abort("no \{name}") }
  let drawing = { state, set, bad_texts: kind == 7, }
  let message = drawing.message(type_, 0)
  let message = match kind {
    6 => drawing.with_undefined(message)
    7 => drawing.with_bad_text(message)
    _ => message
  }
  let ordered = match kind {
    0 | 1 | 2 => false
    3 | 4 => true
    _ => below(2) == 0
  }
  let order = if ordered {
    Array::makei(2 + below(8), _ => below(60))
  } else {
    []
  }
  let extras = if kind == 5 {
    Array::makei(1 + below(3), _ => {
      message: below(1000),
      at: below(1000),
      number: if below(2) == 0 {
        0
      } else {
        extra_numbers[below(extra_numbers.length())]
      },
      field: below(1000),
      payload: below(extra_payloads.length()),
    })
  } else {
    []
  }
  // Drawn last, so that it changes no other draw: an eighth of the cases are
  // to nest their message deeper, and a 32nd to write an integer with many
  // zeros. Fewer do, about 5.5% and 1.5% of all cases: a message stays as it
  // is when no type of its set has a place for it, or when it already nests
  // as many levels as were drawn, and a case may give no integer but 0.
  let message = match kind {
    0 => drawing.deepened(message)
    1 if below(4) == 0 => message.lengthened().unwrap_or(message)
    _ => message
  }
  { set, message, order, extras, }
}

// The shrinking.

///|
/// The arrays with one element fewer than `values`.
fn[T] each_without_one(values : Array[T]) -> Array[Array[T]] {
  Array::makei(values.length(), i => {
    let rest = values.copy()
    rest.remove(i) |> ignore
    rest
  })
}

///|
/// `values` with the element at `index` replaced by each of `smaller`.
fn[T] each_in_place(
  values : Array[T],
  index : Int32,
  smaller : Array[T],
) -> Array[Array[T]] {
  smaller.map(value => {
    let changed = values.copy()
    changed[index] = value
    changed
  })
}

///|
/// The messages that the value holds, but not those that these hold.
fn Drawn::messages(self : Drawn) -> Array[DrawnMessage] {
  match self {
    Message(message) | Packed(message, _) => [message]
    List(values) => values.iter().flat_map(v => v.messages().iter()).collect()
    Entries(entries) =>
      entries.iter().flat_map(pair => pair.1.messages().iter()).collect()
    _ => []
  }
}

///|
/// The messages that the message holds in its members, but not those that
/// these hold.
fn DrawnMessage::messages(self : DrawnMessage) -> Array[DrawnMessage] {
  self.members.iter().flat_map(item => item.value.messages().iter()).collect()
}

///|
/// The nearest messages of the type `name` within the message.
fn DrawnMessage::within(
  self : DrawnMessage,
  name : String,
) -> Array[DrawnMessage] {
  let out = []
  for message in self.messages() {
    if message.type_.full_name == name {
      out.push(message)
    } else {
      out.append(message.within(name))
    }
  }
  out
}

///|
/// Smaller or plainer messages: a message of the same type within it in its
/// place; a Timestamp, a Duration or a FieldMask given as it prints, or at
/// its default; a Value that holds `null`; an empty Any; each without one
/// of its members, but for a required one and the one that a form of its
/// own is made of; each with a member given under its JSON name; and each
/// with a member's value made smaller, but for an Any's type URL. Each
/// holds less than the message, or the same in a plainer form, so
/// shrinking ends.
fn DrawnMessage::smaller(
  self : DrawnMessage,
  set : @protobuf.DescriptorSet,
) -> Array[DrawnMessage] {
  let name = self.type_.full_name
  if self.texts is Some((given, printed)) {
    let out = []
    if !self.members.is_empty() {
      let text = match name {
        "google.protobuf.Timestamp" => "\"1970-01-01T00:00:00Z\""
        "google.protobuf.Duration" => "\"0s\""
        _ => "\"\""
      }
      out.push({ ..self, members: [], texts: Some((text, text)), })
    }
    if given != printed {
      out.push({ ..self, texts: Some((printed, printed)), })
    }
    return out
  }
  let out = self.within(name)
  if name == "google.protobuf.Any" {
    if !self.members.is_empty() {
      out.push({ ..self, members: [], })
    }
  } else if name == "google.protobuf.Value" {
    if !(self.members[0].value is Nulled(_)) {
      out.push(
        one_member(self.type_, numbered_field(self.type_, 1), Nulled("null")),
      )
    }
  } else if !has_own_form(self.type_) {
    for i, rest in each_without_one(self.members) {
      if !(self.members[i].field.label is Required) {
        out.push({ ..self, members: rest, })
      }
    }
  }
  for i, item in self.members {
    // An Any's type URL, its field 1, names the type of what it holds.
    if name == "google.protobuf.Any" && item.field.number == 1 {
      continue
    }
    let smaller = item.value
      .smaller(set, item.field)
      .map(value => { ..item, value, })
    if item.by_proto_name {
      smaller.push({ ..item, by_proto_name: false, })
    }
    for members in each_in_place(self.members, i, smaller) {
      out.push({ ..self, members, })
    }
  }
  out
}

///|
/// Smaller or plainer values of `field`, or of its elements.
fn Drawn::smaller(
  self : Drawn,
  set : @protobuf.DescriptorSet,
  field : @protobuf.FieldDescriptor,
) -> Array[Drawn] {
  match self {
    Integer(bits, spelling) => {
      let out = []
      if bits != 0 {
        out.push(Integer(0, plain_spelling))
      }
      if spelling.quoted || spelling.leading > 0 || !(spelling.ending is Digits) {
        out.push(Integer(bits, plain_spelling))
      }
      out
    }
    Real(real) =>
      if real.given == "0" {
        []
      } else if real.given == real.canonical {
        [Real(double_table[0])]
      } else {
        [Real(double_table[0]), Real({ ..real, given: real.canonical, })]
      }
    Boolean(value) => if value { [Boolean(false)] } else { [] }
    Text(text, Some(octets)) =>
      if octets == b"\xff" {
        [Text(text, None)]
      } else {
        [Text(text, None), Text("\u{fffd}", Some(b"\xff"))]
      }
    Text(text, None) =>
      each_without_one(text.to_array()).map(rest => {
        Text(String::from_array(rest), None)
      })
    Octets(octets, how) => {
      let out = []
      if octets.length() > 0 {
        out.push(Octets(octets[:octets.length() / 2].to_owned(), how))
        out.push(Octets(octets[:octets.length() - 1].to_owned(), how))
      }
      if how != 0 {
        out.push(Octets(octets, 0))
      }
      out
    }
    Enumerated(number, given) => {
      let first = enum_text(enum_in(set, field), 0)
      let printed = enum_text(enum_in(set, field), number)
      let out = []
      if number != 0 {
        out.push(Enumerated(0, first))
      }
      if given != printed {
        out.push(Enumerated(number, printed))
      }
      out
    }
    Nulled(given) => if given != "null" { [Nulled("null")] } else { [] }
    Message(message) => message.smaller(set).map(message => Message(message))
    Packed(message, last) => {
      let out = message.smaller(set).map(message => Packed(message, last))
      if last {
        out.push(Packed(message, false))
      }
      out
    }
    List(values) => {
      let out = each_without_one(values)
      for i, value in values {
        out.append(each_in_place(values, i, value.smaller(set, field)))
      }
      out.map(values => List(values))
    }
    Entries(entries) => {
      let entry_type = type_in(set, field)
      let key_field = numbered_field(entry_type, 1)
      let value_field = numbered_field(entry_type, 2)
      let out = each_without_one(entries)
      for i, pair in entries {
        let (key, value) = pair
        let others = entries.copy()
        others.remove(i) |> ignore
        let keys = key
          .smaller(set, key_field)
          .filter(key => {
            // Another way to write the key, or a key that no entry has.
            compare_drawn_keys(key_field.type_, key, pair.0) == 0 ||
            !holds_key(key_field.type_, others, key)
          })
        out.append(each_in_place(entries, i, keys.map(key => (key, value))))
        out.append(
          each_in_place(
            entries,
            i,
            value.smaller(set, value_field).map(value => (key, value)),
          ),
        )
      }
      out.map(entries => Entries(entries))
    }
    Unset | Undefined(_) => []
  }
}

///|
/// Smaller cases: without one of the extra records; with the records as
/// they are encoded; with a message that the message holds in its place;
/// and with a smaller message.
impl @quickcheck.Shrink for Case with fn shrink(self) {
  let out = each_without_one(self.extras).map(extras => { ..self, extras, })
  if !self.order.is_empty() {
    out.push({ ..self, order: [], })
  }
  for message in [..self.message.messages(), ..self.message.smaller(self.set)] {
    out.push({ ..self, message, })
  }
  out.iter()
}

// The classes.

///|
/// Adds to `seen` the classes of the message, which has `depth` messages
/// around it.
fn DrawnMessage::classes(
  self : DrawnMessage,
  set : @protobuf.DescriptorSet,
  depth : Int32,
  seen : Map[String, Bool],
) -> Unit {
  let name = self.type_.full_name
  if self.type_.syntax is Proto2 {
    seen["a proto2 message"] = true
  }
  if depth >= 2 {
    seen["messages 3 deep or more"] = true
  }
  if name.has_prefix("google.protobuf.") {
    let short = name[16:].to_owned()
    if name == "google.protobuf.Any" {
      match self.members {
        [_, { value: Packed(held, _), .. }] =>
          if has_own_form(held.type_) {
            seen["an Any with a value"] = true
          } else {
            seen["an Any with fields"] = true
          }
        _ => seen["an empty Any"] = true
      }
    } else if short.has_suffix("Value") && !(short is ("Value" | "ListValue")) {
      seen["a wrapper"] = true
    } else {
      seen[short] = true
    }
  }
  for item in self.members {
    let { field, value, by_proto_name, } = item
    if value is Unset {
      seen["a null that leaves its field unset"] = true
      continue
    }
    if value is Undefined(_) {
      seen[if field.oneof_index is Some(_) {
        "a closed enum's undefined number in a oneof"
      } else {
        "a closed enum's undefined number in a field"
      }] = true
      continue
    }
    if by_proto_name && field.name != field.json_name {
      seen["a field given by its proto name"] = true
    }
    if field.extendee != "" {
      seen["an extension"] = true
    }
    if field.proto3_optional {
      seen["a proto3 optional"] = true
    } else if field.oneof_index is Some(_) &&
      !name.has_prefix("google.protobuf.") {
      seen["a oneof's member"] = true
    }
    if field.type_ is Group {
      seen["a group"] = true
    }
    if !(field.label is Repeated) &&
      !has_presence(self.type_, field) &&
      value.is_default() {
      seen["a field without presence at its default"] = true
    }
    if value is List([_, ..]) {
      seen[if !is_packable(field.type_) {
        "a list of strings, bytes or messages"
      } else if field.packed is Some(true) ||
        (field.packed is None && field.syntax is Proto3) {
        "a packed list"
      } else {
        "an unpacked list of numbers"
      }] = true
    }
    value.classes(set, field, depth, seen)
  }
}

///|
/// Adds to `seen` the classes of the value, one of `field` or of its
/// elements, in a message that has `depth` messages around it.
fn Drawn::classes(
  self : Drawn,
  set : @protobuf.DescriptorSet,
  field : @protobuf.FieldDescriptor,
  depth : Int32,
  seen : Map[String, Bool],
) -> Unit {
  if !(field.type_ is (Message | Group | Enum)) &&
    !(self is (List(_) | Entries(_) | Packed(_))) {
    seen["\{field.type_}"] = true
  }
  match self {
    Integer(_, spelling) => {
      if spelling.quoted {
        seen["an integer given as a string"] = true
      }
      if !(spelling.ending is Digits) {
        seen["an integer given with a fraction or an exponent"] = true
      }
      if spelling.zeros == MOST_ZEROS {
        seen["an integer given with \{MOST_ZEROS} zeros"] = true
      }
    }
    Real(real) => if real.canonical == "-0" { seen["a negative zero"] = true }
    Text(_, Some(_)) => seen["a string that is not UTF-8"] = true
    Enumerated(number, given) => {
      seen["an enum"] = true
      let type_ = enum_in(set, field)
      if !type_.values.iter().any(value => value.number == number) {
        seen["an open enum's undefined number"] = true
      } else if given.has_prefix("\"") && given != enum_text(type_, number) {
        seen["an enum given by an alias"] = true
      }
    }
    Nulled(_) => seen["NullValue"] = true
    Message(message) | Packed(message, _) =>
      message.classes(set, depth + 1, seen)
    List(values) =>
      for value in values {
        if value is Undefined(_) {
          seen["a closed enum's undefined number in a list"] = true
        } else {
          value.classes(set, field, depth, seen)
        }
      }
    Entries(entries) => {
      let entry_type = type_in(set, field)
      let key_field = numbered_field(entry_type, 1)
      if entries.length() > 1 {
        seen["a map of 2 entries or more"] = true
      }
      for pair in entries {
        let (key, value) = pair
        seen[match key {
          Text(_, Some(_)) => "a map key that is not UTF-8"
          Text(_, _) => "a map keyed by strings"
          Boolean(_) => "a map keyed by bools"
          _ => "a map keyed by integers"
        }] = true
        key.classes(set, key_field, depth, seen)
        if value is Undefined(_) {
          seen["a closed enum's undefined number in a map"] = true
        } else {
          value.classes(set, numbered_field(entry_type, 2), depth, seen)
        }
      }
    }
    _ => ()
  }
}

///|
/// The classes of the case, beside those of its message: what of the drops
/// its input holds, and whether its records are in another order, or a
/// field in another form, than `encode_json` writes them in. A message that
/// nests `MOST_LEVELS` levels is a class too.
fn Case::classes(self : Case) -> Map[String, Bool] {
  let seen : Map[String, Bool] = Map([])
  self.message.classes(self.set, 0, seen)
  if self.message.levels() == MOST_LEVELS {
    seen["\{MOST_LEVELS} levels"] = true
  }
  for extra in self.extras {
    seen["an unknown field, or a field with another wire type"] = true
    seen[if extra.number == 0 {
      "a field with another wire type"
    } else {
      "an unknown field"
    }] = true
  }
  if seen
    .keys()
    .any(name => name.has_prefix("a closed enum's undefined number")) {
    seen["a closed enum's undefined number"] = true
  }
  if !self.order.is_empty() &&
    { ..self, extras: [], order: [], }.input() !=
    { ..self, extras: [], }.input() {
    seen["records in another order or form"] = true
  }
  seen
}

///|
/// The classes that #331's box "Round trip" names: "every scalar type,
/// repeated, packed and map fields, oneofs, nested messages and the
/// well-known types", and what printing drops.
let round_trip_classes : Array[String] = [
  "double", "float", "int64", "uint64", "int32", "fixed64", "fixed32", "bool", "string",
  "bytes", "uint32", "sfixed32", "sfixed64", "sint32", "sint64", "an enum", "a packed list",
  "an unpacked list of numbers", "a list of strings, bytes or messages", "a map keyed by integers",
  "a map keyed by bools", "a map keyed by strings", "a oneof's member", "messages 3 deep or more",
  "Timestamp", "Duration", "FieldMask", "a wrapper", "Empty", "Struct", "Value",
  "ListValue", "NullValue", "an Any with fields", "an Any with a value", "records in another order or form",
  "an unknown field, or a field with another wire type", "a closed enum's undefined number",
  "a string that is not UTF-8",
]

///|
test "a message given as ProtoJSON is encoded, printed as the one text the guide gives it, whatever its records' order and whatever printing drops, and encoded again to the same octets" {
  // The classes that #331's box names, at CODEC_ROUND_TRIP_SEED, of 1,000
  // cases: a string 74%, int32 44%, int64 39%, bool 25%, float 12%, double
  // 10%, the other nine scalar types 3% to 7% each, an enum 27%; a packed
  // list 17%, an unpacked one of numbers 13%, one of strings, bytes or
  // messages 35%; a map keyed by strings 24%, integers 14% and bools 5%; a
  // oneof's member 20%, messages 3 deep or more 17%; a Value 9%, a wrapper
  // 8%, a Struct, a ListValue, a NullValue, a Duration and a Timestamp 6% or
  // 7% each, an Empty 5%, a FieldMask 4%, an Any with fields 4% and with a
  // value 5%; records in another order or form 33%; and of what printing
  // drops, a string that is not UTF-8 14%, a closed enum's undefined number
  // 11%, and an unknown field or one with another wire type 11%. Beside
  // them, 3% nest `MOST_LEVELS` levels, the most that may nest, and 1.4%
  // give an integer with `MOST_ZEROS` zeros.
  //
  // At other seeds three classes are the rarest, each with 2.8% to 3.1% of
  // the cases in runs of 40,000: fixed64, sfixed64 and sfixed32. Of all
  // cases, 1.9% to 2.1% nest `MOST_LEVELS` levels, and 1.5% or 1.6% give an
  // integer with `MOST_ZEROS` zeros. So a run of 1,000 cases without one of
  // these is not to be expected.
  //
  // How many cases of each class the run held.
  let counts : Map[String, Int32] = Map([])
  @quickcheck.check(
    (case : Case) => case.holds(),
    observe=case => {
      case
      .classes()
      .keys()
      .map(name => {
        counts[name] = counts.get_or_default(name, 0) + 1
        @quickcheck.classify(true, name)
      })
      .collect()
    },
    counterexample_context=Case::describe,
    count=1000,
    max_shrinks=2000,
    seed=CODEC_ROUND_TRIP_SEED,
  )
  for name in round_trip_classes {
    assert_true(counts.get_or_default(name, 0) > 0, msg="no case of \{name}")
  }
  assert_true(
    counts.get_or_default("\{MOST_LEVELS} levels", 0) > 0,
    msg="no case of \{MOST_LEVELS} levels",
  )
  assert_true(
    counts.get_or_default("an integer given with \{MOST_ZEROS} zeros", 0) > 0,
    msg="no case of an integer given with \{MOST_ZEROS} zeros",
  )
  // An eighth of the cases is drawn for each drop.
  for
    name in [
      "an unknown field, or a field with another wire type", "a closed enum's undefined number",
      "a string that is not UTF-8",
    ] {
    assert_true(counts.get_or_default(name, 0) > 50, msg="few cases of \{name}")
  }
}
