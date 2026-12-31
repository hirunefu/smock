// HTTP/1.1 connections: the loop that reads requests from any byte stream
// and has each one answered, which the admin port uses too
// (`serve_connection`), and what the plain and the TLS port answer with it
// (`MockPorts::serve`).

///|
/// Serves the requests for the Mocks that arrive on one connection of the
/// plain or the TLS port: `stream`, which reads and writes through `tcp`,
/// the connection's socket. Returns whether `stream` can still be written
/// to: not after a reset Fault, since closing `tcp` then resets the
/// connection with an RST, nor after a write timed out, since the client
/// takes nothing more.
///
/// With `h2c`, as on the plain port, a connection that starts with the
/// HTTP/2 connection preface is served as HTTP/2 (`MockPorts::serve_http2`),
/// and any other over HTTP/1.1, as below. Without it, as on the TLS port
/// for a connection that did not choose `h2` by ALPN, every connection is
/// HTTP/1.1.
///
/// Each request takes the steps every request to the Mocks takes
/// (`MockPorts::decide`, `commit` and `done`), and `H1Connection::respond`
/// writes its response over HTTP/1.1, between them.
///
/// The engine's plan for a request may hold back the response by a delay:
/// the status line is written once the delay is over, and meanwhile other
/// connections are served as usual. A connection Fault in the plan ends the
/// connection instead of the response, or part of the way through it. A
/// reset comes once the whole request, body included, has been read, and
/// nothing is written before it but the `100 Continue` the request may
/// have asked for, which comes before the Stub is known; when it cannot be
/// set up, the failure is logged and the connection closes as for a close
/// Fault.
///
/// The request's Journal entry, if the engine returned one, is committed
/// just before the response's last bytes are written, so that a client
/// that has the whole response finds its request in the Journal: before
/// the last event of a stream of Server-Sent Events. A request that ends
/// otherwise, as with a connection Fault or a client that goes away, is
/// committed when it ends, before the connection closes. The entry's timing
/// is filled in then.
///
/// Each request is counted in the traffic metrics once its response is
/// written, or once the connection ends before it is, with the time from
/// the request being read in full to then: for a request pipelined behind
/// others, its wait behind their responses counts. Nothing is counted
/// before the response, so counting never holds one back. Bytes the codec
/// rejects count as a request no Mock answered and no Stub matched, timed
/// from the read that brought them, but they are neither unmatched requests
/// nor recorded in the Journal: the engine never sees them.
///
/// In the mockoon log format, each request the engine handled gets its
/// Transaction recorded line once it is counted and `respond` is done with
/// it, however it ended, after its error line when its Stub's template or
/// data write failed. Bytes the codec rejects get none. The json format
/// logs nothing per request, and costs nothing per request for this beyond
/// a test where the request is counted.
///
/// While smock drains, a response says `Connection: close`, and the
/// connection closes after it.
async fn[S : @io.Reader + @io.Writer + ReadOutput] MockPorts::serve(
  self : MockPorts,
  stream : S,
  tcp : @socket.Tcp,
  connection : Connection,
  h2c~ : Bool,
) -> Bool {
  let h1 : H1Connection = {
    ports: self,
    tcp,
    headers: DecodedHeaders::new(),
    pending_line: match self.mockoon {
      Some(lines) => Some(PendingLine::new(lines))
      None => None
    },
    was_reset: false,
  }
  // Each request's line comes once `H1Connection::respond` is done with it,
  // however it ended, so that the json format's request path has only a
  // tail call more.
  let respond : async (WatchedStream[S], @http1.Request, Stopwatch, Int64) -> Bool = match
    h1.pending_line {
    Some(pending_line) =>
      (stream, request, stopwatch, now) => {
        defer pending_line.write(request)
        h1.respond(stream, request, stopwatch, now)
      }
    None =>
      (stream, request, stopwatch, now) => {
        h1.respond(stream, request, stopwatch, now)
      }
  }
  let served = serve_connection(
    stream,
    self.settings,
    connection~,
    h2c~,
    respond~,
    // The refusals of a Mock's port have no body, whatever the method.
    reject=(stream, status, _, stopwatch) => {
      self.reject(stream, status, stopwatch)
    },
  )
  match served {
    Http1(writable~) => writable && !h1.was_reset
    Http2(read) => self.serve_http2(stream, connection, read)
  }
}

