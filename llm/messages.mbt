///|
/// Anthropic Messages.
let messages_form : Form = {
  name: "anthropic-messages",
  stop_reasons: [
    "end_turn", "max_tokens", "stop_sequence", "tool_use", "pause_turn", "refusal",
    "model_context_window_exceeded",
  ],
  error_kind_member: "type",
  error_kinds: Some([
    "invalid_request_error", "authentication_error", "billing_error", "permission_error",
    "not_found_error", "conflict_error", "request_too_large", "rate_limit_error",
    "api_error", "timeout_error", "overloaded_error",
  ]),
  reply_prefix: "msg_",
  call_prefix: "toolu_",
  message_prefix: None,
  function_prefix: None,
  request_id_header: "request-id",
  json: messages_json,
  stream: messages_stream,
}

///|
/// The Messages reply that says `content`: one `message` object, in the
/// members and the order of the replies in Anthropic's guide on working with
/// messages, the "Hello!" and the `max_tokens` one. Its content is the text
/// block, unless the text is empty, then a `tool_use` block per tool call,
/// as in the tool-use guide's reply; with neither it holds no block, as in
/// the vendor's refusal. A refusal also carries `stop_details`.
fn messages_json(content : Content) -> Json {
  let { declaration, strings, ids, .. } = content
  let tool_calls = strings.tool_calls
  let blocks : Array[Json] = Array(capacity=room(tool_calls.length(), fixed=1))
  if strings.text != "" {
    blocks.push({ "type": "text", "text": Json::string(strings.text) })
  }
  for k in 0..<tool_calls.length() {
    let call = tool_calls[k]
    blocks.push({
      "type": "tool_use",
      "id": Json::string(ids.calls[k]),
      "name": Json::string(call.name),
      "input": tool_use_input(call),
    })
  }
  let stop_reason = messages_stop_reason(declaration, strings)
  let body : Map[String, Json] = {
    "id": Json::string(ids.reply),
    "type": "message",
    "role": "assistant",
    "content": Json::array(blocks),
    "model": Json::string(content.model),
    "stop_reason": Json::string(stop_reason),
    "stop_sequence": messages_stop_sequence(stop_reason, content.request),
  }
  add_stop_details(body, stop_reason)
  body["usage"] = messages_usage(declaration.usage)
  Json::object(body)
}

///|
/// The `input` of the `tool_use` block of `call`, which is always an object
/// in the vendor's replies: its arguments as that object when they are one,
/// as written or as a string that holds one, and otherwise the string they
/// are, as a JSON string. Only a string is read.
fn tool_use_input(call : ToolCall) -> Json {
  if call.object is Some(object) {
    return object
  }
  let parsed = @template.parse_json(call.arguments) catch { _ => Json::null() }
  match parsed {
    Object(_) => parsed
    _ => Json::string(call.arguments)
  }
}

///|
/// The stop reason of `declaration`'s Messages reply with the strings
/// `strings`: the one written, or the one derived from the content when
/// none is.
fn messages_stop_reason(declaration : Declaration, strings : Strings) -> String {
  match declaration.stop_reason {
    Some(reason) => reason.word
    // Derived: a reply with tool calls asks for them, any other ends its
    // turn.
    None =>
      if strings.tool_calls.length() > 0 {
        "tool_use"
      } else {
        "end_turn"
      }
  }
}

///|
/// The `stop_sequence` of a Messages reply whose stop reason is
/// `stop_reason`, to a request whose body is the JSON `request`: with the
/// stop reason `stop_sequence`, the first of the request's
/// `stop_sequences` when that is a string, otherwise null. smock does not
/// choose which of them matched.
fn messages_stop_sequence(stop_reason : String, request : Json?) -> Json {
  if stop_reason == "stop_sequence" &&
    request is Some(Object(members)) &&
    members.get("stop_sequences") is Some(Array([String(first), ..])) {
    Json::string(first)
  } else {
    Json::null()
  }
}

///|
/// Adds the Messages stream that says `content` to `out`: events each named
/// with an `event:` line equal to its `type`, and one `data:` line of
/// compact JSON. `message_start` is followed by the text block at index 0,
/// unless the text is empty, then by each tool call's `tool_use` block at
/// the next index, then by the events that end the message. There is no
/// `ping` event. A declared mid-stream error cuts the text after its
/// `after` code points, with no text block when none is sent, and follows
/// it as an `error` event with the message `strings.error_message`, in
/// place of the block's stop, the tool calls and every event after them.
fn messages_stream(content : Content, out : Stream) -> Unit raise PastBound {
  let { declaration, strings, .. } = content
  // Empty text has no block, as in the JSON reply, even when `chunks`
  // gives empty pieces, so that both give the same message. Nor has text
  // that a mid-stream error cuts at 0.
  let has_text = strings.text != "" && declaration.sends_text()
  let text_pieces = if has_text {
    strings.sent_pieces(declaration)
  } else {
    no_pieces
  }
  let tool_calls = strings.tool_calls
  out.make_room(
    room(text_pieces.length(), more=tool_calls.length(), each=4, fixed=5),
  )
  add_message_start(content, out)
  if has_text {
    add_text_block(text_pieces, out)
  }
  if declaration.error is Some(error) {
    // The error takes the wait a next piece would, and ends the stream.
    out.push(
      out.piece_wait(),
      Some("error"),
      messages_error(error, strings.error_message),
    )
    return
  }
  if has_text {
    out.push(NoWait, Some("content_block_stop"), content_block_stop(0))
  }
  let first_call = if has_text { 1 } else { 0 }
  for k in 0..<tool_calls.length() {
    add_tool_use_block(content, k, first_call + k, out)
  }
  add_message_stop(content, out)
}

