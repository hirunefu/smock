///|
/// Reads the definitions directory `dir`, if any, and validates it into a
/// snapshot, or returns every problem: those reading the directory, then
/// those in the definition set. `smock serve` and `smock check` both load
/// definitions this way, so a set that one accepts, the other accepts too.
/// Templates may read the environment variables `env`, and each block of a
/// static gRPC reply's metadata may take `header_size_limit` octets,
/// `--header-size-limit`. A valid set's digest is computed by `digest`, so
/// that other tasks, such as the admin port's probes, run while it is.
///
/// Without a directory, the definition set is empty.
pub async fn load(
  dir : String?,
  body_file_dir~ : String,
  env~ : @template.Env,
  header_size_limit~ : Int32 = @definitions.default_header_size_limit,
) -> Result[@definitions.Snapshot, Array[@definitions.Diagnostic]] {
  let (set, read_problems) = match dir {
    Some(dir) => read(dir, body_file_dir~)
    None => ({ files: [], body_files: [], }, [])
  }
  load_set(set, read_problems~, env~, header_size_limit~)
}

///|
/// Validates `set`, read with the problems `read_problems`, into a
/// snapshot, as `load` does once it has read the set. Only a valid set is
/// hashed, so the problems of an invalid one come without the wait for
/// its digest, which grows with the size of its body files.
async fn load_set(
  set : @definitions.DefinitionSet,
  read_problems~ : Array[@definitions.Diagnostic],
  env~ : @template.Env,
  header_size_limit~ : Int32 = @definitions.default_header_size_limit,
) -> Result[@definitions.Snapshot, Array[@definitions.Diagnostic]] {
  match @definitions.validate(set, read_problems~, env~, header_size_limit~) {
    Ok(valid) => Ok(valid.snapshot(digest=digest(set)))
    Err(problems) => Err(problems)
  }
}

///|
/// How many bytes `digest` hashes between pauses: about a millisecond's
/// work for a release build.
let digest_step_bytes : Int32 = 65536

///|
/// The definition set digest of `set`, as `DefinitionSet::digest` gives it,
/// computed a step at a time with a pause after each step. Hashing takes
/// time in proportion to the bytes of the files, about 240 ms for a 16 MiB
/// body file in a release build, and smock serves every connection from
/// one event loop. So the connections are served between steps, and a
/// large body file delays a request by one step at most, not by the whole
/// digest.
pub async fn digest(set : @definitions.DefinitionSet) -> String noraise {
  let digester = set.digester()
  for ;; {
    if digester.step(budget=digest_step_bytes) is Some(digest) {
      return digest
    }
    @async.pause()
  }
}

///|
/// Reads the definitions directory `dir` into a definition set.
///
/// - Definition files are the regular files at the top level whose names
///   end in `.yaml`, `.yml` or `.json`. Symlinks are followed.
/// - Entries whose names start with `.` are skipped, at every level. This
///   covers the `..data` entries of ConfigMap volumes.
/// - Files come in byte-wise name order.
/// - The files under `body_file_dir`, a subdirectory of `dir`, are the body
///   files, named relative to it. Symlinks are followed while they stay
///   inside it: a file or a directory that one leads outside is a problem.
///   smock opens each body file once, looks up where the file that is open
///   is, and reads that file. It needs `/proc` for this: without it, each
///   body file is a problem.
/// - A file is a body file under each path that leads to it without passing
///   through a directory twice, and is read once for each. So a path that
///   leads back to a directory it passes through adds none, and a loop of
///   symlinks ends.
/// - A missing directory gives an empty definition set.
/// - A symlink whose target is missing is left out, with no problem, at the
///   top level and under `body_file_dir`, and so is a file or a directory
///   under `body_file_dir` whose real path cannot be resolved.
///
/// Problems reading the directory come back as diagnostics. A problem with
/// `dir` itself names it as given; a problem with a file or a directory in
/// it names that relative to `dir`.
pub async fn read(
  dir : String,
  body_file_dir~ : String,
) -> (@definitions.DefinitionSet, Array[@definitions.Diagnostic]) noraise {
  let reader : DirReader = { root: dir, diagnostics: [], stamp: None, }
  let set = reader.read(body_file_dir~)
  (set, reader.diagnostics)
}

