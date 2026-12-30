// HTTP/2 connections, h2c on the plain port and h2 on the TLS port, served
// through the `http2` package of moonbitstack/moonhttp (ADR 0005). Each
// connection has one moonhttp `Conn`, which keeps its frames, stream
// states, flow control, settings, field validation and header compression;
// smock owns the I/O, the mapping onto the engine and the timeouts. The
// loop here ties together parts that change apart:
//
// - the frame reader (`FrameReader`, http2_frames.mbt), which caps the
//   header table size the client's SETTINGS allow, with
//   `H2Connection::judge`, where each frame is judged before it reaches
//   the `Conn`, and counted when it does no work (`NoWorkFrames`,
//   http2_defences.mbt);
// - the record of the client's streams (`StreamRecord`, http2_streams.mbt),
//   which the judge holds HEADERS frames against, which counts the streams
//   open against `--http2-max-concurrent-streams`, and the streams reset
//   before smock finished them against the bound on Rapid Reset, and which
//   every RST_STREAM smock sends goes into, through `H2Connection::reset`;
// - the mapping from a stream onto the engine's request (`H2Request`,
//   http2_requests.mbt), with the header limits, which refuse a stream
//   with 431, and the checks of HTTP/1.1's rules and of `--body-limit`,
//   which refuse it with 400 or 413 (`H2Connection::refuse`,
//   http2_received.mbt);
// - the response encoding (`response_fields`, http2_responses.mbt);
// - the writing of what the `Conn` queues, through the connection's one
//   writer (`H2Writer`, http2_output.mbt);
// - the tasks of the streams whose responses wait (`H2Connection::wait`,
//   http2_answers.mbt, and `wait_call` for a gRPC call, which its deadline
//   can end, grpc_deadlines.mbt), the slow writes of bodies larger than the
//   client's windows, which resume as the client widens them
//   (`H2Connection::write_slowly`, http2_answers.mbt), and the streams of
//   Server-Sent Events (`H2Connection::start_events`, http2_events.mbt);
// - the HTTP/2 forms of the connection Faults (http2_faults.mbt): RST_STREAM
//   for `reset`, half the response then RST_STREAM for `partial`, and
//   GOAWAY for `close`;
// - the deadlines of the connection and of its streams, with the write
//   timeout of the bodies that wait for the client's windows, which the
//   connection's one watchdog keeps (`H2Connection::expire`);
// - the drain on SIGTERM, with its two GOAWAYs (`H2Connection::start_drain`);
// - in the mockoon log format, the Transaction recorded line of each stream
//   that reached the engine, once its response has ended (`H2Lines`,
//   http2_lines.mbt).

///|
/// The settings smock advertises on every HTTP/2 connection of a process
/// with the settings `settings`: RFC 9113's defaults for the header table
/// (4,096 octets), the initial window (65,535 octets), the frame size
/// (16,384 octets) and extended CONNECT (off), with at most
/// `--http2-max-concurrent-streams` concurrent streams, and a header list
/// of at most `header_list_bound`. The header table is the one smock decodes
/// requests with; the one it encodes responses with stays at 4,096 octets
/// too, whatever the client allows (`FrameReader::cap_header_table`).
///
/// The `Conn` holds the client to these from the first stream, before the
/// client acknowledges them: moonhttp applies the limits that protect this
/// side as soon as it sends them.
fn h2_settings(settings : @settings.ServeSettings) -> @http2.Settings {
  @http2.Settings::new(
    header_table_size=4096,
    max_concurrent_streams=Some(settings.http2_max_concurrent_streams),
    initial_window_size=65535,
    max_frame_size~,
    max_header_list_size=Some(header_list_bound(settings.header_size_limit)),
    enable_connect_protocol=false,
  )
}

///|
/// moonhttp's bound on a header list, for the header size limit `limit`:
/// twice it, at most 2^31-1 octets. smock advertises it as
/// SETTINGS_MAX_HEADER_LIST_SIZE, and the `Conn` enforces it: a decoded
/// list past it, counted as RFC 7541, section 4.1, counts it, gets
/// RST_STREAM ENHANCE_YOUR_CALM, and a header block past it as received
/// ends the connection with GOAWAY ENHANCE_YOUR_CALM.
fn header_list_bound(limit : Int32) -> Int32 {
  if limit >= 0x4000_0000 {
    0x7FFF_FFFF
  } else {
    limit * 2
  }
}

