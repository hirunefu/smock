// Tests of the size bound through the package's public interface: the
// encoded reply, the JSON body or every event of the stream as it is sent,
// measured against 1 MiB, for each request and at load. Each test crosses
// the bound with the smallest input that does, in few events. They run on
// native and on wasm-gc with the same output.

///|
/// The reply of a declaration of `api`, by default `openai-chat`, with the
/// strings `strings`, to a request whose body is `request`, by default a
/// JSON request that does not stream.
fn sized_reply(
  strings : @llm.Strings,
  api~ : @llm.Api = OpenaiChat,
  chunk_size? : Int32,
  request~ : Json? = Some({ "model": "test-model" }),
) -> @llm.Reply {
  @llm.reply(
    @llm.Declaration(api~, chunk_size?),
    strings,
    request~,
    now=received,
    ids=@llm.ids_generator(7),
  )
}

///|
/// What `check_size` says of `reply`: `ok`, or the message.
fn verdict(reply : @llm.Reply) -> String {
  match reply.check_size() {
    Ok(_) => "ok"
    Err(message) => message
  }
}

///|
/// `count` copies of `text`.
fn repeated(text : String, count : Int32) -> String {
  let out = StringBuilder(size_hint=text.length() * count)
  for _ in 0..<count {
    out.write_string(text)
  }
  out.to_string()
}

///|
/// Text that takes `bytes` bytes of UTF-8 as a reply carries it: as many
/// two-byte characters (é) as fit, and ASCII after them, so that it takes
/// fewer UTF-16 code units than bytes.
fn text_of_bytes(bytes : Int32) -> String {
  repeated("é", bytes / 2) + repeated("a", bytes % 2)
}

///|
/// The bytes of the JSON body of `reply`, or `not written` when it has
/// none.
fn json_bytes(reply : @llm.Reply) -> String {
  match reply.body {
    Json(body) if body.length() > 0 => body.length().to_string()
    _ => "not written"
  }
}

///|
test "a JSON reply of exactly 1 MiB of UTF-8 is within the bound, and one byte more is over it and not written" {
  // The model takes one byte more in the second reply.
  let empty = sized_reply(@llm.Strings(model="m"))
  guard empty.body is Json(overhead) else { abort("not JSON") }
  // Each `é` of the text takes two bytes in the body, sent as itself in
  // UTF-8 (the size bound of docs/definition-files/llm-responses.md: "In
  // the JSON body and in each event's data, a string escapes `"` and `\`
  // ...; every other character, ..., is sent as itself in UTF-8, so `é`
  // takes 2 bytes ...").
  let text = text_of_bytes(1_048_576 - overhead.length())
  let at_bound = sized_reply(@llm.Strings(text~, model="m"))
  let over = sized_reply(@llm.Strings(text~, model="mm"))
  // The message of a JSON reply over the bound (the size bound of
  // docs/definition-files/llm-responses.md: "The message names the form
  // that passes the bound, at load and for a request alike: `the reply
  // takes more than 1 MiB as a JSON body`, or ...").
  inspect(
    "\{json_bytes(at_bound)}: \{verdict(at_bound)}\n\{json_bytes(over)}: \{verdict(over)}",
    content=(
      #|1048576: ok
      #|not written: the reply takes more than 1 MiB as a JSON body
    ),
  )
}

///|
/// The bytes `reply` takes on the wire, counted here as a client reads
/// them: the JSON body, or each event as an `event:` line when it has a
/// type, a `data:` line and a blank line, in UTF-8.
fn wire_bytes(reply : @llm.Reply) -> Int32 {
  match reply.body {
    Json(body) => body.length()
    Events(events) => {
      let mut bytes = 0
      for event in events {
        let lines = match event.event {
          Some(name) => "event: \{name}\ndata: \{event.data}\n\n"
          None => "data: \{event.data}\n\n"
        }
        bytes += @utf8.encode(lines).length()
      }
      bytes
    }
  }
}

