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
/// How `a` and `b` compare in byte-wise order of their UTF-8 encodings.
fn compare_bytes(a : String, b : String) -> Int32 {
  @utf8.encode(a).lexical_compare(@utf8.encode(b))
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
