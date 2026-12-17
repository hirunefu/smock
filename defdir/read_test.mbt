// Reading a definitions directory into a definition set, as `read`
// describes it: which files it reads, and the problems it gives back. Each
// test makes its files in a temporary directory of its own and removes it.

///|
async test "a problem with the definitions directory itself names it as given: a path under a regular file" {
  // Source: read's doc comment, "Problems reading the directory come back
  // as diagnostics. A problem with `dir` itself names it as given." A path
  // under a regular file is not a missing directory: the system says that
  // a part of the path is not a directory (ENOTDIR), not that nothing is
  // there. A file has no top level, so the set holds no file. The words of
  // the problem's message are in no document: only the file it names is
  // checked.
  let parent = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(parent, recursive=true)
  write(parent, "users.json", "{}")
  let dir = "\{parent}/users.json/defs"
  let (set, problems) = @defdir.read(dir, body_file_dir="files")
  inspect(
    (
      $|problems name: \{problems.map(problem => problem.file).join(", ").replace_all(old=parent, new="<parent>")}
      $|Definition files: \{set.files.length()}, body files: \{set.body_files.length()}
    ),
    content=(
      #|problems name: <parent>/users.json/defs
      #|Definition files: 0, body files: 0
    ),
  )
}

///|
async test "a symlink in the body-file subdirectory that leads back to a directory of it is followed, and the read still gives the body files" {
  // Sources: read's doc comment, "The files under `body_file_dir` ... are
  // the body files, named relative to it. Symlinks are followed while they
  // stay inside it", and docs/definition-files.md, "Definition files":
  // "Symlinks inside it are followed while they stay inside it". The
  // symlink `files/loop` leads to `files` itself, which is inside. No
  // document says which names a read gives through such a loop, so only
  // `a.json` is looked for.
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  write(dir, "files/a.json", "Alice")
  @fs.symlink(target=".", "\{dir}/files/loop")
  let (set, _) = @defdir.read(dir, body_file_dir="files")
  inspect(
    "a.json is a body file, with its bytes: \{set.body_files.contains(("a.json", b"Alice"))}",
    content="a.json is a body file, with its bytes: true",
  )
}

///|
async test "a symlink in the body-file subdirectory whose target is missing gives no body file" {
  // Sources: read's doc comment, "The files under `body_file_dir` ... are
  // the body files, named relative to it. Symlinks are followed", and
  // docs/definition-files.md, "Definition files": "Body files live in the
  // body-file subdirectory ... Symlinks inside it are followed". A symlink
  // to a missing file leads to no file, so `gone.json` is no body file,
  // and `a.json` still is.
  // That it is no problem either: docs/definition-files.md, "Definition
  // files": "A symlink whose target is missing is skipped in the same way
  // ...: none of its files is a body file, and no problem is reported for
  // it", and read's doc comment: "A symlink whose target is missing is
  // left out, with no problem, at the top level and under
  // `body_file_dir`".
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  write(dir, "files/a.json", "Alice")
  @fs.symlink(target="missing.json", "\{dir}/files/gone.json")
  let (set, problems) = @defdir.read(dir, body_file_dir="files")
  inspect(
    "body files: \{set.body_files.map(file => file.0).join(", ")}",
    content="body files: a.json",
  )
  inspect("problems: \{problems.length()}", content="problems: 0")
}

///|
async test "a symlink at the top level whose target is missing is no Definition file, and no problem" {
  // Sources: docs/definition-files.md, "Definition files": "The Definition
  // files are the regular files at the top level ... Symlinks are
  // followed. A symlink whose target is missing is skipped, without a
  // problem.", and read's doc comment: "A symlink whose target is missing
  // is left out, with no problem, at the top level and under
  // `body_file_dir`". `users.json` is still a Definition file.
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  write(dir, "users.json", "{}")
  @fs.symlink(target="missing.json", "\{dir}/gone.json")
  let (set, problems) = @defdir.read(dir, body_file_dir="files")
  inspect(
    (
      $|Definition files: \{set.files.map(file => file.0).join(", ")}
      $|problems: \{problems.length()}
    ),
    content=(
      #|Definition files: users.json
      #|problems: 0
    ),
  )
}

///|
async test "a problem with the definitions directory itself names it as given: a regular file" {
  // Source: read's doc comment, "Reads the definitions directory `dir`",
  // "A missing directory gives an empty definition set" and "Problems
  // reading the directory come back as diagnostics. A problem with `dir`
  // itself names it as given." A regular file is there, so it is not
  // missing, and it is no directory to read. A file has no top level, so
  // the set holds no file. The words of the problem's message are in no
  // document: only the file it names is checked.
  let parent = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(parent, recursive=true)
  write(parent, "users.json", "{}")
  let dir = "\{parent}/users.json"
  let (set, problems) = @defdir.read(dir, body_file_dir="files")
  inspect(
    (
      $|problems name: \{problems.map(problem => problem.file).join(", ").replace_all(old=parent, new="<parent>")}
      $|Definition files: \{set.files.length()}, body files: \{set.body_files.length()}
    ),
    content=(
      #|problems name: <parent>/users.json
      #|Definition files: 0, body files: 0
    ),
  )
}

///|
async test "a directory that a symlink in the body-file subdirectory leads outside it is a problem named relative to the definitions directory, and none of its files is a body file" {
  // Sources: read's doc comment, "Symlinks are followed while they stay
  // inside it: a file or a directory that one leads outside is a problem",
  // and "a problem with a file or a directory in it names that relative to
  // `dir`"; docs/definition-files.md, "Definition files": "one that leads
  // a file or a directory outside it is a problem, so that nothing outside
  // is served". `files/shared` leads to `shared`, beside `files`; `a.json`
  // stays inside, so it is still a body file.
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  write(dir, "files/a.json", "Alice")
  write(dir, "shared/token", "not a body file")
  @fs.symlink(target="../shared", "\{dir}/files/shared")
  let (set, problems) = @defdir.read(dir, body_file_dir="files")
  inspect(
    (
      $|body files: \{set.body_files.map(file => file.0).join(", ")}
      $|problems name: \{problems.map(problem => problem.file).join(", ")}
    ),
    content=(
      #|body files: a.json
      #|problems name: files/shared
    ),
  )
}
