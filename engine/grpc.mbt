// The answers of gRPC Stubs at the match decision: their replies, and
// smock's own answers in place of them, in gRPC's form.

///|
/// The plan of a gRPC Stub's reply. Its gRPC part holds the status, message,
/// trailing metadata and error details of the response's `grpc`, `OK` with
/// none of them without one, and what was encoded when the files were
/// loaded, if it was.
impl Reply for @definitions.GrpcResponse with fn plan(
  self,
  incoming,
  context,
  mock,
  store,
  now~,
  draw~,
) {
  // Room for the Smock-Mock field the Default Mock adds.
  let room = 1
  match self.content {
    Written({ headers, json, encoded, grpc, }) =>
      reply_plan(written_headers(headers, room~), json, encoded, grpc)
    Templated(templates) => {
      let context = response_context(
        context,
        incoming,
        mock,
        store,
        now~,
        draw~,
        reads_variables=self.reads_variables,
        reads_data=self.reads_data,
      )
      let headers = Array(capacity=templates.headers.length() + room)
      let (json, grpc) = templates.render(context, headers)
      reply_plan(headers, json, None, grpc)
    }
  }
}

///|
/// The plan of a reply with the initial metadata `headers` and the message
/// `json`, as JSON, encoded as `encoded` if it is, that ends as `ending`
/// says. gRPC sends every answer with the HTTP status 200.
fn reply_plan(
  headers : Array[(String, String)],
  json : Bytes,
  encoded : @definitions.EncodedMessage?,
  ending : @definitions.GrpcEnding?,
) -> ResponsePlan {
  {
    status: 200,
    headers,
    body: Bytes(json),
    delay_ms: 0,
    fault: None,
    grpc: Some(
      match ending {
        None => { ..grpc_ok, encoded, }
        Some({ status, message, trailers, details, encoded_status, }) =>
          {
            status,
            message,
            trailers,
            encoded,
            details,
            encoded_status,
            own: false,
          }
      },
    ),
  }
}

///|
/// INTERNAL, with what went wrong.
impl Reply for @definitions.GrpcResponse with fn content_failed(_stub, failure) {
  grpc_failure(Internal, failure.error())
}

///|
/// RESOURCE_EXHAUSTED, as gRPC names a lack of resources.
impl Reply for @definitions.GrpcResponse with fn state_limit_reached(
  _stub,
  _message,
) {
  grpc_failure(ResourceExhausted, "state limit reached")
}

