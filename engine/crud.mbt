// CRUD Stubs at the match decision: the answer of a CRUD Stub to a
// request it matched. A list or a read reads the copy of its bucket that
// the request's Session holds, or else the bucket's initial value. A
// create, replace, update or delete is one keyed write, the same that
// `dataWrites` makes, applied to a working copy, checked against the bound
// on per-Session state, and stored, or not at all. The answers are not
// templates: smock writes them, with fixed statuses. A rendering takes the
// same steps over a sample's data.

///|
/// What a request asked of the CRUD Stub that matched it: the operation,
/// and the key text of its item path for an operation on one item. The
/// Journal records it. Its JSON form is the `CrudCall` schema of the Admin
/// API document.
#derive(Debug, Eq)
pub(all) struct CrudCall {
  op : @definitions.CrudOp
  /// The key text of the item path, for an operation on one item: the
  /// segment after the Stub's path, whatever the outcome. For a create,
  /// the key text of the item stored, or of the body's key member when an
  /// item has that key already, and else `None`. `None` for a list.
  key : String?
}

///|
/// The `CrudCall` schema of the Admin API document: `{op, key}`.
pub impl ToJson for CrudCall with fn to_json(self) {
  {
    "op": Json::string(self.op.name()),
    "key": match self.key {
      Some(key) => Json::string(key)
      None => Json::null()
    },
  }
}

///|
/// What the request `incoming` asks of `crud`, which it matched. The key
/// of a create is not known yet.
fn crud_call(crud : @definitions.Crud, incoming : Incoming) -> CrudCall {
  let path = incoming.path
  match crud.operation(incoming.request.meth, path) {
    Some(List | Create as op) => { op, key: None, }
    Some(op) => { op, key: Some(crud.key_of(path)), }
    None => abort("a CRUD Stub matched a request it does not serve")
  }
}

///|
/// Decides what the CRUD Stub `stub` of `mock`, which serves `crud`,
/// answers to the request `incoming`, which took the draw `draw`, as
/// `decide` says:
///
/// - a list answers 200 with the items its query keeps, a plain array, or
///   400 when smock cannot read its query (see `crud_list`);
/// - a read answers 200 with the item whose key has the text of the item
///   path, or 404 when there is none;
/// - a create, replace, update or delete writes, as `crud_write` says.
///
/// A list or a read reads the copy of the bucket that the Session holds,
/// or else the bucket's initial value, and writes nothing. The bucket is
/// looked up by name, since an Ephemeral Stub is not read again at a
/// reload: one whose bucket the Mock no longer declares answers 500
/// `unknown data bucket`, and one whose bucket has no `key` any more 500
/// `data bucket changed`, and neither writes. Every answer is compact
/// JSON, with the Stub's `crud.headers` after smock's own.
fn decide_crud(
  stub : String,
  crud : @definitions.Crud,
  mock : @definitions.Mock,
  incoming : Incoming,
  store : SessionStore,
  draw : UInt64,
) -> Decision {
  let call = crud_call(crud, incoming)
  guard bucket_named(mock.buckets, crud.bucket) is Some(bucket) else {
    return Decision(
      bucket_failure(crud, stub, "unknown data bucket"),
      crud=call,
    )
  }
  guard bucket.key is Some(key) else {
    return Decision(
      bucket_failure(crud, stub, "data bucket changed"),
      crud=call,
    )
  }
  if call.op.write_op() is Some(op) {
    return crud_write(
      mock.name,
      stub,
      crud,
      bucket,
      key,
      call,
      op,
      incoming,
      store,
      draw,
    )
  }
  let copy = match store.copies_of(mock.name, incoming.session) {
    Some(copies) => copies.values.get(bucket.name)
    None => None
  }
  let value = match copy {
    Some(value) => value
    None => bucket.initial
  }
  Decision(crud_read(crud, stub, key, call, value, incoming), crud=call)
}

///|
/// The answer of the CRUD Stub `stub`, which serves `crud`, when its bucket
/// is gone or no longer keyed, for the reason `error`: 500, with the
/// bucket's name.
fn bucket_failure(
  crud : @definitions.Crud,
  stub : String,
  error : String,
) -> ResponsePlan {
  crud_failed(crud, 500, {
    "error": Json::string(error),
    "stub": Json::string(stub),
    "bucket": Json::string(crud.bucket),
  })
}

///|
/// The answer of the CRUD Stub `stub`, which serves `crud` over a bucket
/// keyed by the member `key_member`, to the request `incoming`, which
/// asked `call` of it, a list or a read, when the bucket holds `value`:
///
/// - a list answers 200 with the items its query keeps, a plain array, or
///   400 when smock cannot read its query (see `crud_list`);
/// - a read answers 200 with the item whose key has the text of the item
///   path, or 404 when there is none.
fn crud_read(
  crud : @definitions.Crud,
  stub : String,
  key_member : String,
  call : CrudCall,
  value : Json,
  incoming : Incoming,
) -> ResponsePlan {
  if call.op is List {
    return crud_list(crud, stub, value, incoming.query_parameters())
  }
  // Every write keeps the rules of a keyed bucket, so it holds an array.
  guard value is Array(items) else { abort("a keyed bucket holds an array") }
  let text = call.key.unwrap_or("")
  match item_index(items, key_member, text) {
    Some(i) => crud_plan(crud, 200, @template.compact_json_bytes(items[i]), [])
    None => no_item(crud, stub, text)
  }
}

