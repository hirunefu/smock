// LLM replies, `llm` in a response: their types, how their strings are
// rendered, and their reader. The engine writes them in the wire form of
// their API.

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
/// The strings of an `llm` as written, before they are read as templates.
priv struct WrittenLlm {
  mut id : String?
  mut model : String?
  mut text : String?
  mut chunks : Array[String]?
  /// What reads the templates of each tool call.
  mut tool_calls : Array[(TemplateReader) -> ToolCallTemplate]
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
  let written = WrittenLlm::{
    id: None,
    model: None,
    text: None,
    chunks: None,
    tool_calls: [],
  }
  let mut chunk_size = None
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
      "text" => written.text = self.string(field, value)
      "chunks" => written.chunks = Some(self.read_chunks(field, value))
      "chunkSize" => chunk_size = self.read_chunk_size(field, value)
      "toolCalls" => written.tool_calls = self.read_tool_calls(field, value)
      "id" => written.id = self.string(field, value)
      "model" => written.model = self.string(field, value)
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
  let whole = match written.chunks {
    _ if templated => None
    Some(chunks) => Some(chunks.join(""))
    None => Some(written.text.unwrap_or(""))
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
    let templates = reader.llm(
      pointer,
      written,
      error_message=error.map(error => error.1),
    )
    if !templated {
      self.check_llm_size(pointer, declaration, templates)
    }
    let pointer = template_pointer(reader.stub_pointer, pointer)
    Llm({ declaration, timing, pointer, }, templates)
  }
}

///|
/// Reads the strings of the `llm` at `pointer`, `written`, and the message
/// of its `error`, if it has one, in the order they render. Reports a tool
/// call whose id an earlier one has. Nothing escapes the strings here:
/// smock writes what they give into the JSON it builds.
fn TemplateReader::llm(
  self : TemplateReader,
  pointer : String,
  written : WrittenLlm,
  error_message~ : String?,
) -> LlmTemplates {
  let id = written.id.map(id => {
    self.plain_text(id, child_pointer(pointer, "id"))
  })
  let model = written.model.map(model => {
    self.plain_text(model, child_pointer(pointer, "model"))
  })
  let text = self.llm_text(pointer, written.text, written.chunks)
  let tool_calls = written.tool_calls.map(call => call(self))
  self.file.check_tool_call_ids(self.stub_pointer, tool_calls)
  let error_message = error_message.map(message => {
    let at = child_pointer(child_pointer(pointer, "error"), "message")
    self.plain_text(message, at)
  })
  {
    id,
    model,
    text,
    tool_calls: ReadOnlyArray::from_array(tool_calls),
    error_message,
  }
}

///|
/// Reports at `pointer`, the `llm` of a response as written, a reply whose
/// JSON reply or stream takes more than `@llm.max_reply_bytes` once
/// encoded, as `@llm.check_reply_size` finds.
fn File::check_llm_size(
  self : File,
  pointer : String,
  declaration : @llm.Declaration,
  templates : LlmTemplates,
) -> Unit {
  let strings = templates.render(@template.Context::as_written()) catch {
    error => failed_as_written(error)
  }
  if @llm.check_reply_size(declaration, strings) is Err(message) {
    self.error(pointer, message)
  }
}

///|
/// Reads the text of the reply of the `llm` at `pointer`: each of `chunks`,
/// or, without them, `text`, empty when left out.
fn TemplateReader::llm_text(
  self : TemplateReader,
  pointer : String,
  text : String?,
  chunks : Array[String]?,
) -> LlmText {
  guard chunks is Some(chunks) else {
    let at = child_pointer(pointer, "text")
    return Whole(self.plain_text(text.unwrap_or(""), at))
  }
  let at = child_pointer(pointer, "chunks")
  let pieces = chunks.mapi((i, chunk) => {
    self.plain_text(chunk, child_pointer(at, i.to_string()))
  })
  Chunks(ReadOnlyArray::from_array(pieces))
}

///|
/// Reads the `chunkSize` of an `llm`: an integer from 1 to
/// `@llm.max_chunk_size`.
fn File::read_chunk_size(self : File, pointer : String, json : Json) -> Int32? {
  self
  .read_integer(pointer, json, min=1L, max=@llm.max_chunk_size.to_int64())
  .map(n => n.to_int())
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
          reader.plain_text(source, child_pointer(call_pointer, key))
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
