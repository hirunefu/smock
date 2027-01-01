// gRPC Stubs' `json` body conditions, checked against the input type of
// the Stub's method when the files load, and normalised to smock's decoded
// form, in which a call's message reaches the Stubs. A key must name a
// field of the type at its place, by its proto name or its JSON name, and
// becomes its JSON name; or an extension of the set that extends the type,
// by its full name in brackets, such as `[shop.priority]`, as ProtoJSON
// writes it, which stays. A group is a message. A literal must be a value
// of its field's type as smock prints it
// (`@protobuf.DescriptorSet::printed_value`): an enum number or alias
// becomes the enum's first name, and a float is rounded to 32 bits. A
// well-known type with a form of its own, such as a Duration, must be in
// its printed form, `"1.500s"`, not `"1.5s"`. Map keys are data, never
// rewritten, and must be printed keys. Patterns and operators are allowed
// in any place, and are read as in any `json` condition, but that a key
// that names a field never makes its object a pattern or an operator, even
// `pattern` or one that starts with `$`. So matching a call costs nothing
// more than matching a JSON body.
//
// An HTTP Stub's `json` condition is read by the same walk, with every
// value at `Place::Untyped`: checked against no type, and kept as written.
//
// Their exact `headers` conditions on binary metadata, whose name ends with
// `-bin`, lose their base64 padding at load, as a call's values do when it
// arrives, so that a condition written padded or not meets padded and
// unpadded clients alike.

///|
/// `request`, the conditions of a gRPC Stub, with each exact `headers`
/// condition on binary metadata, `$not`'s included, without the padding
/// that ends each comma-separated element of its value
/// (`@grpc.unpadded_elements`), as a call's values reach the Stubs.
/// Patterns are kept, and see the unpadded values. The value is not
/// checked as base64. `request` itself when no condition changes.
fn unpadded_conditions(request : Conditions) -> Conditions {
  let headers = []
  let mut changed = false
  for header in request.headers {
    let (name, condition) = header
    match unpadded_condition(name, condition) {
      Some(unpadded) => {
        headers.push((name, unpadded))
        changed = true
      }
      None => headers.push(header)
    }
  }
  guard changed else { return request }
  { ..request, headers: ReadOnlyArray::from_array(headers), }
}

///|
/// `condition`, a `headers` condition on `name`, with its exact value
/// unpadded when `name` is that of binary metadata, or `None` when that
/// changes nothing.
fn unpadded_condition(
  name : String,
  condition : ValueCondition,
) -> ValueCondition? {
  guard @grpc.is_binary_name(name) else { return None }
  match condition {
    Has(Exact(value)) => {
      let unpadded = @grpc.unpadded_elements(value)
      guard !physical_equal(unpadded, value) else { return None }
      Some(Has(Exact(unpadded)))
    }
    Not(inner) =>
      match unpadded_condition(name, inner) {
        Some(unpadded) => Some(Not(unpadded))
        None => None
      }
    Has(Pattern(_) | Any) | Exists(_) => None
  }
}

///|
/// Where a value of a `json` condition is, which says what the value is
/// checked against: a place in the input type of a gRPC Stub's method, or
/// `Untyped`, as every value of an HTTP Stub's condition is.
priv enum Place {
  /// The whole message, of this type.
  Whole(@protobuf.MessageDescriptor)
  /// The message that an Any holds, of this type, a well-known type with a
  /// form of its own, given as the Any's `value`.
  Held(@protobuf.MessageDescriptor)
  /// The value of a field of a message: a map's entries, a repeated
  /// field's elements, or a singular field's value.
  Of(@protobuf.MessageDescriptor, @protobuf.FieldDescriptor)
  /// One element of a repeated field of a message.
  Element(@protobuf.MessageDescriptor, @protobuf.FieldDescriptor)
  /// One value of a map field of a message, whose values are those of the
  /// entry's field 2, the third.
  Value(
    @protobuf.MessageDescriptor,
    @protobuf.FieldDescriptor,
    @protobuf.FieldDescriptor,
  )
  /// A value that a google.protobuf.Value holds, as a Struct's members
  /// and a ListValue's elements are: any JSON value, whose numbers are
  /// printed as doubles. An object's keys are data.
  Data
  /// A value checked against no type, as in an HTTP Stub's condition or
  /// an Any's `@type` that is a pattern or an operator: any JSON value,
  /// kept as written. An object's keys are data.
  Untyped
}

