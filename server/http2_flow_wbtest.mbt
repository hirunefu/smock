// HTTP/2 flow control on a connection that smock serves in process, over
// two in-memory pipes with no buffer between smock and the client: each
// write of smock's waits until the client reads it. So a test can hold a
// write of smock's while smock reads the client's next frames, which a
// socket allows only once its buffers are full, at a point that a test
// cannot choose (#391).

///|
/// smock's end of a connection served in process: it reads what the client
/// sends from `input`, and writes to `output`, which the client reads.
priv struct PipeEnd {
  input : @io.PipeRead
  output : @io.PipeWrite
  /// How many reads smock has begun.
  mut reads : Int32
  /// How many writes smock has begun.
  mut writes : Int32
  /// Signalled when smock begins a read or a write.
  changed : @async.CondVar
  /// The answers to key updates (`key_update`) that reads have left, and no
  /// write has taken yet.
  mut left : Bytes
  /// How many octets of them the write in progress has taken.
  mut sending : Int32
  /// Whether the connection could still be written to once it had been
  /// served, as `MockPorts::serve_http2` says; `None` before.
  mut writable : Bool?
}

///|
/// What a client sends, in one write of its own, for a request to
/// renegotiate TLS 1.2: smock's read of it fails as one over TLS does.
let renegotiation : Bytes = b"renegotiate"

///|
/// What a client sends, in one write of its own, for a TLS 1.3 key update
/// that OpenSSL answers as it reads it: smock's read of it leaves `answer`,
/// and brings no data, as one over TLS does.
let key_update : Bytes = b"key update"

///|
/// The answer to a key update, in place of the TLS record that carries it: a
/// frame, for the client to find among smock's others, and one that smock
/// sends only in a drain, a PING that asks for an acknowledgement.
let answer : Bytes = @http2.Frame::Ping(payload=b"answered", ack=false).encode()

///|
/// smock reads what the client sends through `input`, as it would read a
/// socket.
impl @io.Reader for PipeEnd with fn _get_internal_buffer(self) {
  @io.Reader::_get_internal_buffer(self.input)
}

///|
/// A read of smock's, counted as it begins: it waits until the client
/// sends. It raises what a read over TLS raises for a request to renegotiate
/// (`renegotiation`) and for a key update (`key_update`).
impl @io.Reader for PipeEnd with fn _direct_read(self, buf, offset~, max_len~) {
  self.reads += 1
  self.changed.broadcast()
  let n = @io.Reader::_direct_read(self.input, buf, offset~, max_len~)
  let read = buf.unsafe_reinterpret_as_bytes()[offset:offset + n]
  if read == renegotiation[:] {
    raise RenegotiationAsked
  }
  if read == key_update[:] {
    self.left = self.left + answer
    raise ReadOutputLeft
  }
  n
}

///|
/// A write of smock's, counted as it begins: it waits until the client
/// reads, and returns what the client read of it. What reads have left goes
/// out first, and alone when there is nothing else to write, as over TLS.
impl @io.Writer for PipeEnd with fn write_once(self, data, offset~, len~) {
  self.writes += 1
  self.changed.broadcast()
  if self.left.length() > 0 {
    let left = self.left
    self.left = b""
    self.sending = left.length()
    self.output.write(left)
    self.sending = 0
  }
  if len == 0 {
    return 0
  }
  self.output.write_once(data, offset~, len~)
}

///|
/// The octets of the answers to key updates that the client has not read.
impl ReadOutput for PipeEnd with fn read_output(self) {
  (self.left.length() + self.sending).to_int64()
}

///|
/// How long a test waits for smock to begin a read or a write before it
/// fails, in milliseconds: long enough for a loaded machine, so that it
/// fails only when smock never does.
let patience_ms : Int32 = 10_000

///|
/// Waits until smock has begun more than `count` reads: it has handled what
/// the client sent before them, and waits for more.
async fn PipeEnd::reads_past(self : PipeEnd, count : Int32) -> Unit {
  let waited = @async.with_timeout_opt(patience_ms, () => {
    while self.reads <= count {
      self.changed.wait()
    }
  })
  guard waited is Some(_) else { fail("smock read no more") }
}

///|
/// Waits until smock has begun more than `count` writes.
async fn PipeEnd::writes_past(self : PipeEnd, count : Int32) -> Unit {
  let waited = @async.with_timeout_opt(patience_ms, () => {
    while self.writes <= count {
      self.changed.wait()
    }
  })
  guard waited is Some(_) else { fail("smock wrote no more") }
}

///|
/// The client's end of a connection served in process. What it sends goes
/// out from a task of its own, so that the client, as over a socket, can
/// send while smock writes what it has not read yet.
priv struct PipeClient {
  /// What the client sends, which smock reads.
  to_smock : @io.PipeWrite
  /// What smock writes, which the client reads.
  from_smock : @io.PipeRead
  /// smock's end.
  smock : PipeEnd
  /// The octets read from smock and not yet split into frames.
  mut received : Bytes
  /// What the client has sent and smock has not all read yet, oldest
  /// first.
  unsent : Array[Bytes]
  /// Signalled when the client sends.
  sent : @async.CondVar
}

