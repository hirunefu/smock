// The match decision: what a matched Stub answers to a request, and what it
// writes on the way. It is one sequence of steps, each taken in turn, where
// a step that a Stub does not use costs it one test at most:
//
// 1. the writes: the bucket of each data write is checked, the values of
//    `variables` and `dataWrites` render against the state from before the
//    request, and all of them are stored at once, or not at all;
// 2. the pick of one of the Stub's responses;
// 3. rendering and planning that response, which reads the state after the
//    writes.
//
// Every number they draw comes from the request's one draw. The steps read
// and write the store they are given: the Sessions' for a request, and one
// made from the sample for a rendering, so `Engine::handle` and
// `Engine::render` take the same ones. A CRUD Stub has steps of its own
// (`decide_crud`). Matching, the Scenario's move and Faults belong to a
// request alone, so `handle` takes them.

///|
/// What the engine decided for one request, or for a sample to render: the
/// answer, and what was done to reach it. The Journal entry of a request
/// and the rendering of a sample are both made from it. A request that no
/// Stub matched has an answer and nothing else.
priv struct Decision {
  /// The answer. It is decided without Faults, which `handle` adds.
  mut plan : ResponsePlan
  /// The index of the response picked among the Stub's `responses`. `None`
  /// for a Stub with `response`, for a CRUD Stub, and when no response was
  /// picked because the writes failed.
  response_index : Int32?
  /// The names of the Variables written, in the order written.
  variables_written : ReadOnlyArray[String]
  /// The value of each of them, at the same index.
  values : Array[Json]
  /// The names of the Data buckets written, in the order first written, each
  /// once.
  data_written : ReadOnlyArray[String]
  /// The writes to Data buckets, in order, when the store keeps them to be
  /// shown (`SessionStore::shows_writes`), and else none.
  data_writes : Array[RenderedWrite]
  /// What was asked of a CRUD Stub.
  crud : CrudCall?
  /// Why the Stub could not serve its own content, when it could not.
  content_error : ContentError?
}

///|
/// The values of no Variable.
let no_values : Array[Json] = []

///|
/// The writes of a request that made none, or whose store keeps none to be
/// shown.
let no_writes_shown : Array[RenderedWrite] = []

///|
/// The decision to answer `plan`, with what was done to reach it: by
/// default, nothing.
fn Decision::Decision(
  plan : ResponsePlan,
  response_index? : Int32,
  variables_written~ : ReadOnlyArray[String] = none_written,
  values~ : Array[Json] = no_values,
  data_written~ : ReadOnlyArray[String] = no_buckets_written,
  data_writes~ : Array[RenderedWrite] = no_writes_shown,
  crud? : CrudCall,
  content_error? : ContentError,
) -> Decision {
  {
    plan,
    response_index,
    variables_written,
    values,
    data_written,
    data_writes,
    crud,
    content_error,
  }
}

///|
/// The template that could not be rendered, when that is why the Stub could
/// not serve its content.
fn Decision::template_error(self : Decision) -> TemplateError? {
  match self.content_error {
    Some({ failure: Template(error), .. }) => Some(error)
    _ => None
  }
}

///|
/// Decides what `stub`, a Stub of `mock`, answers to the request
/// `incoming`, which matched it or which a rendering takes as if it had:
/// received at `now` (milliseconds since the Unix epoch), with the one draw
/// `draw`. `store` holds the state it reads and writes. `wanted` is the
/// index of the response a rendering asked for, in place of the pick.
fn decide(
  stub : @definitions.Stub,
  mock : @definitions.Mock,
  incoming : Incoming,
  store : SessionStore,
  now~ : Int64,
  draw~ : UInt64,
  wanted~ : Int32?,
) -> Decision {
  match stub.serves {
    Http(ordinary) =>
      decide_ordinary(
        stub.id,
        ordinary,
        mock,
        incoming,
        store,
        now~,
        draw~,
        wanted~,
      )
    Grpc(ordinary, ..) =>
      decide_ordinary(
        stub.id,
        ordinary,
        mock,
        incoming,
        store,
        now~,
        draw~,
        wanted~,
      )
    Crud(crud) => decide_crud(stub.id, crud, mock, incoming, store, draw)
  }
}

