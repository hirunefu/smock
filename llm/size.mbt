///|
/// The most bytes a reply takes once encoded: 1 MiB, the bound of a
/// rendered body. It is counted apart from the rendered strings, which
/// their rendering counts as a body.
pub let max_reply_bytes : Int32 = @template.max_output

///|
/// Whether `self` takes at most `max_reply_bytes` bytes of UTF-8 once
/// encoded: its JSON body, or every event of its stream as it is sent. A
/// reply over the bound is not to be sent: its JSON body is not written,
/// and its stream stops soon after the event that passed the bound. The
/// message says which form passed it. The waits `complete` hands over
/// change only a Responses stream's `completed_at`, whose whole seconds
/// keep their 10 digits from 2001 to 2286, so they change no size.
pub fn Reply::check_size(self : Reply) -> Result[Unit, String] {
  guard self.over else { return Ok(()) }
  match self.body {
    Json(_) => Err(json_over)
    Events(_) => Err(stream_over)
  }
}

///|
/// The message of a JSON reply over `max_reply_bytes`.
let json_over : String = "the reply takes more than 1 MiB as a JSON body"

///|
/// The message of a stream over `max_reply_bytes`.
let stream_over : String = "the reply takes more than 1 MiB as a stream"

///|
/// The message of the load check when both forms of a reply are over
/// `max_reply_bytes`.
let both_over : String = "the reply takes more than 1 MiB as a JSON body and as a stream"

///|
/// The time a load check encodes a reply at, 2026-10-23T00:00:00Z, in
/// milliseconds since the Unix epoch. Every time from 2001 to 2286 has as
/// many digits of whole seconds, so a reply takes as many bytes whenever
/// it is sent.
let load_time : Int64 = 1_792_713_600_000L

///|
/// The body of the request a load check streams a reply to: it sets
/// `stream` and `stream_options.include_usage`, so that a Chat Completions
/// stream carries its usage chunk, and gives no model.
let load_stream_request : Json = {
  "stream": true,
  "stream_options": { "include_usage": true },
}

///|
/// The load check of the size of the reply that `declaration` gives with
/// its strings as written, `strings`: `Reply::check_size` of its JSON
/// reply, to a request whose body is not JSON, and of its stream, to one
/// whose body is `load_stream_request`. Neither request gives a model or a
/// setting a Responses object copies, and every id takes as many bytes
/// whatever is drawn. The message of the load error says which of the two
/// forms passes the bound, or that both do.
pub fn check_reply_size(
  declaration : Declaration,
  strings : Strings,
) -> Result[Unit, String] {
  let ids = ids_generator(0)
  let json = reply(declaration, strings, request=None, now=load_time, ids~)
  let stream = reply(
    declaration,
    strings,
    request=Some(load_stream_request),
    now=load_time,
    ids~,
  )
  match (json.over, stream.over) {
    (false, false) => Ok(())
    (true, false) => Err(json_over)
    (false, true) => Err(stream_over)
    (true, true) => Err(both_over)
  }
}