///|
/// Runs `steps` with the client's end of an HTTP/2 connection that `ports`
/// serve in process, which has sent the connection preface, then ends the
/// connection.
async fn with_pipe_client(
  ports : MockPorts,
  steps : async (PipeClient) -> Unit,
) -> Unit {
  let (input, to_smock) = @io.pipe()
  let (from_smock, output) = @io.pipe()
  let smock : PipeEnd = {
    input,
    output,
    reads: 0,
    writes: 0,
    changed: @async.CondVar::Cond(),
    left: b"",
    sending: 0,
    writable: None,
  }
  let client = {
    to_smock,
    from_smock,
    smock,
    received: b"",
    unsent: [@http2.preface],
    sent: @async.CondVar::Cond(),
  }
  let connection : Connection = { idle: true, drain: None, task: None, }
  // Once the steps are over, the client closes its end, and a write of
  // smock's still going on fails, as on a socket that the client closed.
  let mut over = false
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      // Once the connection is served, smock closes its end.
      defer output.close()
      let writable = ports.serve_http2(smock, connection, b"") catch {
        error => if over { false } else { raise error }
      }
      smock.writable = Some(writable)
    })
    group.spawn_bg(no_wait=true, () => {
      for ;; {
        while client.unsent.is_empty() {
          client.sent.wait()
        }
        client.to_smock.write(client.unsent.remove(0))
      }
    })
    steps(client)
    over = true
    client.to_smock.close()
    client.from_smock.close()
  })
}

///|
/// Sends `frames`, then `octets`, in one write, from the client's task that
/// sends: smock reads them once it reads again.
fn PipeClient::send(
  self : PipeClient,
  frames : Array[@http2.Frame],
  octets~ : Bytes = b"",
) -> Unit {
  let out = @buffer.Buffer()
  for frame in frames {
    out.write_bytesview(frame.encode())
  }
  out.write_bytesview(octets)
  self.unsent.push(out.to_bytes())
  self.sent.signal()
}

///|
/// Reads at most `max` octets of what smock writes: what it has begun to
/// write, once it begins. Returns false once smock has ended the connection.
async fn PipeClient::read_some(self : PipeClient, max : Int32) -> Bool {
  let buf = FixedArray::make(max, b'\x00')
  guard @async.with_timeout_opt(patience_ms, () => self.from_smock.read(buf))
    is Some(n) else {
    fail("smock wrote nothing")
  }
  self.received = self.received +
    buf.unsafe_reinterpret_as_bytes()[:n].to_owned()
  n > 0
}

///|
/// The next frame from smock, read `max` octets at a time, and after each
/// read but the last, a pause of `pause_ms`, or `None` once smock has ended
/// the connection.
async fn PipeClient::next_frame(
  self : PipeClient,
  max~ : Int32 = 16_384,
  pause_ms~ : Int32 = 0,
) -> @http2.Frame? {
  for ;; {
    let (frame, used) = @http2.decode(self.received) catch {
      Incomplete => {
        if pause_ms > 0 && self.received.length() > 0 {
          @async.sleep(pause_ms)
        }
        guard self.read_some(max) else {
          guard self.received.length() == 0 else {
            fail("smock ended the connection within a frame")
          }
          return None
        }
        continue
      }
      err => fail("smock sent a frame that does not decode: \{err}")
    }
    self.received = self.received[used:].to_owned()
    return Some(frame)
  }
}

///|
/// Reads frames from smock until `stop` holds for one, and shows each, one
/// a line, except that DATA frames in a row on one stream show as one line:
/// how many there are, their octets, and whether the last ends the stream.
/// Once smock ends the connection, it shows `closed`, and stops. With `max`
/// and `pause_ms`, it reads as `next_frame` does.
async fn PipeClient::runs_until(
  self : PipeClient,
  stop : (@http2.Frame) -> Bool,
  max~ : Int32 = 16_384,
  pause_ms~ : Int32 = 0,
) -> String {
  let out = []
  // The stream, frame count and octets of the DATA frames in a row so far,
  // and whether the last ended the stream.
  let mut run = (0, 0, 0, false)
  let flush = () => {
    let (stream, frames, octets, ended) = run
    if frames > 0 {
      let end = if ended { " END_STREAM" } else { "" }
      out.push("DATA \{stream}\{end}: \{frames} frames, \{octets} octets")
    }
    run = (0, 0, 0, false)
  }
  for ;; {
    guard self.next_frame(max~, pause_ms~) is Some(frame) else {
      flush()
      out.push("closed")
      return out.join("\n")
    }
    match frame {
      Data(stream_id~, data~, end_stream~, ..) => {
        if run.0 != stream_id {
          flush()
        }
        run = (stream_id, run.1 + 1, run.2 + data.length(), end_stream)
      }
      _ => {
        flush()
        out.push(shown_frame(frame))
      }
    }
    if stop(frame) {
      flush()
      return out.join("\n")
    }
  }
}