///|
/// The strings of one piece, whose stream, the reply of a declaration of
/// `api` to a request whose body is `request`, by default one that sets
/// `stream: true`, takes exactly `bytes` bytes on the wire. The piece is
/// text of two-byte characters and ASCII, after `first`, by default none,
/// and the pieces `rest` follow it, by default none.
/// The model, the request's when it takes no byte, takes the bytes the text
/// cannot, since a Responses stream carries the text five times and the
/// model three.
fn strings_of_bytes(
  api : @llm.Api,
  bytes : Int32,
  request~ : Json = { "stream": true },
  first~ : String = "",
  rest~ : Array[String] = [],
) -> @llm.Strings {
  let strings = (text : Int32, model : Int32) => {
    @llm.Strings(
      chunks=ReadOnlyArray::from_array([first + text_of_bytes(text), ..rest]),
      model?=if model > 0 { Some(repeated("m", model)) } else { None },
    )
  }
  let size = (text : Int32, model : Int32) => {
    wire_bytes(sized_reply(strings(text, model), api~, request=Some(request)))
  }
  // What one more byte of the text and of the model add, and what the
  // rest takes. The text is never empty, since a Messages stream sends no
  // block for empty text.
  let per_text = size(2, 0) - size(1, 0)
  let per_model = size(1, 1) - size(1, 0)
  let overhead = size(1, 0) - per_text
  let mut model = 0
  while (bytes - overhead - model * per_model) % per_text != 0 {
    model += 1
  }
  strings((bytes - overhead - model * per_model) / per_text, model)
}

///|
test "a stream of exactly 1 MiB is within the bound, and one byte more is over it, counted in UTF-8 as the events are sent, event: lines included" {
  let out = []
  let streamed : Json? = Some({ "stream": true })
  // Each `é` of the text takes two bytes in the events' data, sent as
  // itself in UTF-8 (the size bound of
  // docs/definition-files/llm-responses.md: "every other character, ...,
  // is sent as itself in UTF-8, so `é` takes 2 bytes ...").
  for api in [@llm.Api::OpenaiChat, OpenaiResponses, AnthropicMessages] {
    let at_bound = sized_reply(
      strings_of_bytes(api, 1_048_576),
      api~,
      request=streamed,
    )
    let over = sized_reply(
      strings_of_bytes(api, 1_048_577),
      api~,
      request=streamed,
    )
    out.push(
      "\{api.name()}: \{wire_bytes(at_bound)}: \{verdict(at_bound)}; one byte more: \{verdict(over)}",
    )
  }
  inspect(
    out.join("\n"),
    content=(
      #|openai-chat: 1048576: ok; one byte more: the reply takes more than 1 MiB as a stream
      #|openai-responses: 1048576: ok; one byte more: the reply takes more than 1 MiB as a stream
      #|anthropic-messages: 1048576: ok; one byte more: the reply takes more than 1 MiB as a stream
    ),
  )
  // A stream that carries a character at each end of the lengths of its
  // UTF-8, which RFC 3629 gives (section 3: U+0000 to U+007F take 1 byte,
  // U+0080 to U+07FF 2, U+0800 to U+FFFF 3, U+10000 to U+10FFFF 4), and on
  // each side of the surrogates, which no character takes (U+10000 and
  // U+10FFFF are a pair of them in a String, D800 DC00 and DBFF DFFF), is
  // counted as the client reads it, in UTF-8 (the size bound of
  // docs/definition-files/llm-responses.md): exactly 1 MiB is within the
  // bound, and one byte more is over it.
  // Each of them, U+007F included, takes in the data the bytes RFC 3629
  // gives it, since none is escaped (the size bound: "every other
  // character, U+007F, U+2028, U+2029 and `/` included, is sent as itself
  // in UTF-8").
  let edges = [
    '\u{7F}', '\u{80}', '\u{7FF}', '\u{800}', '\u{D7FF}', '\u{E000}', '\u{FFFF}',
    '\u{10000}', '\u{10FFFF}',
  ]
  let counted = []
  for c in edges {
    let first = c.to_string()
    let at_bound = sized_reply(
      strings_of_bytes(OpenaiChat, 1_048_576, first~),
      request=streamed,
    )
    let over = sized_reply(
      strings_of_bytes(OpenaiChat, 1_048_577, first~),
      request=streamed,
    )
    counted.push(
      "U+\{c.to_int().to_string(radix=16).to_upper()}: \{wire_bytes(at_bound)}: \{verdict(at_bound)}; \{wire_bytes(over)}: \{verdict(over)}",
    )
  }
  inspect(
    counted.join("\n"),
    content=(
      #|U+7F: 1048576: ok; 1048577: the reply takes more than 1 MiB as a stream
      #|U+80: 1048576: ok; 1048577: the reply takes more than 1 MiB as a stream
      #|U+7FF: 1048576: ok; 1048577: the reply takes more than 1 MiB as a stream
      #|U+800: 1048576: ok; 1048577: the reply takes more than 1 MiB as a stream
      #|U+D7FF: 1048576: ok; 1048577: the reply takes more than 1 MiB as a stream
      #|U+E000: 1048576: ok; 1048577: the reply takes more than 1 MiB as a stream
      #|U+FFFF: 1048576: ok; 1048577: the reply takes more than 1 MiB as a stream
      #|U+10000: 1048576: ok; 1048577: the reply takes more than 1 MiB as a stream
      #|U+10FFFF: 1048576: ok; 1048577: the reply takes more than 1 MiB as a stream
    ),
  )
  // A Responses stream's closing event, `response.completed`, is counted
  // with its `sequence_number`, which counts from 0, one more each event
  // (docs/definition-files/llm-apis.md, The Responses stream). One empty
  // piece after the text numbers it 9, the last number of one digit, and
  // 91 number it 99, the last of two (an empty element of `chunks` is a
  // piece like any other, with an event of its own: llm-responses.md,
  // Chunks). Each stream is within the bound at exactly 1 MiB, and over it
  // at one byte more (the size bound).
  let closing = []
  for empty in [1, 91] {
    let rest = Array::make(empty, "")
    let at_bound = sized_reply(
      strings_of_bytes(OpenaiResponses, 1_048_576, rest~),
      api=OpenaiResponses,
      request=streamed,
    )
    let over = sized_reply(
      strings_of_bytes(OpenaiResponses, 1_048_577, rest~),
      api=OpenaiResponses,
      request=streamed,
    )
    closing.push(
      "\{last_event_type(at_bound)} numbered \{last_sequence_number(at_bound)}: \{wire_bytes(at_bound)}: \{verdict(at_bound)}; one byte more: \{verdict(over)}",
    )
  }
  inspect(
    closing.join("\n"),
    content=(
      #|response.completed numbered 9: 1048576: ok; one byte more: the reply takes more than 1 MiB as a stream
      #|response.completed numbered 99: 1048576: ok; one byte more: the reply takes more than 1 MiB as a stream
    ),
  )
}

