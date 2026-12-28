// The Journal's byte bound at startup: what --journal-max-bytes or
// SMOCK_JOURNAL_MAX_BYTES sets, or else a quarter of the memory limit of
// smock's cgroup. smock runs in a systemd user scope with MemoryMax, as
// bench/bench.py runs it, so that its cgroup has a known memory limit. It
// runs in a mount namespace of its own where a test hides that limit.

///|
async test "journal byte bound: a quarter of the memory limit of smock's cgroup, unless the flag or the variable sets it" {
  if scope_unavailable() is Some(reason) {
    println(
      "skipped \"journal byte bound\" (e2e/journal_bound_test.mbt): it runs smock in a systemd user scope with a memory limit, but \{reason}",
    )
    return
  }
  let cases : Array[(Array[String], Map[String, String])] = [
    ([], {}),
    (["--journal-max-bytes", "1000000"], {}),
    ([], { "SMOCK_JOURNAL_MAX_BYTES": "2000000" }),
  ]
  let out = []
  for case in cases {
    let (args, env) = case
    let stopped = with_smock(
      ["--port", "0", ..args],
      env=user_manager_env(env),
      under=in_scope,
      _ => (),
    )
    out.push(startup_entry(stopped.logs, "journal byte bound"))
  }
  inspect(
    out.join("\n"),
    content=(
      #|{"level":"info","msg":"journal byte bound","maxBytes":13631488,"source":"memoryLimit","memoryLimit":54525952}
      #|{"level":"info","msg":"journal byte bound","maxBytes":1000000,"source":"flag"}
      #|{"level":"info","msg":"journal byte bound","maxBytes":2000000,"source":"variable"}
    ),
  )
}

///|
/// The log entries of the two byte bounds in `logs`, without their time,
/// with why smock could not read its memory limit written
/// `<why, naming FILE>` when it names `file`, the file at fault. No
/// document gives the words.
fn bounds_without_limit(logs : Array[String], file : String) -> String {
  ["journal byte bound", "state byte bound"]
  .map(msg => {
    let entry = startup_entry(logs, msg)
    guard (@json.parse(entry) catch { _ => return entry }) is Object(fields) &&
      fields.get("memoryLimitError") is Some(String(why)) &&
      why.contains(file) else {
      return entry
    }
    fields["memoryLimitError"] = Json::string("<why, naming \{file}>")
    Json::object(fields).stringify()
  })
  .join("\n")
}

///|
async test "byte bounds: both are 64 MiB, and the log says why, when smock cannot read its memory limit, as on a cgroup v1 host; /metrics then leaves out the metrics whose files smock cannot read, and answers" {
  // docs/admin-api.md, The Journal: smock reads "`memory.max` of the cgroup
  // v2 that `/proc/self/cgroup` names, under `/sys/fs/cgroup`"; "Without a
  // limit (`max`), or when it cannot be read, as on a cgroup v1 host, the
  // bound is 64 MiB", whose `source` is `default`, with
  // "`memoryLimitError`, why it could not read one".
  // docs/definition-files/variables.md, The state bound, says the same of
  // its own. docs/admin-api.md, Process and cgroup metrics: "A metric whose
  // file smock cannot read when it starts is left out", and "`/metrics`
  // answers all the same". process_start_time_seconds comes from no file.
  //
  // Here /proc holds only /proc/self/cgroup, and /sys/fs/cgroup only
  // memory.max. /proc is hidden last, since `mount` reads it.
  let hide =
    #|mount -t tmpfs tmpfs /sys/fs/cgroup && echo "$1" >/sys/fs/cgroup/memory.max && mount -t tmpfs tmpfs /proc && mkdir /proc/self && echo "$2" >/proc/self/cgroup
  let cases = [
    // A cgroup v1 host's /proc/self/cgroup has no line of a cgroup v2.
    (
      "/proc/self/cgroup names no cgroup v2",
      in_namespaces(hide, args=["max", "5:memory:/pod"]),
      "/proc/self/cgroup",
    ),
    (
      "memory.max holds neither a number nor max",
      in_namespaces(hide, args=["lots", "0::/"]),
      "/sys/fs/cgroup/memory.max",
    ),
  ]
  if unavailable_under(cases[0].1) is Some(reason) {
    println(
      "skipped \"byte bounds: both are 64 MiB\" (e2e/journal_bound_test.mbt): it hides /proc and /sys/fs/cgroup from smock in a user namespace, but \{reason}",
    )
    return
  }
  let out = []
  for case in cases {
    let (name, under, file) = case
    let mut metrics = ""
    let stopped = with_smock(["--port", "0"], under~, smock => {
      let response = smock.admin("GET", "/metrics", token=None)
      let names = parse_prometheus(response.body)
        .map(sample => sample.name)
        .filter(name => {
          ["process_", "smock_process_", "smock_node_", "smock_cgroup_"]
          .iter()
          .any(prefix => name.has_prefix(prefix))
        })
      metrics = "/metrics: \{response.status}, of the process and its cgroup only \{names.join(", ")}"
    })
    out.push("\{name}:")
    out.push(bounds_without_limit(stopped.logs, file))
    out.push(metrics)
  }
  inspect(
    out.join("\n"),
    content=(
      #|/proc/self/cgroup names no cgroup v2:
      #|{"level":"info","msg":"journal byte bound","maxBytes":67108864,"source":"default","memoryLimitError":"<why, naming /proc/self/cgroup>"}
      #|{"level":"info","msg":"state byte bound","maxBytes":67108864,"source":"default","memoryLimitError":"<why, naming /proc/self/cgroup>"}
      #|/metrics: 200, of the process and its cgroup only process_start_time_seconds
      #|memory.max holds neither a number nor max:
      #|{"level":"info","msg":"journal byte bound","maxBytes":67108864,"source":"default","memoryLimitError":"<why, naming /sys/fs/cgroup/memory.max>"}
      #|{"level":"info","msg":"state byte bound","maxBytes":67108864,"source":"default","memoryLimitError":"<why, naming /sys/fs/cgroup/memory.max>"}
      #|/metrics: 200, of the process and its cgroup only process_start_time_seconds
    ),
  )
}

