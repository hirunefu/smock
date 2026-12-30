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
/// `draw`. `store` holds the state it reads and writes. `grpc` says that the
/// request is a gRPC call. `wanted` is the index of the response a rendering
/// asked for, in place of the pick.
fn decide(
  stub : @definitions.Stub,
  mock : @definitions.Mock,
  incoming : Incoming,
  store : SessionStore,
  now~ : Int64,
  draw~ : UInt64,
  grpc~ : Bool,
  wanted~ : Int32?,
) -> Decision {
  match stub.serves {
    Ordinary(ordinary) =>
      decide_ordinary(
        stub,
        ordinary,
        mock,
        incoming,
        store,
        now~,
        draw~,
        grpc~,
        wanted~,
      )
    Crud(crud) => decide_crud(stub.id, crud, mock, incoming, store, draw)
  }
}

///|
/// Decides what `stub`, which serves `ordinary`, answers, as `decide` says.
/// Writes that fail pick no response.
fn decide_ordinary(
  stub : @definitions.Stub,
  ordinary : @definitions.Ordinary,
  mock : @definitions.Mock,
  incoming : Incoming,
  store : SessionStore,
  now~ : Int64,
  draw~ : UInt64,
  grpc~ : Bool,
  wanted~ : Int32?,
) -> Decision {
  let written = if ordinary.writes_variables() || ordinary.writes_data() {
    Some(store.write(mock, ordinary, incoming, now~, draw~)) catch {
      failure => return writes_failed(stub, ordinary, failure, grpc~)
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
  let plan = plan_response(
    ordinary.responses[response_index.unwrap_or(0)].response,
    incoming,
    match written {
      Some(written) => Some(written.context)
      None => None
    },
    mock,
    store,
    now~,
    draw~,
    grpc~,
  ) catch {
    RenderError(at~, message~) => {
      let failure : ContentFailure = Template({ at, message, })
      content_error = Some(ContentError::new(stub, ordinary, failure))
      content_failed(stub.id, failure, grpc~)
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
fn writes_failed(
  stub : @definitions.Stub,
  ordinary : @definitions.Ordinary,
  failure : WriteFailure,
  grpc~ : Bool,
) -> Decision {
  let failure : ContentFailure = match failure {
    ValueFailed(error) => Template(error)
    ApplyFailed(error) => Data(error)
    StateLimitReached(message) =>
      return Decision(state_limit_reached(stub.id, message, grpc~))
  }
  Decision(
    content_failed(stub.id, failure, grpc~),
    content_error=ContentError::new(stub, ordinary, failure),
  )
}

///|
/// The content error of `stub`, which serves `ordinary` and failed with
/// `failure`.
fn ContentError::new(
  stub : @definitions.Stub,
  ordinary : @definitions.Ordinary,
  failure : ContentFailure,
) -> ContentError {
  { stub: stub.id, path: written_path(ordinary), failure, }
}

///|
/// The path of a Stub that serves `ordinary`, as written: its exact path or
/// the text of its path pattern. There is none for a Stub with no path
/// condition.
fn written_path(ordinary : @definitions.Ordinary) -> String? {
  match ordinary.request.path {
    Some(Has(Exact(path))) => Some(path)
    Some(Has(Pattern(pattern))) => Some(pattern.source)
    // A path condition is an exact path or a pattern, never an operator.
    Some(Has(Any) | Not(_) | Exists(_)) | None => None
  }
}

///|
/// The answer of the Stub `stub` when `failure` kept it from serving its
/// content: 500, with what went wrong and where, or for a gRPC call
/// (`grpc`), INTERNAL in gRPC's form (`grpc_failure`).
fn content_failed(
  stub : String,
  failure : ContentFailure,
  grpc~ : Bool,
) -> ResponsePlan {
  let (error, at) = match failure {
    Template(error) => (template_failed_message, error.at)
    Data(error) => ("data write failed", error.at)
  }
  if grpc {
    return grpc_failure(Internal, error)
  }
  json_failure(500, {
    "error": Json::string(error),
    "stub": Json::string(stub),
    "at": Json::string(at),
    "message": Json::string(failure.message()),
  })
}
