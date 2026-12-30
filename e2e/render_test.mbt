// Seam 2 tests of rendering: `smock render` on a temporary definitions
// directory, and the Admin render operation, checked against the OpenAPI
// document (contract_test.mbt).

///|
/// The Mock `users` in a JSON file, with a Stub that has every kind of
/// condition and a header given an array, and in a YAML file a Stub that
/// answers from a body file.
let render_definitions : Array[(String, String)] = [
  (
    "10-users.json",
    (
      #|{ "mocks": [{ "name": "users", "hosts": ["users.example.com"] }],
      #|  "stubs": [{ "id": "create-user", "mock": "users",
      #|    "request": { "method": "POST", "path": "/users",
      #|      "query": { "dry": "yes" },
      #|      "headers": { "X-Api-Key": "secret" },
      #|      "body": { "json": { "name": "Zoë" } } },
      #|    "response": { "status": 201,
      #|      "headers": { "Location": "/users/7", "Set-Cookie": ["a=1", "b=2"],
      #|        "Content-Type": "application/json" },
      #|      "body": "{\"id\":7}" } }] }
    ),
  ),
  (
    "20-users.yaml",
    (
      #|stubs:
      #|  - id: get-user
      #|    mock: users
      #|    request: { method: GET, path: /users/1 }
      #|    response:
      #|      status: 200
      #|      headers: { Content-Type: application/json }
      #|      bodyFile: users/1.json
    ),
  ),
  ("files/users/1.json", "{\"id\":1,\"name\":\"Alice\"}\n"),
  // Sample requests. A subdirectory holds no Definition files.
  (
    "samples/match.json",
    (
      #|{ "method": "POST", "path": "/users", "query": { "dry": "yes" },
      #|  "headers": { "X-Api-Key": "secret" }, "body": "{\"name\": \"Zoë\"}" }
    ),
  ),
  (
    "samples/fail.json",
    (
      #|{ "method": "PUT", "path": "/users",
      #|  "headers": { "x-api-key": ["wrong", "also wrong"] }, "body": "{}" }
    ),
  ),
  ("samples/user.json", "{ \"path\": \"/users/1\" }"),
]

///|
/// `text`, a rendering as JSON, with the time and the seed it used, which
/// change from run to run unless they are given, as `<time>` and `<seed>`.
fn masked(text : String) -> String {
  // Where the value of `name` starts, after `"name":` and any space.
  let value_at = (text : String, name : String) => {
    text
    .find("\"\{name}\":")
    .map(start => {
      let mut from = start + name.length() + 3
      while from < text.length() && text[from] == ' ' {
        from += 1
      }
      from
    })
  }
  let mut text = text
  if value_at(text, "time") is Some(from) &&
    text[from + 1:].find("\"") is Some(length) {
    text = "\{text[:from + 1]}<time>\{text[from + 1 + length:]}"
  }
  if value_at(text, "seed") is Some(from) {
    let mut end = from
    while end < text.length() && text[end] >= '0' && text[end] <= '9' {
      end += 1
    }
    text = "\{text[:from]}<seed>\{text[end:]}"
  }
  text
}

///|
async test "smock render prints the named Stub's status, headers and body for a sample request, with no failed conditions when it meets them all" {
  with_definitions(render_definitions, dir => {
    inspect(
      masked(
        render([
          "--dir",
          dir,
          "create-user",
          "--request",
          "\{dir}/samples/match.json",
        ]),
      ),
      content=(
        #|status 0
        #|{
        #|  "stub": "create-user",
        #|  "mock": "users",
        #|  "time": "<time>",
        #|  "seed": <seed>,
        #|  "responseIndex": null,
        #|  "variables": {},
        #|  "dataWrites": [],
        #|  "response": {
        #|    "status": 201,
        #|    "headers": [
        #|      {
        #|        "name": "Location",
        #|        "value": "/users/7"
        #|      },
        #|      {
        #|        "name": "Set-Cookie",
        #|        "value": "a=1"
        #|      },
        #|      {
        #|        "name": "Set-Cookie",
        #|        "value": "b=2"
        #|      },
        #|      {
        #|        "name": "Content-Type",
        #|        "value": "application/json"
        #|      }
        #|    ],
        #|    "body": {
        #|      "encoding": "utf-8",
        #|      "data": "{\"id\":7}",
        #|      "size": 8,
        #|      "truncated": false
        #|    },
        #|    "events": null
        #|  },
        #|  "templateError": null,
        #|  "failed": []
        #|}
        #|
      ),
    )
  })
}