///|
/// A frame from smock other than DATA, as a test shows it: its type, its
/// stream and what it carries that a test checks.
fn shown_frame(frame : @http2.Frame) -> String {
  match frame {
    Headers(stream_id~, end_stream~, ..) => {
      let end = if end_stream { " END_STREAM" } else { "" }
      "HEADERS \{stream_id}\{end}"
    }
    RstStream(stream_id~, error_code~) =>
      if error_code == @http2.error_cancel {
        "RST_STREAM \{stream_id} CANCEL"
      } else {
        "RST_STREAM \{stream_id} \{error_code}"
      }
    Settings(ack~, ..) => if ack { "SETTINGS ACK" } else { "SETTINGS" }
    Ping(ack~, ..) => if ack { "PING ACK" } else { "PING" }
    GoAway(error_code~, ..) => "GOAWAY \{error_code}"
    WindowUpdate(stream_id~, increment~) =>
      "WINDOW_UPDATE \{stream_id} +\{increment}"
    _ => "another frame"
  }
}

///|
/// A predicate on frames that holds once `octets` of DATA have come, on
/// any stream, counting from when it is made.
fn data_total(octets : Int32) -> (@http2.Frame) -> Bool {
  let mut seen = 0
  frame => {
    if frame is Data(data~, ..) {
      seen += data.length()
    }
    seen >= octets
  }
}

///|
/// HEADERS for a GET of `path` on `stream`, which end the stream unless
/// `end_stream` is false, and their field block unless `end_headers` is.
/// Each field is an HPACK literal that is not indexed, with a new name and
/// no Huffman code (RFC 7541, section 6.2.2), so that no encoder is needed.
fn get_request(
  stream : Int32,
  path : String,
  end_stream~ : Bool = true,
  end_headers~ : Bool = true,
) -> @http2.Frame {
  let block = @buffer.Buffer()
  for
    field in [
      (":method", "GET"),
      (":scheme", "http"),
      (":path", path),
      (":authority", "localhost"),
    ] {
    block.write_byte(b'\x00')
    for text in [field.0, field.1] {
      let octets = @utf8.encode(text)
      block.write_byte(octets.length().to_byte())
      block.write_bytesview(octets)
    }
  }
  Headers(
    stream_id=stream,
    fragment=block.to_bytes(),
    end_stream~,
    end_headers~,
    priority=None,
    padding=0,
  )
}

///|
/// The Mock ports of a definition set with four Stubs, with the settings
/// that `args` gives `smock serve`: `GET /big`, whose body is 150,000
/// octets, and `GET /item`, whose body is the 5 octets "hello", as in
/// e2e's tests of flow control; `GET /late`, which answers after a delay of
/// 100 ms; and `GET /ticks`, an event stream whose HEADERS go out at once,
/// and its first event 60 s later, long after any test here is over.
fn flow_ports(args : Array[String]) -> MockPorts raise {
  let settings = @settings.ServeSettings::from_matches(
    @settings.serve_command().parse(argv=args, env={}),
  )
  let definitions =
    #|{ "mocks": [{ "name": "m" }],
    #|  "stubs": [
    #|    { "id": "big", "mock": "m", "request": { "path": "/big" },
    #|      "response": { "status": 200, "bodyFile": "big.txt" } },
    #|    { "id": "item", "mock": "m", "request": { "path": "/item" },
    #|      "response": { "status": 200, "body": "hello" } },
    #|    { "id": "late", "mock": "m", "request": { "path": "/late" },
    #|      "response": { "status": 200, "body": "late" },
    #|      "fault": { "delay": { "fixed": 100 } } },
    #|    { "id": "ticks", "mock": "m", "request": { "path": "/ticks" },
    #|      "response": { "status": 200, "events": [
    #|        { "delay": 60000, "data": "one" } ] } } ] }
  guard @definitions.load({
      files: [("m.json", @utf8.encode(definitions))],
      body_files: [("big.txt", Bytes::make(150_000, b'x'))],
    })
    is Ok(snapshot) else {
    abort("the flow definitions are valid")
  }
  let engine = @engine.Engine(snapshot)
  let lifecycle = Lifecycle::new()
  lifecycle.started(engine)
  {
    engine,
    rand: @prng.Generator(1),
    settings,
    sessions: {
      header: settings.session_header,
      member_name: settings.session_member,
    },
    dates: @http1.DateCache(),
    traffic: Traffic::register(@metrics.Registry()),
    lifecycle,
    logger: @log.Logger(write_line=_ => (), now=() => 0L),
    mockoon: None,
  }
}

