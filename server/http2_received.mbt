// What the client's frames bring on an HTTP/2 connection: the events that
// the `Conn` makes of each frame, handled in order, and the refusal of a
// request that smock does not serve.

///|
/// Hands the `Conn` `octets`, the preface or one whole frame, and handles
/// the events they produce, in order, until the `Conn` needs more. Returns
/// false when they break the connection, and the `Conn` has queued its
/// GOAWAY, or when a stream they end reset passes the bound on Rapid Reset
/// (`reset_early`), which queues its own; the connection then ends. A
/// header block past its bound as received is logged as a CONTINUATION
/// flood (`flooded`). A stream's task writes to `out`.
fn[S : @io.Writer + ReadOutput] H2Connection::hand(
  self : H2Connection,
  octets : BytesView,
  out : WatchedStream[S],
) -> Bool {
  self.conn.receive(octets) catch {
    _ => return false
  }
  for ;; {
    let event = self.conn.next() catch {
      Connection(code~, _) if code == @http2.error_enhance_your_calm => {
        self.flooded(octets)
        return false
      }
      _ => return false
    }
    match event {
      NeedData | Closed => return self.frame_taken(octets, out)
      Request(stream~, fields~) => self.request_received(stream, fields)
      Data(stream~, data~) => {
        self.data_received(stream, data)
        // Handed back as it is taken, so that the windows reopen as the
        // body arrives.
        self.conn.acknowledge(stream, data.length()) catch {
          _ => return false
        }
      }
      End(stream~) => self.end_received(stream, out)
      // A reset from the client, or one moonhttp sent for the client's
      // frames.
      Reset(stream~, remote~, ..) =>
        if !self.reset_received(stream, remote~, octets) {
          return false
        }
      // A window the client widened, of a stream or of the connection, or
      // every stream's, by a SETTINGS frame that raised the initial window.
      WindowUpdated(stream~, ..) => self.window_updated(stream)
      Settings(settings) => self.settings_received(settings)
      // The client knows the concurrent-streams limit from here on.
      SettingsAcked(_) => self.settings_acked = true
      // The client has read the first GOAWAY of the drain, which went out
      // just before the PING.
      PingAcked(payload) =>
        if self.drain is Warned && payload == drain_ping {
          self.final_goaway()
        }
      // Trailers are ignored. The `Conn` has acknowledged SETTINGS and
      // answered PING itself, and the client's GOAWAY asks nothing of a
      // stream.
      _ => ()
    }
  }
}

///|
/// The request whose field section is `fields` has begun on `stream`, a new
/// one: it is among the requests in progress from here on, unless smock
/// refuses it.
fn H2Connection::request_received(
  self : H2Connection,
  stream : Int32,
  fields : Array[@header.Header],
) -> Unit {
  self.streams.opened(stream)
  // Counted as received, before the fields are mapped.
  if is_list_over(fields, self.header_size_limit) {
    self.will_refuse(stream, Status(431))
    return
  }
  let request = H2Request::new(
    fields,
    self.decoded,
    deadline=self.header_at + self.read_timeout,
  )
  if self.head_refusal(request) is Some(refusal) {
    self.will_refuse(stream, refusal)
    return
  }
  if request.continues {
    self.continuing = stream
  }
  // The watchdog has had its deadline since its HEADERS came.
  self.idle_deadline = forever
  self.requests[stream] = request
  // A CONNECT goes to the engine when its HEADERS arrive, as soon as
  // it is known that they brought no reset (RFC 9113, section 8.5). A
  // gRPC call is refused before that.
  if request.meth == "CONNECT" {
    self.connect = stream
  }
  // A gRPC call is looked up as soon as its HEADERS are known to bring
  // no reset, and answered then when it cannot reach a gRPC Stub.
  if request.grpc {
    self.call_begun = stream
  }
}

///|
/// Why smock refuses `request`, whose HEADERS have just arrived, or `None`:
/// for its count of fields, for what HTTP/1.1's rules refuse, then for
/// gRPC's own checks of a call, and last for a body over the limit by its
/// `content-length`, before any of it is read, as on HTTP/1.1.
fn H2Connection::head_refusal(
  self : H2Connection,
  request : H2Request,
) -> Refusal? {
  // Cookies are joined by now, so they count as one field.
  if request.headers.length() > self.header_count_limit {
    return Some(Status(431))
  }
  if @serverparsers.is_malformed_http2_request(
      meth=request.meth,
      target=request.target,
      authority=request.authority,
      headers=request.headers,
    ) {
    return Some(Status(400))
  }
  if request.grpc {
    // The length is the last of the call's own checks.
    match check_head(request, self.body_limit, arrived=self.header_at) {
      Some(refusal) => Some(Call(refusal))
      None => None
    }
  } else if request.declared > self.body_limit.to_int64() {
    Some(Status(413))
  } else {
    None
  }
}

