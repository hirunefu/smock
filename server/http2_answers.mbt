// How a request on an HTTP/2 stream is answered, once it has arrived: what
// the engine decided is queued on the stream in place, while the event that
// brought the request is handled, or from a task of the stream's own when
// something is to be waited for: a delay, the client's windows, or the
// events of a stream of Server-Sent Events.

///|
/// Answers the request that has arrived in full on `stream`, through the
/// steps every request to the Mocks takes. The engine decides the answer,
/// which is then sent (`answer`). A gRPC call is first looked up and its
/// framing checked by the gRPC layer (`answer_call`).
fn[S : @io.Writer + ReadOutput] H2Connection::respond(
  self : H2Connection,
  stream : Int32,
  request : H2Request,
  out : WatchedStream[S],
) -> Unit {
  if request.grpc is Some(state) {
    self.answer_call(stream, request, state, out)
    return
  }
  let outcome = self.ports.decide(
    request.to_engine(),
    authority?=request.authority,
    now=self.now,
  )
  self.answer(stream, request, outcome, out)
}

///|
/// Answers `stream`, whose request, `request`, an HTTP request or a gRPC
/// call, the engine decided `outcome` for. An answer with no delay is queued
/// at once, while the event is handled, with no task, and so is a connection
/// Fault with no delay (`send_answer`). One with a delay waits in a task of
/// the stream's own (`wait`), and what is left of a body larger than the
/// windows, or the events of a stream of Server-Sent Events, are sent from
/// one (`send_in_task`); each writes to `out`.
fn[S : @io.Writer + ReadOutput] H2Connection::answer(
  self : H2Connection,
  stream : Int32,
  request : H2Request,
  outcome : @engine.Outcome,
  out : WatchedStream[S],
) -> Unit {
  if outcome.plan.delay_ms > 0 {
    self.wait(stream, request, outcome, out)
    return
  }
  match self.send_answer(stream, request.meth, outcome, out, now=self.now) {
    Some(unsent) => self.send_in_task(stream, request, unsent, outcome, out)
    None => self.ended_in_place(request, outcome)
  }
}

///|
/// Sends on `stream`, at `now`, the answer the engine decided in `outcome`
/// to a request whose method was `meth`, or carries out the plan's reset or
/// close Fault in place of it. The kind of the plan's body says how: an HTTP
/// body (`queue`), a stream of Server-Sent Events (`open_events`) or a gRPC
/// reply (`queue_reply`), each with its partial Fault. Returns what is left
/// for the stream's task to send (`send_rest`), with the Journal entry still
/// to commit; when nothing is, the entry is committed.
///
/// It runs while the event is handled, when the stream has no task, or, with
/// `bounded`, in the stream's own task once a delay is over (`queue_body`).
fn[S : @io.Writer + ReadOutput] H2Connection::send_answer(
  self : H2Connection,
  stream : Int32,
  meth : String,
  outcome : @engine.Outcome,
  out : WatchedStream[S],
  now~ : Int64,
  bounded~ : Bool = false,
) -> Unsent? {
  let { plan, journal: entry, .. } = outcome
  let partial = match plan.fault {
    Some(Reset) => {
      self.reset_after(stream, entry)
      return None
    }
    Some(Close) => {
      self.close_by_fault(stream, entry, out)
      return None
    }
    Some(Partial) => true
    None => false
  }
  let date = self.ports.dates.at(now)
  match plan.body {
    Bytes(body) =>
      self.queue(stream, meth, plan, body, entry, date~, partial~, bounded~)
    Events(events) =>
      self.open_events(stream, meth, plan, events, entry, date~, partial~)
    Grpc(_) => self.queue_reply(stream, outcome, date~, partial~, bounded~)
  }
}

