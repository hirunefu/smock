// A Stub: what every Stub has, and what it serves, by its kind. Each kind
// has a file with its types and its reader: http.mbt, grpc.mbt and crud.mbt.
// HTTP and gRPC Stubs are ordinary Stubs, and what those share is here.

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
  /// What an HTTP Stub serves, other than a CRUD Stub.
  Http(Ordinary[HttpResponse])
  /// What a gRPC Stub serves: calls to `rpc`, the method of its Mock's
  /// Descriptor set that the exact path of its request conditions names, as
  /// `/helloworld.Greeter/SayHello` does. A call reaches the Stub by that
  /// path alone (`Stub::grpc_path`), and no HTTP request does.
  Grpc(Ordinary[GrpcResponse], rpc~ : @protobuf.MethodDescriptor)
  /// A CRUD Stub's keyed Data bucket, its path and its headers, `crud`.
  Crud(Crud)
}

///|
/// Whether the Stub is a gRPC Stub. Every other Stub, CRUD Stubs included,
/// is an HTTP Stub.
pub fn Stub::is_grpc(self : Stub) -> Bool {
  self.serves is Grpc(_, ..)
}

///|
/// The path of the method that the Stub is on, when it is a gRPC Stub, such
/// as `/helloworld.Greeter/SayHello`. `None` for an HTTP Stub.
pub fn Stub::grpc_path(self : Stub) -> String? {
  match self.serves {
    Grpc({ request: { path: Some(Has(Exact(path))), .. }, .. }, ..) =>
      Some(path)
    Grpc(_, ..) => abort("a gRPC Stub has an exact path")
    Http(_) | Crud(_) => None
  }
}

///|
/// The Stub's Scenario clause, if it has one: an ordinary Stub's
/// `scenario`, and none for a CRUD Stub, which has no Scenario clause.
pub fn Stub::scenario(self : Stub) -> ScenarioClause? {
  match self.serves {
    Http({ scenario, .. }) | Grpc({ scenario, .. }, ..) => scenario
    Crud(_) => None
  }
}

