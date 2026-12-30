///|
/// Whether the streamed request whose body is the JSON `request` asks for
/// Chat Completions' usage chunk: its `stream_options.include_usage` is
/// exactly `true`.
fn asks_for_usage(request : Json?) -> Bool {
  request is Some(Object(members)) &&
  members.get("stream_options") is Some(Object(options)) &&
  options.get("include_usage") is Some(True)
}

///|
/// The Chat Completions reply of `declaration` with the strings `strings`,
/// the reply's id `id`, `created` (seconds since the Unix epoch), `model`,
/// the tool calls' drawn call ids `calls` and the request-id header field
/// `request_id`: one `chat.completion` object, in the members and the
/// order of the reference's example, with the example's fixed values. With
/// tool calls, the message gives them after its content, as the reference's
/// "Functions" example does, and its content is null when the text is
/// empty.
fn chat_reply(
  declaration : Declaration,
  strings : Strings,
  id~ : String,
  created~ : Int64,
  model~ : String,
  calls~ : FixedArray[String],
  request_id~ : (String, String),
) -> Reply {
  let content = if strings.has_content() {
    Json::string(strings.text)
  } else {
    Json::null()
  }
  let message : Json = if strings.tool_calls.length() == 0 {
    {
      "role": "assistant",
      "content": content,
      "refusal": Json::null(),
      "annotations": [],
    }
  } else {
    {
      "role": "assistant",
      "content": content,
      "tool_calls": chat_tool_calls(strings.tool_calls, calls),
      "refusal": Json::null(),
      "annotations": [],
    }
  }
  let body : Json = {
    "id": Json::string(id),
    "object": "chat.completion",
    "created": Json::number(created.to_double()),
    "model": Json::string(model),
    "choices": [
      {
        "index": 0,
        "message": message,
        "logprobs": Json::null(),
        "finish_reason": Json::string(chat_finish_reason(declaration, strings)),
      },
    ],
    "usage": chat_usage(declaration.usage),
    "service_tier": "default",
  }
  json_reply(body, request_id)
}

///|
/// The `tool_calls` of a Chat Completions message: each of `tool_calls`,
/// with its call id from `calls`, the drawn ones, and its arguments as a
/// JSON string.
fn chat_tool_calls(
  tool_calls : ReadOnlyArray[ToolCall],
  calls : FixedArray[String],
) -> Json {
  let out : Array[Json] = Array(capacity=tool_calls.length())
  for i in 0..<tool_calls.length() {
    let call = tool_calls[i]
    out.push({
      "id": Json::string(call_id(call, "call_", calls[i])),
      "type": "function",
      "function": {
        "name": Json::string(call.name),
        "arguments": Json::string(call.arguments),
      },
    })
  }
  Json::array(out)
}

///|
/// The finish reason of `declaration`'s Chat Completions reply with the
/// strings `strings`: the stop reason written, or the one derived from the
/// content when none is. A word of the API needs no escaping in JSON.
fn chat_finish_reason(declaration : Declaration, strings : Strings) -> String {
  match declaration.stop_reason {
    Some(reason) => reason.word
    // Derived: a reply with tool calls asks for them, any other stops.
    None => if strings.tool_calls.length() > 0 { "tool_calls" } else { "stop" }
  }
}

///|
/// The Chat Completions stream of `declaration` with the strings
/// `strings`, whose text and tool-call arguments are cut into pieces of the
/// declaration's chunk size unless they give the text's pieces, the reply's
/// id `id`, `created` (seconds since the Unix epoch), `model`, the tool
/// calls' drawn call ids `calls` and the request-id header field
/// `request_id`:
/// `chat.completion.chunk` events with no `event:` line, each one `data:`
/// line of compact JSON with the same id, `created` and model. The opening
/// chunk gives the assistant's role and an empty content, or a null one
/// when tool calls follow no text, and one chunk follows per piece of the
/// text. Each tool call `k` then opens with a chunk that gives its index
/// `k`, call id, type and name, and empty arguments, and one chunk follows
/// per piece of its arguments, with the index alone. The closing chunk
/// gives the finish reason, and `[DONE]` ends the stream. With `usage`,
/// every chunk carries `"usage":null`, and the usage chunk, with no
/// choice, comes before `[DONE]`. A declared mid-stream error cuts the
/// text after its `after` code points and follows it as an error data
/// frame with the message `strings.error_message`, in place of the tool
/// calls and every chunk after them, so the stream has no end marker.
fn chat_stream(
  declaration : Declaration,
  strings : Strings,
  id~ : String,
  created~ : Int64,
  model~ : String,
  usage~ : Bool,
  calls~ : FixedArray[String],
  request_id~ : (String, String),
) -> Reply {
  let chunks = ChatChunks::new(id~, created~, model~, usage~)
  let tool_calls = strings.tool_calls
  let pace = Pace::new()
  let text_pieces = strings.sent_pieces(declaration)
  let opening = if strings.has_content() {
    "{\"role\":\"assistant\",\"content\":\"\"}"
  } else {
    "{\"role\":\"assistant\",\"content\":null}"
  }
  let out = Stream::new(
    room(text_pieces.length(), more=tool_calls.length(), fixed=4),
  )
  out.push(NoWait, None, chunks.chunk(opening, "null"))
  for piece in text_pieces {
    // A stream over the bound is not sent, so it stops here.
    if out.over() {
      return out.reply(request_id)
    }
    let delta = "{\"content\":\{quoted(piece)}}"
    out.push(pace.piece(), None, chunks.chunk(delta, "null"))
  }
  if declaration.error is Some(error) {
    // The error takes the wait a next piece would.
    out.push(pace.piece(), None, chat_error(error, strings.error_message))
    return out.reply(request_id)
  }
  for k in 0..<tool_calls.length() {
    if out.over() {
      return out.reply(request_id)
    }
    let call = tool_calls[k]
    let id = call_id(call, "call_", calls[k])
    out.push(
      NoWait,
      None,
      chunks.chunk(
        "{\"tool_calls\":[{\"index\":\{k},\"id\":\{quoted(id)},\"type\":\"function\",\"function\":{\"name\":\{quoted(call.name)},\"arguments\":\"\"}}]}",
        "null",
      ),
    )
    for piece in pieces(call.arguments, declaration.chunk_size) {
      if out.over() {
        return out.reply(request_id)
      }
      out.push(
        pace.piece(),
        None,
        chunks.chunk(
          "{\"tool_calls\":[{\"index\":\{k},\"function\":{\"arguments\":\{quoted(piece)}}}]}",
          "null",
        ),
      )
    }
  }
  out.push(
    pace.closing(),
    None,
    chunks.chunk("{}", "\"\{chat_finish_reason(declaration, strings)}\""),
  )
  if usage {
    out.push(NoWait, None, chunks.usage_chunk(declaration.usage))
  }
  out.push(NoWait, None, "[DONE]")
  out.reply(request_id)
}