///|
/// Serves one HTTP/2 connection, `stream`, whose client has sent the octets
/// `read` so far, and returns whether `stream` can still be written to: not
/// after a write timed out, nor when its task was cancelled before it
/// began, which serves nothing. `connection` holds what starts its drain
/// while it is served (`H2Connection::start_drain`), and the drain starts
/// at once when smock already drains. On the plain port, `read` starts with
/// the connection preface, which told the connection apart from HTTP/1.1;
/// on the TLS port, where ALPN did, it is empty, and the `Conn` checks the
/// preface as it comes (a wrong one gets GOAWAY PROTOCOL_ERROR). There, as
/// on the plain port, the rest of the preface has the read timeout from its
/// first octet (`H2Connection::expire`).
///
/// One task reads, a frame at a time, hands each frame to the connection's
/// `Conn`, and handles the events it produced, in order; before it reads
/// again, it writes what the `Conn` queued. A stream's request reaches the
/// engine when the client ends the stream, or a CONNECT's when its HEADERS
/// arrive, and its response is queued while that event is handled, unless
/// it waits: a response with a delay is queued by a task of its own, once
/// the delay is over, a body larger than the client's windows goes out from
/// a task of its own as the client widens them, and so do the events of a
/// stream of Server-Sent Events, each after its delay, so that the other
/// streams are answered meanwhile. A stream the client resets before it
/// ends never reaches the engine, nor does one whose header list is over
/// the header limits, which gets 431 instead, or whose request HTTP/1.1's
/// rules refuse, which gets 400, or whose body is over `--body-limit`,
/// which gets 413, nor a gRPC call that gRPC's rules refuse, which gets
/// their answer as soon as what they refuse arrives (grpc_checks.mbt).
///
/// In the mockoon log format, each stream whose request reached the engine
/// gets its Transaction recorded line once its response has ended, written
/// by the task that ran it, and those still to write when the connection
/// ends once every task of the connection has (`H2Lines`). A stream that
/// never reached the engine gets none.
async fn[S : @io.Reader + @io.Writer + ReadOutput] MockPorts::serve_http2(
  self : MockPorts,
  stream : S,
  connection : Connection,
  read : Bytes,
) -> Bool {
  // A drain does not close it as an idle connection: it drains itself,
  // from when its loop starts.
  connection.idle = false
  // The drain or a cut can cancel this task just as the TLS handshake or
  // the preface check ends, and with_timeout_opt and with_task_group still
  // return normally once their work is done. A task group entered by a
  // cancelled task is cancelled before its body runs, and `add_defer`
  // below aborts the process on such a group. With no wait between this
  // check and the body, a cancel after it finds the group running.
  if @async.is_being_cancelled() {
    return false
  }
  let mut writable = true
  @async.with_task_group(group => {
    let watchdog = Watchdog::new(
      group,
      write_timeout=self.settings.write_timeout_ms,
    )
    // A write that timed out ends the group.
    defer {
      writable = !watchdog.write_timed_out
    }
    let out : WatchedStream[S] = { stream, watchdog, }
    let now = @async.now()
    let idle_timeout = self.settings.idle_timeout_ms.to_int64()
    let conn = @http2.Conn::new(Server, settings=h2_settings(self.settings))
    let h2 : H2Connection = {
      ports: self,
      conn,
      reader: FrameReader::new(read),
      writer: H2Writer::new(conn),
      requests: Map([]),
      decoded: DecodedFields::new(),
      streams: StreamRecord::new(),
      no_work_frames: NoWorkFrames::new(),
      settings_acked: false,
      refused: 0,
      refusal: Status(0),
      continuing: 0,
      connect: 0,
      call_begun: 0,
      first_message: 0,
      waiting: Map([]),
      past_deadline: Map([]),
      deadline_ended: [],
      blocked: Map([]),
      watched: 0,
      claimed: 0,
      window_deadline: forever,
      initial_window: 65535,
      group,
      watchdog,
      idle_timeout,
      read_timeout: self.settings.read_timeout_ms.to_int64(),
      max_concurrent_streams: self.settings.http2_max_concurrent_streams,
      header_size_limit: self.settings.header_size_limit,
      header_count_limit: self.settings.header_count_limit,
      body_limit: self.settings.body_limit,
      now,
      read_at: now,
      idle_deadline: now + idle_timeout,
      preface_deadline: forever,
      header_at: now,
      header_stream: 0,
      became_idle: false,
      reading: false,
      closing: false,
      close_at: forever,
      failed: false,
      drain: Off,
      final_at: forever,
      last_read: Stopwatch::start(),
      lines: match self.mockoon {
        Some(lines) => Some(H2Lines::new(lines))
        None => None
      },
    }
    // In the mockoon log format, the lines still to write once every task of
    // the connection has ended: those of streams whose tasks the end of the
    // connection cut short, as the drain or a write that timed out does.
    // `write_rest` raises nothing, as a line that cannot be written is
    // dropped, so the group still ends with the error or the cancellation
    // that ended it: an error that a group's defer raises would take that
    // error's place.
    if h2.lines is Some(lines) {
      group.add_defer(() => @async.protect_from_cancel(() => lines.write_rest()))
    }
    watchdog.expired = Some(now => h2.expire(now, out))
    // The watchdog holds this closure, which holds the connection, which
    // holds the watchdog: a cycle that reference counting never frees, so
    // the connection, its `Conn` and its byte stream, TLS buffers included,
    // would outlive it. Unset when the loop's task ends, which ends the
    // group's other tasks, the watchdog's sleeper among them, so that
    // nothing calls it after.
    defer {
      watchdog.expired = None
    }
    watchdog.read_by(h2.idle_deadline, now)
    // Unset before the loop's task ends, so never once the task group can
    // take no more tasks.
    connection.drain = Some(() => h2.start_drain(out))
    defer {
      connection.drain = None
    }
    if self.lifecycle.is_draining() {
      h2.start_drain(out)
    }
    h2.serve(stream, out)
  })
  writable
}

