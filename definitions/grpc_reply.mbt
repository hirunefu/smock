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

///|
/// The JSON Pointer of the error details of the reply at `pointer`.
fn grpc_details_pointer(pointer : String) -> String {
  child_pointer(child_pointer(pointer, "grpc"), "details")
}

///|
/// A gRPC Stub's `grpc`, checked, and what reads its templates.
priv struct GrpcReader {
  status : @grpc.Status
  read : (TemplateReader) -> GrpcTemplates
}

///|
/// Reads a gRPC Stub's `grpc`, a closed object, the value `json` at
/// `pointer`: `status`, a name from `OK` to `UNAUTHENTICATED`, by default
/// `OK`, `message`, any string, `trailers`, the trailing metadata, in the
/// shape of `headers` and under gRPC's rules, as `File::read_headers`
/// reads metadata, whose values are templates when `templated`, and
/// `details`, an array of error details of types of `set`, which are read
/// only for an error (`File::read_details`). Returns `None` when it is not
/// an object.
fn File::read_reply_grpc(
  self : File,
  pointer : String,
  json : Json,
  set : @protobuf.DescriptorSet,
  templated~ : Bool,
) -> GrpcReader? {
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
    GrpcTemplates::{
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