///|
async test "smock render reads the directory as smock serve does: body files from the body-file subdirectory, YAML files, and SMOCK_DIR" {
  with_definitions(render_definitions, dir => {
    write(dir, "bodies/users/1.json", "from bodies\n")
    let sample = "\{dir}/samples/user.json"
    let out = []
    for
      run in [
        (["--dir", dir, "get-user", "--request", sample], Map([])),
        (
          [
            "--dir", dir, "get-user", "--request", sample, "--body-file-dir", "bodies",
          ],
          Map([]),
        ),
        (
          ["get-user", "--request", sample],
          { "SMOCK_DIR": dir, "SMOCK_BODY_FILE_DIR": "bodies" },
        ),
      ] {
      let (args, env) = run
      let (status, stdout, stderr) = render_output(args, env~)
      out.push("status \{status}: \{rendered(@json.parse(stdout))}\{stderr}")
    }
    inspect(
      out.join("\n"),
      content=(
        #|status 0: {"stub":"get-user","mock":"users","response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"},{"name":"Accept-Ranges","value":"bytes"}],"body":{"encoding":"utf-8","data":"{\"id\":1,\"name\":\"Alice\"}\n","size":24,"truncated":false},"events":null},"failed":[]}
        #|status 0: {"stub":"get-user","mock":"users","response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"},{"name":"Accept-Ranges","value":"bytes"}],"body":{"encoding":"utf-8","data":"from bodies\n","size":12,"truncated":false},"events":null},"failed":[]}
        #|status 0: {"stub":"get-user","mock":"users","response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"},{"name":"Accept-Ranges","value":"bytes"}],"body":{"encoding":"utf-8","data":"from bodies\n","size":12,"truncated":false},"events":null},"failed":[]}
      ),
    )
  })
}

///|
/// The Mock `market`: a Stub that sets a Variable and makes a write of each
/// kind, one that streams events, and one whose template needs the query
/// parameter `name`; with a sample request for each.
let market_definitions : Array[(String, String)] = [
  (
    "30-market.yaml",
    (
      #|mocks:
      #|  - name: market
      #|data:
      #|  - { mock: market, name: last, json: null }
      #|  - { mock: market, name: orders, key: id, json: [{ id: 1, status: new }, { id: 2, status: new }] }
      #|stubs:
      #|  - id: pay-order
      #|    mock: market
      #|    request: { method: POST, path: { pattern: "/orders/[0-9]+/pay" } }
      #|    variables: { paid: "${path[1]}" }
      #|    dataWrites:
      #|      - { op: set, bucket: last, value: "${path[1]}" }
      #|      - { op: merge, bucket: orders, key: "${path[1]}", value: { status: paid } }
      #|      - { op: append, bucket: orders, value: { status: new } }
      #|      - { op: remove, bucket: orders, key: "2" }
      #|    response: { status: 204 }
      #|  - id: prices
      #|    mock: market
      #|    request: { method: GET, path: /prices }
      #|    response:
      #|      status: 200
      #|      events:
      #|        - { event: price, id: "1", json: { price: 101 } }
      #|        - { delay: 50, data: closed }
      #|  - id: greeting
      #|    mock: market
      #|    request: { method: GET, path: /greeting }
      #|    response: { status: 200, template: true, body: "Hello, ${query.name}" }
    ),
  ),
  ("samples/pay.json", "{ \"method\": \"POST\", \"path\": \"/orders/1/pay\" }"),
  ("samples/prices.json", "{ \"path\": \"/prices\" }"),
  ("samples/nobody.json", "{ \"path\": \"/greeting\" }"),
]

///|
/// A rendering as one line of JSON, without the warnings, which only the
/// Admin API gives.
fn without_warnings(json : Json) -> String {
  guard json is Object(members) else { return "not an object" }
  members.remove("warnings")
  Json::object(members).stringify()
}

///|
/// What the Stub of a rendering writes and streams, and why its template
/// failed, as one line of JSON.
fn writes_and_events(json : Json) -> String {
  guard json
    is {
      "variables": variables,
      "dataWrites": writes,
      "response": { "events": events, .. },
      "templateError": error,
      ..
    } else {
    return "not a rendering: \{json.stringify()}"
  }
  let shown : Json = {
    "variables": variables,
    "dataWrites": writes,
    "events": events,
    "templateError": error,
  }
  shown.stringify()
}