///|
async test "a stream that has sent what the connection window gave it waits again from then, before its DATA has gone out, so a response queued while that DATA goes out waits behind it (#381, #391)" {
  // docs/http2.md, Streams that wait: "a stream that has sent what it was
  // given waits behind the others. A stream begins to wait as soon as the
  // windows hold back part of its body or of an event: when smock queues
  // what they allow, and more is left, before that has gone out. So ...
  // one queued while that stream's DATA goes out waits behind it."
  with_pipe_client(flow_ports([]), client => {
    let out = []
    // Wide stream windows, so that only the connection window of 65,535
    // octets holds the body back: stream 1 takes all of it and waits.
    client.send([
      Settings(
        params=[(@http2.settings_initial_window_size, 1_000_000)],
        ack=false,
      ),
      get_request(1, "/big"),
    ])
    out.push(client.runs_until(data_total(65_535)))
    // The 500 octets go to stream 1, whose task begins to write them; the
    // client reads none of them yet, so the write goes on while stream 3's
    // response is queued with no room for its body.
    out.push(
      "--- the connection window widened by 500; stream 3 opened while stream 1's DATA goes out",
    )
    let writes = client.smock.writes
    client.send([WindowUpdate(stream_id=0, increment=500)])
    client.smock.writes_past(writes)
    let reads = client.smock.reads
    client.send([get_request(3, "/item")])
    client.smock.reads_past(reads)
    out.push(client.runs_until(frame => frame is Headers(stream_id=3, ..)))
    // Stream 1 began to wait again as it queued its 500 octets, before
    // stream 3's response was queued: the next 5 octets go to stream 1.
    out.push("--- the connection window widened by 5")
    client.send([WindowUpdate(stream_id=0, increment=5)])
    out.push(client.runs_until(data_total(5)))
    inspect(
      out.join("\n"),
      content=(
        #|SETTINGS
        #|SETTINGS ACK
        #|HEADERS 1
        #|DATA 1: 4 frames, 65535 octets
        #|--- the connection window widened by 500; stream 3 opened while stream 1's DATA goes out
        #|DATA 1: 1 frames, 500 octets
        #|HEADERS 3
        #|--- the connection window widened by 5
        #|DATA 1: 1 frames, 5 octets
      ),
    )
  })
}

///|
async test "a stream's write timeout for its own window runs from once what it sent before has gone out: a client that reads that DATA slowly, for longer than the write timeout, then widens the window, gets the rest (#391)" {
  // #391: the write timeout of a wait for window "starts as on main, once
  // the stream's DATA is written". docs/http2.md, Timeouts: "A stream
  // that begins to wait while its DATA is still being written ... counts
  // for this timeout only once that DATA has gone out ... So the time a
  // client takes to read that DATA, slowly but steadily, does not count
  // toward that stream's wait." The test widens the window 200 ms after it
  // has read the DATA, well within the write timeout of 1000 ms, and reads
  // the DATA for about 1.7 s, well past it.
  with_pipe_client(flow_ports(["--write-timeout-ms", "1000"]), client => {
    let out = []
    // Stream windows of 500 octets, with the connection window open: stream
    // 1's body waits for its own window.
    client.send([
      Settings(params=[(@http2.settings_initial_window_size, 500)], ack=false),
      get_request(1, "/big"),
    ])
    out.push(client.runs_until(data_total(500)))
    // The task of stream 1 begins to write the next 500 octets, which the
    // client does not read yet, and a PING meanwhile has smock's reader look
    // at the waits for window, as it does before each read.
    out.push(
      "--- stream 1's window widened by 500, and a PING while its DATA goes out",
    )
    let writes = client.smock.writes
    client.send([WindowUpdate(stream_id=1, increment=500)])
    client.smock.writes_past(writes)
    let reads = client.smock.reads
    client.send([Ping(payload=b"\x00\x00\x00\x00\x00\x00\x00\x01", ack=false)])
    client.smock.reads_past(reads)
    // The client reads that DATA and the PING's acknowledgement 30 octets
    // every 100 ms: about 1.7 s, past the write timeout, while the write
    // goes on at each read.
    out.push(
      client.runs_until(
        frame => frame is Ping(ack=true, ..),
        max=30,
        pause_ms=100,
      ),
    )
    // Then it widens the window 200 ms after it has read them: within the
    // write timeout of the wait, from when the DATA has gone out.
    @async.sleep(200)
    out.push("--- stream 1's window widened by 149000, 200 ms later")
    client.send([WindowUpdate(stream_id=1, increment=149_000)])
    out.push(
      client.runs_until(frame => {
        frame is (Data(stream_id=1, ..) | RstStream(stream_id=1, ..))
      }),
    )
    // docs/http2.md, The output bound: "at most 16 KiB at a time, its DATA
    // frame's header included", so 16,384 - 9 octets.
    inspect(
      out.join("\n"),
      content=(
        #|SETTINGS
        #|SETTINGS ACK
        #|HEADERS 1
        #|DATA 1: 1 frames, 500 octets
        #|--- stream 1's window widened by 500, and a PING while its DATA goes out
        #|DATA 1: 1 frames, 500 octets
        #|PING ACK
        #|--- stream 1's window widened by 149000, 200 ms later
        #|DATA 1: 1 frames, 16375 octets
      ),
    )
  })
}

///|
/// Waits until the Journal holds `count` entries.
async fn MockPorts::journaled(self : MockPorts, count : Int32) -> Unit {
  let waited = @async.with_timeout_opt(patience_ms, () => {
    while self.engine.journal_stats().entries < count {
      @async.sleep(5)
    }
  })
  guard waited is Some(_) else {
    fail(
      "the Journal holds \{self.engine.journal_stats().entries} of \{count} entries",
    )
  }
}

