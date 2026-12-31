///|
/// Runs `smock import-openapi`: checks the output, reads the OpenAPI
/// document and the documents its references name, converts them into a
/// Definition file and writes the file. Prints every problem to stdout, one
/// per line, as `smock check` does, then a summary line: `wrote <file>: <n>
/// Stubs from <m> operations, <w> warnings`, which names the file as a
/// problem's line does, or `nothing written: <e> errors`. Returns the exit
/// status: 0 when the file was written, warnings or not, 1 when nothing was
/// written, and 2 for a document that does not lie under `--ref-dir`, or
/// that cannot be told to, a usage error printed on stderr.
///
/// The output is checked before the document is read (see
/// `refused_output`), so that a mistyped path never costs a hand-written
/// file, and the refusal comes at once. The documents that references name
/// are known only once read, so an output that is one of them, or that may
/// be one, is refused just before writing (see `refused_replacement`).
async fn import_openapi(settings : @settings.ImportOpenapiSettings) -> Int32 {
  let (inside, document_dir) = real_directories(settings)
  let named : Result[String, @settings.InvalidSetting] = try
    settings.document_name_under(ref_dir=inside.to_option(), document_dir~)
  catch {
    err => Err(err)
  } noraise {
    name => Ok(name)
  }
  // When the document's directory alone cannot be resolved, the document is
  // read before it is refused, so that one that cannot be read, such as one
  // in a directory that does not exist, is reported as that.
  let read_first = document_dir is None && inside is Ok(_)
  if named is Err(err) && !read_first {
    return usage_error(err)
  }
  let output = settings.output
  let document = settings.document
  // Taken before the document is read. When it cannot be resolved, nothing
  // is refused for that until the document has been read
  // (`refused_replacement`).
  let document_path = real_path(document).to_option()
  if refused_output(settings, document_path) is Some(reason) {
    return nothing_written(output, reason)
  }
  let bytes = match
    read_document(document, limit=@importopenapi.max_read_bytes + 1) {
    Ok(bytes) => bytes
    Err(reason) if @importopenapi.has_scheme(document) =>
      return nothing_written(
        document,
        "cannot be read: \{reason}; smock reads no URLs: download the document first",
      )
    Err(reason) => return nothing_written(document, "cannot be read: \{reason}")
  }
  let name = match named {
    Ok(name) => name
    Err(err) => return usage_error(err)
  }
  let options = @importopenapi.Options(
    root=name,
    root_label=document,
    ref_dir=settings.ref_dir_path(),
    mock=settings.mock,
    hosts=settings.hosts,
    declare_mock=settings.declare_mock,
    output~,
    base_path?=settings.base_path,
  )
  let converter = @importopenapi.Converter::new(options)
  converter.give(name, bytes)
  let (conversion, read_paths) = converted(
    converter,
    options,
    inside~,
    room=@importopenapi.max_read_bytes - bytes.length(),
  )
  guard conversion is Converted(file~, problems~, stubs~, operations~) else {
    let problems = conversion.problems()
    print_problems(problems)
    print_nothing_written(
      problems.iter().filter(problem => problem.is_error()).count(),
    )
    return 1
  }
  let written = match refused_replacement(settings, document_path, read_paths) {
    Some(reason) => Err(reason)
    None =>
      write_atomically(output, file, replace=settings.overwrite).map_err(reason => {
        "cannot be written: \{reason}"
      })
  }
  if written is Err(reason) {
    // A problem with the output comes before the document's.
    print_problem(output, reason)
    print_problems(problems)
    print_nothing_written(1)
    return 1
  }
  print_problems(problems)
  print_written(
    output,
    "\{stubs} Stubs from \{operations} operations, \{problems.length()} warnings",
  )
  0
}

///|
/// Prints the usage error `err` to stderr, and returns the exit status 2.
fn usage_error(err : @settings.InvalidSetting) -> Int32 {
  eprintln("smock import-openapi: \{err.message()}")
  2
}

///|
/// Where the directory that references are followed in and the document's
/// directory really are, once symlinks, `.` and `..` are resolved. The
/// first is `--ref-dir`'s, or else the document directory's, or why it
/// cannot be resolved, such as that `--ref-dir` is not a directory; the
/// second is `None` when it cannot be resolved. The document's name under
/// `--ref-dir` is found from them, and the documents that references name
/// are read only under the first, so the two never disagree.
async fn real_directories(
  settings : @settings.ImportOpenapiSettings,
) -> (Result[String, String], String?) {
  let document_dir = real_path(
    match settings.document_directory() {
      "" => "."
      directory => directory
    },
  )
  let inside = match settings.ref_dir {
    None => document_dir
    Some(ref_dir) if !is_directory(ref_dir) => Err("not a directory")
    Some(ref_dir) => real_path(ref_dir)
  }
  (inside, document_dir.to_option())
}

