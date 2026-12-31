// The writing of the response the engine's plan describes over HTTP/1.1,
// whole, as a stream of Server-Sent Events, or cut short by a Fault.

///|
/// Writes the response `plan` describes, as the answer to `request`, with
/// `date` as its Date unless the plan's headers give one, and returns
/// whether the connection stays open after it. With `close`, the
/// response says `Connection: close`, and the connection closes after it.
/// With `partial`, as a partial Fault, it writes the status line, the header
/// fields and the first half of the body, and the connection closes; a
/// response with no body bytes loses the empty line that ends its head
/// instead (`cut_short`).
///
/// Server-Sent Events are streamed: the head at once, then each event after
/// its delay. Waiting suspends only this connection's task, so the others
/// are served meanwhile. A stream without a body, as in a response to HEAD,
/// is its head alone, written at once: no event is waited for. A client
/// that closes the connection mid-stream makes a later write fail, which
/// ends the stream and the connection; the connection is not watched while
/// an event's delay runs, since a client may close its sending side alone
/// and still read the stream. The first half of a stream is the first half
/// of its events, rounded down, and a stream cut short is not ended: a
/// chunked one lacks its last chunk, while one to HTTP/1.0, which closing
/// the connection ends, looks whole.
///
/// `before_last` is called just before the response's last bytes are
/// written: before the whole response when it is written at once, and
/// before the last event of a stream, or its end when it has none. A
/// response cut short never calls it.
async fn[S : @io.Writer] write_response(
  stream : S,
  plan : @engine.ResponsePlan,
  request : @http1.Request,
  date~ : String,
  close~ : Bool = false,
  partial~ : Bool = false,
  before_last~ : () -> Unit = () => (),
) -> Bool {
  match plan.body {
    Bytes(body) => {
      let response = @http1.encode_response(
        plan.status,
        plan.headers,
        body,
        request~,
        close~,
        date~,
      )
      if partial {
        @io.Writer::write(stream, cut_short(response))
        return false
      }
      before_last()
      @io.Writer::write(stream, response)
      @http1.keeps_open(request~, close~)
    }
    Events(events) => {
      let response = @http1.ResponseStream(
        plan.status,
        plan.headers,
        request~,
        close~,
        date~,
      )
      if !response.has_body() {
        if partial {
          @io.Writer::write(stream, cut_short(response.head()))
          return false
        }
        before_last()
        @io.Writer::write(stream, response.head())
        return response.keeps_open()
      }
      @io.Writer::write(stream, response.head())
      let count = if partial { events.length() / 2 } else { events.length() }
      for i, event in events[:count] {
        if event.delay_ms > 0 {
          @async.sleep(event.delay_ms)
        }
        let data = @http1.encode_sse_event(
          event.data,
          event?=event.event,
          id?=event.id,
        )
        if !partial && i == count - 1 {
          before_last()
        }
        write_some(stream, response.part(data))
      }
      if partial {
        return false
      }
      if count == 0 {
        before_last()
      }
      write_some(stream, response.end())
      response.keeps_open()
    }
    Grpc(_) => abort("an HTTP request gets no gRPC answer")
  }
}

///|
/// Writes `bytes` unless there are none, as for the body of a response to
/// HEAD.
async fn[S : @io.Writer] write_some(stream : S, bytes : Bytes) -> Unit {
  if bytes.length() > 0 {
    @io.Writer::write(stream, bytes)
  }
}

///|
/// The first part of the encoded `response`, as a partial Fault sends it:
/// the status line, the header fields and the first half of the body. A
/// response with no body bytes, such as one to HEAD, would then be whole, so
/// its head is cut short instead: without the empty line that ends it. The
/// head ends at the first empty line, since header values hold no CR or LF.
fn cut_short(response : Bytes) -> BytesView {
  guard response[:].find(b"\r\n\r\n") is Some(i) else { return response[:] }
  let head = i + 4
  if head == response.length() {
    return response[:head - 2]
  }
  response[:head + (response.length() - head) / 2]
}
