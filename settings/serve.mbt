///|
/// How smock writes its log entries.
#derive(Debug, Eq)
pub(all) enum LogFormat {
  /// One JSON object per line, on stderr, in smock's own shape.
  Json
  /// The Mockoon CLI's envelope, on stdout, for every line, with a
  /// `Transaction recorded` line for each request a Mock handles.
  Mockoon
}

///|
/// What a `ServeSettings` holds before `--log-format` is read.
impl Default for LogFormat with fn default() {
  Json
}

///|
/// The settings of `smock serve`. Every setting is a flag, such as
/// `--port`, with a matching environment variable, such as `SMOCK_PORT`. The
/// flag wins over the variable, and the variable over the default. Settings
/// never live in Definition files.
///
/// A new setting is a field here and a row of a table below, which gives its
/// name, its help, its default and how it is read into its field. `Default`
/// gives no setting's default: it is what the first row starts from, with
/// nothing read.
#derive(Debug, Default)
pub(all) struct ServeSettings {
  /// The definitions directory, or `None` for no Definition files.
  dir : String?
  /// The plain port. 0 asks the system for a free port.
  port : Int32
  /// The TLS port. 0 asks the system for a free port.
  tls_port : Int32
  /// The certificate and key files for the TLS port, or `None` when none
  /// are configured: smock then generates a self-signed certificate. It is
  /// the default certificate: a handshake gets it unless its SNI chooses one
  /// of `tls_mock_certs`.
  tls : TlsFiles?
  /// The certificate and key files of single Mocks, by Mock name: a
  /// handshake whose SNI is a Host of one of these Mocks gets its pair.
  tls_mock_certs : Map[String, TlsFiles]
  /// Whether the TLS port offers HTTP/2 by ALPN, `h2` before `http/1.1`,
  /// with every certificate. Off, it offers `http/1.1` alone. It does not
  /// change the plain port.
  tls_http2 : Bool
  /// The admin port, where the Admin API, the probes and the metrics are
  /// served. 0 asks the system for a free port.
  admin_port : Int32
  /// Whether the Admin API needs a bearer token.
  admin_auth : Bool
  /// The file that holds the Admin API token, if one is set. Without it, the
  /// token comes from the environment variable `SMOCK_ADMIN_TOKEN`.
  admin_token_file : String?
  /// How many replicas the deployment runs, as the Admin API's replica
  /// warning tells it.
  replicas : Int32
  /// The request header that carries the Session, as W3C Baggage. Header
  /// names are compared case-insensitively.
  session_header : String
  /// The member of the Session header whose value is the Session key.
  session_member : String
  log_format : LogFormat
  /// The body-file subdirectory of the definitions directory.
  body_file_dir : String
  /// The environment variables templates may read, as `--template-env`
  /// lists them: each name once, in the order given.
  template_env : Array[String]
  /// The most bytes a request head may take: its request line and header
  /// fields. Over HTTP/2, the most octets of a header list, counted as RFC
  /// 7541, section 4.1, counts it; twice it is moonhttp's bound, which
  /// smock advertises as SETTINGS_MAX_HEADER_LIST_SIZE.
  header_size_limit : Int32
  /// The most header fields a request may have. Over HTTP/2, they are the
  /// regular fields, with several `cookie` fields counted as one.
  header_count_limit : Int32
  /// The longest request body, in bytes.
  body_limit : Int32
  /// The most streams an HTTP/2 connection may have in progress at once,
  /// from 1 to 1000: smock advertises it as SETTINGS_MAX_CONCURRENT_STREAMS
  /// and refuses a stream past it.
  http2_max_concurrent_streams : Int32
  /// How long, in milliseconds, a request may take to arrive, from its first
  /// byte to its last.
  read_timeout_ms : Int32
  /// How long, in milliseconds, a connection may wait for its next request.
  idle_timeout_ms : Int32
  /// How long, in milliseconds, a write to a client may make no progress:
  /// a write that waits on the client that long ends the connection.
  write_timeout_ms : Int32
  /// How long, in milliseconds, smock may drain after SIGTERM before it
  /// cuts the responses, Server-Sent Event streams and delays still in
  /// progress and exits.
  drain_timeout_ms : Int32
  /// The seed of the process generator, from 0 to 2^53 - 1, or `None` for
  /// one that smock picks at startup.
  seed : UInt64?
  /// Whether smock records requests in the Journal.
  journal : Bool
  /// The most entries the Journal holds.
  journal_max_entries : Int32
  /// The most bytes the Journal's entries take, as they count them, when
  /// `--journal-max-bytes` or `SMOCK_JOURNAL_MAX_BYTES` sets it. `None`
  /// leaves it to the memory limit, which `smock serve` reads at startup
  /// (`ByteBound::journal`).
  journal_max_bytes : ByteBound?
  /// The most bytes of a request body a Journal entry keeps.
  journal_body_limit : Int32
  /// The most bytes the per-Session state of the whole process takes, as
  /// it counts them, when `--state-max-bytes` or `SMOCK_STATE_MAX_BYTES`
  /// sets it. `None` leaves it to the memory limit, which `smock serve`
  /// reads at startup (`ByteBound::state`).
  state_max_bytes : ByteBound?
}

