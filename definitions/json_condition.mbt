// `json` body conditions: how a JSON value meets one, and their reader.

///|
/// A `json` condition on the request body: a JSON value the body must
/// contain, in which an object whose only member is `pattern`, with a
/// string, is a pattern, an object whose only key is `$not`, `$exists`,
/// `$includes` or `$last` is an operator, and a key `$$name` is the key
/// `$name`. In a gRPC Stub's, a key that names a field of the message at
/// its place is that field, as written, and never makes its object a
/// pattern or an operator.
/// `File::read_json_condition` reads one, and `File::read_grpc_condition` a
/// gRPC Stub's.
pub struct JsonCondition {
  /// The value, as written.
  value : JsonConditionValue
  /// The value, read into arrays, so that matching it walks no map.
  priv expected : Expected
}

///|
/// The value of a `json` condition, as written: the condition's own copy,
/// which nothing outside can change, so the snapshot stays as it was loaded.
/// It is apart from the condition so that what only shows the value, such as
/// a Journal entry, keeps no compiled pattern in memory.
struct JsonConditionValue {
  json : Json
}

///|
/// A JSON value as a condition expects it: an object as its keys, `$$name`
/// read as `$name` but where it names a field of a gRPC Stub's message,
/// and the values expected under them, in order; an array
/// as the values expected in it; a pattern object as its pattern; an
/// operator object as its operator; any other value as itself.
priv enum Expected {
  Object(FixedArray[String], FixedArray[Expected])
  Array(FixedArray[Expected])
  /// A pattern object: an object whose only member is `pattern`, with a
  /// string.
  Pattern(Pattern)
  Scalar(Json)
  /// `$not`: the value does not meet the condition. A missing key meets it
  /// when it does not meet the condition inside, as `missing_meets` says.
  Not(Expected)
  /// `$exists`: the value is present, whatever it is, when true, and
  /// missing when false.
  Exists(Bool)
  /// `$includes`: the value is an array with an element that meets the
  /// condition.
  Includes(Expected)
  /// `$last`: the value is an array with at least one element, and its
  /// last element meets the condition.
  Last(Expected)
}

///|
/// Whether `actual` contains the condition's value: a pattern object's
/// pattern matches the whole of a string, or of a number's or a boolean's
/// JSON text; any other object has each listed key, with a value that
/// contains the listed one; an array has the same length, and each element
/// contains the listed one; any other value is equal, numbers by their
/// value (see `same_number`).
///
/// An operator is about the value in its place: `$not` holds when the
/// value does not contain its condition, `$exists` when the value is
/// present or missing, as it says, `$includes` when the value is an array
/// with an element that contains its condition, and `$last` when the value
/// is an array whose last element contains it. A missing key meets
/// only `$exists: false` and `$not` of a condition that it does not meet,
/// and `actual` itself is always present.
pub fn JsonCondition::matches(self : JsonCondition, actual : Json) -> Bool {
  contains(actual, self.expected)
}

///|
fn contains(actual : Json, expected : Expected) -> Bool {
  match (expected, actual) {
    (Object(keys, values), Object(actual)) => {
      for i in 0..<keys.length() {
        let met = match actual.get(keys[i]) {
          Some(value) => contains(value, values[i])
          None => missing_meets(values[i])
        }
        if !met {
          return false
        }
      }
      true
    }
    (Not(inner), _) => !contains(actual, inner)
    (Exists(present), _) => present
    (Includes(inner), Array(actual)) => {
      for i in 0..<actual.length() {
        if contains(actual[i], inner) {
          return true
        }
      }
      false
    }
    (Last(inner), Array(actual)) =>
      actual.length() > 0 && contains(actual[actual.length() - 1], inner)
    (Array(expected), Array(actual)) => {
      if expected.length() != actual.length() {
        return false
      }
      for i in 0..<expected.length() {
        if !contains(actual[i], expected[i]) {
          return false
        }
      }
      true
    }
    (
      Scalar(Number(expected, repr=expected_text)),
      Number(actual, repr=actual_text),
    ) => same_number(expected, expected_text, actual, actual_text)
    (Scalar(String(expected)), String(actual)) => expected == actual
    (Pattern(pattern), String(actual)) => pattern.matches(@utf8.encode(actual))
    // A number as `stringify` writes it: in its shortest form, or as
    // written when a Double cannot hold it.
    (Pattern(pattern), Number(_)) =>
      pattern.matches(@utf8.encode(actual.stringify()))
    (Pattern(pattern), True) => pattern.matches(b"true")
    (Pattern(pattern), False) => pattern.matches(b"false")
    (Scalar(True), True) | (Scalar(False), False) | (Scalar(Null), Null) => true
    _ => false
  }
}

///|
/// Whether a missing key meets `expected`: only an operator can, as
/// `$exists: false` or `$not` of a condition that a missing key does not
/// meet.
fn missing_meets(expected : Expected) -> Bool {
  match expected {
    Not(inner) => !missing_meets(inner)
    Exists(present) => !present
    Object(_, _) | Array(_) | Pattern(_) | Scalar(_) | Includes(_) | Last(_) =>
      false
  }
}

///|
/// Numbers are compared by their value with the template package's
/// equality, so that templates compare them as conditions do.
using @template {same_number}

