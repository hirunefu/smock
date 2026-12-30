///|
/// The settings of `smock import-openapi`. The OpenAPI document is its
/// argument, and the Mock, its Hosts, whether the file declares it, the
/// directory references are followed in, the output, the base path and
/// whether the output may be replaced are flags of its own, without
/// variables: they belong to one import, not to a process.
#derive(Debug)
pub(all) struct ImportOpenapiSettings {
  /// The OpenAPI document, a JSON or YAML file, as given.
  document : String
  /// The directory that references to other files are followed in, as
  /// given, or `None` for the document's own directory. The document lies
  /// under it, which the CLI checks, since it takes the file system.
  ref_dir : String?
  /// The name of the Mock the Definition file declares.
  mock : String
  /// The Hosts the Mock is declared with, as given, in that order: each
  /// one a Definition file can declare, and none the same as another once
  /// normalised. Empty when none is given.
  hosts : Array[String]
  /// Whether the Definition file declares the Mock. When it does not, it
  /// holds only Stubs, for a Mock declared by hand in another file, and
  /// `hosts` is empty.
  declare_mock : Bool
  /// The Definition file to write, a JSON or YAML file, as given. Its name
  /// picks the format.
  output : String
  /// The path put in front of every path in place of the paths of the
  /// document's servers, as given: it starts with `/` and holds no `?` or
  /// `#`. `None` when it is not given, so that the servers' paths are used.
  base_path : String?
  /// Whether an existing regular file at `output` is replaced.
  overwrite : Bool
}

///|
/// The `import-openapi` subcommand: the OpenAPI document as its argument,
/// and the Mock, its Hosts, whether to declare it, the directory that
/// references are followed in, the output, the base path and whether to
/// replace the output as flags without variables.
pub fn import_openapi_command() -> @argparse.Command {
  @argparse.Command(
    "import-openapi",
    about="Convert an OpenAPI 3.0, 3.1 or 3.2 document into a Definition file, once: it declares one Mock, unless --declare-mock is off, with a Stub for each response of each operation, and for each further named example, which matches the operation's method and path. The main response answers by default, and each other one when the request sends Smock-Status with its key as the document writes it, such as Smock-Status: 404. A further named example answers when the request sends Smock-Example with its name too, such as Smock-Example: dog. smock never reads OpenAPI when it serves. Prints every problem, one per line, as smock check does, then a summary line, and exits with status 1 if nothing was written.",
    positionals=[
      @argparse.PositionArg(
        "document",
        about="The OpenAPI document: a JSON file, whose name ends in .json, or a YAML file, read as YAML 1.2, whose name ends in .yaml or .yml.",
        num_args=@argparse.ValueRange::single(),
      ),
    ],
    options=[
      @argparse.OptionArg(
        "mock",
        long="mock",
        about="The name of the Mock the Definition file declares. Every Stub ID starts with it.",
        required=true,
      ),
      @argparse.OptionArg(
        "hosts",
        long="hosts",
        about="The Mock's Hosts, separated by commas, such as petstore.test,pets.internal:8080. None by default: the only Mock of a definitions directory is the Default Mock and needs none; with several Mocks, give its Hosts. The document's servers never become Hosts.",
      ),
      @argparse.OptionArg(
        "declare-mock",
        long="declare-mock",
        about="Whether the file declares the Mock: on or off. Off, it holds only the Stubs, for a Mock declared by hand in another file, such as to set default, noMatch or journal; --hosts is then refused.",
        default_values=["on"],
      ),
      @argparse.OptionArg(
        "ref-dir",
        long="ref-dir",
        about="The directory that references to other files are followed in, by default the document's own. The document must lie under it. A reference that leads outside it, by its path or through a symlink, is an error: so a downloaded document cannot copy a file such as ../../.npmrc into the Definition file. smock never reads URLs.",
      ),
      @argparse.OptionArg(
        "output",
        long="output",
        about="The Definition file to write. Its name picks the format: .yaml or .yml writes YAML, with comments that map each Stub back to the document, and .json writes JSON. Its directory must exist. The file is written to a temporary file whose name starts with ., then renamed, so a smock that watches the directory never reads half a file.",
        required=true,
      ),
      @argparse.OptionArg(
        "base-path",
        long="base-path",
        about="A path to put in front of every path, such as /mock/petstore, to mount the API where the system under test calls it. It replaces the paths of the document's servers, which are then not read: / means no prefix. It must start with / and hold no ? or #. By default, the path of the first server of the operation, else of its Path Item, else of the document, is put in front.",
      ),
      @argparse.OptionArg(
        "overwrite",
        long="overwrite",
        about="Whether an existing --output is replaced: on or off. Off, an existing file is refused before the document is read, and nothing is written. Either way, anything but a regular file is refused, such as a directory or a symlink, and so is the document, a file it refers to, or a file that smock cannot tell from them.",
        default_values=["off"],
      ),
    ],
  )
}

