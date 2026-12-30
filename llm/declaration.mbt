///|
/// What an `llm` field declares, apart from its strings: the parts that are
/// never templates, checked when the definitions are loaded or the Stub is
/// added.
#derive(Debug, Eq)
pub struct Declaration {
  api : Api
  /// `chunkSize`: the code points each piece of the text holds in a
  /// stream, the last piece shorter, from 1 to `max_chunk_size`.
  chunk_size : Int32
  /// The token counts the reply reports.
  usage : Usage
  /// The stop reason as written, or `None` to derive it from the reply's
  /// content. For `openai-responses` it is an incomplete reason, and `None`
  /// means the reply completed.
  stop_reason : StopReason?
  /// The error that cuts the stream, or `None` for a stream that ends as
  /// usual. Its message is among the strings.
  error : MidStreamError?
}

///|
/// A declaration for the API `api` whose pieces of text hold `chunk_size`
/// code points, 4 by default, and whose reply reports the token counts
/// `usage`, both 0 by default, and the stop reason `stop_reason`, derived
/// when it is left out. Its stream is cut by `error` when given. The
/// definitions check that `chunk_size` is from 1 to `max_chunk_size`.
pub fn Declaration::Declaration(
  api~ : Api,
  chunk_size~ : Int32 = default_chunk_size,
  usage~ : Usage = Usage(input=0, output=0),
  stop_reason? : StopReason,
  error? : MidStreamError,
) -> Declaration {
  { api, chunk_size, usage, stop_reason, error, }
}

///|
/// A mid-stream error as `error` declares it, apart from its message: the
/// API's own error, which a stream sends after part of its text and in
/// place of the rest of the reply. A request that does not stream gets the
/// ordinary reply.
#derive(Debug, Eq)
pub struct MidStreamError {
  /// `after`: how many code points of the text the stream sends before the
  /// error, from 0.
  after : Int32
  /// The error's `type`, or its `code` for `openai-responses`, sent as
  /// written.
  kind : ErrorKind
}

///|
/// The error that follows `after` code points of the text, whose `type`, or
/// `code` for `openai-responses`, is `kind`, which `read_error_kind`
/// checked. The definitions check that `after` is not past the text.
pub fn MidStreamError::MidStreamError(
  after~ : Int32,
  kind~ : ErrorKind,
) -> MidStreamError {
  { after, kind, }
}

///|
/// The largest `chunkSize`.
pub let max_chunk_size : Int32 = 1_000_000

///|
/// The token counts a reply reports, as declared: smock counts and
/// estimates nothing. Each API places them in its own members, with their
/// total where it gives one.
#derive(Debug, Eq)
pub struct Usage {
  /// The tokens of the prompt.
  input : Int64
  /// The tokens of the reply.
  output : Int64
}

///|
/// The usage of `input` tokens in the prompt and `output` in the reply.
pub fn Usage::Usage(input~ : Int64, output~ : Int64) -> Usage {
  { input, output, }
}

///|
/// The largest token count a usage can declare, 2^53 - 1: up to it, a JSON
/// number holds every integer exactly.
pub let max_token_count : Int64 = 9_007_199_254_740_991L

///|
/// The load check of a mid-stream error's `after` on a reply whose text,
/// as written, is `text`, the join of its chunks when it gives them: it may
/// reach the end of the text, counted in code points, and not pass it. The
/// message of the load error gives the text's length.
pub fn check_error_after(after : Int32, text : String) -> Result[Unit, String] {
  let mut length = 0
  for _ in text {
    length += 1
  }
  if after > length {
    let unit = if length == 1 { "code point" } else { "code points" }
    Err("is past the end of the text, which has \{length} \{unit}")
  } else {
    Ok(())
  }
}