///|
async test "smock render and the Admin render operation give the same rendering for the same files, sample, time and seed: the response or its events, the failed conditions, the variables, the data writes and a template error" {
  with_definitions([..render_definitions, ..market_definitions], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let time = "2026-10-12T14:30:05Z"
      let out = []
      for
        case in [
          ("create-user", "match"),
          ("create-user", "fail"),
          ("get-user", "user"),
          ("get-user", "match"),
          ("pay-order", "pay"),
          ("prices", "prices"),
          ("greeting", "nobody"),
        ] {
        let (id, sample) = case
        let file = "\{dir}/samples/\{sample}.json"
        let (status, stdout, _) = render_output([
          "--dir", dir, id, "--request", file, "--time", time, "--seed", "7",
        ])
        let response = smock.render(
          id,
          sample=file,
          query="?time=\{time}&seed=7",
        )
        let from_cli = without_warnings(@json.parse(stdout))
        let from_admin = without_warnings(response.json())
        out.push(
          "\{id} for \{sample}: render \{status}, admin \{response.status}, same: \{from_cli == from_admin}",
        )
        out.push("  \{writes_and_events(response.json())}")
      }
      inspect(
        out.join("\n"),
        content=(
          #|create-user for match: render 0, admin 200, same: true
          #|  {"variables":{},"dataWrites":[],"events":null,"templateError":null}
          #|create-user for fail: render 0, admin 200, same: true
          #|  {"variables":{},"dataWrites":[],"events":null,"templateError":null}
          #|get-user for user: render 0, admin 200, same: true
          #|  {"variables":{},"dataWrites":[],"events":null,"templateError":null}
          #|get-user for match: render 0, admin 200, same: true
          #|  {"variables":{},"dataWrites":[],"events":null,"templateError":null}
          #|pay-order for pay: render 0, admin 200, same: true
          #|  {"variables":{"paid":"1"},"dataWrites":[{"op":"set","bucket":"last","key":null,"value":"1"},{"op":"merge","bucket":"orders","key":"1","value":{"status":"paid"}},{"op":"append","bucket":"orders","key":null,"value":{"status":"new","id":3}},{"op":"remove","bucket":"orders","key":"2","value":null}],"events":null,"templateError":null}
          #|prices for prices: render 0, admin 200, same: true
          #|  {"variables":{},"dataWrites":[],"events":[{"delay":0,"event":"price","id":"1","data":"{\"price\":101}"},{"delay":50,"data":"closed"}],"templateError":null}
          #|greeting for nobody: render 0, admin 200, same: true
          #|  {"variables":{},"dataWrites":[],"events":null,"templateError":{"at":"/response/body","message":"query.name is missing"}}
        ),
      )
    })
  })
}

///|
async test "the Admin render operation answers with the rendering, the failed conditions and the warnings" {
  with_definitions(render_definitions, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let matched = smock.render("get-user", sample="\{dir}/samples/user.json")
      let failed = smock.render(
        "create-user",
        body="{ \"method\": \"POST\", \"path\": \"/users\", \"query\": { \"dry\": \"no\" } }",
      )
      inspect(
        "\{matched.status}\n\{masked(matched.body)}\n\{failed.status}\n\{masked(failed.body)}",
        content=(
          #|200
          #|{"stub":"get-user","mock":"users","time":"<time>","seed":<seed>,"responseIndex":null,"variables":{},"dataWrites":[],"response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"},{"name":"Accept-Ranges","value":"bytes"}],"body":{"encoding":"utf-8","data":"{\"id\":1,\"name\":\"Alice\"}\n","size":24,"truncated":false},"events":null},"templateError":null,"failed":[],"warnings":[]}
          #|200
          #|{"stub":"create-user","mock":"users","time":"<time>","seed":<seed>,"responseIndex":null,"variables":{},"dataWrites":[],"response":{"status":201,"headers":[{"name":"Location","value":"/users/7"},{"name":"Set-Cookie","value":"a=1"},{"name":"Set-Cookie","value":"b=2"},{"name":"Content-Type","value":"application/json"}],"body":{"encoding":"utf-8","data":"{\"id\":7}","size":8,"truncated":false},"events":null},"templateError":null,"failed":[{"condition":"query:dry","expected":"yes","actual":["no"]},{"condition":"header:x-api-key","expected":"secret","actual":[]},{"condition":"body","expected":{"json":{"name":"Zoë"}},"actual":[""]}],"warnings":[]}
        ),
      )
    })
  })
}

///|
async test "an unknown Stub ID gets a clear error: smock render exits with status 1, the Admin render operation answers 404 unknown_stub" {
  with_definitions(render_definitions, dir => {
    let sample = "\{dir}/samples/user.json"
    let cli = render(["--dir", dir, "no-such-stub", "--request", sample])
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let admin = [
        smock.render("no-such-stub", sample~),
        smock.render("users", sample~),
        smock.render("get user/1", sample~),
      ]
      // An ID whose escapes are not UTF-8 names no Stub: the parameter does
      // not have the shape the operation takes, which is invalid_request
      // (openapi/admin.json, ErrorCode and renderStub's 400). No document
      // gives the message's words, so they are not checked.
      let not_utf8 = smock.admin(
        "POST",
        "/v1/stubs/%FF/render",
        body=@fs.read_file(sample).text(),
      )
      guard not_utf8.json() is { "error": String(code), .. } else {
        fail("no error code in \{not_utf8.body}")
      }
      inspect(
        cli +
        "---\n" +
        admin.map(r => "\{r.status} \{r.body}").join("\n") +
        "\nthe ID %FF: \{not_utf8.status} \{code}",
        content=(
          #|status 1
          #|stderr:
          #|smock render: no Stub from the Definition files has the ID "no-such-stub"
          #|---
          #|404 {"error":"unknown_stub","message":"no Stub from the Definition files has the ID \"no-such-stub\"","warnings":[]}
          #|404 {"error":"unknown_stub","message":"no Stub from the Definition files has the ID \"users\"","warnings":[]}
          #|404 {"error":"unknown_stub","message":"no Stub from the Definition files has the ID \"get user/1\"","warnings":[]}
          #|the ID %FF: 400 invalid_request
        ),
      )
    })
  })
}

