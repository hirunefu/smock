// Reading a Stub's response: its status, its headers, and a body given
// inline, from a body file, as JSON, as Server-Sent Events or as an LLM
// reply. Its members are checked first, in the order written. Then its
// strings and JSON values are read as templates (`TemplateReader`), in the
// order they render, since how a body escapes depends on its Content-Type:
// a reader of a member returns what reads its templates.

///|
/// Reads the `responses` of the Stub at `stub_pointer`: the value `json` at
/// `pointer`, 1 to `max_responses` responses, each the shape of `response`
/// plus `weight`, an integer from 1 to `max_weight`, by default 1. Their
/// templates may read the Data buckets `buckets`. A gRPC Stub's are read
/// with its Mock's set, `descriptor_set`. Returns them in the order
/// written, with the sum of their weights.
fn File::read_responses(
  self : File,
  stub_pointer : String,
  pointer : String,
  json : Json,
  buckets~ : @template.Buckets,
  descriptor_set~ : @protobuf.DescriptorSet?,
) -> (Array[WeightedResponse], Int32) {
  let items = self.array(pointer, json)
  if json is Array(_) && (items.length() < 1 || items.length() > max_responses) {
    self.error(pointer, "must hold 1 to \{max_responses} responses")
  }
  let responses = []
  let mut total = 0
  for i, item in items {
    let at = child_pointer(pointer, i.to_string())
    let mut weight = 1
    let mut item = item
    if item is Object(fields) && fields.get("weight") is Some(value) {
      weight = self
        .read_integer(
          child_pointer(at, "weight"),
          value,
          min=1L,
          max=max_weight.to_int64(),
        )
        .map_or(1, n => n.to_int())
      // The rest is a response like any other.
      let fields = fields.copy()
      fields.remove("weight")
      item = Json::object(fields)
    }
    responses.push({
      weight,
      response: self.read_response(
        stub_pointer,
        at,
        item,
        buckets~,
        descriptor_set~,
      ),
    })
    total += weight
  }
  (responses, total)
}

///|
/// Reads the response of the Stub at `stub_pointer`: the value `json` at
/// `pointer`. Its templates may read the Data buckets `buckets`. A gRPC
/// Stub's response, read with its Mock's set, `descriptor_set`, needs no
/// status, its `json` gets no Content-Type, and it may give `grpc`, the
/// status, message, trailing metadata and error details its reply ends
/// with; an error gives no `json`, and only an error gives details. An
/// HTTP Stub's response, when `descriptor_set` is `None`, cannot give
/// `grpc`.
fn File::read_response(
  self : File,
  stub_pointer : String,
  pointer : String,
  json : Json,
  buckets~ : @template.Buckets,
  descriptor_set~ : @protobuf.DescriptorSet?,
) -> Response {
  let grpc = descriptor_set is Some(_)
  guard json is Object(response) else {
    self.error(pointer, "must be an object")
    return no_response
  }
  let templated = response.get("template") is Some(True)
  // Every gRPC reply has the HTTP status 200, which the Journal records.
  let mut status = if grpc { 200 } else { 0 }
  let headers : Array[(String, String, String)] = []
  let mut body : (TemplateReader) -> BodyTemplate = TemplateReader::no_body
  let mut reply : GrpcReader? = None
  for key, value in response {
    let field = child_pointer(pointer, key)
    match key {
      "status" => status = self.read_status(field, value)
      "headers" =>
        headers.append(
          self.read_headers(
            field,
            value,
            if grpc {
              metadata_fields(templated~)
            } else {
              http_fields(response_names_set_by_smock)
            },
          ),
        )
      "body" => {
        let text = self.string(field, value).unwrap_or("")
        body = reader => reader.body(text, field)
      }
      "bodyFile" => {
        let bytes = self.read_body_file(field, value)
        body = reader => reader.body_file(bytes, field)
      }
      "json" => body = reader => Value(Json(reader.json(value, field)))
      "events" => body = self.read_events(field, value)
      "llm" => body = self.read_llm(field, value, templated~)
      "template" =>
        if !(value is (True | False)) {
          self.error(field, "must be true or false")
        }
      "grpc" =>
        if descriptor_set is Some(set) {
          reply = self.read_reply_grpc(field, value, set, templated~)
        } else {
          self.error(
            field, "is only for gRPC Stubs, and this is an HTTP Stub: its exact path names no method of its Mock's Descriptor set",
          )
        }
      _ => self.unknown_field(field)
    }
  }
  self.check_response_members(pointer, response, reply, grpc~)
  // A JSON body is sent as JSON unless the Stub says otherwise. A gRPC
  // Stub's reply is a message, encoded from it.
  if !grpc &&
    response.contains("json") &&
    !headers.iter().any(header => header.0.to_lower() == "content-type") {
    headers.push(("Content-Type", "application/json", pointer))
  }
  let reader = self.template_reader(stub_pointer, buckets, templated~)
  let fields = reader.headers(headers)
  let body = body(reader)
  let templates = Templates::{
    headers: fields,
    body,
    grpc: reply.map(reply => (reply.read)(reader)),
  }
  let response = {
    status,
    content: if templated {
      Templated(templates)
    } else {
      Written(
        self.render_written(stub_pointer, pointer, templates, descriptor_set),
      )
    },
    // A 200 from a body file, without templates, serves byte ranges, unless
    // its headers give Content-Range or Accept-Ranges themselves.
    serves_ranges: status == 200 &&
    body is Bytes(_) &&
    !headers
    .iter()
    .any(header => header.0.to_lower() is ("content-range" | "accept-ranges")),
    reads_variables: reader.reads_variables,
    reads_data: reader.reads_data,
    // A gRPC Stub's reply is encoded once its Stub is checked.
    encoded: None,
  }
  if grpc {
    self.check_metadata_size(pointer, response)
  }
  response
}