///|
/// What the loop of an HTTP/2 connection keeps between its waits.
priv struct H2Connection {
  ports : MockPorts
  conn : @http2.Conn
  reader : FrameReader
  /// Every write to the client goes through it.
  writer : H2Writer
  /// The requests in progress, by stream: begun, and neither ended nor
  /// reset by the client.
  requests : Map[Int32, H2Request]
  /// The fields of the connection's requests, decoded.
  decoded : DecodedFields
  /// The client's streams: the highest ID seen, the streams open, and the
  /// streams this side reset.
  streams : StreamRecord
  /// The frames that do no work the client has sent lately.
  no_work_frames : NoWorkFrames
  /// Whether the client has acknowledged smock's SETTINGS, and so knows
  /// the concurrent-streams limit.
  mut settings_acked : Bool
  /// The stream whose request smock refuses with `refusal` for the frame
  /// being handled, or 0: 400 for a request HTTP/1.1's rules refuse, 413
  /// for a body over `--body-limit`, 431 for a header list over
  /// `--header-size-limit` or with more fields than `--header-count-limit`,
  /// and a gRPC status for a gRPC call smock refuses. It gets that answer
  /// once it is known whether that frame ended the stream: on its `End`
  /// event, or else once the frame's events are all taken. One frame brings
  /// at most one such stream. Both are set together (`will_refuse`,
  /// `will_refuse_call`).
  mut refused : Int32
  /// The answer `refused` gets.
  mut refusal : Refusal
  /// The stream whose request, begun by the frame being handled, asks for
  /// `100 Continue`, or 0. It gets it once the frame's events are all taken,
  /// unless that frame ended the stream, since then no body is to come.
  mut continuing : Int32
  /// The stream whose CONNECT, begun by the frame being handled, goes to
  /// the engine once that frame's events are all taken, or 0: a CONNECT
  /// does not wait for its stream to end. When the frame also ends the
  /// stream, its `End` answers it, and when it resets the stream, it never
  /// reaches the engine.
  mut connect : Int32
  /// The stream whose gRPC call, begun by the frame being handled, is looked
  /// up once that frame's events are all taken, or 0: a call that cannot
  /// reach a gRPC Stub is answered then, without waiting for its message
  /// (`answer_from_headers`). When the frame also ends the stream, its `End`
  /// answers the call, and when it resets the stream, the call is dropped.
  mut call_begun : Int32
  /// The stream whose call to a built-in reflection service, its first
  /// message made whole by the frame being handled, is answered once that
  /// frame's events are all taken, or 0: then the client still sends
  /// (`answer_first_message`). When the frame also ends the stream, its
  /// `End` answers the call instead, with no RST_STREAM after it.
  mut first_message : Int32
  /// The tasks of the streams whose response waits, by stream: from the end
  /// of the request until the response is queued in full, its body or its
  /// last event included, or the stream is reset. A task then lives on only
  /// to write what it queued, so each task is that of a stream in progress,
  /// and the streams waiting are never more than the concurrent streams the
  /// connection allows.
  waiting : Map[Int32, @async.Task[Unit]]
  /// The gRPC calls among them whose delay runs past their deadline, by
  /// stream, until their tasks end: a client reset of one that arrives in
  /// the last `deadline_tolerance_ms` before its deadline ends it as
  /// DEADLINE_EXCEEDED (`reset_near_deadline`).
  past_deadline : Map[Int32, PastDeadline]
  /// The gRPC calls smock ended at their deadlines with DEADLINE_EXCEEDED,
  /// by stream, oldest first, until the client's reset of each arrives: at
  /// most `max_concurrent_streams` of them (`ended_at_deadline`). The first
  /// reset of each does not count among the frames that do no work
  /// (`deadline_reset`).
  deadline_ended : Array[Int32]
  /// The slow writes waiting for the client to widen a window, by stream,
  /// in the order they began to wait, which a `Map` keeps: from when what
  /// the windows allow of a body is queued and more is left
  /// (`begin_wait`), until the stream's task takes what it is woken for.
  blocked : Map[Int32, WindowWait]
  /// How many of the waits in `blocked` the write timeout watches
  /// (`WindowWait::watched`): while none, no write timeout of a wait for
  /// window runs.
  mut watched : Int32
  /// The octets of the connection window that the slow writes woken from
  /// `blocked` are still to send: set aside when each is woken, until its
  /// task has sent them, so that no other stream takes them meanwhile.
  mut claimed : Int32
  /// While a slow write waits for the client to widen the connection
  /// window, when the write timeout closes the connection; `forever` while
  /// none waits for it (`watch_windows`).
  mut window_deadline : Int64
  /// The initial window of the client's streams, as its SETTINGS last set
  /// it: 65,535 octets until they set it.
  mut initial_window : Int32
  /// The task group the connection is served in, where the tasks of
  /// waiting streams run. They end with the connection.
  group : @async.TaskGroup[Unit]
  /// The timeouts of the connection's waits on its client, and its
  /// deadlines (`expire`).
  watchdog : Watchdog
  idle_timeout : Int64
  read_timeout : Int64
  /// The limits of the connection's streams: `--http2-max-concurrent-streams`,
  /// and those each request is held to, `--header-size-limit`,
  /// `--header-count-limit` and `--body-limit`.
  max_concurrent_streams : Int32
  header_size_limit : Int32
  header_count_limit : Int32
  body_limit : Int32
  /// The time, as `@async.now()` gives it, read again after each wait of
  /// the reader: for reading or for writing.
  mut now : Int64
  /// When the last read returned, or the reader last had the output written
  /// down to the output bound (`H2Writer::write_down_to`): when the frames
  /// it hands from then on arrived.
  mut read_at : Int64
  /// While the connection is idle, when it times out: from when it opens,
  /// and from when what was queued is written after the last stream in
  /// progress ends. `forever` from when a stream begins.
  mut idle_deadline : Int64
  /// While part of the client's connection preface has come and the rest
  /// has not, as on the TLS port it can, when the read timeout ends the
  /// connection: the read timeout after the read that brought its first
  /// octets. `forever` before them, and once the preface is whole.
  mut preface_deadline : Int64
  /// When the last field block began: the read that brought its HEADERS.
  mut header_at : Int64
  /// The stream of the last field block.
  mut header_stream : Int32
  /// Whether the last stream in progress has ended since the connection
  /// last read, so that the idle timeout starts again once what was queued
  /// is written.
  mut became_idle : Bool
  /// Whether the reader waits for more from the client.
  mut reading : Bool
  /// Whether smock has queued a GOAWAY with NO_ERROR, and closes the
  /// connection (`close_after_goaway`).
  mut closing : Bool
  /// Once the GOAWAY that ends the connection is written, that one or an
  /// error's (`failed`), when the connection closes if the client has not
  /// closed it first; `forever` before (`write_goaway`).
  mut close_at : Int64
  /// Whether an error or a defence ends the connection, its GOAWAY queued:
  /// `judge` or `hand` refused a frame, one was too large, or the client
  /// asked to renegotiate TLS 1.2 (`read_more`). `fail` sets it, then waits
  /// until that GOAWAY is written, which another task's write can hold up,
  /// and closes the connection as after one with NO_ERROR.
  /// Nothing is sent after that GOAWAY, neither by the drain (`start_drain`)
  /// nor at a deadline (`expire`). It is not `closing`: the loop's own task
  /// writes that GOAWAY, and only then reads on.
  mut failed : Bool
  /// Where the connection's drain stands (`start_drain`).
  mut drain : H2Drain
  /// Once the first GOAWAY of the drain is written, when smock sends the
  /// final one if the client has not acknowledged the PING after it by
  /// then; `forever` before, and once the final one is queued.
  mut final_at : Int64
  /// Started at the last read.
  mut last_read : Stopwatch
  /// The Transaction recorded lines still to write, in the mockoon log
  /// format only.
  lines : H2Lines?
}