///|
/// The type of the last event of `reply`, a stream: its `event:` line, or
/// `none`.
fn last_event_type(reply : @llm.Reply) -> String {
  match reply.body {
    Events(events) =>
      match events.last() {
        Some({ event: Some(name), .. }) => name
        _ => "none"
      }
    Json(_) => "not a stream"
  }
}

///|
/// The `sequence_number` of the last event of `reply`, a Responses stream,
/// as its data gives it, or `none`.
fn last_sequence_number(reply : @llm.Reply) -> String {
  guard reply.body is Events(events) && events.last() is Some(event) else {
    return "none"
  }
  let data = @json.parse(event.data) catch { _ => return "none" }
  match data {
    { "sequence_number": Number(n, ..), .. } => n.to_int().to_string()
    _ => "none"
  }
}

///|
/// What becomes of `reply`, a stream over the bound, as the test shows it:
/// its verdict, and whether it was cut short once it passed 1 MiB, so that
/// it passes the bound by less than its largest event.
fn cut_short(reply : @llm.Reply) -> String {
  guard reply.body is Events(events) else { return "not a stream" }
  let mut largest = 0
  for event in events {
    let bytes = @utf8.encode(event.data).length() + 64
    if bytes > largest {
      largest = bytes
    }
  }
  let past = wire_bytes(reply) - 1_048_576
  "\{verdict(reply)}; cut short: \{past > 0 && past <= largest}"
}

///|
test "a stream that passes the bound is cut short soon after, so a long text, long arguments or a long model is never encoded whole" {
  let streamed : Json? = Some({ "stream": true })
  // Each one would take 2 MiB or more as a whole stream.
  let long_text = @llm.Strings(text=repeated("a", 20_000))
  let out = []
  for api in [@llm.Api::OpenaiChat, OpenaiResponses, AnthropicMessages] {
    let reply = sized_reply(long_text, api~, chunk_size=1, request=streamed)
    out.push("\{api.name()}, a long text: \{cut_short(reply)}")
  }
  let call = @llm.ToolCall(
    name="f",
    arguments=Json::string(repeated("a", 20_000)),
  )
  let long_arguments = sized_reply(
    @llm.Strings(tool_calls=[call]),
    chunk_size=1,
    request=streamed,
  )
  out.push("openai-chat, long arguments: \{cut_short(long_arguments)}")
  let long_arguments = sized_reply(
    @llm.Strings(tool_calls=[call]),
    api=OpenaiResponses,
    chunk_size=1,
    request=streamed,
  )
  out.push("openai-responses, long arguments: \{cut_short(long_arguments)}")
  let long_arguments = sized_reply(
    @llm.Strings(tool_calls=[call]),
    api=AnthropicMessages,
    chunk_size=1,
    request=streamed,
  )
  out.push("anthropic-messages, long arguments: \{cut_short(long_arguments)}")
  let long_model = sized_reply(
    @llm.Strings(text=repeated("a", 400), model=repeated("m", 10_000)),
    chunk_size=1,
    request=streamed,
  )
  out.push("openai-chat, a long model: \{cut_short(long_model)}")
  inspect(
    out.join("\n"),
    content=(
      #|openai-chat, a long text: the reply takes more than 1 MiB as a stream; cut short: true
      #|openai-responses, a long text: the reply takes more than 1 MiB as a stream; cut short: true
      #|anthropic-messages, a long text: the reply takes more than 1 MiB as a stream; cut short: true
      #|openai-chat, long arguments: the reply takes more than 1 MiB as a stream; cut short: true
      #|openai-responses, long arguments: the reply takes more than 1 MiB as a stream; cut short: true
      #|anthropic-messages, long arguments: the reply takes more than 1 MiB as a stream; cut short: true
      #|openai-chat, a long model: the reply takes more than 1 MiB as a stream; cut short: true
    ),
  )
}

