///|
/// A setting or an argument was given a value it cannot take.
#derive(Debug)
pub suberror InvalidSetting {
  InvalidSetting(
    flag~ : String,
    env~ : String,
    value~ : String,
    reason~ : String,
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
/// A setting of `smock serve`: a flag with a matching variable, whose value
/// is a field of `S`.
priv struct Setting[S] {
  /// Its name: the flag without `--`.
  name : String
  /// What it does, as the help says it.
  about : String
  /// Its value when neither the flag nor the variable gives one, if it has
  /// one.
  default : String?
  /// The settings read before it with its own field set to what it was
  /// given, once that is checked.
  read : (S, Given) -> S raise InvalidSetting
}

///|
/// Reads and checks the settings `rows` from `matches`, in their order, and
/// sets their fields in `unread`. The first problem is raised.
fn[S] read_settings(
  rows : Array[Setting[S]],
  unread : S,
  matches : @argparse.Matches,
) -> S raise InvalidSetting {
  let mut settings = unread
  for row in rows {
    settings = (row.read)(settings, Given::setting(matches, row.name))
  }
  settings
}

///|
/// The environment variable of a setting: `SMOCK_` and its name in upper
/// case, with `_` for `-`.
fn env_name(name : String) -> String {
  "SMOCK_" + name.to_upper().replace_all(old="-", new="_")
}

///|
/// The option of `setting`: its flag and its variable.
fn[S] option(setting : Setting[S]) -> @argparse.OptionArg {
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