///|
/// Splits what the connection reads into the preface and whole frames,
/// hands each to the `Conn` and handles its events, until the connection
/// ends. A frame larger than smock advertises, one that `judge` refuses, or
/// a connection error the `Conn` raises ends it with GOAWAY (`fail`), and so
/// does a client that asks to renegotiate TLS 1.2 (`read_more`). Before
/// each frame, the output queued and not yet written is held to the output
/// bound (`H2Writer::passes_bound`, `write_down_to`).
async fn[S : @io.Reader + @io.Writer + ReadOutput] H2Connection::serve(
  self : H2Connection,
  stream : S,
  out : WatchedStream[S],
) -> Unit {
  for ;; {
    // What the frames before queued is written first, past the output
    // bound. The frames handed after such a wait arrive when it ends.
    if self.writer.passes_bound(out) {
      self.writer.write_down_to(out, output_bound)
      self.now = @async.now()
      self.read_at = self.now
    }
    // After the GOAWAY of a close Fault, queued while a frame was handled
    // or by a stream's task while the reader waited, the frames already
    // read go no further.
    if self.closing {
      let _ = self.read_more(stream, out)
      return
    }
    let octets = match self.reader.next() {
      Preface(preface) => {
        // The idle timeout runs again from the read that made the preface
        // whole, as on the plain port, where the loop starts after it.
        self.preface_deadline = forever
        self.idle_deadline = self.read_at + self.idle_timeout
        self.watchdog.read_by(self.idle_deadline, self.now)
        preface
      }
      Frame(head, frame) => {
        if !self.judge(head, frame) {
          // The judge has queued its GOAWAY.
          self.fail(stream, out)
          return
        }
        frame
      }
      TooLarge => {
        self.conn.goaway(code=@http2.error_frame_size_error) catch {
          _ => ()
        }
        self.fail(stream, out)
        return
      }
      NeedMore => {
        // The first octets of a preface that is not whole: the rest has
        // the read timeout from them.
        if self.preface_deadline == forever && self.reader.preface_begun() {
          self.preface_deadline = self.read_at + self.read_timeout
          self.watchdog.read_by(self.preface_deadline, self.now)
        }
        if !self.read_more(stream, out) {
          return
        }
        continue
      }
    }
    if !self.hand(octets, out) {
      // Its GOAWAY is queued: the `Conn`'s, for a connection error, or that
      // of the defence against Rapid Reset.
      self.fail(stream, out)
      return
    }
  }
}

///|
/// Ends the connection for an error or a defence, whose GOAWAY is queued:
/// the streams in progress end with it (`stop_streams`), then that GOAWAY is
/// written to `out` (`write_goaway`), after which no frame goes out. Once it
/// is written, smock reads and discards what the client still sends from
/// `stream` (`discard`), until the client closes the connection, or for
/// `closing_ms` at most, as after a GOAWAY with NO_ERROR.
///
/// The streams end before the wait for the writer. A GOAWAY that smock
/// queues itself leaves the `Conn` able to send, so a task that is writing
/// part of its body, or one that waits to write, would otherwise go on
/// after it.
///
/// The discarding begins only after that wait. It ends at once when the
/// client has already ended its sending side, and the connection with it,
/// so a GOAWAY that still waited for another task's write would be lost.
async fn[S : @io.Reader + @io.Writer + ReadOutput] H2Connection::fail(
  self : H2Connection,
  stream : S,
  out : WatchedStream[S],
) -> Unit {
  self.failed = true
  self.stop_streams()
  self.write_goaway(out)
  self.discard(stream, out)
}