///|
/// The bytes `events` take on the wire, counted as `wire_bytes` counts
/// them.
fn events_bytes(events : ArrayView[@llm.Event]) -> Int32 {
  let mut bytes = 0
  for event in events {
    let lines = match event.event {
      Some(name) => "event: \{name}\ndata: \{event.data}\n\n"
      None => "data: \{event.data}\n\n"
    }
    bytes += @utf8.encode(lines).length()
  }
  bytes
}

///|
/// What the `openai-chat` chunk whose data is `data` carries, in the words
/// of the order of docs/definition-files/llm-responses.md's Streams: the
/// opening chunk, a piece of the text, a tool call's opening chunk, a piece
/// of its arguments, the closing chunk or the end marker.
fn chat_chunk_kind(data : String) -> String {
  if data == "[DONE]" {
    return "the end marker"
  }
  let chunk = @json.parse(data) catch { _ => return "not JSON" }
  match chunk {
    {
      "choices": [{ "delta": { "tool_calls": [{ "id": _, .. }], .. }, .. }],
      ..
    } => "a tool call's opening chunk"
    { "choices": [{ "delta": { "tool_calls": _, .. }, .. }], .. } =>
      "a piece of a tool call's arguments"
    { "choices": [{ "delta": { "role": _, .. }, .. }], .. } =>
      "the opening chunk"
    { "choices": [{ "delta": { "content": _, .. }, .. }], .. } =>
      "a piece of the text"
    { "choices": [{ "finish_reason": String(_), .. }], .. } =>
      "the closing chunk"
    _ => "another chunk"
  }
}

///|
/// Where `reply`, a stream, stopped, as the test of the first event past
/// the bound shows it: its verdict, how many events it wrote, what the last
/// carries as `kind` names it, and whether that event is the first past
/// 1 MiB: the events before it take at most 1 MiB, and with it more.
fn stopped(reply : @llm.Reply, kind : (String) -> String) -> String {
  guard reply.body is Events(events) && events.length() > 0 else {
    return "no event"
  }
  let last = events.length() - 1
  let first_past = events_bytes(events[:last]) <= 1_048_576 &&
    events_bytes(events[:]) > 1_048_576
  "\{verdict(reply)}; \{events.length()} events, the last \{kind(events[last].data)}, the first past 1 MiB: \{first_past}"
}

///|
test "a Chat stream stops at the first event past the bound: text that ends exactly at 1 MiB goes on to its tool call's opening chunk, and one byte more stops at the text" {
  // A stream checks the bound before each piece and before each tool call,
  // and stops at the first of these checks after the event that passed the
  // bound, and the client gets the size bound's message
  // (docs/definition-files/llm-responses.md, The size bound, as the
  // fiftieth round of #275's answers had it reworded, point 9): here no
  // event comes between the two; the stream's events come in the
  // order of its Streams: the opening chunk, a chunk per piece of the text,
  // then each tool call's opening chunk and the pieces of its arguments.
  // The text is one piece, whose last byte reaches the bound exactly, or
  // passes it by one (#336, cut-off streams).
  let streamed : Json? = Some({ "stream": true })
  let call = @llm.ToolCall(name="get_weather", arguments={ "city": "Paris" })
  let reply_of = (text : String) => {
    sized_reply(
      @llm.Strings(chunks=[text], tool_calls=[call]),
      request=streamed,
    )
  }
  // The bytes the opening chunk and the piece take.
  let first_two = (text : String) => {
    guard reply_of(text).body is Events(events) else { abort("not a stream") }
    events_bytes(events[:2])
  }
  let per_text = first_two("é") - first_two("a")
  let overhead = first_two("a") - per_text
  let at_bound = reply_of(text_of_bytes((1_048_576 - overhead) / per_text))
  let one_more = reply_of(text_of_bytes((1_048_577 - overhead) / per_text))
  inspect(
    [
      "the text up to exactly 1 MiB: \{stopped(at_bound, chat_chunk_kind)}",
      "one byte more: \{stopped(one_more, chat_chunk_kind)}",
    ].join("\n"),
    content=(
      #|the text up to exactly 1 MiB: the reply takes more than 1 MiB as a stream; 3 events, the last a tool call's opening chunk, the first past 1 MiB: true
      #|one byte more: the reply takes more than 1 MiB as a stream; 2 events, the last a piece of the text, the first past 1 MiB: true
    ),
  )
}

