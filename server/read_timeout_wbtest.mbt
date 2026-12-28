///|
/// A client whose octets are there one at a time, each as soon as smock
/// reads it, on a smock that is busy for `busy_ms` before it reads the next.
/// No read waits, so no other task runs between two of them, not even the
/// one that ends a connection at its deadline (`Watchdog`): smock sees that
/// the read timeout has passed only when it looks at the time itself. Over
/// a socket, that takes a deadline that passes in the very turn of the event
/// loop in which an octet is read, which no client can choose.
priv struct BusyReads {
  octets : Bytes
  busy_ms : Int64
  /// How many octets smock has read.
  mut read : Int32
  /// When smock read the first, in `@async.now()` milliseconds.
  mut began : Int64
  /// What smock has written.
  written : @buffer.Buffer
  /// Lends the reader the buffer that the library asks for. Nobody writes to
  /// it, so the buffer stays empty.
  unused : @io.PipeRead
}

///|
/// The buffer of the pipe that nobody writes to: each octet goes straight to
/// the buffer that smock reads into.
impl @io.Reader for BusyReads with fn _get_internal_buffer(self) {
  @io.Reader::_get_internal_buffer(self.unused)
}

///|
/// The next octet, or the end of the stream after the last.
impl @io.Reader for BusyReads with fn _direct_read(self, buf, offset~, max_len~) {
  if self.read == self.octets.length() || max_len == 0 {
    return 0
  }
  let now = @async.now()
  if self.read == 0 {
    self.began = now
  } else {
    while @async.now() < now + self.busy_ms {

    }
  }
  buf[offset] = self.octets[self.read]
  self.read += 1
  1
}

///|
/// Takes all that smock writes.
impl @io.Writer for BusyReads with fn write_once(self, data, offset~, len~) {
  self.written.write_bytesview(data[offset:offset + len])
  len
}

///|
async test "a connection whose octets keep coming ends once the read timeout has passed since the first of them, also when no read waits: with the rest of the HTTP/2 preface or of a request unread, and without an answer" {
  // docs/http2.md, Timeouts, of a connection's first octet: "From that
  // octet, the rest of the preface has the read timeout instead, on either
  // port". docs/running.md, Limits and timeouts, over HTTP/1.1: "from its
  // first byte it has the whole read timeout to arrive."
  //
  // The same section of docs/running.md, of how both end: "a timeout, read,
  // idle or write, closes the connection without a response." docs/http2.md,
  // Timeouts, gives a late preface GOAWAY on the TLS port alone.
  //
  // The octets of each case take over 100 ms, five times the read timeout,
  // but each comes well within it.
  let settings = @settings.ServeSettings::from_matches(
    @settings.serve_command().parse(argv=["--read-timeout-ms", "20"], env={}),
  )
  let cases = [
    ("the HTTP/2 preface, on the plain port", @http2.preface, true),
    (
      "a request over HTTP/1.1", b"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n", false,
    ),
  ]
  let out = []
  for case in cases {
    let (label, octets, h2c) = case
    let client : BusyReads = {
      octets,
      busy_ms: 5,
      read: 0,
      began: 0,
      written: @buffer.Buffer(),
      unused: @io.pipe().0,
    }
    let mut answered = false
    let served = serve_connection(
      client,
      settings,
      h2c~,
      respond=(_, _, _, _) => {
        answered = true
        false
      },
      reject=(_, _, _, _) => answered = true,
    )
    let elapsed = @async.now() - client.began
    out.push(
      "\{label}: ended after at least 20 ms: \{elapsed >= 20}, with octets unread: \{client.read < octets.length()}, as HTTP/2: \{served is Http2(_)}, answered: \{answered}, written: \{@utf8.decode_lossy(client.written.to_bytes()).escape()}",
    )
  }
  inspect(
    out.join("\n"),
    content=(
      #|the HTTP/2 preface, on the plain port: ended after at least 20 ms: true, with octets unread: true, as HTTP/2: false, answered: false, written: ""
      #|a request over HTTP/1.1: ended after at least 20 ms: true, with octets unread: true, as HTTP/2: false, answered: false, written: ""
    ),
  )
}
