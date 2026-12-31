// What the Journal keeps that nothing outside the engine can see. Of an
// entry that the bound evicts or a reset removes, it keeps nothing but the
// counts: a test looks at the Journal's ring buffer itself, through views
// of it taken before each step. Of what a Stub expects, its entries share
// the Stub's own copy: a test compares them by physical equality.

///|
/// How many of `removed` the views `views` of the Journal's buffer still
/// hold, by physical equality.
fn still_held(
  views : (ArrayView[JournalEntry], ArrayView[JournalEntry]),
  removed : Array[JournalEntry],
) -> Int32 {
  let mut count = 0
  for entry in removed {
    if views.0.iter().any(held => physical_equal(held, entry)) ||
      views.1.iter().any(held => physical_equal(held, entry)) {
      count += 1
    }
  }
  count
}

///|
test "the Journal keeps nothing of an entry once the bound evicts it or a reset removes it" {
  // Source: "Apart from those counts, smock keeps nothing of an entry once
  // it is evicted or a reset removes it" (admin-api.md, The Journal), the
  // sentence that the maintainer chose on 2026-12-17 (#333). The Journal
  // holds its entries in a core Deque, whose pop_front doc comment says: "The
  // vacated slot goes on referring to the removed element, so an
  // `ArrayView` obtained from `Deque::as_views` beforehand keeps observing
  // it, and it is released only once a later push reuses the slot, the
  // buffer grows, or the buffer is dropped." So views of the buffer taken
  // before each step, while the buffer neither grows nor is dropped, would
  // still show an entry that the Journal kept; they show none, and the
  // buffer is the same size after each step.
  let files =
    #|{ "mocks": [{ "name": "users", "default": true }, { "name": "orders", "hosts": ["orders.svc"] }],
    #|  "stubs": [
    #|    { "id": "get-user", "mock": "users", "request": { "path": "/users/1" },
    #|      "response": { "status": 200 } },
    #|    { "id": "get-order", "mock": "orders", "request": { "path": "/orders/1" },
    #|      "response": { "status": 200 } } ] }
  let set : @definitions.DefinitionSet = {
    files: [("files.json", @utf8.encode(files))],
    body_files: [],
  }
  guard @definitions.load(set) is Ok(snapshot) else { fail("not loaded") }
  let engine = Engine(snapshot, journal=JournalSettings(max_entries=12))
  let rand = @prng.Generator(1)
  let record = (session : String, target : String) => {
    let request : Request = {
      meth: "GET",
      target,
      version: "HTTP/1.1",
      headers: [],
      body: b"",
    }
    let outcome = engine.handle(request, session=Some(session), now=0, rand~)
    guard outcome.journal is Some(entry) else { abort("no entry") }
    engine.commit(entry)
  }
  let entries = engine.journal.entries
  let out = []
  let look = (
    label : String,
    removed : Array[JournalEntry],
    views : (ArrayView[JournalEntry], ArrayView[JournalEntry]),
    capacity : Int32,
  ) => {
    out.push(
      "\{label}: \{removed.length()} removed, \{still_held(views, removed)} still held, the same size: \{capacity == entries.capacity()}",
    )
  }
  // Twelve entries, the entry bound, in the Sessions s1, s2 and s3 in turn,
  // for users and orders in turn, so that the buffer has grown before the
  // first view is taken.
  for i in 0..<12 {
    record(
      ["s1", "s2", "s3"][i % 3],
      if i % 2 == 0 {
        "/users/1"
      } else {
        "http://orders.svc/orders/1"
      },
    )
  }
  // The bound evicts the oldest entry when a thirteenth comes.
  let removed = [entries.front().unwrap()]
  let views = entries.as_views()
  let capacity = entries.capacity()
  record("s2", "/users/1")
  look("the bound evicts the oldest", removed, views, capacity)
  // A Session reset, after an entry of the Session that comes last.
  record("s1", "/users/1")
  let removed = entries.iter().filter(e => e.session == Some("s1")).collect()
  let views = entries.as_views()
  let capacity = entries.capacity()
  ignore(engine.reset(Session(Some("s1"))))
  look("a reset of Session s1", removed, views, capacity)
  // A Mock reset, after an entry of the Mock that comes last.
  record("s3", "http://orders.svc/orders/1")
  let removed = entries.iter().filter(e => e.mock == Some("orders")).collect()
  let views = entries.as_views()
  let capacity = entries.capacity()
  ignore(engine.reset(Mock("orders")))
  look("a reset of Mock orders", removed, views, capacity)
  // The whole reset.
  let removed = entries.iter().collect()
  let views = entries.as_views()
  let capacity = entries.capacity()
  ignore(engine.reset(All))
  look("the whole reset", removed, views, capacity)
  inspect(
    out.join("\n"),
    content=(
      #|the bound evicts the oldest: 1 removed, 0 still held, the same size: true
      #|a reset of Session s1: 4 removed, 0 still held, the same size: true
      #|a reset of Mock orders: 4 removed, 0 still held, the same size: true
      #|the whole reset: 5 removed, 0 still held, the same size: true
    ),
  )
}