///|
/// The write of the CRUD Stub `stub` of the Mock named `mock`, which serves
/// `crud`, over its keyed bucket `bucket`, keyed by the member
/// `key_member`, for the request `incoming`, which took the draw `draw` and
/// asked `call` of the Stub: a create, replace, update or delete, whose
/// write has the op `op`.
///
/// - The write is applied to a working copy of the Session's copy of the
///   bucket, or of its initial value, as `crud_apply` says.
/// - The copy is stored, if it fits within the bound on per-Session state: a
///   Session's first write to the bucket counts the whole copy it leaves. A
///   write that does not fit answers 507, and counts as refused.
/// - The answer is the item stored, or the item removed: 201 with
///   `Location` for a create, else 200.
///
/// A write that cannot be applied answers 400 `body is not a JSON object`,
/// `invalid key` or `key does not match the path`, 404 `no item with this
/// key`, 409 `key already exists`, or 500 `no new key`. A failed write
/// writes nothing.
fn crud_write(
  mock : String,
  stub : String,
  crud : @definitions.Crud,
  bucket : @definitions.DataBucket,
  key_member : String,
  call : CrudCall,
  op : @definitions.DataOp,
  incoming : Incoming,
  store : SessionStore,
  draw : UInt64,
) -> Decision {
  let session = incoming.session
  let working = store.working_copies(mock, session)
  let item = crud_apply(
    working,
    bucket,
    key_member,
    op,
    call.key,
    incoming,
    draw,
  ) catch {
    failure => return crud_refused(crud, stub, call, failure)
  }
  if store.take(
      mock,
      session,
      none_written,
      no_values,
      Some(working),
      before=None,
    )
    is Some(message) {
    return Decision(
      crud_failed(crud, 507, state_limit_body(stub, message)),
      crud=call,
    )
  }
  crud_stored(crud, key_member, call, item, working)
}

///|
/// Applies the write of a CRUD Stub over the keyed bucket `bucket`, keyed
/// by the member `key_member`, to the working copies `working`, for the
/// request `incoming`, which took the draw `draw`. It is the keyed write
/// that `dataWrites` makes with the op `op`: `append`, or, on the item with
/// the key text `key`, `set`, `merge` or `remove`. Returns the item stored,
/// or the item removed.
///
/// - An `append`, `set` or `merge` writes the request body, parsed as JSON
///   whatever its Content-Type, which must be an object. A `remove` ignores
///   the body.
/// - The write applies to the copy of the bucket that `working` holds, or
///   else to its initial value. A new `uuid` key draws from the helper
///   generator seeded with `draw`.
///
/// Raises the `KeyedFailure` that says why, `NotAnObject` for a body that
/// is not a JSON object, when the write cannot be applied. A keyed write
/// raises before it changes anything, so the space's copies are then as
/// they were. Checks no bound and stores nothing.
fn crud_apply(
  working : WorkingCopies,
  bucket : @definitions.DataBucket,
  key_member : String,
  op : @definitions.DataOp,
  key : String?,
  incoming : Incoming,
  draw : UInt64,
) -> Json raise KeyedFailure {
  let text = key.unwrap_or("")
  let body = if op is Remove {
    Json::null()
  } else {
    // A body that is not JSON is not an object either.
    incoming.body_json().unwrap_or(Json::null())
  }
  let sent = working.sent(op, body)
  let i = working.reach(bucket.name, bucket.initial)
  let item = match op {
    Append =>
      working.append_item(
        i,
        bucket,
        key_member,
        body,
        @template.helper_generator(draw),
      )
    Replace => working.set_item(i, bucket, key_member, text, body)
    Merge => working.merge_item(i, bucket, key_member, text, body)
    Remove => working.remove_item(i, bucket, key_member, text)
  }
  working.show(op, bucket.name, key, body, sent~)
  item
}

///|
/// The decision of the CRUD Stub that serves `crud` for a request that asked
/// `call` of it, once its write, which left the working copies `working` of
/// its bucket, keyed by the member `key_member`, stored `item` or removed
/// it: 201 with the item and its `Location` for a create, which then knows
/// its key, else 200 with the item.
fn crud_stored(
  crud : @definitions.Crud,
  key_member : String,
  call : CrudCall,
  item : Json,
  working : WorkingCopies,
) -> Decision {
  let body = @template.compact_json_bytes(item)
  let data_written = ReadOnlyArray::from_array(working.names())
  let data_writes = working.shown.unwrap_or(no_writes_shown)
  guard call.op is Create else {
    return Decision(
      crud_plan(crud, 200, body, []),
      crud=call,
      data_written~,
      data_writes~,
    )
  }
  // A stored item always has a key.
  let key = item_key(item, key_member)
  Decision(
    crud_plan(crud, 201, body, [("Location", location(crud, key))]),
    crud={ op: call.op, key: Some(key), },
    data_written~,
    data_writes~,
  )
}