///|
async test "an invalid definitions directory gives the messages smock check gives, and smock render exits with status 1" {
  with_definitions(
    [
      ..render_definitions,
      (
        "30-broken.json",
        (
          #|{ "mocks": [{ "name": "users" }],
          #|  "stubs": [{ "id": "x", "mock": "orders", "response": { "status": 99 } }] }
        ),
      ),
    ],
    dir => {
      let (check_status, check_stdout, _) = smock_output(["check", dir])
      let (status, stdout, stderr) = render_output([
        "--dir",
        dir,
        "get-user",
        "--request",
        "\{dir}/samples/user.json",
      ])
      inspect(
        "check: status \{check_status}\n\{check_stdout}render: status \{status}, stdout \{stdout.escape()}\n\{stderr}",
        content=(
          #|check: status 1
          #|30-broken.json: /mocks/0/name: the Mock name "users" is already declared at 10-users.json: /mocks/0/name
          #|30-broken.json: /stubs/0/response/status: must be an integer from 200 to 599
          #|30-broken.json: /stubs/0/mock: no file declares the Mock "orders"
          #|render: status 1, stdout ""
          #|30-broken.json: /mocks/0/name: the Mock name "users" is already declared at 10-users.json: /mocks/0/name
          #|30-broken.json: /stubs/0/response/status: must be an integer from 200 to 599
          #|30-broken.json: /stubs/0/mock: no file declares the Mock "orders"
          #|
        ),
      )
    },
  )
}

///|
async test "a malformed sample request gets a clear error: smock render exits with status 1, the Admin render operation answers 400" {
  with_definitions(
    [
      ..render_definitions,
      ("samples/not-json.json", "{ \"path\": "),
      ("samples/array.json", "[\"GET\", \"/users/1\"]"),
      ("samples/bad-path.json", "{ \"path\": \"users/1\" }"),
      ("samples/bad-header.json", "{ \"headers\": { \"X-A\": 1 } }"),
      ("samples/unknown-field.json", "{ \"url\": \"/users/1\" }"),
    ],
    dir => {
      let samples = [
        "not-json", "array", "bad-path", "bad-header", "unknown-field", "missing",
      ]
      let out = []
      for sample in samples {
        out.push(
          render([
            "--dir",
            dir,
            "get-user",
            "--request",
            "\{dir}/samples/\{sample}.json",
          ]).replace_all(old=dir, new="<dir>"),
        )
      }
      let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
        for sample in samples[:samples.length() - 1] {
          let response = smock.render(
            "get-user",
            sample="\{dir}/samples/\{sample}.json",
          )
          out.push("\{response.status} \{response.body}\n")
        }
        let empty = smock.render("get-user")
        out.push("\{empty.status} \{empty.body}\n")
      })
      inspect(
        out.join(""),
        content=(
          #|status 1
          #|stderr:
          #|smock render: the sample request <dir>/samples/not-json.json is not valid JSON: Unexpected end of file
          #|status 1
          #|stderr:
          #|smock render: the sample request <dir>/samples/array.json is not valid: must be a JSON object
          #|status 1
          #|stderr:
          #|smock render: the sample request <dir>/samples/bad-path.json is not valid: /path: must be a string that starts with /
          #|status 1
          #|stderr:
          #|smock render: the sample request <dir>/samples/bad-header.json is not valid: /headers/X-A: must be a string or an array of strings
          #|status 1
          #|stderr:
          #|smock render: the sample request <dir>/samples/unknown-field.json is not valid: /url: is not a known field
          #|status 1
          #|stderr:
          #|smock render: cannot read the sample request <dir>/samples/missing.json: no such file
          #|400 {"error":"malformed_json","message":"the body is not valid JSON: Unexpected end of file","warnings":[]}
          #|400 {"error":"invalid_request","message":"the sample request is not valid: must be a JSON object","warnings":[]}
          #|400 {"error":"invalid_request","message":"the sample request is not valid: /path: must be a string that starts with /","warnings":[]}
          #|400 {"error":"invalid_request","message":"the sample request is not valid: /headers/X-A: must be a string or an array of strings","warnings":[]}
          #|400 {"error":"invalid_request","message":"the sample request is not valid: /url: is not a known field","warnings":[]}
          #|400 {"error":"invalid_request","message":"the body must be a sample request: a JSON object","warnings":[]}
          #|
        ),
      )
    },
  )
}

