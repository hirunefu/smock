///|
/// OpenAI Responses.
let responses_form : Form = {
  name: "openai-responses",
  // Responses has no stop word: its words are the incomplete reasons, and a
  // reply that gives one is incomplete.
  stop_reasons: [
    "max_output_tokens", "max_messages", "content_filter", "steered",
  ],
  error_kind_member: "code",
  error_kinds: None,
  reply_prefix: "resp_",
  call_prefix: "call_",
  message_prefix: Some("msg_"),
  function_prefix: Some("fc_"),
  request_id_header: "x-request-id",
  json: responses_json,
  stream: responses_stream,
}

///|
/// The closing event of a Responses stream that completes, the stream's
/// last, whose `completed_at` is the time received plus the stream's waits
/// up to it. Until the waits are handed over, it gives the time received,
/// as with no wait.
priv struct Closing {
  /// The time the request was received, in milliseconds since the Unix
  /// epoch.
  received : Int64
  /// The Response object the closing event carries.
  response : Map[String, Json]
  /// The closing event's `sequence_number`.
  sequence_number : Int32
}

///|
/// The data of the closing event once the stream waited `waited`
/// milliseconds, or `None` when it stays as it was written, with the time
/// received, as with no wait.
fn Closing::completed_after(self : Closing, waited : Int64) -> String? {
  let completed_at = (self.received + waited) / 1000L
  if completed_at == self.received / 1000L {
    return None
  }
  self.response["completed_at"] = Json::number(completed_at.to_double())
  Some(
    event_data(
      "response.completed",
      "\"response\":\{@template.compact_json(Json::object(self.response))}",
      self.sequence_number,
      "",
    ),
  )
}

///|
/// The Responses reply that says `content`: one Response object, in the
/// members and the order of the reference's examples, with the example's
/// fixed values. Its output holds the message item, left out when tool calls
/// follow empty text, then one `function_call` item per tool call. A written
/// stop reason is an incomplete reason, which makes the reply and its
/// message item incomplete; the function call items stay completed.
fn responses_json(content : Content) -> Json {
  let { declaration, strings, ids, .. } = content
  let tool_calls = strings.tool_calls
  let output : Array[Json] = Array(capacity=room(tool_calls.length(), fixed=1))
  if strings.has_content() {
    let status = responses_status(declaration)
    output.push(message_item(ids.message, status, strings.text))
  }
  for k in 0..<tool_calls.length() {
    let call = tool_calls[k]
    output.push(
      function_call_item(
        call,
        id=ids.functions[k],
        call_id=ids.calls[k],
        arguments=call.arguments,
        status="completed",
      ),
    )
  }
  Json::object(ended_response(content, output))
}

///|
/// The Response object of the reply that says `content` once it ends, with
/// the items `output`: received and completed at once, or incomplete when it
/// gives an incomplete reason, and then it never completed.
fn ended_response(content : Content, output : Array[Json]) -> Map[String, Json] {
  let declaration = content.declaration
  response_object(
    content,
    status=responses_status(declaration),
    completed_at=if declaration.stop_reason is Some(_) {
      Json::null()
    } else {
      content.created()
    },
    incomplete_details=incomplete_details(declaration),
    output=Json::array(output),
    usage=responses_usage(declaration.usage),
  )
}

///|
/// The status `declaration`'s Response ends with: `incomplete` when it
/// writes a stop reason, an incomplete reason, otherwise `completed`.
fn responses_status(declaration : Declaration) -> String {
  match declaration.stop_reason {
    Some(_) => "incomplete"
    None => "completed"
  }
}

///|
/// The `incomplete_details` of `declaration`'s Response once it ends: the
/// incomplete reason written, or null for a Response that completed.
fn incomplete_details(declaration : Declaration) -> Json {
  match declaration.stop_reason {
    Some(reason) => { "reason": Json::string(reason.word) }
    None => Json::null()
  }
}

///|
/// The Responses message item whose id is `id` and status `status`, with
/// `text` in its one `output_text` part.
fn message_item(id : String, status : String, text : String) -> Json {
  {
    "id": Json::string(id),
    "type": "message",
    "status": Json::string(status),
    "role": "assistant",
    "content": [output_text_part(text)],
  }
}

///|
/// The Responses function call item of `call`, whose item id is `id`, call
/// id `call_id` and status `status`, with `arguments`, its arguments' text
/// so far, as a JSON string: the members and the order of the reference's
/// "Functions" example.
fn function_call_item(
  call : ToolCall,
  id~ : String,
  call_id~ : String,
  arguments~ : String,
  status~ : String,
) -> Json {
  {
    "type": "function_call",
    "id": Json::string(id),
    "call_id": Json::string(call_id),
    "name": Json::string(call.name),
    "arguments": Json::string(arguments),
    "status": Json::string(status),
  }
}

