// LLM responses: a reply declared by its content, written in one LLM API's
// wire form. The package does no I/O and draws no wait: the definitions
// read and check a declaration with its vocabularies, and the engine hands
// it the declaration's strings, the request, the time and the ids
// generator for each request.

///|
/// What smock sends for an LLM response, beside its status and the Stub's
/// own header fields.
pub struct Reply {
  /// The Content-Type smock sets, in place of any the Stub gives:
  /// `application/json` for the JSON reply, `text/event-stream` for the
  /// stream.
  content_type : String
  /// The request-id header field smock adds, as its name, in lower case,
  /// and its value, unless the Stub gives a field of that name: then the
  /// Stub's field takes its place.
  request_id : (String, String)
  /// The JSON reply, or the stream's events.
  body : ReplyBody
  /// What the waits of the stream complete, its closing event, or `None`
  /// when no event depends on them.
  priv closing : Closing?
  /// Whether the reply takes more than `max_reply_bytes` once encoded. It
  /// is then not to be sent: `check_size` says so.
  priv over : Bool
}

///|
/// The two forms of a reply. The request decides between them: a request
/// whose body is a JSON object with `stream` exactly `true` gets the
/// stream, any other the JSON reply.
pub enum ReplyBody {
  /// The reply as one JSON document, in UTF-8.
  Json(Bytes)
  /// The reply as Server-Sent Events, in the order they are sent, the
  /// API's end marker included.
  Events(Array[Event])
}

///|
/// One Server-Sent Event of a streamed reply, with its wait slot.
pub struct Event {
  /// The wait the event takes before it is written.
  wait : WaitSlot
  /// The event type, sent as an `event:` line, or `None` for none.
  event : String?
  /// The data: one line of compact JSON, or the API's end marker.
  data : String
}

///|
/// Where a wait of the stream's pacing goes. The package draws no wait: the
/// engine draws one for each slot that takes one.
pub enum WaitSlot {
  /// No wait: the event follows the one before it at once, or the head
  /// when it is the first. The events that open or close the reply, a
  /// block or an item take it.
  NoWait
  /// The wait before the first piece, counted from the head; in a reply
  /// with no piece, before its closing events.
  First
  /// The wait before each piece after the first.
  Interval
}

///|
/// The reply that `declaration`, with its strings `strings`, gives to a
/// request whose body is the JSON `request`, or `None` when the body is
/// not JSON, received at `now` (milliseconds since the Unix epoch): the
/// stream when the body is a JSON object whose `stream` is exactly `true`,
/// otherwise the JSON reply. A declared mid-stream error cuts the stream;
/// the JSON reply leaves it out. Its ids draw from `ids`, the request's ids generator, and the
/// reply's id is the strings' `id` when given, as is each tool call's call
/// id. Its model is the strings' `model` when given, otherwise the
/// request's.
pub fn reply(
  declaration : Declaration,
  strings : Strings,
  request~ : Json?,
  now~ : Int64,
  ids~ : @prng.Generator,
) -> Reply {
  let ids = draw_ids(ids, declaration.api, strings)
  let created = now / 1000L
  let model = match strings.model {
    Some(model) => model
    None => request_model(request)
  }
  match declaration.api {
    OpenaiChat => {
      let id = reply_id(strings, "chatcmpl-", ids)
      let request_id = ids.request_id("x-request-id")
      if asks_to_stream(request) {
        chat_stream(
          declaration,
          strings,
          id~,
          created~,
          model~,
          usage=asks_for_usage(request),
          calls=ids.calls,
          request_id~,
        )
      } else {
        chat_reply(
          declaration,
          strings,
          id~,
          created~,
          model~,
          calls=ids.calls,
          request_id~,
        )
      }
    }
    OpenaiResponses => {
      let id = reply_id(strings, "resp_", ids)
      let message_id = "msg_" + ids.message
      let request_id = ids.request_id("x-request-id")
      if asks_to_stream(request) {
        responses_stream(
          declaration,
          strings,
          id~,
          message_id~,
          received=now,
          model~,
          request~,
          functions=ids.functions,
          calls=ids.calls,
          request_id~,
        )
      } else {
        responses_reply(
          declaration,
          strings,
          id~,
          message_id~,
          created~,
          model~,
          request~,
          functions=ids.functions,
          calls=ids.calls,
          request_id~,
        )
      }
    }
    AnthropicMessages => {
      let id = reply_id(strings, "msg_", ids)
      let request_id = ids.request_id("request-id")
      if asks_to_stream(request) {
        messages_stream(
          declaration,
          strings,
          id~,
          model~,
          request~,
          calls=ids.calls,
          request_id~,
        )
      } else {
        messages_reply(
          declaration,
          strings,
          id~,
          model~,
          request~,
          calls=ids.calls,
          request_id~,
        )
      }
    }
  }
}