///|
/// The gRPC part that a gRPC Stub's reply starts from: the status `OK`,
/// with no message, no trailing metadata, no encoded message and no
/// details. Each reply gets its own (`reply_plan`).
let grpc_ok : GrpcPart = {
  status: Ok,
  message: None,
  trailers: [],
  encoded: None,
  details: [],
  encoded_status: None,
  own: false,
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

///|
/// The call the sample stands for when it renders a gRPC Stub on `rpc`, a
/// unary method of `set`, `stub` by its ID: the sample's method, path,
/// query and header fields, each value of binary metadata, whose name ends
/// with `-bin`, without its padding, as a call's (`@grpc.unpadded_elements`),
/// and as the body the request message that the sample's body gives as
/// JSON. The message is checked against the method's input type and
/// normalised as a gRPC Stub's `json` condition is when the files load
/// (`@definitions.sample_message`), then encoded and decoded as a call's
/// message is, so the body is the JSON text that a call carrying it hands
/// the Stubs: every field without presence that it leaves out is there at
/// its default. An empty body is the empty message.
///
/// Raises `InvalidSampleMessage` when the body is not JSON, is not a
/// message of the input type, or is one whose JSON passes `body_limit`
/// octets once decoded, or holds more values than a message of its
/// encoded size may print, as a call's would be refused.
fn SampleRequest::call_request(
  self : SampleRequest,
  stub : String,
  set : @protobuf.DescriptorSet,
  rpc : @protobuf.MethodDescriptor,
  body_limit : Int32,
) -> Request raise RenderFailure {
  let input = set.input_of(rpc)
  let refused = (pointer : String, message : String) => {
    InvalidSampleMessage(stub~, input=input.full_name, problems=[
      { file: "", pointer, message, },
    ])
  }
  let json = if self.body == "" {
    Json::object(Map([]))
  } else {
    @json.parse(self.body) catch {
      _ => raise refused("", "is not JSON")
    }
  }
  let normalised = match @definitions.sample_message(set, input, json) {
    Ok(normalised) => normalised
    Err(problems) =>
      raise InvalidSampleMessage(stub~, input=input.full_name, problems~)
  }
  let encoded = set.encode_json(input, normalised) catch {
    EncodeError(pointer~, message~) => raise refused(pointer, message)
  }
  let body = @protobuf.decode_json(set, input, encoded, limit=body_limit) catch {
    TooLarge(limit~) =>
      raise refused(
        "",
        "takes more than \{limit} octets as JSON once decoded, the body limit of a call's message (--body-limit)",
      )
    TooManyValues(limit~) =>
      raise refused(
        "",
        "encodes to \{encoded.length()} octets and holds more than \{limit} values as JSON once decoded, the most for a call's message of that size",
      )
    DecodeError(message~, ..) => raise refused("", message)
  }
  let request = self.to_request()
  let headers = request.headers
  for i in 0..<headers.length() {
    let (name, value) = headers[i]
    if @grpc.is_binary_name(name.to_lower()) {
      headers[i] = (name, @grpc.unpadded_elements(value))
    }
  }
  { ..request, headers, body, }
}

///|
/// The answer a call to `rpc`, a unary method of `set`, gets from `plan`,
/// the plan of a gRPC Stub on it rendered for a sample, as the server makes
/// it, with the template error that says why it is not the Stub's reply,
/// if it is not: `error`, the rendering's, or one of its own. `index` is
/// the index of the response rendered among the Stub's `responses`, or
/// `None` for its `response`.
///
/// - smock's own answer to a Stub that could not serve its content, such as
///   INTERNAL `template failed`, is shown as it is, with `error`.
/// - A reply with the status OK whose message was not encoded when the
///   files loaded, which a templated one never is, is encoded with the
///   method's output type; one that does not fit gets INTERNAL `template
///   failed`, with a template error at the JSON Pointer of the value at
///   fault, in the reply's `json`. One that nests deeper than 1024 levels,
///   the most the JSON parser reads, gets it at the whole `json`. smock
///   wrote the reply's JSON, so nothing else keeps it from being read.
/// - An error's details are encoded in google.rpc.Status, unless they were
///   when the files loaded; a detail that does not fit its type gets
///   INTERNAL `template failed` too, with a template error in the reply's
///   `grpc/details`.
///
/// smock's own answers (`grpc_failure`) carry none of the Stub's metadata,
/// and no message. A reply's body is never a stream of events: the load
/// refuses `events` and `llm` on a gRPC Stub.
fn call_answer(
  set : @protobuf.DescriptorSet,
  rpc : @protobuf.MethodDescriptor,
  plan : ResponsePlan,
  error : TemplateError?,
  index : Int32?,
) -> (ResponsePlan, TemplateError?) {
  let reply = match index {
    Some(index) => "/responses/\{index}"
    None => "/response"
  }
  guard plan.grpc is Some(part) else {
    abort("every plan of a gRPC Stub has a gRPC part")
  }
  if part.status is Ok {
    if part.encoded is None {
      let body = match plan.body {
        Bytes(json) => json
        Events(_) => abort("a gRPC Stub's reply is never a stream of events")
      }
      // An empty body is an empty message.
      if body.length() > 0 {
        let json = @json.parse(@utf8.decode_lossy(body)) catch {
          _ =>
            return (
              grpc_failure(Internal, template_failed_message),
              Some({
                at: reply + "/json",
                message: "the rendered reply nests deeper than 1024 levels, the most smock reads",
              }),
            )
        }
        let _ : Bytes = set.encode_json(set.output_of(rpc), json) catch {
          EncodeError(pointer~, message~) =>
            return (
              grpc_failure(Internal, template_failed_message),
              Some({ at: reply + "/json" + pointer, message, }),
            )
        }
      }
    }
  } else if !part.details.is_empty() && part.encoded_status is None {
    let _ : Bytes = set.encode_status(
      part.status.code(),
      part.message.unwrap_or(""),
      part.details.exact_view(),
    ) catch {
      EncodeError(pointer~, message~) =>
        return (
          grpc_failure(Internal, template_failed_message),
          Some({ at: reply + "/grpc/details" + pointer, message, }),
        )
    }
  }
  (plan, error)
}