///|
/// Has three streams in progress at once, on a connection with wide windows.
/// `GET /big` is on stream 1, whose task writes one DATA frame, which goes
/// on until the client reads again. `GET /ticks` is on stream 5: its HEADERS
/// have been read, and it waits for its first event. `GET /late` is on
/// stream 7, sent once that write has begun: its delay is over when this
/// returns, so its response waits for that write. The client skips stream 3.
///
/// Nothing is queued behind the DATA frame, which is as large as the output
/// bound allows: smock would read no more of the client's frames until that
/// frame had gone out.
async fn PipeClient::block_waiting(self : PipeClient) -> Unit {
  self.send([
    Settings(
      params=[(@http2.settings_initial_window_size, 1_000_000)],
      ack=false,
    ),
    get_request(1, "/big"),
  ])
  let _ = self.runs_until(data_total(65_535))
  self.send([get_request(5, "/ticks")])
  let _ = self.runs_until(frame => frame is Headers(stream_id=5, ..))
  let writes = self.smock.writes
  self.send([WindowUpdate(stream_id=0, increment=1_000_000)])
  self.smock.writes_past(writes)
  let reads = self.smock.reads
  self.send([get_request(7, "/late")])
  self.smock.reads_past(reads)
  @async.sleep(200)
}

///|
async test "nothing follows the GOAWAY that ends a connection for an error, a defence or a header block still open at the read timeout, while a DATA frame is being written: that frame goes out whole before it, and no more of the body, no delayed response, no event and no RST_STREAM comes after it; the requests that wait are in the Journal before the client reads again (#561)" {
  // docs/http2.md, Defences: "The connection's streams in progress end with
  // that GOAWAY, and the connection then closes [...]. A response still
  // waiting, for its delay or for the client's windows, goes no further, and
  // its request's Journal entry is committed then. A request still arriving
  // never reaches the Mocks." The same document, Streams that wait: "every
  // stream of a connection that closes" stops waiting at once, and "gets no
  // more of its response". What ends a connection so is under Connection
  // errors and Timeouts.
  //
  // The codes, as RFC 9113, section 7, numbers them: FRAME_SIZE_ERROR is 6,
  // ENHANCE_YOUR_CALM 11, PROTOCOL_ERROR 1 and NO_ERROR 0. The DATA frame
  // has 16,384 - 9 octets: "at most 16 KiB at a time, its DATA frame's
  // header included" (The output bound).
  let too_large : @http2.FrameHeader = {
    length: 16_385,
    ftype: @http2.frame_data,
    flags: 0,
    stream_id: 1,
  }
  let priority : @http2.Frame = Priority(stream_id=1, priority={
    exclusive: false,
    stream_dependency: 0,
    weight: 16,
  })
  // What the client sends to end each connection, once its requests wait.
  let cases : Array[(String, Array[@http2.Frame], Bytes)] = [
    // The request on stream 9 never ends: its read timeout passes after the
    // GOAWAY is queued.
    (
      "a frame that is too large, with a request still arriving",
      [get_request(9, "/item", end_stream=false)],
      too_large.encode(),
    ),
    ("101 PRIORITY frames", Array::make(101, priority), b""),
    (
      "HEADERS on a stream ID the client skipped",
      [get_request(3, "/item")],
      b"",
    ),
    (
      "a WINDOW_UPDATE of 0 on the connection",
      [WindowUpdate(stream_id=0, increment=0)],
      b"",
    ),
    (
      "a header block that never ends",
      [get_request(9, "/item", end_headers=false)],
      b"",
    ),
    ("a request to renegotiate TLS 1.2", [], renegotiation),
  ]
  let out = []
  for end in cases {
    let ports = flow_ports(["--read-timeout-ms", "300"])
    with_pipe_client(ports, client => {
      client.block_waiting()
      client.send(end.1, octets=end.2)
      ports.journaled(2)
      // Past the read timeout of 300 ms.
      @async.sleep(400)
      out.push("\{end.0}:")
      out.push(client.runs_until(_ => false))
    })
    // `/big` too, but not the request that was still arriving.
    out.push("\{ports.engine.journal_stats().entries} entries in the Journal")
  }
  inspect(
    out.join("\n"),
    content=(
      #|a frame that is too large, with a request still arriving:
      #|DATA 1: 1 frames, 16375 octets
      #|GOAWAY 6
      #|closed
      #|3 entries in the Journal
      #|101 PRIORITY frames:
      #|DATA 1: 1 frames, 16375 octets
      #|GOAWAY 11
      #|closed
      #|3 entries in the Journal
      #|HEADERS on a stream ID the client skipped:
      #|DATA 1: 1 frames, 16375 octets
      #|GOAWAY 1
      #|closed
      #|3 entries in the Journal
      #|a WINDOW_UPDATE of 0 on the connection:
      #|DATA 1: 1 frames, 16375 octets
      #|GOAWAY 1
      #|closed
      #|3 entries in the Journal
      #|a header block that never ends:
      #|DATA 1: 1 frames, 16375 octets
      #|GOAWAY 0
      #|closed
      #|3 entries in the Journal
      #|a request to renegotiate TLS 1.2:
      #|DATA 1: 1 frames, 16375 octets
      #|GOAWAY 1
      #|closed
      #|3 entries in the Journal
    ),
  )
}