///|
async test "the time and the seed can be given to smock render and to the Admin render operation; invalid values are rejected" {
  with_definitions(render_definitions, dir => {
    let sample = "\{dir}/samples/user.json"
    let base = ["--dir", dir, "get-user", "--request", sample]
    let (_, plain, _) = render_output(base)
    let out = []
    for
      args in [
        ["--time", "2026-10-12T14:30:05Z", "--seed", "42"],
        ["--time", "2026-10-12t16:30:05.123456+02:00"],
        ["--time", "2024-02-29T23:59:60-00:30", "--seed", "9007199254740991"],
        ["--seed", "0"],
      ] {
      let (status, stdout, stderr) = render_output([..base, ..args])
      let json = @json.parse(stdout)
      // A static response depends on neither the time nor the seed, but
      // the rendering shows those it used.
      let same = rendered(json) == rendered(@json.parse(plain))
      let shown = time_and_seed(
        json,
        time_given=args.contains("--time"),
        seed_given=args.contains("--seed"),
      )
      out.push(
        "\{args.join(" ")}: status \{status}, same: \{same}, \{shown}\{stderr}",
      )
    }
    for
      args in [
        ["--request", sample, "--time", "2026-10-12 14:30:05"],
        ["--request", sample, "--time", "2026-10-12T14:30:05"],
        ["--request", sample, "--time", "2026-02-29T00:00:00Z"],
        ["--request", sample, "--time", "2026-10-12T24:00:00Z"],
        ["--request", sample, "--time", "yesterday"],
        ["--request", sample, "--seed", "9007199254740992"],
        ["--request", sample, "--seed=-1"],
        ["--request", ""],
      ] {
      out.push(
        render(["--dir", dir, "get-user", ..args])
        .trim_end(chars="\n")
        .to_owned(),
      )
    }
    // The Admin render operation's `time` refuses a date-time whose instant
    // falls outside the years 0 to 9999 once its offset is taken off, with
    // the words that a text that is no RFC 3339 date-time gets: the
    // maintainer decided the refusal and confirmed the words on 2026-12-02
    // (#466), and docs/admin-api.md, Rendering a Stub, says so. The first and
    // the last instants inside, 0000-01-01T00:00:00.000Z and
    // 9999-12-31T23:59:59.999Z, render and show their time; outside them,
    // a minute before the first and 59.001 seconds after the last (GNU
    // date's -001-12-31T23:59:00Z and 10000-01-01T00:00:59Z), are refused.
    // So is a `time` without a value: the empty text is no date-time, the
    // format that openapi/admin.json gives renderStub's `time`.
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      for
        query in [
          "?time=2026-10-12T14:30:05Z&seed=42", "?time=2026-10-12T16%3A30%3A05%2B02%3A00",
          "?seed=7&other=ignored", "?time=yesterday", "?time", "?time=2026-10-12T14:30:05",
          "?seed=1.5", "?seed=9007199254740992", "?seed=1&seed=2", "?time=%ZZ", "?time=0000-01-01T00:00:00Z",
          "?time=9999-12-31T23:59:59.999Z", "?time=0000-01-01T00:00:00%2B00:01",
          "?time=9999-12-31T23:59:59-00:01",
        ] {
        let response = smock.render("get-user", sample~, query~)
        if response.status == 200 {
          let json = response.json()
          let shown = time_and_seed(
            json,
            time_given=query.contains("time="),
            seed_given=query.contains("seed="),
          )
          out.push("\{query}: 200 \{rendered(json)}, \{shown}")
        } else {
          out.push("\{query}: \{response.status} \{response.body}")
        }
      }
    })
    inspect(
      out.join("\n"),
      content=(
        #|--time 2026-10-12T14:30:05Z --seed 42: status 0, same: true, time 2026-10-12T14:30:05.000Z, seed 42
        #|--time 2026-10-12t16:30:05.123456+02:00: status 0, same: true, time 2026-10-12T14:30:05.123Z, seed <seed>
        #|--time 2024-02-29T23:59:60-00:30 --seed 9007199254740991: status 0, same: true, time 2024-03-01T00:30:00.000Z, seed 9007199254740991
        #|--seed 0: status 0, same: true, time <time>, seed 0
        #|status 2
        #|stderr:
        #|smock render: invalid value "2026-10-12 14:30:05" for --time: must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z
        #|status 2
        #|stderr:
        #|smock render: invalid value "2026-10-12T14:30:05" for --time: must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z
        #|status 2
        #|stderr:
        #|smock render: invalid value "2026-02-29T00:00:00Z" for --time: must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z
        #|status 2
        #|stderr:
        #|smock render: invalid value "2026-10-12T24:00:00Z" for --time: must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z
        #|status 2
        #|stderr:
        #|smock render: invalid value "yesterday" for --time: must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z
        #|status 2
        #|stderr:
        #|smock render: invalid value "9007199254740992" for --seed: must be an integer from 0 to 9007199254740991
        #|status 2
        #|stderr:
        #|smock render: invalid value "-1" for --seed: must be an integer from 0 to 9007199254740991
        #|status 2
        #|stderr:
        #|smock render: invalid value "" for --request: must not be empty
        #|?time=2026-10-12T14:30:05Z&seed=42: 200 {"stub":"get-user","mock":"users","response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"},{"name":"Accept-Ranges","value":"bytes"}],"body":{"encoding":"utf-8","data":"{\"id\":1,\"name\":\"Alice\"}\n","size":24,"truncated":false},"events":null},"failed":[]}, time 2026-10-12T14:30:05.000Z, seed 42
        #|?time=2026-10-12T16%3A30%3A05%2B02%3A00: 200 {"stub":"get-user","mock":"users","response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"},{"name":"Accept-Ranges","value":"bytes"}],"body":{"encoding":"utf-8","data":"{\"id\":1,\"name\":\"Alice\"}\n","size":24,"truncated":false},"events":null},"failed":[]}, time 2026-10-12T14:30:05.000Z, seed <seed>
        #|?seed=7&other=ignored: 200 {"stub":"get-user","mock":"users","response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"},{"name":"Accept-Ranges","value":"bytes"}],"body":{"encoding":"utf-8","data":"{\"id\":1,\"name\":\"Alice\"}\n","size":24,"truncated":false},"events":null},"failed":[]}, time <time>, seed 7
        #|?time=yesterday: 400 {"error":"invalid_request","message":"the time query parameter must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z","warnings":[]}
        #|?time: 400 {"error":"invalid_request","message":"the time query parameter must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z","warnings":[]}
        #|?time=2026-10-12T14:30:05: 400 {"error":"invalid_request","message":"the time query parameter must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z","warnings":[]}
        #|?seed=1.5: 400 {"error":"invalid_request","message":"the seed query parameter must be an integer from 0 to 9007199254740991","warnings":[]}
        #|?seed=9007199254740992: 400 {"error":"invalid_request","message":"the seed query parameter must be an integer from 0 to 9007199254740991","warnings":[]}
        #|?seed=1&seed=2: 400 {"error":"invalid_request","message":"the seed query parameter is given more than once","warnings":[]}
        #|?time=%ZZ: 400 {"error":"invalid_request","message":"the time query parameter is not valid percent-encoded UTF-8","warnings":[]}
        #|?time=0000-01-01T00:00:00Z: 200 {"stub":"get-user","mock":"users","response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"},{"name":"Accept-Ranges","value":"bytes"}],"body":{"encoding":"utf-8","data":"{\"id\":1,\"name\":\"Alice\"}\n","size":24,"truncated":false},"events":null},"failed":[]}, time 0000-01-01T00:00:00.000Z, seed <seed>
        #|?time=9999-12-31T23:59:59.999Z: 200 {"stub":"get-user","mock":"users","response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"},{"name":"Accept-Ranges","value":"bytes"}],"body":{"encoding":"utf-8","data":"{\"id\":1,\"name\":\"Alice\"}\n","size":24,"truncated":false},"events":null},"failed":[]}, time 9999-12-31T23:59:59.999Z, seed <seed>
        #|?time=0000-01-01T00:00:00%2B00:01: 400 {"error":"invalid_request","message":"the time query parameter must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z","warnings":[]}
        #|?time=9999-12-31T23:59:59-00:01: 400 {"error":"invalid_request","message":"the time query parameter must be an RFC 3339 date-time, such as 2026-10-12T14:30:05Z","warnings":[]}
      ),
    )
  })
}