///|
/// The PEM files the TLS port presents.
#derive(Debug)
pub(all) struct TlsFiles {
  /// The certificate chain: the leaf certificate, then the certificates
  /// that issued it.
  cert_file : String
  /// The private key of the leaf certificate.
  key_file : String
}

///|
/// The definitions directory, and the ports with their certificates and
/// token.
let listener_settings : Array[Setting] = [
  {
    name: "dir",
    about: "The definitions directory. Without it, smock serves one empty Default Mock.",
    default: None,
    read: (s, given) => { ..s, dir: given.optional(), },
  },
  {
    name: "port",
    about: "The plain HTTP port. 0 picks a free port.",
    default: Some("8080"),
    read: (s, given) => { ..s, port: given.port(), },
  },
  {
    name: "tls-port",
    about: "The HTTPS port, separate from the plain port. 0 picks a free port.",
    default: Some("8443"),
    read: (s, given) => {
      ..s,
      tls_port: given.port(others=[("port", s.port)]),
    },
  },
  {
    name: "tls-cert-file",
    about: "The PEM certificate chain for the HTTPS port: the leaf certificate, then its intermediates. Without it and --tls-key-file, smock generates a self-signed certificate in memory for localhost, 127.0.0.1, ::1 and every Mock Host.",
    default: None,
    // The next row reads it, since one is refused without the other.
    read: (s, _) => s,
  },
  {
    name: "tls-key-file",
    about: "The PEM private key of the leaf certificate in --tls-cert-file.",
    default: None,
    read: (s, given) => {
      ..s,
      tls: tls_files(given.other("tls-cert-file"), given),
    },
  },
  {
    name: "tls-mock-certs",
    about: "Certificates of single Mocks, chosen by SNI: a JSON object that maps each Mock name to its PEM files, such as {\"users\":{\"certFile\":\"/certs/users/tls.crt\",\"keyFile\":\"/certs/users/tls.key\"}}. A handshake whose SNI is a Host of a listed Mock gets that Mock's certificate; any other gets the default certificate: --tls-cert-file, or without it the self-signed one. Empty by default.",
    default: None,
    read: (s, given) => { ..s, tls_mock_certs: given.mock_certs(), },
  },
  {
    name: "tls-http2",
    about: "Whether the HTTPS port offers HTTP/2 by ALPN: on or off. On, it offers h2, then http/1.1, with every certificate; off, http/1.1 alone. The plain port serves h2c either way.",
    default: Some("on"),
    read: (s, given) => { ..s, tls_http2: given.on_off(), },
  },
  {
    name: "admin-port",
    about: "The Admin API port, separate from the plain and TLS ports. 0 picks a free port.",
    default: Some("9090"),
    read: (s, given) => {
      let others = [("port", s.port), ("tls-port", s.tls_port)]
      { ..s, admin_port: given.port(others~), }
    },
  },
  {
    name: "admin-auth",
    about: "Whether the Admin API needs a bearer token: on or off. Turn it off only for local use.",
    default: Some("on"),
    read: (s, given) => { ..s, admin_auth: given.on_off(), },
  },
  {
    name: "admin-token-file",
    about: "A file that holds the Admin API token. Without it, the token comes from the environment variable SMOCK_ADMIN_TOKEN.",
    default: None,
    read: (s, given) => { ..s, admin_token_file: given.optional(), },
  },
]

///|
/// How many replicas the Admin API's replica warning tells of.
let replicas_setting : Setting = {
  name: "replicas",
  about: "How many replicas the deployment runs, from 1 to \{max_replicas}. Above 1, every Admin API response warns that state is per replica.",
  default: Some("1"),
  read: (s, given) => { ..s, replicas: given.int(min=1, max=max_replicas), },
}