///|
/// Judges `frame`, a whole frame from the client whose header is `head`,
/// against the stream state the frames before it left, before the `Conn`
/// sees it, and returns whether it goes to the `Conn`. When it does not,
/// the judge has queued a GOAWAY, and the connection ends:
///
/// - HEADERS on a client stream ID already used, whose stream is neither
///   open nor reset by this side, get `PROTOCOL_ERROR` (RFC 9113, section
///   5.1.1); the `Conn` enforces the rest of RFC 9113's rules.
/// - A frame that does no work, past `no_work_bound` of them in one second,
///   gets `ENHANCE_YOUR_CALM`, and the connection's one log line
///   (`H2Connection::calm`).
///
/// HEADERS that begin a field block start the read timeout of its stream's
/// request: its first frame.
fn H2Connection::judge(
  self : H2Connection,
  head : @http2.FrameHeader,
  frame : BytesView,
) -> Bool {
  if head.ftype == @http2.frame_headers && !self.streams.in_block {
    self.header_at = self.read_at
    self.header_stream = head.stream_id
    self.watchdog.read_by(self.read_at + self.read_timeout, self.now)
  }
  if self.no_work(head, frame) is Some(kind) &&
    self.no_work_frames.count(self.read_at) {
    self.calm("frames that do no work", frame=kind)
    return false
  }
  if !self.streams.see(head) {
    self.conn.goaway(code=@http2.error_protocol_error) catch {
      _ => ()
    }
    return false
  }
  true
}

///|
/// Ends the wait of `stream`, reset while its response waits in a task, if
/// it does: the task is cancelled at once, and commits the stream's Journal
/// entry as it ends. Every reset of a waiting stream ends its wait here,
/// whether it waits for its delay, for a window or for its next event, and
/// so does every GOAWAY that ends the connection (`stop_streams`). A task
/// that is writing part of its body is not cut off in the middle of a
/// frame: it ends once that write is done, when it finds its stream no
/// longer waiting (`trickle`). In the mockoon log format, the line of a
/// stream whose task is cancelled is left to the next task that writes what
/// the connection queued, or to the end of the connection (`H2Lines::cut`);
/// one that ends itself writes its own.
fn H2Connection::stop_waiting(self : H2Connection, stream : Int32) -> Unit {
  if self.waiting.get(stream) is Some(task) {
    self.waiting.remove(stream)
    if !self.writer.writes_for(stream) {
      task.cancel()
      // The cancelled task writes no line: the next writer does.
      if self.lines is Some(lines) {
        lines.cut(stream)
      }
    }
    self.unblock(stream)
    self.end_stream()
  }
}

///|
/// Ends the wait of every stream whose response waits in a task
/// (`stop_waiting`), since a GOAWAY ends the connection and no frame may
/// follow it: that of an error or a defence (`fail`), of a field block still
/// open at the read timeout (`expire`), or of a close Fault
/// (`close_by_fault`), whose own stream is `but`: its task, if it has one,
/// carries out the Fault, and ends itself.
fn H2Connection::stop_streams(self : H2Connection, but~ : Int32 = 0) -> Unit {
  // A copy, since each stream that stops leaves `waiting`.
  let streams = []
  for stream, _ in self.waiting {
    if stream != but {
      streams.push(stream)
    }
  }
  for stream in streams {
    self.stop_waiting(stream)
  }
}

///|
/// For the task of `stream`, before it queues more of its response: has
/// what was queued before written to `out`, and waits until it is, writing
/// it itself unless another task is writing (`H2Writer::write_down_to`).
/// So a stream's task queues no more DATA until what it queued is written,
/// and never adds to output that has not gone out. Returns false once the
/// stream no longer waits, reset or ended with its connection while the
/// task waited or wrote: the task then ends, and writes nothing more.
async fn[S : @io.Writer + ReadOutput] H2Connection::output_written(
  self : H2Connection,
  stream : Int32,
  out : WatchedStream[S],
) -> Bool {
  self.writer.take()
  self.writer.write_down_to(out, 0, stream~)
  self.waiting.contains(stream)
}

///|
/// A stream is no longer in progress. Once none is, the idle timeout runs
/// again, from when what was queued is written.
fn H2Connection::end_stream(self : H2Connection) -> Unit {
  if self.requests.is_empty() && self.waiting.is_empty() {
    self.became_idle = true
  }
}

///|
/// Whether no stream is in progress: no request arriving, no response
/// waiting, and none being written.
fn H2Connection::idle(self : H2Connection) -> Bool {
  self.requests.is_empty() && self.waiting.is_empty() && !self.writer.busy
}

