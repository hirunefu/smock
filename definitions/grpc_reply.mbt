// The replies of gRPC Stubs: a reply message, given as JSON and encoded with
// the output type of the Stub's method, its initial metadata, and how the
// reply ends. A reply as written is encoded when the files load, and a
// templated one once rendered.

///|
/// A response of a gRPC Stub. Its HTTP status is always 200.
#derive(Debug, Eq)
pub struct GrpcResponse {
  /// What the response sends.
  content : Content[GrpcRendered, GrpcTemplates]
  /// Whether one of the response's templates reads Variables, as
  /// `vars.NAME`: only then does its rendering look them up.
  reads_variables : Bool
  /// Whether one of the response's templates reads Data buckets, as
  /// `data.NAME`: only then does its rendering look up the Session's copies
  /// of them.
  reads_data : Bool
}

///|
/// The templates of a gRPC Stub's response.
#derive(Debug, Eq)
pub struct GrpcTemplates {
  /// The initial metadata, in the order written, with its names in lower
  /// case. A header given an array has one field per value, in array order.
  /// A value of a `-bin` field as written is held without its base64
  /// padding.
  headers : ReadOnlyArray[(String, @template.Text)]
  /// The reply message, `json`. `None` without one: an empty message, or
  /// none for an error.
  json : @template.Structured?
  /// How the reply ends, `grpc`. Without one, it ends with `OK` and no
  /// message.
  grpc : EndingTemplates?
}

///|
/// What a gRPC Stub's response gives in `grpc`: how its reply ends.
#derive(Debug, Eq)
pub struct EndingTemplates {
  /// The status, `OK` unless `status` names another. Never a template.
  status : @grpc.Status
  /// The status message. The control characters it renders are kept.
  message : @template.Text?
  /// The trailing metadata, from `trailers`, as `GrpcTemplates::headers`
  /// holds the initial metadata.
  trailers : ReadOnlyArray[(String, @template.Text)]
  /// The error details, from `details`: each an Any in ProtoJSON, an object
  /// whose `@type` names a type of the Mock's set beside the fields of its
  /// message. None without `details`, and with the status `OK`.
  details : ReadOnlyArray[@template.Structured]
}

///|
/// What a gRPC Stub's response as written sends, rendered once and kept.
#derive(Debug, Eq)
pub struct GrpcRendered {
  /// The initial metadata.
  headers : ReadOnlyArray[(String, String)]
  /// The reply message as JSON, empty without one.
  json : Bytes
  /// The reply message: `json`, or an empty message without one, encoded
  /// with the method's output type. `None` for an error, whose reply has no
  /// message.
  encoded : EncodedMessage?
  /// How the reply ends, as `GrpcTemplates::grpc`. Without one, as
  /// `ends_ok`.
  grpc : GrpcEnding?
}