///|
async test "a connection that an error ends while a DATA frame is being written, to a client that never reads again, closes at the write timeout (#561)" {
  // docs/http2.md, Timeouts: "`--write-timeout-ms` closes a connection that
  // takes nothing of what smock writes for that long". The request whose
  // body was being written is in the Journal once the connection has ended.
  let ports = flow_ports(["--write-timeout-ms", "500"])
  with_pipe_client(ports, client => {
    client.block_waiting()
    client.send([WindowUpdate(stream_id=0, increment=0)])
    ports.journaled(3)
    inspect(client.runs_until(_ => false), content="closed")
  })
}

///|
/// The octets of `n` PING frames, 17 each, as a client may go on sending
/// after the frames that end its connection.
fn pings(n : Int32) -> Bytes {
  let ping : @http2.Frame = Ping(
    payload=b"\x00\x00\x00\x00\x00\x00\x00\x07",
    ack=false,
  )
  ping.encode().repeat(n)
}

///|
async test "after the GOAWAY of a connection error, smock reads and discards what the client still sends, a request among it, and closes the connection a second after that GOAWAY is written, though another write held it up for longer than that (#563)" {
  // docs/http2.md, The close after a GOAWAY: smock "reads what the client
  // still sends and discards it, until the client closes the connection, or
  // for one second at most, and then closes. The second runs from when the
  // last of the frames smock sends, such as that GOAWAY, is written. What
  // smock discards gets no answer, and is neither counted nor logged." About a
  // second is what e2e's tests take it for: at least 800 ms, and less than 3
  // seconds.
  let ports = flow_ports([])
  with_pipe_client(ports, client => {
    client.block_waiting()
    client.send(
      [WindowUpdate(stream_id=0, increment=0), get_request(9, "/item")],
      octets=pings(2_000),
    )
    ports.journaled(2)
    // The GOAWAY waits for the write of a DATA frame, for more than a second.
    @async.sleep(1200)
    let held = client.runs_until(frame => frame is GoAway(..))
    let written = @async.now()
    // smock has read all of the first of these, and what came before it,
    // once the second goes out.
    client.send([], octets=pings(2_000))
    client.send([], octets=pings(1))
    let rest = client.runs_until(_ => false)
    let ms = @async.now() - written
    inspect(
      (
        $|\{held}
        $|\{rest}
        $|about a second after the GOAWAY: \{ms >= 800 && ms < 3000}
        $|writes of the client's still to go out: \{client.unsent.length()}
      ),
      content=(
        #|DATA 1: 1 frames, 16375 octets
        #|GOAWAY 1
        #|closed
        #|about a second after the GOAWAY: true
        #|writes of the client's still to go out: 0
      ),
    )
  })
  // `/big`, `/ticks` and `/late`, but not `/item`.
  inspect(ports.engine.journal_stats().entries, content="3")
}

///|
async test "a client that closes its side ends a connection that an error ends at once: after the GOAWAY, or before it while another write holds it up, and then the client still gets the GOAWAY (#563)" {
  // docs/http2.md, The close after a GOAWAY: smock reads what the client
  // sends "until the client closes the connection, or for one second at
  // most". The connection ends well before that second is over.
  let out = []
  let ended = async fn(client : PipeClient) {
    let written = @async.now()
    out.push(client.runs_until(_ => false))
    out.push("before a second is over: \{@async.now() - written < 800}")
  }
  with_pipe_client(flow_ports([]), client => {
    client.send([
      Settings(params=[], ack=false),
      WindowUpdate(stream_id=0, increment=0),
    ])
    out.push(client.runs_until(frame => frame is GoAway(..)))
    client.to_smock.close()
    ended(client)
  })
  let ports = flow_ports([])
  with_pipe_client(ports, client => {
    client.block_waiting()
    client.send([WindowUpdate(stream_id=0, increment=0)])
    // smock has handled that frame: the requests that wait have ended.
    ports.journaled(2)
    client.to_smock.close()
    @async.sleep(200)
    out.push(client.runs_until(frame => frame is GoAway(..)))
    ended(client)
  })
  inspect(
    out.join("\n"),
    content=(
      #|SETTINGS
      #|SETTINGS ACK
      #|GOAWAY 1
      #|closed
      #|before a second is over: true
      #|DATA 1: 1 frames, 16375 octets
      #|GOAWAY 1
      #|closed
      #|before a second is over: true
    ),
  )
}

