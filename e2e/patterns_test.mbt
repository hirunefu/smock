// Seam 2 test of pattern conditions: a Stub with a pattern answers on the
// wire.

///|
/// A Definition file whose Stub matches the path by a pattern.
let pattern_users : String =
  #|{ "mocks": [{ "name": "users" }],
  #|  "stubs": [{ "id": "get-user", "mock": "users",
  #|    "request": { "method": "GET", "path": { "pattern": "/users/[0-9]+" } },
  #|    "response": { "status": 200, "body": "a user" } }] }

///|
async test "smock serve answers a request whose path matches a Stub's pattern as a whole" {
  with_definitions([("users.json", pattern_users)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let status = (response : String) => {
        response[:response.find("\n").unwrap_or(0)].to_owned()
      }
      inspect(
        [
          status(smock.get("/users/42")),
          status(smock.get("/users/42/orders")),
          status(smock.get("/users/me")),
        ].join("\n"),
        content=(
          #|200 OK
          #|404 Not Found
          #|404 Not Found
        ),
      )
    })
  })
}