///|
/// Writes what the `Conn` queued, and in the mockoon log format the lines
/// of the streams whose responses have ended (`write_output`), then reads
/// more from `stream`, and returns whether the connection goes on: not once
/// the client has closed it, nor after a GOAWAY with NO_ERROR, once what
/// the client sends after it has been read and discarded (`discard`). It
/// also goes on after a read that has only left output (`ReadOutputLeft`),
/// such as the answer to a TLS 1.3 key update: called again, this writes it.
/// Such a read brings nothing, so it moves none of the timeouts. After
/// the final GOAWAY of a drain, that close begins as soon as no stream is
/// in progress. After the GOAWAY of an error or a defence, `fail` discards
/// it instead, and this is not called again. The read has no deadline of
/// its own: the connection's watchdog keeps them all (`expire`).
///
/// A client that asks to renegotiate TLS 1.2 (`RenegotiationAsked`) makes a
/// connection error of it: GOAWAY PROTOCOL_ERROR ends the connection (RFC
/// 9113, section 9.2.1), as any other does (`fail`). When a GOAWAY with
/// NO_ERROR was queued while the read waited, that one is the last, and the
/// connection closes once it is written, as in `discard`.
async fn[S : @io.Reader + @io.Writer + ReadOutput] H2Connection::read_more(
  self : H2Connection,
  stream : S,
  out : WatchedStream[S],
) -> Bool {
  if self.write_output(out) {
    self.now = @async.now()
  }
  let idle = self.idle()
  if idle && self.drain is Told {
    self.close_after_goaway(out)
  }
  if self.closing {
    self.discard(stream, out)
    return false
  }
  self.watch_windows(self.now)
  if idle && self.became_idle {
    self.idle_deadline = self.now + self.idle_timeout
    self.watchdog.read_by(self.idle_deadline, self.now)
    self.became_idle = false
  }
  self.reading = true
  let n = self.reader.read(stream) catch {
    RenegotiationAsked => {
      self.reading = false
      if self.closing {
        self.writer.write_last(out)
      } else {
        self.conn.goaway(code=@http2.error_protocol_error) catch {
          _ => ()
        }
        self.fail(stream, out)
      }
      return false
    }
    ReadOutputLeft => {
      self.reading = false
      self.now = @async.now()
      return true
    }
    err => raise err
  }
  self.reading = false
  guard n > 0 else { return false }
  self.last_read = Stopwatch::start()
  self.now = @async.now()
  self.read_at = self.now
  if self.closing {
    self.discard(stream, out)
    return false
  }
  true
}

///|
/// How long smock reads and discards what a client sends after the GOAWAY
/// that ends its connection, whatever its code, at most, before it closes
/// the connection, in milliseconds: from when that GOAWAY is written
/// (`write_goaway`).
let closing_ms : Int64 = 1000

///|
/// Reads and discards what the client sends after the GOAWAY that ends the
/// connection, one with NO_ERROR (`close_after_goaway`) or that of an error
/// or a defence (`fail`), until the client closes the connection; the
/// watchdog closes it first, `closing_ms` after the GOAWAY is written
/// (`expire`). Nothing of it is split into frames, so none is answered,
/// counted or logged, and all of it goes through the reader's one buffer.
///
/// A client that asks to renegotiate TLS 1.2 meanwhile
/// (`RenegotiationAsked`) makes a connection error of it, after which the
/// connection must close (RFC 9113, sections 5.4.1 and 9.2.1). smock sends
/// no second GOAWAY: it closes the connection at once, or, while the GOAWAY
/// still waits for another task's write, once it is written.
///
/// The output that these reads leave, such as the answer to a TLS 1.3 key
/// update, goes out and is held to the output bound as in `serve`: it is no
/// frame, so it may follow the GOAWAY, as TLS's close_notify does.
///
/// Closing a socket with unread input makes the kernel send a reset, which
/// can discard the GOAWAY before the client reads it. moonbitlang/async
/// offers no half-close, so smock does not shut down its sending side first.
/// A client that still sends once `closing_ms` is over gets that reset.
async fn[S : @io.Reader + @io.Writer + ReadOutput] H2Connection::discard(
  self : H2Connection,
  stream : S,
  out : WatchedStream[S],
) -> Unit {
  for ;; {
    self.reader.drop_held()
    if ReadOutput::read_output(out.stream) > 0L {
      let _ = self.writer.write(out)
      self.writer.write_down_to(out, output_bound)
    }
    let n = self.reader.read(stream) catch {
      RenegotiationAsked => {
        self.writer.write_last(out)
        return
      }
      ReadOutputLeft => continue
      err => raise err
    }
    guard n > 0 else { return }
  }
}