///|
/// Answers `stream`, whose request, `request`, an HTTP request or a gRPC
/// call, the engine decided `outcome` for with a delay, in a task of its
/// own: once the delay is over, the task sends the answer, or carries out
/// the plan's connection Fault (`send_answer`), and writes it to `out`,
/// while the connection's other streams are answered meanwhile. When a gRPC
/// call's deadline comes before the delay is over, the task sleeps until the
/// deadline instead, and then ends the call (`end_at_deadline`). From the
/// end of the sleep on, the deadline no longer counts: a reply whose HEADERS
/// are out finishes as planned.
///
/// The task ends with its stream, however the stream ends: when its
/// answer is queued and written, when a reset cancels it (`stop_waiting`),
/// from the client, from moonhttp for the client's frames or from smock
/// (`reset`), or when the connection ends. A body larger than the windows
/// keeps the task until it is queued in full (`trickle`), and a stream of
/// Server-Sent Events until its last event is (`send_events`). Until the
/// answer is queued, the Journal entry is committed when the task ends, as
/// for a client that goes away, and the request is counted then.
fn[S : @io.Writer + ReadOutput] H2Connection::wait(
  self : H2Connection,
  stream : Int32,
  request : H2Request,
  outcome : @engine.Outcome,
  out : WatchedStream[S],
) -> Unit {
  // The read that brought the request in full.
  let stopwatch = self.last_read
  // The task holds no more of the request, so that its body is let go.
  let meth = request.meth
  let deadline = match request.grpc {
    Some(state) => state.deadline
    None => forever
  }
  let delay = outcome.plan.delay_ms
  // Whether the delay would end after the deadline, which the `forever` of
  // an HTTP request, or of a call without one, never passes.
  let cut = delay.to_int64() > deadline - self.now
  let outcome = if cut {
    self.will_pass_deadline(stream, deadline, outcome)
  } else {
    outcome
  }
  self.will_wait(stream, request, outcome)
  let task = self.group.spawn(no_wait=true, () => {
    let ports = self.ports
    let mut entry = outcome.journal
    defer {
      if cut {
        self.past_deadline.remove(stream)
      }
      ports.commit(entry)
      ports.done(outcome, stopwatch)
    }
    @async.sleep(if cut { time_left(deadline) } else { delay })
    // What was queued before goes out first, so that the answer keeps
    // within the output bound. A reset meanwhile, once the deadline has
    // passed, ends the call as DEADLINE_EXCEEDED.
    let mut finished = self.output_written(stream, out)
    if finished {
      // From here on the answer ends the stream, and commits the entry.
      entry = None
      if cut {
        self.end_at_deadline(stream, outcome)
      } else if self.send_answer(
          stream,
          meth,
          outcome,
          out,
          now=@async.now(),
          bounded=true,
        )
        is Some(unsent) {
        finished = self.send_rest(stream, unsent, outcome.journal, out)
      }
    }
    self.end_task(stream, out, finished~)
  })
  self.waiting[stream] = task
}

///|
/// What is left to send of an answer once what can go out at once is
/// queued: the stream's task sends it (`H2Connection::send_rest`).
priv enum Unsent {
  /// The rest of a body, or of a gRPC reply's framed message, never empty,
  /// and what ends the stream after it.
  Body(BytesView, StreamEnd)
  /// The events of a stream of Server-Sent Events, whose HEADERS are queued:
  /// all of them, or with `partial`, as for a partial Fault, the first half,
  /// which RST_STREAM INTERNAL_ERROR follows.
  Events(ReadOnlyArray[@definitions.SseEvent], partial~ : Bool)
}

///|
/// What ends the stream of an answer after the last octet of its body.
priv enum StreamEnd {
  /// The DATA frame that carries that octet, as for an HTTP response.
  LastData
  /// The trailers of a gRPC reply.
  Trailers(Array[@header.Header])
  /// RST_STREAM INTERNAL_ERROR, as for the half that a partial Fault sends.
  Reset
}

///|
/// Sends `unsent`, what is left of the answer on `stream`, in a task of its
/// own, which writes to `out` (`send_rest`): the rest of a body larger than
/// the client's windows, a slow write, or the events of a stream of
/// Server-Sent Events. `outcome` is what the engine decided for the
/// request, `request`; it is counted when the task ends.
///
/// The task ends with its stream, as the task of a delay does (`wait`):
/// when all of it is queued and written, when a reset cancels it, or when
/// the connection ends.
fn[S : @io.Writer + ReadOutput] H2Connection::send_in_task(
  self : H2Connection,
  stream : Int32,
  request : H2Request,
  unsent : Unsent,
  outcome : @engine.Outcome,
  out : WatchedStream[S],
) -> Unit {
  // The read that brought the request in full.
  let stopwatch = self.last_read
  self.will_wait(stream, request, outcome)
  let task = self.group.spawn(no_wait=true, () => {
    defer self.ports.done(outcome, stopwatch)
    let finished = self.send_rest(stream, unsent, outcome.journal, out)
    self.end_task(stream, out, finished~)
  })
  self.waiting[stream] = task
}

