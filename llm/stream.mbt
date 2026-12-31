///|
/// The events of one stream as they are added, with the bytes they take as
/// they are sent, counted as each one is added.
priv struct Stream {
  /// The events so far, in the order they are sent.
  events : Array[Event]
  /// The bytes of UTF-8 the events so far take as they are sent.
  mut bytes : Int32
  /// Whether an event has taken the `first` wait slot.
  mut started : Bool
  /// What completes the closing event, the stream's last, with its waits, or
  /// `None` when no event depends on them: given the milliseconds the stream
  /// waited, the event's new data, or `None` when it stays as written.
  mut closing : ((Int64) -> String?)?
}

///|
/// A new stream, with no event.
fn Stream::new() -> Stream {
  { events: [], bytes: 0, started: false, closing: None, }
}

///|
/// Makes room for `count` events, so that adding that many grows nothing.
fn Stream::make_room(self : Stream, count : Int32) -> Unit {
  self.events.reserve_capacity(count)
}

///|
/// The room that a capacity or a size hint asks for: `count`, `each` for
/// each of `more`, and `fixed`, all 0 or more, with `more` 0 and `each` 1
/// unless given. They are added in Int64, so that the sum never wraps below
/// 0, where core's Array and StringBuilder abort, and a sum that passes the
/// largest Int32 is held at it. An array or a builder grows past its room,
/// so the room only saves growing.
fn room(
  count : Int32,
  more~ : Int32 = 0,
  each~ : Int32 = 1,
  fixed~ : Int32,
) -> Int32 {
  (count.to_int64() + more.to_int64() * each.to_int64() + fixed.to_int64())
  .min(0x7FFFFFFFL)
  .to_int()
}

///|
/// Adds the event of type `event`, or of none, whose data is `data`, with
/// the wait slot `wait`, and counts the bytes it takes as it is sent: its
/// `event:` line when it has a type, its one `data:` line and the blank
/// line after them. A type is ASCII.
fn Stream::push(
  self : Stream,
  wait : WaitSlot,
  event : String?,
  data : String,
) -> Unit {
  // `data: `, the line feed after it and the blank line.
  let mut bytes = 8 + utf8_length(data)
  if event is Some(name) {
    // `event: ` and the line feed after it.
    bytes += 8 + name.length()
  }
  self.bytes += bytes
  self.events.push({ wait, event, data, })
}

///|
/// A stream takes more than `max_reply_bytes`. It is not to be sent, so
/// nothing more of it is written.
priv suberror PastBound

///|
/// Raises `PastBound` when the events so far, with `more` bytes of events
/// that are not written yet, none by default, take more than
/// `max_reply_bytes`. The stream is then over: the count is only compared
/// with the bound.
fn Stream::check_bound(
  self : Stream,
  more~ : Int64 = 0L,
) -> Unit raise PastBound {
  if self.bytes.to_int64() + more > max_reply_bytes.to_int64() {
    self.bytes = max_reply_bytes + 1
    raise PastBound
  }
}

///|
/// Whether the events so far take more than `max_reply_bytes`.
fn Stream::over(self : Stream) -> Bool {
  self.bytes > max_reply_bytes
}

///|
/// The reply of the stream, with the request-id header field `request_id`.
fn Stream::reply(self : Stream, request_id : (String, String)) -> Reply {
  {
    content_type: "text/event-stream",
    request_id,
    body: Events(self.events),
    closing: self.closing,
    over: self.over(),
  }
}

///|
/// The bytes of UTF-8 that `text` takes, valid UTF-16 as compact JSON
/// gives it: 1 for a code unit below U+0080, 2 below U+0800, 2 for each
/// surrogate of a pair, and 3 for any other.
fn utf8_length(text : String) -> Int32 {
  let mut length = text.length()
  for i in 0..<text.length() {
    let unit = text[i].to_int()
    if unit >= 0x80 {
      length += if unit < 0x800 || (unit >= 0xD800 && unit < 0xE000) {
        1
      } else {
        2
      }
    }
  }
  length
}

///|
/// The slot of an event that carries a piece: `first` for the first one,
/// `interval` for each later one.
fn Stream::piece_wait(self : Stream) -> WaitSlot {
  if self.started {
    Interval
  } else {
    self.started = true
    First
  }
}

///|
/// The slot of an event that closes the reply: none after a piece, and
/// `first` for the first closing event of a reply with no piece, so that
/// such a reply waits once before it ends.
fn Stream::closing_wait(self : Stream) -> WaitSlot {
  if self.started {
    NoWait
  } else {
    self.started = true
    First
  }
}
