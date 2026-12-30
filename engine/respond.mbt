// A matched Stub's response: the pick of one of its responses, and its
// plan, as written or rendered from its templates for the request.
// Templates were parsed when the definitions were loaded or the Stub was
// added; here they are only rendered.

///|
/// A template that could not be rendered for a request: a JSON Pointer to
/// the field, within the Stub, and what went wrong. The client then gets
/// a 500, and the Journal entry records it.
#derive(Debug, Eq)
pub(all) struct TemplateError {
  at : String
  message : String
}

///|
/// The `TemplateError` schema of the Admin API document.
pub impl ToJson for TemplateError with fn to_json(self) {
  { "at": Json::string(self.at), "message": Json::string(self.message) }
}

///|
/// What the pick's generator is seeded with, XOR the request's one draw. It
/// differs from the helpers' constant, so the pick, the Fault decisions and
/// the helpers each draw their own numbers.
let pick_mask : UInt64 = 0xE7037ED1A0B428DB

///|
/// The pick, a step of the match decision: the index, among the `responses`
/// of `ordinary`, of the one a matched request whose one draw is `draw`
/// gets. `ordinary` is what the matched Stub serves.
///
/// The pick draws from a generator of its own, seeded with `draw` XOR
/// `pick_mask`: a number below the sum of the weights, by rejection
/// sampling, as `fake.pick` does. It takes the response whose share of the
/// running total holds that number, in the order written. A Stub with
/// `response` takes no pick and draws nothing: `None`, for its one
/// response.
fn pick_response(ordinary : @definitions.Ordinary, draw : UInt64) -> Int32? {
  guard ordinary.total_weight is Some(total) else { return None }
  let mut n = @prng.Generator(draw ^ pick_mask)
    .below(total.to_uint64())
    .to_int()
  let responses = ordinary.responses
  for i in 0..<responses.length() {
    let weight = responses[i].weight
    if n < weight {
      return Some(i)
    }
    n -= weight
  }
  // `total` is the sum of the weights, so the loop has returned.
  abort("the pick ran past the last response")
}

