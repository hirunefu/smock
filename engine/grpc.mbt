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
