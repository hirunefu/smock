///|
/// The settings of `smock render`. The definitions directory, the
/// body-file subdirectory, the environment variables templates may read and
/// the header size limit are the `smock serve` settings of the same names,
/// flags and variables, so that both load a directory the same way. The Stub ID is its argument,
/// and the sample request, the time, the seed and the response are flags of
/// its own, without variables: they belong to one rendering, not to a
/// process.
#derive(Debug)
pub(all) struct RenderSettings {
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
  /// The ID of the Stub to render.
  stub : String
  /// The file that holds the sample request, as JSON.
  request_file : String
  /// The time the sample request is received at, in milliseconds since the
  /// Unix epoch, or `None` for now.
  time : Int64?
  /// The seed of the random source the rendering draws from, from 0 to
  /// 2^53 - 1, or `None` for a fresh one.
  seed : UInt64?
  /// The index of the response to render among the Stub's `responses`,
  /// or `None` for the one the seed picks.
  response_index : Int32?
}

///|
/// The `render` subcommand: the Stub ID as its argument, the definitions
/// directory, the body-file subdirectory, the environment variables
/// templates may read and the header size limit as `smock serve` takes
/// them, and the sample request, the time, the seed and the response.
pub fn render_command() -> @argparse.Command {
  @argparse.Command(
    "render",
    about="Render a Stub's response for a sample request, as the Admin API render operation does, and print it as JSON: the time and the seed it used, the status, the headers and the body or events, rendered from the Stub's templates when it has them, and the Stub's conditions the sample fails, with expected and actual values. A Stub with responses renders the response the seed picks, or the one --response names, and the output shows its index. The sample may give data, values of the Data buckets of the Stub's Mock, which are read in place of their initial values. The output shows the values the Stub's variables would write, rendered against the sample's vars, and, as dataWrites, the writes the Stub would make; nothing is written. A CRUD Stub renders the answer its operation would give to the sample. Exits with status 1 if the definitions directory is invalid, no Stub has the ID, the Stub has no response at the index given, the sample request is not valid, the sample's data names a Data bucket the Mock does not declare or breaks a keyed bucket's rules, or the sample fits no operation of a CRUD Stub.",
    positionals=[
      @argparse.PositionArg(
        "stub-id",
        about="The ID of a Stub from the Definition files.",
        num_args=@argparse.ValueRange::single(),
      ),
    ],
    options=[
      @argparse.OptionArg(
        "dir",
        long="dir",
        env=env_name("dir"),
        about="The definitions directory, read as smock serve reads it.",
        required=true,
      ),
      option(body_file_dir_setting),
      option(template_env_setting),
      option(header_size_limit_setting),
      @argparse.OptionArg(
        "request",
        long="request",
        about="A file that holds the sample request as JSON: {method, path, query, headers, body, session, vars, data}, each optional.",
        required=true,
      ),
      @argparse.OptionArg(
        "time",
        long="time",
        about="The time the sample request is received at, as an RFC 3339 date-time such as 2026-10-12T14:30:05Z. Default: now.",
      ),
      @argparse.OptionArg(
        "seed",
        long="seed",
        about="The seed of the random source the rendering draws from, from 0 to \{max_seed}. Default: the Stub's fault.seed, or a fresh seed when it has none.",
      ),
      @argparse.OptionArg(
        "response",
        long="response",
        about="The index of the response to render among the Stub's responses, from 0. A Stub with response takes 0 only. Default: the response the seed picks.",
      ),
    ],
  )
}

///|
/// The index of a response that `text` gives, as `--response` and the
/// render operation's `response` query parameter take it: a decimal integer
/// from 0 to one less than the most responses a Stub has, without a sign,
/// prefix or separator. `None` when it is not one. Whether the Stub has a
/// response at that index is the rendering's to say.
pub fn parse_response_index(text : String) -> Int32? {
  match decimal(text) {
    Some(n) if n < @definitions.max_responses.to_uint64() => Some(n.to_int())
    _ => None
  }
}

///|
/// Why a value is not the index of a response, as `--response` and the
/// render operation's `response` query parameter say it.
pub fn response_index_reason() -> String {
  "must be an integer from 0 to \{@definitions.max_responses - 1}"
}

///|
/// The time that `text` gives a rendering, as `--time` and the render
/// operation's `time` query parameter take it, in milliseconds since the
/// Unix epoch: an RFC 3339 date-time, as `@log.parse_time` reads one, whose
/// instant falls in the years 0 to 9999 once its offset is taken off, from
/// 0000-01-01T00:00:00.000Z to 9999-12-31T23:59:59.999Z, so that the
/// rendering can show it as `@log.format_time` writes it. `None` when it is
/// not one.
pub fn parse_render_time(text : String) -> Int64? {
  match @log.parse_time(text) {
    Some(time) if time >= -62_167_219_200_000L && time <= 253_402_300_799_999L =>
      Some(time)
    _ => None
  }
}

///|
/// Reads and checks the settings from the parsed `render` subcommand.
pub fn RenderSettings::from_matches(
  matches : @argparse.Matches,
) -> RenderSettings raise InvalidSetting {
  let dir = value(matches, "dir").unwrap_or("")
  if dir == "" {
    raise invalid("dir", dir, "must not be empty")
  }
  let request_file = value(matches, "request").unwrap_or("")
  if request_file == "" {
    raise InvalidOption(
      flag="request",
      value=request_file,
      reason="must not be empty",
    )
  }
  let time = match value(matches, "time") {
    None => None
    Some(text) =>
      match parse_render_time(text) {
        Some(time) => Some(time)
        None =>
          raise InvalidOption(
            flag="time",
            value=text,
            reason="must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z",
          )
      }
  }
  let seed = match value(matches, "seed") {
    None => None
    Some(text) =>
      match parse_seed(text) {
        Some(seed) => Some(seed)
        None =>
          raise InvalidOption(flag="seed", value=text, reason=seed_reason())
      }
  }
  let response_index = match value(matches, "response") {
    None => None
    Some(text) =>
      match parse_response_index(text) {
        Some(index) => Some(index)
        None =>
          raise InvalidOption(
            flag="response",
            value=text,
            reason=response_index_reason(),
          )
      }
  }
  {
    dir,
    body_file_dir: body_file_dir(matches),
    template_env: template_env_value(matches),
    header_size_limit: header_size_limit_value(matches),
    stub: value(matches, "stub-id").unwrap_or(""),
    request_file,
    time,
    seed,
    response_index,
  }
}