///|
/// A Stub `hundred` of the Mock `market` with 100 responses, the most that
/// `responses` holds (docs/definition-files/responses.md), each a JSON body
/// that names its index, and a seed of its own.
fn hundred_responses() -> String {
  let responses = []
  for i in 0..<100 {
    responses.push("{ \"status\": 200, \"json\": { \"response\": \{i} } }")
  }
  (
    $|{ "stubs": [
    $|    { "id": "hundred", "mock": "market", "request": { "path": "/hundred" },
    $|      "responses": [\{responses.join(", ")}],
    $|      "fault": { "seed": 5 } } ] }
  )
}

///|
/// A Mock `market` with a Stub of two weighted responses, a Stub with
/// `response`, and a Stub of 100 responses (`hundred_responses`), each with
/// its own seed, so that every rendering of them is the same.
let weighted_definitions : Array[(String, String)] = [
  (
    "prices.json",
    (
      #|{ "mocks": [{ "name": "market" }],
      #|  "stubs": [
      #|    { "id": "get-prices", "mock": "market", "request": { "path": "/prices" },
      #|      "responses": [
      #|        { "weight": 9, "status": 200, "json": { "price": 101 } },
      #|        { "weight": 1, "status": 503, "headers": { "Retry-After": "5" },
      #|          "template": true, "json": { "error": "unavailable", "id": "${fake.uuid()}" } } ],
      #|      "fault": { "seed": 7 } },
      #|    { "id": "plain", "mock": "market", "request": { "path": "/plain" },
      #|      "response": { "status": 204 }, "fault": { "seed": 3 } } ] }
    ),
  ),
  ("hundred.json", hundred_responses()),
  ("samples/get.json", "{ \"path\": \"/prices\" }"),
]

