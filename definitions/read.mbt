// Reading and validating Definition files. The JSON Schema in
// schema/v1/definitions.json is the contract: what it rejects, smock
// rejects too. Rules that span the definition set (unique Mock names,
// Hosts and Stub IDs, at most one Default Mock, Stubs and Data buckets
// that name a declared Mock, Data bucket names unique within their Mock)
// are beyond the Schema.

///|
/// Whether a file named `name` is YAML, as a Definition file: its name ends
/// in `.yaml` or `.yml`, in lower case.
pub fn is_yaml_name(name : String) -> Bool {
  name.has_suffix(".yaml") || name.has_suffix(".yml")
}

///|
/// Whether a file named `name` is JSON or YAML, as a Definition file: its
/// name ends in `.json`, `.yaml` or `.yml`, in lower case. Other files are
/// not Definition files, and the OpenAPI import reads and writes only
/// such names too.
pub fn is_json_or_yaml_name(name : String) -> Bool {
  name.has_suffix(".json") || is_yaml_name(name)
}

///|
/// Parses a Definition file, JSON or YAML, into its top-level object, or
/// the problem that stops it from being read. A YAML file gives the tree of
/// the equivalent JSON file, so everything after parsing is shared.
fn parse_file(
  name : String,
  bytes : Bytes,
) -> Result[Map[String, Json], Diagnostic] {
  let problem = (pointer : String, message : String) => {
    Err(Diagnostic::{ file: name, pointer, message, })
  }
  if !is_json_or_yaml_name(name) {
    return problem("", "a Definition file name ends in .json, .yaml or .yml")
  }
  let yaml = is_yaml_name(name)
  let text = @utf8.decode(bytes) catch {
    _ => return problem("", "not valid UTF-8")
  }
  let json = if yaml {
    @yaml.parse(text) catch {
      ParseError(pointer~, message~) => return problem(pointer, message)
    }
  } else {
    let json = @template.parse_json(text) catch {
      err => return problem("", "not valid JSON: \{err}")
    }
    if first_duplicate_key(text) is Some(pointer) {
      return problem(pointer, "duplicate key")
    }
    json
  }
  match json {
    Object(top) => Ok(top)
    _ => problem("", "must be an object")
  }
}

///|
/// The names of the Mocks the parsed files declare, so that a Stub may name
/// a Mock declared in any file, earlier or later.
fn declared_mocks(
  files : Array[(String, Result[Map[String, Json], Diagnostic])],
) -> Set[String] {
  let names = Set([])
  for file in files {
    guard file.1 is Ok(top) && top.get("mocks") is Some(Array(mocks)) else {
      continue
    }
    for mock in mocks {
      if mock is Object(mock) && mock.get("name") is Some(String(name)) {
        names.insert(name)
      }
    }
  }
  names
}

///|
/// Where a value is in a definition set: the Definition file it is in, and
/// the JSON Pointer to it within that file.
#derive(Debug, Eq)
priv struct Location {
  file : String
  pointer : String
}

///|
/// `<file>: <pointer>`, as problems name a place.
impl Show for Location with fn output(self, logger) {
  logger.write_string("\{self.file}: \{self.pointer}")
}

///|
/// A Mock's claim to what only one Mock may have, such as a Host: the
/// Mock's name and where the claim is made.
priv struct Claim {
  mock : String
  at : Location
}