///|
async test "a client that asks to renegotiate TLS 1.2 once a GOAWAY ends its connection gets no second one, and the connection closes at once: after that GOAWAY, or once it is written, when another write holds it up" {
  // docs/http2.md, The close after a GOAWAY: "A client that asks to
  // renegotiate TLS 1.2 meanwhile ends the wait: smock then closes the
  // connection at once". The GOAWAY before it is that of a connection error,
  // PROTOCOL_ERROR, 1, in the first connection. In the second it is that of
  // a header block still open at the read timeout, NO_ERROR, 0 (Timeouts),
  // which waits for the write of a DATA frame.
  let out = []
  let ended = async fn(client : PipeClient) {
    let start = @async.now()
    out.push(client.runs_until(_ => false))
    out.push("before a second is over: \{@async.now() - start < 800}")
  }
  with_pipe_client(flow_ports([]), client => {
    client.send([
      Settings(params=[], ack=false),
      WindowUpdate(stream_id=0, increment=0),
    ])
    out.push(client.runs_until(frame => frame is GoAway(..)))
    client.send([], octets=renegotiation)
    ended(client)
  })
  let ports = flow_ports(["--read-timeout-ms", "300"])
  with_pipe_client(ports, client => {
    client.block_waiting()
    client.send([get_request(9, "/item", end_headers=false)])
    // The read timeout has passed: the requests that wait have ended.
    ports.journaled(2)
    client.send([], octets=renegotiation)
    @async.sleep(200)
    out.push(client.runs_until(frame => frame is GoAway(..)))
    ended(client)
  })
  inspect(
    out.join("\n"),
    content=(
      #|SETTINGS
      #|SETTINGS ACK
      #|GOAWAY 1
      #|closed
      #|before a second is over: true
      #|DATA 1: 1 frames, 16375 octets
      #|GOAWAY 0
      #|closed
      #|before a second is over: true
    ),
  )
}

///|
async test "the answer to a key update that a read leaves while another write waits for the client goes out after that write, and counts as queued output: within 16 KiB smock reads on, and past it smock reads no more until that write is done; a stream that gets window meanwhile sends no more than the two leave of the 16 KiB, so smock reads on" {
  // docs/running.md, HTTPS: smock sends the answer "without waiting for
  // anything else from the client". docs/http2.md, The output bound: "Once
  // the output smock has queued for the connection, and not yet written,
  // passes 16 KiB, smock writes it before it reads the client's next frame.
  // That output is everything smock sends". Of the 16,384 octets, a DATA frame
  // of 509 and the answer, 17, leave the stream in the second connection a
  // DATA frame of 15,858, its header of 9 included ("at most 16 KiB at a time,
  // its DATA frame's header included").
  let out = []
  with_pipe_client(flow_ports([]), client => {
    // Stream 1 takes all of the connection window, and waits.
    client.send([
      Settings(
        params=[(@http2.settings_initial_window_size, 1_000_000)],
        ack=false,
      ),
      get_request(1, "/big"),
    ])
    let _ = client.runs_until(data_total(65_535))
    // A DATA frame of 9 + 500 octets, which the client does not read yet.
    let writes = client.smock.writes
    client.send([WindowUpdate(stream_id=0, increment=500)])
    client.smock.writes_past(writes)
    let reads = client.smock.reads
    client.send([], octets=key_update)
    client.smock.reads_past(reads)
    out.push("while 509 octets wait, smock reads on, then:")
    out.push(client.runs_until(frame => frame is Ping(ack=false, ..)))
    // A DATA frame as large as the bound, 16,384 octets.
    let writes = client.smock.writes
    client.send([WindowUpdate(stream_id=0, increment=1_000_000)])
    client.smock.writes_past(writes)
    let reads = client.smock.reads
    client.send([], octets=key_update)
    client.send([Ping(payload=b"\x00\x00\x00\x00\x00\x00\x00\x01", ack=false)])
    @async.sleep(200)
    out.push(
      "while 16384 octets wait, smock reads on: \{client.smock.reads > reads}, then:",
    )
    out.push(client.runs_until(frame => frame is Ping(ack=false, ..)))
    // How many DATA frames come before it depends on when smock reads the
    // PING.
    let rest = client.runs_until(frame => frame is Ping(ack=true, ..))
    out.push("then the PING is acknowledged: \{rest.has_suffix("PING ACK")}")
  })
  with_pipe_client(flow_ports([]), client => {
    // Stream 1 takes all of the connection window, and waits; stream 3 waits
    // behind it, once its HEADERS are read.
    client.send([
      Settings(
        params=[(@http2.settings_initial_window_size, 1_000_000)],
        ack=false,
      ),
      get_request(1, "/big"),
    ])
    let _ = client.runs_until(data_total(65_535))
    client.send([get_request(3, "/big")])
    let _ = client.runs_until(frame => frame is Headers(stream_id=3, ..))
    @async.sleep(200)
    // Stream 1's DATA frame of 9 + 500 octets, which the client does not read
    // yet, then the answer. Stream 1 waits again, behind stream 3.
    let writes = client.smock.writes
    client.send([WindowUpdate(stream_id=0, increment=500)])
    client.smock.writes_past(writes)
    let reads = client.smock.reads
    client.send([], octets=key_update)
    client.smock.reads_past(reads)
    // Stream 3 is woken, and queues its DATA behind both. A frame that smock
    // does not reply to then shows whether it reads on.
    let reads = client.smock.reads
    client.send([WindowUpdate(stream_id=0, increment=1_000_000)])
    client.smock.reads_past(reads)
    let reads = client.smock.reads
    client.send([WindowUpdate(stream_id=3, increment=1)])
    client.smock.reads_past(reads)
    out.push("while stream 3's DATA waits behind both, smock reads on, then:")
    out.push(client.runs_until(frame => frame is Data(stream_id=3, ..)))
  })
  inspect(
    out.join("\n"),
    content=(
      #|while 509 octets wait, smock reads on, then:
      #|DATA 1: 1 frames, 500 octets
      #|PING
      #|while 16384 octets wait, smock reads on: false, then:
      #|DATA 1: 1 frames, 16375 octets
      #|PING
      #|then the PING is acknowledged: true
      #|while stream 3's DATA waits behind both, smock reads on, then:
      #|DATA 1: 1 frames, 500 octets
      #|PING
      #|DATA 3: 1 frames, 15849 octets
    ),
  )
}