///|
/// How a request names its Session.
let session_settings : Array[Setting] = [
  {
    name: "session-header",
    about: "The request header that carries the Session, as W3C Baggage, on requests and Admin API calls.",
    default: Some("baggage"),
    read: (s, given) => {
      let reason = "must be a header name, such as baggage"
      { ..s, session_header: given.token(reason), }
    },
  },
  {
    name: "session-member",
    about: "The member of the Session header whose value is the Session key.",
    default: Some("smock-session"),
    read: (s, given) => {
      let reason = "must be a W3C Baggage key, such as smock-session"
      { ..s, session_member: given.token(reason), }
    },
  },
]

///|
/// How smock writes its log entries.
let log_format_setting : Setting = {
  name: "log-format",
  about: "The log format: json or mockoon.",
  default: Some("json"),
  read: (s, given) => { ..s, log_format: given.log_format(), },
}

///|
/// The body-file subdirectory: a setting of smock serve that smock check
/// and smock render share, as they share `template_env_setting`.
let body_file_dir_setting : Setting = {
  name: "body-file-dir",
  about: "The body-file subdirectory of the definitions directory.",
  default: Some("files"),
  read: (s, given) => { ..s, body_file_dir: given.inner_path(), },
}

///|
/// The environment variables templates may read: a setting of smock serve
/// that smock check and smock render share, so that all three load a
/// directory the same way.
let template_env_setting : Setting = {
  name: "template-env",
  about: "The environment variables templates may read as env.NAME, separated by commas, such as REGION,API_BASE. Their values are read once, at startup. A listed value can show in responses, renderings and template error messages, so list only values that may be shown. A name is letters, digits and _, starting with a letter or _, and cannot start with SMOCK_. None by default.",
  default: None,
  read: (s, given) => { ..s, template_env: given.environment_names(), },
}

///|
/// The most bytes a request head may take, and each block of a gRPC
/// reply's metadata: a setting of smock serve that smock check and smock
/// render share, since a static reply over it does not load.
let header_size_limit_setting : Setting = {
  name: "header-size-limit",
  about: "The most bytes a request head (request line and header fields) may take, from 1 to \{max_size}. Larger heads get 431. Over HTTP/2, a header list is counted as RFC 7541 counts it, each field with 32 octets more, and a larger one gets 431 on its stream; a header block over twice the limit closes the connection. It also bounds each block of a gRPC reply's metadata, its header block and its trailers, counted the same way: a static reply over it does not load, and a rendered one gets INTERNAL instead.",
  default: Some("16384"),
  read: (s, given) => {
    ..s,
    header_size_limit: given.int(min=1, max=max_size),
  },
}

///|
/// The settings of smock serve that decide how the definitions directory is
/// loaded, which smock check and smock render take too.
let loading_settings : Array[Setting] = [
  body_file_dir_setting, template_env_setting, header_size_limit_setting,
]

