// The request conditions of a Stub: the types that matching compares a
// request with, and their reader. A `json` condition is in
// json_condition.mbt, and a gRPC Stub's in grpc_conditions.mbt.

///|
/// The conditions a request must meet for a Stub to match it. An omitted
/// condition matches anything.
#derive(Debug, Eq)
pub struct Conditions {
  /// The method, compared exactly.
  meth : String?
  /// The path: the percent-decoded path of the request, without its query,
  /// meets it.
  path : ValueCondition?
  /// Query parameters as (name, condition): each condition must hold for
  /// the decoded values of the parameter with that name, as
  /// `ValueCondition::holds` says.
  query : ReadOnlyArray[(String, ValueCondition)]
  /// Headers as (name in lower case, condition): each condition must hold
  /// for the values of the header with that name, as
  /// `ValueCondition::holds` says. Names are compared case-insensitively.
  headers : ReadOnlyArray[(String, ValueCondition)]
  /// Cookies as (name, condition): each condition must hold for the values
  /// of the cookies with that name, from every `Cookie` field, as
  /// `ValueCondition::holds` says. Names are compared exactly, case and
  /// all, and values as sent.
  cookies : ReadOnlyArray[(String, ValueCondition)]
  /// The body: its text, a pattern, a `json` condition, conditions on the
  /// fields of a form, or conditions on the values at paths into it as
  /// XML.
  body : BodyCondition?
}

///|
/// A condition on a value of a request, such as its path or a header
/// value, as the Stub writes it, operators included.
///
/// A query parameter, a header or a cookie is a name that the request
/// carries any number of values under. An exact value or a pattern holds
/// when one of the values meets it, so it fails when the name is absent; an
/// operator is about the name as a whole. The path is a name with exactly
/// one value.
#derive(Debug, Eq)
pub enum ValueCondition {
  /// An exact value or a pattern: one of the name's values passes the
  /// test.
  Has(ValueTest)
  /// `$not`: the condition does not hold. With an exact value or a pattern
  /// inside, no value of the name meets it, or the name is absent.
  Not(ValueCondition)
  /// `$exists`: the name is present, with any value, when true, and absent
  /// when false.
  Exists(Bool)
}

///|
/// The test that each value of a name is given for a value condition, as
/// `ValueCondition::value_test` gives it.
#derive(Debug, Eq)
pub enum ValueTest {
  /// The value is exactly this text.
  Exact(String)
  /// The pattern matches the whole value.
  Pattern(Pattern)
  /// Every value passes, so that a name has a value that passes it exactly
  /// when the name is present: the test of `$exists`. A Stub writes
  /// `$exists: true` as `Exists(true)`, not as a condition that has this
  /// test.
  Any
}

///|
/// Whether `value` passes the test.
pub fn ValueTest::meets(self : ValueTest, value : String) -> Bool {
  match self {
    Exact(exact) => value == exact
    Pattern(pattern) => pattern.matches(@utf8.encode(value))
    Any => true
  }
}

///|
/// Whether `value`, the one value of a name such as the path, meets the
/// condition: it is exactly the given text, or the pattern matches the
/// whole of it; an operator holds as `holds` says for a name with this one
/// value.
pub fn ValueCondition::meets(self : ValueCondition, value : String) -> Bool {
  match self {
    Has(wanted) => wanted.meets(value)
    Not(inner) => !inner.meets(value)
    Exists(present) => present
  }
}

///|
/// The test that each value of a name is given for the condition: the
/// exact value or the pattern inside its operators, or, for `$exists`, the
/// test that every value passes.
///
/// Whether a name holds the condition depends only on whether one of its
/// values passes this test, which `holds` turns into the outcome. So a
/// matcher, whatever the operators, scans the values of a name once, stops
/// at the first that passes, and gives `holds` the result. The test is
/// part of the condition, so getting it allocates nothing.
pub fn ValueCondition::value_test(self : ValueCondition) -> ValueTest {
  match self {
    Has(wanted) => wanted
    Not(inner) => inner.value_test()
    Exists(_) => Any
  }
}

