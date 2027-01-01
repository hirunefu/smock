// Seam 2 test of cookie conditions and of the operators $not and $exists: a
// running smock reads the cookies of every Cookie line of a request, and
// names a failed cookie or query parameter in the Smock-Near-Miss header
// and in the Journal's Near miss. Every Admin API response is checked
// against the OpenAPI document (contract_test.mbt).

///|
async test "over HTTP, cookies from two Cookie lines decide which Stub answers, with $not and $exists, and a failed cookie or query parameter is named in the Near miss" {
  let defs =
    #|{ "mocks": [{ "name": "shop", "hosts": ["localhost"] }],
    #|  "stubs": [
    #|    { "id": "cart", "mock": "shop",
    #|      "request": { "path": "/cart",
    #|        "query": { "preview": { "$exists": false } },
    #|        "cookies": { "session": { "pattern": "sess_.*" }, "debug": { "$not": "1" } } },
    #|      "response": { "status": 200, "body": "cart" } } ] }
  with_definitions([("shop.json", defs)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let session = baggage("cookies")
      let host = ("Host", "localhost")
      inspect(
        [
          smock.request("GET", "/cart", headers=[
            host,
            session,
            ("Cookie", "theme=dark; session=sess_1"),
            ("Cookie", "debug=0"),
          ]),
          smock.request("GET", "/cart", headers=[
            host,
            session,
            ("Cookie", "session=sess_1"),
            ("Cookie", "debug=1"),
          ]),
          smock.request("GET", "/cart?preview", headers=[
            host,
            session,
            ("Cookie", "session=sess_1"),
            ("Cookie", "debug=0"),
          ]),
        ].join("\n---\n"),
        content=(
          #|HTTP/1.1 200 OK
          #|Date: <now>
          #|Content-Length: 4
          #|
          #|cart
          #|---
          #|HTTP/1.1 404 Not Found
          #|Content-Type: application/json
          #|Smock-Near-Miss: cart; failed=cookie:debug
          #|Date: <now>
          #|Content-Length: 27
          #|
          #|{"error":"no Stub matched"}
          #|---
          #|HTTP/1.1 404 Not Found
          #|Content-Type: application/json
          #|Smock-Near-Miss: cart; failed=query:preview
          #|Date: <now>
          #|Content-Length: 27
          #|
          #|{"error":"no Stub matched"}
        ),
      )
      let unmatched = smock.admin(
        "GET",
        "/v1/journal/unmatched",
        headers=session_headers(Some("cookies")),
      )
      inspect(unmatched.status, content="200")
      guard unmatched.json()
        is Object(
          {
            "entries": [
              Object({ "nearMiss": of_cookie, .. }),
              Object({ "nearMiss": of_parameter, .. }),
            ],
            ..
          },
        ) else {
        fail("not two entries with a Near miss: \{unmatched.body}")
      }
      json_inspect([of_cookie, of_parameter], content=[
        {
          "stub": "cart",
          "stubSource": "file",
          "failed": [
            {
              "condition": "cookie:debug",
              "expected": { "$not": "1" },
              "actual": ["1"],
            },
          ],
        },
        {
          "stub": "cart",
          "stubSource": "file",
          "failed": [
            {
              "condition": "query:preview",
              "expected": { "$exists": false },
              "actual": [""],
            },
          ],
        },
      ])
    })
  })
}
