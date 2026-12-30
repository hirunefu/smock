///|
/// A Mock whose unmatched requests get 501, with Stubs that answer from a
/// body file, match on the query, a header and a JSON body and send a
/// header given an array, or win by priority.
let teapot : String =
  #|{ "mocks": [{ "name": "teapot", "noMatch": { "status": 501 } }],
  #|  "stubs": [
  #|    { "id": "get-user", "mock": "teapot", "priority": 10,
  #|      "request": { "method": "GET", "path": "/users/1" },
  #|      "response": { "status": 200,
  #|        "headers": { "Content-Type": "application/json" },
  #|        "bodyFile": "users/1.json" } },
  #|    { "id": "create-user", "mock": "teapot",
  #|      "request": { "method": "POST", "path": "/users",
  #|        "query": { "dry run": "yes" },
  #|        "headers": { "content-type": "application/json" },
  #|        "body": { "json": { "name": "Zoë" } } },
  #|      "response": { "status": 201,
  #|        "headers": { "X-A": "1",
  #|          "Set-Cookie": ["session=abc; Path=/; HttpOnly",
  #|            "theme=dark; Path=/; Expires=Wed, 21 Oct 2026 07:28:00 GMT"],
  #|          "X-B": ["only"] },
  #|        "body": "created" } },
  #|    { "id": "first", "mock": "teapot", "priority": 1,
  #|      "request": { "path": "/users/first" },
  #|      "response": { "status": 200, "body": "first" } },
  #|    { "id": "shadowed", "mock": "teapot",
  #|      "request": { "path": "/users/first" },
  #|      "response": { "status": 200, "body": "shadowed" } } ] }

///|
async test "smock serve answers from a body file, matches exact and json conditions, sends a header given an array as one field line per value, and sends the Mock's no-match status" {
  let user = "{\n  \"id\": 1,\n  \"name\": \"Alice\"\n}\n"
  with_definitions([("teapot.json", teapot), ("files/users/1.json", user)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let out = [
        smock.send("GET", "/users/1?full=1"),
        smock.send("GET", "/users/first"),
        smock.send(
          "POST",
          "/users?dry%20run=yes",
          headers=[("Content-Type", "application/json")],
          body="{\"id\": 7, \"name\": \"Zo\\u00eb\"}",
        ),
        smock.send(
          "POST",
          "/users?dry+run=yes",
          headers=[("Content-Type", "application/json")],
          body="{\"name\": \"Zoe\"}",
        ),
        smock.send("GET", "/users/2"),
      ]
      inspect(
        out.join("\n---\n"),
        content=(
          #|HTTP/1.1 200 OK
          #|Content-Type: application/json
          #|Accept-Ranges: bytes
          #|Smock-Mock: teapot; via=default
          #|Date: <now>
          #|Content-Length: 33
          #|
          #|{
          #|  "id": 1,
          #|  "name": "Alice"
          #|}
          #|
          #|---
          #|HTTP/1.1 200 OK
          #|Smock-Mock: teapot; via=default
          #|Date: <now>
          #|Content-Length: 5
          #|
          #|first
          #|---
          #|HTTP/1.1 201 Created
          #|X-A: 1
          #|Set-Cookie: session=abc; Path=/; HttpOnly
          #|Set-Cookie: theme=dark; Path=/; Expires=Wed, 21 Oct 2026 07:28:00 GMT
          #|X-B: only
          #|Smock-Mock: teapot; via=default
          #|Date: <now>
          #|Content-Length: 7
          #|
          #|created
          #|---
          #|HTTP/1.1 501 Not Implemented
          #|Content-Type: application/json
          #|Smock-Near-Miss: first; failed=path
          #|Smock-Mock: teapot; via=default
          #|Date: <now>
          #|Content-Length: 27
          #|
          #|{"error":"no Stub matched"}
          #|---
          #|HTTP/1.1 501 Not Implemented
          #|Content-Type: application/json
          #|Smock-Near-Miss: first; failed=path
          #|Smock-Mock: teapot; via=default
          #|Date: <now>
          #|Content-Length: 27
          #|
          #|{"error":"no Stub matched"}
        ),
      )
    })
  })
}

///|
async test "smock serve reads body files from the body-file subdirectory its setting names" {
  let defs =
    #|{ "mocks": [{ "name": "users" }],
    #|  "stubs": [{ "id": "get-user", "mock": "users",
    #|    "request": { "path": "/users/1" },
    #|    "response": { "status": 200, "bodyFile": "users/1.json" } }] }
  with_definitions(
    [
      ("users.json", defs),
      ("bodies/users/1.json", "from bodies/"),
      ("files/users/1.json", "from files/"),
    ],
    dir => {
      let _ = with_smock(
        ["--dir", dir, "--port", "0", "--body-file-dir", "bodies"],
        smock => {
          inspect(
            smock.send("GET", "/users/1"),
            content=(
              #|HTTP/1.1 200 OK
              #|Accept-Ranges: bytes
              #|Smock-Mock: users; via=default
              #|Date: <now>
              #|Content-Length: 12
              #|
              #|from bodies/
            ),
          )
        },
      )
    },
  )
}
