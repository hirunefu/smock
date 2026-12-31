// A matched Stub's response: the pick of one of its responses, and its
// plan, as written or rendered from its templates for the request.
// Templates were parsed when the definitions were loaded or the Stub was
// added; here they are only rendered.

///|
/// A template that could not be rendered for a request: a JSON Pointer to
/// the field, within the Stub, and what went wrong. The client then gets
/// a 500, and the Journal entry records it.
#derive(Debug, Eq)
pub(all) struct TemplateError {
  at : String
  message : String
}

///|
/// The `TemplateError` schema of the Admin API document.
pub impl ToJson for TemplateError with fn to_json(self) {
  { "at": Json::string(self.at), "message": Json::string(self.message) }
}

///|
/// What the pick's generator is seeded with, XOR the request's one draw. It
/// differs from the helpers' constant, so the pick, the Fault decisions and
/// the helpers each draw their own numbers.
let pick_mask : UInt64 = 0xE7037ED1A0B428DB

///|
/// The pick, a step of the match decision: the index, among the `responses`
/// of `ordinary`, of the one a matched request whose one draw is `draw`
/// gets. `ordinary` is what the matched Stub serves.
///
/// The pick draws from a generator of its own, seeded with `draw` XOR
/// `pick_mask`: a number below the sum of the weights, by rejection
/// sampling, as `fake.pick` does. It takes the response whose share of the
/// running total holds that number, in the order written. A Stub with
/// `response` takes no pick and draws nothing: `None`, for its one
/// response.
fn[R] pick_response(
  ordinary : @definitions.Ordinary[R],
  draw : UInt64,
) -> Int32? {
  guard ordinary.total_weight is Some(total) else { return None }
  let mut n = @prng.Generator(draw ^ pick_mask)
    .below(total.to_uint64())
    .to_int()
  let responses = ordinary.responses
  for i in 0..<responses.length() {
    let weight = responses[i].weight
    if n < weight {
      return Some(i)
    }
    n -= weight
  }
  // `total` is the sum of the weights, so the loop has returned.
  abort("the pick ran past the last response")
}

///|
/// The rendering that a templated response renders in, for the request
/// `incoming` to `mock`: `context`, the one that the Stub's writes left, or,
/// without one, the request's first, `first_context` over what `store` holds
/// for its Session. Variables and copies of Data buckets are looked up only
/// when a template of the response reads them, as `reads_variables` and
/// `reads_data` say.
fn response_context(
  context : @template.Context?,
  incoming : Incoming,
  mock : @definitions.Mock,
  store : SessionStore,
  now~ : Int64,
  draw~ : UInt64,
  reads_variables~ : Bool,
  reads_data~ : Bool,
) -> @template.Context {
  if context is Some(context) {
    return context
  }
  let vars = if reads_variables {
    store.variables_of(mock.name, incoming.session)
  } else {
    None
  }
  let copies = if reads_data {
    store.copy_values(mock.name, incoming.session)
  } else {
    None
  }
  first_context(incoming, mock, now~, draw~, vars~, copies~)
}

///|
/// The header fields `fields`, as written, in a list with room for `room`
/// more, which the caller may change.
fn written_headers(
  fields : ReadOnlyArray[(String, String)],
  room~ : Int32,
) -> Array[(String, String)] {
  let headers = Array(capacity=fields.length() + room)
  for i in 0..<fields.length() {
    headers.push(fields[i])
  }
  headers
}

///|
/// The first rendering for the request `incoming` to `mock`, received at
/// `now` (milliseconds since the Unix epoch), whose one draw is `draw`: its
/// helpers draw from the request's helper generator, made from `draw`,
/// `vars.NAME` reads `vars`, and `data.NAME` reads the copy in `copies`, or
/// else the bucket's initial value, each by name. Every rendering for the
/// request that follows from it reads the same data.
fn first_context(
  incoming : Incoming,
  mock : @definitions.Mock,
  now~ : Int64,
  draw~ : UInt64,
  vars~ : Map[String, Json]?,
  copies~ : Map[String, Json]?,
) -> @template.Context {
  @template.Context::new(
    template_input(incoming),
    now~,
    rand=@template.helper_generator(draw),
    vars?,
    data=mock.initial_data,
    copies?,
  )
}

///|
/// The request as templates see it.
fn template_input(incoming : Incoming) -> @template.Input {
  {
    meth: incoming.request.meth,
    host: incoming.host,
    path: incoming.path,
    query: incoming.query_parameters(),
    headers: incoming.request.headers,
    body: incoming.request.body,
  }
}