///|
/// Reads Definition files one after another, collecting what they declare
/// and every problem in them.
priv struct Reader {
  diagnostics : Array[Diagnostic]
  /// The names of the Mocks any file of the set declares.
  declared : Set[String]
  /// The Mocks read so far.
  mocks : Array[MockDecl]
  /// Where each Mock name was first declared.
  mock_names : Map[String, Location]
  /// Each Host claimed so far, normalised, with its claim.
  hosts : Map[String, Claim]
  /// The claim of the Mock marked `default` so far, if any.
  mut default_mock : Claim?
  /// The Stubs read so far.
  stubs : Array[Stub]
  /// Where each Stub ID was first used: the Stub's `id` member.
  stub_ids : Map[String, Location]
  /// Where each Stub read so far is declared, by its ID: the Stub itself.
  stub_locations : Map[String, Location]
  /// The Data buckets read so far, each with the name of its Mock.
  buckets : Array[(String, DataBucket)]
  /// Where each Data bucket name was first declared, by Mock.
  bucket_names : Map[String, Map[String, Location]]
  /// The body files, by their name relative to the body-file subdirectory.
  body_files : Map[String, Bytes]
  /// The environment variables templates may read.
  env : @template.Env
  /// The Data buckets Stubs may read and write, by the name of their Mock:
  /// those any file of the set declares.
  mock_buckets : Map[String, MockBuckets]
  /// The Descriptor sets that the Mocks of any file of the set name.
  sets : DeclaredSets
  /// The most octets each block of a static gRPC reply's metadata may
  /// take, `--header-size-limit`.
  header_size_limit : Int32
}

///|
fn Reader::new(
  declared~ : Set[String],
  buckets~ : Map[String, Map[String, BucketKey]],
  body_files~ : Map[String, Bytes],
  env~ : @template.Env,
  sets~ : DeclaredSets,
  header_size_limit~ : Int32,
) -> Reader {
  let mock_buckets = Map([])
  for mock, keys in buckets {
    mock_buckets[mock] = MockBuckets::new(keys)
  }
  {
    diagnostics: [],
    declared,
    body_files,
    env,
    mock_buckets,
    sets,
    header_size_limit,
    mocks: [],
    mock_names: Map([]),
    hosts: Map([]),
    default_mock: None,
    stubs: [],
    stub_ids: Map([]),
    stub_locations: Map([]),
    buckets: [],
    bucket_names: Map([]),
  }
}

///|
/// Declares `mock`, at `pointer` in `file`, unless an earlier Mock has its
/// name. Then claims its Hosts, unless another Mock claims one of them
/// already, and makes it the Default Mock when it is marked `default`,
/// unless an earlier Mock is.
fn Reader::declare_mock(
  self : Reader,
  file : File,
  pointer : String,
  mock : MockDecl,
) -> Unit {
  let name = mock.name
  let name_pointer = child_pointer(pointer, "name")
  if self.mock_names.get(name) is Some(earlier) {
    file.error(
      name_pointer,
      "the Mock name \{name.escape()} is already declared at \{earlier}",
    )
    return
  }
  self.mock_names[name] = file.at(name_pointer)
  self.mocks.push(mock)
  for declared in mock.hosts {
    let (host, host_pointer) = declared
    let host = normalize_host(host)
    match self.hosts.get(host) {
      Some({ mock: owner, .. }) if owner == name => ()
      Some({ mock: owner, at: earlier, }) =>
        file.error(
          host_pointer,
          "the Host \{host.escape()} is already claimed by the Mock \{owner.escape()} at \{earlier}",
        )
      None => self.hosts[host] = { mock: name, at: file.at(host_pointer), }
    }
  }
  if mock.default is Some(default_pointer) {
    match self.default_mock {
      Some({ mock: owner, at: earlier, }) =>
        file.error(
          default_pointer,
          "the Default Mock is already \{owner.escape()}, marked at \{earlier}",
        )
      None =>
        self.default_mock = Some({ mock: name, at: file.at(default_pointer), })
    }
  }
}

///|
/// Declares `stub`, at `pointer` in `file`, unless an earlier Stub has its
/// ID or no file declares its Mock.
fn Reader::declare_stub(
  self : Reader,
  file : File,
  pointer : String,
  stub : Stub,
) -> Unit {
  let mut ok = stub.id != "" && stub.mock != ""
  if stub.id != "" {
    let id_pointer = child_pointer(pointer, "id")
    match self.stub_ids.get(stub.id) {
      Some(earlier) => {
        file.error(
          id_pointer,
          "the Stub ID \{stub.id.escape()} is already used at \{earlier}",
        )
        ok = false
      }
      None => self.stub_ids[stub.id] = file.at(id_pointer)
    }
  }
  if stub.mock != "" && !self.declared.contains(stub.mock) {
    file.error(
      child_pointer(pointer, "mock"),
      "no file declares the Mock \{stub.mock.escape()}",
    )
    ok = false
  }
  if ok {
    self.stubs.push(stub)
    self.stub_locations[stub.id] = file.at(pointer)
  }
}