///|
/// The check of the values of one `json` condition, or of one sample
/// message, against the types of a Descriptor set. It holds what stays the
/// same from value to value, while the JSON Pointer of the value moves.
priv struct ConditionCheck {
  /// The file that each problem is reported in.
  file : File
  /// The set whose types the values are checked against: that of the
  /// Stub's Mock, or `no_types` for a value at `Untyped`.
  set : @protobuf.DescriptorSet
  /// Whether the values are a condition's, whose patterns and operators
  /// are read as any `json` condition's are, or a sample request's
  /// message's, which keeps them as written, for the encoder to refuse.
  reads : Bool
}

///|
/// A value of a gRPC Stub's `json` condition, or of a sample request's
/// message, checked and normalised.
priv struct Normalised {
  /// The value as JSON, in the form smock prints a call's message, its
  /// patterns and operators as written.
  json : Json
  /// The value as matching expects it: the keys of a message as its
  /// fields' JSON names, those of a map or a Struct as data, `$$name` as
  /// `$name`, and its patterns and operators read. A sample request's
  /// message, which is never matched, holds its patterns and operators as
  /// literals.
  expected : Expected
}

///|
/// `json` as a literal, which matching compares as it is: a value of a
/// field, or a pattern or an operator of a sample request's message, which
/// is not read.
fn literal(json : Json) -> Normalised {
  { json, expected: Scalar(json), }
}

///|
/// The array of `items`, normalised values, in order.
fn array(items : Array[Normalised]) -> Normalised {
  {
    json: Json::array(items.map(item => item.json)),
    expected: Array(FixedArray::from_array(items.map(item => item.expected))),
  }
}

///|
/// The object of `members`, normalised values in order, each as (its key
/// as written, its key as matching reads it, the value). A member whose
/// key as written comes again is replaced in its place, as a map's is.
fn object(members : Array[(String, String, Normalised)]) -> Normalised {
  let json : Map[String, Json] = Map([])
  let read : Map[String, (String, Expected)] = Map([])
  for entry in members {
    let (written, key, value) = entry
    json[written] = value.json
    read[written] = (key, value.expected)
  }
  let keys = []
  let values = []
  for _, entry in read {
    keys.push(entry.0)
    values.push(entry.1)
  }
  {
    json: Json::object(json),
    expected: Object(
      FixedArray::from_array(keys),
      FixedArray::from_array(values),
    ),
  }
}

///|
/// `key`, a key of a map or a Struct in a condition, which is data, as
/// matching reads it: `$$name` is the key `$name`.
fn data_key(key : String) -> String {
  if key.has_prefix("$$") {
    key[1:].to_owned()
  } else {
    key
  }
}

///|
/// Reads the `json` condition `json`, at `pointer`, of a gRPC Stub on a
/// method of `set` whose input type is `input`: checked against it, and
/// normalised to match a call's message as smock prints it. `None` as
/// `input` is a type that is not served, which is reported apart: the
/// condition is then read as any `json` condition. It has none when it is
/// malformed, and each problem is reported.
fn File::read_grpc_condition(
  self : File,
  pointer : String,
  json : Json,
  set : @protobuf.DescriptorSet,
  input : @protobuf.MessageDescriptor?,
) -> JsonCondition? {
  guard input is Some(input) else {
    return self.read_json_condition(pointer, json)
  }
  let check : ConditionCheck = { file: self, set, reads: true, }
  check
  .grpc_condition(pointer, Whole(input), json)
  .map(normalised => JsonCondition::{
    value: { json: deep_copy(normalised.json), },
    expected: normalised.expected,
  })
}

