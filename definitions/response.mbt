// Reading a Stub's response: its status, its headers, and a body given
// inline, from a body file, as JSON, as Server-Sent Events or as an LLM
// reply. Its members are checked first, in the order written. Then its
// strings and JSON values are read as templates (`TemplateReader`), in the
// order they render, since how a body escapes depends on its Content-Type:
// a reader of a member returns what reads its templates.

///|
/// Reads the strings and JSON values of a Stub as templates.
priv struct TemplateReader {
  file : File
  /// The JSON Pointer of the Stub: a template's own pointer is within it.
  stub_pointer : String
  /// The Data buckets the templates may read.
  buckets : @template.Buckets
  /// Whether they are templates, or, with `template` off, as written.
  templated : Bool
  /// How a text body is escaped, once the headers are read.
  mut escaping : @template.Escaping
  /// Whether one of the templates read so far reads Variables, and Data
  /// buckets.
  mut reads_variables : Bool
  mut reads_data : Bool
}

///|
/// What stands for a template with a problem, in a set that is not loaded:
/// it inserts a value, so nothing takes it for literal text.
let broken_text : @template.Text = match
  @template.Text::parse("${path}", pointer="", kind=Body(Plain)) {
  Ok(text) => text
  Err(_) => abort("a reference to the path is a template")
}

///|
/// As `broken_text`, for a structured template.
let broken_json : @template.Structured = match
  @template.Structured::parse(Json::string("${path}"), pointer="") {
  Ok(json) => json
  Err(_) => abort("a reference to the path is a template")
}

///|
/// Reads `source`, the string at `pointer`, of the kind `kind`, and reports
/// its problem, if it has one.
fn TemplateReader::text(
  self : TemplateReader,
  source : String,
  pointer : String,
  kind : @template.TextKind,
) -> @template.Text {
  let pointer = template_pointer(self.stub_pointer, pointer)
  if !self.templated {
    return @template.Text::as_written(source, pointer~)
  }
  match
    @template.Text::parse(
      source,
      pointer~,
      kind~,
      env=self.file.env,
      buckets=self.buckets,
    ) {
    Ok(text) => {
      self.reads_variables = self.reads_variables || text.reads_vars()
      self.reads_data = self.reads_data || text.reads_data()
      text
    }
    Err(problem) => {
      self.file.report_template_problem(self.stub_pointer, problem)
      broken_text
    }
  }
}

///|
/// Reads `source`, the JSON value at `pointer`, which messages name as
/// `role` says, by default `json`, and reports every problem in it.
fn TemplateReader::json(
  self : TemplateReader,
  source : Json,
  pointer : String,
  role? : String,
) -> @template.Structured {
  let pointer = template_pointer(self.stub_pointer, pointer)
  if !self.templated {
    return @template.Structured::as_written(source, pointer~)
  }
  match
    @template.Structured::parse(
      source,
      pointer~,
      env=self.file.env,
      buckets=self.buckets,
      role?,
    ) {
    Ok(json) => {
      self.reads_variables = self.reads_variables || json.reads_vars()
      self.reads_data = self.reads_data || json.reads_data()
      json
    }
    Err(problems) => {
      for problem in problems {
        self.file.report_template_problem(self.stub_pointer, problem)
      }
      broken_json
    }
  }
}

///|
/// Reads the values of `headers`, the header fields of the response as
/// (name, value, JSON Pointer of the value), and how its `Content-Type`,
/// which is never templated, escapes a text body.
fn TemplateReader::headers(
  self : TemplateReader,
  headers : Array[(String, String, String)],
) -> ReadOnlyArray[(String, @template.Text)] {
  let fields = []
  for header in headers {
    let (name, value, pointer) = header
    if name.to_lower() == "content-type" {
      self.escaping = @template.escaping_for(Some(value))
      if self.templated && value.contains("${") {
        self.file.error(
          pointer, "template: Content-Type is never templated, so it cannot contain ${",
        )
        continue
      }
    }
    fields.push((name, self.text(value, pointer, HeaderValue)))
  }
  ReadOnlyArray::from_array(fields)
}