///|
/// The key text of `item`'s key member `key_member`, an item that a write
/// stored, which always has a valid key.
fn item_key(item : Json, key_member : String) -> String {
  guard item is Object(members) &&
    members.get(key_member) is Some(held) &&
    @definitions.key_text(held) is Some(key) else {
    abort("a stored item has a key")
  }
  key
}

///|
/// The decision of the CRUD Stub `stub`, which serves `crud`, for a request
/// that asked `call` of it and whose write could not be applied, for the
/// reason `failure`. The key of a create whose body's key an item has
/// already is that key.
fn crud_refused(
  crud : @definitions.Crud,
  stub : String,
  call : CrudCall,
  failure : KeyedFailure,
) -> Decision {
  let mut call = call
  let plan = match failure {
    NoItem(key) => no_item(crud, stub, key)
    NotAnObject(_) => bad_crud_request(crud, stub, "body is not a JSON object")
    OtherKey(_) => bad_crud_request(crud, stub, "key does not match the path")
    InvalidKey(_) => bad_crud_request(crud, stub, "invalid key")
    KeyTaken(key) => {
      call = { op: call.op, key: Some(key), }
      crud_failed(crud, 409, {
        "error": "key already exists",
        "stub": Json::string(stub),
        "key": Json::string(key),
      })
    }
    NoNewKey =>
      crud_failed(crud, 500, {
        "error": "no new key",
        "stub": Json::string(stub),
      })
  }
  Decision(plan, crud=call)
}

///|
/// The 400 of the CRUD Stub `stub`, which serves `crud`, for a request
/// whose body cannot be written, for the reason `error`.
fn bad_crud_request(
  crud : @definitions.Crud,
  stub : String,
  error : String,
) -> ResponsePlan {
  crud_failed(crud, 400, {
    "error": Json::string(error),
    "stub": Json::string(stub),
  })
}

///|
/// The 404 of the CRUD Stub `stub`, which serves `crud`, for an item path
/// whose key text `key` no item has.
fn no_item(
  crud : @definitions.Crud,
  stub : String,
  key : String,
) -> ResponsePlan {
  crud_failed(crud, 404, {
    "error": "no item with this key",
    "stub": Json::string(stub),
    "key": Json::string(key),
  })
}

///|
/// The `Location` of an item that a create of the CRUD Stub that serves
/// `crud` stored with the key text `key`: each segment of the Stub's path,
/// then the key text, each after a `/` and percent-encoded as `urlEncode`
/// encodes it. So the key `a b` under `/api/v1/orders` gives
/// `/api/v1/orders/a%20b`.
fn location(crud : @definitions.Crud, key : String) -> String {
  let path = crud.path
  let out = StringBuilder()
  // The path starts with `/`, and has no empty segment.
  let mut start = 1
  for i in 1..<=path.length() {
    if i == path.length() || path[i] == '/' {
      out.write_char('/')
      @template.write_url_encoded(out, path.exact_view(start~, end=i))
      start = i + 1
    }
  }
  out.write_char('/')
  @template.write_url_encoded(out, key)
  out.to_string()
}

///|
/// An answer of a CRUD Stub that serves `crud`: `status`, with `body`, a
/// JSON value in compact JSON, its `Content-Type`, then smock's
/// `headers`, then the Stub's `crud.headers`.
fn crud_plan(
  crud : @definitions.Crud,
  status : Int32,
  body : Bytes,
  headers : Array[(String, String)],
) -> ResponsePlan {
  let given = crud.headers
  // Room for the Smock-Mock field the Default Mock adds.
  let fields = Array(capacity=1 + headers.length() + given.length() + 1)
  fields.push(("Content-Type", "application/json"))
  for header in headers {
    fields.push(header)
  }
  for i in 0..<given.length() {
    fields.push(given[i])
  }
  {
    status,
    headers: fields,
    body: Bytes(body),
    delay_ms: 0,
    fault: None,
    grpc: None,
  }
}

///|
/// A failure of a CRUD Stub that serves `crud`: `status`, with `body`, an
/// object that says what went wrong, as `{"error": "<what>", "stub":
/// "<id>", ...}`, and the Stub's `crud.headers`.
fn crud_failed(
  crud : @definitions.Crud,
  status : Int32,
  body : Json,
) -> ResponsePlan {
  crud_plan(crud, status, @template.compact_json_bytes(body), [])
}
