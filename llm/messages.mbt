///|
/// Anthropic's documented error types, in the order its reference lists
/// them.
let anthropic_error_types : ReadOnlyArray[String] = [
  "invalid_request_error", "authentication_error", "billing_error", "permission_error",
  "not_found_error", "conflict_error", "request_too_large", "rate_limit_error", "api_error",
  "timeout_error", "overloaded_error",
]

///|
/// The Messages reply of `declaration` with the strings `strings`, the
/// reply's id `id`, `model`, the request's JSON body `request`, the tool
/// calls' drawn call ids `calls` and the request-id header field
/// `request_id`: one `message` object, in the members and the order of the
/// replies in Anthropic's guide on working with messages, the "Hello!" and
/// the `max_tokens` one. Its content is the text block, unless the text is
/// empty, then a `tool_use` block per tool call, as in the tool-use guide's
/// reply; with neither it holds no block, as in the vendor's refusal. A
/// refusal also carries `stop_details`.
fn messages_reply(
  declaration : Declaration,
  strings : Strings,
  id~ : String,
  model~ : String,
  request~ : Json?,
  calls~ : FixedArray[String],
  request_id~ : (String, String),
) -> Reply {
  let tool_calls = strings.tool_calls
  let content : Array[Json] = Array(capacity=room(tool_calls.length(), fixed=1))
  if strings.text != "" {
    content.push({ "type": "text", "text": Json::string(strings.text) })
  }
  for k in 0..<tool_calls.length() {
    let call = tool_calls[k]
    content.push({
      "type": "tool_use",
      "id": Json::string(call_id(call, "toolu_", calls[k])),
      "name": Json::string(call.name),
      "input": tool_use_input(call),
    })
  }
  let stop_reason = messages_stop_reason(declaration, strings)
  let body : Map[String, Json] = {
    "id": Json::string(id),
    "type": "message",
    "role": "assistant",
    "content": Json::array(content),
    "model": Json::string(model),
    "stop_reason": Json::string(stop_reason),
    "stop_sequence": messages_stop_sequence(stop_reason, request),
  }
  add_stop_details(body, stop_reason)
  body["usage"] = messages_usage(declaration.usage)
  json_reply(Json::object(body), request_id)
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
  let parsed = @json.parse(call.arguments) catch { _ => Json::null() }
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
/// The Messages stream of `declaration` with the strings `strings`, whose
/// text and tool-call arguments are cut into pieces of the declaration's
/// chunk size unless they give the text's pieces, the reply's id `id`,
/// `model`, the request's JSON body `request`, the tool calls' drawn call
/// ids `calls` and the request-id header field `request_id`: events each
/// named with an `event:` line equal to its `type`, and one `data:` line of
/// compact JSON. `message_start` gives the message with no content, no stop
/// reason and the input tokens; the text block follows at index 0, with one
/// `text_delta` per piece, unless the text is empty; each tool call's
/// `tool_use` block follows at the next index, starting with an empty
/// `input` and an empty `partial_json`, with one `input_json_delta` per
/// piece of its arguments; then `message_delta` gives the stop members and
/// the output tokens, and `message_stop` ends the stream. There is no
/// `ping` event. A declared mid-stream error cuts the text after its
/// `after` code points, with no text block when none is sent, and follows
/// it as an `error` event with the message `strings.error_message`, in
/// place of the block's stop, the tool calls and every event after them.
fn messages_stream(
  declaration : Declaration,
  strings : Strings,
  id~ : String,
  model~ : String,
  request~ : Json?,
  calls~ : FixedArray[String],
  request_id~ : (String, String),
) -> Reply {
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
  let pace = Pace::new()
  let out = Stream::new(
    room(text_pieces.length(), more=tool_calls.length(), each=4, fixed=5),
  )
  let message : Json = {
    "id": Json::string(id),
    "type": "message",
    "role": "assistant",
    "content": [],
    "model": Json::string(model),
    "stop_reason": Json::null(),
    "stop_sequence": Json::null(),
    "usage": {
      "input_tokens": count(declaration.usage.input),
      "output_tokens": 0,
    },
  }
  out.push(
    NoWait,
    Some("message_start"),
    "{\"type\":\"message_start\",\"message\":\{@template.compact_json(message)}}",
  )
  // The text block comes first, at index 0.
  if has_text {
    out.push(
      NoWait,
      Some("content_block_start"),
      content_block_start(0, "{\"type\":\"text\",\"text\":\"\"}"),
    )
    for piece in text_pieces {
      // A stream over the bound is not sent, so it stops here.
      if out.over() {
        return out.reply(request_id)
      }
      let delta = "{\"type\":\"text_delta\",\"text\":\{quoted(piece)}}"
      out.push(
        pace.piece(),
        Some("content_block_delta"),
        content_block_delta(0, delta),
      )
    }
  }
  if declaration.error is Some(error) {
    // The error takes the wait a next piece would, and ends the stream.
    out.push(
      pace.piece(),
      Some("error"),
      messages_error(error, strings.error_message),
    )
    return out.reply(request_id)
  }
  if has_text {
    out.push(NoWait, Some("content_block_stop"), content_block_stop(0))
  }
  // Each tool call's block follows, at the next index.
  let first_call = if has_text { 1 } else { 0 }
  for k in 0..<tool_calls.length() {
    if out.over() {
      return out.reply(request_id)
    }
    let call = tool_calls[k]
    let index = first_call + k
    let id = call_id(call, "toolu_", calls[k])
    out.push(
      NoWait,
      Some("content_block_start"),
      content_block_start(
        index,
        "{\"type\":\"tool_use\",\"id\":\{quoted(id)},\"name\":\{quoted(call.name)},\"input\":{}}",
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
      if out.over() {
        return out.reply(request_id)
      }
      let delta = "{\"type\":\"input_json_delta\",\"partial_json\":\{quoted(piece)}}"
      out.push(
        pace.piece(),
        Some("content_block_delta"),
        content_block_delta(index, delta),
      )
    }
    out.push(NoWait, Some("content_block_stop"), content_block_stop(index))
  }
  let stop_reason = messages_stop_reason(declaration, strings)
  let delta : Map[String, Json] = {
    "stop_reason": Json::string(stop_reason),
    "stop_sequence": messages_stop_sequence(stop_reason, request),
  }
  add_stop_details(delta, stop_reason)
  let message_delta : Json = {
    "type": "message_delta",
    "delta": Json::object(delta),
    "usage": { "output_tokens": count(declaration.usage.output) },
  }
  out.push(
    pace.closing(),
    Some("message_delta"),
    @template.compact_json(message_delta),
  )
  out.push(NoWait, Some("message_stop"), "{\"type\":\"message_stop\"}")
  out.reply(request_id)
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