///|
async test "the answer to a key update on an idle connection goes out at once, and the key update does not restart the idle timeout" {
  // docs/running.md, HTTPS: "smock sends it without waiting for anything else
  // from the client, even on an idle connection". docs/http2.md, Timeouts: the
  // idle timeout "applies to a connection with no stream in progress. [...] A
  // new stream restarts it", and a key update is none. Past it, "the
  // connection gets GOAWAY `NO_ERROR`", which is 0. Were it to run again from
  // the key update, it would pass at 6 seconds, not at 4.
  with_pipe_client(flow_ports(["--idle-timeout-ms", "4000"]), client => {
    let start = @async.now()
    client.send([Settings(params=[], ack=false)])
    let opening = client.runs_until(frame => frame is Settings(ack=true, ..))
    @async.sleep(2000)
    client.send([], octets=key_update)
    let answered = client.runs_until(frame => frame is Ping(..))
    let answered_ms = @async.now() - start
    let rest = client.runs_until(frame => frame is GoAway(..))
    let ms = @async.now() - start
    inspect(
      (
        $|\{opening}
        $|\{answered}
        $|before the idle timeout: \{answered_ms < 3800}
        $|\{rest}
        $|at the idle timeout: \{ms >= 3800 && ms < 5800}
      ),
      content=(
        #|SETTINGS
        #|SETTINGS ACK
        #|PING
        #|before the idle timeout: true
        #|GOAWAY 0
        #|at the idle timeout: true
      ),
    )
  })
}

///|
async test "the answer to a key update once a GOAWAY ends the connection goes out too: before that GOAWAY when another write holds it up, and after it; one that the client does not read keeps the connection open no longer than a second" {
  // docs/running.md, HTTPS: smock sends the answer "without waiting for
  // anything else from the client". Over TLS it is no HTTP/2 frame, of which
  // none follows that GOAWAY. docs/http2.md, The close after a GOAWAY: smock
  // reads what the client still sends "until the client closes the
  // connection, or for one second at most, and then closes".
  //
  // The GOAWAY is that of a header block still open at the read timeout,
  // NO_ERROR, 0 (Timeouts), in the first connection, and that of a connection
  // error, PROTOCOL_ERROR, 1, in the second. serve_http2's doc: a connection
  // whose write timed out cannot be written to.
  let out = []
  let ports = flow_ports(["--read-timeout-ms", "300"])
  with_pipe_client(ports, client => {
    client.block_waiting()
    client.send([get_request(9, "/item", end_headers=false)])
    // The read timeout has passed: the requests that wait have ended.
    ports.journaled(2)
    client.send([], octets=key_update)
    @async.sleep(200)
    out.push(client.runs_until(frame => frame is GoAway(..)))
  })
  with_pipe_client(flow_ports([]), client => {
    client.send([
      Settings(params=[], ack=false),
      WindowUpdate(stream_id=0, increment=0),
    ])
    out.push(client.runs_until(frame => frame is GoAway(..)))
    let written = @async.now()
    client.send([], octets=key_update)
    out.push(client.runs_until(frame => frame is Ping(..)))
    let writes = client.smock.writes
    client.send([], octets=key_update)
    client.smock.writes_past(writes)
    let ended = @async.with_timeout_opt(patience_ms, () => {
      while client.smock.writable is None {
        @async.sleep(5)
      }
    })
    guard ended is Some(_) else { fail("smock did not end the connection") }
    let ms = @async.now() - written
    out.push("about a second after the GOAWAY: \{ms >= 800 && ms < 3000}")
    out.push(
      "can still be written to: \{client.smock.writable.unwrap_or(true)}",
    )
    out.push(client.runs_until(_ => false))
  })
  inspect(
    out.join("\n"),
    content=(
      #|DATA 1: 1 frames, 16375 octets
      #|PING
      #|GOAWAY 0
      #|SETTINGS
      #|SETTINGS ACK
      #|GOAWAY 1
      #|PING
      #|about a second after the GOAWAY: true
      #|can still be written to: false
      #|closed
    ),
  )
}