///|
/// Hands the reply the waits the engine drew for its stream, before the
/// stream is sent: `waits[i]` milliseconds before the `i`-th event, 0 for
/// an event that takes no wait, one for each event, or no element at all
/// when no event waits. An event whose content depends on the waits is
/// completed with them: the `completed_at` of a Responses stream's
/// `response.completed`, the time received plus the waits up to it, in
/// whole seconds. No Chat Completions or Anthropic Messages event depends
/// on them, nor does `response.incomplete`, whose `completed_at` is null,
/// so those streams are left as they are, and a JSON reply has no wait.
/// It is called once for a reply. A second call would keep the
/// `completed_at` that the first gave when its own waits end within the
/// second the request was received in, and would otherwise set it from its
/// own waits.
pub fn Reply::complete(self : Reply, waits : FixedArray[Int32]) -> Unit {
  guard self.closing is Some(closing) && self.body is Events(events) else {
    return
  }
  // The closing event is the last, so every wait comes before it, its own
  // included.
  let mut waited = 0L
  for i in 0..<waits.length() {
    waited += waits[i].to_int64()
  }
  let completed_at = (closing.received + waited) / 1000L
  // The event was written with the time received, as with no wait.
  if completed_at == closing.received / 1000L {
    return
  }
  closing.response["completed_at"] = Json::number(completed_at.to_double())
  let last = events.length() - 1
  events[last] = {
    wait: events[last].wait,
    event: events[last].event,
    data: event_data(
      "response.completed",
      "\"response\":\{@template.compact_json(Json::object(closing.response))}",
      closing.sequence_number,
      "",
    ),
  }
}

///|
/// The JSON reply whose body is `body`, with the request-id header field
/// `request_id`. Its bytes are counted first, without writing them, and a
/// body that takes more than `max_reply_bytes` is not written.
fn json_reply(body : Json, request_id : (String, String)) -> Reply {
  let over = @template.compact_length(body) > max_reply_bytes.to_int64()
  {
    content_type: "application/json",
    request_id,
    body: Json(if over { b"" } else { @template.compact_json_bytes(body) }),
    closing: None,
    over,
  }
}

///|
/// `text` as a JSON string, as compact JSON writes it: in quotes, with
/// quotes, backslashes and control characters escaped.
fn quoted(text : String) -> String {
  @template.compact_json(Json::string(text))
}

///|
/// Whether the request whose body is the JSON `request` asks for the
/// stream: its body is a JSON object with `stream` exactly `true`. A body
/// that is not JSON, a missing `stream`, `false` and the string `"true"`
/// ask for the JSON reply.
fn asks_to_stream(request : Json?) -> Bool {
  request is Some(Object(members)) && members.get("stream") is Some(True)
}

///|
/// The `model` of the request `request` when it is a string, otherwise the
/// empty string.
fn request_model(request : Json?) -> String {
  match request {
    Some(Object(members)) =>
      match members.get("model") {
        Some(String(model)) => model
        _ => ""
      }
    _ => ""
  }
}

///|
/// The token count `n` as a JSON number, written as its integer text, so
/// that a total above 2^53 is written exactly.
fn count(n : Int64) -> Json {
  Json::number(n.to_double(), repr=n.to_string())
}
