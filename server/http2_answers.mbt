// How a request on an HTTP/2 stream is answered, once it has arrived: what
// the engine decided is queued on the stream in place, while the event that
// brought the request is handled, or from a task of the stream's own when
// something is to be waited for: a delay, the client's windows, or the
// events of a stream of Server-Sent Events.

///|
/// Answers the request that has arrived in full on `stream`, through the
/// steps every request to the Mocks takes. A response with no delay whose
/// body fits the windows is queued at once, while the event is handled,
/// with no task, and so is a connection Fault with no delay (`reset_after`,
/// `close_by_fault`, and `queue` for a partial one). One with a delay waits
/// in a task of its own (`wait`), and so do the rest of a body larger than
/// the windows (`write_slowly`) and the events of a stream of Server-Sent
/// Events, whose HEADERS are queued at once (`start_events`); each writes
/// to `out`. A gRPC call is answered by the gRPC layer (`answer_call`).
fn[S : @io.Writer + ReadOutput] H2Connection::respond(
  self : H2Connection,
  stream : Int32,
  request : H2Request,
  out : WatchedStream[S],
) -> Unit {
  if request.grpc {
    self.answer_call(stream, request, out)
    return
  }
  let ports = self.ports
  let incoming = request.to_engine()
  let outcome = ports.decide(
    incoming,
    authority?=request.authority,
    now=self.now,
  )
  let head = incoming.meth == "HEAD"
  let connect = incoming.meth == "CONNECT"
  if outcome.plan.delay_ms > 0 {
    self.wait(stream, request, outcome, head~, connect~, out)
    return
  }
  match outcome.plan.fault {
    Some(Reset) => {
      self.reset_after(stream, outcome.journal)
      self.ended_in_place(request, outcome)
      return
    }
    Some(Close) => {
      self.close_by_fault(stream, outcome.journal, out)
      self.ended_in_place(request, outcome)
      return
    }
    _ => ()
  }
  match outcome.plan.body {
    Events(events) => {
      self.start_events(stream, request, outcome, events, head~, connect~, out)
      return
    }
    Bytes(body) => {
      let rest = self.queue(
        stream,
        outcome.plan,
        body,
        outcome.journal,
        head~,
        connect~,
        now=self.now,
      )
      if rest.length() > 0 {
        self.write_slowly(stream, request, rest, outcome, out)
        return
      }
    }
    Grpc(_) => abort("an HTTP request gets no gRPC answer")
  }
  self.ended_in_place(request, outcome)
}

///|
/// Answers `stream`, whose request, `request`, the engine decided `outcome`
/// for, and was a HEAD when `head` is true, or a CONNECT when `connect` is
/// true, in a task of its own: once the plan's delay is over, the task
/// queues the response, or carries out the plan's connection Fault, and
/// writes it to `out`, while the connection's other streams are answered
/// meanwhile.
///
/// The task ends with its stream, however the stream ends: when its
/// response is queued and written, when a reset cancels it
/// (`stop_waiting`), from the client, from moonhttp for the client's
/// frames or from smock (`reset`), or when the connection ends. A body
/// larger than the windows keeps the task until it is queued in full
/// (`trickle`), and a stream of Server-Sent Events until its last event is
/// (`send_events`). Until the response is queued, the Journal entry is
/// committed when the task ends, as for a client that goes away, and the
/// request is counted then.
fn[S : @io.Writer + ReadOutput] H2Connection::wait(
  self : H2Connection,
  stream : Int32,
  request : H2Request,
  outcome : @engine.Outcome,
  head~ : Bool,
  connect~ : Bool,
  out : WatchedStream[S],
) -> Unit {
  // The read that brought the request in full.
  let stopwatch = self.last_read
  self.will_wait(stream, request, outcome)
  let task = self.group.spawn(no_wait=true, () => {
    let ports = self.ports
    let mut entry = outcome.journal
    defer {
      ports.commit(entry)
      ports.done(outcome, stopwatch)
    }
    @async.sleep(outcome.plan.delay_ms)
    // What was queued before goes out first, so that the response keeps
    // within the output bound.
    let mut finished = self.output_written(stream, out)
    // Whether the task sent the rest of a partial Fault's response, which
    // a reset then ends.
    let mut reset = false
    if finished {
      // From here on the response ends the stream, and commits the entry.
      entry = None
      let now = @async.now()
      let partial = outcome.plan.fault is Some(Partial)
      match outcome.plan.fault {
        Some(Reset) => self.reset_after(stream, outcome.journal)
        Some(Close) => self.close_by_fault(stream, outcome.journal, out)
        _ =>
          match outcome.plan.body {
            Events(events) => {
              let more = self.open_events(
                stream,
                outcome.plan,
                outcome.journal,
                events.length(),
                head~,
                connect~,
                now~,
              )
              if more {
                finished = self.send_events(
                  stream,
                  events,
                  outcome.journal,
                  out,
                  partial~,
                )
                reset = partial
              }
            }
            Bytes(body) => {
              let rest = self.queue(
                stream,
                outcome.plan,
                body,
                outcome.journal,
                head~,
                connect~,
                now~,
                bounded=true,
              )
              if rest.length() > 0 {
                finished = self.trickle(
                  stream,
                  rest,
                  outcome.journal,
                  out,
                  end=!partial,
                )
                reset = partial
              }
            }
            Grpc(_) => abort("an HTTP request gets no gRPC answer")
          }
      }
    }
    self.end_task(stream, out, finished~, reset~)
  })
  self.waiting[stream] = task
}