///|
/// Reads the Definition file `name`, parsed as `parsed`.
fn Reader::read_file(
  self : Reader,
  name : String,
  parsed : Result[Map[String, Json], Diagnostic],
) -> Unit {
  let file = File::{
    name,
    diagnostics: self.diagnostics,
    body_files: Some(self.body_files),
    env: self.env,
    buckets: self.mock_buckets,
    sets: self.sets,
    header_size_limit: self.header_size_limit,
  }
  let top = match parsed {
    Ok(top) => top
    Err(problem) => {
      self.diagnostics.push(problem)
      return
    }
  }
  // Without version, a file is read as version 1. The rest of a file in
  // another version means something else, so it is not read.
  match top.get("version") {
    None | Some(Number(1.0, ..)) => ()
    Some(_) => {
      file.error("/version", "must be 1, the only format version")
      return
    }
  }
  for key, value in top {
    let pointer = child_pointer("", key)
    match key {
      "version" => ()
      "mocks" =>
        for i, mock in file.array(pointer, value) {
          let mock_pointer = child_pointer(pointer, i.to_string())
          if file.read_mock(mock_pointer, mock) is Some(mock) {
            self.declare_mock(file, mock_pointer, mock)
          }
        }
      "stubs" =>
        for i, stub in file.array(pointer, value) {
          let stub_pointer = child_pointer(pointer, i.to_string())
          if file.read_stub(stub_pointer, stub) is Some(stub) {
            self.declare_stub(file, stub_pointer, stub)
          }
        }
      "data" =>
        for i, entry in file.array(pointer, value) {
          let entry_pointer = child_pointer(pointer, i.to_string())
          if file.read_bucket(entry_pointer, entry) is Some((mock, bucket)) {
            self.declare_bucket(file, entry_pointer, mock, bucket)
          }
        }
      _ => file.unknown_field(pointer)
    }
  }
}

///|
/// One Definition file being read: its name and where its problems go.
///
/// The readers report every problem they find and return what they could
/// read. A definition set with any problem never becomes a snapshot, so
/// what they return then does not matter.
priv struct File {
  name : String
  diagnostics : Array[Diagnostic]
  /// The body files of the set, which Stubs refer to, or `None` for an
  /// Ephemeral Stub, whose body must be inline.
  body_files : Map[String, Bytes]?
  /// The environment variables templates may read.
  env : @template.Env
  /// The Data buckets a Stub may read and write, by the name of the Mock
  /// that declares them. A Mock that declares none is not listed.
  buckets : Map[String, MockBuckets]
  /// The Descriptor sets that the Mocks name, which tell a gRPC Stub.
  sets : DeclaredSets
  /// The most octets each block of a static gRPC reply's metadata may
  /// take, `--header-size-limit`.
  header_size_limit : Int32
}

///|
/// Where the value at `pointer` in the file is.
fn File::at(self : File, pointer : String) -> Location {
  { file: self.name, pointer, }
}

///|
fn File::error(self : File, pointer : String, message : String) -> Unit {
  self.diagnostics.push({ file: self.name, pointer, message, })
}

///|
fn File::unknown_field(self : File, pointer : String) -> Unit {
  self.error(pointer, "is not a known field")
}

///|
/// Reports `key` missing from `object`, the value at `pointer`.
fn File::require(
  self : File,
  object : Map[String, Json],
  pointer : String,
  key : String,
) -> Unit {
  if !object.contains(key) {
    self.error(pointer, "needs \"\{key}\"")
  }
}

///|
/// Reads a response status: an integer from 200 to 599.
fn File::read_status(self : File, pointer : String, json : Json) -> Int32 {
  self
  .read_integer(pointer, json, min=200L, max=599L)
  .map_or(0, n => n.to_int())
}