///|
/// What an ordinary Stub serves, HTTP or gRPC: the requests that meet its
/// request conditions, in the states its Scenario clause allows, get one of
/// its responses, and it writes its Variables and Data buckets when it
/// matches. `R` is a response of its kind.
#derive(Debug, Eq)
pub struct Ordinary[R] {
  request : Conditions
  /// The Stub's Scenario clause, if it has `scenario`.
  scenario : ScenarioClause?
  /// The Stub's responses, in the order written, each with its weight. A
  /// matched request gets one of them. A Stub with `response` has that one,
  /// of weight 1.
  responses : ReadOnlyArray[WeightedResponse[R]]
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
pub fn[R] Ordinary::writes_variables(self : Ordinary[R]) -> Bool {
  self.variables.names.length() > 0
}

///|
/// Whether the Stub writes to any Data bucket. A Stub that writes to none
/// pays only this test for `dataWrites` when it matches.
pub fn[R] Ordinary::writes_data(self : Ordinary[R]) -> Bool {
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
pub struct WeightedResponse[R] {
  /// An integer from 1 to `max_weight`.
  weight : Int32
  response : R
}

///|
/// The most responses a Stub's `responses` holds.
pub let max_responses : Int32 = 100

///|
/// The largest weight of a response in `responses`. With at most
/// `max_responses` of them, the sum of the weights fits an `Int`.
let max_weight : Int32 = 1_000_000

///|
/// A Stub being read.
priv struct WrittenStub {
  file : File
  /// The JSON Pointer of the Stub.
  pointer : String
  /// The Stub, as written.
  members : Map[String, Json]
  /// The Data buckets it may read and write: those of its Mock.
  buckets : MockBuckets
}

///|
/// The reader of the members that a Stub has for its kind. The members that
/// every Stub has are read by `File::read_stub`, which gives it the others.
priv trait KindReader {
  /// Reads `value`, the member `key` of the Stub, at `at`. Returns whether
  /// a Stub of the kind has a member of that name.
  fn read(Self, key : String, value : Json, at : String) -> Bool
  /// What the Stub serves, once all its members are read. Reports what is
  /// known to be wrong only then.
  fn serves(Self) -> Serves
}

///|
/// The reader of the Stub's kind, which its members tell wherever they are
/// written: a CRUD Stub has `crud`, a gRPC Stub names a method
/// (`File::grpc_method_of`), and any other is an HTTP Stub.
fn WrittenStub::kind(self : WrittenStub) -> &KindReader {
  if self.members.contains("crud") {
    CrudReader::new(self) as &KindReader
  } else if self.file.grpc_method_of(self.members) is Some(named) {
    GrpcReader::new(self, named) as &KindReader
  } else {
    HttpReader::new(self) as &KindReader
  }
}

///|
/// Reads a Stub. Its ID or its Mock name is `""` when it has no usable one.
fn File::read_stub(self : File, pointer : String, json : Json) -> Stub? {
  guard json is Object(members) else {
    self.error(pointer, "must be an object")
    return None
  }
  let buckets = match members.get("mock") {
    Some(String(mock)) => self.buckets.get(mock).unwrap_or(no_mock_buckets)
    _ => no_mock_buckets
  }
  let kind = WrittenStub::{ file: self, pointer, members, buckets, }.kind()
  let mut id = ""
  let mut mock = ""
  let mut priority = None
  let mut fault = None
  for key, value in members {
    let at = child_pointer(pointer, key)
    match key {
      "id" => id = self.name(at, value).unwrap_or("")
      "mock" => mock = self.name(at, value).unwrap_or("")
      "priority" => priority = self.read_priority(at, value)
      "fault" => fault = self.read_fault(at, value)
      _ => if !kind.read(key, value, at) { self.unknown_field(at) }
    }
  }
  self.require(members, pointer, "id")
  self.require(members, pointer, "mock")
  Some({ id, mock, priority, serves: kind.serves(), fault, })
}

///|
/// Reads the members that an ordinary Stub has for being one, HTTP or gRPC.
/// `R` is what the reader of its kind makes of one of its responses.
priv struct OrdinaryReader[R] {
  stub : WrittenStub
  /// Reads a response, the value at a JSON Pointer. It has none when it is
  /// not an object, which is reported.
  read_response : (String, Json) -> R?
  mut request : Conditions
  mut scenario : ScenarioClause?
  /// What `response` gives.
  mut response : R?
  /// What `responses` gives, with the sum of the weights.
  mut responses : (Array[WeightedResponse[R]], Int32)?
  mut variables : VariableWrites
  mut data_writes : ReadOnlyArray[DataWrite]
}

///|
/// The reader of `stub`, none of whose members is read yet.
fn[R] OrdinaryReader::new(
  stub : WrittenStub,
  read_response : (String, Json) -> R?,
) -> OrdinaryReader[R] {
  {
    stub,
    read_response,
    request: no_conditions(),
    scenario: None,
    response: None,
    responses: None,
    variables: no_variable_writes,
    data_writes: no_data_writes,
  }
}

///|
/// Reads a member of the Stub, as `KindReader::read` says.
fn[R] OrdinaryReader::read(
  self : OrdinaryReader[R],
  key : String,
  value : Json,
  at : String,
) -> Bool {
  let { file, pointer, buckets, .. } = self.stub
  match key {
    "request" =>
      self.request = file.read_conditions(at, value, (at, json) => {
        file.read_json_condition(at, json)
      })
    "response" => self.response = (self.read_response)(at, value)
    "responses" =>
      self.responses = Some(file.read_responses(at, value, self.read_response))
    "variables" =>
      self.variables = file.read_variables(
        pointer,
        at,
        value,
        buckets=buckets.templates,
      )
    "dataWrites" =>
      self.data_writes = file.read_data_writes(pointer, at, value, buckets~)
    "scenario" => self.scenario = file.read_scenario(at, value)
    _ => return false
  }
  true
}

///|
/// What the Stub serves, with each of its responses finished by `finish`.
/// Reports a Stub that gives both or neither of `response` and `responses`.
fn[R, S] OrdinaryReader::serves(
  self : OrdinaryReader[R],
  finish : (R) -> S,
) -> Ordinary[S] {
  let finish_weighted = (response : WeightedResponse[R]) => WeightedResponse::{
    weight: response.weight,
    response: finish(response.response),
  }
  // A Stub with `response` has that one response, of weight 1, and takes
  // no pick.
  let single = match self.response {
    Some(response) => [finish_weighted({ weight: 1, response, })]
    None => []
  }
  let (responses, total_weight) = match self.responses {
    Some((responses, total)) => (responses.map(finish_weighted), Some(total))
    None => (single, None)
  }
  let { file, pointer, members, .. } = self.stub
  match (members.contains("response"), members.contains("responses")) {
    (true, true) =>
      file.error(
        pointer, "has \"response\" and \"responses\"; give exactly one of them",
      )
    (false, false) =>
      file.error(pointer, "needs \"response\", \"responses\" or \"crud\"")
    _ => ()
  }
  {
    request: self.request,
    scenario: self.scenario,
    responses: ReadOnlyArray::from_array(responses),
    total_weight,
    variables: self.variables,
    data_writes: self.data_writes,
  }
}

///|
/// What a Stub without `variables` writes: nothing.
let no_variable_writes : VariableWrites = {
  names: ReadOnlyArray::from_array([]),
  values: ReadOnlyArray::from_array([]),
}

///|
/// Reads the `variables` of the Stub at `stub_pointer`: the value `json` at
/// `pointer`, an object that maps the name of each Variable to its value.
/// Each value is a structured template, parsed whether or not a response
/// has `template` on, whose root must give a value, as the root of a
/// `json` must, and which may read the Data buckets `buckets`. Returns them
/// in the order written.
fn File::read_variables(
  self : File,
  stub_pointer : String,
  pointer : String,
  json : Json,
  buckets~ : @template.Buckets,
) -> VariableWrites {
  guard json is Object(members) else {
    self.error(pointer, "must be an object")
    return no_variable_writes
  }
  let reader = self.template_reader(stub_pointer, buckets, templated=true)
  let names = []
  let values = []
  for name, value in members {
    let field = child_pointer(pointer, name)
    if !is_variable_name(name) {
      self.error(
        field,
        "is not a Variable name: 1 to \{max_variable_name} ASCII letters, digits, _ and -",
      )
      continue
    }
    names.push(name)
    values.push(reader.json(value, field, role="a Variable's value"))
  }
  {
    names: ReadOnlyArray::from_array(names),
    values: ReadOnlyArray::from_array(values),
  }
}

///|
/// Reads a priority: a 32-bit integer.
fn File::read_priority(self : File, pointer : String, json : Json) -> Int32? {
  self
  .read_integer(
    pointer,
    json,
    min=@int.MIN_VALUE.to_int64(),
    max=@int.MAX_VALUE.to_int64(),
  )
  .map(n => n.to_int())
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
