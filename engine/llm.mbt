// LLM replies: a reply written in its API's wire form, whole or as a stream
// of Server-Sent Events, with the waits between them.

///|
/// The body of the LLM reply `reply`, with the strings `strings`, in its
/// API's wire form, for the request `incoming`: with Content-Type the one
/// that form takes, which `headers` gets, its model read from the request's
/// JSON body unless it gives its own, its time `now`, and its ids drawn
/// from the request's ids generator, made from `draw`. `headers` gets its
/// request-id field too, unless it has one of that name. A stream's events
/// wait as its `timing` says, the waits drawn from the request's waits
/// generator, made from `draw` too.
///
/// Raises `RenderError` at the `llm` field when the reply takes more than
/// `@llm.max_reply_bytes` once encoded: its waits are then not drawn.
fn llm_body(
  reply : @definitions.LlmReply,
  strings : @llm.Strings,
  headers : Array[(String, String)],
  incoming : Incoming,
  now~ : Int64,
  draw~ : UInt64,
) -> Body raise @template.RenderError {
  let { declaration, timing, pointer, } = reply
  let reply = @llm.reply(
    declaration,
    strings,
    request=incoming.body_json(),
    now~,
    ids=@llm.ids_generator(draw),
  )
  if reply.check_size() is Err(message) {
    raise @template.RenderError(at=pointer, message~)
  }
  set_content_type(headers, reply.content_type)
  add_unless_given(headers, reply.request_id)
  match reply.body {
    Json(json) => Bytes(json)
    Events(events) => {
      let waits = draw_waits(events, timing, draw)
      reply.complete(waits)
      Events(sse_events(events, waits))
    }
  }
}

///|
/// What the seed of the waits generator is XORed with, the request's one
/// draw: a constant of its own, so that the waits draw another sequence
/// than the pick, the Fault decisions, the helpers and the ids made from
/// the same draw.
let waits_mask : UInt64 = 0x589965CC75374CC3

///|
/// The waits of a stream none of whose events waits: none at all.
let no_waits : FixedArray[Int32] = []

///|
/// The waits of the events of an LLM reply's stream, in milliseconds, one
/// per event in order, for a request whose one draw is `draw`. An event
/// whose wait slot is `first` waits a wait drawn from `timing.first`, one
/// whose slot is `interval` a wait drawn from `timing.interval`, and any
/// other none. Each wait is drawn on its own, in order, with the delay
/// Fault's sampler, from the request's waits generator, seeded with `draw`
/// XOR `waits_mask`. A wait that `timing` leaves out is none and draws
/// nothing. A reply without `timing` draws nothing at all, and its waits
/// are `no_waits`.
fn draw_waits(
  events : Array[@llm.Event],
  timing : @definitions.LlmTiming,
  draw : UInt64,
) -> FixedArray[Int32] {
  if timing.first is None && timing.interval is None {
    return no_waits
  }
  let waits = FixedArray::make(events.length(), 0)
  let generator = @prng.Generator(draw ^ waits_mask)
  for i in 0..<events.length() {
    let distribution = match events[i].wait {
      NoWait => None
      First => timing.first
      Interval => timing.interval
    }
    if distribution is Some(distribution) {
      waits[i] = sample(distribution, generator)
    }
  }
  waits
}

///|
/// The Server-Sent Events of an LLM reply's stream, in order, as an `events`
/// response sends them: each one's type and data, with no ID, after its
/// wait in `waits`, in milliseconds, or at once when `waits` is empty.
fn sse_events(
  events : Array[@llm.Event],
  waits : FixedArray[Int32],
) -> ReadOnlyArray[@definitions.SseEvent] {
  let waited = waits.length() > 0
  let out = Array(capacity=events.length())
  for i in 0..<events.length() {
    let event = events[i]
    out.push(
      @definitions.SseEvent(
        delay_ms=if waited { waits[i] } else { 0 },
        event=event.event,
        id=None,
        data=event.data,
      ),
    )
  }
  ReadOnlyArray::from_array(out)
}

///|
/// Adds `field`, whose name is in lower case, after the fields of
/// `headers`, unless one of them has its name, in any case: a field the
/// Stub gives then takes its place.
fn add_unless_given(
  headers : Array[(String, String)],
  field : (String, String),
) -> Unit {
  for i in 0..<headers.length() {
    if is_name(headers[i].0, field.0) {
      return
    }
  }
  headers.push(field)
}
