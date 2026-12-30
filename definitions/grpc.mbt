// gRPC Stubs: a Stub whose exact path names a method of its Mock's
// Descriptor set, as `/helloworld.Greeter/SayHello` names `SayHello` of the
// service `helloworld.Greeter`. It is an ordinary Stub that carries its
// method. HTTP requests never match it, and it is shadowed only by gRPC
// Stubs. It is checked against its method's types when the files load, and
// the fields that make no sense on it are refused. Its replies are in
// grpc_reply.mbt, and its `json` condition in grpc_conditions.mbt.

///|
/// The method a Stub's exact path names in a Descriptor set.
priv struct NamedMethod {
  /// The path, such as `/helloworld.Greeter/SayHello`.
  path : String
  /// The method, as the set declares it.
  rpc : @protobuf.MethodDescriptor
  /// The set.
  set : @protobuf.DescriptorSet
}

///|
/// The method that `stub`, a Stub as written, names in its Mock's set, if
/// it is a gRPC Stub: its `mock` names a Mock with a set, and its exact
/// `request.path` names a method of it: `/`, a service's full name, `/`
/// and the name of one of its methods.
fn File::grpc_method_of(self : File, stub : Map[String, Json]) -> NamedMethod? {
  guard stub.get("mock") is Some(String(mock)) &&
    self.sets.by_mock.get(mock) is Some(set) &&
    stub.get("request") is Some(Object(request)) &&
    request.get("path") is Some(String(path)) &&
    set.find_method(path) is Some(rpc) else {
    return None
  }
  Some({ path, rpc, set, })
}

///|
/// Reads a gRPC Stub.
priv struct GrpcReader {
  named : NamedMethod
  /// Its responses are finished once the output type of its method is known
  /// to be served.
  ordinary : OrdinaryReader[(@protobuf.MessageDescriptor?) -> GrpcResponse]
  /// Its `json` condition and the JSON Pointer of it, read once the input
  /// type of its method is known to be served.
  mut json_condition : (String, Json)?
}

///|
fn GrpcReader::new(stub : WrittenStub, named : NamedMethod) -> GrpcReader {
  {
    named,
    ordinary: OrdinaryReader::new(stub, (at, json) => {
      stub.read_grpc_response(at, json, named.set)
    }),
    json_condition: None,
  }
}

///|
impl KindReader for GrpcReader with fn read(self, key, value, at) {
  guard key == "request" else { return self.ordinary.read(key, value, at) }
  let file = self.ordinary.stub.file
  self.ordinary.request = file.read_conditions(at, value, (at, json) => {
    self.json_condition = Some((at, json))
    None
  })
  true
}

///|
impl KindReader for GrpcReader with fn serves(self) {
  let { named: { path, rpc, set, } as named, ordinary, json_condition, } = self
  let { file, pointer, members, .. } = ordinary.stub
  let served = file.check_grpc_stub(pointer, members, named)
  // Its exact conditions on binary metadata are matched as a call's values
  // reach the Stubs, without their padding.
  let request = unpadded_conditions(ordinary.request)
  ordinary.request = match json_condition {
    Some((at, json)) => {
      let condition = file.read_grpc_condition(at, json, set, served.input)
      { ..request, body: condition.map(condition => Json(condition)), }
    }
    None => request
  }
  Grpc(ordinary.serves(finish => finish(served.output)), path~, rpc~)
}

///|
/// Checks the gRPC Stub `stub`, at `pointer`, against `named`, the method
/// its exact path names. Its fields must make sense on a gRPC Stub, as
/// `File::refuse_fields` says. The method must be unary. Its input type
/// must be served, as `File::check_input` says, and its output type, as
/// `File::check_output` says. Returns each of them that is served, and
/// neither for a streaming method.
fn File::check_grpc_stub(
  self : File,
  pointer : String,
  stub : Map[String, Json],
  named : NamedMethod,
) -> ServedTypes {
  self.refuse_fields(pointer, stub)
  let rpc = named.rpc
  let path = child_pointer(child_pointer(pointer, "request"), "path")
  let streaming = match (rpc.client_streaming, rpc.server_streaming) {
    (false, false) => None
    (true, false) => Some("client-streaming")
    (false, true) => Some("server-streaming")
    (true, true) => Some("bidi-streaming")
  }
  if streaming is Some(streaming) {
    self.error(
      path,
      "the method \{named.path[1:]} is \{streaming}, and smock serves only unary methods: streaming methods are planned for R3",
    )
    return { input: None, output: None, }
  }
  let input = named.set.input_of(rpc)
  let output = named.set.output_of(rpc)
  {
    input: if self.check_input(path, named.set, input) {
      Some(input)
    } else {
      None
    },
    output: if self.check_output(path, named.set, output) {
      Some(output)
    } else {
      None
    },
  }
}

