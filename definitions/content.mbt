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
/// What a response's `llm` declares beside its strings: an LLM reply by its
/// content, which the engine writes in the wire form of its API for each
/// request.
#derive(Debug, Eq)
pub struct LlmReply {
  /// The declaration, checked when the definition set was loaded or the
  /// Stub was added.
  declaration : @llm.Declaration
  /// The pacing of its stream, which the engine draws.
  timing : LlmTiming
  /// The JSON Pointer of `llm` within the Stub, where a reply over the size
  /// bound for a request is reported.
  pointer : String
}

///|
/// The strings of an LLM reply, in the order they render, so that helpers
/// draw in that order. They escape nothing: the reply's JSON escapes what
/// they give.
#derive(Debug, Eq)
pub struct LlmTemplates {
  /// `id`, or `None` for a generated id.
  id : @template.Text?
  /// `model`, or `None` for the request's model.
  model : @template.Text?
  /// The text, or each element of `chunks`.
  text : LlmText
  /// The tool calls, in the order written.
  tool_calls : ReadOnlyArray[ToolCallTemplate]
  /// The message of a mid-stream `error`, or `None` when there is none.
  error_message : @template.Text?
}

///|
/// The text of an LLM reply.
#derive(Debug, Eq)
pub enum LlmText {
  /// `text`, rendered whole, then cut into pieces. Left out, it is empty.
  Whole(@template.Text)
  /// The elements of `chunks`, each rendered on its own, each one piece.
  Chunks(ReadOnlyArray[@template.Text])
}

///|
/// A tool call of an LLM reply.
#derive(Debug, Eq)
pub struct ToolCallTemplate {
  /// The call id, or `None` for a generated one.
  id : @template.Text?
  /// The function's name.
  name : @template.Text
  /// The arguments: a string, which is their text, or an object.
  arguments : ValueTemplate
}

///|
/// The pacing of an LLM reply's stream, `timing`: the distributions of the
/// delay Fault that its waits are drawn from, in whole milliseconds. A wait
/// left out is none. A JSON reply has no wait.
#derive(Debug, Eq)
pub struct LlmTiming {
  /// The wait before the first event that carries a piece, counted from
  /// the head, or before the closing events of a reply with no piece.
  first : Distribution?
  /// The wait before each later event that carries a piece.
  interval : Distribution?
}

