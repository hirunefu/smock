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
  // Also docs/definition-files.md, "Checking a definitions directory": "A
  // path that cannot be looked at, such as one under a regular file
  // (`users.json/defs`), is not a directory that does not exist: it is a
  // problem, which names the path as given".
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
  // symlink `files/loop` leads to `files` itself, which is inside.
  // Which names the read gives through it: docs/definition-files.md,
  // "Definition files": "A symlink that leads to a directory its own name
  // passes through, such as `files/loop` pointing at `.` or `files/a/b/up`
  // pointing at `..`, adds no body file under that name, so a loop of
  // symlinks ends." So the body files are `a.json` and nothing else.
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  write(dir, "files/a.json", "Alice")
  @fs.symlink(target=".", "\{dir}/files/loop")
  let (set, _) = @defdir.read(dir, body_file_dir="files")
  inspect(
    "a.json is a body file, with its bytes: \{set.body_files.contains(("a.json", b"Alice"))}",
    content="a.json is a body file, with its bytes: true",
  )
  inspect(
    "body files: \{set.body_files.map(file => file.0).join(", ")}",
    content="body files: a.json",
  )
}

///|
async test "a directory in the body-file subdirectory that two paths lead to gives its files as body files under each, and a Stub names one by either" {
  // Sources: docs/definition-files.md, "Definition files": "A file is a
  // body file under each path that leads to it without passing through a
  // directory twice ...: with `files/latest` pointing at `releases/3`,
  // `files/releases/3/x.json` is both `latest/x.json` and
  // `releases/3/x.json`". By docs/definition-files/responses.md, a
  // `bodyFile` that "names a file that does not exist, is reported", and
  // both of these exist. The example is #537's first. The maintainer chose
  // on 2026-12-24 (#537) that a body file is read under each path that leads
  // to it.
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  write(dir, "files/releases/3/x.json", "Alice")
  @fs.symlink(target="releases/3", "\{dir}/files/latest")
  write(
    dir,
    "stubs.json",
    (
      #|{ "mocks": [{ "name": "m" }],
      #|  "stubs": [
      #|    { "id": "by-release", "mock": "m", "request": { "path": "/3" },
      #|      "response": { "status": 200, "bodyFile": "releases/3/x.json" } },
      #|    { "id": "by-latest", "mock": "m", "request": { "path": "/latest" },
      #|      "response": { "status": 200, "bodyFile": "latest/x.json" } }] }
    ),
  )
  let (set, _) = @defdir.read(dir, body_file_dir="files")
  let problems = match
    @defdir.load(Some(dir), body_file_dir="files", env=@template.no_env) {
    Ok(_) => "none"
    Err(problems) => problems.map(problem => problem.message).join("; ")
  }
  inspect(
    (
      $|body files: \{set.body_files.map(file => file.0).join(", ")}
      $|each has the file's bytes: \{set.body_files.all(file => file.1 == b"Alice")}
      $|problems: \{problems}
    ),
    content=(
      #|body files: latest/x.json, releases/3/x.json
      #|each has the file's bytes: true
      #|problems: none
    ),
  )
}