///|
/// The `type` of the event whose data is `data`: an `openai-responses` or
/// `anthropic-messages` event repeats its event type there.
fn data_type(data : String) -> String {
  let event = @json.parse(data) catch { _ => return "not JSON" }
  match event {
    { "type": String(kind), .. } => kind
    _ => "no type"
  }
}

///|
/// The bytes on the wire of the events of `reply`, a stream, up to and with
/// the first one whose data `kind` names `wanted`.
fn bytes_through(
  reply : @llm.Reply,
  kind : (String) -> String,
  wanted : String,
) -> Int32 {
  guard reply.body is Events(events) else { abort("not a stream") }
  for i, event in events {
    if kind(event.data) == wanted {
      return events_bytes(events[:i + 1])
    }
  }
  abort("no event \{wanted}")
}

///|
/// The knobs `(a, b)` with which `size(a, b)` is exactly `target` bytes:
/// each unit of `a`, from 1, adds the same bytes, and `b` is the smallest
/// from 0 with which the bytes left are a whole number of those units.
fn reaching(target : Int32, size : (Int32, Int32) -> Int32) -> (Int32, Int32) {
  for b in 0..<64 {
    let per_a = size(2, b) - size(1, b)
    let left = target - (size(1, b) - per_a)
    if left >= per_a && left % per_a == 0 && size(left / per_a, b) == target {
      return (left / per_a, b)
    }
  }
  abort("nothing reaches \{target} bytes")
}

///|
/// Where `reply`, a stream, stopped, as the tests of each place a stream
/// checks the bound show it: its verdict, what the last event carries as
/// `kind` names it, and whether that event is the first past 1 MiB: the
/// events before it take at most 1 MiB, and with it more. Unlike `stopped`,
/// it leaves out how many events were written, which the empty pieces that
/// fill some of those streams change.
fn stopped_at(reply : @llm.Reply, kind : (String) -> String) -> String {
  guard reply.body is Events(events) && events.length() > 0 else {
    return "no event"
  }
  let last = events.length() - 1
  let first_past = events_bytes(events[:last]) <= 1_048_576 &&
    events_bytes(events[:]) > 1_048_576
  "\{verdict(reply)}; the last \{kind(events[last].data)}, the first past 1 MiB: \{first_past}"
}