///|
/// The data of Chat Completions' error frame for `error` with the message
/// `message`: an `error` object, in place of a chunk, whose `param` and
/// `code` are null.
fn chat_error(error : MidStreamError, message : String) -> String {
  "{\"error\":{\"message\":\{quoted(message)},\"type\":\{quoted(error.kind.text)},\"param\":null,\"code\":null}}"
}

///|
/// The chunks of one Chat Completions stream, which share their id,
/// `created` and model.
priv struct ChatChunks {
  /// The compact JSON every chunk begins with, up to its choices: the id,
  /// `object`, `created` and the model.
  head : String
  /// The compact JSON every chunk with a choice ends with, after the
  /// choice: `]}`, or `],"usage":null}` when the request asked for usage.
  tail : String
}

///|
/// The chunks of the stream whose id is `id`, `created` (seconds since the
/// Unix epoch) and `model`, each with `"usage":null` when `usage` is true.
fn ChatChunks::new(
  id~ : String,
  created~ : Int64,
  model~ : String,
  usage~ : Bool,
) -> ChatChunks {
  let created = @template.compact_json(Json::number(created.to_double()))
  let id = quoted(id)
  let model = quoted(model)
  {
    head: "{\"id\":\{id},\"object\":\"chat.completion.chunk\",\"created\":\{created},\"model\":\{model},\"choices\":[",
    tail: if usage {
      "],\"usage\":null}"
    } else {
      "]}"
    },
  }
}

///|
/// The chunk whose delta is `delta` and finish reason `finish_reason`, each
/// given as compact JSON.
fn ChatChunks::chunk(
  self : ChatChunks,
  delta : String,
  finish_reason : String,
) -> String {
  let choice = "{\"index\":0,\"delta\":"
  let middle = ",\"logprobs\":null,\"finish_reason\":"
  // The head and the delta can be long; the rest takes at most 84 code
  // units.
  let out = StringBuilder(
    size_hint=room(
      self.head.length(),
      more=delta.length(),
      fixed=choice.length() +
        middle.length() +
        finish_reason.length() +
        1 +
        self.tail.length(),
    ),
  )
  out.write_string(self.head)
  out.write_string(choice)
  out.write_string(delta)
  out.write_string(middle)
  out.write_string(finish_reason)
  out.write_char('}')
  out.write_string(self.tail)
  out.to_string()
}

///|
/// The usage chunk, which ends a stream whose request asked for usage: no
/// choice, and the usage member of `usage`.
fn ChatChunks::usage_chunk(self : ChatChunks, usage : Usage) -> String {
  "\{self.head}],\"usage\":\{@template.compact_json(chat_usage(usage))}}"
}

///|
/// Chat Completions' usage member for `usage`: its counts and their total,
/// with the detail objects of the reference's example, their counts 0.
fn chat_usage(usage : Usage) -> Json {
  {
    "prompt_tokens": count(usage.input),
    "completion_tokens": count(usage.output),
    "total_tokens": count(usage.input + usage.output),
    "prompt_tokens_details": { "cached_tokens": 0, "audio_tokens": 0 },
    "completion_tokens_details": {
      "reasoning_tokens": 0,
      "audio_tokens": 0,
      "accepted_prediction_tokens": 0,
      "rejected_prediction_tokens": 0,
    },
  }
}