///|
/// One connection of the plain or the TLS port, as long as it is served over
/// HTTP/1.1.
priv struct H1Connection {
  ports : MockPorts
  /// The connection's socket, which a reset Fault sets up.
  tcp : @socket.Tcp
  /// The header fields of its requests, decoded.
  headers : DecodedHeaders
  /// In the mockoon log format, the outcome of the request whose Transaction
  /// recorded line is still to be written.
  pending_line : PendingLine?
  /// Whether closing `tcp` resets the connection, after a reset Fault.
  mut was_reset : Bool
}

///|
/// Answers `request`, which had arrived in full when `stopwatch` started, on
/// `stream`, at `now`, and returns whether the connection stays open after
/// it.
async fn[S : @io.Writer] H1Connection::respond(
  self : H1Connection,
  stream : WatchedStream[S],
  request : @http1.Request,
  stopwatch : Stopwatch,
  now : Int64,
) -> Bool {
  let ports = self.ports
  let outcome = ports.decide(
    to_engine_request(request, self.headers.of(request)),
    now~,
  )
  defer {
    ports.done(outcome, stopwatch)
    if self.pending_line is Some(pending_line) {
      pending_line.outcome = Some(outcome)
    }
  }
  let plan = outcome.plan
  // Most responses are a body sent at once, without a delay or a Fault:
  // written here as `write_response` writes them, without the layers of
  // async calls it and `@io.Writer::write` add.
  if plan.delay_ms == 0 && plan.fault is None && plan.body is Bytes(body) {
    let close = ports.lifecycle.is_draining()
    let response = @http1.encode_response(
      plan.status,
      plan.headers,
      body,
      request~,
      close~,
      date=ports.dates.at(now),
    )
    ports.commit(outcome.journal)
    // Each write that returns has made progress, and gives the next
    // the whole write timeout from then.
    let watchdog = stream.watchdog
    let mut since = now
    let mut written = 0
    for ;; {
      watchdog.writing(since)
      written += @io.Writer::write_once(
        stream.stream,
        response,
        offset=written,
        len=response.length() - written,
      )
      watchdog.stop_writing()
      if written == response.length() {
        break
      }
      since = @async.now()
    }
    return @http1.keeps_open(request~, close~) && !ports.lifecycle.is_draining()
  }
  self.carry_out(stream, request, outcome)
}

///|
/// Answers `request` on `stream` as the engine planned in `outcome`, step by
/// step: its delay, then its response or its connection Fault. Returns
/// whether the connection stays open after it.
async fn[S : @io.Writer] H1Connection::carry_out(
  self : H1Connection,
  stream : WatchedStream[S],
  request : @http1.Request,
  outcome : @engine.Outcome,
) -> Bool {
  let ports = self.ports
  let plan = outcome.plan
  // The entry is committed once, by whichever comes first: the
  // response's last bytes, or the end of the request.
  let pending = Ref(outcome.journal)
  let commit = () => {
    ports.commit(pending.val)
    pending.val = None
  }
  defer commit()
  if plan.delay_ms > 0 {
    @async.sleep(plan.delay_ms)
  }
  // The Date is the time the head is written, after the delay.
  let keep_open = match plan.fault {
    None =>
      write_response(
        stream,
        plan,
        request,
        date=ports.dates.at(@async.now()),
        close=ports.lifecycle.is_draining(),
        before_last=commit,
      )
    // Closing the connection sends an RST, once the Journal entry is
    // committed, so that a client that sees the reset finds it there.
    Some(Reset) => {
      self.was_reset = reset_on_close(self.tcp, ports.logger)
      false
    }
    // Closing the connection sends a FIN.
    Some(Close) => false
    Some(Partial) =>
      write_response(
        stream,
        plan,
        request,
        date=ports.dates.at(@async.now()),
        partial=true,
      )
  }
  // A response that began before the drain, such as a stream, and ends
  // during it closes its connection too.
  keep_open && !ports.lifecycle.is_draining()
}

///|
/// Writes to `stream` the response, with no body and `Connection: close`, to
/// bytes that are not a valid request or are over a limit, with the status
/// `status`, and counts them as rejected, with the time `stopwatch` gives.
async fn[S : @io.Writer] MockPorts::reject(
  self : MockPorts,
  stream : WatchedStream[S],
  status : Int32,
  stopwatch : Stopwatch,
) -> Unit {
  defer self.rejected(stopwatch)
  @io.Writer::write(
    stream,
    @http1.encode_response(
      status,
      [],
      b"",
      close=true,
      date=self.dates.at(@async.now()),
    ),
  )
}