///|
test "a Responses stream stops at the first event past the bound, at each event after which it checks: one that ends exactly at 1 MiB goes on, and one byte more stops there" {
  // A stream checks the bound before each piece, before each tool call and
  // before each `.done` event, and counts the closing event before it
  // writes it; it stops at the first of these checks after the event that
  // passed the bound, and the client gets the size bound's message
  // (docs/definition-files/llm-responses.md, The size bound, as the
  // fiftieth round of #275's answers had it reworded, point 9): here no
  // event comes between the two. The events come in the order of
  // docs/definition-files/llm-apis.md, The Responses stream: the two
  // opening events, the message item added and its part, a delta per
  // piece, the text done, the part done and the item done; then each
  // function call item added, a delta per piece of its arguments, the
  // arguments done and the item done; then `response.completed`. The event
  // types are those of OpenAI's reference, Responses streaming events
  // (https://developers.openai.com/api/reference/resources/responses/streaming-events,
  // read on 2026-12-02). In each pair below, the events up to the one
  // named take exactly 1 MiB, then one byte more (#336, cut-off streams).
  // The text, or a function call's arguments, is one piece; the model,
  // empty pieces after the text, or the function's name take the bytes it
  // cannot. Every reply is to a request that sets `stream: true`.
  let streamed : Json? = Some({ "stream": true })
  let responses = (strings : @llm.Strings) => {
    sized_reply(
      strings,
      api=OpenaiResponses,
      chunk_size=1_000_000,
      request=streamed,
    )
  }
  // The model of `b` bytes, or the request's, which takes none.
  let model = (b : Int32) => if b > 0 { Some(repeated("m", b)) } else { None }
  // The message item's text, of `a` bytes, then `empty` empty pieces.
  let text = (a : Int32, model : String?, empty : Int32) => {
    let chunks = [text_of_bytes(a)]
    for _ in 0..<empty {
      chunks.push("")
    }
    responses(@llm.Strings(chunks=ReadOnlyArray::from_array(chunks), model?))
  }
  // Function calls after empty text, so with no message item: the first
  // one's arguments take `a` bytes and its name is `name`, then `more`
  // calls follow whose arguments are `{}`.
  let calls = (a : Int32, model : String?, name : String, more : Int32) => {
    let tool_calls = [
      @llm.ToolCall::from_text(name~, arguments=text_of_bytes(a)),
    ]
    for _ in 0..<more {
      tool_calls.push(@llm.ToolCall::from_text(name="g", arguments="{}"))
    }
    responses(
      @llm.Strings(tool_calls=ReadOnlyArray::from_array(tool_calls), model?),
    )
  }
  let out = []
  let pair = (
    place : String,
    wanted : String,
    reply_of : (Int32, Int32) -> @llm.Reply,
  ) => {
    let size = (a : Int32, b : Int32) => {
      bytes_through(reply_of(a, b), data_type, wanted)
    }
    let (a, b) = reaching(1_048_576, size)
    out.push(
      "\{place} up to exactly 1 MiB: \{stopped_at(reply_of(a, b), data_type)}",
    )
    let (a, b) = reaching(1_048_577, size)
    out.push("one byte more: \{stopped_at(reply_of(a, b), data_type)}")
  }
  pair("the text's delta", "response.output_text.delta", (a, b) => {
    text(a, model(b), 0)
  })
  // The text is twice in these events, and so is the model: empty pieces
  // after the text, each an event of its own, take the odd byte.
  pair("the text done", "response.output_text.done", (a, b) => text(a, None, b))
  pair("the part done", "response.content_part.done", (a, b) => {
    text(a, model(b), 0)
  })
  pair(
    "the first of two function call items done",
    "response.output_item.done",
    (a, b) => calls(a, model(b), "f", 1),
  )
  pair(
    "a function call's arguments' delta",
    "response.function_call_arguments.delta",
    (a, b) => calls(a, model(b), "f", 0),
  )
  // The arguments are twice in these events, and the name once.
  pair(
    "a function call's arguments done",
    "response.function_call_arguments.done",
    (a, b) => calls(a, None, repeated("f", b + 1), 0),
  )
  // The closing event copies the request's settings, so its bytes are
  // counted before it is written, and a stream it would take past the
  // bound ends without it (the test of copied settings below): at exactly
  // 1 MiB, no event written is past the bound.
  pair("the last function call item done", "response.output_item.done", (a, b) => {
    calls(a, model(b), "f", 0)
  })
  inspect(
    out.join("\n"),
    content=(
      #|the text's delta up to exactly 1 MiB: the reply takes more than 1 MiB as a stream; the last response.output_text.done, the first past 1 MiB: true
      #|one byte more: the reply takes more than 1 MiB as a stream; the last response.output_text.delta, the first past 1 MiB: true
      #|the text done up to exactly 1 MiB: the reply takes more than 1 MiB as a stream; the last response.content_part.done, the first past 1 MiB: true
      #|one byte more: the reply takes more than 1 MiB as a stream; the last response.output_text.done, the first past 1 MiB: true
      #|the part done up to exactly 1 MiB: the reply takes more than 1 MiB as a stream; the last response.output_item.done, the first past 1 MiB: true
      #|one byte more: the reply takes more than 1 MiB as a stream; the last response.content_part.done, the first past 1 MiB: true
      #|the first of two function call items done up to exactly 1 MiB: the reply takes more than 1 MiB as a stream; the last response.output_item.added, the first past 1 MiB: true
      #|one byte more: the reply takes more than 1 MiB as a stream; the last response.output_item.done, the first past 1 MiB: true
      #|a function call's arguments' delta up to exactly 1 MiB: the reply takes more than 1 MiB as a stream; the last response.function_call_arguments.done, the first past 1 MiB: true
      #|one byte more: the reply takes more than 1 MiB as a stream; the last response.function_call_arguments.delta, the first past 1 MiB: true
      #|a function call's arguments done up to exactly 1 MiB: the reply takes more than 1 MiB as a stream; the last response.output_item.done, the first past 1 MiB: true
      #|one byte more: the reply takes more than 1 MiB as a stream; the last response.function_call_arguments.done, the first past 1 MiB: true
      #|the last function call item done up to exactly 1 MiB: the reply takes more than 1 MiB as a stream; the last response.output_item.done, the first past 1 MiB: false
      #|one byte more: the reply takes more than 1 MiB as a stream; the last response.output_item.done, the first past 1 MiB: true
    ),
  )
}

