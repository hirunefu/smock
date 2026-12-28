///|
async test "a reset that the system refuses is logged as an error, and the caller learns that closing the connection does not reset it; a reset that the system takes logs nothing" {
  // docs/definition-files/faults.md, Connection Faults: "Should the
  // operating system refuse the reset, smock logs an error (`cannot reset
  // the connection`) and closes the connection with a FIN instead." The
  // connection closes that way unless reset_on_close has returned true.
  //
  // docs/running.md, Logs, names `level` and `msg`.
  //
  // The system refuses the option for a connection that is closed already.
  // smock never asks for one: it closes a connection after the reset. The
  // reason is EBADF, by setsockopt(2) and POSIX, whose text is "Bad file
  // descriptor". No document promises that the entry has it.
  let lines : Array[String] = []
  let logger = @log.Logger(write_line=line => lines.push(line), now=() => 0)
  let listener = @socket.TcpServer(@socket.Addr::parse("127.0.0.1:0"))
  defer listener.close()
  let client = @socket.Tcp::connect(listener.addr)
  defer client.close()
  let (conn, _) = listener.accept()
  defer conn.close()
  assert_true(reset_on_close(conn, logger))
  assert_eq(lines, [])
  conn.close()
  assert_false(reset_on_close(conn, logger))
  assert_eq(lines.length(), 1)
  guard @json.parse(lines[0])
    is { "level": "error", "msg": String(msg), "error": String(error), .. } else {
    fail("not an error with a message and the system's error: \{lines[0]}")
  }
  assert_eq(msg, "cannot reset the connection")
  assert_true(error.contains("Bad file descriptor"))
}