///|
/// `json`, the message of a sample request that renders a gRPC Stub, a
/// message of the type `input`, a type of `set`, as JSON, checked against
/// the type and normalised as a gRPC Stub's `json` condition is when the
/// files load, as this file's header says: a key that names a field by its
/// proto name becomes its JSON name, an enum number or alias the enum's
/// first name, and a float is rounded to 32 bits, while a value that smock
/// never prints in that form, such as a Duration of `"1.5s"`, is refused.
/// A key that names a field is a field, even `pattern` or one that starts
/// with `$`. Any other pattern or operator is kept, its operand checked as
/// a condition's is, but not read; the encoder, which the caller runs next,
/// refuses it as a value of no field.
///
/// Returns the normalised message, or every problem found, with the
/// messages a condition gets. A problem has no file (`""`), and its JSON
/// Pointer points into `json`.
pub fn sample_message(
  set : @protobuf.DescriptorSet,
  input : @protobuf.MessageDescriptor,
  json : Json,
) -> Result[Json, Array[Diagnostic]] {
  let diagnostics = []
  let file = File::{
    name: "",
    diagnostics,
    body_files: None,
    env: @template.no_env,
    buckets: Map([]),
    sets: no_declared_sets,
    header_size_limit: default_header_size_limit,
  }
  let check : ConditionCheck = { file, set, reads: false, }
  match check.grpc_condition("", Whole(input), json) {
    Some(normalised) if diagnostics.is_empty() => Ok(normalised.json)
    _ => Err(diagnostics)
  }
}

///|
/// `json`, the value at `pointer` of a `json` condition, a gRPC Stub's at
/// `place` in a type of the set or an HTTP Stub's at `Untyped`, checked
/// and normalised. A pattern object is a pattern, wherever it is, and its
/// pattern is compiled. An operator's operand is at the same place, but
/// that of `$includes` and `$last` on a repeated field, which is one of
/// its elements. An object that `names_field` says is a condition on
/// fields is neither. `None` when it has a problem, each reported.
fn ConditionCheck::grpc_condition(
  self : ConditionCheck,
  pointer : String,
  place : Place,
  json : Json,
) -> Normalised? {
  if json is Object(members) && !self.names_field(place, members) {
    if members.length() == 1 && members.get("pattern") is Some(String(source)) {
      guard self.reads else { return Some(literal(json)) }
      return self.file
        .compile(child_pointer(pointer, "pattern"), source)
        .map(pattern => { json, expected: Pattern(pattern), })
    }
    if operator_key(members) is Some(first) {
      return self.operator_condition(pointer, place, json, members, first)
    }
  }
  match place {
    // A well-known type with a form of its own is checked in that form.
    Whole(message) | Held(message) =>
      try self.set.printed_message(message, json) catch {
        error => {
          let subject = if place is Held(_) {
            "the Any holds a \{message.full_name}"
          } else {
            "the message is a \{message.full_name}"
          }
          self.file.printed_error(pointer, error, subject)
          None
        }
      } noraise {
        printed => self.form_condition(pointer, message, printed)
      }
    Of(message, field) => self.field_condition(pointer, message, field, json)
    Element(message, field) =>
      self.value_condition(
        pointer,
        field,
        json,
        "the elements of the \{field_text(field, message)} have the type \{type_text(field)}",
      )
    Value(message, field, value_field) =>
      self.value_condition(
        pointer,
        value_field,
        json,
        "the values of the map field \{field.name} of \{message.full_name} have the type \{type_text(value_field)}",
      )
    Data | Untyped => self.data_condition(pointer, place, json)
  }
}

///|
/// `json`, the operator object at `pointer`, whose members are `members`
/// and whose first operator is `first`, checked and normalised at `place`,
/// as `ConditionCheck::grpc_condition` says.
fn ConditionCheck::operator_condition(
  self : ConditionCheck,
  pointer : String,
  place : Place,
  json : Json,
  members : Map[String, Json],
  first : (String, Json),
) -> Normalised? {
  // A condition's operator is read, as the only key of its object; a
  // sample request's is not, and is its first key that reads as one.
  let (key, operand) = if self.reads {
    guard self.file.read_operator(pointer, members, InJson)
      is Some((_, key, operand)) else {
      return None
    }
    (key, operand)
  } else {
    first
  }
  let at = child_pointer(pointer, key)
  let element = match place {
    Of(message, field) if field.label is Repeated &&
      map_fields(self.set, field) is None => Element(message, field)
    _ => place
  }
  let (operand_place, expected) : (Place, (Expected) -> Expected) = match
    json_operators.get(key) {
    Some(Exists) => {
      guard self.reads else { return Some(literal(json)) }
      return self.file
        .read_exists(at, operand)
        .map(present => { json, expected: Exists(present), })
    }
    Some(Not) => (place, inner => Not(inner))
    Some(Includes) => (element, inner => Includes(inner))
    Some(Last) => (element, inner => Last(inner))
    // Only in a sample request's message, which is not read.
    None => (place, inner => inner)
  }
  self
  .grpc_condition(at, operand_place, operand)
  .map(operand => {
    let json = Json::object(Map([(key, operand.json)]))
    guard self.reads else { literal(json) }
    { json, expected: expected(operand.expected), }
  })
}