///|
/// A response of an ordinary Stub, with what its kind decides: how it is
/// planned, and the form of smock's own answers in its place. Each kind has
/// a file: http.mbt and grpc.mbt.
priv trait Reply {
  /// The plan of the response for the request `incoming` to `mock`, received
  /// at `now`, whose one draw is `draw`, without Faults. What it sends is
  /// kept as written, or rendered from its templates in one rendering for
  /// the request: `context`, the one that the Stub's writes left, or,
  /// without one, the request's first (`response_context`). A response as
  /// written makes none. `index` is the response's index among the Stub's
  /// `responses`, or `None` for its `response`.
  ///
  /// Raises `RenderError` when a template cannot be rendered, or what it
  /// gives cannot be sent: the request then gets `content_failed`.
  fn plan(
    Self,
    incoming : Incoming,
    context : @template.Context?,
    mock : @definitions.Mock,
    store : SessionStore,
    index : Int32?,
    now~ : Int64,
    draw~ : UInt64,
  ) -> ResponsePlan raise @template.RenderError
  /// smock's answer when `failure` kept the Stub `stub` from serving its
  /// content.
  fn content_failed(stub : String, failure : ContentFailure) -> ResponsePlan
  /// smock's answer when the bound on per-Session state refused the writes
  /// of the Stub `stub`, for the reason `message`.
  fn state_limit_reached(stub : String, message : String) -> ResponsePlan
}

///|
/// Decides what the ordinary Stub `stub`, which serves `ordinary`, answers,
/// as `decide` says. Writes that fail pick no response.
fn[R : Reply] decide_ordinary(
  stub : String,
  ordinary : @definitions.Ordinary[R],
  mock : @definitions.Mock,
  incoming : Incoming,
  store : SessionStore,
  now~ : Int64,
  draw~ : UInt64,
  wanted~ : Int32?,
) -> Decision {
  let written = if ordinary.writes_variables() || ordinary.writes_data() {
    Some(
      store.write(
        mock,
        ordinary.variables,
        ordinary.data_writes,
        incoming,
        now~,
        draw~,
      ),
    ) catch {
      failure => return writes_failed(stub, ordinary, failure)
    }
  } else {
    None
  }
  // A Stub with `response` has no pick, whichever index a rendering wants.
  let response_index = match wanted {
    Some(_) if ordinary.total_weight is Some(_) => wanted
    _ => pick_response(ordinary, draw)
  }
  let mut content_error = None
  let plan = ordinary.responses[response_index.unwrap_or(0)].response.plan(
    incoming,
    match written {
      Some(written) => Some(written.context)
      None => None
    },
    mock,
    store,
    response_index,
    now~,
    draw~,
  ) catch {
    RenderError(at~, message~) => {
      let failure : ContentFailure = Template({ at, message, })
      content_error = Some(ContentError::new(stub, ordinary.request, failure))
      R::content_failed(stub, failure)
    }
  }
  match written {
    None => Decision(plan, response_index?, content_error?)
    Some({ values, buckets, shown, .. }) =>
      Decision(
        plan,
        response_index?,
        variables_written=ordinary.variables.names,
        values~,
        data_written=buckets,
        data_writes=shown,
        content_error?,
      )
  }
}

///|
/// The decision for a request whose writes, those of `stub`, which serves
/// `ordinary`, were not taken, for the reason `failure`: nothing was
/// written, and no response is picked.
fn[R : Reply] writes_failed(
  stub : String,
  ordinary : @definitions.Ordinary[R],
  failure : WriteFailure,
) -> Decision {
  let failure : ContentFailure = match failure {
    ValueFailed(error) => Template(error)
    ApplyFailed(error) => Data(error)
    StateLimitReached(message) =>
      return Decision(R::state_limit_reached(stub, message))
  }
  Decision(
    R::content_failed(stub, failure),
    content_error=ContentError::new(stub, ordinary.request, failure),
  )
}

///|
/// The content error of the Stub `stub`, whose request conditions are
/// `request` and which failed with `failure`.
fn ContentError::new(
  stub : String,
  request : @definitions.Conditions,
  failure : ContentFailure,
) -> ContentError {
  { stub, path: written_path(request), failure, }
}

///|
/// The path of a Stub whose request conditions are `request`, as written:
/// its exact path or the text of its path pattern. There is none for a Stub
/// with no path condition.
fn written_path(request : @definitions.Conditions) -> String? {
  match request.path {
    Some(Has(Exact(path))) => Some(path)
    Some(Has(Pattern(pattern))) => Some(pattern.source)
    // A path condition is an exact path or a pattern, never an operator.
    Some(Has(Any) | Not(_) | Exists(_)) | None => None
  }
}