///|
/// What requests, connections, the Journal and the state may take, and the
/// seed.
let limit_settings : Array[Setting] = [
  {
    name: "header-count-limit",
    about: "The most header fields a request may have, from 1 to \{max_size}. More get 431.",
    default: Some("100"),
    read: (s, given) => {
      ..s,
      header_count_limit: given.int(min=1, max=max_size),
    },
  },
  {
    name: "body-limit",
    about: "The longest request body, in bytes, from 0 to \{max_size}. Longer bodies get 413, and a gRPC call RESOURCE_EXHAUSTED.",
    default: Some("10485760"),
    read: (s, given) => { ..s, body_limit: given.int(min=0, max=max_size), },
  },
  {
    name: "http2-max-concurrent-streams",
    about: "The most streams an HTTP/2 connection may have in progress at once, from 1 to \{max_http2_streams}. A stream past it is refused with REFUSED_STREAM.",
    default: Some("100"),
    read: (s, given) => {
      let streams = given.int(min=1, max=max_http2_streams)
      { ..s, http2_max_concurrent_streams: streams, }
    },
  },
  {
    name: "read-timeout-ms",
    about: "How long a request may take to arrive from its first byte to its last, in milliseconds, from 1 to \{max_duration_ms}. Then the connection closes; over HTTP/2, a request that does not arrive in time resets its stream instead.",
    default: Some("30000"),
    read: (s, given) => {
      ..s,
      read_timeout_ms: given.int(min=1, max=max_duration_ms),
    },
  },
  {
    name: "idle-timeout-ms",
    about: "How long a connection may wait for a request, in milliseconds, from 1 to \{max_duration_ms}. Then it closes.",
    default: Some("60000"),
    read: (s, given) => {
      ..s,
      idle_timeout_ms: given.int(min=1, max=max_duration_ms),
    },
  },
  {
    name: "write-timeout-ms",
    about: "How long a write to a client may make no progress, as when the client stops reading, in milliseconds, from 1 to \{max_duration_ms}. Then the connection closes.",
    default: Some("30000"),
    read: (s, given) => {
      ..s,
      write_timeout_ms: given.int(min=1, max=max_duration_ms),
    },
  },
  {
    name: "drain-timeout-ms",
    about: "How long smock may drain after SIGTERM, in milliseconds, from 0 to \{max_duration_ms}: responses in progress, Server-Sent Event streams and delays still running then are cut, and smock exits.",
    default: Some("20000"),
    read: (s, given) => {
      ..s,
      drain_timeout_ms: given.int(min=0, max=max_duration_ms),
    },
  },
  {
    name: "seed",
    about: "The seed of the process random generator, from 0 to \{max_seed}. Faults of Stubs without their own seed draw from it. Without it, smock picks a seed at startup and logs it.",
    default: None,
    read: (s, given) => { ..s, seed: given.parsed(parse_seed, seed_reason()), },
  },
  {
    name: "journal",
    about: "Whether smock records the requests it receives in the Journal: on or off. Off, it records none, and Journal queries are refused.",
    default: Some(if journal_defaults.enabled { "on" } else { "off" }),
    read: (s, given) => { ..s, journal: given.on_off(), },
  },
  {
    name: "journal-max-entries",
    about: "The most entries the Journal holds, from 1 to \{max_size}. Beyond it, the oldest entries are evicted.",
    default: Some(journal_defaults.max_entries.to_string()),
    read: (s, given) => {
      ..s,
      journal_max_entries: given.int(min=1, max=max_size),
    },
  },
  {
    name: "journal-max-bytes",
    about: "The most bytes the Journal's entries take: each counts 256, two per character of its request line, header fields, names and Near miss values, 32 per value its Near miss keeps from a form or an XML body, and the body bytes it keeps. Beyond it, the oldest entries are evicted. Default: a quarter of the memory limit of smock's cgroup (cgroup v2 memory.max), at least \{min_byte_bound} (1 MiB) and at most \{journal_defaults.max_bytes} (64 MiB); \{journal_defaults.max_bytes} when there is no limit or it cannot be read.",
    default: None,
    read: (s, given) => { ..s, journal_max_bytes: given.byte_bound(), },
  },
  {
    name: "journal-body-limit",
    about: "The most bytes of a request body a Journal entry keeps, from 0 to \{max_size}; the rest is cut. Its Near miss keeps the values of form fields and XML paths up to the same total, each counting 32 bytes more.",
    default: Some(journal_defaults.body_limit.to_string()),
    read: (s, given) => {
      ..s,
      journal_body_limit: given.int(min=0, max=max_size),
    },
  },
  {
    name: "state-max-bytes",
    about: "The most bytes the per-Session state of the whole process takes, across every Mock and Session: each Mock and Session that holds Variables counts its Mock name, its Session key and 64; each Variable counts its name, 64, and its value as compact JSON with 16 more per JSON value in it. A request or an Admin API set whose writes would pass it writes nothing and gets 507, and a gRPC call RESOURCE_EXHAUSTED. Scenario state does not count. Default: an eighth of the memory limit of smock's cgroup (cgroup v2 memory.max), at least \{min_byte_bound} (1 MiB) and at most \{@engine.default_state_max_bytes} (64 MiB); \{@engine.default_state_max_bytes} when there is no limit or it cannot be read.",
    default: None,
    read: (s, given) => { ..s, state_max_bytes: given.byte_bound(), },
  },
]

///|
/// The settings of `smock serve`, in the order of its help.
let serve_settings : Array[Setting] = [
  ..listener_settings, replicas_setting, ..session_settings, log_format_setting,
  ..loading_settings, ..limit_settings,
]

///|
/// The settings of `smock serve` in the order they are read. Of several
/// problems, the first in this order is reported.
let serve_settings_as_read : Array[Setting] = [
  ..listener_settings, log_format_setting, body_file_dir_setting, ..session_settings,
  replicas_setting, template_env_setting, header_size_limit_setting, ..limit_settings,
]