///|
/// `json`, the value at `pointer` of the field `field` of `message`, checked
/// and normalised: a map's entries, a repeated field's elements, or a
/// singular field's value.
fn ConditionCheck::field_condition(
  self : ConditionCheck,
  pointer : String,
  message : @protobuf.MessageDescriptor,
  field : @protobuf.FieldDescriptor,
  json : Json,
) -> Normalised? {
  match map_fields(self.set, field) {
    Some((key_field, value_field)) => {
      guard json is Object(entries) else {
        self.file.error(
          pointer,
          "must be an object: the field \{field.name} of \{message.full_name} is a map",
        )
        return None
      }
      self.map_condition(
        pointer, message, field, key_field, value_field, entries,
      )
    }
    None if field.label is Repeated => {
      guard json is Array(items) else {
        self.file.error(
          pointer,
          "must be an array: the \{field_text(field, message)} is repeated",
        )
        return None
      }
      let out = []
      for i, item in items {
        if self.grpc_condition(
            child_pointer(pointer, i.to_string()),
            Element(message, field),
            item,
          )
          is Some(item) {
          out.push(item)
        }
      }
      guard out.length() == items.length() else { return None }
      Some(array(out))
    }
    None =>
      self.value_condition(
        pointer,
        field,
        json,
        "the \{field_text(field, message)} has the type \{type_text(field)}",
      )
  }
}

///|
/// `json`, the value at `pointer` at `place`, `Data` or `Untyped`, checked
/// and normalised as the place says.
fn ConditionCheck::data_condition(
  self : ConditionCheck,
  pointer : String,
  place : Place,
  json : Json,
) -> Normalised? {
  match json {
    Object(members) => self.data_object(pointer, place, members)
    Array(items) => self.data_array(pointer, place, items)
    _ if place is Untyped => Some(literal(json))
    _ =>
      try @protobuf.printed_json_value(json) catch {
        error => {
          self.file.printed_error(
            pointer, error, "it is a value of a google.protobuf.Value",
          )
          None
        }
      } noraise {
        value => Some(literal(value))
      }
  }
}

///|
/// `printed`, the value at `pointer` of a condition on a message of the
/// type `message`, a type of the set, in the form `printed_message` or
/// `printed_value` returned it, with its members checked and normalised as
/// the type's JSON form says: an object of fields as a message, a Struct's
/// members and a ListValue's elements as values that a Value holds, a
/// Value's object and array as a Struct and a ListValue, and an Any as
/// `any_condition` says. Any other value is a literal.
fn ConditionCheck::form_condition(
  self : ConditionCheck,
  pointer : String,
  message : @protobuf.MessageDescriptor,
  printed : Json,
) -> Normalised? {
  match (message.json_form(), printed) {
    (Fields, Object(members)) =>
      self.message_condition(pointer, message, members).map(object)
    (Struct | Value, Object(members)) =>
      self.data_object(pointer, Data, members)
    (ListValue | Value, Array(items)) => self.data_array(pointer, Data, items)
    (Any, Object(members)) => self.any_condition(pointer, members)
    (_, value) => Some(literal(value))
  }
}

///|
/// `members`, the object at `pointer` whose keys are data, such as a
/// condition on a Struct, with each value checked and normalised at
/// `place`, `Data` or `Untyped`. Its keys are kept as written, `$$`
/// included, and matching reads them as `data_key` says.
fn ConditionCheck::data_object(
  self : ConditionCheck,
  pointer : String,
  place : Place,
  members : Map[String, Json],
) -> Normalised? {
  let out = []
  let mut valid = true
  for key, value in members {
    match self.grpc_condition(child_pointer(pointer, key), place, value) {
      Some(value) => out.push((key, data_key(key), value))
      None => valid = false
    }
  }
  if valid {
    Some(object(out))
  } else {
    None
  }
}

///|
/// `items`, the array at `pointer` whose elements are at `place`, `Data` or
/// `Untyped`, such as a condition on a ListValue, with each element checked
/// and normalised there.
fn ConditionCheck::data_array(
  self : ConditionCheck,
  pointer : String,
  place : Place,
  items : Array[Json],
) -> Normalised? {
  let out = []
  for i, item in items {
    if self.grpc_condition(child_pointer(pointer, i.to_string()), place, item)
      is Some(item) {
      out.push(item)
    }
  }
  guard out.length() == items.length() else { return None }
  Some(array(out))
}

