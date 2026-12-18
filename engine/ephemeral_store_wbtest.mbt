// How the engine stores Ephemeral Stubs: by Mock and Session, with no
// list and no map left empty. Nothing outside the engine can see an empty
// list or map, since a Mock or Session without one has no Ephemeral Stubs
// either way, so this test looks at the store itself after Admin API
// operations, resets and a reload.

///|
/// How many Ephemeral Stubs the store holds, by Mock and Session.
fn ephemeral_counts(engine : Engine) -> String {
  let counts : Map[String, Map[String?, Int32]] = Map([])
  for mock, by_session in engine.ephemeral.by_mock {
    let sessions : Map[String?, Int32] = Map([])
    for session, list in by_session {
      sessions[session] = list.length()
    }
    counts[mock] = sessions
  }
  @debug.to_string(counts)
}

///|
test "deleting the last Ephemeral Stub of a Mock and Session, a reset and a reload that drops its Mock leave nothing of them in the store" {
  // Source: "Once the last Ephemeral Stub of a Mock and Session is
  // deleted, or a reset or a reload removes them, smock keeps nothing of
  // them, so Sessions that add Ephemeral Stubs and delete them again leave
  // nothing of them behind" (admin-api.md, Sessions and Ephemeral Stubs),
  // the sentence that the maintainer chose on 2026-12-17 (the fifty-eighth
  // round of #275's answers, point 16, #333). So the store keeps no
  // Session of a Mock once that Session's last Ephemeral Stub of the Mock
  // is gone, and no Mock once its last one is gone.
  let mocks =
    #|{ "mocks": [{ "name": "users", "default": true }, { "name": "orders", "hosts": ["orders.svc"] }],
  let stubs =
    #|  "stubs": [
    #|    { "id": "get-user", "mock": "users", "request": { "path": "/users/1" },
    #|      "response": { "status": 200 } },
    #|    { "id": "get-order", "mock": "orders", "request": { "path": "/orders/1" },
    #|      "response": { "status": 200 } } ] }
  let set = (files : String) => @definitions.DefinitionSet::{
    files: [("files.json", @utf8.encode(files))],
    body_files: [],
  }
  guard @definitions.load(set(mocks + stubs)) is Ok(snapshot) else {
    fail("not loaded")
  }
  let engine = Engine(snapshot)
  let add = (mock : String, session : String?) => {
    engine.add_ephemeral_stub(
      mock~,
      session~,
      @json.parse(
        "{\"request\":{\"method\":\"GET\",\"path\":\"/x\"},\"response\":{\"status\":503}}",
      ),
    ).id
  }
  let out = []
  let show = (label : String) => {
    out.push("\{label}: \{ephemeral_counts(engine)}")
  }
  let first = add("users", Some("test-a"))
  let second = add("users", Some("test-a"))
  let third = add("users", Some("test-b"))
  show("test-a adds two to users, test-b one")
  engine.delete_ephemeral_stub(mock="users", session=Some("test-a"), id=first)
  show("test-a deletes one of its two")
  engine.delete_ephemeral_stub(mock="users", session=Some("test-a"), id=second)
  show("test-a deletes its last of users")
  engine.delete_ephemeral_stub(mock="users", session=Some("test-b"), id=third)
  show("test-b deletes the last of users")
  ignore(add("users", Some("test-a")))
  ignore(add("orders", Some("test-a")))
  ignore(add("users", None))
  show("test-a adds one to users and one to orders, no Session one to users")
  ignore(engine.reset(Session(Some("test-a"))))
  show("reset Session test-a")
  ignore(engine.reset(Session(None)))
  show("reset without a Session")
  ignore(add("users", Some("test-a")))
  ignore(add("users", Some("test-b")))
  ignore(add("orders", Some("test-b")))
  show("test-a and test-b add to users, test-b to orders")
  ignore(engine.reset(Mock("users")))
  show("reset Mock users")
  ignore(add("users", Some("test-a")))
  show("test-a adds to users")
  ignore(engine.reset(All))
  show("reset all")
  ignore(add("users", Some("test-a")))
  ignore(add("orders", Some("test-a")))
  show("test-a adds to users and orders")
  let without_users =
    #|{ "mocks": [{ "name": "orders", "hosts": ["orders.svc"] }],
    #|  "stubs": [] }
  ignore(engine.reload(set(without_users), at=0))
  show("reload, users removed")
  inspect(
    out.join("\n"),
    content=(
      #|test-a adds two to users, test-b one: { "users": { Some("test-a"): 2, Some("test-b"): 1 } }
      #|test-a deletes one of its two: { "users": { Some("test-a"): 1, Some("test-b"): 1 } }
      #|test-a deletes its last of users: { "users": { Some("test-b"): 1 } }
      #|test-b deletes the last of users: {}
      #|test-a adds one to users and one to orders, no Session one to users: {
      #|  "users": { Some("test-a"): 1, None: 1 },
      #|  "orders": { Some("test-a"): 1 },
      #|}
      #|reset Session test-a: { "users": { None: 1 } }
      #|reset without a Session: {}
      #|test-a and test-b add to users, test-b to orders: {
      #|  "users": { Some("test-a"): 1, Some("test-b"): 1 },
      #|  "orders": { Some("test-b"): 1 },
      #|}
      #|reset Mock users: { "orders": { Some("test-b"): 1 } }
      #|test-a adds to users: { "orders": { Some("test-b"): 1 }, "users": { Some("test-a"): 1 } }
      #|reset all: {}
      #|test-a adds to users and orders: { "users": { Some("test-a"): 1 }, "orders": { Some("test-a"): 1 } }
      #|reload, users removed: { "orders": { Some("test-a"): 1 } }
    ),
  )
}