///|
/// The seed, the response index and the response of a rendering, as one
/// line of JSON.
fn picked(json : Json) -> String {
  guard json is Object(members) else { return "not an object" }
  let out : Map[String, Json] = Map([])
  for key in ["seed", "responseIndex", "response"] {
    out[key] = members.get(key).unwrap_or(Json::string("absent"))
  }
  Json::object(out).stringify()
}

///|
async test "smock render --response and the Admin render operation's response parameter render the same given response, the one at index 99 of a Stub with 100 too, and refuse an index the Stub does not have" {
  with_definitions(weighted_definitions, dir => {
    let sample = "\{dir}/samples/get.json"
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let out = []
      for
        case in [
          ("get-prices", None),
          ("get-prices", Some("0")),
          ("get-prices", Some("1")),
          ("plain", None),
          ("plain", Some("0")),
          // 99, the largest index (docs/definition-files/templates.md,
          // Rendering a template), of a Stub that has it.
          ("hundred", Some("99")),
        ] {
        let (id, index) = case
        let (args, query) = match index {
          Some(index) => (["--response=\{index}"], "?response=\{index}")
          None => ([], "")
        }
        let (status, stdout, stderr) = render_output(
          ["--dir", dir, id, "--request", sample, ..args],
        )
        let response = smock.render(id, sample~, query~)
        let from_cli = picked(@json.parse(stdout))
        let from_admin = picked(response.json())
        out.push(
          "\{[id, ..args].join(" ")}: render \{status}, admin \{response.status}, same: \{from_cli == from_admin}\{stderr}",
        )
        out.push("  \{from_cli}")
      }
      for
        case in [
          ("get-prices", "2"),
          ("plain", "1"),
          ("get-prices", "100"),
          ("get-prices", "-1"),
          ("get-prices", "x"),
        ] {
        let (id, index) = case
        out.push(
          render(["--dir", dir, id, "--request", sample, "--response=\{index}"])
          .trim_end(chars="\n")
          .to_owned(),
        )
        let response = smock.render(id, sample~, query="?response=\{index}")
        out.push("admin: \{response.status} \{response.body}")
      }
      // A query can also give the parameter twice, or in escapes that are
      // not percent-encoding. Neither has the shape the operation takes,
      // which is invalid_request (openapi/admin.json, ErrorCode and
      // renderStub's 400), with the words that `seed` and `time` get.
      for query in ["?response=0&response=1", "?response=%ZZ"] {
        let response = smock.render("get-prices", sample~, query~)
        out.push("admin \{query}: \{response.status} \{response.body}")
      }
      inspect(
        out.join("\n"),
        content=(
          #|get-prices: render 0, admin 200, same: true
          #|  {"seed":7,"responseIndex":1,"response":{"status":503,"headers":[{"name":"Retry-After","value":"5"},{"name":"Content-Type","value":"application/json"}],"body":{"encoding":"utf-8","data":"{\"error\":\"unavailable\",\"id\":\"491faadb-213a-4ae9-b52a-e618828349a6\"}","size":67,"truncated":false},"events":null}}
          #|get-prices --response=0: render 0, admin 200, same: true
          #|  {"seed":7,"responseIndex":0,"response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"}],"body":{"encoding":"utf-8","data":"{\"price\":101}","size":13,"truncated":false},"events":null}}
          #|get-prices --response=1: render 0, admin 200, same: true
          #|  {"seed":7,"responseIndex":1,"response":{"status":503,"headers":[{"name":"Retry-After","value":"5"},{"name":"Content-Type","value":"application/json"}],"body":{"encoding":"utf-8","data":"{\"error\":\"unavailable\",\"id\":\"491faadb-213a-4ae9-b52a-e618828349a6\"}","size":67,"truncated":false},"events":null}}
          #|plain: render 0, admin 200, same: true
          #|  {"seed":3,"responseIndex":null,"response":{"status":204,"headers":[],"body":{"encoding":"utf-8","data":"","size":0,"truncated":false},"events":null}}
          #|plain --response=0: render 0, admin 200, same: true
          #|  {"seed":3,"responseIndex":null,"response":{"status":204,"headers":[],"body":{"encoding":"utf-8","data":"","size":0,"truncated":false},"events":null}}
          #|hundred --response=99: render 0, admin 200, same: true
          #|  {"seed":5,"responseIndex":99,"response":{"status":200,"headers":[{"name":"Content-Type","value":"application/json"}],"body":{"encoding":"utf-8","data":"{\"response\":99}","size":15,"truncated":false},"events":null}}
          #|status 1
          #|stderr:
          #|smock render: the Stub "get-prices" has no response 2: its responses run from 0 to 1
          #|admin: 400 {"error":"invalid_request","message":"the Stub \"get-prices\" has no response 2: its responses run from 0 to 1","warnings":[]}
          #|status 1
          #|stderr:
          #|smock render: the Stub "plain" has no response 1: it has one response, whose index is 0
          #|admin: 400 {"error":"invalid_request","message":"the Stub \"plain\" has no response 1: it has one response, whose index is 0","warnings":[]}
          #|status 2
          #|stderr:
          #|smock render: invalid value "100" for --response: must be an integer from 0 to 99
          #|admin: 400 {"error":"invalid_request","message":"the response query parameter must be an integer from 0 to 99","warnings":[]}
          #|status 2
          #|stderr:
          #|smock render: invalid value "-1" for --response: must be an integer from 0 to 99
          #|admin: 400 {"error":"invalid_request","message":"the response query parameter must be an integer from 0 to 99","warnings":[]}
          #|status 2
          #|stderr:
          #|smock render: invalid value "x" for --response: must be an integer from 0 to 99
          #|admin: 400 {"error":"invalid_request","message":"the response query parameter must be an integer from 0 to 99","warnings":[]}
          #|admin ?response=0&response=1: 400 {"error":"invalid_request","message":"the response query parameter is given more than once","warnings":[]}
          #|admin ?response=%ZZ: 400 {"error":"invalid_request","message":"the response query parameter is not valid percent-encoded UTF-8","warnings":[]}
        ),
      )
    })
  })
}