///|
/// Reads and checks the settings from the parsed `import-openapi`
/// subcommand. The document and the output name a JSON or YAML file, in
/// lower case, as Definition files do, and the output's name does not
/// start with `.`, since smock skips such files. `--declare-mock` and
/// `--overwrite` are `on` or `off`. `--hosts` lists Hosts, separated by
/// commas, only when the file declares the Mock. `--base-path` starts with
/// `/` and holds no `?` or `#`. `--ref-dir` is not empty; that the
/// document lies under it is checked by the CLI, which reads the file
/// system.
pub fn ImportOpenapiSettings::from_matches(
  matches : @argparse.Matches,
) -> ImportOpenapiSettings raise InvalidSetting {
  let document = value(matches, "document").unwrap_or("")
  if !@definitions.is_json_or_yaml_name(document) {
    raise InvalidArgument(
      name="document",
      value=document,
      reason="must name a .json, .yaml or .yml file",
    )
  }
  let mock = value(matches, "mock").unwrap_or("")
  if mock == "" {
    raise InvalidOption(flag="mock", value=mock, reason="must not be empty")
  }
  let ref_dir = file_value(matches, "ref-dir", invalid_value=invalid_option)
  let output = value(matches, "output").unwrap_or("")
  if !@definitions.is_json_or_yaml_name(output) {
    raise InvalidOption(
      flag="output",
      value=output,
      reason="must name a .json, .yaml or .yml file",
    )
  }
  if base_name(output).has_prefix(".") {
    raise InvalidOption(
      flag="output",
      value=output,
      reason="must not name a file that starts with ., which smock skips",
    )
  }
  let declare_mock = on_off_value(
    matches,
    "declare-mock",
    invalid_value=invalid_option,
  )
  let hosts = hosts_value(matches, declare_mock~)
  let base_path = base_path_value(matches)
  let overwrite = on_off_value(
    matches,
    "overwrite",
    invalid_value=invalid_option,
  )
  {
    document,
    ref_dir,
    mock,
    hosts,
    declare_mock,
    output,
    base_path,
    overwrite,
  }
}

///|
/// The Hosts `--hosts` lists, separated by commas, in the order given, and
/// none when it is not given or empty. Each is a Host a Definition file can
/// declare, by the check `smock check` makes, and none is the same as an
/// earlier one once normalised. So a Host taken here always loads. The flag
/// is refused when the file does not declare the Mock (`declare_mock`
/// false), even empty: `--hosts ""` means no Hosts only for a declared
/// Mock.
fn hosts_value(
  matches : @argparse.Matches,
  declare_mock~ : Bool,
) -> Array[String] raise InvalidSetting {
  let hosts = []
  guard value(matches, "hosts") is Some(text) else { return hosts }
  if !declare_mock {
    raise InvalidOption(
      flag="hosts",
      value=text,
      reason="must not be given with --declare-mock off: give the Hosts where the Mock is declared",
    )
  }
  if text == "" {
    return hosts
  }
  let normalised : Map[String, String] = Map([])
  for part in text.split(",") {
    let host = part.to_owned()
    if @definitions.host_problem(host) is Some(problem) {
      raise InvalidOption(
        flag="hosts",
        value=text,
        reason="\{host.escape()} \{problem}",
      )
    }
    let name = @definitions.normalize_host(host)
    if normalised.get(name) is Some(earlier) {
      raise InvalidOption(
        flag="hosts",
        value=text,
        reason="\{host.escape()} is the same Host as \{earlier.escape()}: Hosts are compared in lower case, without the port and a trailing dot",
      )
    }
    normalised[name] = host
    hosts.push(host)
  }
  hosts
}