///|
/// Whether `a` and `b` are the same JSON value, so that conditions on them
/// match the same bodies: objects with the same keys and the same value for
/// each, arrays of the same values in the same order, and scalars as
/// `contains` compares them, except that a number kept as text is never
/// the same as one that is not. `same_number` compares a body's number kept
/// as text with the first by its text and with the second by its Double, so
/// 12345678901234567890 and 1.2345678901234567890e19, equal as Doubles,
/// match different bodies.
fn same_value(a : Json, b : Json) -> Bool {
  match (a, b) {
    (Object(a), Object(b)) =>
      a.length() == b.length() &&
      a
      .iter()
      .all(entry => b.get(entry.0) is Some(value) && same_value(entry.1, value))
    (Array(a), Array(b)) => {
      if a.length() != b.length() {
        return false
      }
      for i, value in a {
        if !same_value(value, b[i]) {
          return false
        }
      }
      true
    }
    (Number(a, repr=a_text), Number(b, repr=b_text)) =>
      (a_text is None) == (b_text is None) && same_number(a, a_text, b, b_text)
    _ => a == b
  }
}

///|
/// The value, as a new copy each time.
pub impl ToJson for JsonConditionValue with fn to_json(self) {
  deep_copy(self.json)
}

///|
/// The condition's value, as a copy of its own.
pub impl ToJson for JsonCondition with fn to_json(self) {
  ToJson::to_json(self.value)
}

///|
pub extend JsonCondition with ToJson::{to_json}

///|
/// Conditions are equal when their values are, with numbers compared as
/// matching compares them. Patterns and operators are compared as written:
/// whether an object is a pattern object or an operator object depends
/// only on its members, and in a gRPC Stub's condition on the message type
/// at its place too, so equal values of conditions on the same type hold
/// the same patterns and operators in the same places. The warnings
/// compare the Stubs of one Mock, of one kind, and gRPC Stubs on one
/// method, whose conditions are on one type.
pub impl Eq for JsonCondition with fn equal(self, other) {
  same_value(self.value.json, other.value.json)
}

///|
/// Shows the value as its JSON.
pub impl Debug for JsonConditionValue with fn to_repr(self) {
  Debug::to_repr(self.json)
}

///|
/// Shows the condition's value.
pub impl Debug for JsonCondition with fn to_repr(self) {
  Repr::ctor("JsonCondition", [(None, Debug::to_repr(self.value))])
}

///|
/// A copy of `json` that shares no object or array with it.
pub fn deep_copy(json : Json) -> Json {
  match json {
    Array(items) => {
      let copy : Array[Json] = Array(capacity=items.length())
      for item in items {
        copy.push(deep_copy(item))
      }
      Json::array(copy)
    }
    Object(members) => {
      let copy = Map([])
      for name, member_value in members {
        copy[name] = deep_copy(member_value)
      }
      Json::object(copy)
    }
    _ => json
  }
}

///|
/// Reads a `json` condition, the value at `pointer`, with its operators,
/// and compiles each pattern in it. It has none when it is malformed, and
/// each problem is reported.
fn File::read_json_condition(
  self : File,
  pointer : String,
  json : Json,
) -> JsonCondition? {
  self
  .read_json_condition_value(pointer, json)
  .map(expected => JsonCondition::{
    value: { json: deep_copy(json), },
    expected,
  })
}

///|
/// Reads `json`, the value at `pointer` in a `json` condition, as matching
/// expects it. An object whose only member is `pattern`, with a string, is
/// a pattern object, and its pattern is compiled. An object with a key that
/// starts with `$` but not with `$$` is an operator object; a key that
/// starts with `$$` writes the literal key without its first `$`. It has
/// none when it is malformed, and each problem is reported.
fn File::read_json_condition_value(
  self : File,
  pointer : String,
  json : Json,
) -> Expected? {
  match json {
    Object(members) => {
      if members.length() == 1 && members.get("pattern") is Some(String(source)) {
        return self
          .compile(child_pointer(pointer, "pattern"), source)
          .map(pattern => Expected::Pattern(pattern))
      }
      if operator_key(members) is Some(_) {
        return self.read_json_operator(pointer, members)
      }
      let keys = []
      let values = []
      for key, value in members {
        if self.read_json_condition_value(child_pointer(pointer, key), value)
          is Some(expected) {
          keys.push(if key.has_prefix("$$") { key[1:].to_owned() } else { key })
          values.push(expected)
        }
      }
      guard values.length() == members.length() else { return None }
      Some(Object(FixedArray::from_array(keys), FixedArray::from_array(values)))
    }
    Array(items) => {
      let values = []
      for i, item in items {
        if self.read_json_condition_value(
            child_pointer(pointer, i.to_string()),
            item,
          )
          is Some(expected) {
          values.push(expected)
        }
      }
      guard values.length() == items.length() else { return None }
      Some(Array(FixedArray::from_array(values)))
    }
    _ => Some(Scalar(json))
  }
}

///|
/// Reads `members`, the operator object at `pointer` in a `json` condition,
/// with its operand read as a value of a `json` condition in turn. It has
/// none when it is malformed.
fn File::read_json_operator(
  self : File,
  pointer : String,
  members : Map[String, Json],
) -> Expected? {
  guard self.read_operator(pointer, members, InJson)
    is Some((operator, key, operand)) else {
    return None
  }
  let at = child_pointer(pointer, key)
  let expected : (Expected) -> Expected = match operator {
    Exists =>
      return self.read_exists(at, operand).map(present => Exists(present))
    Not => inner => Not(inner)
    Includes => inner => Includes(inner)
    Last => inner => Last(inner)
  }
  self.read_json_condition_value(at, operand).map(expected)
}

///|
/// An operator of a condition.
priv enum Operator {
  Not
  Exists
  Includes
  Last
}

///|
/// The operators of a value in a `json` condition, by key, in the order
/// messages list them. One of them where it is not allowed is reported as
/// allowed only in a `json` condition, not as unknown.
let json_operators : Map[String, Operator] = {
  "$not": Not,
  "$exists": Exists,
  "$includes": Includes,
  "$last": Last,
}