///|
/// `data`, the next DATA octets of `stream`, have arrived: they join the
/// body of its request, unless smock refuses the request for them.
fn H2Connection::data_received(
  self : H2Connection,
  stream : Int32,
  data : Bytes,
) -> Unit {
  // DATA on a stream whose request has gone to the engine, as a
  // CONNECT's has once its HEADERS arrived, is discarded.
  guard self.requests.get(stream) is Some(request) else { return }
  if self.data_refusal(request, data) is Some(refusal) {
    self.requests.remove(stream)
    self.will_refuse(stream, refusal)
    return
  }
  request.receive(data)
  // A reflection call is answered once its first message is whole, once
  // the frame's events are all taken.
  if request.reflection &&
    request.deframer is Some(deframer) &&
    deframer.whole_messages() > 0 {
    self.first_message = stream
  }
}

///|
/// Why smock refuses `request` for `data`, its next DATA octets, before it
/// keeps them, or `None`: for a body that passes the limit, or for a gRPC
/// call's message whose prefix gRPC's rules refuse.
fn H2Connection::data_refusal(
  self : H2Connection,
  request : H2Request,
  data : Bytes,
) -> Refusal? {
  if data.length() > self.body_limit - request.received() {
    return Some(if request.grpc { Call(OverBodyLimit) } else { Status(413) })
  }
  guard request.deframer is Some(deframer) &&
    self.check_messages(request, deframer, data) is Some(refusal) else {
    return None
  }
  Some(Call(refusal))
}

///|
/// The client has ended `stream`: its request has arrived in full, and is
/// answered, or gets its refusal.
fn[S : @io.Writer + ReadOutput] H2Connection::end_received(
  self : H2Connection,
  stream : Int32,
  out : WatchedStream[S],
) -> Unit {
  self.streams.ended_by_client(stream)
  if stream == self.continuing {
    self.continuing = 0
  }
  // Its `End` answers it, as the end of any call does.
  if stream == self.first_message {
    self.first_message = 0
  }
  if stream == self.refused {
    self.refused = 0
    self.refuse(stream, self.refusal, ended=true)
  } else if self.requests.get(stream) is Some(request) {
    self.request_arrived(stream, request, out)
  }
}

///|
/// `request`, the request on `stream`, goes to the engine: it is no longer
/// among those that arrive.
fn[S : @io.Writer + ReadOutput] H2Connection::request_arrived(
  self : H2Connection,
  stream : Int32,
  request : H2Request,
  out : WatchedStream[S],
) -> Unit {
  self.requests.remove(stream)
  self.respond(stream, request, out)
  self.end_stream()
}

///|
/// `stream` was reset: by the client, when `remote` is true, or by moonhttp
/// for the client's frames, since smock's own resets give no event.
/// `frame` is the frame that brought it. Returns whether the connection goes
/// on: not when the reset passes the bound on Rapid Reset.
fn H2Connection::reset_received(
  self : H2Connection,
  stream : Int32,
  frame : BytesView,
  remote~ : Bool,
) -> Bool {
  // Reset before smock finished its response: the defence against
  // Rapid Reset and MadeYouReset counts it, below.
  let early = self.streams.unfinished(stream)
  if remote {
    self.streams.reset_by_client(stream)
  } else {
    self.streams.remember(stream)
  }
  // moonhttp reset a refused request for one of RFC 9113's own
  // rules, such as a `content-length` that HEADERS ending the stream
  // do not match: the stream ends with that bare RST_STREAM.
  if stream == self.refused {
    self.refused = 0
  }
  if stream == self.continuing {
    self.continuing = 0
  }
  // Whether the reset ends a gRPC call as DEADLINE_EXCEEDED.
  let mut at_deadline = false
  if self.requests.contains(stream) {
    self.requests.remove(stream)
    self.end_stream()
  } else {
    // A gRPC call's entry records DEADLINE_EXCEEDED for a client
    // reset near its deadline before its task commits it.
    if remote {
      at_deadline = self.reset_near_deadline(stream)
    }
    self.stop_waiting(stream)
  }
  // A client that keeps deadlines resets each call at its own, so
  // such a reset does not count. The stream is closed from here on,
  // so a second reset of it counts among the frames that do no work.
  !(early && !at_deadline && self.reset_early(frame))
}