///|
/// Whether the condition holds for a name, given whether one of the name's
/// values passes `value_test`, `found`:
///
/// - an exact value or a pattern holds when one does, so it fails when the
///   name is absent;
/// - `$not` holds when its condition does not: with an exact value or a
///   pattern inside, when none does, or the name is absent;
/// - `$exists` holds when the name is present, with any value, or absent,
///   as it says.
pub fn ValueCondition::holds(self : ValueCondition, found~ : Bool) -> Bool {
  match self {
    Has(_) => found
    Not(inner) => !inner.holds(found~)
    Exists(present) => found == present
  }
}

///|
/// A pattern condition: an RE2 pattern, in the subset the RE2 module
/// supports, compiled when the definition set was loaded. Matching it
/// never compiles anything, and takes time linear in the length of the
/// value.
pub struct Pattern {
  /// The pattern as the Definition file gives it.
  source : String
  priv regex : @re2.Regex
}

///|
/// Whether the pattern matches the whole of `value`, which is UTF-8. A
/// byte that is not part of well-formed UTF-8 is not a character, so a
/// value that contains one never matches.
pub fn Pattern::matches(self : Pattern, value : BytesView) -> Bool {
  self.regex.full_match(value)
}

///|
/// Patterns are equal when they are written the same.
pub impl Eq for Pattern with fn equal(self, other) {
  self.source == other.source
}

///|
/// Shows the pattern as it is written.
pub impl Debug for Pattern with fn to_repr(self) {
  Repr::ctor("Pattern", [(None, Repr::string(self.source))])
}

///|
/// A condition on the request body.
#derive(Debug, Eq)
pub enum BodyCondition {
  /// The body is exactly these bytes: the text of the condition in UTF-8.
  Exact(Bytes)
  /// The pattern matches the whole body.
  Pattern(Pattern)
  /// The body parses as JSON and contains the condition's value.
  Json(JsonCondition)
  /// A `form` condition, as (name, condition): the body is a form, as the
  /// request's Content-Type says, and each condition holds for the decoded
  /// values of the field with that name, as `ValueCondition::holds` says.
  /// A body that is not a form fails the condition, even one with no
  /// field, and every one of them, operators included.
  Form(ReadOnlyArray[(String, ValueCondition)])
  /// An `xml` condition, as (path, condition): the body parses as XML, and
  /// each condition holds for the values of the nodes its path selects, as
  /// `ValueCondition::holds` says, a path that selects nothing being a name
  /// that is absent. A body that does not parse fails the condition, even
  /// one with no path, and every one of them, operators included.
  Xml(ReadOnlyArray[(@xml.Path, ValueCondition)])
}

///|
/// The conditions of a Stub without `request`: none, so it matches every
/// request.
fn no_conditions() -> Conditions {
  {
    meth: None,
    path: None,
    query: ReadOnlyArray::from_array([]),
    headers: ReadOnlyArray::from_array([]),
    cookies: ReadOnlyArray::from_array([]),
    body: None,
  }
}

///|
/// The members of `request`: why each makes no sense on a gRPC Stub, or
/// `None` when it makes sense there (`File::refuse_fields`).
let request_members : Map[String, String?] = {
  "method": None,
  "path": None,
  "query": Some("a gRPC call's path has no query"),
  "headers": None,
  "cookies": Some(
    "a gRPC call sends metadata, which headers conditions match, not cookies",
  ),
  "body": None,
}