///|
/// Adds `message_start`, which gives the message with no content, no stop
/// reason and the input tokens.
fn add_message_start(content : Content, out : Stream) -> Unit {
  let message : Json = {
    "id": Json::string(content.ids.reply),
    "type": "message",
    "role": "assistant",
    "content": [],
    "model": Json::string(content.model),
    "stop_reason": Json::null(),
    "stop_sequence": Json::null(),
    "usage": {
      "input_tokens": count(content.declaration.usage.input),
      "output_tokens": 0,
    },
  }
  out.push(
    NoWait,
    Some("message_start"),
    "{\"type\":\"message_start\",\"message\":\{@template.compact_json(message)}}",
  )
}

///|
/// Adds the start of the text block, at index 0, and one `text_delta` for
/// each of `pieces`.
fn add_text_block(
  pieces : ArrayView[String],
  out : Stream,
) -> Unit raise PastBound {
  out.push(
    NoWait,
    Some("content_block_start"),
    content_block_start(0, "{\"type\":\"text\",\"text\":\"\"}"),
  )
  for piece in pieces {
    out.check_bound()
    let delta = "{\"type\":\"text_delta\",\"text\":\{quoted(piece)}}"
    out.push(
      out.piece_wait(),
      Some("content_block_delta"),
      content_block_delta(0, delta),
    )
  }
}

///|
/// Adds the `tool_use` block of the tool call `k`, at `index`: it starts
/// with an empty `input` and an empty `partial_json`, and one
/// `input_json_delta` follows per piece of its arguments.
fn add_tool_use_block(
  content : Content,
  k : Int32,
  index : Int32,
  out : Stream,
) -> Unit raise PastBound {
  let { declaration, strings, ids, .. } = content
  let call = strings.tool_calls[k]
  out.check_bound()
  out.push(
    NoWait,
    Some("content_block_start"),
    content_block_start(
      index,
      "{\"type\":\"tool_use\",\"id\":\{quoted(ids.calls[k])},\"name\":\{quoted(call.name)},\"input\":{}}",
    ),
  )
  // The empty first piece, as the vendor sends it, carries nothing, so it
  // takes no wait.
  out.push(
    NoWait,
    Some("content_block_delta"),
    content_block_delta(index, empty_json_delta),
  )
  for piece in pieces(call.arguments, declaration.chunk_size) {
    out.check_bound()
    let delta = "{\"type\":\"input_json_delta\",\"partial_json\":\{quoted(piece)}}"
    out.push(
      out.piece_wait(),
      Some("content_block_delta"),
      content_block_delta(index, delta),
    )
  }
  out.push(NoWait, Some("content_block_stop"), content_block_stop(index))
}

///|
/// Adds `message_delta`, which gives the stop members and the output
/// tokens, and `message_stop`, which ends the stream.
fn add_message_stop(content : Content, out : Stream) -> Unit {
  let { declaration, strings, .. } = content
  let stop_reason = messages_stop_reason(declaration, strings)
  let delta : Map[String, Json] = {
    "stop_reason": Json::string(stop_reason),
    "stop_sequence": messages_stop_sequence(stop_reason, content.request),
  }
  add_stop_details(delta, stop_reason)
  let message_delta : Json = {
    "type": "message_delta",
    "delta": Json::object(delta),
    "usage": { "output_tokens": count(declaration.usage.output) },
  }
  out.push(
    out.closing_wait(),
    Some("message_delta"),
    @template.compact_json(message_delta),
  )
  out.push(NoWait, Some("message_stop"), "{\"type\":\"message_stop\"}")
}

///|
/// The delta that opens the arguments of a `tool_use` block: an empty
/// `partial_json`.
let empty_json_delta : String = "{\"type\":\"input_json_delta\",\"partial_json\":\"\"}"

///|
/// The data of the `content_block_start` event of the block at `index`,
/// whose opening content is `block`, given as compact JSON.
fn content_block_start(index : Int32, block : String) -> String {
  "{\"type\":\"content_block_start\",\"index\":\{index},\"content_block\":\{block}}"
}

///|
/// The data of a `content_block_delta` event of the block at `index`,
/// whose delta is `delta`, given as compact JSON.
fn content_block_delta(index : Int32, delta : String) -> String {
  "{\"type\":\"content_block_delta\",\"index\":\{index},\"delta\":\{delta}}"
}

///|
/// The data of the `content_block_stop` event of the block at `index`.
fn content_block_stop(index : Int32) -> String {
  "{\"type\":\"content_block_stop\",\"index\":\{index}}"
}

///|
/// The data of Anthropic Messages' `error` event for `error` with the
/// message `message`: an `error` object with its type and message.
fn messages_error(error : MidStreamError, message : String) -> String {
  "{\"type\":\"error\",\"error\":{\"type\":\{quoted(error.kind.text)},\"message\":\{quoted(message)}}}"
}

///|
/// The `stop_details` of a refusal, whose `category` and `explanation`
/// take their documented value null.
let refusal_details : Json = {
  "type": "refusal",
  "category": Json::null(),
  "explanation": Json::null(),
}

///|
/// Adds `stop_details` to `members`, the stop members of a Messages reply
/// or of its `message_delta`, after the ones it has, when the stop reason
/// `stop_reason` is a refusal. No other stop reason carries it.
fn add_stop_details(members : Map[String, Json], stop_reason : String) -> Unit {
  if stop_reason == "refusal" {
    members["stop_details"] = refusal_details
  }
}

///|
/// Messages' usage member for `usage`: its two counts, with no cache
/// counts, as the replies of the guide on working with messages give it.
fn messages_usage(usage : Usage) -> Json {
  { "input_tokens": count(usage.input), "output_tokens": count(usage.output) }
}
