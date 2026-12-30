///|
/// A setting or an argument was given a value it cannot take.
#derive(Debug)
pub suberror InvalidSetting {
  InvalidSetting(
    flag~ : String,
    env~ : String,
    value~ : String,
    reason~ : String
  )
  InvalidArgument(name~ : String, value~ : String, reason~ : String)
  /// A flag without a variable.
  InvalidOption(flag~ : String, value~ : String, reason~ : String)
}

///|
/// What to tell the user, naming the setting by its flag and its variable,
/// such as `invalid value "x" for --port (SMOCK_PORT): must be ...`, the
/// argument by its name, such as `invalid value "" for <dir>: ...`, or a
/// flag without a variable by the flag alone.
pub fn InvalidSetting::message(self : InvalidSetting) -> String {
  match self {
    InvalidSetting(flag~, env~, value~, reason~) =>
      "invalid value \{value.escape()} for --\{flag} (\{env}): \{reason}"
    InvalidArgument(name~, value~, reason~) =>
      "invalid value \{value.escape()} for <\{name}>: \{reason}"
    InvalidOption(flag~, value~, reason~) =>
      "invalid value \{value.escape()} for --\{flag}: \{reason}"
  }
}

///|
/// A setting: its name (the flag without `--`), what it does and its
/// default. Later settings are added to `serve_settings`.
priv struct Setting {
  name : String
  about : String
  default : String?
}

///|
/// The body-file subdirectory: a setting of smock serve that smock check
/// and smock render share, as they share `template_env_setting`.
let body_file_dir_setting : Setting = {
  name: "body-file-dir",
  about: "The body-file subdirectory of the definitions directory.",
  default: Some("files"),
}

///|
/// The environment variables templates may read: a setting of smock serve
/// that smock check and smock render share, so that all three load a
/// directory the same way.
let template_env_setting : Setting = {
  name: "template-env",
  about: "The environment variables templates may read as env.NAME, separated by commas, such as REGION,API_BASE. Their values are read once, at startup. A listed value can show in responses, renderings and template error messages, so list only values that may be shown. A name is letters, digits and _, starting with a letter or _, and cannot start with SMOCK_. None by default.",
  default: None,
}

///|
/// The most bytes a request head may take, and each block of a gRPC
/// reply's metadata: a setting of smock serve that smock check and smock
/// render share, since a static reply over it does not load.
let header_size_limit_setting : Setting = {
  name: "header-size-limit",
  about: "The most bytes a request head (request line and header fields) may take, from 1 to \{max_size}. Larger heads get 431. Over HTTP/2, a header list is counted as RFC 7541 counts it, each field with 32 octets more, and a larger one gets 431 on its stream; a header block over twice the limit closes the connection. It also bounds each block of a gRPC reply's metadata, its header block and its trailers, counted the same way: a static reply over it does not load, and a rendered one gets INTERNAL instead.",
  default: Some("16384"),
}

///|
/// The environment variable of a setting: `SMOCK_` and its name in upper
/// case, with `_` for `-`.
fn env_name(name : String) -> String {
  "SMOCK_" + name.to_upper().replace_all(old="-", new="_")
}

///|
/// The option of `setting`: its flag and its variable.
fn option(setting : Setting) -> @argparse.OptionArg {
  @argparse.OptionArg(
    setting.name,
    long=setting.name,
    env=env_name(setting.name),
    about=setting.about,
    default_values=match setting.default {
      Some(value) => [value]
      None => []
    },
  )
}
