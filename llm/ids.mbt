///|
/// The reply's id: the strings' `id` as written when given, otherwise
/// `prefix`, the API's, and the reply's slot of `ids`.
fn reply_id(strings : Strings, prefix : String, ids : Ids) -> String {
  match strings.id {
    Some(id) => id
    None => prefix + ids.reply
  }
}

///|
/// The call id of `call`: its `id` as written when given, otherwise
/// `prefix`, the API's, and `drawn`, its call id's slot.
fn call_id(call : ToolCall, prefix : String, drawn : String) -> String {
  match call.id {
    Some(id) => id
    None => prefix + drawn
  }
}

///|
/// The ids of one reply, each drawn in its slot of a fixed order: the
/// reply's, then the Responses message item's, then two for each tool
/// call, the Responses function call's item id and then its call id, and
/// the request-id header's, last. Every slot draws, whether or not the
/// reply's API uses it or the Stub fixes its id, so that fixing one id
/// changes no other and an id keeps its draws whatever the API. The id of
/// a slot that is not sent is not written out: it is empty.
priv struct Ids {
  /// The reply's id, without its prefix.
  reply : String
  /// The Responses message item's id, without its prefix.
  message : String
  /// Each tool call's Responses function call item id, without its prefix,
  /// in the order written.
  functions : FixedArray[String]
  /// Each tool call's call id, without its prefix, in the order written.
  calls : FixedArray[String]
  /// The request id of the request-id header, without its prefix.
  request : String
}

///|
/// The request-id header field named `name`, the API's, in lower case:
/// `req_` and the request id's slot of `self`.
fn Ids::request_id(self : Ids, name : String) -> (String, String) {
  (name, "req_" + self.request)
}

///|
/// The function call item ids and the call ids of a reply with no tool
/// call, shared by every such reply.
let no_calls : FixedArray[String] = []

///|
/// Draws the ids of one reply of `api` with the strings `strings` from
/// `ids`, slot by slot. Only the ids the reply sends are written out: the
/// reply's unless the strings fix it, the message item's and the function
/// call item ids for `openai-responses` alone, each call id the strings do
/// not fix, and the request id. The others take their draws all the same.
fn draw_ids(ids : @prng.Generator, api : Api, strings : Strings) -> Ids {
  let responses = api is OpenaiResponses
  let tool_calls = strings.tool_calls
  let reply = draw_id(ids, sent=strings.id is None)
  let message = draw_id(ids, sent=responses && strings.has_content())
  let functions = if tool_calls.length() == 0 || !responses {
    no_calls
  } else {
    FixedArray::make(tool_calls.length(), "")
  }
  let calls = if tool_calls.length() == 0 {
    no_calls
  } else {
    FixedArray::make(tool_calls.length(), "")
  }
  for i in 0..<tool_calls.length() {
    // The Responses function call's item id, then the call id.
    let function = draw_id(ids, sent=responses)
    if responses {
      functions[i] = function
    }
    calls[i] = draw_id(ids, sent=tool_calls[i].id is None)
  }
  let request = draw_id(ids, sent=true)
  { reply, message, functions, calls, request, }
}

///|
/// The characters an id draws from: A-Z, a-z and 0-9.
let id_alphabet : Array[Char] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789".to_array()

///|
/// The characters of an id after its prefix.
let id_length : Int32 = 24

///|
/// One id without its prefix: `id_length` characters, each drawn from
/// `ids` with every one of `id_alphabet` equally likely. An id that is not
/// `sent` takes the same draws, and is the empty string.
fn draw_id(ids : @prng.Generator, sent~ : Bool) -> String {
  let alphabet = id_alphabet.length().to_uint64()
  if !sent {
    for _ in 0..<id_length {
      let _ = ids.below(alphabet)
    }
    return ""
  }
  let out = StringBuilder(size_hint=id_length)
  for _ in 0..<id_length {
    out.write_char(id_alphabet[ids.below(alphabet).to_int()])
  }
  out.to_string()
}

///|
/// What the seed of the ids generator is XORed with: a constant of its own,
/// so that ids draw another sequence than the pick, the Fault decisions and
/// the helpers made from the same draw.
let ids_mask : UInt64 = 0x8EBC6AF09C88C6E3UL

///|
/// The ids generator of a matched request, which every id of its reply
/// draws from: seeded with `draw`, the 64-bit output the request took from
/// its Stub's random source, XOR a fixed constant. So adding an LLM
/// response changes no Fault decision, no pick and no helper output, and
/// `fault.seed` and `--seed` replay its ids.
pub fn ids_generator(draw : UInt64) -> @prng.Generator {
  @prng.Generator(draw ^ ids_mask)
}
