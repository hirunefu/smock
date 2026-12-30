// The kinds of response body: given inline, from a body file, as JSON, as
// Server-Sent Events, or as an LLM reply, whose types and reader are in
// llm.mbt. How each kind is read and rendered is here; the engine plans what
// is rendered.

///|
/// The body of a response, by the field that gives it.
#derive(Debug, Eq)
pub enum BodyTemplate {
  /// `bodyFile` with `template` off: its bytes, which need not be text.
  Bytes(Bytes)
  /// `body`, `json`, or `bodyFile` with `template` on. A text is escaped by
  /// the media type of the response's `Content-Type`. No body is an empty
  /// text.
  Value(ValueTemplate)
  /// `events`: Server-Sent Events, streamed one after another.
  Events(ReadOnlyArray[EventTemplate])
  /// `llm`: an LLM reply, written in its API's wire form for each request.
  Llm(LlmReply, LlmTemplates)
}

///|
/// A value given as text or as JSON.
#derive(Debug, Eq)
pub enum ValueTemplate {
  Text(@template.Text)
  /// Sent as compact JSON.
  Json(@template.Structured)
}

///|
/// A Server-Sent Event of a response.
#derive(Debug, Eq)
pub struct EventTemplate {
  /// How long to wait before writing the event, in milliseconds.
  delay_ms : Int32
  /// The event type.
  event : @template.Text?
  /// The event ID.
  id : @template.Text?
  /// `data`, which may give several lines, or `json`, sent as one line.
  data : ValueTemplate
}

///|
/// The body of a response, once rendered.
#derive(Debug, Eq)
pub enum RenderedBody {
  Bytes(Bytes)
  Events(ReadOnlyArray[SseEvent])
  /// An LLM reply and its strings.
  Llm(LlmReply, @llm.Strings)
}

///|
/// One Server-Sent Event of a response.
#derive(Debug, Eq)
pub struct SseEvent {
  /// How long to wait before writing the event, in milliseconds: after the
  /// previous event, or after the head for the first one.
  delay_ms : Int32
  /// The event type, one line.
  event : String?
  /// The event ID, one line without NUL characters.
  id : String?
  /// The data, which may span several lines.
  data : String
}

///|
/// An event with these fields: one of an LLM reply's stream.
pub fn SseEvent::SseEvent(
  delay_ms~ : Int32,
  event~ : String?,
  id~ : String?,
  data~ : String,
) -> SseEvent {
  { delay_ms, event, id, data, }
}

///|
/// Why a gRPC Stub gives no body as text.
let replies_with_json : String = "its reply message is json, which smock encodes with the method's output type"

///|
/// The members of a response that give its body, at most one of them, in the
/// order messages list them. Beside each is what `response_members` says,
/// which has them too.
let response_bodies : Map[String, String?] = {
  "body": Some(replies_with_json),
  "bodyFile": Some(replies_with_json),
  "json": None,
  "events": Some("a unary call gets one reply message, not an event stream"),
  "llm": Some("an LLM reply is written in an LLM API's HTTP wire form"),
}

///|
/// Reads `value`, the member `key` of a response, at `at`, when it is one of
/// `response_bodies`: returns what reads its templates, or `None` when it is
/// no body. `templated` is whether the response has `template` on.
fn File::read_body(
  self : File,
  key : String,
  value : Json,
  at : String,
  templated~ : Bool,
) -> ((TemplateReader) -> BodyTemplate)? {
  guard response_bodies.contains(key) else { return None }
  match key {
    "body" => {
      let text = self.string(at, value).unwrap_or("")
      Some(reader => reader.body(text, at))
    }
    "bodyFile" => {
      let bytes = self.read_body_file(at, value)
      Some(reader => reader.body_file(bytes, at))
    }
    "json" => Some(reader => Value(Json(reader.json(value, at))))
    "events" => Some(self.read_events(at, value))
    "llm" => Some(self.read_llm(at, value, templated~))
    _ => None
  }
}

///|
/// Reads the Server-Sent Events of a response, the value `json` at
/// `pointer`.
fn File::read_events(
  self : File,
  pointer : String,
  json : Json,
) -> (TemplateReader) -> BodyTemplate {
  let events : Array[(TemplateReader) -> EventTemplate] = []
  for i, event in self.array(pointer, json) {
    let event_pointer = child_pointer(pointer, i.to_string())
    guard event is Object(fields) else {
      self.error(event_pointer, "must be an object")
      continue
    }
    let mut delay_ms = 0
    let mut event_type = None
    let mut id = None
    let mut data : (TemplateReader) -> ValueTemplate = _ => Text(broken_text)
    for key, value in fields {
      let field = child_pointer(event_pointer, key)
      match key {
        "delay" => delay_ms = self.read_milliseconds(field, value).unwrap_or(0)
        "event" =>
          event_type = self.string_without(
            field, value, "\r\n", "must be one line",
          )
        "id" =>
          id = self.string_without(
            field, value, "\u{0}\r\n", "must be one line without NUL characters",
          )
        "data" => {
          let text = self.string(field, value).unwrap_or("")
          data = reader => Text(reader.text(text, field, EventData))
        }
        "json" => data = reader => Json(reader.json(value, field))
        _ => self.unknown_field(field)
      }
    }
    match (fields.contains("data"), fields.contains("json")) {
      (true, true) =>
        self.error(
          event_pointer, "has \"data\" and \"json\"; give exactly one of them",
        )
      (false, false) => self.error(event_pointer, "needs \"data\" or \"json\"")
      _ => ()
    }
    events.push(reader => {
      let line = (text : String?, key : String) => {
        text.map(text => {
          reader.text(text, child_pointer(event_pointer, key), EventLine)
        })
      }
      let event = line(event_type, "event")
      let id = line(id, "id")
      { delay_ms, event, id, data: data(reader), }
    })
  }
  reader => {
    Events(ReadOnlyArray::from_iter(events.iter().map(event => event(reader))))
  }
}

///|
/// Renders the body in `context`.
///
/// Raises `RenderError` when a template cannot be rendered, or when a tool
/// call's rendered id is an earlier call's.
fn BodyTemplate::render(
  self : BodyTemplate,
  context : @template.Context,
) -> RenderedBody raise @template.RenderError {
  match self {
    Bytes(bytes) => Bytes(bytes)
    Value(Text(text)) => Bytes(@utf8.encode(text.render(context)))
    Value(Json(json)) => Bytes(json.render(context))
    Events(events) => Events(events.map(event => event.render(context)))
    Llm(reply, templates) => Llm(reply, templates.render(context))
  }
}

///|
/// Renders `text` in `context`, or gives `None` for a field left out.
fn render_given(
  text : @template.Text?,
  context : @template.Context,
) -> String? raise @template.RenderError {
  match text {
    Some(text) => Some(text.render(context))
    None => None
  }
}

///|
/// Renders the event in `context`, whose clock its delay moves on.
fn EventTemplate::render(
  self : EventTemplate,
  context : @template.Context,
) -> SseEvent raise @template.RenderError {
  context.advance(self.delay_ms)
  let event = render_given(self.event, context)
  let id = render_given(self.id, context)
  let data = match self.data {
    Text(text) => text.render(context)
    Json(json) => @utf8.decode_lossy(json.render(context))
  }
  { delay_ms: self.delay_ms, event, id, data, }
}