///|
/// The strings of a declaration, as written, or rendered for the request.
#derive(Debug, Eq)
pub struct Strings {
  /// The text of the reply: empty when left out, or the join of `chunks`.
  text : String
  /// The pieces `chunks` gives, which a stream sends as they are, each one
  /// on its own, an empty one included; or `None` for `text`, which a
  /// stream cuts into pieces of the declaration's chunk size.
  chunks : ReadOnlyArray[String]?
  /// The reply's id, sent as written, or `None` for a generated one.
  id : String?
  /// The reply's model, or `None` for the request's.
  model : String?
  /// The tool calls, after the text, in the order written: none when left
  /// out.
  tool_calls : ReadOnlyArray[ToolCall]
  /// The message of the declaration's mid-stream error: empty when it
  /// declares none.
  error_message : String
}

///|
/// The strings of a reply whose text is `text`, empty by default; or, with
/// `chunks`, whose pieces are its elements and whose text is their join,
/// in place of `text`. The definitions refuse `text` beside `chunks`. Its
/// id is `id` when given and its model `model` when given, its tool calls
/// `tool_calls`, none by default, and the message of its mid-stream error
/// `error_message`, empty by default.
pub fn Strings::Strings(
  text~ : String = "",
  chunks? : ReadOnlyArray[String],
  id? : String,
  model? : String,
  tool_calls~ : ReadOnlyArray[ToolCall] = [],
  error_message~ : String = "",
) -> Strings {
  match chunks {
    Some(chunks) =>
      {
        text: chunks.join(""),
        chunks: Some(chunks),
        id,
        model,
        tool_calls,
        error_message,
      }
    None => { text, chunks: None, id, model, tool_calls, error_message, }
  }
}

///|
/// Whether the reply carries its text: always without tool calls, and with
/// them only when the text is not empty. With tool calls, empty text gives
/// no content, so no piece either, even when `chunks` gives empty ones.
fn Strings::has_content(self : Strings) -> Bool {
  self.tool_calls.length() == 0 || self.text != ""
}

///|
/// A function tool call of a reply, as `toolCalls` declares it.
#derive(Debug, Eq)
pub struct ToolCall {
  /// The function's name, sent as written. The definitions check that it
  /// is not empty, and nothing checks it against a vendor's naming rule.
  name : String
  /// The arguments' JSON text, as the reply sends it: not always valid
  /// JSON, since a string is sent as written.
  arguments : String
  /// The arguments as written when they are an object, which a Messages
  /// reply sends as its `input` without reading `arguments` back; or `None`
  /// when they are given as a string, which may hold an object.
  priv object : Json?
  /// The call id, sent as written, or `None` for a generated one.
  id : String?
}

///|
/// The tool call of the function `name` with `arguments`, and the call id
/// `id` when given. A string is sent as written, so arguments that are not
/// valid JSON can be tested. An object, as the definitions allow, is sent
/// as compact JSON, its members in the order written and its numbers as
/// smock writes JSON. Any other value, which the definitions refuse (an
/// array, a number, `true`, `false` or `null`), is sent as its compact
/// JSON too: `[1, 2]` as `[1,2]`, the arguments of a Chat or Responses
/// call, and as the JSON string `"[1,2]"`, the `input` of a Messages
/// `tool_use` block. A stream cuts that text into pieces as it cuts any
/// arguments.
pub fn ToolCall::ToolCall(
  name~ : String,
  arguments~ : Json,
  id? : String,
) -> ToolCall {
  match arguments {
    String(text) => ToolCall::from_text(name~, arguments=text, id?)
    Object(_) =>
      {
        name,
        arguments: @template.compact_json(arguments),
        object: Some(arguments),
        id,
      }
    value =>
      { name, arguments: @template.compact_json(value), object: None, id, }
  }
}

///|
/// The tool call of the function `name` whose arguments are the string
/// `arguments`, sent as written, and the call id `id` when given: the
/// arguments a template renders, or a string the definitions give.
pub fn ToolCall::from_text(
  name~ : String,
  arguments~ : String,
  id? : String,
) -> ToolCall {
  { name, arguments, object: None, id, }
}

///|
/// Whether a stream of `self` sends any of its text: always without a
/// mid-stream error, and with one only when it cuts the text after more
/// than 0 code points.
fn Declaration::sends_text(self : Declaration) -> Bool {
  match self.error {
    Some(error) => error.after > 0
    None => true
  }
}

///|
/// The code points a piece of text holds by default.
let default_chunk_size : Int32 = 4
