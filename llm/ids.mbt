///|
/// The ids of one reply, each drawn in its slot of a fixed order: the
/// reply's, then the Responses message item's, then two for each tool
/// call, the Responses function call's item id and then its call id, and
/// the request-id header's, last. Every slot draws, whether or not the
/// reply's API uses it or the Stub fixes its id, so that fixing one id
/// changes no other and an id keeps its draws whatever the API. The id of
/// a slot that is not sent is not written out: it is empty.
priv struct Ids {
  /// The reply's id.
  reply : String
  /// The message item's id.
  message : String
  /// Each tool call's function call item id, in the order written, or none
  /// when the API sends no such id.
  functions : FixedArray[String]
  /// Each tool call's call id, in the order written.
  calls : FixedArray[String]
  /// The request id of the request-id header.
  request : String
}

///|
/// The function call item ids and the call ids of a reply with no tool
/// call, shared by every such reply.
let no_calls : FixedArray[String] = []

///|
/// Draws the ids of one reply in the form `form` with the strings `strings`
/// from `ids`, slot by slot. An id the strings give takes the place of the
/// drawn one, and an id the reply does not send is not written out. Both
/// take their draws all the same.
fn draw_ids(ids : @prng.Generator, form : Form, strings : Strings) -> Ids {
  let tool_calls = strings.tool_calls
  let count = tool_calls.length()
  let reply = given_or_drawn(ids, strings.id, form.reply_prefix)
  let message = match form.message_prefix {
    Some(prefix) if strings.has_content() => draw_id(ids, prefix)
    _ => {
      skip_id(ids)
      ""
    }
  }
  let functions = if count == 0 || form.function_prefix is None {
    no_calls
  } else {
    FixedArray::make(count, "")
  }
  let calls = if count == 0 { no_calls } else { FixedArray::make(count, "") }
  for i in 0..<count {
    // The function call's item id, then the call id.
    match form.function_prefix {
      Some(prefix) => functions[i] = draw_id(ids, prefix)
      None => skip_id(ids)
    }
    calls[i] = given_or_drawn(ids, tool_calls[i].id, form.call_prefix)
  }
  { reply, message, functions, calls, request: draw_id(ids, "req_"), }
}

///|
/// The id `given`, or without one, one that begins with `prefix`. Both take
/// the same draws from `ids`.
fn given_or_drawn(
  ids : @prng.Generator,
  given : String?,
  prefix : String,
) -> String {
  match given {
    Some(id) => {
      skip_id(ids)
      id
    }
    None => draw_id(ids, prefix)
  }
}

///|
/// The characters an id draws from: A-Z, a-z and 0-9.
let id_alphabet : Array[Char] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789".to_array()

///|
/// The characters of an id after its prefix.
let id_length : Int32 = 24

///|
/// One id: `prefix`, then `id_length` characters, each drawn from `ids` with
/// every one of `id_alphabet` equally likely.
fn draw_id(ids : @prng.Generator, prefix : String) -> String {
  let alphabet = id_alphabet.length().to_uint64()
  let out = StringBuilder(size_hint=prefix.length() + id_length)
  out.write_string(prefix)
  for _ in 0..<id_length {
    out.write_char(id_alphabet[ids.below(alphabet).to_int()])
  }
  out.to_string()
}

///|
/// Takes the draws of one id from `ids`, for an id that is not sent.
fn skip_id(ids : @prng.Generator) -> Unit {
  let alphabet = id_alphabet.length().to_uint64()
  for _ in 0..<id_length {
    let _ = ids.below(alphabet)
  }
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
