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
  match self {
    OpenaiChat => "openai-chat"
    OpenaiResponses => "openai-responses"
    AnthropicMessages => "anthropic-messages"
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
/// The stop reasons of `api`, in the order its reference lists them. Any of
/// them may be written, whatever the reply's content.
fn stop_reasons(api : Api) -> ReadOnlyArray[String] {
  match api {
    // `function_call` is deprecated, and still a word of the API.
    OpenaiChat =>
      ["stop", "length", "tool_calls", "content_filter", "function_call"]
    // Responses has no stop word: its words are the incomplete reasons,
    // and a reply that gives one is incomplete.
    OpenaiResponses =>
      ["max_output_tokens", "max_messages", "content_filter", "steered"]
    AnthropicMessages =>
      [
        "end_turn", "max_tokens", "stop_sequence", "tool_use", "pause_turn", "refusal",
        "model_context_window_exceeded",
      ]
  }
}

///|
/// The load check of `stopReason` on a Stub of `api`: the stop reason that
/// `value` writes, or the message of the load error when it is not a word
/// of the API, which names the API and lists its words.
pub fn read_stop_reason(api : Api, value : Json) -> Result[StopReason, String] {
  let words = stop_reasons(api)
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
  match api {
    OpenaiChat | AnthropicMessages => "type"
    OpenaiResponses => "code"
  }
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
/// the message of the load error. An OpenAI type or code is any non-empty
/// string; an `anthropic-messages` type is one of Anthropic's documented
/// error types, which the message lists.
pub fn read_error_kind(api : Api, value : Json) -> Result[ErrorKind, String] {
  match api {
    OpenaiChat | OpenaiResponses =>
      match value {
        String(text) if text != "" => Ok({ text, })
        _ => Err("must be a non-empty string")
      }
    AnthropicMessages =>
      match value {
        String(text) if anthropic_error_types.contains(text) => Ok({ text, })
        _ =>
          Err(
            "must be an error type of \{api.name()}: \{listed(anthropic_error_types)}",
          )
      }
  }
}
