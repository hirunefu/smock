///|
/// The settings of `smock serve` that decide how the definitions directory
/// is loaded, which `smock check` and `smock render` take too, by the same
/// names, flags and variables, so that all three load a directory the same
/// way. A new one is a field here and a row of `loading_settings`.
#derive(Debug)
pub(all) struct LoadingSettings {
  /// The body-file subdirectory of the definitions directory.
  body_file_dir : String
  /// The environment variables templates may read, as `--template-env`
  /// lists them: each name once, in the order given.
  template_env : Array[String]
  /// The most bytes a request head may take: its request line and header
  /// fields. Over HTTP/2, the most octets of a header list, counted as RFC
  /// 7541, section 4.1, counts it; twice it is moonhttp's bound, which
  /// smock advertises as SETTINGS_MAX_HEADER_LIST_SIZE. It also bounds each
  /// block of a gRPC reply's metadata.
  header_size_limit : Int32
}

///|
/// What the first row starts from, as `ServeSettings::unread` is.
fn LoadingSettings::unread() -> LoadingSettings {
  { body_file_dir: "", template_env: [], header_size_limit: 0, }
}

///|
/// Reads and checks the loading settings alone.
fn LoadingSettings::from_matches(
  matches : @argparse.Matches,
) -> LoadingSettings raise InvalidSetting {
  read_settings(loading_settings, LoadingSettings::unread(), matches)
}

///|
/// The rows of `LoadingSettings`, in the order the help lists them.
let loading_settings : Array[Setting[LoadingSettings]] = [
  {
    name: "body-file-dir",
    about: "The body-file subdirectory of the definitions directory.",
    default: Some("files"),
    read: (s, given) => { ..s, body_file_dir: given.inner_path(), },
  },
  {
    name: "template-env",
    about: "The environment variables templates may read as env.NAME, separated by commas, such as REGION,API_BASE. Their values are read once, at startup. A listed value can show in responses, renderings and template error messages, so list only values that may be shown. A name is letters, digits and _, starting with a letter or _, and cannot start with SMOCK_. None by default.",
    default: None,
    read: (s, given) => { ..s, template_env: given.environment_names(), },
  },
  {
    name: "header-size-limit",
    about: "The most bytes a request head (request line and header fields) may take, from 1 to \{max_size}. Larger heads get 431. Over HTTP/2, a header list is counted as RFC 7541 counts it, each field with 32 octets more, and a larger one gets 431 on its stream; a header block over twice the limit closes the connection. It also bounds each block of a gRPC reply's metadata, its header block and its trailers, counted the same way: a static reply over it does not load, and a rendered one gets INTERNAL instead.",
    default: Some("16384"),
    read: (s, given) => {
      ..s,
      header_size_limit: given.int(min=1, max=max_size),
    },
  },
]

///|
/// The row among those of `smock serve`.
fn Setting::in_serve(self : Setting[LoadingSettings]) -> Setting[ServeSettings] {
  let { name, about, default, read, } = self
  {
    name,
    about,
    default,
    read: (s, given) => { ..s, loading: read(s.loading, given), },
  }
}