///|
/// Called by the connection's watchdog at `now`, when the earliest deadline
/// it was given has come, or one before it that no longer counts; returns
/// the next, or one that has passed to end the connection. What it queues,
/// RST_STREAM frames or a GOAWAY, is written to `out` by a task that writes
/// it, and in the mockoon log format the lines of the streams whose
/// responses it ended, then ends, so that the watchdog never waits on the
/// client itself. While smock closes the connection after a GOAWAY, one with
/// NO_ERROR (`closing`) or that of an error or a defence (`failed`), the time
/// it closes is the only deadline, since no frame may follow that GOAWAY.
/// There is none until the GOAWAY is written: the write timeout bounds the
/// writes that are left, that GOAWAY's among them. When the client has not
/// taken by then what a read left meanwhile (`discard`), the connection
/// closes as after a write that timed out.
///
/// - The read timeout of each stream runs from the read that brought the
///   first frame of its request to its end. Past it, smock resets the
///   stream with CANCEL, and the other streams go on. A field block still
///   open at its stream's deadline holds the whole connection: the
///   connection gets GOAWAY with NO_ERROR and closes instead, and its
///   streams in progress end with it (`stop_streams`).
/// - The idle timeout runs while no stream is in progress; frames that
///   open no stream, such as PING, SETTINGS and WINDOW_UPDATE, do not
///   restart it, and a field block that has begun holds it off. Past it,
///   the connection gets GOAWAY with NO_ERROR and closes.
/// - The read timeout of the preface runs from the read that brought its
///   first octets, while the rest is still to come, as it can on the TLS
///   port, and holds off the idle timeout, which runs again once the
///   preface is whole. Past it, the connection gets GOAWAY with NO_ERROR
///   and closes.
/// - The write timeout of the slow writes runs while they wait for the
///   client to widen a window (`watch_windows`). Past it for the
///   connection window, the connection closes with no GOAWAY, as for a
///   write that timed out. Past it for a stream's own window while the
///   connection window is open, smock resets that stream with CANCEL, and
///   the other streams go on; while the connection window is at zero too,
///   the stream's verdict waits for the connection's deadline.
/// - While smock drains, the final GOAWAY goes out a second after the first
///   at the latest, when the client has not acknowledged the PING after
///   the first by then (`start_drain`).
///
/// None is logged.
fn[S : @io.Writer + ReadOutput] H2Connection::expire(
  self : H2Connection,
  now : Int64,
  out : WatchedStream[S],
) -> Int64 {
  if self.closing || self.failed {
    if self.close_at <= now && self.writer.busy {
      self.watchdog.time_out_writing(now)
    }
    return self.close_at
  }
  self.watch_windows(now)
  if self.window_deadline <= now {
    self.watchdog.time_out_writing(now)
    return forever
  }
  if self.idle_until() <= now ||
    self.block_deadline() <= now ||
    self.preface_deadline <= now {
    self.stop_streams()
    self.go_away(out)
    return forever
  }
  let told = self.final_at <= now
  if told {
    self.final_goaway()
    if self.idle() {
      self.close_after_goaway(out)
      return forever
    }
  }
  let late = []
  for stream, request in self.requests {
    if request.deadline <= now {
      late.push(stream)
    }
  }
  // While the connection window is at zero too, the connection's deadline
  // decides first.
  let open = self.conn.window(0) > 0
  for stream, wait in self.blocked {
    if wait.deadline <= now {
      if open {
        late.push(stream)
      } else {
        wait.deadline = self.window_deadline
      }
    }
  }
  for stream in late {
    self.reset(stream, @http2.error_cancel)
  }
  if late.length() > 0 || told {
    self.group.spawn_bg(no_wait=true, () => {
      let _ = self.writer.write(out)
      self.answered(out)
      self.write_ended()
    })
  }
  self.next_deadline()
}

///|
/// The earliest deadline of the connection: the idle deadline, that of
/// each request in progress, that of a field block still open, that of a
/// preface that is not whole, those of the slow writes that wait for
/// window, and that of the drain's final GOAWAY.
fn H2Connection::next_deadline(self : H2Connection) -> Int64 {
  let mut next = self.idle_until()
  for _, request in self.requests {
    if request.deadline < next {
      next = request.deadline
    }
  }
  let block = self.block_deadline()
  if block < next {
    next = block
  }
  if self.preface_deadline < next {
    next = self.preface_deadline
  }
  if self.window_deadline < next {
    next = self.window_deadline
  }
  for _, wait in self.blocked {
    if wait.deadline < next {
      next = wait.deadline
    }
  }
  if self.final_at < next {
    next = self.final_at
  }
  next
}

///|
/// When the idle timeout ends the connection: its idle deadline, unless a
/// field block or the preface has begun and is not whole, which holds it
/// off, as the first byte of a request does over HTTP/1.1; `forever` then.
fn H2Connection::idle_until(self : H2Connection) -> Int64 {
  if self.streams.in_block || self.preface_deadline < forever {
    forever
  } else {
    self.idle_deadline
  }
}

///|
/// While a field block is open, the deadline of its stream's request: that
/// of the request in progress for trailers, else the read timeout after
/// the read that brought its HEADERS; `forever` while none is.
fn H2Connection::block_deadline(self : H2Connection) -> Int64 {
  guard self.streams.in_block else { return forever }
  match self.requests.get(self.header_stream) {
    Some(request) => request.deadline
    None => self.header_at + self.read_timeout
  }
}

///|
/// Queues a GOAWAY with NO_ERROR, naming the highest stream the client has
/// opened, then closes the connection once the client has read it
/// (`close_after_goaway`).
fn[S : @io.Writer + ReadOutput] H2Connection::go_away(
  self : H2Connection,
  out : WatchedStream[S],
) -> Unit {
  self.conn.goaway() catch {
    _ => ()
  }
  self.close_after_goaway(out)
}

///|
/// Closes the connection, after the GOAWAY with NO_ERROR the `Conn` has
/// queued, once the client has read it. A task writes it to `out`
/// (`write_goaway`); the loop's task reads and discards what the client
/// sends (`discard`), until the client closes the connection, or for
/// `closing_ms` at most after the GOAWAY is written. The GOAWAY of an error
/// or a defence closes the connection alike, from the loop's task (`fail`).
fn[S : @io.Writer + ReadOutput] H2Connection::close_after_goaway(
  self : H2Connection,
  out : WatchedStream[S],
) -> Unit {
  if self.closing {
    return
  }
  self.closing = true
  self.group.spawn_bg(no_wait=true, () => self.write_goaway(out))
}

///|
/// Writes to `out` the GOAWAY that ends the connection, which is queued,
/// once no other task is writing (`H2Writer::write_last`). The client then
/// has `closing_ms` to close the connection before the watchdog does
/// (`expire`). In the mockoon log format, it then writes the lines of the
/// streams whose responses the GOAWAY ended.
async fn[S : @io.Writer + ReadOutput] H2Connection::write_goaway(
  self : H2Connection,
  out : WatchedStream[S],
) -> Unit {
  self.writer.write_last(out)
  let now = @async.now()
  self.close_at = now + closing_ms
  self.watchdog.read_by(self.close_at, now)
  self.write_ended()
}

