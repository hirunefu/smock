// What a poll compares before it reads anything: a stamp notes the names a
// check would list and the times of the files it would read, and a poll
// reads only when it may note something other than the stamp before it.
// Real files give the times; each stamp is given the time it is taken at,
// so that a test can say how long after a change it was taken.

///|
/// A stamp taken at `at` that notes `names` and the file at `path`.
async fn stamp_of(
  path : String,
  at~ : Int64,
  names~ : String = "users.json",
) -> @watch.Stamp {
  let stamp = @watch.Stamp(now=at)
  stamp.note(names)
  stamp.note_file(path)
  stamp
}

///|
/// When the file at `path` last changed, in milliseconds since the epoch.
async fn changed_at(path : String) -> Int64 {
  let (seconds, nanoseconds) = @fs.ctime(path)
  seconds * 1000 + (nanoseconds / 1_000_000).to_int64()
}

///|
async test "a stamp is trusted only when it was taken at least 2 s after the newest change it notes" {
  let dir = @fs.tmpdir(prefix="smock-stamp-")
  defer @fs.rmdir(dir, recursive=true)
  let path = "\{dir}/users.json"
  @fs.write_file(path, "{}")
  let changed = changed_at(path)
  inspect(
    (
      $|taken 1.9 s after the change: trusted \{stamp_of(path, at=changed + 1900).trusted()}
      $|taken 2.1 s after the change: trusted \{stamp_of(path, at=changed + 2100).trusted()}
    ),
    content=(
      #|taken 1.9 s after the change: trusted false
      #|taken 2.1 s after the change: trusted true
    ),
  )
}

///|
async test "a stamp changes when a noted file is written again, replaced through a symlink or removed, or other names are noted" {
  let dir = @fs.tmpdir(prefix="smock-stamp-")
  defer @fs.rmdir(dir, recursive=true)
  let path = "\{dir}/users.json"
  @fs.write_file("\{dir}/v1.json", "{}")
  @fs.write_file("\{dir}/v2.json", "{}")
  @fs.symlink(target="v1.json", path)
  let at = @async.now()
  let last = stamp_of(path, at~)
  let out = [
    "nothing changed: same \{stamp_of(path, at~).notes_same(last)}",
    "other names noted: same \{stamp_of(path, at~, names="orders.json").notes_same(last)}",
  ]
  // Later than the coarsest clock tick, so that each change gets a time of
  // its own.
  let changes : Array[(String, async () -> Unit)] = [
    ("written again with the same bytes", () => @fs.write_file(path, "{}")),
    (
      "replaced through a symlink",
      () => {
        @fs.symlink(target="v2.json", "\{dir}/next")
        @fs.rename("\{dir}/next", path)
      },
    ),
    ("removed", () => @fs.remove("\{dir}/v2.json")),
  ]
  let mut last = last
  for change in changes {
    let (name, make) = change
    @async.sleep(20)
    make()
    let next = stamp_of(path, at~)
    out.push("\{name}: same \{next.notes_same(last)}")
    last = next
  }
  inspect(
    out.join("\n"),
    content=(
      #|nothing changed: same true
      #|other names noted: same false
      #|written again with the same bytes: same false
      #|replaced through a symlink: same false
      #|removed: same false
    ),
  )
  // The caller may have resolved the real path itself, as defdir does,
  // and the file may go before it is opened. note_file's doc: the stamp
  // then notes why the file's times cannot be had, so it is not the same
  // as one taken while the file was there. The Stamp's doc: a poll that
  // finds nothing changed costs only the calls for the metadata, so while
  // the file stays removed, each stamp notes the same.
  let removed = "\{dir}/v1.json"
  let real = @fs.realpath(removed)
  let resolved : async () -> @watch.Stamp = () => {
    let stamp = @watch.Stamp(now=at)
    stamp.note("users.json")
    stamp.note_file(removed, real~)
    stamp
  }
  let there = resolved()
  @fs.remove(removed)
  let gone = resolved()
  let unnoted = @watch.Stamp(now=at)
  unnoted.note("users.json")
  inspect(
    (
      $|removed after its real path was resolved: same \{gone.notes_same(there)}
      $|why its times cannot be had is noted: same as noting nothing \{gone.notes_same(unnoted)}
      $|still removed: same \{resolved().notes_same(gone)}
    ),
    content=(
      #|removed after its real path was resolved: same false
      #|why its times cannot be had is noted: same as noting nothing false
      #|still removed: same true
    ),
  )
}

///|
/// Sets the modification time of the file at `path` to `seconds` since the
/// epoch, which also sets its change time to now: moonbitlang/async has no
/// call for it.
async fn set_modified(path : String, seconds~ : Int64) -> Unit {
  let status = @process.run("touch", ["-m", "-d", "@\{seconds}", path])
  guard status == 0 else { fail("touch exited with \{status}") }
}

