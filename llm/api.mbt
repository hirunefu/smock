///|
/// The LLM API whose wire form a reply takes, as `api` names it. It is
/// never inferred from the request's path.
#derive(Debug, Eq)
pub(all) enum Api {
  /// OpenAI Chat Completions: `openai-chat`.
  OpenaiChat
  /// OpenAI Responses: `openai-responses`.
  OpenaiResponses
  /// Anthropic Messages: `anthropic-messages`.
  AnthropicMessages
}

///|
/// The API's name, as `api` gives it.
pub fn Api::name(self : Api) -> String {
  self.form().name
}

///|
/// What smock knows of one LLM API: its words and how it writes a reply.
priv struct Form {
  /// The API's name, as `api` gives it.
  name : String
  /// Its stop reasons, in the order its reference lists them. Any of them
  /// may be written, whatever the reply's content.
  stop_reasons : ReadOnlyArray[String]
  /// The member of a mid-stream error that gives the vendor's kind of
  /// error.
  error_kind_member : String
  /// Its documented kinds of error, in the order its reference lists them,
  /// or `None` when a kind is any non-empty string.
  error_kinds : ReadOnlyArray[String]?
  /// What a generated id of a reply begins with.
  reply_prefix : String
  /// What a generated call id begins with.
  call_prefix : String
  /// What a message item's id begins with, or `None` when the API sends no
  /// such id.
  message_prefix : String?
  /// What a function call item's id begins with, or `None` when the API
  /// sends no such id.
  function_prefix : String?
  /// The name of the header field that carries the request id, in lower
  /// case.
  request_id_header : String
  /// The body of the JSON reply.
  json : (Content) -> Json
  /// Adds the events of the stream to it.
  stream : (Content, Stream) -> Unit raise PastBound
}

///|
/// The form of the API, at the top of its API's file: the one match that
/// tells the APIs apart. An API must also be in `apis`.
fn Api::form(self : Api) -> Form {
  match self {
    OpenaiChat => chat_form
    OpenaiResponses => responses_form
    AnthropicMessages => messages_form
  }
}

///|
/// Every API, in the order the load error of `api` lists their names.
let apis : ReadOnlyArray[Api] = [OpenaiChat, OpenaiResponses, AnthropicMessages]

///|
/// The load check of `api`: the API that `value` names, or the message of
/// the load error when it names none, which lists the names it can take.
pub fn read_api(value : Json) -> Result[Api, String] {
  if value is String(name) {
    for api in apis {
      if api.name() == name {
        return Ok(api)
      }
    }
  }
  let names = Array(capacity=apis.length())
  for api in apis {
    names.push(api.name())
  }
  Err("must be \{listed(ReadOnlyArray::from_array(names))}")
}

///|
/// A stop reason as `stopReason` writes it: a word of the Stub's API,
/// checked when the definitions are loaded or the Stub is added. Only
/// `read_stop_reason` makes one.
#derive(Debug, Eq)
pub struct StopReason {
  /// The word, as the API writes it.
  word : String
}

///|
/// The load check of `stopReason` on a Stub of `api`: the stop reason that
/// `value` writes, or the message of the load error when it is not a word
/// of the API, which names the API and lists its words.
pub fn read_stop_reason(api : Api, value : Json) -> Result[StopReason, String] {
  let words = api.form().stop_reasons
  if value is String(word) && words.contains(word) {
    return Ok({ word, })
  }
  Err("must be a stop reason of \{api.name()}: \{listed(words)}")
}

///|
/// `words` as a load error lists them: each one quoted, separated by
/// commas, the last one after "or".
fn listed(words : ReadOnlyArray[String]) -> String {
  let out = StringBuilder()
  for i, word in words {
    if i > 0 {
      out.write_string(if i == words.length() - 1 { " or " } else { ", " })
    }
    out.write_string("\"\{word}\"")
  }
  out.to_string()
}

///|
/// The member of a mid-stream error that gives the vendor's kind of error:
/// `type`, or `code` for `openai-responses`, whose error event names it so.
pub fn error_kind_member(api : Api) -> String {
  api.form().error_kind_member
}

///|
/// The kind of a mid-stream error as its `type`, or `code` for
/// `openai-responses`, writes it: checked when the definitions are loaded
/// or the Stub is added. Only `read_error_kind` makes one.
#derive(Debug, Eq)
pub struct ErrorKind {
  /// The type or code, as written.
  text : String
}

///|
/// The load check of a mid-stream error's `type`, or `code` for
/// `openai-responses`, on a Stub of `api`: the kind that `value` writes, or
/// the message of the load error. It is one of the API's documented kinds,
/// which the message lists, or any non-empty string when `api` names none.
pub fn read_error_kind(api : Api, value : Json) -> Result[ErrorKind, String] {
  match (api.form().error_kinds, value) {
    (None, String(text)) if text != "" => Ok({ text, })
    (None, _) => Err("must be a non-empty string")
    (Some(kinds), String(text)) if kinds.contains(text) => Ok({ text, })
    (Some(kinds), _) =>
      Err("must be an error type of \{api.name()}: \{listed(kinds)}")
  }
}
