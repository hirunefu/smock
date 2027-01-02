// Reading the files smock is given by path, such as the TLS certificate
// and key files, the Admin API token file and the sample request of
// `smock render`, with one wording of why a file cannot be read.

///|
/// Why a file could not be read, from the error reading it raised: `no such
/// file`, `permission denied`, or the OS error otherwise.
pub fn read_failure(err : Error) -> String {
  match err {
    @os_error.OSError(_) as err if err.is_ENOENT() => "no such file"
    @os_error.OSError(_) as err if err.is_EACCES() => "permission denied"
    err => err.to_string()
  }
}

///|
/// The contents of a file, at most `limit` bytes of them when given, or why
/// it cannot be read, such as `no such file`.
pub async fn read_file(
  path : String,
  limit? : Int32,
) -> Result[Bytes, String] noraise {
  // Such as a Secret volume's directory given instead of a file in it.
  let is_dir = try @fs.kind(path) catch {
    _ => false
  } noraise {
    kind => kind is Directory
  }
  if is_dir {
    return Err("is a directory")
  }
  try {
    guard limit is Some(limit) else { @fs.read_file(path).binary() }
    let file = @fs.open(path, mode=ReadOnly)
    defer file.close()
    read_at_most(file, limit)
  } catch {
    err => Err(read_failure(err))
  } noraise {
    bytes => Ok(bytes)
  }
}

///|
/// The first `limit` bytes of `file`, which has just been opened, or all of
/// it when it is shorter, so that a file larger than its reader takes is
/// never read whole.
pub async fn read_at_most(file : @fs.File, limit : Int32) -> Bytes {
  let buffer = @buffer.Buffer()
  while buffer.length() < limit {
    let max_len = (limit - buffer.length()).min(1024 * 1024)
    guard file.read_some(max_len~) is Some(chunk) else { break }
    buffer.write_bytesview(chunk)
  }
  buffer.to_bytes()
}

///|
/// The text of the file at `path`, or why it cannot be read, such as `no
/// such file`, or `it is not UTF-8 text`.
pub async fn read_text_file(path : String) -> Result[String, String] noraise {
  let bytes = @fs.read_file(path).binary() catch {
    err => return Err(read_failure(err))
  }
  try @utf8.decode(bytes) catch {
    _ => Err("it is not UTF-8 text")
  } noraise {
    text => Ok(text)
  }
}
