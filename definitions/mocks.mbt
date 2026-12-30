// The Mocks that Definition files declare, as read: their Hosts, their
// answer when no Stub matches, and their `grpc`.

///|
/// A Mock as a Definition file declares it.
priv struct MockDecl {
  name : String
  /// The Hosts, as declared, each with its JSON Pointer.
  hosts : Array[(String, String)]
  /// The JSON Pointer of `default` when it is true.
  default : String?
  /// The status of the response when no Stub matches.
  no_match_status : Int32
  /// The header fields of the response when no Stub matches.
  no_match_headers : Array[(String, String)]
  /// Whether the Journal records the requests the Mock answers.
  journal : Bool
  /// The Descriptor set that `grpc.descriptorSet` names, decoded, if any.
  descriptor_set : @protobuf.DescriptorSet?
  /// Whether the Mock's built-in health service answers: `grpc.health`.
  health : Bool
  /// The files that the Mock's built-in reflection service answers with,
  /// when `grpc.reflection` turns it on (`GrpcFields`).
  reflection : ReadOnlyArray[Bytes]?
}

///|
/// The Mock of a set that declares none.
let undeclared_mock : MockDecl = {
  name: "default",
  hosts: [],
  default: None,
  no_match_status: 404,
  no_match_headers: [],
  journal: true,
  descriptor_set: None,
  health: false,
  reflection: None,
}

///|
/// Reads a Mock. It has none when it has no usable name.
fn File::read_mock(self : File, pointer : String, json : Json) -> MockDecl? {
  guard json is Object(mock) else {
    self.error(pointer, "must be an object")
    return None
  }
  let mut name = None
  let mut hosts = []
  let mut default = None
  let mut no_match_status = 404
  let mut no_match_headers = []
  let mut journal = true
  let mut grpc = no_grpc
  for key, value in mock {
    let field = child_pointer(pointer, key)
    match key {
      "name" => name = self.name(field, value)
      "hosts" => hosts = self.read_hosts(field, value)
      "default" =>
        match value {
          True => default = Some(field)
          False => ()
          _ => self.error(field, "must be true or false")
        }
      "noMatch" => {
        let (status, headers) = self.read_no_match(field, value)
        no_match_status = status
        no_match_headers = headers
      }
      "journal" =>
        match value {
          True => journal = true
          False => journal = false
          _ => self.error(field, "must be true or false")
        }
      "grpc" => grpc = self.read_grpc(field, value)
      _ => self.unknown_field(field)
    }
  }
  self.require(mock, pointer, "name")
  name.map(name => {
    name,
    hosts,
    default,
    no_match_status,
    no_match_headers,
    journal,
    descriptor_set: grpc.descriptor_set,
    health: grpc.health,
    reflection: grpc.reflection,
  })
}

///|
/// What a Mock's `grpc` gives.
priv struct GrpcFields {
  /// The Descriptor set that `descriptorSet` names, decoded, or `None`
  /// when it names none, or one that is not there or does not decode.
  descriptor_set : @protobuf.DescriptorSet?
  /// `health`: whether the built-in health service answers.
  health : Bool
  /// When `reflection` turns the built-in reflection service on, the files
  /// it answers with: each file of the set, in the order of the set, as
  /// the set encodes it without its SourceCodeInfo, none without a set.
  /// `None` when reflection is off, so that a Mock without it keeps no
  /// more than its set's model.
  reflection : ReadOnlyArray[Bytes]?
}

///|
/// What a Mock without `grpc` has: no Descriptor set and no built-in
/// service.
let no_grpc : GrpcFields = {
  descriptor_set: None,
  health: false,
  reflection: None,
}

///|
/// Reads a Mock's `grpc`, a closed object: the Descriptor set its
/// `descriptorSet` names, decoded, or none, with the problem reported, and
/// whether its `health` and `reflection` turn the built-in services on.
/// Each may be left out, so a Mock may turn a service on without a set.
/// With reflection on, the Mock also keeps the set's files as reflection
/// sends them.
fn File::read_grpc(self : File, pointer : String, json : Json) -> GrpcFields {
  guard json is Object(grpc) else {
    self.error(pointer, "must be an object")
    return no_grpc
  }
  let mut read = None
  let mut health = false
  let mut reflection = false
  for key, value in grpc {
    let field = child_pointer(pointer, key)
    match key {
      "descriptorSet" => read = self.read_descriptor_set(field, value)
      "health" => health = self.flag(field, value)
      "reflection" => reflection = self.flag(field, value)
      _ => self.unknown_field(field)
    }
  }
  let files = if !reflection {
    None
  } else if read is Some((_, bytes)) {
    // The set decoded, so its files split.
    Some(
      @protobuf.files_without_source_info(bytes) catch {
        _ => abort("a Descriptor set that decodes splits into its files")
      },
    )
  } else {
    Some(ReadOnlyArray::from_array([]))
  }
  { descriptor_set: read.map(read => read.0), health, reflection: files, }
}