///|
/// `members`, the object at `pointer` that is a condition on an Any, a type
/// of the set, checked and normalised against the type that its `@type`
/// names, as smock prints an Any: `@type` is a type URL, kept as written,
/// whose type is a type of the set; the other members are the fields of a
/// message of that type, or its form as `value` when it is a well-known
/// type that has one. `{}` is kept. `@type` may be a pattern or an operator
/// only when it is the only member, since the other members are checked
/// against the type it names; a condition's is read as any `json`
/// condition's value, a sample request's kept as written.
fn ConditionCheck::any_condition(
  self : ConditionCheck,
  pointer : String,
  members : Map[String, Json],
) -> Normalised? {
  let at_type = child_pointer(pointer, "@type")
  let a_url = "a type URL: / and the full name of a type of the set at its end, such as \"type.googleapis.com/helloworld.HelloRequest\""
  guard members.get("@type") is Some(type_url) else {
    if members.is_empty() {
      return Some(object([]))
    }
    self.file.error(
      pointer, "must give \"@type\", the type URL of the message the Any holds, so that its other members can be checked against its type",
    )
    return None
  }
  guard type_url is String(url) else {
    if members.length() > 1 {
      self.file.error(
        at_type,
        "must be \{a_url}, when the Any gives other members: they are checked against the type it names",
      )
      return None
    }
    if type_url is Object(_) {
      // A pattern or an operator.
      let json = Json::object(members)
      guard self.reads else { return Some(literal(json)) }
      return self
        .grpc_condition(at_type, Untyped, type_url)
        .map(normalised => {
          json,
          expected: Object(
            FixedArray::from_array(["@type"]),
            FixedArray::from_array([normalised.expected]),
          ),
        })
    }
    self.file.error(at_type, "must be \{a_url}")
    return None
  }
  guard @protobuf.type_name_of_url(url) is Some(name) else {
    self.file.error(at_type, "must be \{a_url}")
    return None
  }
  guard self.set.find_message(name) is Some(held) else {
    self.file.error(
      at_type,
      "names the type \{name}, which the Descriptor set does not define",
    )
    return None
  }
  self.held_condition(pointer, held, members, type_url)
}

///|
/// `members`, the object at `pointer` that is a condition on an Any that
/// holds a `held`, as its `@type`, `type_url`, says, checked and normalised
/// against that type.
fn ConditionCheck::held_condition(
  self : ConditionCheck,
  pointer : String,
  held : @protobuf.MessageDescriptor,
  members : Map[String, Json],
  type_url : Json,
) -> Normalised? {
  let out = [("@type", "@type", literal(type_url))]
  if held.json_form() is Fields {
    let fields : Map[String, Json] = Map([])
    for key, value in members {
      if key != "@type" {
        fields[key] = value
      }
    }
    guard self.message_condition(pointer, held, fields) is Some(normalised) else {
      return None
    }
    out.append(normalised)
    return Some(object(out))
  }
  let mut valid = true
  for key, value in members {
    match key {
      "@type" => ()
      "value" =>
        match
          self.grpc_condition(child_pointer(pointer, key), Held(held), value) {
          Some(value) => out.push((key, key, value))
          None => valid = false
        }
      _ => {
        self.file.error(
          child_pointer(pointer, key),
          "is not a member of an Any that holds a \{held.full_name}: give the \{held.full_name} as \"value\"",
        )
        valid = false
      }
    }
  }
  if valid {
    Some(object(out))
  } else {
    None
  }
}