///|
/// Serves the requests that arrive on one connection, in turn, until the
/// client closes it, a request asks to close it, a request cannot be parsed
/// or is over a limit, or a timeout runs out:
///
/// - the idle timeout, while the connection waits for a request: from when
///   it opens, then from each response;
/// - the read timeout, while a request arrives: from its first byte until
///   all of it, body included, has arrived. A request whose first bytes
///   came before a response was written, as pipelined requests do, has it
///   from when that response is written, since nothing is read meanwhile;
/// - the write timeout, while a write waits on the client to take its
///   bytes: from when it starts, then from each progress, so that only a
///   client that takes nothing for that long is cut. smock's own waits, as
///   a delay before a response, do not count.
///
/// It reads and writes only through `stream`, so the same loop serves any
/// byte stream: a TCP connection, or a TLS session on top of one. It logs
/// nothing per request: in the mockoon log format, `respond` does. Returns
/// `Http1` with whether `stream` can still be written to: not after a write
/// timed out.
///
/// - `respond` writes the response to each request, or part of it, and
///   returns whether the connection stays open after it. It writes to
///   `stream` through the `WatchedStream` it gets, which gives each write
///   the write timeout. It also gets a stopwatch started when the request
///   had been read in full: at the read that brought its last byte, which
///   may be well before the response to a request pipelined after others;
///   and the time it is called, as `@async.now()` gives it. While it waits,
///   the connection reads nothing, and other connections are served as
///   usual.
/// - `reject` writes the response, with `Connection: close`, to bytes that
///   are not a valid request or are over a limit, with the status the codec
///   chose, through the `WatchedStream` it gets too. It gets whether they
///   are a HEAD, whose answer carries no body
///   (`@http1.Parser::invalid_is_head`), and a stopwatch started at the read
///   that brought them, or that brought the last byte of the requests
///   before them.
/// - `connection`, when given, is kept told whether the connection is idle,
///   so that a drain can close it.
/// - With `h2c`, the first octets are checked for the HTTP/2 connection
///   preface first (`ConnectionLoop::read_preface`). A connection that
///   starts with it is not served here: the loop returns `Http2` with the
///   octets read so far, for the HTTP/2 loop to go on with. The idle timeout
///   bounds the wait for the first octet, and the read timeout from it the
///   rest of the preface, and of a request that turns out to be HTTP/1.1.
async fn[S : @io.Reader + @io.Writer] serve_connection(
  stream : S,
  settings : @settings.ServeSettings,
  respond~ : async (WatchedStream[S], @http1.Request, Stopwatch, Int64) -> Bool,
  reject~ : async (WatchedStream[S], Int32, Bool, Stopwatch) -> Unit,
  connection? : Connection,
  h2c~ : Bool = false,
) -> Served {
  let mut writable = true
  let mut preface = None
  @async.with_task_group(group => {
    let now = @async.now()
    let watchdog = Watchdog::new(group, write_timeout=settings.write_timeout_ms)
    // A write that timed out ends the group.
    defer {
      writable = !watchdog.write_timed_out
    }
    let out : WatchedStream[S] = { stream, watchdog, }
    // Every wait below keeps this one object, rather than each of its parts.
    let state = ConnectionLoop::new(settings, watchdog, connection, now)
    if h2c {
      match state.read_preface(stream) {
        Absent => ()
        Present(read) => {
          preface = Some(read)
          return
        }
        Ended => return
      }
    }
    for ;; {
      match state.parser.next() {
        Complete(request) => {
          if !respond(out, request, state.last_read, state.now) {
            return
          }
          state.now = @async.now()
          state.idle_deadline = state.now + state.idle_timeout
          state.read_deadline = None
          state.read_since = state.now
        }
        Continue => {
          // A 1xx response may leave out Date (RFC 9110, section 6.6.1).
          @io.Writer::write(out, @http1.encode_response(100, [], b""))
          state.now = @async.now()
        }
        NeedMore => {
          let deadline = state.next_deadline()
          if !state.begin_read(deadline, idle=!state.parser.in_request()) {
            return
          }
          let n = @io.Reader::read(stream, state.buf)
          if !state.end_read(n) {
            return
          }
          state.read_since = state.now
          state.parser.feed(state.buf.unsafe_reinterpret_as_bytes()[:n])
        }
        Invalid(status~) => {
          reject(out, status, state.parser.invalid_is_head(), state.last_read)
          return
        }
      }
    }
  })
  // A read that timed out ended the task group while the connection waited.
  if connection is Some(connection) {
    connection.idle = false
  }
  match preface {
    Some(read) => Http2(read)
    None => Http1(writable~)
  }
}