///|
/// Sends `unsent`, what is left of the answer on `stream`, from the stream's
/// task, which writes to `out`, then ends the stream, and commits the
/// Journal entry `entry` just before what ends it (`trickle`,
/// `send_events`). Returns whether all of it was queued: not when a reset
/// of the stream, or the end of the connection, came first.
async fn[S : @io.Writer + ReadOutput] H2Connection::send_rest(
  self : H2Connection,
  stream : Int32,
  unsent : Unsent,
  entry : @engine.JournalEntry?,
  out : WatchedStream[S],
) -> Bool {
  match unsent {
    Body(rest, end) => {
      guard self.trickle(stream, rest, entry, out, end=end is LastData) else {
        return false
      }
      match end {
        LastData => ()
        Trailers(trailers) => self.end_with_trailers(stream, trailers)
        Reset => self.reset_after(stream, None)
      }
    }
    Events(events, partial~) => {
      guard self.send_events(stream, events, entry, out, partial~) else {
        return false
      }
      if partial {
        self.reset_after(stream, None)
      }
    }
  }
  true
}

///|
/// Ends the task of `stream`, which writes to `out`. When `finished` is
/// true, the task has queued the stream's response in full, and what it
/// queued is then written. When `finished` is false, a reset of the stream
/// or the end of the connection came first, and left nothing of the task's
/// to write. Either way the stream waits no more (`answered`), and in the
/// mockoon log format the task then writes the stream's line, once what it
/// queued is written (`H2Lines::write_waiting`).
async fn[S : @io.Writer + ReadOutput] H2Connection::end_task(
  self : H2Connection,
  stream : Int32,
  out : WatchedStream[S],
  finished~ : Bool,
) -> Unit {
  self.waiting.remove(stream)
  if finished {
    let _ = self.writer.write(out)
  }
  self.answered(out)
  // In the mockoon log format, the stream's line, once its last frames are
  // written, by another task if one was writing.
  if self.lines is Some(lines) {
    self.writer.wait()
    lines.write_waiting(stream)
  }
}

///|
/// A stream's task has queued its response and asked the writer to write
/// it to `out`: the stream is no longer in progress. When none is, and the
/// reader already waits on the client with no deadline, as it does while
/// only responses wait, the wait gets the idle timeout from now; once the
/// final GOAWAY of a drain is queued, the connection closes instead
/// (`close_after_goaway`).
fn[S : @io.Writer + ReadOutput] H2Connection::answered(
  self : H2Connection,
  out : WatchedStream[S],
) -> Unit {
  self.end_stream()
  let now = @async.now()
  self.watch_windows(now)
  guard !self.closing && self.became_idle && self.reading && self.idle() else {
    return
  }
  if self.drain is Told {
    self.close_after_goaway(out)
    return
  }
  self.became_idle = false
  self.idle_deadline = now + self.idle_timeout
  self.watchdog.read_by(self.idle_deadline, now)
}

///|
/// Queues on `stream` the response `plan` describes, whose body is `body`,
/// to a request whose method was `meth`, with `date` in its `date` field, and
/// commits the Journal entry `entry` just before the frame that ends the
/// stream. Its HEADERS go first, then its body as DATA, which ends the
/// stream (`queue_body`). A response to HEAD, and one that has no content,
/// such as a 2xx to a CONNECT, sends no DATA: its HEADERS end the stream
/// (`headers_only`). Returns what is left of a body that does not fit, with
/// the entry still to commit, and takes `bounded` as `queue_body` does.
///
/// With `partial`, for a partial Fault, the HEADERS carry the length of the
/// whole `body`, and the DATA half of it, rounded down, which does not end
/// the stream: RST_STREAM INTERNAL_ERROR ends it instead. One that has no
/// content to halve, such as a response to HEAD, sends its HEADERS without
/// ending the stream, then the reset.
fn H2Connection::queue(
  self : H2Connection,
  stream : Int32,
  meth : String,
  plan : @engine.ResponsePlan,
  body : BytesView,
  entry : @engine.JournalEntry?,
  date~ : String,
  partial~ : Bool,
  bounded~ : Bool,
) -> Unsent? {
  let connect = meth == "CONNECT"
  // HEAD gets the length of the body without the body, as on HTTP/1.1. A
  // 2xx to a CONNECT gets neither: smock opens no tunnel.
  let sent = if !has_content(plan.status, connect~) || meth == "HEAD" {
    body[0:0]
  } else if partial {
    body[0:body.length() / 2]
  } else {
    body
  }
  let fields = response_fields(
    plan.status,
    plan.headers,
    body.length(),
    date~,
    connect~,
  )
  if sent.length() == 0 {
    self.headers_only(stream, fields, entry, partial~)
    return None
  }
  let end : StreamEnd = if partial { Reset } else { LastData }
  self.queue_body(stream, fields, sent, end, entry, bounded~)
}

