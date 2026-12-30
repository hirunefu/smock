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
/// Reads a Stub. Its ID or its Mock name is `""` when it has no usable one.
fn File::read_stub(self : File, pointer : String, json : Json) -> Stub? {
  guard json is Object(stub) else {
    self.error(pointer, "must be an object")
    return None
  }
  let mut id = ""
  let mut mock = ""
  let mut priority = None
  let mut request = no_conditions()
  let mut response = no_response
  let mut weighted = None
  let mut variables = no_variable_writes
  let mut data_writes = no_data_writes
  let mut fault = None
  let mut scenario = None
  let mut crud = None
  // The Data buckets it may read and write: those of its Mock, wherever
  // `mock` is among its members.
  let mock_buckets = match stub.get("mock") {
    Some(String(mock)) => self.buckets.get(mock).unwrap_or(no_mock_buckets)
    _ => no_mock_buckets
  }
  let buckets = mock_buckets.templates
  // Whether it is a gRPC Stub, wherever `mock` and `request` are among its
  // members, which decides how its responses are read.
  let grpc = self.grpc_method_of(stub)
  for key, value in stub {
    let field = child_pointer(pointer, key)
    match key {
      "id" => id = self.name(field, value).unwrap_or("")
      "mock" => mock = self.name(field, value).unwrap_or("")
      "request" =>
        request = self.read_conditions(field, value, grpc=grpc is Some(_))
      "response" =>
        response = self.read_response(
          pointer,
          field,
          value,
          buckets~,
          descriptor_set=grpc.map(named => named.set),
        )
      "responses" =>
        weighted = Some(
          self.read_responses(
            pointer,
            field,
            value,
            buckets~,
            descriptor_set=grpc.map(named => named.set),
          ),
        )
      "variables" =>
        variables = self.read_variables(pointer, field, value, buckets~)
      "dataWrites" =>
        data_writes = self.read_data_writes(
          pointer,
          field,
          value,
          buckets=mock_buckets,
        )
      "priority" => priority = self.read_priority(field, value)
      "fault" => fault = self.read_fault(field, value)
      "scenario" => scenario = self.read_scenario(field, value)
      "crud" => crud = self.read_crud(field, value, buckets=mock_buckets)
      _ => self.unknown_field(field)
    }
  }
  self.require(stub, pointer, "id")
  self.require(stub, pointer, "mock")
  let served = match grpc {
    Some(named) => self.check_grpc_stub(pointer, stub, named)
    None => { input: None, output: None, }
  }
  if grpc is Some(_) {
    // Its exact conditions on binary metadata are matched as a call's
    // values reach the Stubs, without their padding.
    request = unpadded_conditions(request)
  }
  if grpc is Some(named) {
    // Its `json` condition is read once its input type is known: checked
    // against it, and matched as smock prints a call's message, when it is
    // served.
    request = self.grpc_conditions(
      child_pointer(pointer, "request"),
      stub,
      request,
      named.set,
      served.input,
    )
  }
  if grpc is Some(named) && served.output is Some(output) {
    // Its static replies, encoded with its output type, are kept. An
    // error has no reply message.
    if stub.get("response") is Some(json) && !response.is_grpc_error() {
      response = {
        ..response,
        encoded: self.encode_reply(
          child_pointer(pointer, "response"),
          json,
          named.set,
          output,
        ),
      }
    }
    if weighted is Some((responses, _)) &&
      stub.get("responses") is Some(Array(items)) {
      let at = child_pointer(pointer, "responses")
      for i, item in items {
        if !responses[i].response.is_grpc_error() {
          let weighted = responses[i]
          responses[i] = {
            ..weighted,
            response: {
              ..weighted.response,
              encoded: self.encode_reply(
                child_pointer(at, i.to_string()),
                item,
                named.set,
                output,
              ),
            },
          }
        }
      }
    }
  }
  if stub.contains("crud") {
    // A CRUD Stub has `crud` in place of conditions, responses, a Scenario
    // clause and writes of its own.
    for name in not_beside_crud {
      if stub.contains(name) {
        self.error(
          child_pointer(pointer, name),
          "is not allowed beside \"crud\": a CRUD Stub serves its bucket with no conditions, responses, Scenario clause or writes of its own",
        )
      }
    }
    // A `crud` with a problem serves nothing; the Stub is still declared,
    // so that the problems of its ID and Mock are reported too.
    let crud = crud.unwrap_or({
      bucket: "",
      path: "/",
      headers: ReadOnlyArray::from_array([]),
    })
    return Some({ id, mock, priority, serves: Crud(crud), fault, })
  }
  match (stub.contains("response"), stub.contains("responses")) {
    (true, true) =>
      self.error(
        pointer, "has \"response\" and \"responses\"; give exactly one of them",
      )
    (false, false) =>
      self.error(pointer, "needs \"response\", \"responses\" or \"crud\"")
    _ => ()
  }
  // A Stub with `response` has that one response, of weight 1, and takes
  // no pick.
  let (responses, total_weight) = match weighted {
    Some((responses, total)) => (responses, Some(total))
    None => ([{ weight: 1, response, }], None)
  }
  Some({
    id,
    mock,
    priority,
    serves: Ordinary({
      request,
      scenario,
      responses: ReadOnlyArray::from_array(responses),
      total_weight,
      variables,
      data_writes,
      grpc_method: grpc.map(grpc => grpc.rpc),
    }),
    fault,
  })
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