///|
/// The Journal settings the engine has by default, which the Journal
/// settings default to.
let journal_defaults : @engine.JournalSettings = @engine.JournalSettings()

///|
/// The `serve` subcommand, with a flag and a variable for every setting.
pub fn serve_command() -> @argparse.Command {
  @argparse.Command(
    "serve",
    about="Serve the Mocks and Stubs of a definitions directory.",
    options=serve_settings.map(option),
  )
}

///|
/// Reads and checks the settings from the parsed `serve` subcommand.
pub fn ServeSettings::from_matches(
  matches : @argparse.Matches,
) -> ServeSettings raise InvalidSetting {
  read_settings(serve_settings_as_read, matches)
}

///|
/// A port, 0 for a free one. It differs from each of `others`, ports read
/// before it with the names of their settings, unless it is 0.
fn Given::port(
  self : Given,
  others~ : Array[(String, Int32)] = [],
) -> Int32 raise InvalidSetting {
  let port = self.int(min=0, max=65535)
  for other in others {
    let (name, taken) = other
    if port != 0 && port == taken {
      raise self.refused(
        "must differ from --\{name} (\{env_name(name)})",
        value=port.to_string(),
      )
    }
  }
  port
}

///|
/// The certificate and key files of the TLS port, or `None` when neither is
/// given: one needs the other.
fn tls_files(cert : Given, key : Given) -> TlsFiles? raise InvalidSetting {
  match (cert.optional(), key.optional()) {
    (Some(cert_file), Some(key_file)) => Some({ cert_file, key_file, })
    (None, None) => None
    (Some(_), None) => raise cert.refused(needs(key))
    (None, Some(_)) => raise key.refused(needs(cert))
  }
}

///|
/// Why a setting is refused without `other`.
fn needs(other : Given) -> String {
  "needs --\{other.name} (\{env_name(other.name)}) as well"
}

///|
/// The name of a log format.
fn Given::log_format(self : Given) -> LogFormat raise InvalidSetting {
  match self.text() {
    Some("json") => Json
    Some("mockoon") => Mockoon
    _ => raise self.refused("must be json or mockoon")
  }
}

///|
/// A byte bound, the Journal's or the per-Session state's, when its flag
/// or its variable sets it, with which of them did.
fn Given::byte_bound(self : Given) -> ByteBound? raise InvalidSetting {
  guard self.text() is Some(_) else { return None }
  let max_bytes = self.int(min=1, max=max_size)
  let source : ByteBoundSource = match self.matches.sources.get(self.name) {
    Some(Env) => Variable
    _ => Flag
  }
  Some({ max_bytes, source, })
}

///|
/// The value of the per-Mock certificates setting: a JSON object that maps
/// each Mock name to `{"certFile": <path>, "keyFile": <path>}`. Without it,
/// no Mock has a certificate of its own.
fn Given::mock_certs(
  self : Given,
) -> Map[String, TlsFiles] raise InvalidSetting {
  guard self.text() is Some(text) else { return Map([]) }
  let entry_format = "{\"certFile\": <path>, \"keyFile\": <path>}"
  let not_a_map = "must be a JSON object that maps each Mock name to \{entry_format}"
  let json = @json.parse(text) catch { _ => raise self.refused(not_a_map) }
  guard json is Object(entries) else { raise self.refused(not_a_map) }
  let out : Map[String, TlsFiles] = Map([])
  for mock, entry in entries {
    if mock == "" {
      raise self.refused("a Mock name must not be empty")
    }
    guard entry is Object(fields) &&
      fields.length() == 2 &&
      fields.get("certFile") is Some(String(cert_file)) &&
      fields.get("keyFile") is Some(String(key_file)) &&
      cert_file != "" &&
      key_file != "" else {
      raise self.refused(
        "the entry of the Mock \{mock.escape()} must be \{entry_format}, with paths that are not empty",
      )
    }
    out[mock] = { cert_file, key_file, }
  }
  out
}

///|
/// The most concurrent streams an HTTP/2 connection can be allowed. Each
/// may hold a request body of up to the body limit.
let max_http2_streams : Int32 = 1000

///|
/// The most replicas a deployment can declare.
let max_replicas : Int32 = 10000

///|
/// The longest timeout, in milliseconds: the largest `Int`, about 24 days.
let max_duration_ms : Int32 = 0x7fffffff