///|
/// The `output_text` content part whose text is `text`.
fn output_text_part(text : String) -> Json {
  {
    "type": "output_text",
    "text": Json::string(text),
    "annotations": [],
    "logprobs": [],
  }
}

///|
/// The Response object of the reply that says `content`, whose id, model
/// and `created_at` it gives, with the members `status`, `completed_at`,
/// `incomplete_details`, `output` and `usage` given, and the settings it
/// copies from the request's JSON body, as its members in order. Its
/// members and their order are the reference's examples', and the members
/// the examples do not show, which the request may set, sit in the
/// alphabetical order the examples keep. Each setting is copied as given,
/// without being interpreted; one the request leaves out takes the
/// example's value, or is left out when the examples do not show it.
/// `service_tier` keeps the example's value, and `conversation` is not
/// copied.
fn response_object(
  content : Content,
  status~ : String,
  completed_at~ : Json,
  incomplete_details~ : Json,
  output~ : Json,
  usage~ : Json,
) -> Map[String, Json] {
  let given = match content.request {
    Some(Object(members)) => Some(members)
    _ => None
  }
  let object : Map[String, Json] = Map([], capacity=40)
  object["id"] = Json::string(content.ids.reply)
  object["object"] = "response"
  object["access_programs"] = Json::null()
  object["created_at"] = content.created()
  object["status"] = Json::string(status)
  copy_given(object, given, "background")
  object["completed_at"] = completed_at
  object["error"] = Json::null()
  object["incomplete_details"] = incomplete_details
  object["instructions"] = copied(given, "instructions", Json::null())
  object["max_output_tokens"] = copied(given, "max_output_tokens", Json::null())
  copy_given(object, given, "max_tool_calls")
  object["model"] = Json::string(content.model)
  object["output"] = output
  object["parallel_tool_calls"] = copied(given, "parallel_tool_calls", true)
  object["previous_response_id"] = copied(
    given,
    "previous_response_id",
    Json::null(),
  )
  copy_given(object, given, "prompt_cache_key")
  object["reasoning"] = copied(given, "reasoning", {
    "effort": Json::null(),
    "summary": Json::null(),
  })
  copy_given(object, given, "safety_identifier")
  // The tier that served the reply, which the request does not decide.
  object["service_tier"] = "default"
  object["store"] = copied(given, "store", true)
  object["temperature"] = copied(given, "temperature", example_one)
  object["text"] = copied(given, "text", { "format": { "type": "text" } })
  object["tool_choice"] = copied(given, "tool_choice", "auto")
  object["tools"] = copied(given, "tools", [])
  copy_given(object, given, "top_logprobs")
  object["top_p"] = copied(given, "top_p", example_one)
  object["truncation"] = copied(given, "truncation", "disabled")
  object["usage"] = usage
  object["user"] = copied(given, "user", Json::null())
  object["metadata"] = copied(given, "metadata", {})
  object
}

///|
/// Adds the Responses stream that says `content` to `out`, in the members
/// and the order of the reference's stream example. Each event has an
/// `event:` line equal to its `type`, and one `data:` line of compact JSON
/// whose `sequence_number` counts from 0. The opening events are followed by
/// the message item, unless tool calls follow empty text, then by the
/// function call item of each tool call, then by the closing event. No
/// `[DONE]` follows. A declared mid-stream error cuts the text after its
/// `after` code points, with no message item when it cuts at 0, and follows
/// it as an `error` event with the message `strings.error_message`, in
/// place of the item's closing events, the tool calls and every event after
/// them, so the stream has no closing event.
fn responses_stream(content : Content, out : Stream) -> Unit raise PastBound {
  let { declaration, strings, ids, .. } = content
  let tool_calls = strings.tool_calls
  // The message item, the reply's first, unless tool calls follow empty
  // text, or a mid-stream error cuts the text at 0.
  let has_message = strings.has_content() && declaration.sends_text()
  let text_pieces = strings.sent_pieces(declaration)
  out.make_room(
    room(text_pieces.length(), more=tool_calls.length(), each=4, fixed=8),
  )
  add_response_opening(content, out)
  // The items the closing event's Response holds, in output_index order.
  let output : Array[Json] = Array(capacity=room(tool_calls.length(), fixed=1))
  let part_of = if has_message {
    add_message_text(ids.message, text_pieces, out)
  } else {
    ""
  }
  if declaration.error is Some(error) {
    // The error takes the wait a next piece would, and ends the stream: it
    // has no closing event, so its waits complete nothing.
    out.push_numbered(
      out.piece_wait(),
      "error",
      responses_error(error, strings.error_message),
    )
    return
  }
  if has_message {
    output.push(add_message_end(content, part_of, out))
  }
  for k in 0..<tool_calls.length() {
    output.push(add_function_call(content, k, output.length(), out))
  }
  add_response_closing(content, output, out)
}