///|
/// Queues on `stream` the HEADERS `fields`, then `body` as DATA, then `end`,
/// what ends the stream, and commits the Journal entry `entry` just before
/// it: an HTTP response, or a gRPC reply, whose body is its framed message.
/// HEADERS that the `Conn` refuses get RST_STREAM INTERNAL_ERROR, the entry
/// committed just before (`reset_after`).
///
/// A body that does not fit the stream's windows gets as much of it as they
/// allow, and the rest is returned, with the entry still to commit: the
/// caller sends it in the stream's task as the windows widen (`send_rest`).
/// When the windows held the rest back, the stream waits for window from
/// then on (`begin_wait`). Otherwise it returns `None`.
///
/// It runs while the event is handled, when the stream has no task, or in
/// the stream's own task, which goes on once it returns: so a reset here
/// leaves the task be. In the task, `bounded` is true: the body queued now
/// is also no more than the output bound leaves for one DATA frame
/// (`H2Writer::frame_room`), and the task sends the rest as it is written.
fn H2Connection::queue_body(
  self : H2Connection,
  stream : Int32,
  fields : Array[@header.Header],
  body : BytesView,
  end : StreamEnd,
  entry : @engine.JournalEntry?,
  bounded~ : Bool = false,
) -> Unsent? {
  self.conn.headers(stream, fields) catch {
    _ => {
      self.reset_after(stream, entry)
      return None
    }
  }
  let window = self.room(stream)
  let mut room = window
  if bounded {
    let bound = self.writer.frame_room()
    if bound < room {
      room = bound
    }
  }
  if body.length() > room {
    if room > 0 {
      self.conn.data(stream, body[0:room]) catch {
        _ => return None
      }
    }
    // The windows, not the bound, held back the rest: the stream waits for
    // them from now.
    if room == window {
      self.begin_wait(stream, body.length() - room)
    }
    return Some(Body(body[room:], end))
  }
  // The body fits the windows, so the `Conn` takes it.
  match end {
    LastData => {
      self.ports.commit(entry)
      self.conn.data(stream, body, end=true) catch {
        _ => return None
      }
      self.streams.ended_by_smock(stream)
    }
    Trailers(trailers) => {
      self.conn.data(stream, body) catch {
        _ => return None
      }
      self.ports.commit(entry)
      self.end_with_trailers(stream, trailers)
    }
    Reset => {
      self.conn.data(stream, body) catch {
        _ => return None
      }
      self.reset_after(stream, entry)
    }
  }
  None
}

///|
/// Queues on `stream` the HEADERS `fields` of a response that sends no DATA,
/// and commits the Journal entry `entry`: the HEADERS end the stream, with
/// `entry` committed just before. With `partial`, as for a partial Fault,
/// they do not: RST_STREAM INTERNAL_ERROR ends the stream instead, at once,
/// with `entry` committed just before (`reset_after`). HEADERS the `Conn`
/// refuses get that reset too. It runs where the response is queued, so the
/// reset leaves the stream's task be.
fn H2Connection::headers_only(
  self : H2Connection,
  stream : Int32,
  fields : Array[@header.Header],
  entry : @engine.JournalEntry?,
  partial~ : Bool,
) -> Unit {
  if partial {
    // HEADERS the `Conn` refuses get the same reset.
    self.conn.headers(stream, fields) catch {
      _ => ()
    }
    self.reset_after(stream, entry)
    return
  }
  self.ports.commit(entry)
  self.conn.headers(stream, fields, end=true) catch {
    _ => {
      self.reset_after(stream, None)
      return
    }
  }
  self.streams.ended_by_smock(stream)
}

///|
/// Commits the Journal entry `entry`, if there is one, then ends `stream`
/// with RST_STREAM INTERNAL_ERROR: a reset Fault, the end of a partial one,
/// or a response the `Conn` refuses. It is called where the response is
/// queued, while the event is handled or in the stream's own task, so the
/// reset leaves the task be.
fn H2Connection::reset_after(
  self : H2Connection,
  stream : Int32,
  entry : @engine.JournalEntry?,
) -> Unit {
  self.ports.commit(entry)
  self.reset(stream, @http2.error_internal_error, own_task=true)
}