///|
/// How a connection `serve_connection` served ended.
priv enum Served {
  /// Served over HTTP/1.1 to its end, with whether its stream can still be
  /// written to.
  Http1(writable~ : Bool)
  /// Not served: it starts with the HTTP/2 connection preface. The octets
  /// read so far, the preface first.
  Http2(Bytes)
}

///|
/// What the loop of `serve_connection` keeps between its waits.
priv struct ConnectionLoop {
  parser : @http1.Parser
  /// What each read reads into.
  buf : FixedArray[Byte]
  /// The timeouts of the connection's waits on its client.
  watchdog : Watchdog
  connection : Connection?
  idle_timeout : Int64
  read_timeout : Int64
  /// The time, as `@async.now()` gives it, read again after each wait: for
  /// reading, for writing a response or a 100 Continue. Between waits only
  /// the parser runs, so it stays the time until the next wait, and the
  /// response to a request gets it as the time its write starts.
  mut now : Int64
  mut idle_deadline : Int64
  mut read_deadline : Int64?
  /// When the bytes not yet parsed began to count against the read timeout:
  /// when they were read, or, for bytes read before a response, when it was
  /// written, since nothing is read while a response is written. The bytes
  /// of the preface check (`read_preface`) count from the first of them.
  mut read_since : Int64
  /// Started at the last read, which brought the last byte of every request
  /// the parser holds complete.
  mut last_read : Stopwatch
}

///|
/// The state of a connection that opens at `now`. `watchdog` keeps the
/// timeouts of its waits, and `connection`, when given, is told whether it
/// is idle.
fn ConnectionLoop::new(
  settings : @settings.ServeSettings,
  watchdog : Watchdog,
  connection : Connection?,
  now : Int64,
) -> ConnectionLoop {
  let idle_timeout = settings.idle_timeout_ms.to_int64()
  {
    parser: @http1.Parser(
      header_size_limit=settings.loading.header_size_limit,
      header_count_limit=settings.header_count_limit,
      body_limit=settings.body_limit,
    ),
    buf: FixedArray::make(16 * 1024, b'\x00'),
    watchdog,
    connection,
    idle_timeout,
    read_timeout: settings.read_timeout_ms.to_int64(),
    now,
    idle_deadline: now + idle_timeout,
    read_deadline: None,
    read_since: now,
    last_read: Stopwatch::start(),
  }
}

///|
/// The deadline of the next read of the HTTP/1.1 loop: that of the request
/// in progress, which began with the bytes of the last read, or earlier, or
/// else that of an idle connection.
fn ConnectionLoop::next_deadline(self : ConnectionLoop) -> Int64 {
  if !self.parser.in_request() {
    self.read_deadline = None
    return self.idle_deadline
  }
  let deadline = self.read_deadline.unwrap_or(
    self.read_since + self.read_timeout,
  )
  self.read_deadline = Some(deadline)
  deadline
}

///|
/// Makes ready for a read that waits until `deadline` at most, with the
/// connection `idle` or not meanwhile, or returns false when the deadline
/// has passed already. Once it passes, the watchdog ends the task group, and
/// with it the read and the connection.
fn ConnectionLoop::begin_read(
  self : ConnectionLoop,
  deadline : Int64,
  idle~ : Bool,
) -> Bool {
  if deadline - self.now <= 0L {
    return false
  }
  if self.connection is Some(connection) {
    connection.idle = idle
  }
  self.watchdog.reading(deadline, self.now)
  true
}

///|
/// The read that `begin_read` made ready for has brought `n` octets. Returns
/// false for 0: the client has closed the connection.
fn ConnectionLoop::end_read(self : ConnectionLoop, n : Int32) -> Bool {
  self.watchdog.stop_reading()
  if self.connection is Some(connection) {
    connection.idle = false
  }
  guard n > 0 else { return false }
  self.last_read = Stopwatch::start()
  self.now = @async.now()
  true
}
