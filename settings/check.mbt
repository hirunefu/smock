///|
/// The settings of `smock check`. The definitions directory is its
/// argument.
#derive(Debug)
pub(all) struct CheckSettings {
  /// The definitions directory.
  dir : String
  /// How the directory is loaded.
  loading : LoadingSettings
}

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
    options=loading_settings.map(option),
  )
}

///|
/// Reads and checks the settings from the parsed `check` subcommand.
pub fn CheckSettings::from_matches(
  matches : @argparse.Matches,
) -> CheckSettings raise InvalidSetting {
  {
    dir: Given::argument(matches, "dir").required(),
    loading: LoadingSettings::from_matches(matches),
  }
}