///|
/// The real path of `path`, once symlinks, `.` and `..` are resolved, or
/// why it cannot be resolved.
async fn real_path(path : String) -> Result[String, String] {
  try @fs.realpath(path) catch {
    err => Err(@server.read_failure(err))
  } noraise {
    real => Ok(real)
  }
}

///|
/// Whether `path` is a directory, after following symlinks. False when it
/// cannot be looked at.
async fn is_directory(path : String) -> Bool {
  try @fs.kind(path) catch {
    _ => false
  } noraise {
    kind => kind is Directory
  }
}

///|
/// Converts with `converter`, whose options are `options`, until it needs
/// no more documents. Each round reads the documents it asks for, at most
/// `room` bytes in all, or tells it why one cannot be read. A document must
/// lie under `inside`, the real path of the directory that references are
/// followed in, or why it cannot be resolved. Returns what it gave, and the
/// real path of each document read for it.
async fn converted(
  converter : @importopenapi.Converter,
  options : @importopenapi.Options,
  inside~ : Result[String, String],
  room~ : Int32,
) -> (@importopenapi.Outcome, Array[String]) {
  let read_paths = []
  let mut conversion = converter.convert()
  guard conversion is Needs(_) else { return (conversion, read_paths) }
  let mut room = room
  while conversion is Needs(names) {
    for name in names {
      // One byte more than the room, so that the converter sees the bound
      // passed.
      let limit = room.max(0) + 1
      match read_referenced(options.path(name), inside, limit~) {
        Ok((bytes, real)) => {
          converter.give(name, bytes)
          room -= bytes.length()
          read_paths.push(real)
        }
        Err(reason) => converter.give_unreadable(name, reason)
      }
    }
    conversion = converter.convert()
  }
  (conversion, read_paths)
}

///|
/// The bytes of the document at `path`, which a reference names, at most
/// `limit` of them, and its real path; or why it cannot be read. It must be
/// a regular file within `inside`, the real path of the directory that
/// references are followed in, once symlinks are resolved.
///
/// The file that is open decides, and is what is read, since another file
/// may come to `path` at any time. What is at `path` is looked at before,
/// because opening a FIFO waits for its writer, and so that a file outside
/// `inside` is refused as that, whether it may be opened or not.
async fn read_referenced(
  path : String,
  inside : Result[String, String],
  limit~ : Int32,
) -> Result[(Bytes, String), @importopenapi.Unreadable] {
  let inside = match inside {
    Ok(inside) => inside
    Err(reason) => return Err(Other(reason))
  }
  let kind = @fs.kind(path) catch {
    @os_error.OSError(_) as err if err.is_ENOENT() || err.is_ENOTDIR() =>
      return Err(Missing)
    err => return Err(Other(@server.read_failure(err)))
  }
  guard kind is Regular else { return Err(NotRegularFile) }
  if within(real_path(path), inside) is Err(reason) {
    return Err(reason)
  }
  let file = @fs.open(path, mode=ReadOnly) catch {
    err => return Err(Other(@server.read_failure(err)))
  }
  defer file.close()
  guard file.kind() is Regular else { return Err(NotRegularFile) }
  let real = match within(open_real_path(file), inside) {
    Ok(real) => real
    Err(reason) => return Err(reason)
  }
  let bytes = read_at_most(file, limit) catch {
    err => return Err(Other(@server.read_failure(err)))
  }
  Ok((bytes, real))
}

///|
/// The real path `real` of a file that a reference names, when it lies
/// under the directory whose real path is `inside`, or why the file is not
/// read. `real` may be why there is no such path.
fn within(
  real : Result[String, String],
  inside : String,
) -> Result[String, @importopenapi.Unreadable] {
  match real {
    Ok(real) if @settings.is_under(real, inside) => Ok(real)
    Ok(_) => Err(SymlinkOutside)
    Err(reason) => Err(Other(reason))
  }
}

///|
/// The real path of `file`, which is open, whatever is now at the path it
/// was opened by, or why it cannot be told. Linux links
/// `/proc/self/fd/<n>` to the file that is open as `n`. The link of a file
/// that has been removed since leads nowhere: `no such file`. Without
/// `/proc`, no path is given rather than one that may be another file's.
async fn open_real_path(file : @fs.File) -> Result[String, String] {
  let open_files = "/proc/self/fd"
  let real = real_path("\{open_files}/\{file.fd()}")
  if real is Err(_) && !exists(open_files) {
    Err("smock cannot tell where it is without \{open_files}")
  } else {
    real
  }
}