///|
/// `members`, the object at `pointer` that is a condition on a message of
/// the type `message`, a type of the set, with each key, which must name a
/// field by its proto name or its JSON name, once, as the field's JSON
/// name, and each value checked and normalised at the field's place: its
/// members, each as `object` takes them.
fn ConditionCheck::message_condition(
  self : ConditionCheck,
  pointer : String,
  message : @protobuf.MessageDescriptor,
  members : Map[String, Json],
) -> Array[(String, String, Normalised)]? {
  let out = []
  // The key that gave each field, by its number.
  let given : Map[Int32, String] = Map([])
  let mut valid = true
  for key, value in members {
    let at = child_pointer(pointer, key)
    if is_extension_key(key) {
      // An extension has one key, its full name in brackets, which stays.
      match self.extension_condition(at, message, key, value) {
        Some(value) => out.push((key, key, value))
        None => valid = false
      }
      continue
    }
    guard field_named(message, key) is Some(field) else {
      self.file.error(at, "is not a field of \{message.full_name}")
      valid = false
      continue
    }
    if given.get(field.number) is Some(other) {
      self.file.error(
        at,
        "names the field \{field.name} of \{message.full_name}, as \{other.escape()} does: give a field once, by its proto name or its JSON name",
      )
      valid = false
      continue
    }
    given[field.number] = key
    match self.grpc_condition(at, Of(message, field), value) {
      Some(value) => out.push((field.json_name, field.json_name, value))
      None => valid = false
    }
  }
  if valid {
    Some(out)
  } else {
    None
  }
}

///|
/// The field of `message` that `key` names, by its JSON name or by its
/// proto name.
fn field_named(
  message : @protobuf.MessageDescriptor,
  key : String,
) -> @protobuf.FieldDescriptor? {
  match message.find_field_by_json_name(key) {
    Some(field) => Some(field)
    None => message.find_field_by_name(key)
  }
}

///|
/// Whether `members`, an object of a condition at `place`, names a field of
/// the message whose fields it lists there with a key that would make it a
/// pattern or an operator: `pattern`, or a key that starts with `$` but not
/// with `$$`. Naming a field never makes a pattern or an operator of its
/// object, which is then a condition on fields.
fn ConditionCheck::names_field(
  self : ConditionCheck,
  place : Place,
  members : Map[String, Json],
) -> Bool {
  guard self.listed_type(place, members) is Some(message) else { return false }
  members
  .keys()
  .any(key => {
    (key == "pattern" || is_operator_like(key)) &&
    field_named(message, key) is Some(_)
  })
}

///|
/// The message whose fields an object at `place` would list, `members`
/// being its members: the type of the value at the place, or, when that is
/// an Any, the type of the set that its `"@type"` names. `None` where the
/// value is no message, and in a map or a repeated field's array.
fn ConditionCheck::listed_type(
  self : ConditionCheck,
  place : Place,
  members : Map[String, Json],
) -> @protobuf.MessageDescriptor? {
  let message = match place {
    Whole(message) | Held(message) => message
    Of(_, field) if field.label is Repeated => return None
    Of(_, field) | Element(_, field) | Value(_, _, field) =>
      match self.set.message_of(field) {
        Some(message) => message
        None => return None
      }
    Data | Untyped => return None
  }
  guard message.json_form() is Any else { return Some(message) }
  guard members.get("@type") is Some(String(url)) &&
    @protobuf.type_name_of_url(url) is Some(name) else {
    return None
  }
  self.set.find_message(name)
}

///|
/// Whether `key`, a key of a condition on a message, names an extension, as
/// ProtoJSON writes it: its full name in brackets, such as
/// `[shop.priority]`.
fn is_extension_key(key : String) -> Bool {
  key.length() > 2 && key.has_prefix("[") && key.has_suffix("]")
}

///|
/// `value`, the value at `pointer` of the member `key` of a condition on a
/// message of the type `message`, a type of the set, where `key` is an
/// extension's full name in brackets, checked and normalised at the
/// extension's place. The set must have an extension of that name that
/// extends the type. `None` when it has a problem, each reported.
fn ConditionCheck::extension_condition(
  self : ConditionCheck,
  pointer : String,
  message : @protobuf.MessageDescriptor,
  key : String,
  value : Json,
) -> Normalised? {
  let name = key[1:key.length() - 1].to_owned()
  guard self.set.find_extension(name) is Some(extension) else {
    self.file.error(
      pointer,
      "is not an extension of \{message.full_name}: the Descriptor set has no extension \{name}",
    )
    return None
  }
  guard message.find_extension(extension.number) is Some(found) &&
    physical_equal(found, extension) else {
    self.file.error(
      pointer,
      "is not an extension of \{message.full_name}: \{name} extends \{without_dot(extension.extendee)}",
    )
    return None
  }
  self.grpc_condition(pointer, Of(message, extension), value)
}

///|
/// `type_name`, the full name of a type as a set gives it, without its
/// leading dot.
fn without_dot(type_name : String) -> String {
  if type_name.has_prefix(".") {
    type_name[1:].to_owned()
  } else {
    type_name
  }
}