///|
/// What a gRPC Stub's response gives in `grpc`: how its reply ends.
#derive(Debug, Eq)
pub struct GrpcTemplates {
  /// The status, `OK` unless `status` names another. Never a template.
  status : @grpc.Status
  /// The status message. The control characters it renders are kept.
  message : @template.Text?
  /// The trailing metadata, from `trailers`, as `Templates::headers` holds
  /// the initial metadata.
  trailers : ReadOnlyArray[(String, @template.Text)]
  /// The error details, from `details`: each an Any in ProtoJSON, an object
  /// whose `@type` names a type of the Mock's set beside the fields of its
  /// message. None without `details`, and with the status `OK`.
  details : ReadOnlyArray[@template.Structured]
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
/// How a gRPC Stub's reply ends, once `grpc` is rendered.
#derive(Debug, Eq)
pub struct GrpcReply {
  status : @grpc.Status
  /// The status message, which the server percent-encodes into
  /// `grpc-message`.
  message : String?
  /// The trailing metadata, sent after the status and the message.
  trailers : ReadOnlyArray[(String, String)]
  /// The error details, each an Any in ProtoJSON, which an error's reply
  /// sends in google.rpc.Status, in `grpc-status-details-bin`.
  details : ReadOnlyArray[Json]
  /// google.rpc.Status with `details`, when they are as written, encoded
  /// when the files were loaded. `None` for rendered ones, and without
  /// details.
  encoded_status : EncodedStatus?
}

///|
/// google.rpc.Status of a gRPC reply with error details as written, built
/// when the files were loaded.
pub struct EncodedStatus {
  /// The set it was encoded with, whose types the details' are. The reply
  /// sends it only while that set is served.
  set : @protobuf.DescriptorSet
  /// The value of `grpc-status-details-bin`: the status, in protobuf's
  /// binary encoding, in standard base64 without padding, as the octets of
  /// its ASCII.
  value : Bytes
}

///|
/// Encoded statuses are equal when they are encoded with the same set, not
/// merely an equal one, into the same value.
pub impl Eq for EncodedStatus with fn equal(self, other) {
  physical_equal(self.set, other.set) && self.value == other.value
}

///|
/// Shows the value.
pub impl Debug for EncodedStatus with fn to_repr(self) {
  Repr::ctor("EncodedStatus", [(Some("value"), Debug::to_repr(self.value))])
}

///|
/// A gRPC reply message, encoded when the files were loaded.
pub struct EncodedMessage {
  /// The output type it was encoded with. The message is one of the method
  /// it answers only while the set that defines this type is served.
  output : @protobuf.MessageDescriptor
  /// The message, in protobuf's binary encoding.
  message : Bytes
}

///|
/// Encoded messages are equal when they are encoded with the same output
/// type, not merely an equal one, into the same octets.
pub impl Eq for EncodedMessage with fn equal(self, other) {
  physical_equal(self.output, other.output) && self.message == other.message
}

///|
/// Shows the output type by its full name, and the message.
pub impl Debug for EncodedMessage with fn to_repr(self) {
  Repr::ctor("EncodedMessage", [
    (Some("output"), Repr::string(self.output.full_name)),
    (Some("message"), Debug::to_repr(self.message)),
  ])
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
/// `value`, the rendered value of the field `name`, in lower case, of a
/// gRPC reply's metadata, as it is sent: as it is, when it holds only
/// characters from 0x20 to 0x7E, or, for a `-bin` field, without its
/// padding, when it is standard base64, padded or not.
///
/// Raises `RenderError` at `at`, the template's pointer, otherwise: gRPC
/// metadata cannot carry it.
fn sent_metadata(
  name : String,
  value : String,
  at : String,
) -> String raise @template.RenderError {
  if @grpc.is_binary_name(name) {
    guard @grpc.unpadded_base64(value) is Some(unpadded) else {
      raise @template.RenderError(
        at~,
        message="the rendered value is not standard base64, which a field whose name ends with -bin holds",
      )
    }
    return if unpadded.length() == value.length() {
      value
    } else {
      unpadded.to_owned()
    }
  }
  for c in value {
    if c < ' ' || c > '~' {
      let code = c.to_int().to_string(radix=16).to_upper().pad_start(4, '0')
      raise @template.RenderError(
        at~,
        message="the rendered value holds U+\{code}, and gRPC metadata values hold only characters from 0x20 to 0x7E",
      )
    }
  }
  value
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

///|
/// Renders the strings of an LLM reply in `context`. A message that renders
/// empty is sent empty.
///
/// Raises `RenderError` when a template cannot be rendered, or when a tool
/// call's rendered id is an earlier call's, since the call ids of a reply
/// must differ.
fn LlmTemplates::render(
  self : LlmTemplates,
  context : @template.Context,
) -> @llm.Strings raise @template.RenderError {
  let id = render_given(self.id, context)
  let model = render_given(self.model, context)
  let mut text = None
  let mut chunks = None
  match self.text {
    Whole(whole) => text = Some(whole.render(context))
    Chunks(pieces) => chunks = Some(pieces.map(piece => piece.render(context)))
  }
  let calls = self.tool_calls
  let tool_calls : Array[@llm.ToolCall] = Array(capacity=calls.length())
  for i in 0..<calls.length() {
    let call = calls[i]
    let call_id = render_given(call.id, context)
    if call_id is Some(rendered) && call.id is Some(template) {
      for j in 0..<i {
        // Two that insert nothing were compared when they were loaded.
        if tool_calls[j].id is Some(earlier) &&
          earlier == rendered &&
          calls[j].id is Some(first) &&
          !(first.is_literal() && template.is_literal()) {
          raise @template.RenderError(
            at=template.pointer,
            message="the tool call id \{rendered.escape()} is already used at \{first.pointer}",
          )
        }
      }
    }
    let name = call.name.render(context)
    tool_calls.push(
      match call.arguments {
        Text(text) =>
          @llm.ToolCall::from_text(
            name~,
            arguments=text.render(context),
            id?=call_id,
          )
        Json(json) =>
          // An object as written is kept, so that a Messages reply need not
          // read its text back.
          match json.written() {
            Some(object) => @llm.ToolCall(name~, arguments=object, id?=call_id)
            None =>
              @llm.ToolCall::from_text(
                name~,
                arguments=@utf8.decode_lossy(json.render(context)),
                id?=call_id,
              )
          }
      },
    )
  }
  let error_message = render_given(self.error_message, context)
  @llm.Strings(
    text?,
    chunks?,
    id?,
    model?,
    tool_calls=ReadOnlyArray::from_array(tool_calls),
    error_message?,
  )
}

///|
/// Renders how a gRPC reply ends in `context`. The status of details as
/// written is encoded by the caller.
fn GrpcTemplates::render(
  self : GrpcTemplates,
  context : @template.Context,
) -> GrpcReply raise @template.RenderError {
  let message = render_given(self.message, context)
  let trailers : Array[(String, String)] = Array(
    capacity=self.trailers.length(),
  )
  render_fields(self.trailers, context, trailers, metadata=true)
  let details = self.details.map(detail => {
    match detail.written() {
      Some(json) => json
      None => detail.render_value(context)
    }
  })
  {
    status: self.status,
    message,
    trailers: ReadOnlyArray::from_array(trailers),
    details,
    encoded_status: None,
  }
}
