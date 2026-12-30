///|
/// What a user gave one setting, option or argument of a command, with what
/// it takes to read its value and to say what is wrong with it.
priv struct Given {
  /// What the command line, the environment and the defaults gave the
  /// command.
  matches : @argparse.Matches
  /// The name of the setting, option or argument, without `--`.
  name : String
  kind : GivenKind
}

///|
/// How a problem names what was given.
priv enum GivenKind {
  /// By its flag and its variable.
  Setting
  /// By its flag: it has no variable.
  Option
  /// By its name: it is no flag.
  Argument
}

///|
/// What `matches` gives the setting `name`, a flag with a variable.
fn Given::setting(matches : @argparse.Matches, name : String) -> Given {
  { matches, name, kind: Setting, }
}

///|
/// What `matches` gives the option `name`, a flag without a variable.
fn Given::option(matches : @argparse.Matches, name : String) -> Given {
  { matches, name, kind: Option, }
}

///|
/// What `matches` gives the argument `name`.
fn Given::argument(matches : @argparse.Matches, name : String) -> Given {
  { matches, name, kind: Argument, }
}

///|
/// The value as given, or `None` without one and without a default.
fn Given::text(self : Given) -> String? {
  match self.matches.values.get(self.name) {
    Some(values) => values.last()
    None => None
  }
}

///|
/// The problem with the value, and why: `reason`. The value is shown as
/// given, empty without one, unless `value` says how.
fn Given::refused(
  self : Given,
  reason : String,
  value~ : String = self.text().unwrap_or(""),
) -> InvalidSetting {
  let name = self.name
  match self.kind {
    Setting => InvalidSetting(flag=name, env=env_name(name), value~, reason~)
    Option => InvalidOption(flag=name, value~, reason~)
    Argument => InvalidArgument(name~, value~, reason~)
  }
}

///|
/// A value that must be given and not be empty.
fn Given::required(self : Given) -> String raise InvalidSetting {
  match self.text() {
    None | Some("") => raise self.refused("must not be empty")
    Some(text) => text
  }
}

///|
/// A value that may be left out, and must not be empty when given, such as a
/// path.
fn Given::optional(self : Given) -> String? raise InvalidSetting {
  match self.text() {
    None => None
    Some(_) => Some(self.required())
  }
}

///|
/// What `parse` makes of a value that may be left out. A value it gives
/// `None` for is refused with `reason`.
fn[T] Given::parsed(
  self : Given,
  parse : (String) -> T?,
  reason : String,
) -> T? raise InvalidSetting {
  guard self.text() is Some(text) else { return None }
  match parse(text) {
    None => raise self.refused(reason)
    parsed => parsed
  }
}

///|
/// A decimal integer from `min` to `max`.
fn Given::int(
  self : Given,
  min~ : Int32,
  max~ : Int32,
) -> Int32 raise InvalidSetting {
  // A number of 2^63 or more is negative as an Int64, and below every Int.
  match decimal(self.text().unwrap_or("")).map(n => n.reinterpret_as_int64()) {
    Some(n) if n >= min.to_int64() && n <= max.to_int64() => n.to_int()
    _ => raise self.refused("must be an integer from \{min} to \{max}")
  }
}

///|
/// The name of a JSON or YAML file, in lower case, as Definition files are
/// named.
fn Given::json_or_yaml_name(self : Given) -> String raise InvalidSetting {
  let name = self.text().unwrap_or("")
  if !@definitions.is_json_or_yaml_name(name) {
    raise self.refused("must name a .json, .yaml or .yml file")
  }
  name
}

///|
/// `on` or `off`, as true or false.
fn Given::on_off(self : Given) -> Bool raise InvalidSetting {
  match self.text() {
    Some("on") => true
    Some("off") => false
    _ => raise self.refused("must be on or off")
  }
}

///|
/// An HTTP token, as header names and W3C Baggage keys are, or else `reason`.
fn Given::token(self : Given, reason : String) -> String raise InvalidSetting {
  let text = self.text().unwrap_or("")
  if !@http1.is_token(text) {
    raise self.refused(reason)
  }
  text
}

///|
/// A relative path that stays inside the definitions directory.
fn Given::inner_path(self : Given) -> String raise InvalidSetting {
  let path = self.text().unwrap_or("")
  if !is_inner_relative_path(path) {
    raise self.refused(
      "must be a relative path inside the definitions directory",
    )
  }
  path
}

///|
/// The names of environment variables, separated by commas: each once, in
/// the order given, and none when it is not given or empty. A name is
/// letters, digits and `_`, starting with a letter or `_`, and does not
/// start with `SMOCK_`, so that smock's own variables, such as the Admin
/// API token, never reach a template.
fn Given::environment_names(self : Given) -> Array[String] raise InvalidSetting {
  let names = []
  guard self.text() is Some(text) && text != "" else { return names }
  for part in text.split(",") {
    let name = part.to_owned()
    if !is_environment_variable_name(name) {
      raise self.refused(
        "\{name.escape()} is not an environment variable name: letters, digits and _, starting with a letter or _",
      )
    }
    if name.has_prefix("SMOCK_") {
      raise self.refused(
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
/// The largest seed, as in Definition files.
let max_seed : UInt64 = @definitions.max_seed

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
/// The value of `--header-size-limit`, from 1 to `max_size`.
fn header_size_limit_value(
  matches : @argparse.Matches,
) -> Int32 raise InvalidSetting {
  Given::setting(matches, header_size_limit_setting.name).int(
    min=1,
    max=max_size,
  )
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
/// Whether `path` is a relative path that stays inside the directory it is
/// relative to: one or more `/`-separated names, none of them empty, `.` or
/// `..`.
fn is_inner_relative_path(path : String) -> Bool {
  path != "" &&
  path.split("/").all(part => part != "" && part != "." && part != "..")
}