///|
/// Reads the request conditions of a Stub, the object at `pointer`.
/// `read_json` reads the `json` condition of the body, the value at a JSON
/// Pointer: `File::read_json_condition` does, but a gRPC Stub's is read
/// against the input type of its method (`File::read_grpc_condition`).
fn File::read_conditions(
  self : File,
  pointer : String,
  json : Json,
  read_json : (String, Json) -> JsonCondition?,
) -> Conditions {
  guard json is Object(request) else {
    self.error(pointer, "must be an object")
    return no_conditions()
  }
  let mut meth = None
  let mut path = None
  let mut query = []
  let mut headers = []
  let mut cookies = []
  let mut body = None
  for key, value in request {
    let field = child_pointer(pointer, key)
    // A member that the list does not have is not read.
    guard request_members.contains(key) else {
      self.unknown_field(field)
      continue
    }
    match key {
      "method" =>
        match value {
          String(value) if @http1.is_token(value) => meth = Some(value)
          _ => self.error(field, "must be an HTTP token, such as GET")
        }
      "path" =>
        match value {
          String(value) if value.has_prefix("/") =>
            path = Some(ValueCondition::Has(Exact(value)))
          String(_) => self.error(field, "must start with /")
          Object(condition) =>
            path = self
              .read_pattern(field, condition)
              .map(pattern => ValueCondition::Has(Pattern(pattern)))
          _ => self.error(field, "must be a string or an object")
        }
      "query" => query = self.read_value_conditions(field, value)
      "headers" =>
        headers = self
          .read_value_conditions(field, value, header_names=true)
          .map(header => (header.0.to_lower(), header.1))
      "cookies" => cookies = self.read_value_conditions(field, value)
      "body" => body = self.read_body_condition(field, value, read_json)
      _ => self.unknown_field(field)
    }
  }
  {
    meth,
    path,
    query: ReadOnlyArray::from_array(query),
    headers: ReadOnlyArray::from_array(headers),
    cookies: ReadOnlyArray::from_array(cookies),
    body,
  }
}

///|
/// Reads a condition on the request body: an exact text, or an object
/// holding one of the kinds `body_kinds` lists: a `json` condition, which
/// `read_json` reads, a pattern, a `form` condition or an `xml` condition.
fn File::read_body_condition(
  self : File,
  pointer : String,
  json : Json,
  read_json : (String, Json) -> JsonCondition?,
) -> BodyCondition? {
  let condition = match json {
    String(text) => return Some(Exact(@utf8.encode(text)))
    Object(condition) => condition
    _ => {
      self.error(pointer, "must be a string or an object")
      return None
    }
  }
  let mut out = None
  for key, value in condition {
    let field = child_pointer(pointer, key)
    match key {
      "json" =>
        out = read_json(field, value).map(condition => {
          BodyCondition::Json(condition)
        })
      "pattern" =>
        if self.string(field, value) is Some(source) &&
          self.compile(field, source) is Some(pattern) {
          out = Some(BodyCondition::Pattern(pattern))
        }
      "form" =>
        out = Some(
          BodyCondition::Form(
            ReadOnlyArray::from_array(self.read_value_conditions(field, value)),
          ),
        )
      "xml" =>
        out = self
          .read_xml_conditions(field, value)
          .map(conditions => BodyCondition::Xml(conditions))
      _ => self.unknown_field(field)
    }
  }
  let given = body_kinds.filter(kind => condition.contains(kind))
  match given.length() {
    0 => self.error(pointer, "needs \{listed_body_kinds}")
    1 => ()
    _ =>
      self.error(
        pointer,
        "has \{quoted_list(given, "and")}; give only one of \{listed_body_kinds}",
      )
  }
  out
}

///|
/// The kinds of body condition an object may hold, exactly one of them.
let body_kinds : Array[String] = ["json", "pattern", "form", "xml"]

///|
/// The kinds of body condition, as messages list them.
let listed_body_kinds : String = quoted_list(body_kinds, "or")

///|
/// Reads an `xml` condition, the object at `pointer`: paths into an XML
/// body, each compiled, and their value conditions. It has none when a path
/// does not compile or a condition is malformed, and each problem is
/// reported.
fn File::read_xml_conditions(
  self : File,
  pointer : String,
  json : Json,
) -> ReadOnlyArray[(@xml.Path, ValueCondition)]? {
  guard json is Object(members) else {
    self.error(pointer, "must be an object")
    return None
  }
  let out = []
  for source, value in members {
    let field = child_pointer(pointer, source)
    let path = try @xml.compile_path(source) catch {
      error => {
        self.error(field, "is not a valid XML path: \{error}")
        None
      }
    } noraise {
      path => Some(path)
    }
    if self.read_value_condition(field, value) is Some(condition) &&
      path is Some(path) {
      out.push((path, condition))
    }
  }
  guard out.length() == members.length() else { return None }
  Some(ReadOnlyArray::from_array(out))
}

