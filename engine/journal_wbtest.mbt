// What the Journal keeps of an entry once the bound evicts it or a reset
// removes it: nothing but the counts. Nothing outside the engine can see
// whether a removed entry is still reachable, so this test looks at the
// Journal's ring buffer itself, through views of it taken before each
// step.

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
  // sentence that the maintainer chose on 2026-12-17 (the fifty-eighth
  // round of #275's answers, point 17, #333). The Journal holds its
  // entries in a core Deque, whose pop_front doc comment says: "The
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