///|
async test "a directory that a path of symlinks leads back up to gives its files under its own path too, and no path passes through a directory twice" {
  // Source: docs/definition-files.md, "Definition files": "A file is a
  // body file under each path that leads to it without passing through a
  // directory twice". The example is #537's second: `files/a` leads to
  // `d/e`, whose `back` leads up to `files/d`, so `k.json` in `files/d` is
  // both `a/back/k.json` and `d/k.json`. The maintainer chose it on
  // 2026-12-24 (#537).
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  write(dir, "files/d/k.json", "Alice")
  @fs.mkdir("\{dir}/files/d/e")
  @fs.symlink(target="d/e", "\{dir}/files/a")
  @fs.symlink(target="..", "\{dir}/files/d/e/back")
  let names = () => {
    let (set, _) = @defdir.read(dir, body_file_dir="files")
    set.body_files.map(file => file.0).join(", ")
  }
  inspect(names(), content="a/back/k.json, d/k.json")
  // A file in `files/d/e` is there as `a` and as `d/e`. The path
  // `a/back/e/y.json` passes through `files/d/e` twice, as `a` and as
  // `a/back/e`, and `d/e/back/e/y.json` does too, so neither is a body
  // file.
  write(dir, "files/d/e/y.json", "Bob")
  inspect(names(), content="a/back/k.json, a/y.json, d/e/y.json, d/k.json")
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
async test "a body file or a directory whose real path is longer than the system allows is left out, with no problem" {
  // Sources: docs/definition-files.md, "Definition files": "and so is a
  // file or a directory whose real path cannot be resolved, such as one
  // whose real path is longer than the system allows (PATH_MAX, 4096 bytes
  // on Linux): none of its files is a body file, and no problem is
  // reported for it", and read's doc comment: "and so is a file or a
  // directory under `body_file_dir` whose real path cannot be resolved".
  // `files/a_link` leads to `d1` and eleven directories of 200 bytes below
  // it, so a path through it is more than 2,000 bytes shorter than its
  // real path, and the system finds what is below it. Below it, `d2` and
  // eleven more directories bring the real path of the last one to 4,090
  // bytes, its name sized from the real path of the temporary directory.
  // That real path can be resolved; those of `x.json` and of the directory
  // `deeper` in it, 4,097 bytes, cannot. So neither, nor the `y.json` in
  // `deeper`, is a body file, and `a.json` still is.
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  write(dir, "files/a.json", "Alice")
  let mut target = "d1"
  for _ in 0..<11 {
    target = "\{target}/\{String::make(200, 'a')}"
  }
  @fs.mkdir("\{dir}/files/\{target}", recursive=true)
  @fs.symlink(target~, "\{dir}/files/a_link")
  let real = @fs.realpath(dir)
  // The bytes left for the eleven names, after the real path of `d2` and
  // the eleven slashes before them.
  let left = 4090 - @utf8.encode("\{real}/files/\{target}/d2").length() - 11
  let mut chain = "d2"
  for i in 0..<11 {
    let length = if i < 10 { left / 11 } else { left - 10 * (left / 11) }
    chain = "\{chain}/\{String::make(length, 'b')}"
  }
  write(dir, "files/a_link/\{chain}/x.json", "X")
  write(dir, "files/a_link/\{chain}/deeper/y.json", "Y")
  let (set, problems) = @defdir.read(dir, body_file_dir="files")
  inspect(
    (
      $|body files: \{set.body_files.map(file => file.0).join(", ")}
      $|problems: \{problems.length()}
    ),
    content=(
      #|body files: a.json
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

///|
async test "a body file has the bytes of the file that its path leads to; a symlink to a file outside the body-file subdirectory is a problem, whether the file may be read or not; and a named pipe is no body file and is not opened" {
  // Sources: read's doc comment, "Symlinks are followed while they stay
  // inside it: a file or a directory that one leads outside is a problem",
  // and docs/definition-files.md, "Definition files", which says the same.
  // The problem of such a file is the same without the permission to read
  // it: smock looks at where the path leads before it opens the file. For
  // root, who may read the file all the same, only that coverage is lost.
  // Body files are "the regular files under" the subdirectory
  // (`DirReader::read_body_files`), so a named pipe is none, and opening
  // one would wait for its writer: the read would not end.
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  write(dir, "files/users/1.json", "Alice")
  @fs.symlink(target="users/1.json", "\{dir}/files/alias.json")
  write(dir, "secret.txt", "not a body file")
  @fs.symlink(target="../secret.txt", "\{dir}/files/leak.txt")
  write(dir, "closed.txt", "not a body file")
  @fs.chmod("\{dir}/closed.txt", 0o000)
  @fs.symlink(target="../closed.txt", "\{dir}/files/closed.txt")
  let status = @process.run("mkfifo", ["\{dir}/files/pipe"])
  guard status == 0 else { fail("mkfifo exited with \{status}") }
  let (set, problems) = @defdir.read(dir, body_file_dir="files")
  let body_files = set.body_files.map(file => {
    "\{file.0}: \{@utf8.decode_lossy(file.1)}"
  })
  inspect(
    (
      $|\{body_files.join("\n")}
      $|problems:
      $|\{problems.map(problem => problem.to_string()).join("\n")}
    ),
    content=(
      #|alias.json: Alice
      #|users/1.json: Alice
      #|problems:
      #|files/closed.txt: leads outside the body-file subdirectory files, which body files must stay inside
      #|files/leak.txt: leads outside the body-file subdirectory files, which body files must stay inside
    ),
  )
}

///|
async test "open_real_path gives where an open file is, also once another file is at the path it was opened by, and the reason that `failure` gives once the file is removed" {
  // Source: open_real_path's doc comment, "The real path of `file`, which
  // is open, whatever is now at the path it was opened by, or why it
  // cannot be told", and "The link of a file that has been removed since
  // leads nowhere, and `failure` words that error".
  let dir = @fs.tmpdir(prefix="smock-read-")
  defer @fs.rmdir(dir, recursive=true)
  let real = @fs.realpath(dir)
  write(dir, "a.json", "Alice")
  @fs.symlink(target="a.json", "\{dir}/link.json")
  let file = @fs.open("\{dir}/link.json", mode=ReadOnly)
  defer file.close()
  let place = () => {
    let place = @defdir.open_real_path(file, failure=_ => "it is gone")
    match place {
      Ok(path) => path.replace(old=real, new="<dir>")
      Err(reason) => "none: \{reason}"
    }
  }
  let opened = place()
  @fs.rename("\{dir}/a.json", "\{dir}/moved.json")
  write(dir, "a.json", "Bob")
  let replaced = place()
  @fs.remove("\{dir}/moved.json")
  let removed = place()
  inspect(
    (
      $|opened by link.json: \{opened}
      $|moved, and another file at a.json: \{replaced}
      $|removed: \{removed}
      $|its bytes: \{file.read_all().text()}
    ),
    content=(
      #|opened by link.json: <dir>/a.json
      #|moved, and another file at a.json: <dir>/moved.json
      #|removed: none: it is gone
      #|its bytes: Alice
    ),
  )
}