///|
/// Why the output of `settings`, which `refused_output` let pass, is
/// refused just before it is written, if it is, as the message of a problem
/// about it:
/// - it is one of the documents that references name, whose real paths are
///   `read_paths`;
/// - it exists, and `--overwrite on` would replace it, but it cannot be told
///   from the documents, since its real path cannot be resolved, or since
///   the document's, `document_path`, cannot be. The system may open such a
///   file all the same: one whose real path is too long for it to give, or
///   one named from a working directory below one that may not be searched.
///   One of the two is enough, since a symlink can lead from such a place
///   back to a file whose real path can be resolved.
async fn refused_replacement(
  settings : @settings.ImportOpenapiSettings,
  document_path : String?,
  read_paths : Array[String],
) -> String? {
  let output = settings.output
  let output_path = real_path(output).to_option()
  if output_path is Some(path) && read_paths.contains(path) {
    return Some(
      "is one of the documents being imported, and smock import-openapi does not replace it with its own conversion",
    )
  }
  // An output that does not exist has no real path either.
  if settings.overwrite &&
    (output_path is None || document_path is None) &&
    exists(output) {
    Some(
      "already exists, and smock import-openapi cannot tell whether it is one of the documents being imported: its real path or the document's cannot be resolved",
    )
  } else {
    None
  }
}

///|
/// Whether something is at `path`, such as a file or a symlink. False when
/// that cannot be looked at: writing there reports why.
async fn exists(path : String) -> Bool {
  try @fs.kind(path, follow_symlink=false) catch {
    _ => false
  } noraise {
    _ => true
  }
}

///|
/// Prints `problems`, one per line.
fn print_problems(problems : Array[@importopenapi.Problem]) -> Unit {
  for problem in problems {
    println(problem.to_string())
  }
}

///|
/// Prints a problem about the whole of `file`, as `smock check` prints it.
fn print_problem(file : String, message : String) -> Unit {
  println(@definitions.Diagnostic::{ file, pointer: "", message, }.to_string())
}

///|
/// Prints the one problem that stopped the import, about `file`, and the
/// summary line, and returns the exit status 1.
fn nothing_written(file : String, message : String) -> Int32 {
  print_problem(file, message)
  print_nothing_written(1)
  1
}

///|
/// Prints the summary line of an import that wrote `file`, with the counts
/// `counts`: `wrote ` and then the line of a problem about the whole file, so
/// that the file is named as a problem's line names one, on one line.
fn print_written(file : String, counts : String) -> Unit {
  let summary = @definitions.Diagnostic::{ file, pointer: "", message: counts, }
  println("wrote \{summary.to_string()}")
}

///|
/// Prints the summary line of an import that wrote nothing, for `errors`
/// errors.
fn print_nothing_written(errors : Int32) -> Unit {
  println("nothing written: \{errors} errors")
}

///|
/// The bytes of the document at `path`, at most `limit` of them, or why it
/// cannot be read, such as `no such file`. It mirrors `server`'s
/// `read_file`, with a limit.
async fn read_document(path : String, limit~ : Int32) -> Result[Bytes, String] {
  if is_directory(path) {
    return Err("is a directory")
  }
  try {
    let file = @fs.open(path, mode=ReadOnly)
    defer file.close()
    read_at_most(file, limit)
  } catch {
    err => Err(@server.read_failure(err))
  } noraise {
    bytes => Ok(bytes)
  }
}

///|
/// The first `limit` bytes of `file`, which has just been opened, or all of
/// it when it is shorter, so that a document larger than the converter
/// reads is never read whole.
async fn read_at_most(file : @fs.File, limit : Int32) -> Bytes {
  let buffer = @buffer.Buffer()
  while buffer.length() < limit {
    let max_len = (limit - buffer.length()).min(1024 * 1024)
    guard file.read_some(max_len~) is Some(chunk) else { break }
    buffer.write_bytes(chunk)
  }
  buffer.to_bytes()
}

///|
/// Why the output of `settings` is refused, if it is, as the message of a
/// problem about it:
/// - its directory does not exist, since the command makes no directory;
/// - it exists and is not a regular file: a directory, or a symlink, even
///   to a regular file;
/// - it is the document, whose real path is `document_path`, and which
///   `--overwrite on` would replace with its own conversion;
/// - it exists, and `--overwrite` is off.
///
/// When the output cannot be looked at, writing it reports why. When it
/// cannot be told from the document, since the real path of one of them
/// cannot be resolved, `refused_replacement` refuses it once the document
/// has been read, so that a document that cannot be read is reported as
/// that.
async fn refused_output(
  settings : @settings.ImportOpenapiSettings,
  document_path : String?,
) -> String? {
  let output = settings.output
  let kind = @fs.kind(output, follow_symlink=false) catch {
    @os_error.OSError(_) as err if err.is_ENOENT() || err.is_ENOTDIR() =>
      return refused_directory(output)
    _ => return None
  }
  match kind {
    Regular => ()
    SymLink =>
      return Some(
        "is a symlink, and smock import-openapi replaces only a regular file",
      )
    Directory =>
      return Some(
        "is a directory, and smock import-openapi replaces only a regular file",
      )
    _ =>
      return Some(
        "is not a regular file, and smock import-openapi replaces only a regular file",
      )
  }
  if document_path is Some(path) && real_path(output) == Ok(path) {
    Some(
      "is the document being imported, and smock import-openapi does not replace it with its own conversion",
    )
  } else if !settings.overwrite {
    Some(
      "already exists, and smock import-openapi replaces a file only with --overwrite on",
    )
  } else {
    None
  }
}