///|
/// What the `anthropic-messages` event whose data is `data` carries: its
/// type, with the type of the block a `content_block_start` opens, and for
/// a `content_block_delta` the type of its delta, or the empty
/// `partial_json` that opens a tool call's arguments.
fn messages_event_kind(data : String) -> String {
  let event = @json.parse(data) catch { _ => return "not JSON" }
  match event {
    {
      "type": "content_block_start",
      "content_block": { "type": String(block), .. },
      ..
    } => "a \{block} block's content_block_start"
    {
      "type": "content_block_delta",
      "delta": { "type": "input_json_delta", "partial_json": "", .. },
      ..
    } => "the empty partial_json"
    {
      "type": "content_block_delta",
      "delta": { "type": String(delta), .. },
      ..
    } => "a \{delta}"
    { "type": String(kind), .. } => kind
    _ => "no type"
  }
}

///|
test "a Messages stream stops at the first event past the bound before a tool call's block: a text block that ends exactly at 1 MiB goes on to the call, and one byte more stops at its content_block_stop" {
  // A stream checks the bound before each piece and before each tool call,
  // and stops at the first of these checks after the event that passed the
  // bound; the few events in between are written too, such as those that
  // open a tool call; the client gets the size bound's message
  // (docs/definition-files/llm-responses.md, The size bound, as the
  // maintainer's fiftieth round of #275's answers had it reworded, point
  // 9). The events come in the order of
  // docs/definition-files/llm-apis.md, Messages streams: `message_start`,
  // the text block (`content_block_start`, a `text_delta` per piece,
  // `content_block_stop`), then each tool call's `tool_use` block
  // (`content_block_start`, the empty `partial_json`, a delta per piece of
  // its arguments, `content_block_stop`), as in the event flow and the
  // tool-use stream of Anthropic's Streaming messages
  // (https://platform.claude.com/docs/en/build-with-claude/streaming, read
  // on 2026-12-02). The text is one piece; the events up to the text
  // block's `content_block_stop` take exactly 1 MiB, then one byte more
  // (#336, cut-off streams). At the bound the stream goes on to the tool
  // call's block, whose `content_block_start` passes the bound, and stops
  // at its next check, before the first piece of the call's arguments: the
  // empty `partial_json` between them is written too, the sixth event.
  let streamed : Json? = Some({ "stream": true })
  let call = @llm.ToolCall(name="get_weather", arguments={
    "location": "San Francisco, CA",
  })
  let reply_of = (a : Int32, b : Int32) => {
    sized_reply(
      @llm.Strings(
        chunks=[text_of_bytes(a)],
        tool_calls=[call],
        model?=if b > 0 { Some(repeated("m", b)) } else { None },
      ),
      api=AnthropicMessages,
      request=streamed,
    )
  }
  let size = (a : Int32, b : Int32) => {
    bytes_through(reply_of(a, b), messages_event_kind, "content_block_stop")
  }
  let (a, b) = reaching(1_048_576, size)
  let at_bound = reply_of(a, b)
  let goes_on = match at_bound.body {
    Events(events) =>
      events
      .iter()
      .any(event => {
        messages_event_kind(event.data) ==
        "a tool_use block's content_block_start"
      })
    Json(_) => false
  }
  let (a, b) = reaching(1_048_577, size)
  inspect(
    [
      "the text block up to exactly 1 MiB: \{verdict(at_bound)}; it goes on to the tool call's block: \{goes_on}",
      "where it stops: \{stopped(at_bound, messages_event_kind)}",
      "one byte more: \{stopped_at(reply_of(a, b), messages_event_kind)}",
    ].join("\n"),
    content=(
      #|the text block up to exactly 1 MiB: the reply takes more than 1 MiB as a stream; it goes on to the tool call's block: true
      #|where it stops: the reply takes more than 1 MiB as a stream; 6 events, the last the empty partial_json, the first past 1 MiB: false
      #|one byte more: the reply takes more than 1 MiB as a stream; the last content_block_stop, the first past 1 MiB: true
    ),
  )
}

///|
/// What the load check says of `strings` on a declaration of `api`, by
/// default `openai-chat`, with the chunk size `chunk_size`: `ok`, or the
/// message.
fn at_load(
  strings : @llm.Strings,
  api~ : @llm.Api = OpenaiChat,
  chunk_size? : Int32,
) -> String {
  match @llm.check_reply_size(@llm.Declaration(api~, chunk_size?), strings) {
    Ok(_) => "ok"
    Err(message) => message
  }
}