///|
/// Sends `rest`, the part of the body of the response on `stream` that did
/// not fit the windows when it was queued, in a task of its own, a slow
/// write, which writes to `out` (`trickle`). `outcome` is what the engine
/// decided for the request, `request`; it is counted when the task ends.
/// With a partial Fault, `rest` is the rest of the half that Fault sends,
/// and once it is queued the task resets the stream with RST_STREAM
/// INTERNAL_ERROR (`reset_after`). With `trailers`, as for a gRPC reply,
/// the last DATA does not end the stream: the trailers end it once `rest`
/// is queued.
///
/// The task ends with its stream, as the task of a delay does (`wait`):
/// when the body is queued in full and written, when a reset cancels it,
/// or when the connection ends.
fn[S : @io.Writer + ReadOutput] H2Connection::write_slowly(
  self : H2Connection,
  stream : Int32,
  request : H2Request,
  rest : BytesView,
  outcome : @engine.Outcome,
  out : WatchedStream[S],
  trailers? : Array[@header.Header],
) -> Unit {
  // The read that brought the request in full.
  let stopwatch = self.last_read
  self.will_wait(stream, request, outcome)
  let task = self.group.spawn(no_wait=true, () => {
    defer self.ports.done(outcome, stopwatch)
    let partial = outcome.plan.fault is Some(Partial)
    let finished = self.trickle(
      stream,
      rest,
      outcome.journal,
      out,
      end=!partial && trailers is None,
    )
    if finished && trailers is Some(trailers) {
      self.end_with_trailers(stream, trailers)
    }
    self.end_task(stream, out, finished~, reset=partial)
  })
  self.waiting[stream] = task
}

///|
/// Ends the task of `stream`, which writes to `out`. When `finished` is
/// true, the task has queued the stream's response in full, and with
/// `reset` RST_STREAM INTERNAL_ERROR follows it, as after the rest of a
/// partial Fault's response (`reset_after`); what it queued is then
/// written. When `finished` is false, a reset of the stream or the end of
/// the connection came first, and left nothing of the task's to write.
/// Either way the stream waits no more (`answered`), and in the mockoon log
/// format the task then writes the stream's line, once what it queued is
/// written (`H2Lines::write_waiting`).
async fn[S : @io.Writer + ReadOutput] H2Connection::end_task(
  self : H2Connection,
  stream : Int32,
  out : WatchedStream[S],
  finished~ : Bool,
  reset~ : Bool = false,
) -> Unit {
  if finished && reset {
    self.reset_after(stream, None)
  }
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
/// Queues on `stream`, at `now`, the response `plan` describes, whose body
/// is `body`, to a request that was a HEAD when `head` is true, or a
/// CONNECT when `connect` is true, and commits the Journal entry `entry`
/// just before the frame that ends the stream. A response whose body fits
/// the stream's windows is queued whole: its HEADERS, then its body as
/// DATA, which ends the stream. A response to HEAD, and one that has no
/// content, such as a 2xx to a CONNECT, sends no DATA: its HEADERS end the
/// stream.
///
/// A body that does not fit gets its HEADERS and as much of the body as the
/// windows allow; `queue` then returns the rest, which the caller sends in
/// the stream's task as the windows widen (`trickle`), with the entry still
/// to commit. When the windows held the rest back, the stream waits for
/// window from then on (`begin_wait`). Otherwise it returns nothing.
///
/// With a partial Fault, the HEADERS carry the length of the whole `body`,
/// and the DATA half of it, rounded down, which does not end the stream:
/// RST_STREAM INTERNAL_ERROR ends it instead, the entry committed just
/// before (`reset_after`). One that has no content to halve, such as a
/// response to HEAD, sends its HEADERS without ending the stream, then the
/// reset. A half that does not fit the windows is returned, as a body that
/// does not fit is, and the caller resets the stream once it is sent. The
/// other Faults, and a stream of Server-Sent Events, are not queued here.
///
/// It runs while the event is handled, when the stream has no task, or in
/// the stream's own task, which goes on once it returns: so a reset here
/// leaves the task be. In the task, `bounded` is true: the body queued now
/// is also no more than the output bound leaves for one DATA frame
/// (`H2Writer::frame_room`), and the task sends the rest as it is written.
fn H2Connection::queue(
  self : H2Connection,
  stream : Int32,
  plan : @engine.ResponsePlan,
  body : BytesView,
  entry : @engine.JournalEntry?,
  head~ : Bool,
  connect~ : Bool,
  now~ : Int64,
  bounded~ : Bool = false,
) -> BytesView {
  let ports = self.ports
  let partial = plan.fault is Some(Partial)
  // HEAD gets the length of the body without the body, as on HTTP/1.1. A
  // 2xx to a CONNECT gets neither: smock opens no tunnel.
  let sent = if !has_content(plan.status, connect~) || head {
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
    date=ports.dates.at(now),
    connect~,
  )
  if sent.length() == 0 {
    self.headers_only(stream, fields, entry, partial~)
    return sent
  }
  self.conn.headers(stream, fields) catch {
    _ => {
      self.reset_after(stream, entry)
      return sent[0:0]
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
  if sent.length() > room {
    if room > 0 {
      self.conn.data(stream, sent[0:room]) catch {
        _ => return sent[0:0]
      }
    }
    // The windows, not the bound, held back the rest: the stream waits for
    // them from now.
    if room == window {
      self.begin_wait(stream, sent.length() - room)
    }
    return sent[room:]
  }
  if partial {
    // What is sent fits the windows, so the `Conn` takes it.
    self.conn.data(stream, sent) catch {
      _ => return sent[0:0]
    }
    self.reset_after(stream, entry)
    return sent[0:0]
  }
  ports.commit(entry)
  // The body fits the windows, so the `Conn` takes it.
  self.conn.data(stream, sent, end=true) catch {
    _ => return sent[0:0]
  }
  self.streams.ended_by_smock(stream)
  sent[0:0]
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