///|
/// Reads conditions on named values, such as query parameters: an object
/// whose members are names and value conditions. Names are literal, even
/// when they start with `$`. With `header_names`, each name must be a valid
/// header name.
fn File::read_value_conditions(
  self : File,
  pointer : String,
  json : Json,
  header_names~ : Bool = false,
) -> Array[(String, ValueCondition)] {
  let out = []
  guard json is Object(conditions) else {
    self.error(pointer, "must be an object")
    return out
  }
  for name, value in conditions {
    let field = child_pointer(pointer, name)
    if header_names && !@http1.is_token(name) {
      self.error(field, "is not a valid header name")
      continue
    }
    if self.read_value_condition(field, value) is Some(condition) {
      out.push((name, condition))
    }
  }
  out
}

///|
/// Reads a value condition, the value at `pointer`: an exact value, a
/// pattern condition, or an operator object, whose operand is read in
/// turn. It has none when it is malformed.
fn File::read_value_condition(
  self : File,
  pointer : String,
  json : Json,
) -> ValueCondition? {
  let members = match json {
    String(value) => return Some(Has(Exact(value)))
    Object(members) => members
    _ => {
      self.error(pointer, "must be a string or an object")
      return None
    }
  }
  guard operator_key(members) is Some(_) else {
    return self
      .read_pattern(pointer, members)
      .map(pattern => Has(Pattern(pattern)))
  }
  guard self.read_operator(pointer, members, InValue)
    is Some((operator, key, operand)) else {
    return None
  }
  let at = child_pointer(pointer, key)
  match operator {
    Not =>
      self
      .read_value_condition(at, operand)
      .map(condition => ValueCondition::Not(condition))
    Exists => self.read_exists(at, operand).map(present => Exists(present))
    Includes | Last => abort("only value_operators are read outside json")
  }
}

///|
/// Where an operator object is, which decides the operators it may use and
/// how its unknown keys are reported.
priv enum OperatorPosition {
  /// A value inside a `json` condition, where `$$name` writes a literal
  /// key that starts with `$`.
  InJson
  /// The value of a query parameter, a header, a cookie, a form field or
  /// an XML path. Names are literal there, so `$$` has no meaning.
  InValue
}

///|
/// The operators allowed in the position, in the order messages list them.
fn OperatorPosition::operators(self : OperatorPosition) -> Array[String] {
  match self {
    InJson => json_operators.keys().collect()
    InValue => value_operators
  }
}

///|
/// The operators of a value condition outside `json`, in the order
/// messages list them.
let value_operators : Array[String] = ["$not", "$exists"]

///|
/// The member of `members`, an object in a value position, whose key makes
/// it an operator object, if any, as (key, value): the first whose key
/// starts with `$` but not with `$$`, which writes a literal key that
/// starts with `$` in a `json` condition.
fn operator_key(members : Map[String, Json]) -> (String, Json)? {
  for key, value in members {
    if is_operator_like(key) {
      return Some((key, value))
    }
  }
  None
}

///|
/// Whether `key`, in an object in a value position, is reserved for
/// operators: it starts with `$` but not with `$$`.
fn is_operator_like(key : String) -> Bool {
  key.has_prefix("$") && !key.has_prefix("$$")
}