///|
/// Rendering and planning, a step of the match decision: the plan of
/// `response`, one of a Stub's responses, for the request `incoming`,
/// without Faults. What the response sends is kept as written, or rendered
/// from its templates (`Templates::render`), and is planned by the kind of
/// its body:
///
/// - bytes are sent as they are, or, when the response serves byte ranges,
///   as the request's Range field asks;
/// - Server-Sent Events are streamed;
/// - an LLM reply is written in its API's wire form (`llm_body`).
///
/// The reply to a gRPC call, when `grpc` is true, gets the plan's gRPC
/// part: the status, message, trailing metadata and error details of the
/// response's `grpc`, `OK` with none of them without one, and what was
/// encoded when the files were loaded, if it was.
///
/// The templates render in one rendering for the request: `context`, the
/// one that the Stub's writes left, or, without one, the request's first
/// rendering, which `response_context` makes from the other arguments. A
/// response as written makes none.
///
/// Raises `RenderError` when a template cannot be rendered, a rule across
/// rendered values is broken, or an LLM reply is over the size bound: the
/// request then gets `content_failed`.
fn plan_response(
  response : @definitions.Response,
  incoming : Incoming,
  context : @template.Context?,
  mock : @definitions.Mock,
  store : SessionStore,
  now~ : Int64,
  draw~ : UInt64,
  grpc~ : Bool,
) -> ResponsePlan raise @template.RenderError {
  // Room for the fields that byte ranges add after the response's, or for
  // the Content-Type and the request-id field of an LLM reply, and for the
  // Smock-Mock field the Default Mock adds.
  let room = match response.content {
    Written({ body: Llm(_, _), .. }) | Templated({ body: Llm(_, _), .. }) => 3
    _ => if response.serves_ranges { 3 } else { 2 }
  }
  let (headers, content, reply) = match response.content {
    Written({ headers: fields, body, grpc, }) => {
      let headers = Array(capacity=fields.length() + room)
      for i in 0..<fields.length() {
        headers.push(fields[i])
      }
      (headers, body, grpc)
    }
    Templated(templates) => {
      let context = match context {
        Some(context) => context
        None => response_context(response, incoming, mock, store, now~, draw~)
      }
      let headers = Array(capacity=templates.headers.length() + room)
      let (body, reply) = templates.render(context, headers, grpc~)
      (headers, body, reply)
    }
  }
  let body : Body = match content {
    Bytes(bytes) => {
      if response.serves_ranges {
        return range_response(response.status, headers, bytes, incoming.request)
      }
      Bytes(bytes)
    }
    Events(events) => {
      set_content_type(headers, "text/event-stream")
      Events(events)
    }
    Llm(reply, strings) =>
      llm_body(reply, strings, headers, incoming, now~, draw~)
  }
  {
    status: response.status,
    headers,
    body,
    delay_ms: 0,
    fault: None,
    grpc: if grpc {
      Some(
        match reply {
          None => { ..grpc_ok, encoded: response.encoded, }
          Some({ status, message, trailers, details, encoded_status, }) =>
            {
              status,
              message,
              trailers,
              encoded: response.encoded,
              details,
              encoded_status,
              own: false,
            }
        },
      )
    } else {
      None
    },
  }
}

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
/// Gives `headers` the Content-Type `media_type`, which a kind of body sets
/// whatever the Stub gives: it comes first, in place of every Content-Type
/// field, and the other fields follow in order. It needs room for one field
/// more only when `headers` has no Content-Type.
fn set_content_type(
  headers : Array[(String, String)],
  media_type : String,
) -> Unit {
  let mut kept = 0
  for i in 0..<headers.length() {
    let field = headers[i]
    if !is_name(field.0, "content-type") {
      headers[kept] = field
      kept += 1
    }
  }
  headers.truncate(kept)
  headers.insert(0, ("Content-Type", media_type))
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

///|
/// The first rendering for the request `incoming` to `mock`, when it is that
/// of `response`, since the Stub wrote nothing: `first_context` over what
/// `store` holds for the request's Session. Each part of the state is looked
/// up only when a template of the response reads it.
fn response_context(
  response : @definitions.Response,
  incoming : Incoming,
  mock : @definitions.Mock,
  store : SessionStore,
  now~ : Int64,
  draw~ : UInt64,
) -> @template.Context {
  let vars = if response.reads_variables {
    store.variables_of(mock.name, incoming.session)
  } else {
    None
  }
  let copies = if response.reads_data {
    store.copy_values(mock.name, incoming.session)
  } else {
    None
  }
  first_context(incoming, mock, now~, draw~, vars~, copies~)
}

///|
/// The first rendering for the request `incoming` to `mock`, received at
/// `now` (milliseconds since the Unix epoch), whose one draw is `draw`: its
/// helpers draw from the request's helper generator, made from `draw`,
/// `vars.NAME` reads `vars`, and `data.NAME` reads the copy in `copies`, or
/// else the bucket's initial value, each by name. Every rendering for the
/// request that follows from it reads the same data.
fn first_context(
  incoming : Incoming,
  mock : @definitions.Mock,
  now~ : Int64,
  draw~ : UInt64,
  vars~ : Map[String, Json]?,
  copies~ : Map[String, Json]?,
) -> @template.Context {
  @template.Context::new(
    template_input(incoming),
    now~,
    rand=@template.helper_generator(draw),
    vars?,
    data=mock.initial_data,
    copies?,
  )
}

///|
/// The request as templates see it.
fn template_input(incoming : Incoming) -> @template.Input {
  {
    meth: incoming.request.meth,
    path: incoming.path,
    query: incoming.query_parameters(),
    headers: incoming.request.headers,
    body: incoming.request.body,
  }
}

///|
/// The fixed `grpc-message` of smock's own INTERNAL to a gRPC call whose
/// Stub's template could not be rendered, or whose rendered reply or error
/// details do not fit their types, which the server finds when it encodes
/// them.
pub let template_failed_message : String = "template failed"

///|
/// A response of smock's own that says what went wrong: `status`, with
/// `body` in compact JSON, as `application/json`, and no delay or Fault.
fn json_failure(status : Int32, body : Json) -> ResponsePlan {
  {
    status,
    headers: [("Content-Type", "application/json")],
    body: Bytes(@template.compact_json_bytes(body)),
    delay_ms: 0,
    fault: None,
    grpc: None,
  }
}

///|
/// smock's own answer to a gRPC call whose Stub could not serve its
/// content: the gRPC status `status`, with the fixed ASCII `message`, such
/// as `template failed`, which the server sends as Trailers-Only, and no
/// delay or Fault. smock's own HTTP answers never reach a gRPC call: the
/// HTTP status is 200, as gRPC sends every answer, and there is no body and
/// no header field, so that the answer has no initial metadata. The
/// Journal entry records `status` as the call's gRPC status, and the
/// content error, if any, says why.
fn grpc_failure(status : @grpc.Status, message : String) -> ResponsePlan {
  {
    status: 200,
    // Room for the Smock-Mock field the Default Mock adds.
    headers: Array(capacity=1),
    body: Bytes(b""),
    delay_ms: 0,
    fault: None,
    grpc: Some({ ..grpc_ok, status, message: Some(message), own: true, }),
  }
}