///|
/// Reports each member of the gRPC Stub `stub`, at `pointer`, that a gRPC
/// Stub cannot give. It may give `id`, `mock`, `priority`, `scenario`,
/// `variables`, `dataWrites`, `fault`, `request.method` when it is `POST`,
/// `request.path`, `request.headers`, a `json` body condition, and
/// `headers`, `json`, `grpc`, `template` and `weight` in a reply. `query`,
/// `cookies`, every other body condition, another method, and a reply's
/// `status`, `body`, `bodyFile`, `events` and `llm` make no sense on a gRPC
/// Stub (`File::refuse_reply`). A member that no Stub has is reported as
/// unknown where it is read, and a method that is not an HTTP token as
/// such.
fn File::refuse_fields(
  self : File,
  pointer : String,
  stub : Map[String, Json],
) -> Unit {
  for key, value in stub {
    let at = child_pointer(pointer, key)
    match (key, value) {
      ("request", Object(request)) =>
        for name, condition in request {
          let field = child_pointer(at, name)
          match (name, condition) {
            ("method", String(meth)) if meth != "POST" && @http1.is_token(meth) =>
              self.error(
                field, "must be POST on a gRPC Stub, or left out: a gRPC call is always a POST",
              )
            ("query", _) =>
              self.no_sense(field, "a gRPC call's path has no query")
            ("cookies", _) =>
              self.no_sense(
                field, "a gRPC call sends metadata, which headers conditions match, not cookies",
              )
            ("body", String(_)) =>
              self.error(
                field,
                "an exact-text condition makes no sense on a gRPC Stub: \{matched_as_json}",
              )
            ("body", Object(body)) =>
              for kind, _ in body {
                if kind is ("pattern" | "form" | "xml") {
                  self.no_sense(child_pointer(field, kind), matched_as_json)
                }
              }
            _ => ()
          }
        }
      ("response", Object(response)) => self.refuse_reply(at, response)
      ("responses", Array(responses)) =>
        for i, response in responses {
          if response is Object(response) {
            self.refuse_reply(child_pointer(at, i.to_string()), response)
          }
        }
      _ => ()
    }
  }
}

///|
/// Why a body condition other than `json` makes no sense on a gRPC Stub.
let matched_as_json : String = "a call's message is matched as JSON, with a json condition"

///|
/// Reports each member of `response`, a reply of a gRPC Stub at `pointer`,
/// that it cannot give: `status`, `body`, `bodyFile`, `events` and `llm`,
/// which make no sense on a gRPC Stub. It may give `headers`, its initial
/// metadata, `json`, `grpc`, `template` and `weight`.
fn File::refuse_reply(
  self : File,
  pointer : String,
  response : Map[String, Json],
) -> Unit {
  for name, _ in response {
    let field = child_pointer(pointer, name)
    match name {
      "status" =>
        self.no_sense(
          field, "a gRPC reply's HTTP status is always 200, and grpc.status gives its gRPC status",
        )
      "body" | "bodyFile" =>
        self.no_sense(
          field, "its reply message is json, which smock encodes with the method's output type",
        )
      "events" =>
        self.no_sense(
          field, "a unary call gets one reply message, not an event stream",
        )
      "llm" =>
        self.no_sense(
          field, "an LLM reply is written in an LLM API's HTTP wire form",
        )
      _ => ()
    }
  }
}

///|
/// Reports that the member at `pointer` makes no sense on a gRPC Stub, for
/// the reason `why`.
fn File::no_sense(self : File, pointer : String, why : String) -> Unit {
  self.error(pointer, "makes no sense on a gRPC Stub: \{why}")
}

///|
/// The gRPC Stubs of `path`, the `:path` of a gRPC call, in matching order:
/// the Stubs of the Mock whose exact path it is. A gRPC call is matched
/// against these alone. Its Near miss is chosen among every gRPC Stub of
/// the Mock, those of `stubs` that are gRPC Stubs.
pub fn Mock::grpc_candidates(self : Mock, path : String) -> ReadOnlyArray[Stub] {
  match self.grpc_stubs.get(path) {
    Some(stubs) => stubs
    None => no_stubs
  }
}

///|
/// No Stubs.
let no_stubs : ReadOnlyArray[Stub] = ReadOnlyArray::from_array([])

///|
/// The gRPC Stubs of a Mock that has none, by path: none, shared by every
/// such Mock, so that a Mock without gRPC Stubs holds nothing new for them.
let no_grpc_stubs : Map[String, ReadOnlyArray[Stub]] = Map([])

///|
/// The gRPC Stubs among `stubs`, a Mock's Stubs in matching order, by their
/// exact path, each list in matching order.
fn grpc_stubs_by_path(
  stubs : ReadOnlyArray[Stub],
) -> Map[String, ReadOnlyArray[Stub]] {
  let by_path : Map[String, Array[Stub]] = Map([])
  for stub in stubs {
    if stub.grpc_path() is Some(path) {
      match by_path.get(path) {
        Some(list) => list.push(stub)
        None => by_path[path] = [stub]
      }
    }
  }
  let out = Map([])
  for path, list in by_path {
    out[path] = ReadOnlyArray::from_array(list)
  }
  out
}