///|
/// Where the drain of an HTTP/2 connection stands.
priv enum H2Drain {
  /// smock does not drain, or the connection has not started to.
  Off
  /// The first GOAWAY and the PING after it (`drain_frames`) are queued or
  /// written: the final GOAWAY waits until the client acknowledges the
  /// PING, or until `final_at`.
  Warned
  /// The final GOAWAY is queued: the connection closes once no stream is
  /// in progress.
  Told
}

///|
/// The payload of the PING that follows the first GOAWAY of a drain, eight
/// octets.
let drain_ping : Bytes = b"draining"

///|
/// The first frames of a drain: GOAWAY with NO_ERROR, naming 2^31-1, the
/// highest stream ID there is, so that streams the client sent before it
/// read the GOAWAY are still served, then a PING (`drain_ping`), whose
/// acknowledgement tells that the client has read the GOAWAY. smock builds
/// the GOAWAY itself, since the `Conn`'s always names the highest stream
/// received.
let drain_frames : Bytes = @http2.Frame::GoAway(
    last_stream_id=0x7FFF_FFFF,
    error_code=@http2.error_no_error,
    debug=b"",
  ).encode() +
  @http2.Frame::Ping(payload=drain_ping, ack=false).encode()

///|
/// How long the drain waits, at most, for the client to acknowledge its
/// PING before it sends the final GOAWAY, in milliseconds: from when the
/// first GOAWAY and the PING are written.
let final_goaway_ms : Int64 = 1000

///|
/// Starts the drain of the connection, which writes to `out`, unless it has
/// started already, or the connection already closes after a GOAWAY.
/// smock calls it on SIGTERM, from outside the connection's task group,
/// and when a connection's loop starts while smock drains.
///
/// A task writes the first GOAWAY and its PING (`drain_frames`) as soon as
/// no other task writes: after the `Conn`'s SETTINGS, which must come first
/// (RFC 9113, section 3.4), and which the reader takes for its first write
/// before any other task of the connection runs. It writes neither when
/// another GOAWAY ends the connection by then, one with NO_ERROR (`closing`)
/// or that of an error or a defence (`failed`).
///
/// When the client acknowledges the PING, or a second after they are written
/// (`final_goaway_ms`), the final GOAWAY follows (`final_goaway`). Streams
/// up to the stream it names finish, and once none is in progress, the
/// connection closes, as after any GOAWAY with NO_ERROR
/// (`close_after_goaway`). So does a connection that had no stream in
/// progress when the drain started. Event streams go on until they end, or
/// until the drain timeout cuts the connection.
fn[S : @io.Writer + ReadOutput] H2Connection::start_drain(
  self : H2Connection,
  out : WatchedStream[S],
) -> Unit {
  guard self.drain is Off && !self.closing else { return }
  self.drain = Warned
  self.group.spawn_bg(no_wait=true, () => {
    self.writer.wait()
    // The connection began to close meanwhile, or failed, after a GOAWAY
    // that names a lower stream ID, which no later GOAWAY may raise (RFC
    // 9113, section 6.8).
    if self.closing || self.failed {
      return
    }
    // Its acknowledgement is one smock is owed, not a frame that does no
    // work.
    self.no_work_frames.pings_owed += 1
    self.writer.write_own(out, drain_frames)
    // The client may have acknowledged the PING while the writer went on
    // with what the `Conn` queued.
    if self.drain is Warned {
      let now = @async.now()
      self.final_at = now + final_goaway_ms
      self.watchdog.read_by(self.final_at, now)
    }
  })
}

///|
/// Queues the final GOAWAY of the drain, through the `Conn`, with NO_ERROR,
/// naming the highest stream ID received (RFC 9113, section 6.8). The
/// streams up to it finish, and the `Conn` ignores those above it, which
/// the client sends again on a new connection. The connection then closes
/// as soon as no stream is in progress (`read_more`, `answered`, `expire`).
/// It is never called once an error or a defence has ended the connection
/// (`failed`): the reader hands on no more frames then, and `expire` sends
/// nothing.
fn H2Connection::final_goaway(self : H2Connection) -> Unit {
  self.drain = Told
  self.final_at = forever
  self.conn.goaway() catch {
    _ => ()
  }
}

///|
/// Ends `stream` with RST_STREAM `code`, and records that smock reset it,
/// so that frames the client sent on it before it learnt of the reset are
/// ignored (RFC 9113, section 5.1). Every RST_STREAM smock sends goes
/// through here; moonhttp's own come as `Reset` events. A request still in
/// progress on the stream ends with it, and so does a response waiting in
/// the stream's task, unless `own_task` is true: the stream's own task
/// resets it, and ends itself.
fn H2Connection::reset(
  self : H2Connection,
  stream : Int32,
  code : Int32,
  own_task~ : Bool = false,
) -> Unit {
  self.conn.reset(stream, code~) catch {
    // The stream is not open, or the connection has failed: nothing is
    // sent.
    _ => return
  }
  self.streams.remember(stream)
  if self.requests.contains(stream) {
    self.requests.remove(stream)
    self.end_stream()
  } else if !own_task {
    self.stop_waiting(stream)
  }
}