///|
/// Notes in `stamp` what `read` would read from the definitions directory
/// `dir`, without reading any file: whether the directory exists, the names
/// it would list, the kind of each entry it would look at, where each body
/// file really is, the times of each file it would read and the problems it
/// would report. So a poll can tell, from the stamp alone, that a read
/// would give the same definition set and the same problems.
///
/// A glance at the stamp looks at each file it would read, each directory
/// it would list, `dir` included, and each path it found missing, such as
/// `dir` itself or a symlink's missing target. A directory's change time
/// changes with any name in it, even one that a read skips.
pub async fn stamp(
  stamp : @watch.Stamp,
  dir : String,
  body_file_dir~ : String,
) -> Unit {
  let reader : DirReader = { root: dir, diagnostics: [], stamp: Some(stamp), }
  let _ = reader.read(body_file_dir~)
  for diagnostic in reader.diagnostics {
    stamp.note("problem \{diagnostic.file}: \{diagnostic.message}")
  }
}

///|
/// Reading one definitions directory: the directory, as given, and the
/// problems found so far. Every path it takes is relative to the
/// directory, and `""` is the directory itself.
///
/// While it takes a stamp instead, it notes in it what it finds, and the
/// times of each file in place of reading it, and has a glance at the stamp
/// look at each directory it lists and each path it finds missing.
priv struct DirReader {
  root : String
  diagnostics : Array[@definitions.Diagnostic]
  stamp : @watch.Stamp?
}

///|
/// Reads the directory into a definition set, as `read` describes, or,
/// while taking a stamp, an empty one.
async fn DirReader::read(
  self : DirReader,
  body_file_dir~ : String,
) -> @definitions.DefinitionSet noraise {
  let set : @definitions.DefinitionSet = { files: [], body_files: [], }
  let exists = @fs.exists(self.root) catch {
    err => {
      self.problem("", "cannot be read: \{err}")
      return set
    }
  }
  if !exists {
    self.note("missing")
    self.glance_at("")
    return set
  }
  if self.kind("") is Some(kind) && !(kind is Directory) {
    self.problem("", "the definitions directory is not a directory")
    return set
  }
  for name in self.visible_entries("") {
    if !@definitions.is_json_or_yaml_name(name) {
      continue
    }
    if self.kind(name) is Some(Regular) && self.read_file(name) is Some(bytes) {
      set.files.push((name, bytes))
    }
  }
  if self.kind(body_file_dir) is Some(Directory) {
    self.read_body_files(
      body_file_dir,
      set.body_files,
      base=body_file_dir,
      inside=None,
      ancestors=[],
    )
  }
  set
}

///|
/// Notes `note` in the stamp, while taking one.
fn DirReader::note(self : DirReader, note : String) -> Unit {
  if self.stamp is Some(stamp) {
    stamp.note(note)
  }
}

///|
/// Has a glance at the stamp, while taking one, look at `relative`.
fn DirReader::glance_at(self : DirReader, relative : String) -> Unit {
  if self.stamp is Some(stamp) {
    stamp.glance_at(self.path(relative))
  }
}

///|
/// The path of `relative` on the file system.
fn DirReader::path(self : DirReader, relative : String) -> String {
  if relative == "" {
    self.root
  } else {
    "\{self.root}/\{relative}"
  }
}

///|
/// Reports a problem with `relative`, named relative to the directory, or
/// as given when it is the directory itself.
fn DirReader::problem(
  self : DirReader,
  relative : String,
  message : String,
) -> Unit {
  self.diagnostics.push({
    file: if relative == "" {
      self.root
    } else {
      relative
    },
    pointer: "",
    message,
  })
}