///|
/// Whether two Near misses hold the same text or value for what a condition
/// expects, by physical equality, and not two copies of it.
fn same_expected(a : Expected, b : Expected) -> Bool {
  match (a, b) {
    (Exact(a), Exact(b)) => physical_equal(a, b)
    (ExactBody(a), ExactBody(b)) => physical_equal(a, b)
    (Pattern(a), Pattern(b)) => physical_equal(a, b)
    (Json(a), Json(b)) => physical_equal(a, b)
    (Not(a), Not(b)) => same_expected(a, b)
    (CrudPath(a), CrudPath(b)) => physical_equal(a, b)
    (CrudMethods(a), CrudMethods(b)) => physical_equal(a, b)
    _ => false
  }
}

///|
test "the entries of two requests share what the Stub expects and the names of its conditions, whatever the condition" {
  // Source: "What the Near miss's conditions are about and expect is the
  // Stub's own, which the entries share" (JournalSettings' max_bytes), so
  // an entry holds no copy that it does not count.
  let files =
    #|{ "mocks": [{ "name": "text", "hosts": ["text.svc"] }, { "name": "json", "hosts": ["json.svc"] },
    #|            { "name": "pattern", "hosts": ["pattern.svc"] }, { "name": "form", "hosts": ["form.svc"] },
    #|            { "name": "xml", "hosts": ["xml.svc"] },
    #|            { "name": "crud", "hosts": ["crud.svc"] }],
    #|  "data": [{ "mock": "crud", "name": "orders", "key": "id", "json": [] }],
    #|  "stubs": [
    #|    { "id": "text", "mock": "text", "request": { "method": "PUT", "path": { "pattern": "/a+" },
    #|      "query": { "q": "1" }, "headers": { "X-Key": { "$not": { "pattern": "v.*" } } },
    #|      "cookies": { "c": "2" }, "body": "the text" },
    #|      "scenario": { "name": "power", "requires": "On" }, "response": { "status": 200 } },
    #|    { "id": "json", "mock": "json", "request": { "body": { "json": { "a": [1, { "b": "c" }] } } },
    #|      "response": { "status": 200 } },
    #|    { "id": "pattern", "mock": "pattern", "request": { "body": { "pattern": "[0-9]+" } },
    #|      "response": { "status": 200 } },
    #|    { "id": "form", "mock": "form", "request": { "body": { "form": { "f": "3" } } },
    #|      "response": { "status": 200 } },
    #|    { "id": "xml", "mock": "xml", "request": { "body": { "xml": { "/a/@b": "4" } } },
    #|      "response": { "status": 200 } },
    #|    { "id": "crud", "mock": "crud", "crud": { "path": "/orders", "bucket": "orders" } } ] }
  let set : @definitions.DefinitionSet = {
    files: [("files.json", @utf8.encode(files))],
    body_files: [],
  }
  let snapshot = match @definitions.load(set) {
    Ok(snapshot) => snapshot
    Err(problems) => fail(problems.map(p => p.to_string()).join("\n"))
  }
  let engine = Engine(snapshot)
  let rand = @prng.Generator(1)
  let near_miss = (mock : String) => {
    let request : Request = {
      meth: "HEAD",
      target: "http://\{mock}.svc/",
      version: "HTTP/1.1",
      headers: [("X-Key", "v1")],
      body: b"another",
    }
    let outcome = engine.handle(request, session=None, now=0, rand~)
    guard outcome.journal is Some(entry) else { abort("no entry") }
    engine.commit(entry)
    let entries = engine.journal.entries
    entries[entries.length() - 1].near_miss.unwrap()
  }
  let out = []
  for mock in ["text", "json", "pattern", "form", "xml", "crud"] {
    let first = near_miss(mock).failed
    let second = near_miss(mock).failed
    for i, a in first {
      let b = second[i]
      let name = match (a.condition.parts().1, b.condition.parts().1) {
        (Some(a), Some(b)) => physical_equal(a, b)
        (a, b) => a is None && b is None
      }
      out.push(
        "\{mock}: \{a.condition.to_string()}: name \{name}, expected \{same_expected(a.expected, b.expected)}",
      )
    }
  }
  inspect(
    out.join("\n"),
    content=(
      #|text: method: name true, expected true
      #|text: path: name true, expected true
      #|text: query:q: name true, expected true
      #|text: header:x-key: name true, expected true
      #|text: cookie:c: name true, expected true
      #|text: body: name true, expected true
      #|text: scenario:power: name true, expected true
      #|json: body: name true, expected true
      #|pattern: body: name true, expected true
      #|form: form:f: name true, expected true
      #|xml: xml:/a/@b: name true, expected true
      #|crud: method: name true, expected true
      #|crud: path: name true, expected true
    ),
  )
}