///|
/// How a gRPC Stub's reply ends, once `grpc` is rendered.
#derive(Debug, Eq)
pub struct GrpcEnding {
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
/// How the reply of a response without `grpc` ends: with `OK`, and nothing
/// else.
pub let ends_ok : GrpcEnding = {
  status: Ok,
  message: None,
  trailers: [],
  details: [],
  encoded_status: None,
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
/// Renders the response in `context`, in the order the helpers draw: its
/// initial metadata, its reply message, then its status message, trailing
/// metadata and details. The initial metadata goes at the end of `headers`,
/// a list of the caller's; the reply message, as JSON, and how the reply
/// ends are returned.
///
/// Raises `RenderError` when a template cannot be rendered, or when gRPC
/// metadata cannot carry a rendered value.
pub fn GrpcTemplates::render(
  self : GrpcTemplates,
  context : @template.Context,
  headers : Array[(String, String)],
) -> (Bytes, GrpcEnding?) raise @template.RenderError {
  render_metadata(self.headers, context, headers)
  let json = match self.json {
    Some(json) => json.render(context)
    None => b""
  }
  let ending = match self.grpc {
    Some(ending) => Some(ending.render(context))
    None => None
  }
  (json, ending)
}

///|
/// Renders how a gRPC reply ends in `context`. The status of details as
/// written is encoded by the caller.
fn EndingTemplates::render(
  self : EndingTemplates,
  context : @template.Context,
) -> GrpcEnding raise @template.RenderError {
  let message = render_given(self.message, context)
  let trailers : Array[(String, String)] = Array(
    capacity=self.trailers.length(),
  )
  render_metadata(self.trailers, context, trailers)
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

///|
/// Reads the response of a gRPC Stub, the value `json` at `pointer`, with
/// its Mock's set, `set`. Its headers are its initial metadata, its `json`
/// gets no Content-Type, and it may give `grpc`, the status, message,
/// trailing metadata and error details its reply ends with; an error gives
/// no `json`, and only an error gives details.
///
/// Returns what finishes it, given the output type of the Stub's method, or
/// `None` when that is not served: a reply as written is encoded with it.
fn WrittenStub::read_grpc_response(
  self : WrittenStub,
  pointer : String,
  json : Json,
  set : @protobuf.DescriptorSet,
) -> ((@protobuf.MessageDescriptor?) -> GrpcResponse)? {
  let file = self.file
  guard json is Object(response) else {
    file.error(pointer, "must be an object")
    return None
  }
  let templated = response.get("template") is Some(True)
  let fields = ResponseFields::new(response, metadata_fields(templated~))
  let mut ending : EndingReader? = None
  for key, value in response {
    let at = child_pointer(pointer, key)
    if key == "grpc" {
      ending = file.read_ending(at, value, set, templated~)
    } else {
      fields.read(file, key, value, at)
    }
  }
  let status = ending.map_or(@grpc.Status::Ok, ending => ending.status)
  file.check_reply(pointer, response, status)
  file.check_one_body(pointer, response)
  let reader = file.template_reader(
    self.pointer,
    self.buckets.templates,
    templated~,
  )
  let headers = reader.headers(fields.headers)
  let body = (fields.body)(reader)
  let templates = GrpcTemplates::{
    headers,
    // Any other of `response_bodies` is refused by `File::refuse_reply`.
    json: if body is Value(Json(json)) {
      Some(json)
    } else {
      None
    },
    grpc: ending.map(ending => (ending.read)(reader)),
  }
  let { reads_variables, reads_data, .. } = reader
  if templated {
    let response = GrpcResponse::{
      content: Templated(templates),
      reads_variables,
      reads_data,
    }
    return Some(_ => response)
  }
  let written = file.written_reply(pointer, templates, set)
  file.check_metadata_size(pointer, written)
  Some(output => {
    // An error has no reply message.
    let encoded = match output {
      Some(output) if status is Ok =>
        file.encode_reply(pointer, response.get("json"), set, output)
      _ => None
    }
    { content: Written({ ..written, encoded, }), reads_variables, reads_data, }
  })
}

///|
/// Reports what cannot go together in `response`, a gRPC Stub's at
/// `pointer`, whose reply ends with `status`: a `json` beside an error, and
/// error details without one.
fn File::check_reply(
  self : File,
  pointer : String,
  response : Map[String, Json],
  status : @grpc.Status,
) -> Unit {
  // A unary call gets a reply message or an error, never both.
  if !(status is Ok) && response.contains("json") {
    self.error(
      child_pointer(pointer, "json"),
      "is not allowed with the gRPC status \{status}: a gRPC call gets a reply message or an error, never both",
    )
  }
  // gRPC sends error details only with an error.
  if status is Ok &&
    response.get("grpc") is Some(Object({ "details": Array([_, ..]), .. })) {
    self.error(
      grpc_details_pointer(pointer),
      "is not allowed with the gRPC status OK: gRPC sends error details only with an error",
    )
  }
}

///|
/// What `templates`, those of the reply as written at `pointer`, give to
/// every call. The error details are encoded with `set`, the set of the
/// Stub's Mock; the reply message is not yet.
fn File::written_reply(
  self : File,
  pointer : String,
  templates : GrpcTemplates,
  set : @protobuf.DescriptorSet,
) -> GrpcRendered {
  let headers = []
  let (json, ending) = templates.render(
    @template.Context::as_written(),
    headers,
  ) catch {
    error => failed_as_written(error)
  }
  let grpc = match ending {
    Some(ending) if !ending.details.is_empty() => {
      let at = grpc_details_pointer(pointer)
      Some({ ..ending, encoded_status: self.encode_details(at, ending, set), })
    }
    _ => ending
  }
  { headers: ReadOnlyArray::from_array(headers), json, encoded: None, grpc, }
}

///|
/// The JSON Pointer of the error details of the reply at `pointer`.
fn grpc_details_pointer(pointer : String) -> String {
  child_pointer(child_pointer(pointer, "grpc"), "details")
}

///|
/// A gRPC Stub's `grpc`, checked, and what reads its templates.
priv struct EndingReader {
  status : @grpc.Status
  read : (TemplateReader) -> EndingTemplates
}

///|
/// Reads a gRPC Stub's `grpc`, a closed object, the value `json` at
/// `pointer`: `status`, a name from `OK` to `UNAUTHENTICATED`, by default
/// `OK`, `message`, any string, `trailers`, the trailing metadata, in the
/// shape of `headers` and under gRPC's rules (`metadata_fields`), whose
/// values are templates when `templated`, and `details`, an array of error
/// details of types of `set`, which are read only for an error
/// (`File::read_details`). Returns `None` when it is not an object.
fn File::read_ending(
  self : File,
  pointer : String,
  json : Json,
  set : @protobuf.DescriptorSet,
  templated~ : Bool,
) -> EndingReader? {
  guard json is Object(grpc) else {
    self.error(pointer, "must be an object")
    return None
  }
  let mut status : @grpc.Status = Ok
  let mut message = None
  let trailers = []
  let mut details = []
  for key, value in grpc {
    let field = child_pointer(pointer, key)
    match key {
      "status" =>
        match value {
          String(name) if @grpc.Status::from_name(name) is Some(named) =>
            status = named
          _ => self.error(field, "must be a gRPC status name: \{status_names}")
        }
      "message" => message = self.string(field, value)
      "trailers" =>
        trailers.append(
          self.read_headers(field, value, metadata_fields(templated~)),
        )
      "details" => details = self.array(field, value)
      _ => self.unknown_field(field)
    }
  }
  let read = (reader : TemplateReader) => {
    let message = message.map(text => {
      reader.plain_text(text, child_pointer(pointer, "message"))
    })
    let trailers = trailers.map(field => {
      (field.0, reader.text(field.1, field.2, HeaderValue))
    })
    let details = if status is Ok {
      []
    } else {
      self.read_details(reader, child_pointer(pointer, "details"), details, set)
    }
    EndingTemplates::{
      status,
      message,
      trailers: ReadOnlyArray::from_array(trailers),
      details: ReadOnlyArray::from_array(details),
    }
  }
  Some({ status, read, })
}

///|
/// gRPC's seventeen status names, in the order of their codes, as a
/// problem lists them.
let status_names : String = "OK, CANCELLED, UNKNOWN, INVALID_ARGUMENT, DEADLINE_EXCEEDED, NOT_FOUND, ALREADY_EXISTS, PERMISSION_DENIED, RESOURCE_EXHAUSTED, FAILED_PRECONDITION, ABORTED, OUT_OF_RANGE, UNIMPLEMENTED, INTERNAL, UNAVAILABLE, DATA_LOSS or UNAUTHENTICATED"

///|
/// The reply message of a gRPC Stub's response as written at `pointer`,
/// encoded with `output`, a type of `set`: `json`, its `json`, read as
/// ProtoJSON, or an empty message without one. `None` for one that is not a
/// message of the type, which is reported at the JSON Pointer of the value
/// at fault.
fn File::encode_reply(
  self : File,
  pointer : String,
  json : Json?,
  set : @protobuf.DescriptorSet,
  output : @protobuf.MessageDescriptor,
) -> EncodedMessage? {
  let message = match json {
    Some(json) =>
      set.encode_json(output, json) catch {
        EncodeError(pointer=at, message~) => {
          self.error(child_pointer(pointer, "json") + at, message)
          return None
        }
      }
    None => b""
  }
  Some({ output, message, })
}