///|
/// Reads `members`, an operator object at `pointer` in `position`, and
/// returns its operator, as (operator, key, operand). An operator is the
/// only key of its object, and it is one of those allowed in its position;
/// each key that breaks this is reported, and then there is none. What is
/// reported does not depend on the order of the keys:
///
/// - each key that starts with `$` and is no operator at all is not an
///   operator; in a `json` condition, the message suggests `$$` for a
///   literal key;
/// - each operator not allowed here is allowed only in a `json` condition;
/// - any other key is not allowed beside the operator, the first of
///   `json_operators` among the keys. When there is none, the object is
///   most likely literal JSON with keys that start with `$`, so only those
///   keys are reported.
fn File::read_operator(
  self : File,
  pointer : String,
  members : Map[String, Json],
  position : OperatorPosition,
) -> (Operator, String, Json)? {
  let operators = position.operators()
  let operator = json_operators.keys().find_first(key => members.contains(key))
  let mut valid = true
  for key, _ in members {
    let at = child_pointer(pointer, key)
    if is_operator_like(key) && !json_operators.contains(key) {
      let hint = if position is InJson {
        "; write \{("$" + key).escape()} for the literal key \{key.escape()}"
      } else {
        ""
      }
      self.error(
        at,
        "is not an operator: the operators here are \{quoted_list(operators, "and")}\{hint}",
      )
      valid = false
    } else if json_operators.contains(key) && !operators.contains(key) {
      self.error(at, "is allowed only in a json condition")
      valid = false
    } else if operator is Some(operator) && key != operator {
      self.error(
        at,
        "is not allowed beside \{operator.escape()}: an operator is the only key of its object",
      )
      valid = false
    }
  }
  match operator {
    Some(key) if valid => Some((json_operators[key], key, members[key]))
    _ => None
  }
}

///|
/// `words`, each in quotes, separated by commas, with `last` before the
/// last one: `"a"`, `"a" or "b"`, `"a", "b" or "c"`.
fn quoted_list(words : Array[String], last : String) -> String {
  let quoted = words.map(word => word.escape())
  match quoted.length() {
    0 => ""
    1 => quoted[0]
    n => quoted[:n - 1].join(", ") + " \{last} " + quoted[n - 1]
  }
}

///|
/// Reads the operand of `$exists`, the value at `pointer`: true or false.
fn File::read_exists(self : File, pointer : String, json : Json) -> Bool? {
  match json {
    True => Some(true)
    False => Some(false)
    _ => {
      self.error(pointer, "must be true or false")
      None
    }
  }
}

///|
/// Reads a pattern condition, the object at `pointer`, and compiles its
/// pattern. It has none when the object is malformed or the pattern does
/// not compile.
fn File::read_pattern(
  self : File,
  pointer : String,
  condition : Map[String, Json],
) -> Pattern? {
  let mut out = None
  for key, value in condition {
    let field = child_pointer(pointer, key)
    match key {
      "pattern" =>
        if self.string(field, value) is Some(source) {
          out = self.compile(field, source)
        }
      _ => self.unknown_field(field)
    }
  }
  self.require(condition, pointer, "pattern")
  out
}

///|
/// Compiles the pattern `source`, the value at `pointer`, or reports why
/// it does not compile, with the position of the problem in the pattern.
fn File::compile(self : File, pointer : String, source : String) -> Pattern? {
  try @re2.compile(source) catch {
    error => {
      self.error(pointer, "is not a valid pattern: \{error}")
      None
    }
  } noraise {
    regex => Some({ source, regex, })
  }
}

///|
/// Validates and compiles request conditions given apart from a Stub, such
/// as those of a Journal filter: `json` in the shape of a Stub's `request`.
/// They mean what they mean in a Stub, and patterns are compiled the same
/// way.
///
/// Returns the conditions, or every problem found, with the messages a
/// Stub's conditions get. A problem has no file (`""`), and its JSON
/// Pointer points into `json`.
pub fn request_conditions(json : Json) -> Result[Conditions, Array[Diagnostic]] {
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
  let conditions = file.read_conditions("", json, (at, json) => {
    file.read_json_condition(at, json)
  })
  if diagnostics.is_empty() {
    Ok(conditions)
  } else {
    Err(diagnostics)
  }
}
