///|
/// A definition set as Definitions receives it: the Definition files and the
/// body files, as (relative name, bytes) pairs. Definitions does no I/O; the
/// caller reads them, such as from the definitions directory.
pub(all) struct DefinitionSet {
  /// The Definition files, named relative to the definitions directory,
  /// such as `users.json`. Their order does not matter: Definitions takes
  /// them in byte-wise name order.
  files : Array[(String, Bytes)]
  /// The body files, named relative to the body-file subdirectory, such as
  /// `users/1.json`.
  body_files : Array[(String, Bytes)]
}

///|
/// A problem in a definition set: the file it is in, a JSON Pointer
/// (RFC 6901) to the value it is about within that file, and a message.
/// The pointer is `""` when the problem is about the whole file.
///
/// A problem in an Ephemeral Stub has no file: its file is `""`, and its
/// pointer points into the Stub as the Admin API received it.
#derive(Debug, Eq)
pub(all) struct Diagnostic {
  file : String
  pointer : String
  message : String
}

///|
/// `<file>: <pointer>: <message>`, or `<file>: <message>` when the problem
/// is about the whole file, each without `<file>: ` when there is no file.
/// It is always one line: line breaks and other control characters, such
/// as in a file name or a field name, are written as escapes like `\n` and
/// `\u{1b}`.
pub fn Diagnostic::to_string(self : Diagnostic) -> String {
  let parts = [self.file, self.pointer, self.message].filter(part => part != "")
  one_line(parts.join(": "))
}