///|
/// The events of `frame`, or of the preface, are all taken: does what waited
/// for that, since only now is it known that the frame neither ended nor
/// reset the stream.
/// Returns whether the connection goes on: not when a stream that moonhttp
/// refused at open passes the bound on Rapid Reset.
fn[S : @io.Writer + ReadOutput] H2Connection::frame_taken(
  self : H2Connection,
  frame : BytesView,
  out : WatchedStream[S],
) -> Bool {
  // A frame that ends the stream brings its `End` after its `Request`
  // or `Data`, so a refused request still here has not ended.
  if self.refused != 0 {
    let stream = self.refused
    self.refused = 0
    self.refuse(stream, self.refusal, ended=false)
  }
  // The gRPC call this frame began is looked up now that its events
  // brought no reset. HEADERS that also ended its stream had it
  // answered on its `End`, and a reset dropped it: either way it is no
  // longer among the requests.
  if self.call_begun != 0 {
    let stream = self.call_begun
    self.call_begun = 0
    if self.requests.get(stream) is Some(request) &&
      self.answer_from_headers(stream, request) {
      // Answered, so it gets no `100 Continue`.
      if self.continuing == stream {
        self.continuing = 0
      }
    }
  }
  // A reflection call whose first message this frame made whole, on
  // a stream it did not end.
  if self.first_message != 0 {
    let stream = self.first_message
    self.first_message = 0
    if self.requests.get(stream) is Some(request) {
      self.answer_first_message(stream, request, out)
    }
  }
  if self.continuing != 0 {
    let stream = self.continuing
    self.continuing = 0
    self.send_continue(stream)
  }
  // The CONNECT this frame began is answered now that its events
  // brought no reset. HEADERS that also ended its stream answered it
  // on its `End`, and a reset dropped it: either way it is no longer
  // among the requests.
  if self.connect != 0 {
    let stream = self.connect
    self.connect = 0
    if self.requests.get(stream) is Some(request) {
      self.request_arrived(stream, request, out)
    }
  }
  // A new stream whose field block brought no `Request` event was
  // refused by moonhttp, which reports nothing for it, or ignored
  // after the final GOAWAY of a drain.
  let refused = self.streams.settle()
  !(refused != 0 && self.refused_at_open(refused, frame))
}

///|
/// Tells the client to send the body of the request on `stream`, which asks
/// for it and has not ended: `100 Continue`, with no `date`, as on HTTP/1.1
/// (RFC 9110, section 6.6.1). An informational response does not end the
/// stream.
fn H2Connection::send_continue(self : H2Connection, stream : Int32) -> Unit {
  self.conn.headers(stream, [{ name: b":status", value: b"100", }]) catch {
    // The stream is open, so moonhttp takes it.
    _ => ()
  }
}

///|
/// What smock answers a request it refuses, with no Journal entry
/// (`H2Connection::refuse`).
priv enum Refusal {
  /// The status, with no body, as HTTP/1.1 answers such a request.
  Status(Int32)
  /// The answer to a gRPC call smock refuses, as `refuse_call` sends it.
  Call(CallRefusal)
}

///|
/// The request on `stream` is refused with `refusal` once it is known
/// whether the frame being handled ended the stream (`refused`): on its
/// `End` event, or else once the frame's events are all taken.
fn H2Connection::will_refuse(
  self : H2Connection,
  stream : Int32,
  refusal : Refusal,
) -> Unit {
  self.refused = stream
  self.refusal = refusal
}

///|
/// Answers `stream`, whose request smock refuses, with `refusal`, and
/// counts it as rejected traffic. The request never reaches the engine, so
/// it has no Journal entry. A refusal that is a status has no body, as
/// HTTP/1.1 answers such a request: 400 for a request HTTP/1.1's rules
/// refuse, 413 for a body over `--body-limit`, 431 for a header list over
/// `--header-size-limit` or with more fields than `--header-count-limit`.
/// A request that has not `ended` is then reset, so that the client stops
/// sending it: with PROTOCOL_ERROR after a 400, as a malformed request (RFC
/// 9113, section 8.1.1), and with NO_ERROR after a 413 or a 431 (section
/// 8.1). One that has ended gets its status alone. No `connection` field is
/// sent: the response ends only its stream. A refusal that is a gRPC
/// status is sent as `refuse_call` sends it.
fn H2Connection::refuse(
  self : H2Connection,
  stream : Int32,
  refusal : Refusal,
  ended~ : Bool,
) -> Unit {
  match refusal {
    Status(status) => {
      let fields = response_fields(
        status,
        [],
        0,
        date=self.ports.dates.at(self.now),
      )
      self.conn.headers(stream, fields, end=true) catch {
        _ => {
          self.reset(stream, @http2.error_internal_error)
          return
        }
      }
      self.streams.ended_by_smock(stream)
      if !ended {
        let code = if status == 400 {
          @http2.error_protocol_error
        } else {
          @http2.error_no_error
        }
        self.reset(stream, code)
      }
      self.ports.rejected(self.last_read)
    }
    Call(refusal) => self.refuse_call(stream, refusal, ended~)
  }
  self.end_stream()
}