///|
test "at load, a reply as written is encoded as the JSON reply and as a stream, and either one over the bound is a load error" {
  let short = @llm.Strings(text=repeated("a", 6_000))
  inspect(
    [
      "6,000 characters: \{at_load(short)}",
      "6,000 characters in pieces of 1: \{at_load(short, chunk_size=1)}",
      "1 MiB: \{at_load(@llm.Strings(text=repeated("a", 1_048_576)))}",
    ].join("\n"),
    content=(
      #|6,000 characters: ok
      #|6,000 characters in pieces of 1: the reply takes more than 1 MiB as a stream
      #|1 MiB: the reply takes more than 1 MiB as a JSON body and as a stream
    ),
  )
}

///|
test "at load, the stream is the one a request with stream and stream_options.include_usage true gets, with no model of its own" {
  let with_usage : Json = {
    "stream": true,
    "stream_options": { "include_usage": true },
  }
  let at_bound = strings_of_bytes(OpenaiChat, 1_048_576, request=with_usage)
  let over = strings_of_bytes(OpenaiChat, 1_048_577, request=with_usage)
  let without_usage = sized_reply(over, request=Some({ "stream": true }))
  let with_model = sized_reply(
    at_bound,
    request=Some({
      "model": "m",
      "stream": true,
      "stream_options": { "include_usage": true },
    }),
  )
  inspect(
    [
      "at the bound: \{at_load(at_bound)}",
      "one byte over: \{at_load(over)}",
      "the same strings, without the usage chunk: \{verdict(without_usage)}",
      "the strings at the bound, to a request that gives a model: \{verdict(with_model)}",
    ].join("\n"),
    content=(
      #|at the bound: ok
      #|one byte over: the reply takes more than 1 MiB as a stream
      #|the same strings, without the usage chunk: ok
      #|the strings at the bound, to a request that gives a model: the reply takes more than 1 MiB as a stream
    ),
  )
}

///|
/// The bytes the first two events of `events` take on the wire, counted as
/// `wire_bytes` counts them.
fn first_two_bytes(events : Array[@llm.Event]) -> Int32 {
  let mut bytes = 0
  for event in events[:2] {
    let name = event.event.unwrap_or("")
    bytes += @utf8.encode("event: \{name}\ndata: \{event.data}\n\n").length()
  }
  bytes
}

///|
/// What becomes of `reply`, a stream, as the test of copied settings shows
/// it: its verdict, how many events it wrote, the type of the last, and the
/// bytes its first two take on the wire when it wrote them.
fn copied_outline(reply : @llm.Reply) -> String {
  guard reply.body is Events(events) else { return "not a stream" }
  let last = match events.last() {
    Some({ event: Some(name), .. }) => name
    _ => "none"
  }
  let opening = if events.length() >= 2 {
    "; the first two: \{first_two_bytes(events)} bytes"
  } else {
    ""
  }
  "\{verdict(reply)}; \{events.length()} events, the last \{last}\{opening}"
}

///|
test "a Responses stream counts the request's settings it copies before it writes them: opening events that would pass the bound are not written, nor is a closing event that would" {
  let strings = @llm.Strings(text="Hi")
  let copying = (instructions : String) => {
    sized_reply(
      strings,
      api=OpenaiResponses,
      request=Some({
        "model": "gpt-6-astra",
        "stream": true,
        "instructions": Json::string(instructions),
      }),
    )
  }
  // Each character of the instructions takes one byte in each opening
  // event, and the two take an even number of bytes without them.
  guard copying("").body is Events(events) else { abort("not a stream") }
  let at_bound = repeated("a", (1_048_576 - first_two_bytes(events)) / 2)
  // One character more takes the two opening events, counted together,
  // past the bound, and the stream then writes no event: `0 events, the
  // last none` (the size bound of docs/definition-files/llm-responses.md:
  // "It counts a Responses stream's opening and closing events before it
  // writes them, the two opening events, `response.created` and
  // `response.in_progress`, together, ... A Responses stream whose
  // opening events would pass the bound writes no event.").
  inspect(
    [
      "opening events of exactly 1 MiB: \{copied_outline(copying(at_bound))}",
      "one character more: \{copied_outline(copying(at_bound + "a"))}",
      "a third of 1 MiB, copied three times: \{copied_outline(copying(repeated("a", 350_000)))}",
    ].join("\n"),
    content=(
      #|opening events of exactly 1 MiB: the reply takes more than 1 MiB as a stream; 4 events, the last response.content_part.added; the first two: 1048576 bytes
      #|one character more: the reply takes more than 1 MiB as a stream; 0 events, the last none
      #|a third of 1 MiB, copied three times: the reply takes more than 1 MiB as a stream; 8 events, the last response.output_item.done; the first two: 701308 bytes
    ),
  )
}