///|
async test "a modification time ahead of the clock does not keep a stamp from being trusted, and is told" {
  let dir = @fs.tmpdir(prefix="smock-stamp-")
  defer @fs.rmdir(dir, recursive=true)
  let path = "\{dir}/users.json"
  @fs.write_file(path, "{}")
  // A day ahead, as from a host whose clock ran ahead.
  let ahead = @async.now() / 1000 + 86_400
  set_modified(path, seconds=ahead)
  let changed = changed_at(path)
  let last = stamp_of(path, at=changed + 2100)
  let poll = stamp_of(path, at=changed + 12_000)
  // Later than the coarsest clock tick, so that the write gets a time of
  // its own.
  @async.sleep(20)
  @fs.write_file(path, "{}")
  let written = stamp_of(path, at=changed + 12_000)
  inspect(
    (
      $|taken 2.1 s after the change: trusted \{last.trusted()}
      $|nothing changed: same \{poll.notes_same(last)}
      $|written again: same \{written.notes_same(poll)}
      $|ahead of the clock: \{last.ahead() == Some((path, ahead * 1000))}
      $|after the write, ahead of the clock: \{written.ahead() is Some(_)}
    ),
    content=(
      #|taken 2.1 s after the change: trusted true
      #|nothing changed: same true
      #|written again: same false
      #|ahead of the clock: true
      #|after the write, ahead of the clock: false
    ),
  )
}

///|
async test "a stamp notes where a file really is, so that a symlink pointed at another file with the very same times shows" {
  let dir = @fs.tmpdir(prefix="smock-stamp-")
  defer @fs.rmdir(dir, recursive=true)
  let path = "\{dir}/users.json"
  @fs.mkdir("\{dir}/a")
  @fs.mkdir("\{dir}/b")
  @fs.write_file("\{dir}/a/users.json", "{}")
  // A hard link: another name for the same file, so the very same times,
  // as two files written within one clock tick can have.
  let status = @process.run("ln", ["\{dir}/a/users.json", "\{dir}/b/users.json"])
  guard status == 0 else { fail("ln exited with \{status}") }
  @fs.symlink(target="a/users.json", path)
  let at = @async.now()
  let last = stamp_of(path, at~)
  @fs.symlink(target="b/users.json", "\{dir}/next")
  @fs.rename("\{dir}/next", path)
  inspect(
    "pointed at b: same \{stamp_of(path, at~).notes_same(last)}",
    content="pointed at b: same false",
  )
}

///|
async test "a glance looks at the change time of each file its stamp noted and each path it was told to, following symlinks, and differs when one is written, replaced through a symlink or removed, gains an entry, or appears" {
  let dir = @fs.tmpdir(prefix="smock-stamp-")
  defer @fs.rmdir(dir, recursive=true)
  let path = "\{dir}/users.json"
  @fs.write_file("\{dir}/v1.json", "{}")
  @fs.write_file("\{dir}/v2.json", "{}")
  @fs.symlink(target="v1.json", path)
  @fs.mkdir("\{dir}/files")
  let at = @async.now()
  let stamp = @watch.Stamp(now=at)
  stamp.note_file(path)
  stamp.glance_at("\{dir}/files")
  stamp.glance_at("\{dir}/later")
  let mut last = stamp.glance(now=at)
  let out = ["nothing changed: same \{stamp.glance(now=at).notes_same(last)}"]
  // Later than the coarsest clock tick, so that each change gets a time of
  // its own.
  let changes : Array[(String, async () -> Unit)] = [
    ("written again with the same bytes", () => @fs.write_file(path, "{}")),
    (
      "replaced through a symlink",
      () => {
        @fs.symlink(target="v2.json", "\{dir}/next")
        @fs.rename("\{dir}/next", path)
      },
    ),
    ("removed", () => @fs.remove("\{dir}/v2.json")),
    (
      "an entry added to a directory",
      () => @fs.write_file("\{dir}/files/1.json", "{}"),
    ),
    ("a missing directory created", () => @fs.mkdir("\{dir}/later")),
  ]
  for change in changes {
    let (name, make) = change
    @async.sleep(20)
    make()
    let next = stamp.glance(now=at)
    out.push("\{name}: same \{next.notes_same(last)}")
    last = next
  }
  inspect(
    out.join("\n"),
    content=(
      #|nothing changed: same true
      #|written again with the same bytes: same false
      #|replaced through a symlink: same false
      #|removed: same false
      #|an entry added to a directory: same false
      #|a missing directory created: same false
    ),
  )
}

///|
async test "a glance is trusted, as a stamp is, only when it was taken at least 2 s after the newest change time it notes" {
  let dir = @fs.tmpdir(prefix="smock-stamp-")
  defer @fs.rmdir(dir, recursive=true)
  let path = "\{dir}/users.json"
  @fs.write_file(path, "{}")
  let changed = changed_at(path)
  let stamp = @watch.Stamp(now=changed)
  stamp.glance_at(path)
  inspect(
    (
      $|taken 1.9 s after the change: trusted \{stamp.glance(now=changed + 1900).trusted()}
      $|taken 2.1 s after the change: trusted \{stamp.glance(now=changed + 2100).trusted()}
    ),
    content=(
      #|taken 1.9 s after the change: trusted false
      #|taken 2.1 s after the change: trusted true
    ),
  )
}