///|
/// The path `--base-path` gives, as given, or `None` when it is not given.
/// It starts with `/`, as a request's path does, and holds no `?` or `#`,
/// which would start a query or a fragment.
fn base_path_value(matches : @argparse.Matches) -> String? raise InvalidSetting {
  guard value(matches, "base-path") is Some(path) else { return None }
  if !path.has_prefix("/") {
    raise InvalidOption(
      flag="base-path",
      value=path,
      reason="must start with /",
    )
  }
  if path.contains_char('?') || path.contains_char('#') {
    raise InvalidOption(
      flag="base-path",
      value=path,
      reason="must not hold ? or #: a query or a fragment is not part of a path",
    )
  }
  Some(path)
}

///|
/// The OpenAPI document's name under the directory that references are
/// followed in, `/`-separated, from the real paths of the directories,
/// once symlinks, `.` and `..` are resolved: `ref_dir`, that of
/// `--ref-dir`, or `None` when it names no directory, and `document_dir`,
/// that of the document's directory, or `None` when it cannot be resolved.
///
/// Without `--ref-dir`, which defaults to the document's directory, it is
/// the document's base name. A usage error when `--ref-dir` names no
/// directory, or when the document does not lie under it, as when a symlink
/// leads its directory outside. So is a document directory that cannot be
/// resolved, since nothing shows then that it lies under `--ref-dir`. The
/// system may open the document all the same, such as one whose real path
/// is too long for it to give: a caller that wants to say that a document
/// cannot be read reads it before it reports that error.
pub fn ImportOpenapiSettings::document_name_under(
  self : ImportOpenapiSettings,
  ref_dir~ : String?,
  document_dir~ : String?,
) -> String raise InvalidSetting {
  // Its base name: its name under its own directory, where references are
  // followed by default.
  let name = base_name(self.document)
  guard self.ref_dir is Some(given) else { return name }
  guard ref_dir is Some(ref_dir) else {
    raise InvalidOption(
      flag="ref-dir",
      value=given,
      reason="must name a directory",
    )
  }
  if document_dir == Some(ref_dir) {
    return name
  }
  let outside = InvalidArgument(
    name="document",
    value=self.document,
    reason="must lie under --ref-dir \{given.escape()}",
  )
  guard document_dir is Some(document_dir) else { raise outside }
  guard is_under(document_dir, ref_dir) else { raise outside }
  "\{document_dir[under(ref_dir).length():]}/\{name}"
}

///|
/// Whether the real path `real` lies below the directory whose real path
/// is `directory`, once symlinks, `.` and `..` are resolved in both. The
/// directory itself does not. `import-openapi` reads the documents that
/// references name only under `--ref-dir`, which this decides.
pub fn is_under(real : String, directory : String) -> Bool {
  real.has_prefix(under(directory))
}

///|
/// What the paths below the directory `directory` start with: it, then
/// `/`.
fn under(directory : String) -> String {
  if directory.has_suffix("/") {
    directory
  } else {
    "\{directory}/"
  }
}

///|
/// The directory that references are followed in, as given, by which
/// problems name the documents under it: `--ref-dir`, or else the
/// directory part of the document's path (see `document_directory`).
pub fn ImportOpenapiSettings::ref_dir_path(
  self : ImportOpenapiSettings,
) -> String {
  self.ref_dir.unwrap_or(self.document_directory())
}

///|
/// The directory part of the OpenAPI document's path, as given, up to its
/// last `/`, such as `api/`, or `""` when the path has none.
pub fn ImportOpenapiSettings::document_directory(
  self : ImportOpenapiSettings,
) -> String {
  match self.document.rev_find("/") {
    Some(i) => self.document[:i + 1].to_owned()
    None => ""
  }
}

///|
/// The last name of `path`, after its last `/`.
fn base_name(path : String) -> String {
  match path.rev_find("/") {
    Some(i) => path[i + 1:].to_owned()
    None => path
  }
}
