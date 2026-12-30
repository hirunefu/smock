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
      NeedData | Closed => {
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
            self.requests.remove(stream)
            self.respond(stream, request, out)
            self.end_stream()
          }
        }
        // A new stream whose field block brought no `Request` event was
        // refused by moonhttp, which reports nothing for it, or ignored
        // after the final GOAWAY of a drain.
        let refused = self.streams.settle()
        if refused != 0 && self.refused_at_open(refused, octets) {
          return false
        }
        return true
      }
      Request(stream~, fields~) => {
        self.streams.opened(stream)
        // Counted as received, before the fields are mapped.
        if is_list_over(fields, self.header_size_limit) {
          self.will_refuse(stream, 431)
          continue
        }
        let request = H2Request::new(
          fields,
          self.decoded,
          deadline=self.header_at + self.read_timeout,
        )
        // Cookies are joined by now, so they count as one field.
        if request.headers.length() > self.header_count_limit {
          self.will_refuse(stream, 431)
          continue
        }
        if @serverparsers.is_malformed_http2_request(
            meth=request.meth,
            target=request.target,
            authority=request.authority,
            headers=request.headers,
          ) {
          self.will_refuse(stream, 400)
          continue
        }
        if request.grpc {
          // gRPC's own checks of a call, after spec E's: a body over the
          // limit by its `content-length` comes last among them.
          if check_head(request, self.body_limit, arrived=self.header_at)
            is Some(refusal) {
            self.will_refuse_call(stream, refusal)
            continue
          }
        } else if request.declared > self.body_limit.to_int64() {
          // Refused before any of the body is read, as on HTTP/1.1.
          self.will_refuse(stream, 413)
          continue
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
      Data(stream~, data~) => {
        // DATA on a stream whose request has gone to the engine, as a
        // CONNECT's has once its HEADERS arrived, is discarded.
        if self.requests.get(stream) is Some(request) {
          // A body that passes the limit is refused before it is kept, and
          // so is a gRPC call's message whose prefix gRPC's rules refuse.
          if data.length() > self.body_limit - request.received() {
            self.requests.remove(stream)
            if request.grpc {
              self.will_refuse_call(stream, OverBodyLimit)
            } else {
              self.will_refuse(stream, 413)
            }
          } else if request.deframer is Some(deframer) {
            match self.check_messages(request, deframer, data) {
              Some(refusal) => {
                self.requests.remove(stream)
                self.will_refuse_call(stream, refusal)
              }
              None => {
                request.receive(data)
                // A reflection call is answered once its first message is
                // whole, once the frame's events are all taken.
                if request.reflection && deframer.whole_messages() > 0 {
                  self.first_message = stream
                }
              }
            }
          } else {
            request.receive(data)
          }
        }
        // Handed back as it is taken, so that the windows reopen as the
        // body arrives.
        self.conn.acknowledge(stream, data.length()) catch {
          _ => return false
        }
      }
      End(stream~) => {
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
          self.requests.remove(stream)
          self.respond(stream, request, out)
          self.end_stream()
        }
      }
      // A window the client widened, of a stream or of the connection, or
      // every stream's, by a SETTINGS frame that raised the initial window.
      WindowUpdated(stream~, ..) => self.window_updated(stream)
      Settings(settings) => self.settings_received(settings)
      // A reset from the client, or one moonhttp sent for the client's
      // frames.
      Reset(stream~, remote~, ..) => {
        // Reset before smock finished its response: the defence against
        // Rapid Reset and MadeYouReset counts it, below.
        let early = self.streams.unfinished(stream)
        // smock's own resets give no event, so one not from the client is
        // moonhttp's.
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
        if early && !at_deadline && self.reset_early(octets) {
          return false
        }
      }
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
/// The request on `stream` is refused with `status` once it is known
/// whether the frame being handled ended the stream (`refused`): on its
/// `End` event, or else once the frame's events are all taken.
fn H2Connection::will_refuse(
  self : H2Connection,
  stream : Int32,
  status : Int32,
) -> Unit {
  self.refused = stream
  self.refusal = Status(status)
}

///|
/// The gRPC call on `stream` is refused for `refusal`, once it is known
/// whether the frame being handled ended the stream, as `will_refuse`
/// refuses a request.
fn H2Connection::will_refuse_call(
  self : H2Connection,
  stream : Int32,
  refusal : CallRefusal,
) -> Unit {
  self.refused = stream
  self.refusal = Call(refusal)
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
