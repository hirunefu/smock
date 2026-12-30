// A Stub's response and what it sends. A value as written is a template
// that inserts nothing, so a response has one form, `Templates`, and one way
// from it to what is sent, `Templates::render`. With `template` off, it is
// taken once, when the definition set is loaded or the Stub is added, and
// what it gives is kept, so that a request renders nothing.

///|
/// A Stub's response.
#derive(Debug, Eq)
pub struct Response {
  status : Int32
  /// What the response sends beside its status.
  content : Content
  /// Whether the response serves single byte ranges of its body to Range
  /// requests: it is not a template, its status is 200, its body comes from
  /// a body file, and its headers give neither `Content-Range` nor
  /// `Accept-Ranges`.
  serves_ranges : Bool
  /// Whether one of the response's templates reads Variables, as
  /// `vars.NAME`: only then does its rendering look them up.
  reads_variables : Bool
  /// Whether one of the response's templates reads Data buckets, as
  /// `data.NAME`: only then does its rendering look up the Session's copies
  /// of them.
  reads_data : Bool
  /// The reply message of a gRPC Stub's response without templates: its
  /// `json`, or an empty message without one, encoded with the method's
  /// output type when the files were loaded. `None` for an HTTP Stub's
  /// response, for a templated one, whose message is encoded once rendered,
  /// and for an error, whose reply has no message.
  encoded : EncodedMessage?
}

///|
/// A response that sends nothing: what one that cannot be read leaves.
let no_response : Response = {
  status: 0,
  content: Written({
    headers: ReadOnlyArray::from_array([]),
    body: Bytes(b""),
    grpc: None,
  }),
  serves_ranges: false,
  reads_variables: false,
  reads_data: false,
  encoded: None,
}

///|
/// What a response sends beside its status, by its `template`.
#derive(Debug, Eq)
pub enum Content {
  /// Off: as written, the same for every request.
  Written(Rendered)
  /// On: templates, rendered for each request.
  Templated(Templates)
}

///|
/// The templates of a response.
#derive(Debug, Eq)
pub struct Templates {
  /// The header fields, in the order written. A header given an array has
  /// one field per value, in array order. A `json` body adds
  /// `Content-Type: application/json` at the end unless one is given, and
  /// `Content-Type` inserts nothing. A gRPC Stub's are its reply's initial
  /// metadata: their names are in lower case, a `json` reply adds none, and
  /// a value of a `-bin` field as written is held without its base64
  /// padding.
  headers : ReadOnlyArray[(String, @template.Text)]
  body : BodyTemplate
  /// A gRPC Stub's `grpc`. `None` without one, so for every HTTP Stub's
  /// response: a gRPC Stub's reply then ends with `OK` and no message.
  grpc : GrpcTemplates?
}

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
/// What a response with `template` off sends beside its status, rendered
/// once and kept.
#derive(Debug, Eq)
pub struct Rendered {
  /// The header fields, or a gRPC reply's initial metadata.
  headers : ReadOnlyArray[(String, String)]
  body : RenderedBody
  /// How a gRPC Stub's reply ends, when it gives `grpc`.
  grpc : GrpcReply?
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
/// Whether the reply ends with a status other than `OK`: an error, which
/// has no reply message.
fn Response::is_grpc_error(self : Response) -> Bool {
  match self.content {
    Written({ grpc: Some({ status, .. }), .. })
    | Templated({ grpc: Some({ status, .. }), .. }) => !(status is Ok)
    _ => false
  }
}

///|
/// Renders the response in `context`, in the order the helpers draw: its
/// header values, its body, then the message, trailing metadata and details
/// of a gRPC reply. The header fields go at the end of `headers`, a list of
/// the caller's; the body and how a gRPC reply ends are returned. `grpc`
/// says that the response is a gRPC Stub's, whose header fields are
/// metadata.
///
/// Raises `RenderError` when a template cannot be rendered, when gRPC
/// metadata cannot carry a rendered value, or when a tool call's rendered
/// id is an earlier call's.
pub fn Templates::render(
  self : Templates,
  context : @template.Context,
  headers : Array[(String, String)],
  grpc~ : Bool,
) -> (RenderedBody, GrpcReply?) raise @template.RenderError {
  render_fields(self.headers, context, headers, metadata=grpc)
  let body : RenderedBody = match self.body {
    Bytes(bytes) => Bytes(bytes)
    Value(Text(text)) => Bytes(@utf8.encode(text.render(context)))
    Value(Json(json)) => Bytes(json.render(context))
    Events(events) => Events(events.map(event => event.render(context)))
    Llm(reply, templates) => Llm(reply, templates.render(context))
  }
  let grpc = match self.grpc {
    Some(templates) => Some(templates.render(context))
    None => None
  }
  (body, grpc)
}

///|
/// Renders `fields`, header fields, or with `metadata` those of a gRPC
/// reply's metadata, in `context`, and adds them to `out`.
fn render_fields(
  fields : ReadOnlyArray[(String, @template.Text)],
  context : @template.Context,
  out : Array[(String, String)],
  metadata~ : Bool,
) -> Unit raise @template.RenderError {
  for i in 0..<fields.length() {
    let (name, text) = fields[i]
    let value = text.render(context)
    out.push(
      (
        name,
        if metadata {
          sent_metadata(name, value, text.pointer)
        } else {
          value
        },
      ),
    )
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