///|
/// Adds `response.created` and `response.in_progress`, which give the
/// Response object in progress.
fn add_response_opening(
  content : Content,
  out : Stream,
) -> Unit raise PastBound {
  // The same in both events.
  let response = Json::object(
    response_object(
      content,
      status="in_progress",
      completed_at=Json::null(),
      incomplete_details=Json::null(),
      output=[],
      usage=Json::null(),
    ),
  )
  // Both events copy the settings the request gives, which may be large, so
  // their bytes are counted before the object is written once: a stream
  // they would take past the bound stops before them.
  let length = @template.compact_length(response)
  out.check_bound(
    more=response_bytes("response.created", length, 0) +
      response_bytes("response.in_progress", length, 1),
  )
  let opening = "\"response\":\{@template.compact_json(response)}"
  out.push_numbered(NoWait, "response.created", opening)
  out.push_numbered(NoWait, "response.in_progress", opening)
}

///|
/// Adds the events that open the message item, whose id is `id`, at
/// `output_index` 0, and its `output_text` part, then one
/// `response.output_text.delta` for each of `pieces`. Gives what every event
/// of the part begins with: its item id and indexes.
fn add_message_text(
  id : String,
  pieces : ArrayView[String],
  out : Stream,
) -> String raise PastBound {
  let item_id = quoted(id)
  out.push_numbered(
    NoWait,
    "response.output_item.added",
    "\"output_index\":0,\"item\":{\"id\":\{item_id},\"type\":\"message\",\"status\":\"in_progress\",\"role\":\"assistant\",\"content\":[]}",
  )
  let part_of = "\"item_id\":\{item_id},\"output_index\":0,\"content_index\":0"
  out.push_numbered(
    NoWait,
    "response.content_part.added",
    "\{part_of},\"part\":\{@template.compact_json(output_text_part(""))}",
  )
  for piece in pieces {
    out.check_bound()
    out.push_numbered(
      out.piece_wait(),
      "response.output_text.delta",
      "\{part_of},\"delta\":\{quoted(piece)}",
      after=no_logprobs,
    )
  }
  part_of
}

///|
/// Adds the events that close the message item's text, its part, which
/// `part_of` names, and the item, each with the whole text. Gives the item.
fn add_message_end(
  content : Content,
  part_of : String,
  out : Stream,
) -> Json raise PastBound {
  let { declaration, strings, ids, .. } = content
  // A reply with no piece waits before its first closing event. With tool
  // calls after it, the text is not empty, so it has a piece.
  out.check_bound()
  out.push_numbered(
    out.closing_wait(),
    "response.output_text.done",
    "\{part_of},\"text\":\{quoted(strings.text)}",
    after=no_logprobs,
  )
  out.check_bound()
  out.push_numbered(
    out.closing_wait(),
    "response.content_part.done",
    "\{part_of},\"part\":\{@template.compact_json(output_text_part(strings.text))}",
  )
  out.check_bound()
  let status = responses_status(declaration)
  let item = message_item(ids.message, status, strings.text)
  out.push_numbered(
    out.closing_wait(),
    "response.output_item.done",
    "\"output_index\":0,\"item\":\{@template.compact_json(item)}",
  )
  item
}

///|
/// Adds the events of the function call item of the tool call `k`, at
/// `output_index`: it is opened with empty arguments, then one
/// `response.function_call_arguments.delta` follows per piece of them, and
/// its arguments and the item are closed, each with the whole arguments.
/// Gives the item.
fn add_function_call(
  content : Content,
  k : Int32,
  output_index : Int32,
  out : Stream,
) -> Json raise PastBound {
  let { declaration, strings, ids, .. } = content
  let call = strings.tool_calls[k]
  let id = ids.functions[k]
  let call_id = ids.calls[k]
  out.check_bound()
  let added = function_call_item(
    call,
    id~,
    call_id~,
    arguments="",
    status="in_progress",
  )
  out.push_numbered(
    NoWait,
    "response.output_item.added",
    "\"output_index\":\{output_index},\"item\":\{@template.compact_json(added)}",
  )
  let arguments_of = "\"item_id\":\{quoted(id)},\"output_index\":\{output_index}"
  for piece in pieces(call.arguments, declaration.chunk_size) {
    out.check_bound()
    out.push_numbered(
      out.piece_wait(),
      "response.function_call_arguments.delta",
      "\{arguments_of},\"delta\":\{quoted(piece)}",
    )
  }
  // An earlier item's closing events follow at once, so that a reply waits
  // only before its pieces; the last item's are the reply's first closing
  // events, which a reply with no piece waits before.
  let last = k == strings.tool_calls.length() - 1
  out.check_bound()
  out.push_numbered(
    if last {
      out.closing_wait()
    } else {
      NoWait
    },
    "response.function_call_arguments.done",
    "\{arguments_of},\"arguments\":\{quoted(call.arguments)}",
  )
  out.check_bound()
  let item = function_call_item(
    call,
    id~,
    call_id~,
    arguments=call.arguments,
    status="completed",
  )
  out.push_numbered(
    NoWait,
    "response.output_item.done",
    "\"output_index\":\{output_index},\"item\":\{@template.compact_json(item)}",
  )
  item
}