///|
/// Reads the body `source`, at `pointer`: `body`, or a body file as text.
fn TemplateReader::body(
  self : TemplateReader,
  source : String,
  pointer : String,
) -> BodyTemplate {
  Value(Text(self.text(source, pointer, Body(self.escaping))))
}

///|
/// The body of a response that gives none: an empty text.
fn TemplateReader::no_body(self : TemplateReader) -> BodyTemplate {
  self.body("", child_pointer(self.stub_pointer, "response"))
}

///|
/// Reads the body file `bytes`, which `bodyFile` at `pointer` names: its
/// bytes as they are, or, as a template, its text.
fn TemplateReader::body_file(
  self : TemplateReader,
  bytes : Bytes,
  pointer : String,
) -> BodyTemplate {
  if !self.templated {
    return Bytes(bytes)
  }
  try @utf8.decode(bytes) catch {
    _ => {
      self.file.error(
        pointer, "template: the body file is not UTF-8, so it cannot be a template",
      )
      Bytes(bytes)
    }
  } noraise {
    source => self.body(source, pointer)
  }
}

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
          self.read_headers(field, value, metadata=grpc, templated~),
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
  let reader = TemplateReader::{
    file: self,
    stub_pointer,
    buckets,
    templated,
    escaping: Plain,
    reads_variables: false,
    reads_data: false,
  }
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
  let rendered = templates.render(
    @template.Context::as_written(),
    grpc=set is Some(_),
  ) catch {
    // It inserts nothing, no bound holds it, and its metadata and its tool
    // call ids are checked as it is read.
    RenderError(at~, message~) =>
      abort("a value as written at \{at}: \{message}")
  }
  if rendered.body is Llm(reply, strings) &&
    @llm.check_reply_size(reply.declaration, strings) is Err(message) {
    self.error(stub_pointer + reply.pointer, message)
  }
  guard set is Some(set) &&
    rendered.grpc is Some(reply) &&
    !reply.details.is_empty() else {
    return rendered
  }
  let encoded_status = self.encode_details(
    grpc_details_pointer(pointer),
    reply,
    set,
  )
  { ..rendered, grpc: Some({ ..reply, encoded_status, }), }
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
          self.read_headers(field, value, metadata=true, templated~),
        )
      "details" => details = self.array(field, value)
      _ => self.unknown_field(field)
    }
  }
  let read = (reader : TemplateReader) => {
    let message = message.map(text => {
      reader.text(text, child_pointer(pointer, "message"), Body(Plain))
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

///|
/// The JSON Pointer `pointer`, of a field of the Stub at `stub_pointer`,
/// made relative to the Stub, as a template's pointer is.
fn template_pointer(stub_pointer : String, pointer : String) -> String {
  pointer[stub_pointer.length():].to_owned()
}

///|
/// Reports `problem`, a problem in a template of the Stub at
/// `stub_pointer`, at its pointer within the file.
fn File::report_template_problem(
  self : File,
  stub_pointer : String,
  problem : @template.Problem,
) -> Unit {
  self.error(stub_pointer + problem.pointer, problem.message)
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
/// Reads the `llm` of a response: `api`, which names the API whose wire
/// form the reply takes; `text`, empty when left out, or `chunks`, its
/// pieces, in its place; `chunkSize`, the code points of each piece cut
/// from `text` or from a tool call's arguments; `toolCalls`, none when left
/// out; the reply's `id` and `model`, generated and the request's when left
/// out; `usage`, 0 tokens when left out; `stopReason`, a word of that API,
/// derived when left out; `timing`, no waits when left out; and `error`, a
/// mid-stream error, none when left out. There is no body when `api` is
/// missing or names no API, and then neither the stop reason nor the error
/// is checked. When `templated`, the response has `template` on, so the
/// error's `after` is not checked against the text, which is known only
/// once it is rendered. Two tool calls whose ids insert nothing and are the
/// same are refused, since the call ids of a reply must differ; others are
/// compared when they are rendered.
fn File::read_llm(
  self : File,
  pointer : String,
  json : Json,
  templated~ : Bool,
) -> (TemplateReader) -> BodyTemplate {
  guard json is Object(fields) else {
    self.error(pointer, "must be an object")
    return TemplateReader::no_body
  }
  let mut api = None
  let mut text : String? = None
  let mut chunks : Array[String]? = None
  let mut chunk_size = None
  let mut tool_calls = []
  let mut id : String? = None
  let mut model : String? = None
  let mut usage = @llm.Usage(input=0, output=0)
  let mut timing = { first: None, interval: None, }
  for key, value in fields {
    let field = child_pointer(pointer, key)
    match key {
      "api" =>
        match @llm.read_api(value) {
          Ok(named) => api = Some(named)
          Err(message) => self.error(field, message)
        }
      "text" => text = self.string(field, value)
      "chunks" => chunks = Some(self.read_chunks(field, value))
      "chunkSize" =>
        chunk_size = self
          .read_integer(
            field,
            value,
            min=1L,
            max=@llm.max_chunk_size.to_int64(),
          )
          .map(n => n.to_int())
      "toolCalls" => tool_calls = self.read_tool_calls(field, value)
      "id" => id = self.string(field, value)
      "model" => model = self.string(field, value)
      "usage" => usage = self.read_usage(field, value)
      // Checked below, against the API, which may come after them.
      "stopReason" | "error" => ()
      "timing" => timing = self.read_llm_timing(field, value)
      _ => self.unknown_field(field)
    }
  }
  self.require(fields, pointer, "api")
  if fields.contains("text") && fields.contains("chunks") {
    self.error(pointer, "has \"text\" and \"chunks\"; give at most one of them")
  }
  guard api is Some(api) else { return TemplateReader::no_body }
  // The text as written: with `chunks`, their join, in place of `text`. A
  // template's is known only once rendered.
  let whole = match chunks {
    _ if templated => None
    Some(chunks) => Some(chunks.join(""))
    None => Some(text.unwrap_or(""))
  }
  let (stop_reason, error) = self.read_llm_ending(api, pointer, fields, whole)
  let declaration = @llm.Declaration(
    api~,
    chunk_size?,
    usage~,
    stop_reason?,
    error?=error.map(error => error.0),
  )
  reader => {
    // Never escaped: smock writes what they give into the JSON it builds.
    let read = (source : String, pointer : String) => {
      reader.text(source, pointer, Body(Plain))
    }
    let id = id.map(id => read(id, child_pointer(pointer, "id")))
    let model = model.map(model => read(model, child_pointer(pointer, "model")))
    let text : LlmText = match chunks {
      Some(chunks) => {
        let at = child_pointer(pointer, "chunks")
        let pieces = chunks.mapi((i, chunk) => {
          read(chunk, child_pointer(at, i.to_string()))
        })
        Chunks(ReadOnlyArray::from_array(pieces))
      }
      None => Whole(read(text.unwrap_or(""), child_pointer(pointer, "text")))
    }
    let tool_calls = tool_calls.map(call => call(reader))
    self.check_tool_call_ids(reader.stub_pointer, tool_calls)
    let error_message = error.map(error => {
      read(error.1, child_pointer(child_pointer(pointer, "error"), "message"))
    })
    Llm(
      {
        declaration,
        timing,
        pointer: template_pointer(reader.stub_pointer, pointer),
      },
      {
        id,
        model,
        text,
        tool_calls: ReadOnlyArray::from_array(tool_calls),
        error_message,
      },
    )
  }
}

///|
/// Reads how the reply of an `llm` whose API is `api`, `fields` at
/// `pointer`, ends: its `stopReason` and its `error`, each in the API's own
/// words, and each none when left out or refused. `text` is the reply's
/// text, as `File::read_llm_error` takes it.
fn File::read_llm_ending(
  self : File,
  api : @llm.Api,
  pointer : String,
  fields : Map[String, Json],
  text : String?,
) -> (@llm.StopReason?, (@llm.MidStreamError, String)?) {
  let mut stop_reason = None
  if fields.get("stopReason") is Some(value) {
    match @llm.read_stop_reason(api, value) {
      Ok(reason) => stop_reason = Some(reason)
      Err(message) => self.error(child_pointer(pointer, "stopReason"), message)
    }
  }
  let error = match fields.get("error") {
    Some(value) =>
      self.read_llm_error(api, child_pointer(pointer, "error"), value, text)
    None => None
  }
  (stop_reason, error)
}

///|
/// Reads the `error` of an `llm` whose API is `api` and whose text, as
/// written, is `text`, or `None` when it is a template: `after`, the code
/// points of the text before the error, from 0, by default 0, and not past
/// the end of a text as written; `type`, or `code` for `openai-responses`,
/// checked with the API's vocabulary; and `message`, non-empty as written.
/// The other one of `type` and `code` is refused with a message that names
/// the member to give in its place, so that the load error points at the
/// member to rewrite when `api` changes. It has none when a member is
/// missing or refused.
fn File::read_llm_error(
  self : File,
  api : @llm.Api,
  pointer : String,
  json : Json,
  text : String?,
) -> (@llm.MidStreamError, String)? {
  guard json is Object(fields) else {
    self.error(pointer, "must be an object")
    return None
  }
  let kind_member = @llm.error_kind_member(api)
  let mut after = Some(0)
  let mut kind = None
  let mut message = None
  let mut valid = true
  for key, value in fields {
    let field = child_pointer(pointer, key)
    match key {
      "after" => {
        after = self
          .read_integer(field, value, min=0L, max=@int.MAX_VALUE.to_int64())
          .map(n => n.to_int())
        if after is Some(after) &&
          text is Some(text) &&
          @llm.check_error_after(after, text) is Err(problem) {
          self.error(field, problem)
          valid = false
        }
      }
      "type" | "code" if key == kind_member =>
        match @llm.read_error_kind(api, value) {
          Ok(written) => kind = Some(written)
          Err(problem) => self.error(field, problem)
        }
      "type" | "code" => {
        self.error(
          field,
          "is not a field of an \{api.name()} error; give \"\{kind_member}\" in its place",
        )
        valid = false
      }
      "message" => message = self.name(field, value)
      _ => {
        self.unknown_field(field)
        valid = false
      }
    }
  }
  // A member given under the other name is reported above, with the one
  // to give.
  if !fields.contains("type") && !fields.contains("code") {
    self.require(fields, pointer, kind_member)
  }
  self.require(fields, pointer, "message")
  match (after, kind, message) {
    (Some(after), Some(kind), Some(message)) if valid =>
      Some((@llm.MidStreamError(after~, kind~), message))
    _ => None
  }
}

///|
/// Reports the id of each tool call of `calls`, in the Stub at
/// `stub_pointer`, that inserts nothing and is the id of an earlier one:
/// the call ids of a reply must differ.
fn File::check_tool_call_ids(
  self : File,
  stub_pointer : String,
  calls : Array[ToolCallTemplate],
) -> Unit {
  // Where each id is given first.
  let first : Map[String, String] = Map([])
  for call in calls {
    guard call.id is Some(template) && template.literal() is Some(id) else {
      continue
    }
    let pointer = stub_pointer + template.pointer
    match first.get(id) {
      Some(earlier) =>
        self.error(
          pointer,
          "the tool call id \{id.escape()} is already used at \{self.at(earlier)}",
        )
      None => first[id] = pointer
    }
  }
}

///|
/// Reads the `toolCalls` of an `llm`: a list of function tool calls, in the
/// order the reply sends them. Each one needs `name`, a non-empty text that
/// no vendor's naming rule checks, and `arguments`, a JSON object or a
/// string, and may give `id`, its call id, as text. A call that lacks one
/// of them is left out.
fn File::read_tool_calls(
  self : File,
  pointer : String,
  json : Json,
) -> Array[(TemplateReader) -> ToolCallTemplate] {
  let items = self.array(pointer, json)
  let tool_calls : Array[(TemplateReader) -> ToolCallTemplate] = []
  for i, item in items {
    let call_pointer = child_pointer(pointer, i.to_string())
    guard item is Object(fields) else {
      self.error(call_pointer, "must be an object")
      continue
    }
    let mut name = None
    let mut arguments = None
    let mut id = None
    for key, value in fields {
      let field = child_pointer(call_pointer, key)
      match key {
        "name" => name = self.name(field, value)
        "arguments" =>
          match value {
            Object(_) | String(_) => arguments = Some(value)
            _ => self.error(field, "must be an object or a string")
          }
        "id" => id = self.string(field, value)
        _ => self.unknown_field(field)
      }
    }
    self.require(fields, call_pointer, "name")
    self.require(fields, call_pointer, "arguments")
    if name is Some(name) && arguments is Some(arguments) {
      tool_calls.push(reader => {
        let read = (source : String, key : String) => {
          reader.text(source, child_pointer(call_pointer, key), Body(Plain))
        }
        let id = id.map(id => read(id, "id"))
        let name = read(name, "name")
        let arguments : ValueTemplate = match arguments {
          String(source) => Text(read(source, "arguments"))
          object =>
            Json(
              reader.json(
                object,
                child_pointer(call_pointer, "arguments"),
                role="a tool call's arguments",
              ),
            )
        }
        { id, name, arguments, }
      })
    }
  }
  tool_calls
}

///|
/// Reads the `usage` of an `llm`: `input` and `output`, each a token count
/// from 0 to `@llm.max_token_count`, 0 when left out or not one.
fn File::read_usage(self : File, pointer : String, json : Json) -> @llm.Usage {
  guard json is Object(fields) else {
    self.error(pointer, "must be an object")
    return @llm.Usage(input=0, output=0)
  }
  let mut input = 0L
  let mut output = 0L
  for key, value in fields {
    let field = child_pointer(pointer, key)
    match key {
      "input" => input = self.read_token_count(field, value)
      "output" => output = self.read_token_count(field, value)
      _ => self.unknown_field(field)
    }
  }
  @llm.Usage(input~, output~)
}

///|
/// Reads a token count: an integer from 0 to `@llm.max_token_count`, or 0
/// when it is not one.
fn File::read_token_count(self : File, pointer : String, json : Json) -> Int64 {
  self
  .read_integer(pointer, json, min=0L, max=@llm.max_token_count)
  .unwrap_or(0L)
}

///|
/// Reads the `chunks` of an `llm`: a list of at least one text, each one
/// piece of the reply's text, an empty one included.
fn File::read_chunks(
  self : File,
  pointer : String,
  json : Json,
) -> Array[String] {
  let items = self.array(pointer, json)
  if json is Array([]) {
    self.error(pointer, "must not be an empty array")
  }
  let chunks = []
  for i, item in items {
    let field = child_pointer(pointer, i.to_string())
    chunks.push(self.string(field, item).unwrap_or(""))
  }
  chunks
}

///|
/// Reads the `timing` of an LLM reply: `first` and `interval`, each one
/// distribution of the delay Fault, without `probability`, and each none
/// when left out.
fn File::read_llm_timing(
  self : File,
  pointer : String,
  json : Json,
) -> LlmTiming {
  let mut first = None
  let mut interval = None
  guard json is Object(timing) else {
    self.error(pointer, "must be an object")
    return { first, interval, }
  }
  for key, value in timing {
    let field = child_pointer(pointer, key)
    match key {
      "first" => first = self.read_wait(field, value)
      "interval" => interval = self.read_wait(field, value)
      _ => self.unknown_field(field)
    }
  }
  { first, interval, }
}
