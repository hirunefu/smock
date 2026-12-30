// The answers of HTTP Stubs, other than CRUD Stubs, at the match decision:
// their responses, and smock's own answers in place of them, which are
// compact JSON.

///|
/// The plan of an HTTP Stub's response, by the kind of its body:
///
/// - bytes are sent as they are, or, when the response serves byte ranges,
///   as the request's Range field asks;
/// - Server-Sent Events are streamed;
/// - an LLM reply is written in its API's wire form (`llm_body`), and fails
///   when it is over the size bound.
impl Reply for @definitions.HttpResponse with fn plan(
  self,
  incoming,
  context,
  mock,
  store,
  now~,
  draw~,
) {
  // Room for the fields that byte ranges add after the response's, or for
  // the Content-Type and the request-id field of an LLM reply, and for the
  // Smock-Mock field the Default Mock adds.
  let room = match self.content {
    Written({ body: Llm(_, _), .. }) | Templated({ body: Llm(_, _), .. }) => 3
    _ => if self.serves_ranges { 3 } else { 2 }
  }
  let (headers, content) = match self.content {
    Written({ headers, body, }) => (written_headers(headers, room~), body)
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
      let body = templates.render(context, headers)
      (headers, body)
    }
  }
  let body : Body = match content {
    Bytes(bytes) => {
      if self.serves_ranges {
        return range_response(self.status, headers, bytes, incoming.request)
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
  { status: self.status, headers, body, delay_ms: 0, fault: None, grpc: None, }
}

///|
/// 500, with what went wrong and where.
impl Reply for @definitions.HttpResponse with fn content_failed(stub, failure) {
  json_failure(500, {
    "error": Json::string(failure.error()),
    "stub": Json::string(stub),
    "at": Json::string(
      match failure {
        Template(error) => error.at
        Data(error) => error.at
      },
    ),
    "message": Json::string(failure.message()),
  })
}

///|
/// 507, with what the bound counts.
impl Reply for @definitions.HttpResponse with fn state_limit_reached(
  stub,
  message,
) {
  json_failure(507, state_limit_body(stub, message))
}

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
/// The body of a 507 for a request of the Stub `stub` whose writes the
/// bound on per-Session state refused, for the reason `message`.
fn state_limit_body(stub : String, message : String) -> Json {
  {
    "error": "state limit reached",
    "stub": Json::string(stub),
    "message": Json::string(message),
  }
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