///|
/// The command that runs the command after it in a cgroup of its own below
/// a scope with the memory limit `scope_memory_max`: `name`, where `\377`
/// stands for the octet FF, as the shell's `printf` writes it. The cgroup
/// has no controller, and so no memory.max. The shell moves itself there,
/// by writing 0 to cgroup.procs, and becomes that command by exec.
/// systemd-run would write `$$`, the shell's process ID, as `$`.
fn in_child_cgroup(name : String) -> Array[String] {
  let script =
    #|child="/sys/fs/cgroup$(sed -n "s/^0:://p" /proc/self/cgroup)/$(printf "$0")" && mkdir "$child" && echo 0 >"$child/cgroup.procs" && exec "$@"
  let scope = in_scope[:in_scope.length() - 1]
  [..scope, "-p", "Delegate=yes", "--", "sh", "-c", script, name]
}

///|
async test "byte bounds: both are 64 MiB, and the log says why, when smock's own cgroup has no memory.max, even below one with a limit, or when its name is not UTF-8" {
  // docs/admin-api.md, The Journal: "Without a limit (`max`), or when it
  // cannot be read, as on a cgroup v1 host, the bound is 64 MiB", whose
  // `source` is `default`, with "`memoryLimitError`, why it could not read
  // one". docs/definition-files/variables.md, The state bound, says the
  // same of its own. docs/adr/0004: "the rule reads only smock's own
  // cgroup", so the limit of the scope above it is not seen.
  //
  // Without a limit on that scope the test would not tell whether smock
  // reads it, so it needs a scope that gets the limit, as well as a cgroup
  // below it.
  let env = user_manager_env(Map([]))
  let unavailable = match scope_unavailable() {
    None => unavailable_under(in_child_cgroup("leaf"), env~)
    reason => reason
  }
  if unavailable is Some(reason) {
    println(
      "skipped \"byte bounds: both are 64 MiB, when smock's own cgroup has no memory.max\" (e2e/journal_bound_test.mbt): it runs smock in a cgroup below a systemd user scope with a memory limit, but \{reason}",
    )
    return
  }
  let out = []
  let cases = [
    ("no memory.max", "leaf", "/leaf/memory.max"),
    ("a name that is not UTF-8", "leaf\\377", "/proc/self/cgroup"),
  ]
  for case in cases {
    let (name, cgroup, file) = case
    let stopped = with_smock(
      ["--port", "0"],
      env~,
      under=in_child_cgroup(cgroup),
      _ => (),
    )
    out.push("\{name}: exit status \{stopped.status}")
    out.push(bounds_without_limit(stopped.logs, file))
  }
  inspect(
    out.join("\n"),
    content=(
      #|no memory.max: exit status 0
      #|{"level":"info","msg":"journal byte bound","maxBytes":67108864,"source":"default","memoryLimitError":"<why, naming /leaf/memory.max>"}
      #|{"level":"info","msg":"state byte bound","maxBytes":67108864,"source":"default","memoryLimitError":"<why, naming /leaf/memory.max>"}
      #|a name that is not UTF-8: exit status 0
      #|{"level":"info","msg":"journal byte bound","maxBytes":67108864,"source":"default","memoryLimitError":"<why, naming /proc/self/cgroup>"}
      #|{"level":"info","msg":"state byte bound","maxBytes":67108864,"source":"default","memoryLimitError":"<why, naming /proc/self/cgroup>"}
    ),
  )
}

///|
async test "journal byte bound: the Journal holds no more than the bound smock logs, and evicts beyond it" {
  with_definitions([("users.json", journal_defs)], dir => {
    let stopped = with_smock(
      ["--dir", dir, "--port", "0", "--journal-max-bytes", "1000"],
      smock => {
        // Each entry counts at least 256 bytes, so four overflow the bound.
        for i in 1..<=4 {
          let _ = smock.request("GET", "/users/\{i}", headers=[
            ("Host", "localhost"),
          ])
        }
        let text = smock.admin("GET", "/metrics").body
        let bytes = metric_value(text, "smock_journal_bytes")
        let evictions = metric_value(text, "smock_journal_evictions_total")
        inspect(
          "within the bound: \{bytes > 0.0 && bytes <= 1000.0}, evicted: \{evictions > 0.0}",
          content="within the bound: true, evicted: true",
        )
      },
    )
    inspect(
      startup_entry(stopped.logs, "journal byte bound"),
      content=(
        #|{"level":"info","msg":"journal byte bound","maxBytes":1000,"source":"flag"}
      ),
    )
  })
}
