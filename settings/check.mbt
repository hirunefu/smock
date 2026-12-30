///|
/// The settings of `smock check`. The definitions directory is its
/// argument. The body-file subdirectory, the environment variables
/// templates may read and the header size limit are the `smock serve`
/// settings of the same names, flags and variables, so that both load a
/// directory the same way.
#derive(Debug)
pub(all) struct CheckSettings {
  /// The definitions directory.
  dir : String
  /// The body-file subdirectory of the definitions directory.
  body_file_dir : String
  /// The environment variables templates may read, as `--template-env`
  /// lists them: each name once, in the order given.
  template_env : Array[String]
  /// `--header-size-limit`: the most octets each block of a static gRPC
  /// reply's metadata may take.
  header_size_limit : Int32
}

///|
/// The settings of `smock check`: those of `smock serve` that decide how
/// the definitions directory is loaded.
let check_settings : Array[Setting] = [
  body_file_dir_setting, template_env_setting, header_size_limit_setting,
]

///|
/// The `check` subcommand: the definitions directory as its argument, and
/// a flag and a variable for every setting.
pub fn check_command() -> @argparse.Command {
  @argparse.Command(
    "check",
    about="Check a definitions directory as smock serve would load it. Prints every problem, one per line, and exits with status 1 if there is any. Also warns about Stubs that can never match, and about states that a Stub requires but no Stub moves its Scenario to; warnings do not change the exit status.",
    positionals=[
      @argparse.PositionArg(
        "dir",
        about="The definitions directory.",
        num_args=@argparse.ValueRange::single(),
      ),
    ],
    options=check_settings.map(option),
  )
}

///|
/// Reads and checks the settings from the parsed `check` subcommand.
pub fn CheckSettings::from_matches(
  matches : @argparse.Matches,
) -> CheckSettings raise InvalidSetting {
  let dir = value(matches, "dir").unwrap_or("")
  if dir == "" {
    raise InvalidArgument(name="dir", value=dir, reason="must not be empty")
  }
  {
    dir,
    body_file_dir: body_file_dir(matches),
    template_env: template_env_value(matches),
    header_size_limit: header_size_limit_value(matches),
  }
}