///|
/// Reads an integer from `min` to `max`, which a JSON number holds exactly,
/// or reports that the value must be one.
fn File::read_integer(
  self : File,
  pointer : String,
  json : Json,
  min~ : Int64,
  max~ : Int64,
) -> Int64? {
  match json {
    Number(n, ..) if n == n.floor() &&
      n >= min.to_double() &&
      n <= max.to_double() => Some(n.to_int64())
    _ => {
      self.error(pointer, "must be an integer from \{min} to \{max}")
      None
    }
  }
}

///|
/// Reads a string that contains none of the characters in `forbidden`, or
/// reports `message`.
fn File::string_without(
  self : File,
  pointer : String,
  json : Json,
  forbidden : String,
  message : String,
) -> String? {
  guard self.string(pointer, json) is Some(value) else { return None }
  if value.contains_any(chars=forbidden) {
    self.error(pointer, message)
    return None
  }
  Some(value)
}

///|
/// Reads a reference to a body file and returns the file's bytes, as
/// `body_file` finds them.
fn File::read_body_file(self : File, pointer : String, json : Json) -> Bytes {
  guard self.body_files is Some(_) else {
    self.error(
      pointer, "is not allowed in an Ephemeral Stub, whose body must be inline: give \"body\" instead",
    )
    return b""
  }
  guard self.string(pointer, json) is Some(path) else { return b"" }
  self.body_file(pointer, path).unwrap_or(b"")
}

///|
/// The bytes of the body file `path`, the value at `pointer`, or `None`,
/// with the problem reported, when there is none. The path is relative to
/// the body-file subdirectory and stays inside it: its names are not empty,
/// and none starts with `.`, as smock skips such files. It is called only
/// for a Definition file, whose File has the set's body files:
/// `read_body_file` refuses a `bodyFile` in an Ephemeral Stub before it
/// calls it, and a Mock's Descriptor set and a Data bucket's `jsonFile`
/// are read only from Definition files.
fn File::body_file(self : File, pointer : String, path : String) -> Bytes? {
  if !is_inside(path) {
    self.error(
      pointer, "must be a path inside the body-file subdirectory, such as users/1.json, with no name starting with .",
    )
    return None
  }
  let found = match self.body_files {
    Some(body_files) => body_files.get(path)
    None =>
      abort(
        "a body file is looked up only for a Definition file, which has the set's body files",
      )
  }
  match found {
    Some(bytes) => Some(bytes)
    None => {
      self.error(
        pointer,
        "no body file \{path.escape()} in the body-file subdirectory",
      )
      None
    }
  }
}

///|
/// Reads a name or an ID: a non-empty string.
fn File::name(self : File, pointer : String, json : Json) -> String? {
  match json {
    String(value) if value != "" => Some(value)
    _ => {
      self.error(pointer, "must be a non-empty string")
      None
    }
  }
}

///|
fn File::string(self : File, pointer : String, json : Json) -> String? {
  match json {
    String(value) => Some(value)
    _ => {
      self.error(pointer, "must be a string")
      None
    }
  }
}

///|
/// The elements of an array, or none when `json` is not an array.
fn File::array(self : File, pointer : String, json : Json) -> Array[Json] {
  match json {
    Array(items) => items
    _ => {
      self.error(pointer, "must be an array")
      []
    }
  }
}

///|
/// The members of an object, or none when `json` is not an object.
fn File::object(
  self : File,
  pointer : String,
  json : Json,
) -> Map[String, Json]? {
  match json {
    Object(members) => Some(members)
    _ => {
      self.error(pointer, "must be an object")
      None
    }
  }
}

///|
/// The JSON Pointer (RFC 6901) to member or element `key` of the value at
/// `pointer`, with `key` escaped: `~` as `~0` and `/` as `~1`. The
/// pointers of Diagnostics are built with it, so a pointer built with it
/// elsewhere joins theirs.
pub fn child_pointer(pointer : String, key : String) -> String {
  let escaped = key
    .replace_all(old="~", new="~0")
    .replace_all(old="/", new="~1")
  "\{pointer}/\{escaped}"
}
