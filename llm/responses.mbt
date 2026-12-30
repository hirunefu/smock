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
/// The Responses reply of `declaration` with the strings `strings`, the
/// reply's id `id`, the message item's id `message_id`, `created` (seconds
/// since the Unix epoch), `model`, the request's JSON body `request`, the
/// tool calls' drawn function call item ids `functions` and call ids
/// `calls`, and the request-id header field `request_id`: one Response
/// object, in the members and the order of the reference's examples, with
/// the example's fixed values. Its output holds the message item, left out
/// when tool calls follow empty text, then one `function_call` item per
/// tool call. A written stop reason is an incomplete reason, which makes
/// the reply and its message item incomplete; the function call items stay
/// completed.
fn responses_reply(
  declaration : Declaration,
  strings : Strings,
  id~ : String,
  message_id~ : String,
  created~ : Int64,
  model~ : String,
  request~ : Json?,
  functions~ : FixedArray[String],
  calls~ : FixedArray[String],
  request_id~ : (String, String),
) -> Reply {
  let status = responses_status(declaration)
  let tool_calls = strings.tool_calls
  let output : Array[Json] = Array(capacity=room(tool_calls.length(), fixed=1))
  if strings.has_content() {
    output.push(message_item(message_id, status, strings.text))
  }
  for k in 0..<tool_calls.length() {
    let call = tool_calls[k]
    output.push(
      function_call_item(
        call,
        id="fc_" + functions[k],
        call_id=call_id(call, "call_", calls[k]),
        arguments=call.arguments,
        status="completed",
      ),
    )
  }
  let body = response_object(
    id~,
    created~,
    model~,
    request~,
    status~,
    // An incomplete Response never completed.
    completed_at=if declaration.stop_reason is Some(_) {
      Json::null()
    } else {
      Json::number(created.to_double())
    },
    incomplete_details=incomplete_details(declaration),
    output=Json::array(output),
    usage=responses_usage(declaration.usage),
  )
  json_reply(Json::object(body), request_id)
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
/// The Response object whose id is `id`, `created_at` `created` (seconds
/// since the Unix epoch) and model `model`, with the members `status`,
/// `completed_at`, `incomplete_details`, `output` and `usage` given, and
/// the settings it copies from `request`, the request's JSON body, as its
/// members in order. Its members and their order are the reference's
/// examples', and the members the examples do not show, which the request
/// may set, sit in the alphabetical order the examples keep. Each setting
/// is copied as given, without being interpreted; one the request leaves
/// out takes the example's value, or is left out when the examples do not
/// show it. `service_tier` keeps the example's value, and `conversation`
/// is not copied.
fn response_object(
  id~ : String,
  created~ : Int64,
  model~ : String,
  request~ : Json?,
  status~ : String,
  completed_at~ : Json,
  incomplete_details~ : Json,
  output~ : Json,
  usage~ : Json,
) -> Map[String, Json] {
  let given = match request {
    Some(Object(members)) => Some(members)
    _ => None
  }
  let object : Map[String, Json] = Map([], capacity=40)
  object["id"] = Json::string(id)
  object["object"] = "response"
  object["access_programs"] = Json::null()
  object["created_at"] = Json::number(created.to_double())
  object["status"] = Json::string(status)
  copy_given(object, given, "background")
  object["completed_at"] = completed_at
  object["error"] = Json::null()
  object["incomplete_details"] = incomplete_details
  object["instructions"] = copied(given, "instructions", Json::null())
  object["max_output_tokens"] = copied(given, "max_output_tokens", Json::null())
  copy_given(object, given, "max_tool_calls")
  object["model"] = Json::string(model)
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
/// The Responses stream of `declaration` with the strings `strings`, whose
/// text and tool-call arguments are cut into pieces of the declaration's
/// chunk size unless they give the text's pieces, the reply's id `id`, the
/// message item's id `message_id`, the time `received` (milliseconds since
/// the Unix epoch), `model`, the request's JSON body `request`, the tool
/// calls' drawn function call item ids `functions` and call ids `calls`,
/// and the request-id header field `request_id`. Each event has an
/// `event:` line equal to its `type`, and one `data:` line of compact JSON
/// whose `sequence_number` counts from 0, in the members and the order of
/// the reference's stream example: `response.created` and
/// `response.in_progress` give the Response object in progress; the
/// message item is opened at `output_index` 0, then its `output_text` part,
/// then one `response.output_text.delta` follows per piece, and the part
/// and the item are closed, unless tool calls follow empty text: then there
/// is no message item. Each tool call's `function_call` item follows at the
/// next `output_index`, opened with empty arguments, then one
/// `response.function_call_arguments.delta` per piece of its arguments,
/// and its arguments and the item are closed. `response.completed`, or
/// `response.incomplete` when a stop reason is written, gives the whole
/// Response object. No `[DONE]` follows. The closing event's
/// `completed_at` is the time received until `Reply::complete` adds the
/// stream's waits. A declared mid-stream error cuts the text after its
/// `after` code points, with no message item when it cuts at 0, and
/// follows it as an `error` event with the message `strings.error_message`,
/// in place of the item's closing events, the tool calls and every event
/// after them, so the stream has no closing event.
fn responses_stream(
  declaration : Declaration,
  strings : Strings,
  id~ : String,
  message_id~ : String,
  received~ : Int64,
  model~ : String,
  request~ : Json?,
  functions~ : FixedArray[String],
  calls~ : FixedArray[String],
  request_id~ : (String, String),
) -> Reply {
  let created = received / 1000L
  let tool_calls = strings.tool_calls
  // The message item, the reply's first, unless tool calls follow empty
  // text, or a mid-stream error cuts the text at 0.
  let has_message = strings.has_content() && declaration.sends_text()
  let text_pieces = strings.sent_pieces(declaration)
  let pace = Pace::new()
  let out = ResponsesEvents::new(
    room(text_pieces.length(), more=tool_calls.length(), each=4, fixed=8),
  )
  // The Response in progress, the same in both opening events.
  let opening = response_object(
    id~,
    created~,
    model~,
    request~,
    status="in_progress",
    completed_at=Json::null(),
    incomplete_details=Json::null(),
    output=[],
    usage=Json::null(),
  )
  // Both opening events copy the settings the request gives, which may be
  // large, so their bytes are counted before the object is written once:
  // a stream they would take past the bound stops before them.
  let length = @template.compact_length(Json::object(opening))
  if out.passes(
      out.response_bytes("response.created", length) +
      out.response_bytes("response.in_progress", length, ahead=1),
    ) {
    return out.reply(request_id)
  }
  let opening = "\"response\":\{@template.compact_json(Json::object(opening))}"
  out.push(NoWait, "response.created", opening)
  out.push(NoWait, "response.in_progress", opening)
  let status = responses_status(declaration)
  // The items the closing event's Response holds, in output_index order.
  let output : Array[Json] = Array(capacity=room(tool_calls.length(), fixed=1))
  // What each event of the message item's text part gives first, its item
  // id and indexes, once the item is opened at output_index 0.
  let part_of = if has_message {
    let item_id = quoted(message_id)
    out.push(
      NoWait,
      "response.output_item.added",
      "\"output_index\":0,\"item\":{\"id\":\{item_id},\"type\":\"message\",\"status\":\"in_progress\",\"role\":\"assistant\",\"content\":[]}",
    )
    let part_of = "\"item_id\":\{item_id},\"output_index\":0,\"content_index\":0"
    out.push(
      NoWait,
      "response.content_part.added",
      "\{part_of},\"part\":\{@template.compact_json(output_text_part(""))}",
    )
    for piece in text_pieces {
      // A stream over the bound is not sent, so it stops here.
      if out.over() {
        return out.reply(request_id)
      }
      out.push(
        pace.piece(),
        "response.output_text.delta",
        "\{part_of},\"delta\":\{quoted(piece)}",
        after=no_logprobs,
      )
    }
    part_of
  } else {
    ""
  }
  if declaration.error is Some(error) {
    // The error takes the wait a next piece would, and ends the stream: it
    // has no closing event, so its waits complete nothing.
    out.push(
      pace.piece(),
      "error",
      responses_error(error, strings.error_message),
    )
    return out.reply(request_id)
  }
  if has_message {
    // Each closing event of the item carries the whole text.
    if out.over() {
      return out.reply(request_id)
    }
    // A reply with no piece waits before its first closing event. With
    // tool calls after it, the text is not empty, so it has a piece.
    out.push(
      pace.closing(),
      "response.output_text.done",
      "\{part_of},\"text\":\{quoted(strings.text)}",
      after=no_logprobs,
    )
    if out.over() {
      return out.reply(request_id)
    }
    out.push(
      pace.closing(),
      "response.content_part.done",
      "\{part_of},\"part\":\{@template.compact_json(output_text_part(strings.text))}",
    )
    if out.over() {
      return out.reply(request_id)
    }
    let item = message_item(message_id, status, strings.text)
    out.push(
      pace.closing(),
      "response.output_item.done",
      "\"output_index\":0,\"item\":\{@template.compact_json(item)}",
    )
    output.push(item)
  }
  for k in 0..<tool_calls.length() {
    if out.over() {
      return out.reply(request_id)
    }
    let call = tool_calls[k]
    let output_index = output.length()
    let item_id = "fc_" + functions[k]
    let call_id = call_id(call, "call_", calls[k])
    let added = function_call_item(
      call,
      id=item_id,
      call_id~,
      arguments="",
      status="in_progress",
    )
    out.push(
      NoWait,
      "response.output_item.added",
      "\"output_index\":\{output_index},\"item\":\{@template.compact_json(added)}",
    )
    let arguments_of = "\"item_id\":\{quoted(item_id)},\"output_index\":\{output_index}"
    for piece in pieces(call.arguments, declaration.chunk_size) {
      if out.over() {
        return out.reply(request_id)
      }
      out.push(
        pace.piece(),
        "response.function_call_arguments.delta",
        "\{arguments_of},\"delta\":\{quoted(piece)}",
      )
    }
    // An earlier item's closing events follow at once, so that a reply
    // waits only before its pieces; the last item's are the reply's first
    // closing events, which a reply with no piece waits before.
    let last = k == tool_calls.length() - 1
    // Each closing event of the item carries the whole arguments.
    if out.over() {
      return out.reply(request_id)
    }
    out.push(
      if last {
        pace.closing()
      } else {
        NoWait
      },
      "response.function_call_arguments.done",
      "\{arguments_of},\"arguments\":\{quoted(call.arguments)}",
    )
    if out.over() {
      return out.reply(request_id)
    }
    let item = function_call_item(
      call,
      id=item_id,
      call_id~,
      arguments=call.arguments,
      status="completed",
    )
    out.push(
      NoWait,
      "response.output_item.done",
      "\"output_index\":\{output_index},\"item\":\{@template.compact_json(item)}",
    )
    output.push(item)
  }
  // The closing event carries the whole text and every item.
  if out.over() {
    return out.reply(request_id)
  }
  // Until the waits are handed over, the Response completes when it is
  // received, as with no wait. An incomplete one never completes.
  let completes = declaration.stop_reason is None
  let response = response_object(
    id~,
    created~,
    model~,
    request~,
    status~,
    completed_at=if completes {
      Json::number(created.to_double())
    } else {
      Json::null()
    },
    incomplete_details=incomplete_details(declaration),
    output=Json::array(output),
    usage=responses_usage(declaration.usage),
  )
  let kind = if completes {
    "response.completed"
  } else {
    "response.incomplete"
  }
  // It copies the request's settings too, so its bytes are counted before
  // it is written.
  if out.passes(
      out.response_bytes(kind, @template.compact_length(Json::object(response))),
    ) {
    return out.reply(request_id)
  }
  let sequence_number = out.next
  out.push(
    pace.closing(),
    kind,
    "\"response\":\{@template.compact_json(Json::object(response))}",
  )
  out.reply(
    request_id,
    closing=if completes {
      Some({ received, response, sequence_number, })
    } else {
      None
    },
  )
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
/// The events of one Responses stream, numbered as they are added.
priv struct ResponsesEvents {
  /// The events so far.
  stream : Stream
  /// The `sequence_number` of the next event.
  mut next : Int32
}

///|
/// The events of a new stream, with room for `capacity` of them.
fn ResponsesEvents::new(capacity : Int32) -> ResponsesEvents {
  { stream: Stream::new(capacity), next: 0, }
}

///|
/// Whether the events so far take more than `max_reply_bytes`.
fn ResponsesEvents::over(self : ResponsesEvents) -> Bool {
  self.stream.over()
}

///|
/// The reply of the stream, with the request-id header field `request_id`
/// and the closing event `closing` its waits complete, none by default.
fn ResponsesEvents::reply(
  self : ResponsesEvents,
  request_id : (String, String),
  closing~ : Closing? = None,
) -> Reply {
  self.stream.reply(request_id, closing~)
}

///|
/// Whether events that take `bytes` bytes more, counted before they are
/// written, would take the stream past `max_reply_bytes`, as
/// `Stream::passes` says.
fn ResponsesEvents::passes(self : ResponsesEvents, bytes : Int64) -> Bool {
  self.stream.passes(bytes)
}

///|
/// The bytes that the event of type `kind` takes as it is sent when its
/// one member between `type` and `sequence_number` is `response`, a
/// Response object of `length` bytes of compact JSON, and its
/// `sequence_number` is that of the event `ahead` after the next one:
/// counted without writing the object.
fn ResponsesEvents::response_bytes(
  self : ResponsesEvents,
  kind : String,
  length : Int64,
  ahead~ : Int32 = 0,
) -> Int64 {
  let frame = event_data(kind, "\"response\":", self.next + ahead, "")
  // `event: `, the type and its line feed; `data: `, its line feed and the
  // blank line.
  (16 + kind.length() + utf8_length(frame)).to_int64() + length
}

///|
/// Adds the event of type `kind` whose members after `type` and before
/// `sequence_number` are `members`, and after it `after`, each given as
/// compact JSON, with the wait slot `wait` and the next `sequence_number`.
fn ResponsesEvents::push(
  self : ResponsesEvents,
  wait : WaitSlot,
  kind : String,
  members : String,
  after~ : String = "",
) -> Unit {
  let sequence_number = self.next
  self.next += 1
  self.stream.push(
    wait,
    Some(kind),
    event_data(kind, members, sequence_number, after),
  )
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