///|
/// Reads the regular files under `relative` into `out`, recursively, named
/// relative to `base`, the body-file subdirectory. `inside` is where `base`
/// really is, once symlinks are resolved, or `None` when `relative` is
/// `base` itself. A file or a directory whose real path is not inside it
/// is reported instead: a symlink leads it outside `base`.
///
/// `ancestors` holds the real paths of the directories that the walk is
/// inside, from `base` to the one that `relative` is in, and is as it was
/// once `relative` is read. A directory among them is not read again, so a
/// loop of symlinks ends. One that the walk has left is, so a directory
/// that two paths lead to gives its files under each.
///
/// `base` is a subdirectory of the definitions directory, never `""`, and
/// `relative` is `base` or a path under it.
async fn DirReader::read_body_files(
  self : DirReader,
  relative : String,
  out : Array[(String, Bytes)],
  base~ : String,
  inside~ : String?,
  ancestors~ : Array[String],
) -> Unit noraise {
  let real = self.realpath(relative)
  guard real is Some(real) else { return }
  let inside = inside.unwrap_or(real)
  if !self.stays_inside(relative, real~, inside~, base~) {
    return
  }
  // A symlink may lead back to a directory that the walk is inside.
  if ancestors.contains(real) {
    return
  }
  ancestors.push(real)
  for name in self.visible_entries(relative) {
    let path = "\{relative}/\{name}"
    match self.kind(path) {
      Some(Regular) =>
        if self.read_body_file(path, inside~, base~) is Some(bytes) {
          out.push((path[base.length() + 1:].to_owned(), bytes))
        }
      Some(Directory) =>
        self.read_body_files(path, out, base~, inside=Some(inside), ancestors~)
      _ => ()
    }
  }
  ancestors.pop() |> ignore
}

///|
/// Whether `real`, the real path of `relative`, is `inside` or within it,
/// `inside` being the real path of the body-file subdirectory `base`.
/// Reports `relative` when it is not.
fn DirReader::stays_inside(
  self : DirReader,
  relative : String,
  real~ : String,
  inside~ : String,
  base~ : String,
) -> Bool {
  let prefix = if inside.has_suffix("/") { inside } else { "\{inside}/" }
  if real == inside || real.has_prefix(prefix) {
    return true
  }
  self.problem(
    relative,
    "leads outside the body-file subdirectory \{base}, which body files must stay inside",
  )
  false
}

///|
/// The names in `relative` that do not start with `.`, in byte-wise order.
async fn DirReader::visible_entries(
  self : DirReader,
  relative : String,
) -> Array[String] noraise {
  let names = @fs.readdir(self.path(relative)) catch {
    err => {
      self.problem(relative, "cannot be read: \{err}")
      return []
    }
  }
  let visible = names.filter(name => !name.has_prefix("."))
  visible.sort_by((a, b) => @utf8.encode(a).lexical_compare(@utf8.encode(b)))
  self.note("\{self.path(relative)}: entries \{visible.join("/")}")
  self.glance_at(relative)
  visible
}

///|
/// The real path of `relative`, once symlinks are resolved, or `None` when
/// it cannot be resolved.
async fn DirReader::realpath(
  self : DirReader,
  relative : String,
) -> String? noraise {
  try @fs.realpath(self.path(relative)) catch {
    _ => {
      self.note("\{self.path(relative)}: no real path")
      None
    }
  } noraise {
    real => {
      self.note("\{self.path(relative)}: real path \{real}")
      Some(real)
    }
  }
}

///|
/// The kind of the file at `relative`, following symlinks, or `None` when
/// it cannot be found, such as a symlink to a missing file. While taking a
/// stamp, notes it, and has a glance at the stamp look at `relative` when
/// it cannot be found.
async fn DirReader::kind(
  self : DirReader,
  relative : String,
) -> @fs.FileKind? noraise {
  let kind = try @fs.kind(self.path(relative)) catch {
    _ => None
  } noraise {
    kind => Some(kind)
  }
  if self.stamp is Some(_) {
    let shown = match kind {
      Some(Regular) => "a file"
      Some(Directory) => "a directory"
      Some(_) => "something else"
      None => "missing"
    }
    self.note("\{self.path(relative)}: \{shown}")
    if kind is None {
      self.glance_at(relative)
    }
  }
  kind
}