///|
/// Reads `json`, the value at `pointer`, as a boolean, false by default:
/// any other value is a problem, and false.
fn File::flag(self : File, pointer : String, json : Json) -> Bool {
  match json {
    True => true
    False => false
    _ => {
      self.error(pointer, "must be true or false")
      false
    }
  }
}

///|
/// Reads the Descriptor set that `json`, the value at `pointer`, names: a
/// body file, with the path rules of `bodyFile`, that holds a
/// self-contained FileDescriptorSet in protobuf's binary encoding. It has
/// none, and each problem is reported, when the file is missing, does not
/// decode, or fails the checks of `@protobuf.read_descriptor_set`. The set
/// comes with the octets it was read from.
fn File::read_descriptor_set(
  self : File,
  pointer : String,
  json : Json,
) -> (@protobuf.DescriptorSet, Bytes)? {
  guard self.string(pointer, json) is Some(path) else { return None }
  guard self.body_file(pointer, path) is Some(bytes) else { return None }
  // `declared_sets` has read it already.
  let decoded = match self.sets.by_path.get(path) {
    Some(decoded) => decoded
    None => decode_set(bytes)
  }
  match decoded {
    Decoded(set) => Some((set, bytes))
    NotASet(NotDecoded(err)) => {
      self.error(
        pointer,
        "\{path.escape()}: not a Descriptor set, a FileDescriptorSet in protobuf's binary encoding: \{err}",
      )
      None
    }
    NotASet(Invalid(problems)) => {
      for problem in problems {
        self.error(pointer, "\{path.escape()}: \{problem}")
      }
      None
    }
  }
}

///|
/// Reads the Hosts of a Mock, each with its JSON Pointer.
fn File::read_hosts(
  self : File,
  pointer : String,
  json : Json,
) -> Array[(String, String)] {
  let out = []
  for i, host in self.array(pointer, json) {
    let field = child_pointer(pointer, i.to_string())
    match host {
      String(host) =>
        match host_problem(host) {
          None => out.push((host, field))
          Some(message) => self.error(field, message)
        }
      _ => self.error(field, not_a_host)
    }
  }
  out
}

///|
/// Why `host` cannot be a Host in a Definition file, as `smock check` says
/// it, or `None` when it can: the JSON Schema's `host` pattern, and the
/// rules the Schema cannot express (see `is_reachable_host`). Hosts that
/// repeat are not its concern. `smock import-openapi` checks its `--hosts`
/// with it, so a Host it takes always loads.
pub fn host_problem(host : String) -> String? {
  if is_host(host) && is_reachable_host(host) {
    None
  } else if host.contains("*") {
    Some("must be an exact name: Hosts have no wildcards")
  } else {
    Some(not_a_host)
  }
}

///|
/// What is wrong with a Host that is not one, such as `a b` or `:8080`.
let not_a_host : String = "must be a host name or an IP address, optionally with a port, such as users.example.com or [::1]:8080"

///|
/// Reads how a Mock answers when no Stub matches, and returns the status
/// and the header fields.
fn File::read_no_match(
  self : File,
  pointer : String,
  json : Json,
) -> (Int32, Array[(String, String)]) {
  let mut status = 404
  let mut headers = []
  guard json is Object(fields) else {
    self.error(pointer, "must be an object")
    return (status, headers)
  }
  for key, value in fields {
    let field = child_pointer(pointer, key)
    match key {
      "status" => status = self.read_status(field, value)
      "headers" =>
        headers = self
          .read_headers(field, value, http_fields(no_match_names_set_by_smock))
          .map(header => (header.0, header.1))
      _ => self.unknown_field(field)
    }
  }
  (status, headers)
}

///|
/// Whether `host`, which `is_host` accepts, is a Host a request can carry,
/// so that it can match: the value of a Host field, or an IPv6 address
/// without brackets, which then has no port; and not one that normalises
/// to no name, such as `.` or `:8080`. The JSON Schema cannot tell these
/// apart from the rest.
fn is_reachable_host(host : String) -> Bool {
  let value = if !host.contains("[") && host.find(":") != host.rev_find(":") {
    "[\{host}]"
  } else {
    host
  }
  @http1.is_host_value(value) && normalize_host(host) != ""
}

///|
/// Whether `s` can be a Host in a Definition file: letters, digits and
/// `.`, `_`, `:`, `[`, `]` and `-`, as the JSON Schema allows.
fn is_host(s : String) -> Bool {
  if s == "" {
    return false
  }
  for c in s {
    let ok = (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      "._:[]-".contains_char(c)
    if !ok {
      return false
    }
  }
  true
}
