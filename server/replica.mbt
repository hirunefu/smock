///|
/// The name of this replica: the host name the kernel gives it, which in
/// Kubernetes is the Pod's hostname. It comes from
/// `/proc/sys/kernel/hostname` on Linux and from `uname -n` elsewhere, so
/// no C is needed (ADR 0001). A name that is not UTF-8 counts as none.
/// `unknown` when neither gives one.
async fn replica_name() -> String {
  let from_proc = @fs.read_file("/proc/sys/kernel/hostname").text() catch {
    _ => ""
  }
  match from_proc.trim() {
    "" => ()
    name => return name.to_owned()
  }
  let from_uname = try {
    let (status, out) = @process.collect_stdout("uname", ["-n"])
    if status == 0 {
      out.text()
    } else {
      ""
    }
  } catch {
    _ => ""
  }
  match from_uname.trim() {
    "" => "unknown"
    name => name.to_owned()
  }
}