///|
/// `field`, a field of `message` or an extension that extends it, as a
/// problem names it: `field` and its name, such as `field id of
/// shop.Order`, or `extension` and its full name, such as `extension
/// shop.priority of shop.Order`.
fn field_text(
  field : @protobuf.FieldDescriptor,
  message : @protobuf.MessageDescriptor,
) -> String {
  if field.extendee != "" {
    "extension \{field.full_name} of \{message.full_name}"
  } else {
    "field \{field.name} of \{message.full_name}"
  }
}

///|
/// `entries`, the object at `pointer` that is a condition on the map field
/// `field` of `message`, whose entries have the key field `key_field` and
/// the value field `value_field`, with each value checked and normalised.
/// Its keys are data and are kept as written, `$$` included; each, as
/// `data_key` reads it, must be a key as smock prints it.
fn ConditionCheck::map_condition(
  self : ConditionCheck,
  pointer : String,
  message : @protobuf.MessageDescriptor,
  field : @protobuf.FieldDescriptor,
  key_field : @protobuf.FieldDescriptor,
  value_field : @protobuf.FieldDescriptor,
  entries : Map[String, Json],
) -> Normalised? {
  let out = []
  let mut valid = true
  let keys = "the keys of the map field \{field.name} of \{message.full_name} have the type \{type_text(key_field)}"
  for key, value in entries {
    let at = child_pointer(pointer, key)
    let data = data_key(key)
    let key_valid = try key_field.check_printed_key(data) catch {
      NotOfType(wanted~) => {
        self.file.error(at, "must be \{wanted}: \{keys}")
        false
      }
      NotPrinted(printed~) => {
        self.file.error(
          at,
          "must be written \{printed}, as smock prints it: \{keys}",
        )
        false
      }
    } noraise {
      _ => true
    }
    match self.grpc_condition(at, Value(message, field, value_field), value) {
      Some(value) if key_valid => out.push((key, data, value))
      _ => valid = false
    }
  }
  if valid {
    Some(object(out))
  } else {
    None
  }
}

///|
/// `json`, the value at `pointer` of a condition on one value of `field`,
/// a field of a type of the set, checked and normalised: an object of a
/// message field is a condition on its message; any other value is a
/// literal, in its printed form, a well-known type's value included.
/// `subject` says what the value is a value of, as a problem says it.
fn ConditionCheck::value_condition(
  self : ConditionCheck,
  pointer : String,
  field : @protobuf.FieldDescriptor,
  json : Json,
  subject : String,
) -> Normalised? {
  try self.set.printed_value(field, json) catch {
    error => {
      self.file.printed_error(pointer, error, subject)
      None
    }
  } noraise {
    printed =>
      match self.set.message_of(field) {
        Some(message) => self.form_condition(pointer, message, printed)
        None => Some(literal(printed))
      }
  }
}

///|
/// Reports at `pointer` that a value of a condition is not in the form
/// smock prints it, as `error` says, where `subject` says what the value
/// is a value of.
fn File::printed_error(
  self : File,
  pointer : String,
  error : @protobuf.PrintedError,
  subject : String,
) -> Unit {
  match error {
    NotOfType(wanted~) => self.error(pointer, "must be \{wanted}: \{subject}")
    NotPrinted(printed~) =>
      self.error(
        pointer,
        "must be written \{printed}, as smock prints it: \{subject}",
      )
  }
}

///|
/// The key field and the value field of `field`, a field of a type of
/// `set`, when it is a map.
fn map_fields(
  set : @protobuf.DescriptorSet,
  field : @protobuf.FieldDescriptor,
) -> (@protobuf.FieldDescriptor, @protobuf.FieldDescriptor)? {
  guard field.label is Repeated &&
    set.message_of(field) is Some(entry) &&
    entry.map_entry &&
    entry.find_field_by_number(1) is Some(key_field) &&
    entry.find_field_by_number(2) is Some(value_field) else {
    return None
  }
  Some((key_field, value_field))
}

///|
/// The type of `field`, as a problem names it: a scalar type as a .proto
/// file spells it, such as `uint64`, or the full name of a message or an
/// enum type, without its leading dot.
fn type_text(field : @protobuf.FieldDescriptor) -> String {
  match field.type_ {
    Message | Group | Enum => without_dot(field.type_name)
    type_ => "\{type_}"
  }
}