///|
/// The bytes of the body file at `relative`, a regular file, or `None` when
/// it is not read: its real path cannot be resolved, or it is a problem,
/// such as one that `stays_inside` reports. While taking a stamp, notes its
/// real path and times instead, and gives `None`.
///
/// The file that is open decides, and is what is read. The real path of
/// `relative` is looked at before, so that a file outside `inside` is
/// reported as that, whether it may be opened or not.
async fn DirReader::read_body_file(
  self : DirReader,
  relative : String,
  inside~ : String,
  base~ : String,
) -> Bytes? noraise {
  guard self.realpath(relative) is Some(real) &&
    self.stays_inside(relative, real~, inside~, base~) else {
    return None
  }
  if self.stamp is Some(stamp) {
    stamp.note_file(self.path(relative), real~)
    return None
  }
  let unreadable = reason => {
    self.problem(relative, "cannot be read: \{reason}")
    None
  }
  try {
    let file = @fs.open(self.path(relative), mode=ReadOnly)
    defer file.close()
    guard file.kind() is Regular else {
      return unreadable("not a regular file")
    }
    match open_real_path(file, failure=lookup_failure) {
      Ok(real) if self.stays_inside(relative, real~, inside~, base~) =>
        Some(file.read_all().binary())
      Ok(_) => None
      Err(reason) => unreadable(reason)
    }
  } catch {
    err => unreadable("\{err}")
  } noraise {
    bytes => bytes
  }
}

///|
/// The bytes of the Definition file at `relative`, or `None` when it cannot
/// be read. While taking a stamp, notes its real path and times instead,
/// and gives `None`.
async fn DirReader::read_file(
  self : DirReader,
  relative : String,
) -> Bytes? noraise {
  if self.stamp is Some(stamp) {
    stamp.note_file(self.path(relative))
    return None
  }
  try @fs.read_file(self.path(relative)).binary() catch {
    err => {
      self.problem(relative, "cannot be read: \{err}")
      None
    }
  } noraise {
    bytes => Some(bytes)
  }
}

///|
/// Why `open_real_path` cannot tell where a body file is, from the error of
/// its lookup. `smock serve` compares the problems of a read with those of
/// the one before, so this gives the system's reason without the path that
/// was looked up, which names the number of the open file.
fn lookup_failure(err : Error) -> String {
  let reason = match err {
    @os_error.OSError(_) as err if err.is_ENOENT() =>
      "it may have been removed since it was opened"
    @os_error.OSError(errno, ..) =>
      @os_error.OSError(errno, context=open_files).to_string()
    err => err.to_string()
  }
  "smock cannot tell where it is: \{reason}"
}

///|
/// Where Linux links each number of a file that smock has open to the file.
let open_files = "/proc/self/fd"

///|
/// The real path of `file`, which is open, whatever is now at the path it
/// was opened by, or why it cannot be told. Linux links
/// `/proc/self/fd/<n>` to the file that is open as `n`. The link of a file
/// that has been removed since leads nowhere, and `failure` words that
/// error, or any other of the lookup. Without `/proc`, no path is given
/// rather than one that may be another file's.
pub async fn open_real_path(
  file : @fs.File,
  failure~ : (Error) -> String,
) -> Result[String, String] noraise {
  try @fs.realpath("\{open_files}/\{file.fd()}") catch {
    err => {
      let has_open_files = @fs.exists(open_files) catch { _ => false }
      if has_open_files {
        Err(failure(err))
      } else {
        Err("smock cannot tell where it is without \{open_files}")
      }
    }
  } noraise {
    real => Ok(real)
  }
}