///|
/// Adds the closing event, `response.completed`, or `response.incomplete`
/// when a stop reason is written: the whole Response object, with the items
/// `output`. Its `completed_at` is the time received until
/// `Reply::complete` adds the stream's waits; an incomplete Response never
/// completes.
fn add_response_closing(
  content : Content,
  output : Array[Json],
  out : Stream,
) -> Unit raise PastBound {
  out.check_bound()
  let completes = content.declaration.stop_reason is None
  let kind = if completes {
    "response.completed"
  } else {
    "response.incomplete"
  }
  let response = ended_response(content, output)
  // It copies the request's settings too, so its bytes are counted before
  // it is written.
  let sequence_number = out.events.length()
  let length = @template.compact_length(Json::object(response))
  out.check_bound(more=response_bytes(kind, length, sequence_number))
  out.push_numbered(
    out.closing_wait(),
    kind,
    "\"response\":\{@template.compact_json(Json::object(response))}",
  )
  if completes {
    out.closing = Some({
      received: content.received,
      response,
      sequence_number,
    })
  }
}

///|
/// The members of OpenAI Responses' `error` event for `error` with the
/// message `message`, between its `type` and its `sequence_number`: the
/// error's code, the message and a null `param`.
fn responses_error(error : MidStreamError, message : String) -> String {
  "\"code\":\{quoted(error.kind.text)},\"message\":\{quoted(message)},\"param\":null"
}

///|
/// The members that end a text event of a Responses stream, after its
/// `sequence_number`, as the reference's example places them: no log
/// probabilities.
let no_logprobs : String = ",\"logprobs\":[]"

///|
/// The bytes that the event of type `kind` with the `sequence_number` given
/// takes as it is sent when its one member between them is `response`, a
/// Response object of `length` bytes of compact JSON: counted without
/// writing the object.
fn response_bytes(
  kind : String,
  length : Int64,
  sequence_number : Int32,
) -> Int64 {
  let frame = event_data(kind, "\"response\":", sequence_number, "")
  // `event: `, the type and its line feed; `data: `, its line feed and the
  // blank line.
  (16 + kind.length() + utf8_length(frame)).to_int64() + length
}

///|
/// Adds the event of a Responses stream of type `kind`, whose members after
/// `type` and before `sequence_number` are `members`, and after it `after`,
/// each given as compact JSON, with the wait slot `wait`. Its
/// `sequence_number` counts the events before it.
fn Stream::push_numbered(
  self : Stream,
  wait : WaitSlot,
  kind : String,
  members : String,
  after~ : String = "",
) -> Unit {
  let sequence_number = self.events.length()
  self.push(wait, Some(kind), event_data(kind, members, sequence_number, after))
}

///|
/// The data of the Responses event of type `kind` whose members after
/// `type` are `members`, then `sequence_number`, then `after`, each given
/// as compact JSON.
fn event_data(
  kind : String,
  members : String,
  sequence_number : Int32,
  after : String,
) -> String {
  "{\"type\":\"\{kind}\",\{members},\"sequence_number\":\{sequence_number}\{after}}"
}

///|
/// The number 1 as the reference's examples write `temperature` and
/// `top_p`: `1.0`.
let example_one : Json = Json::number(1.0, repr="1.0")

///|
/// The member `name` of the request's members `given`, as given, or
/// `example`, the example's value, when the request does not give it.
fn copied(given : Map[String, Json]?, name : String, example : Json) -> Json {
  if given is Some(members) && members.get(name) is Some(value) {
    value
  } else {
    example
  }
}

///|
/// Copies the member `name` of the request's members `given` into `object`,
/// as given, when the request gives it.
fn copy_given(
  object : Map[String, Json],
  given : Map[String, Json]?,
  name : String,
) -> Unit {
  if given is Some(members) && members.get(name) is Some(value) {
    object[name] = value
  }
}

///|
/// The Responses usage member for `usage`: its counts and their total, with
/// the detail objects of the reference's example, their counts 0.
fn responses_usage(usage : Usage) -> Json {
  {
    "input_tokens": count(usage.input),
    "input_tokens_details": { "cached_tokens": 0, "cache_write_tokens": 0 },
    "output_tokens": count(usage.output),
    "output_tokens_details": { "reasoning_tokens": 0 },
    "total_tokens": count(usage.input + usage.output),
  }
}