///|
/// Reports which members of `response`, the response at `pointer`, cannot
/// go together, and a missing `status`, which only an HTTP Stub's response
/// needs. `reply` is what its `grpc` gives, for a gRPC Stub's.
fn File::check_response_members(
  self : File,
  pointer : String,
  response : Map[String, Json],
  reply : GrpcReader?,
  grpc~ : Bool,
) -> Unit {
  // A unary call gets a reply message or an error, never both.
  if reply is Some({ status, .. }) &&
    !(status is Ok) &&
    response.contains("json") {
    self.error(
      child_pointer(pointer, "json"),
      "is not allowed with the gRPC status \{status}: a gRPC call gets a reply message or an error, never both",
    )
  }
  // gRPC sends error details only with an error.
  if reply is Some({ status: Ok, .. }) &&
    response.get("grpc") is Some(Object({ "details": Array([_, ..]), .. })) {
    self.error(
      grpc_details_pointer(pointer),
      "is not allowed with the gRPC status OK: gRPC sends error details only with an error",
    )
  }
  if !grpc {
    self.require(response, pointer, "status")
  }
  let bodies = ["body", "bodyFile", "json", "events", "llm"].filter(key => {
    response.contains(key)
  })
  if bodies.length() > 1 {
    let given = bodies.map(key => "\"\{key}\"").join(" and ")
    self.error(
      pointer,
      "has \{given}; give at most one of \"body\", \"bodyFile\", \"json\", \"events\" and \"llm\"",
    )
  }
}

///|
/// What `templates`, those of the response as written at `pointer` of the
/// Stub at `stub_pointer`, give to every request. Reports an LLM reply
/// whose JSON reply or stream takes more than `@llm.max_reply_bytes` once
/// encoded, as `@llm.check_reply_size` finds. The error details of a gRPC
/// Stub, whose Mock's set is `set`, are encoded with it.
fn File::render_written(
  self : File,
  stub_pointer : String,
  pointer : String,
  templates : Templates,
  set : @protobuf.DescriptorSet?,
) -> Rendered {
  let headers = []
  let (body, reply) = templates.render(
    @template.Context::as_written(),
    headers,
    grpc=set is Some(_),
  ) catch {
    // It inserts nothing, no bound holds it, and its metadata and its tool
    // call ids are checked as it is read.
    RenderError(at~, message~) =>
      abort("a value as written at \{at}: \{message}")
  }
  if body is Llm(reply, strings) &&
    @llm.check_reply_size(reply.declaration, strings) is Err(message) {
    self.error(stub_pointer + reply.pointer, message)
  }
  let grpc = match (reply, set) {
    (Some(reply), Some(set)) if !reply.details.is_empty() => {
      let at = grpc_details_pointer(pointer)
      Some({ ..reply, encoded_status: self.encode_details(at, reply, set), })
    }
    _ => reply
  }
  { headers: ReadOnlyArray::from_array(headers), body, grpc, }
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