///|
/// `s` with its control characters and Unicode line separators escaped.
fn one_line(s : String) -> String {
  let out = StringBuilder()
  for c in s {
    match c {
      '\n' => out.write_string("\\n")
      '\r' => out.write_string("\\r")
      '\t' => out.write_char(c)
      _ if c < ' ' ||
        c == '\u{7f}' ||
        c == '\u{85}' ||
        c == '\u{2028}' ||
        c == '\u{2029}' =>
        out.write_string("\\u{\{c.to_int().to_string(radix=16)}}")
      _ => out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// An immutable snapshot of a valid definition set: what the engine serves.
/// Each Mock holds its Stubs in matching order and their match index, both
/// built with the snapshot.
#derive(Debug, Eq)
pub struct Snapshot {
  /// The Mocks, in declaration order: file-name order, then position in the
  /// file. When no Definition file declares a Mock, this is one empty Mock
  /// named `default`, with no Hosts.
  mocks : ReadOnlyArray[Mock]
  /// The Host index: each Host the Mocks declare, normalised, and the index
  /// in `mocks` of the Mock that declares it, in declaration order.
  priv host_index : Map[String, Int32]
  /// The index in `mocks` of the Default Mock, if there is one.
  priv default_index : Int32?
  /// Where each Stub is declared, by its ID: the Definition file and the
  /// JSON Pointer to the Stub in it.
  priv stub_locations : Map[String, Location]
  /// The definition set digest of the set the snapshot was built from, as
  /// `DefinitionSet::digest` gives it.
  digest : String
}

///|
/// A Mock and its Stubs.
#derive(Debug, Eq)
pub struct Mock {
  name : String
  /// The Hosts the Mock answers to, as declared.
  hosts : ReadOnlyArray[String]
  /// The status of the response when no Stub matches.
  no_match_status : Int32
  /// The header fields of the response when no Stub matches, in order: the
  /// Mock's `noMatch.headers`, sent with smock's own.
  no_match_headers : ReadOnlyArray[(String, String)]
  /// Whether the Journal records the requests the Mock answers: the Mock's
  /// `journal`, true by default.
  journal : Bool
  /// The Descriptor set that the Mock's `grpc.descriptorSet` names,
  /// decoded, or `None` when it names none.
  descriptor_set : @protobuf.DescriptorSet?
  /// Whether the Mock's built-in health service, `grpc.health.v1.Health`,
  /// answers the gRPC calls to it that no Stub is on: the Mock's
  /// `grpc.health`, false by default.
  health : Bool
  /// When the Mock's `grpc.reflection` turns its built-in reflection
  /// service on, `grpc.reflection.v1` and `v1alpha`, the files of its
  /// Descriptor set that the service answers with: each file, in the order
  /// of the set's `files`, as the set encodes it but without its
  /// SourceCodeInfo, none for a Mock without a set. `None` when reflection
  /// is off, as by default: such a Mock keeps nothing more than its set's
  /// model.
  reflection : ReadOnlyArray[Bytes]?
  /// The Stubs of this Mock, in the order they are tried: by priority,
  /// lower numbers first and Stubs without a priority last; Stubs of equal
  /// priority in declaration order, that is file-name order, then position
  /// in the file.
  stubs : ReadOnlyArray[Stub]
  /// The Stubs that HTTP requests are matched against: `stubs` without the
  /// gRPC Stubs, in the same order. It is `stubs` itself when the Mock has
  /// no gRPC Stub.
  http_stubs : ReadOnlyArray[Stub]
  /// The match index of `http_stubs`, which `first_candidate` looks up.
  priv index : MatchIndex
  /// The gRPC Stubs of the Mock by their exact path, each list in matching
  /// order, which `grpc_candidates` looks up.
  priv grpc_stubs : Map[String, ReadOnlyArray[Stub]]
  /// The Scenarios that the Mock's Stubs name, each with its file states,
  /// in byte-wise order of their names. A Scenario has no declaration: it
  /// exists because Stubs name it.
  scenarios : ReadOnlyArray[ScenarioFileStates]
  /// The Data buckets the Mock declares, in declaration order: file-name
  /// order, then position in the file.
  buckets : ReadOnlyArray[DataBucket]
  /// The initial value of each of `buckets`, by its name: what templates
  /// read as `data.NAME`. It is the snapshot's own, so it must never be
  /// changed.
  initial_data : Map[String, Json]
}

///|
/// Whether any Stub of the Mock has a Scenario clause. A Mock without one
/// pays only this test for Scenarios when it answers a request, unless the
/// request's Session added an Ephemeral Stub with a clause to it.
pub fn Mock::has_scenarios(self : Mock) -> Bool {
  self.scenarios.length() > 0
}

///|
/// The file states of a Scenario that a Mock's Stubs name: the Scenario's
/// name, and the states that the Stubs in the Definition files name for it.
/// A Scenario is a named state machine within the Mock, identified by the
/// Mock and its name.
#derive(Debug, Eq)
pub struct ScenarioFileStates {
  /// The Scenario's name, within its Mock.
  name : String
  /// `initial_state` first, then every other state that the `requires` and
  /// `moveTo` of the Mock's Stubs name for the Scenario, in byte-wise
  /// order.
  states : ReadOnlyArray[String]
}

///|
/// The state every Scenario starts in, compared case-sensitively.
pub let initial_state : String = "Started"

///|
/// A Stub from a Definition file: what every Stub has, its ID, its Mock,
/// its priority and its Faults, and what it serves.
#derive(Debug, Eq)
pub struct Stub {
  id : String
  /// The name of the Mock the Stub belongs to.
  mock : String
  /// The priority: a lower number is tried first, and a Stub without one
  /// after every Stub with one.
  priority : Int32?
  /// What the Stub serves: which requests it matches, and how it answers
  /// them.
  serves : Serves
  /// The Faults the Stub injects when it matches, if it has `fault`.
  fault : Fault?
}

///|
/// What a Stub serves, by kind. Code that needs it matches on the kind with
/// no catch-all, so that a new kind does not compile until every such place
/// handles it.
#derive(Debug, Eq)
pub enum Serves {
  /// An ordinary Stub's request conditions, Scenario clause, responses,
  /// `variables` and `dataWrites`.
  Ordinary(Ordinary)
  /// A CRUD Stub's keyed Data bucket, its path and its headers, `crud`.
  Crud(Crud)
}

///|
/// Whether the Stub is a gRPC Stub: an ordinary Stub whose exact path names
/// a method of its Mock's Descriptor set. Every other Stub, CRUD Stubs
/// included, is an HTTP Stub.
pub fn Stub::is_grpc(self : Stub) -> Bool {
  self.serves is Ordinary({ grpc_method: Some(_), .. })
}

///|
/// The path of the method that the Stub is on, when it is a gRPC Stub, such
/// as `/helloworld.Greeter/SayHello`: a gRPC call reaches it by that
/// `:path` alone. `None` for an HTTP Stub.
pub fn Stub::grpc_path(self : Stub) -> String? {
  match self.serves {
    Ordinary(ordinary) => ordinary.grpc_path()
    Crud(_) => None
  }
}

///|
/// The Stub's Scenario clause, if it has one: an ordinary Stub's
/// `scenario`, and none for a CRUD Stub, which has no Scenario clause.
pub fn Stub::scenario(self : Stub) -> ScenarioClause? {
  match self.serves {
    Ordinary(ordinary) => ordinary.scenario
    Crud(_) => None
  }
}

///|
/// What an ordinary Stub serves: the requests that meet its request
/// conditions, in the states its Scenario clause allows, get one of its
/// responses, and it writes its Variables and Data buckets when it
/// matches.
#derive(Debug, Eq)
pub struct Ordinary {
  request : Conditions
  /// The Stub's Scenario clause, if it has `scenario`.
  scenario : ScenarioClause?
  /// The Stub's responses, in the order written, each with its weight. A
  /// matched request gets one of them. A Stub with `response` has that one,
  /// of weight 1.
  responses : ReadOnlyArray[WeightedResponse]
  /// The sum of the weights of `responses` when the Stub gives `responses`:
  /// a matched request then takes a pick among them. `None` for a Stub with
  /// `response`, which takes no pick.
  total_weight : Int32?
  /// The Variables the Stub writes when it matches, `variables`: none when
  /// it has no `variables`.
  variables : VariableWrites
  /// The writes to Data buckets the Stub makes when it matches, in the
  /// order written, `dataWrites`: none when it has no `dataWrites`.
  data_writes : ReadOnlyArray[DataWrite]
  /// The method of its Mock's Descriptor set that the Stub's exact path
  /// names, when it is a gRPC Stub. HTTP requests never match a gRPC Stub.
  /// `None` for an HTTP Stub.
  grpc_method : @protobuf.MethodDescriptor?
}

///|
/// The path of the method that the Stub is on, when what it serves is a
/// gRPC Stub's: its exact path, which names `grpc_method`. `None` for an
/// HTTP Stub's.
pub fn Ordinary::grpc_path(self : Ordinary) -> String? {
  guard self.grpc_method is Some(_) &&
    self.request.path is Some(Has(Exact(path))) else {
    return None
  }
  Some(path)
}

///|
/// The Variables a Stub writes when it matches, in the order written: the
/// name of each, and the template of its value, a structured template
/// whose pointer is `/variables/NAME`. The two arrays have the same
/// length.
#derive(Debug, Eq)
pub struct VariableWrites {
  names : ReadOnlyArray[String]
  values : ReadOnlyArray[@template.Structured]
}

///|
/// Whether the Stub writes any Variable. A Stub that writes none pays only
/// this test for Variables when it matches.
pub fn Ordinary::writes_variables(self : Ordinary) -> Bool {
  self.variables.names.length() > 0
}

///|
/// Whether the Stub writes to any Data bucket. A Stub that writes to none
/// pays only this test for `dataWrites` when it matches.
pub fn Ordinary::writes_data(self : Ordinary) -> Bool {
  self.data_writes.length() > 0
}

///|
/// The longest name of a Variable, in characters.
pub let max_variable_name : Int32 = 128

///|
/// Whether `name` can name a Variable: 1 to `max_variable_name` name
/// characters, which are ASCII letters, digits, `_` and `-`.
pub fn is_variable_name(name : String) -> Bool {
  if name.length() < 1 || name.length() > max_variable_name {
    return false
  }
  for c in name {
    if !(c.is_ascii_alphabetic() || c.is_ascii_digit() || c is ('_' | '-')) {
      return false
    }
  }
  true
}

///|
/// One of a Stub's responses, with its weight: the chance that a matched
/// request gets it is its weight over the sum of the weights of the Stub's
/// responses.
#derive(Debug, Eq)
pub struct WeightedResponse {
  /// An integer from 1 to `max_weight`.
  weight : Int32
  response : Response
}

///|
/// The most responses a Stub's `responses` holds.
pub let max_responses : Int32 = 100

///|
/// The largest weight of a response in `responses`. With at most
/// `max_responses` of them, the sum of the weights fits an `Int`.
pub let max_weight : Int32 = 1_000_000

///|
/// A Stub's Scenario clause: the state a Scenario of the Stub's Mock must
/// be in for the Stub to match, the state the Stub moves it to when it is
/// chosen, or both. It is not a request condition: it depends on the
/// engine's state, not on the request alone.
#derive(Debug, Eq)
pub struct ScenarioClause {
  /// The Scenario's name.
  name : String
  /// The state the Scenario must be in. Without it, the Stub matches in
  /// every state.
  requires : String?
  /// The state the Scenario moves to when the Stub is chosen.
  move_to : String?
}

///|
/// The Faults a Stub injects when it matches. Their random draws come from
/// the Stub's own generator when it has a seed, and otherwise from the
/// process generator.
#derive(Debug, Eq)
pub struct Fault {
  /// A delay before the status line is written.
  delay : Delay?
  /// A connection Fault, injected instead of the response.
  connection : ConnectionFault?
  /// The seed of the Stub's own generator, from 0 to `max_seed`.
  seed : UInt64?
}

///|
/// The longest duration a Definition file can give, in milliseconds, such
/// as a delay: the largest `Int`, about 24 days.
pub let max_milliseconds : Int32 = @int.MAX_VALUE

///|
/// The largest seed, 2^53 - 1: up to it, a JSON number holds every integer
/// exactly.
pub let max_seed : UInt64 = 9007199254740991

///|
/// A delay drawn from a distribution, applied to a share of the matched
/// requests.
#derive(Debug, Eq)
pub struct Delay {
  distribution : Distribution
  /// The share of matched requests the delay applies to, from 0 to 1.
  probability : Double
}

///|
/// A distribution of delays, in whole milliseconds.
#derive(Debug, Eq)
pub enum Distribution {
  /// Always this many milliseconds.
  Fixed(Int32)
  /// A whole number of milliseconds drawn uniformly from `min` to `max`,
  /// both included. `min` does not exceed `max`.
  Uniform(min~ : Int32, max~ : Int32)
  /// A number of milliseconds drawn from a log-normal distribution with
  /// this median, where `sigma` is the standard deviation of its natural
  /// logarithm.
  Lognormal(median~ : Int32, sigma~ : Double)
}

///|
/// A connection Fault, applied to a share of the matched requests.
#derive(Debug, Eq)
pub struct ConnectionFault {
  kind : ConnectionKind
  /// The share of matched requests the Fault applies to, from 0 to 1.
  probability : Double
}

///|
/// How a connection Fault ends the connection.
#derive(Debug, Eq)
pub enum ConnectionKind {
  /// Read the whole request, then reset the connection (an RST) without
  /// writing anything.
  Reset
  /// Close the connection without writing anything.
  Close
  /// Write the status line, the headers and the first half of the body,
  /// then close the connection.
  Partial
}

///|
/// The kind's name, as Definition files and the Journal write it: `reset`,
/// `close` or `partial`.
pub fn ConnectionKind::name(self : ConnectionKind) -> String {
  match self {
    Reset => "reset"
    Close => "close"
    Partial => "partial"
  }
}

///|
/// The kind with the name `name`, if any.
fn connection_kind(name : String) -> ConnectionKind? {
  [Reset, Close, Partial].iter().find_first(kind => kind.name() == name)
}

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
/// A `json` condition on the request body: a JSON value the body must
/// contain, in which an object whose only member is `pattern`, with a
/// string, is a pattern, an object whose only key is `$not`, `$exists`,
/// `$includes` or `$last` is an operator, and a key `$$name` is the key
/// `$name`. In a gRPC Stub's, a key that names a field of the message at
/// its place is that field, as written, and never makes its object a
/// pattern or an operator.
/// `File::read_json_condition` reads one, and `File::grpc_conditions` a
/// gRPC Stub's. The value is the condition's own copy, as written, which
/// nothing outside can change, so the snapshot stays as it was loaded.
pub struct JsonCondition {
  priv value : Json
  /// The value, read into arrays, so that matching it walks no map.
  priv expected : Expected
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
    _ => false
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
/// The condition's value, as a copy of its own.
pub impl ToJson for JsonCondition with fn to_json(self) {
  deep_copy(self.value)
}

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
  same_value(self.value, other.value)
}

///|
/// Shows the condition's value.
pub impl Debug for JsonCondition with fn to_repr(self) {
  Repr::ctor("JsonCondition", [(None, Debug::to_repr(self.value))])
}

///|
/// A copy of `json` that shares no object or array with it.
fn deep_copy(json : Json) -> Json {
  match json {
    Object(members) => {
      let out = Map([])
      for key, value in members {
        out[key] = deep_copy(value)
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(deep_copy))
    other => other
  }
}

///|
/// The Mock whose Hosts include `host`, a Host normalised by
/// `normalize_host`.
pub fn Snapshot::mock_for_host(self : Snapshot, host : String) -> Mock? {
  match self.host_index.get(host) {
    Some(i) => Some(self.mocks[i])
    None => None
  }
}

///|
/// The Default Mock, which answers the requests whose Host no Mock lists:
/// the Mock marked `default`, or else the only Mock when there is exactly
/// one. Otherwise there is none.
pub fn Snapshot::default_mock(self : Snapshot) -> Mock? {
  match self.default_index {
    Some(i) => Some(self.mocks[i])
    None => None
  }
}

///|
/// Every Host the Mocks declare, normalised, in declaration order.
pub fn Snapshot::hosts(self : Snapshot) -> Array[String] {
  self.host_index.keys().collect()
}

///|
/// A Host as smock compares it: in lower case, without the port and without
/// a trailing dot. A bracketed IPv6 literal keeps its brackets, and an IPv6
/// literal without brackets, which cannot carry a port, gets them, so
/// `[::1]:8080`, `[::1]` and `::1` are the same Host.
pub fn normalize_host(host : String) -> String {
  let host = host.to_lower()
  if host.has_prefix("[") {
    return match host.find("]") {
      Some(end) => host[:end + 1].to_owned()
      None => host
    }
  }
  let name = match host.find(":") {
    Some(colon) if host.rev_find(":") == Some(colon) => host[:colon].to_owned()
    Some(_) => return "[\{host}]"
    None => host
  }
  if name.has_suffix(".") {
    name[:name.length() - 1].to_owned()
  } else {
    name
  }
}

///|
/// Validates a definition set and builds its snapshot, or returns every
/// problem found, as `validate` and `ValidSet::snapshot` do.
///
/// `digest` is the set's digest, as `DefinitionSet::digest` gives it, when
/// the caller has computed it already, such as a step at a time; without
/// it, a valid set's digest is computed here.
pub fn load(
  set : DefinitionSet,
  read_problems~ : Array[Diagnostic] = [],
  env~ : @template.Env = @template.no_env,
  header_size_limit~ : Int32 = default_header_size_limit,
  digest? : String,
) -> Result[Snapshot, Array[Diagnostic]] {
  match validate(set, read_problems~, env~, header_size_limit~) {
    Ok(valid) => {
      let digest = match digest {
        Some(digest) => digest
        None => set.digest()
      }
      Ok(valid.snapshot(digest~))
    }
    Err(problems) => Err(problems)
  }
}

///|
/// Validates a definition set, or returns every problem found, in file-name
/// order and then in the order they appear in each file. Problems at one
/// place, such as those of the types that a gRPC Stub's method reaches, at
/// its path, come in the order in which the type's fields reach the types;
/// a map reaches its value's type. A gRPC Stub's `json` condition is read
/// once its method's input type is known, so its problems come after the
/// Stub's other problems, but for those of its static replies' messages, of
/// giving both or neither of `response` and `responses`, and of a Stub ID
/// already used, which come after them. A valid set becomes a snapshot
/// once its digest is known, with `ValidSet::snapshot`, so a caller that
/// computes the digest itself, such as a step at a time, computes it only
/// for a valid set.
///
/// `read_problems` are the problems the caller had reading the set, such
/// as a file that cannot be read. A set read with problems is invalid
/// whatever its files hold; they come first among its problems.
///
/// `env` holds the environment variables that templates may read, as
/// `--template-env` lists them, with the values the caller read: by
/// default, none. A template that reads another name is a problem. The
/// values are not part of the digest.
///
/// `header_size_limit` is `--header-size-limit`, the most octets each
/// block of a gRPC reply's metadata may take: a static reply with a larger
/// block is a problem.
pub fn validate(
  set : DefinitionSet,
  read_problems~ : Array[Diagnostic] = [],
  env~ : @template.Env = @template.no_env,
  header_size_limit~ : Int32 = default_header_size_limit,
) -> Result[ValidSet, Array[Diagnostic]] {
  let files = sorted_by_name(set.files).map(file => {
    (file.0, parse_file(file.0, file.1))
  })
  let body_files = Map::from_array(set.body_files)
  let reader = Reader::new(
    declared=declared_mocks(files),
    buckets=declared_buckets(files),
    body_files~,
    env~,
    sets=declared_sets(files, body_files),
    header_size_limit~,
  )
  for file in files {
    reader.read_file(file.0, file.1)
  }
  if read_problems.length() > 0 || reader.diagnostics.length() > 0 {
    return Err([..read_problems, ..reader.diagnostics])
  }
  Ok({ reader, })
}

///|
/// A definition set that `validate` found valid, not yet a snapshot.
pub struct ValidSet {
  /// What validating the set's files gathered: its Mocks, Stubs, Hosts and
  /// Data buckets.
  priv reader : Reader
}

///|
/// The snapshot of the valid set, with the digest `digest`: the set's
/// digest, as `DefinitionSet::digest` gives it.
pub fn ValidSet::snapshot(self : ValidSet, digest~ : String) -> Snapshot {
  let reader = self.reader
  if reader.mocks.length() == 0 {
    return {
      mocks: ReadOnlyArray::from_array([
        {
          name: "default",
          hosts: ReadOnlyArray::from_array([]),
          no_match_status: 404,
          no_match_headers: ReadOnlyArray::from_array([]),
          journal: true,
          descriptor_set: None,
          health: false,
          reflection: None,
          stubs: ReadOnlyArray::from_array([]),
          http_stubs: ReadOnlyArray::from_array([]),
          index: MatchIndex::new(ReadOnlyArray::from_array([])),
          grpc_stubs: no_grpc_stubs,
          scenarios: ReadOnlyArray::from_array([]),
          buckets: ReadOnlyArray::from_array([]),
          initial_data: Map([]),
        },
      ]),
      host_index: Map([]),
      default_index: Some(0),
      stub_locations: Map([]),
      digest,
    }
  }
  let mocks = reader.mocks.map(mock => {
    let stubs = ReadOnlyArray::from_array(
      in_matching_order(
        reader.stubs.iter().filter(stub => stub.mock == mock.name).collect(),
      ),
    )
    // HTTP requests never match a gRPC Stub, so they are split off here,
    // and an HTTP request pays nothing for them.
    let http_stubs = if stubs.iter().any(stub => stub.is_grpc()) {
      ReadOnlyArray::from_iter(stubs.iter().filter(stub => !stub.is_grpc()))
    } else {
      stubs
    }
    let buckets = []
    let initial_data = Map([])
    for declared in reader.buckets {
      if declared.0 == mock.name {
        buckets.push(declared.1)
        initial_data[declared.1.name] = declared.1.initial
      }
    }
    Mock::{
      name: mock.name,
      hosts: ReadOnlyArray::from_iter(mock.hosts.iter().map(host => host.0)),
      no_match_status: mock.no_match_status,
      no_match_headers: ReadOnlyArray::from_array(mock.no_match_headers),
      journal: mock.journal,
      descriptor_set: mock.descriptor_set,
      health: mock.health,
      reflection: mock.reflection,
      stubs,
      http_stubs,
      index: MatchIndex::new(http_stubs),
      grpc_stubs: if http_stubs.length() == stubs.length() {
        no_grpc_stubs
      } else {
        grpc_stubs_by_path(stubs)
      },
      scenarios: scenarios_of(stubs),
      buckets: ReadOnlyArray::from_array(buckets),
      initial_data,
    }
  })
  let index_of = Map([])
  for i, mock in mocks {
    index_of[mock.name] = i
  }
  let host_index = Map([])
  for host, claim in reader.hosts {
    host_index[host] = index_of[claim.mock]
  }
  let default_index = match reader.default_mock {
    Some(claim) => Some(index_of[claim.mock])
    None if mocks.length() == 1 => Some(0)
    None => None
  }
  {
    mocks: ReadOnlyArray::from_array(mocks),
    host_index,
    default_index,
    stub_locations: reader.stub_locations,
    digest,
  }
}

///|
/// The Scenarios that `stubs`, the Stubs of one Mock, name, in byte-wise
/// order of their names, each with its states: `initial_state`, then every
/// other state that the Stubs' `requires` and `moveTo` name for it, in
/// byte-wise order.
fn scenarios_of(
  stubs : ReadOnlyArray[Stub],
) -> ReadOnlyArray[ScenarioFileStates] {
  let by_scenario = StatesByScenario::new()
  for stub in stubs {
    if stub.scenario() is Some(clause) {
      by_scenario.add_clause(clause)
    }
  }
  let scenarios = []
  for name, states in by_scenario.sorted() {
    scenarios.push(ScenarioFileStates::{
      name,
      states: ReadOnlyArray::from_array(states),
    })
  }
  ReadOnlyArray::from_array(scenarios)
}

///|
/// Scenario names, each with the states gathered for it, such as the
/// states that the `requires` and `moveTo` of a Mock's Stubs name. Every
/// Scenario has `initial_state`, so it is never gathered, and a Scenario
/// gathered without a state has only that one.
pub struct StatesByScenario {
  /// The states gathered, other than `initial_state`, by Scenario name.
  priv states : Map[String, Set[String]]
}

///|
/// No Scenario gathered yet.
pub fn StatesByScenario::new() -> StatesByScenario {
  { states: Map([]), }
}

///|
/// Gathers the Scenario `name`, and `state` for it unless it is `None` or
/// `initial_state`.
pub fn StatesByScenario::add(
  self : StatesByScenario,
  name : String,
  state : String?,
) -> Unit {
  let states = match self.states.get(name) {
    Some(states) => states
    None => {
      let states = Set([])
      self.states[name] = states
      states
    }
  }
  if state is Some(state) && state != initial_state {
    states.add(state)
  }
}

///|
/// Gathers the Scenario of `clause`, with the states its `requires` and
/// `moveTo` name.
pub fn StatesByScenario::add_clause(
  self : StatesByScenario,
  clause : ScenarioClause,
) -> Unit {
  self.add(clause.name, clause.requires)
  self.add(clause.name, clause.move_to)
}

///|
/// The Scenarios gathered, in byte-wise order of their names, each with its
/// states: `initial_state` first, then the others in byte-wise order.
pub fn StatesByScenario::sorted(
  self : StatesByScenario,
) -> Map[String, Array[String]] {
  let names = self.states.keys().collect()
  names.sort_by(compare_bytes)
  let sorted = Map([])
  for name in names {
    let others = self.states[name].iter().collect()
    others.sort_by(compare_bytes)
    sorted[name] = [initial_state, ..others]
  }
  sorted
}

///|
/// How `a` and `b` compare in byte-wise order of their UTF-8 encodings.
fn compare_bytes(a : String, b : String) -> Int32 {
  @utf8.encode(a).lexical_compare(@utf8.encode(b))
}

///|
/// `stubs`, given in declaration order, in the order they are tried: by
/// priority, lower numbers first and Stubs without a priority last, then in
/// declaration order.
fn in_matching_order(stubs : Array[Stub]) -> Array[Stub] {
  let indexed = stubs.mapi((i, stub) => (i, stub))
  indexed.sort_by((a, b) => {
    match a.1.compare_priority(b.1) {
      0 => a.0.compare(b.0)
      order => order
    }
  })
  indexed.map(entry => entry.1)
}

///|
/// How the priorities of two Stubs order them: negative when `self` is
/// tried before `other`, positive when after, and 0 when their priorities
/// do not decide. A lower number is tried first, and a Stub without a
/// priority after every Stub with one. Stubs from Definition files and
/// Ephemeral Stubs are each ordered by this rule.
pub fn Stub::compare_priority(self : Stub, other : Stub) -> Int32 {
  match (self.priority, other.priority) {
    (Some(p), Some(q)) => p.compare(q)
    (Some(_), None) => -1
    (None, Some(_)) => 1
    (None, None) => 0
  }
}

///|
/// The definition set digest: a short content hash of every Definition
/// file and body file, so that replicas serving the same files report the
/// same digest. It is the first 12 hex digits (lower case) of the SHA-256
/// of every file, framed one after another: the Definition files in
/// byte-wise order of their names, then the body files in the same order,
/// files with the same name in byte-wise order of their bytes. Each file is
///
/// - one byte, `D` for a Definition file or `B` for a body file;
/// - the length of its name in bytes, as an 8-byte big-endian number, then
///   its name in UTF-8;
/// - the length of its bytes, as an 8-byte big-endian number, then its
///   bytes.
///
/// Every part has its length, so two different sets never frame to the
/// same bytes, and the order the files come in does not matter.
///
/// It takes every step of `DefinitionSet::digester` at once, so it takes
/// time in proportion to the bytes of the files.
pub fn DefinitionSet::digest(self : DefinitionSet) -> String {
  let digester = self.digester()
  for ;; {
    if digester.step(budget=@int.MAX_VALUE) is Some(digest) {
      return digest
    }
  }
}

///|
/// The definition set digest of one definition set, computed a step at a
/// time: each step hashes a bounded number of bytes. A caller that serves
/// requests meanwhile, such as a reload, can then let them be answered
/// between steps, however large the files are.
pub struct Digester {
  /// The SHA-256 of what was hashed so far.
  priv hasher : Sha256
  /// What there is to hash, in order: for each file, the head of its frame
  /// (its kind, its name and the length of its bytes), then its bytes,
  /// which are hashed where they are, not copied.
  priv pieces : Array[BytesView]
  /// The piece being hashed, and how many of its bytes are hashed.
  priv mut piece : Int32
  priv mut offset : Int32
  /// The digest, once every piece is hashed.
  priv mut digest : String?
}

///|
/// Starts computing the digest of the set, framed as `DefinitionSet::digest`
/// describes, with nothing hashed yet. This only puts the files in order and
/// builds the head of each frame.
pub fn DefinitionSet::digester(self : DefinitionSet) -> Digester {
  let pieces : Array[BytesView] = []
  for kind in [(b'D', self.files), (b'B', self.body_files)] {
    let entries = kind.1.map(file => (@utf8.encode(file.0), file.1))
    entries.sort_by((a, b) => {
      match a.0.lexical_compare(b.0) {
        0 => a.1.lexical_compare(b.1)
        order => order
      }
    })
    for entry in entries {
      let head = @buffer.Buffer()
      head.write_byte(kind.0)
      head.write_uint64_be(entry.0.length().to_uint64())
      head.write_bytes(entry.0)
      head.write_uint64_be(entry.1.length().to_uint64())
      pieces.push(head.to_bytes())
      pieces.push(entry.1)
    }
  }
  { hasher: Sha256::new(), pieces, piece: 0, offset: 0, digest: None, }
}

///|
/// Hashes at most `budget` more bytes, at least one, and gives the digest
/// once every byte is hashed, `None` until then. A budget below 1 is taken
/// as 1. Once it has given the digest, it gives it again.
pub fn Digester::step(self : Digester, budget~ : Int32) -> String? {
  if self.digest is Some(_) {
    return self.digest
  }
  let mut left = if budget < 1 { 1 } else { budget }
  while self.piece < self.pieces.length() && left > 0 {
    let piece = self.pieces[self.piece]
    let rest = piece.length() - self.offset
    let take = if rest < left { rest } else { left }
    self.hasher.update(piece[self.offset:self.offset + take])
    left -= take
    if take == rest {
      self.piece += 1
      self.offset = 0
    } else {
      self.offset += take
    }
  }
  if self.piece < self.pieces.length() {
    return None
  }
  let hex = StringBuilder()
  for byte in self.hasher.finish()[:6] {
    hex.write_string(byte.to_int().to_string(radix=16).pad_start(2, '0'))
  }
  self.digest = Some(hex.to_string())
  self.digest
}

///|
/// `files` in byte-wise order of their names (UTF-8).
fn sorted_by_name(files : Array[(String, Bytes)]) -> Array[(String, Bytes)] {
  let sorted = files.copy()
  sorted.sort_by((a, b) => compare_bytes(a.0, b.0))
  sorted
}
