///|
/// The largest seed, as in Definition files.
let max_seed : UInt64 = @definitions.max_seed

///|
/// The value of a seed setting, when given: a decimal integer from 0 to
/// `max_seed`.
fn seed_value(
  matches : @argparse.Matches,
  name : String,
) -> UInt64? raise InvalidSetting {
  guard value(matches, name) is Some(text) else { return None }
  match parse_seed(text) {
    Some(seed) => Some(seed)
    None => raise invalid(name, text, seed_reason())
  }
}

///|
/// Why a value is not a seed.
fn seed_reason() -> String {
  "must be an integer from 0 to \{max_seed}"
}

///|
/// The seed `text` gives: a decimal integer from 0 to 2^53 - 1, without a
/// sign, prefix or separator. `None` when it is not one.
pub fn parse_seed(text : String) -> UInt64? {
  match decimal(text) {
    Some(n) if n <= max_seed => Some(n)
    _ => None
  }
}

///|
/// A fresh seed from the platform's entropy, from 0 to 2^53 - 1, like the
/// seeds `--seed` takes: what `smock serve`, `smock render` and the Admin
/// render operation use when no seed is given.
pub fn random_seed() -> UInt64 {
  // Without entropy (wasm-gc has none), Rand() seeds ChaCha8 with its
  // fixed default seed. max_seed is 2^53 - 1, all ones in binary.
  @random.Rand().uint64() & max_seed
}

///|
/// The number `text` writes in decimal digits, without a sign, prefix or
/// separator, or `None` when it is not one. Leading zeros add nothing, so
/// they are not counted. Past them, at most 19 digits are read, which a
/// UInt64 always holds: a longer number is `None`, so that it cannot wrap
/// into a caller's range.
fn decimal(text : String) -> UInt64? {
  if text == "" || !text.iter().all(c => c >= '0' && c <= '9') {
    return None
  }
  let digits = text.trim_start(chars="0")
  if digits.length() > 19 {
    return None
  }
  Some(
    digits.fold(init=0UL, (n, c) => {
      n * 10UL + (c.to_int() - '0'.to_int()).to_uint64()
    }),
  )
}

///|
/// The largest size limit: 1 GiB. A request is held in memory whole.
let max_size : Int32 = 1024 * 1024 * 1024

///|
fn body_file_dir(matches : @argparse.Matches) -> String raise InvalidSetting {
  let dir = value(matches, "body-file-dir").unwrap_or("")
  if !is_inner_relative_path(dir) {
    raise invalid(
      "body-file-dir", dir, "must be a relative path inside the definitions directory",
    )
  }
  dir
}

///|
/// The names `--template-env` lists, separated by commas: each once, in
/// the order given, and none when it is not given or empty. A name is
/// letters, digits and `_`, starting with a letter or `_`, and does not
/// start with `SMOCK_`, so that smock's own variables, such as the Admin
/// API token, never reach a template.
fn template_env_value(
  matches : @argparse.Matches,
) -> Array[String] raise InvalidSetting {
  let setting = template_env_setting.name
  let names = []
  guard value(matches, setting) is Some(text) && text != "" else {
    return names
  }
  for part in text.split(",") {
    let name = part.to_owned()
    if !is_environment_variable_name(name) {
      raise invalid(
        setting,
        text,
        "\{name.escape()} is not an environment variable name: letters, digits and _, starting with a letter or _",
      )
    }
    if name.has_prefix("SMOCK_") {
      raise invalid(
        setting,
        text,
        "\{name.escape()} starts with SMOCK_: smock's own variables cannot be listed",
      )
    }
    if !names.contains(name) {
      names.push(name)
    }
  }
  names
}

///|
/// Whether `name` is an environment variable name templates may read:
/// ASCII letters, digits and `_`, starting with a letter or `_`.
fn is_environment_variable_name(name : String) -> Bool {
  name != "" &&
  !name[0].unsafe_to_char().is_ascii_digit() &&
  name
  .iter()
  .all(c => c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_')
}

///|
fn value(matches : @argparse.Matches, name : String) -> String? {
  match matches.values.get(name) {
    Some(values) => values.last()
    None => None
  }
}

///|
/// The value of a setting that must be an HTTP token, as header names and
/// W3C Baggage keys are, or `reason` when it is not.
fn token_value(
  matches : @argparse.Matches,
  name : String,
  reason : String,
) -> String raise InvalidSetting {
  let text = value(matches, name).unwrap_or("")
  if !@http1.is_token(text) {
    raise invalid(name, text, reason)
  }
  text
}

///|
/// The value of a file setting, which must not be empty when given. The
/// problem is made with `invalid_value`, by default that of a setting with
/// an environment variable.
fn file_value(
  matches : @argparse.Matches,
  name : String,
  invalid_value~ : (String, String, String) -> InvalidSetting = invalid,
) -> String? raise InvalidSetting {
  match value(matches, name) {
    Some("") => raise invalid_value(name, "", "must not be empty")
    other => other
  }
}

///|
/// The value of `--header-size-limit`, from 1 to `max_size`.
fn header_size_limit_value(
  matches : @argparse.Matches,
) -> Int32 raise InvalidSetting {
  int_value(matches, header_size_limit_setting.name, min=1, max=max_size)
}

///|
fn int_value(
  matches : @argparse.Matches,
  name : String,
  min~ : Int32,
  max~ : Int32,
) -> Int32 raise InvalidSetting {
  let text = value(matches, name).unwrap_or("")
  // A number of 2^63 or more is negative as an Int64, and below every Int.
  match decimal(text).map(n => n.reinterpret_as_int64()) {
    Some(n) if n >= min.to_int64() && n <= max.to_int64() => n.to_int()
    _ => raise invalid(name, text, "must be an integer from \{min} to \{max}")
  }
}

///|
/// The value of a setting that is `on` or `off`, as true or false. The
/// problem is made with `invalid_value`, by default that of a setting with
/// an environment variable.
fn on_off_value(
  matches : @argparse.Matches,
  name : String,
  invalid_value~ : (String, String, String) -> InvalidSetting = invalid,
) -> Bool raise InvalidSetting {
  match value(matches, name) {
    Some("on") => true
    Some("off") => false
    other => raise invalid_value(name, other.unwrap_or(""), "must be on or off")
  }
}

///|
/// The problem with the value `value` of the setting `name`, which has an
/// environment variable, and why: `reason`.
fn invalid(name : String, value : String, reason : String) -> InvalidSetting {
  InvalidSetting(flag=name, env=env_name(name), value~, reason~)
}

///|
/// The problem with the value `value` of the flag `name`, which has no
/// environment variable, and why: `reason`.
fn invalid_option(
  name : String,
  value : String,
  reason : String,
) -> InvalidSetting {
  InvalidOption(flag=name, value~, reason~)
}

///|
/// Whether `path` is a relative path that stays inside the directory it is
/// relative to: one or more `/`-separated names, none of them empty, `.` or
/// `..`.
fn is_inner_relative_path(path : String) -> Bool {
  path != "" &&
  path.split("/").all(part => part != "" && part != "." && part != "..")
}