///|
/// Why `output`, which does not exist, is refused, if it is: because its
/// directory does not exist either.
async fn refused_directory(output : String) -> String? {
  let directory = match output.rev_find("/") {
    Some(0) => "/"
    Some(i) => output[:i].to_owned()
    None => "."
  }
  let is_directory = try @fs.kind(directory) catch {
    @os_error.OSError(_) as err if err.is_ENOENT() || err.is_ENOTDIR() => false
    // Writing the output reports why it cannot be looked at.
    _ => true
  } noraise {
    kind => kind is Directory
  }
  if is_directory {
    None
  } else {
    Some("cannot be written: its directory does not exist")
  }
}

///|
/// The most temporary files `write_atomically` tries before it gives up:
/// each is a new file, and one that exists is never touched.
let max_temporary_files : Int32 = 100

///|
/// The most bytes of UTF-8 that the name of a temporary file takes from the
/// output's name: with the `.` before them and the longest ending,
/// `.tmp99`, that is 255 bytes, the longest name that Linux's usual file
/// systems take.
let max_stem_bytes : Int32 = 248

///|
/// What the names of the temporary files for the output named `name` have
/// between their `.` and their ending: `name`, or, when it is longer than
/// `max_stem_bytes`, the first of its characters that fit in them whole.
fn temporary_stem(name : String) -> String {
  let bytes = @utf8.encode(name)
  if bytes.length() <= max_stem_bytes {
    return name
  }
  let mut end = max_stem_bytes
  // Back to the first byte of a character that the cut would split.
  while (bytes[end].to_int() & 0xC0) == 0x80 {
    end -= 1
  }
  @utf8.decode_lossy(bytes[:end])
}

///|
/// Writes `bytes` to `path`, or says why it cannot. The bytes go to a
/// temporary file in the same directory, which is then renamed to `path`.
/// Its name starts with `.`, so that a smock watching the directory skips
/// it, and takes no more of a long name than fits (`temporary_stem`). So a
/// reader of `path` sees the old file or the new one, never half a file. An
/// existing file at `path` is replaced only when `replace` is true:
/// otherwise the rename does not replace, so a file created there since
/// `refused_output` looked is kept. The temporary file is removed when
/// anything fails, if the directory still allows it, and no other file is
/// touched.
async fn write_atomically(
  path : String,
  bytes : Bytes,
  replace~ : Bool,
) -> Result[Unit, String] {
  let (directory, name) = match path.rev_find("/") {
    Some(i) => (path[:i + 1].to_owned(), path[i + 1:].to_owned())
    None => ("", path)
  }
  let stem = temporary_stem(name)
  for n in 0..<max_temporary_files {
    let temporary = if n == 0 {
      "\{directory}.\{stem}.tmp"
    } else {
      "\{directory}.\{stem}.tmp\{n}"
    }
    let file = @fs.open(
      temporary,
      mode=WriteOnly,
      create_mode=CreateNew,
      sync=Data,
    ) catch {
      // Another file, which is not this command's to touch.
      @os_error.OSError(_) as err if err.is_EEXIST() => continue
      err => return Err(write_failure(err))
    }
    // From here on, the temporary file is this command's own.
    return try {
      write_and_close(file, bytes)
      @fs.rename(temporary, path, replace~)
    } catch {
      err => {
        @fs.remove(temporary) catch {
          _ => ()
        }
        Err(write_failure(err))
      }
    } noraise {
      _ => Ok(())
    }
  }
  Err(
    "the temporary files .\{stem}.tmp to .\{stem}.tmp\{max_temporary_files - 1} all exist",
  )
}

///|
/// Writes `bytes` to `file`, then closes it, even when the write fails.
async fn write_and_close(file : @fs.File, bytes : Bytes) -> Unit {
  defer file.close()
  file.write(bytes)
}

///|
/// The message of a problem about an output that `err` stopped from being
/// written.
fn write_failure(err : Error) -> String {
  match err {
    @os_error.OSError(_) as err if err.is_EEXIST() =>
      "it exists now, and is not replaced"
    @os_error.OSError(_) as err if err.is_ENOENT() =>
      "its directory does not exist"
    // `read_failure`'s words for other errors, such as `permission denied`
    // or the system's message, fit a write as well as a read.
    err => @server.read_failure(err)
  }
}