///|
/// The Mock `shop` with the keyed Data bucket `orders`, from
/// `files/orders.json`, and the pay-order Stub, which pays the order of its
/// path, with two sample requests whose data is wrong.
let pay_order_definitions : Array[(String, String)] = [
  (
    "shop.yaml",
    (
      #|mocks:
      #|  - name: shop
      #|data:
      #|  - { mock: shop, name: orders, key: id, jsonFile: orders.json }
      #|stubs:
      #|  - id: pay-order
      #|    mock: shop
      #|    request: { method: POST, path: { pattern: "/api/v1/orders/[^/]+/pay" } }
      #|    dataWrites:
      #|      - { op: merge, bucket: orders, key: "${path[3]}", value: { status: paid, paidAt: "${now()}" } }
      #|    response:
      #|      status: 200
      #|      template: true
      #|      json: "${find(data.orders, 'id', path[3])}"
    ),
  ),
  (
    "files/orders.json",
    (
      #|[{ "id": 1001, "status": "paid" }, { "id": 1002, "status": "pending" },
      #| { "id": 1003, "status": "pending" }]
    ),
  ),
  (
    "samples/unknown.json", "{ \"method\": \"POST\", \"path\": \"/api/v1/orders/1002/pay\", \"data\": { \"order\": [] } }",
  ),
  (
    "samples/broken.json",
    (
      #|{ "method": "POST", "path": "/api/v1/orders/1002/pay",
      #|  "data": { "orders": [{ "id": 1002 }, { "id": "1002" }] } }
    ),
  ),
]

///|
async test "sample data that names a bucket the Mock does not declare, or breaks a keyed bucket's rules, makes smock render fail, and the Admin render operation answer 400 invalid_data" {
  with_definitions(pay_order_definitions, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let out = []
      for sample in ["unknown", "broken"] {
        let file = "\{dir}/samples/\{sample}.json"
        out.push(
          render(["--dir", dir, "pay-order", "--request", file])
          .trim_end(chars="\n")
          .to_owned(),
        )
        let response = smock.render("pay-order", sample=file)
        out.push("admin: \{response.status} \{response.body}")
      }
      inspect(
        out.join("\n"),
        content=(
          #|status 1
          #|stderr:
          #|smock render: the sample request's data names the Data bucket "order", which the Mock "shop" does not declare
          #|admin: 400 {"error":"invalid_data","message":"the sample request's data names the Data bucket \"order\", which the Mock \"shop\" does not declare","warnings":[]}
          #|status 1
          #|stderr:
          #|smock render: the sample request's data breaks the rules of the Data bucket "orders", keyed by "id": /data/orders/1/id has the key text "1002", as item 0 does
          #|admin: 400 {"error":"invalid_data","message":"the sample request's data breaks the rules of the Data bucket \"orders\", keyed by \"id\": /data/orders/1/id has the key text \"1002\", as item 0 does","warnings":[]}
        ),
      )
    })
  })
}
