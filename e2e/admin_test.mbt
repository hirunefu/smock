// Seam 2 tests of the Admin API foundation: authentication, the replica
// header and warning, the error shape and status. Every response is checked
// against the OpenAPI document (contract_test.mbt).

///|
/// Two Mocks with Hosts; `users` is the Default Mock.
let status_mocks : String =
  #|mocks:
  #|  - name: users
  #|    hosts: [users.example.com, "Users.Example.com:8080"]
  #|    default: true
  #|  - name: orders
  #|    hosts: [orders.example.com]

///|
async test "status shows the build smock --version prints, and the Mocks with their Hosts and the Default Mock" {
  let (_, version_line) = smock_stdout(["--version"])
  with_definitions([("mocks.yaml", status_mocks)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let response = smock.admin("GET", "/v1/status")
      guard response.json() is Object(status) &&
        status.get("version") is Some(String(version)) &&
        status.get("commit") is Some(String(commit)) &&
        status.get("toolchain") is Some(String(toolchain)) else {
        fail("no build in \{response.body}")
      }
      inspect(
        "smock \{version} (commit \{commit}, \{toolchain})" ==
        version_line.trim().to_owned(),
        content="true",
      )
      json_inspect(status.get("mocks").unwrap_or(Json::null()), content=[
        {
          "name": "users",
          "hosts": ["users.example.com", "Users.Example.com:8080"],
          "default": true,
        },
        { "name": "orders", "hosts": ["orders.example.com"], "default": false },
      ])
      json_inspect(status.get("warnings").unwrap_or(Json::null()), content=[])
    })
  })
}

///|
async test "without Definition files, status shows the one empty Default Mock" {
  let _ = with_smock(["--port", "0"], smock => {
    let response = smock.admin("GET", "/v1/status")
    guard response.json() is Object(status) else { fail(response.body) }
    json_inspect(status.get("mocks").unwrap_or(Json::null()), content=[
      { "name": "default", "hosts": [], "default": true },
    ])
  })
}

///|
/// A response as its status, the headers a test cares about and its body,
/// one per line.
fn summary(response : AdminResponse) -> String {
  let out = StringBuilder()
  out.write_string("\{response.status}")
  for name in ["WWW-Authenticate", "Allow"] {
    if response.header(name) is Some(value) {
      out.write_string("\n\{name}: \{value}")
    }
  }
  out.write_string("\n\{response.body}")
  out.to_string()
}

///|
async test "a missing or wrong bearer token gets 401 with WWW-Authenticate: Bearer; the right one gets through" {
  let _ = with_smock(["--port", "0"], smock => {
    let calls = [
      ("no token", smock.admin("GET", "/v1/status", token=None)),
      ("a wrong token", smock.admin("GET", "/v1/status", token=Some("wrong"))),
      (
        "a prefix of the token",
        smock.admin("GET", "/v1/status", token=Some(test_token[:4].to_owned())),
      ),
      (
        "the token with a character more",
        smock.admin("GET", "/v1/status", token=Some(test_token + "x")),
      ),
      (
        "the token in Basic credentials",
        smock.admin("GET", "/v1/status", token=None, headers=[
          ("Authorization", "Basic \{test_token}"),
        ]),
      ),
    ]
    let out = []
    for call in calls {
      let (name, response) = call
      out.push("\{name}: \{summary(response)}")
    }
    let right = smock.admin("GET", "/v1/status")
    out.push("the right token: \{right.status}")
    inspect(
      out.join("\n"),
      content=(
        #|no token: 401
        #|WWW-Authenticate: Bearer
        #|{"error":"unauthorized","message":"the Admin API needs Authorization: Bearer <token>","warnings":[]}
        #|a wrong token: 401
        #|WWW-Authenticate: Bearer
        #|{"error":"unauthorized","message":"the bearer token is wrong","warnings":[]}
        #|a prefix of the token: 401
        #|WWW-Authenticate: Bearer
        #|{"error":"unauthorized","message":"the bearer token is wrong","warnings":[]}
        #|the token with a character more: 401
        #|WWW-Authenticate: Bearer
        #|{"error":"unauthorized","message":"the bearer token is wrong","warnings":[]}
        #|the token in Basic credentials: 401
        #|WWW-Authenticate: Bearer
        #|{"error":"unauthorized","message":"the Admin API needs Authorization: Bearer <token>","warnings":[]}
        #|the right token: 200
      ),
    )
  })
}

///|
async test "with --admin-auth off, no operation needs a token, and the startup entry says authentication is off" {
  let out = []
  let stopped = with_smock(
    ["--port", "0", "--admin-auth", "off"],
    env={ "SMOCK_ADMIN_TOKEN": "" },
    smock => {
      for call in [("no token", None), ("any token", Some("anything"))] {
        let (name, token) = call
        let response = smock.admin("GET", "/v1/status", token~)
        out.push("\{name}: \{response.status}")
      }
    },
  )
  out.push(log_entries([stopped.logs[0]]))
  inspect(
    out.join("\n"),
    content=(
      #|no token: 200
      #|any token: 200
      #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"off"}
    ),
  )
}

///|
async test "authentication is on by default, and the startup entry says so" {
  let stopped = with_smock(["--port", "0"], smock => {
    inspect(smock.admin("GET", "/v1/status", token=None).status, content="401")
  })
  inspect(
    log_entries([stopped.logs[0]]),
    content=(
      #|{"level":"info","msg":"smock starting","version":"*","commit":"*","toolchain":"*","adminAuth":"on"}
    ),
  )
}

///|
async test "with authentication on, smock refuses to start without exactly one token, logs why and exits with status 1" {
  with_definitions([("empty-token", " \n"), ("token", "from-file\n")], dir => {
    let runs = [
      ("no token", [], { "SMOCK_ADMIN_TOKEN": "" }),
      ("a blank SMOCK_ADMIN_TOKEN", [], { "SMOCK_ADMIN_TOKEN": " \t" }),
      (
        "an empty token file",
        ["--admin-token-file", "\{dir}/empty-token"],
        { "SMOCK_ADMIN_TOKEN": "" },
      ),
      (
        "a missing token file",
        ["--admin-token-file", "\{dir}/missing"],
        { "SMOCK_ADMIN_TOKEN": "" },
      ),
      (
        "a token file and SMOCK_ADMIN_TOKEN",
        ["--admin-token-file", "\{dir}/token"],
        { "SMOCK_ADMIN_TOKEN": "from-variable" },
      ),
    ]
    let out = []
    for run in runs {
      let (name, args, env) = run
      let stopped = run_smock(["serve", "--port", "0", ..args], env~)
      out.push(
        "\{name}: status \{stopped.status}\n" +
        log_entries(stopped.logs[1:].to_owned()).replace_all(
          old=dir,
          new="<dir>",
        ),
      )
    }
    inspect(
      out.join("\n"),
      content=(
        #|no token: status 1
        #|{"level":"error","msg":"no Admin API token","error":"Admin API authentication is on, but no token is set: set --admin-token-file (SMOCK_ADMIN_TOKEN_FILE) or SMOCK_ADMIN_TOKEN, or turn authentication off with --admin-auth off"}
        #|a blank SMOCK_ADMIN_TOKEN: status 1
        #|{"level":"error","msg":"no Admin API token","error":"Admin API authentication is on, but no token is set: set --admin-token-file (SMOCK_ADMIN_TOKEN_FILE) or SMOCK_ADMIN_TOKEN, or turn authentication off with --admin-auth off"}
        #|an empty token file: status 1
        #|{"level":"error","msg":"no Admin API token","error":"the token file \"<dir>/empty-token\" is empty"}
        #|a missing token file: status 1
        #|{"level":"error","msg":"no Admin API token","error":"cannot read the token file \"<dir>/missing\": no such file"}
        #|a token file and SMOCK_ADMIN_TOKEN: status 1
        #|{"level":"error","msg":"no Admin API token","error":"both --admin-token-file (SMOCK_ADMIN_TOKEN_FILE) and SMOCK_ADMIN_TOKEN are set; set only one"}
      ),
    )
    // docs/admin-api.md, Authentication: "So is a token file that smock
    // cannot read, or that is not UTF-8." The entry names the file; no
    // document gives the words of the reason after it, which may be the
    // system's, so only that there is one is checked.
    let refusal = async fn(file : String) {
      let path = "\{dir}/\{file}"
      let stopped = run_smock(
        ["serve", "--port", "0", "--admin-token-file", path],
        env={ "SMOCK_ADMIN_TOKEN": "" },
      )
      let start = "cannot read the token file \{path.escape()}: "
      let out = ["\{file}: status \{stopped.status}"]
      for line in stopped.logs[1:] {
        guard @json.parse(line)
          is { "msg": String(msg), "error": String(error), .. } else {
          fail("not an entry with an error: \{line}")
        }
        let named = error.has_prefix(start) && error.length() > start.length()
        out.push("\{msg}, with the file and a reason: \{named}")
      }
      out.join("\n")
    }
    // é in Latin-1; then a path that goes through a file.
    write_bytes(dir, "latin-1", b"caf\xe9\n")
    inspect(
      "\{refusal("latin-1")}\n\{refusal("token/file")}",
      content=(
        #|latin-1: status 1
        #|no Admin API token, with the file and a reason: true
        #|token/file: status 1
        #|no Admin API token, with the file and a reason: true
      ),
    )
    write(dir, "closed", "from-file\n")
    @fs.chmod("\{dir}/closed", 0o000)
    if still_readable("\{dir}/closed") {
      println(
        "skipped \"a token file it may not read\" (e2e/admin_test.mbt): it takes a file's permissions away, but this user, such as root, still reads the file",
      )
      return
    }
    inspect(
      refusal("closed"),
      content=(
        #|closed: status 1
        #|no Admin API token, with the file and a reason: true
      ),
    )
  })
}

///|
async test "the token can come from a file, without the whitespace around it" {
  with_definitions([("token", "  from-file\n")], dir => {
    let _ = with_smock(
      ["--port", "0", "--admin-token-file", "\{dir}/token"],
      env={ "SMOCK_ADMIN_TOKEN": "" },
      smock => {
        let out = []
        for token in ["from-file", test_token] {
          let response = smock.admin("GET", "/v1/status", token=Some(token))
          out.push("\{token}: \{response.status}")
        }
        inspect(
          out.join("\n"),
          content=(
            #|from-file: 200
            #|e2e-admin-token: 401
          ),
        )
      },
    )
  })
}

///|
/// Requests that get a response of each kind: a success, the errors of
/// authentication, routing and the request body, and an error from the
/// HTTP/1.1 codec, which closes the connection.
async fn each_kind(smock : Smock) -> Array[(String, String, AdminResponse)] {
  [
    ("GET", "/v1/status", smock.admin("GET", "/v1/status")),
    ("GET", "/v1/status", smock.admin("GET", "/v1/status", token=None)),
    ("GET", "/v1/nowhere", smock.admin("GET", "/v1/nowhere")),
    ("DELETE", "/v1/status", smock.admin("DELETE", "/v1/status")),
    ("POST", "/v1/reset", smock.admin("POST", "/v1/reset", body="{\"scope\":")),
    (
      "GET",
      "/v1/status",
      smock.admin("GET", "/v1/status", headers=[("X-Big", "x".repeat(17000))]),
    ),
  ]
}

///|
async test "every Admin API response, errors included, names the replica that handled it: the host name" {
  let (_, uname) = @process.collect_stdout("uname", ["-n"])
  let host = uname.text().trim().to_owned()
  let _ = with_smock(["--port", "0"], smock => {
    let out = []
    for call in each_kind(smock) {
      let (meth, path, response) = call
      let replica = response.header("Smock-Replica")
      out.push("\{meth} \{path} \{response.status}: \{replica == Some(host)}")
    }
    inspect(
      out.join("\n"),
      content=(
        #|GET /v1/status 200: true
        #|GET /v1/status 401: true
        #|GET /v1/nowhere 404: true
        #|DELETE /v1/status 405: true
        #|POST /v1/reset 400: true
        #|GET /v1/status 431: true
      ),
    )
  })
}

///|
/// Sends one request to the Admin API as exact bytes, `head`, with the
/// empty line that ends it, then `body`, and reads the whole response. As
/// `Smock::admin` does, it fails the test unless the response conforms to
/// the OpenAPI document as the answer to `meth path`.
async fn Smock::admin_bytes(
  self : Smock,
  meth : String,
  path : String,
  head~ : String,
  body~ : Bytes = b"",
) -> AdminResponse {
  let conn = PlainConn(
    @socket.Tcp::connect(@socket.Addr::parse("127.0.0.1:\{self.admin_port}")),
  )
  defer conn.close()
  conn.write(@utf8.encode(head))
  if body.length() > 0 {
    conn.write(body)
  }
  let response = read_admin_response(conn)
  conforms(meth, path, response)
  response
}

///|
async test "errors take the form {error, message, warnings}: a missing token, an unknown operation or method, malformed JSON, a request over a limit" {
  let _ = with_smock(["--port", "0"], smock => {
    let out = []
    for call in each_kind(smock)[1:] {
      let (meth, path, response) = call
      out.push("\{meth} \{path}: \{summary(response)}")
    }
    // JSON text is UTF-8 (RFC 8259, section 8.1), so a body that would be
    // valid JSON but for one byte that is not UTF-8, é in Latin-1, is
    // malformed JSON (openapi/admin.json, ErrorCode). The reason is the one
    // #291 gives: "it is not UTF-8".
    let body = b"{\"scope\":\"\xe9\"}"
    let not_utf8 = smock.admin_bytes(
      "POST",
      "/v1/reset",
      head="POST /v1/reset HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer \{test_token}\r\nContent-Length: \{body.length()}\r\n\r\n",
      body~,
    )
    out.push("POST /v1/reset, a body that is not UTF-8: \{summary(not_utf8)}")
    // Whitespace between a field name and its colon gets 400 (RFC 9112,
    // section 5.1): the request is malformed, bad_request
    // (openapi/admin.json, ErrorCode), with the message #291 gives.
    let not_http = smock.admin_bytes(
      "GET",
      "/v1/status",
      head="GET /v1/status HTTP/1.1\r\nHost : localhost\r\nAuthorization: Bearer \{test_token}\r\n\r\n",
    )
    out.push("GET /v1/status, whitespace before a colon: \{summary(not_http)}")
    // smock takes no transfer coding but chunked, so gzip before it gets 501
    // (RFC 9112, section 6.1): not_implemented, whose message is what
    // openapi/admin.json, ErrorCode, says of it: "the request uses a
    // transfer coding other than chunked".
    let gzipped = smock.admin_bytes(
      "POST",
      "/v1/reset",
      head="POST /v1/reset HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer \{test_token}\r\nTransfer-Encoding: gzip, chunked\r\n\r\n",
    )
    out.push("POST /v1/reset, gzip as a transfer coding: \{summary(gzipped)}")
    inspect(
      out.join("\n"),
      content=(
        #|GET /v1/status: 401
        #|WWW-Authenticate: Bearer
        #|{"error":"unauthorized","message":"the Admin API needs Authorization: Bearer <token>","warnings":[]}
        #|GET /v1/nowhere: 404
        #|{"error":"not_found","message":"no Admin API operation at /v1/nowhere","warnings":[]}
        #|DELETE /v1/status: 405
        #|Allow: GET, HEAD
        #|{"error":"method_not_allowed","message":"/v1/status takes GET, HEAD, not DELETE","warnings":[]}
        #|POST /v1/reset: 400
        #|{"error":"malformed_json","message":"the body is not valid JSON: Unexpected end of file","warnings":[]}
        #|GET /v1/status: 431
        #|{"error":"header_fields_too_large","message":"the request head is over the header limits (--header-size-limit, --header-count-limit)","warnings":[]}
        #|POST /v1/reset, a body that is not UTF-8: 400
        #|{"error":"malformed_json","message":"the body is not valid JSON: it is not UTF-8","warnings":[]}
        #|GET /v1/status, whitespace before a colon: 400
        #|{"error":"bad_request","message":"the request is not valid HTTP/1.1","warnings":[]}
        #|POST /v1/reset, gzip as a transfer coding: 501
        #|{"error":"not_implemented","message":"the request uses a transfer coding other than chunked","warnings":[]}
      ),
    )
  })
}

///|
/// Sends `meth path` to the Admin API with the token and
/// `Connection: close`, and gives the answer as `Smock::admin_answer` does.
async fn Smock::admin_exchange(
  self : Smock,
  meth : String,
  path : String,
) -> (String, String) {
  self.admin_answer(
    raw_request(meth, path, host="localhost", headers=[
      ("Authorization", "Bearer \{test_token}"),
      ("Connection", "close"),
    ]),
  )
}

///|
/// Sends `request` to the Admin API, and gives all that smock sends until it
/// closes the connection: the head, with its Date masked, and what follows
/// the empty line that ends the head. It does not check the response against
/// the OpenAPI document, which describes no HEAD operation.
async fn Smock::admin_answer(
  self : Smock,
  request : String,
) -> (String, String) {
  let conn = PlainConn(
    @socket.Tcp::connect(@socket.Addr::parse("127.0.0.1:\{self.admin_port}")),
  )
  defer conn.close()
  conn.write(request)
  let response = read_to_end(conn)
  guard response.find("\n\n") is Some(end) else {
    fail("no head in \{response}")
  }
  (response[:end].to_owned(), response[end + 2:].to_owned())
}

///|
/// docs/admin-api.md, Responses and errors: "HEAD is answered wherever GET
/// is, with the header fields that GET gets, but no body." The Content-Length
/// is one of them: that of the body that GET gets (RFC 9110, sections 8.6
/// and 9.3.2).
async test "the Admin API answers HEAD where it answers GET, with the same header fields, Content-Length included, and no body" {
  let _ = with_smock(["--port", "0"], smock => {
    let out = []
    for path in ["/v1/status", "/livez"] {
      let (get, body) = smock.admin_exchange("GET", path)
      let (head, after) = smock.admin_exchange("HEAD", path)
      assert_eq(head, get)
      let length = "Content-Length: \{@utf8.encode(body).length()}"
      out.push(
        "\{path}: \{head.split("\n").nth(0).unwrap()}, the length of GET's body: \{head.split("\n").any(line => line == length)}, after the head: \{after.escape()}",
      )
    }
    inspect(
      out.join("\n"),
      content=(
        #|/v1/status: HTTP/1.1 200 OK, the length of GET's body: true, after the head: ""
        #|/livez: HTTP/1.1 200 OK, the length of GET's body: true, after the head: ""
      ),
    )
  })
}

///|
/// docs/admin-api.md, Responses and errors: "HEAD is answered wherever GET
/// is, with the header fields that GET gets, but no body. That holds for an
/// error too". The Content-Length is one of them: that of the body that GET
/// gets (RFC 9110, sections 8.6 and 9.3.2). The paths are all those of
/// openapi/admin.json without a GET, and each Allow has the methods that it
/// gives for the path (#562).
async test "the Admin API's 405 to a HEAD, on each path that takes no GET, has the header fields that a GET gets, Content-Length and Allow included, and no body" {
  let _ = with_smock(["--port", "0"], smock => {
    let paths = [
      "/v1/mocks/m/stubs/s", "/v1/mocks/m/scenarios/s", "/v1/mocks/m/variables/v",
      "/v1/reset", "/v1/journal/query", "/v1/journal/verify", "/v1/stubs/s/render",
    ]
    let out = []
    for path in paths {
      let (get, body) = smock.admin_exchange("GET", path)
      let (head, after) = smock.admin_exchange("HEAD", path)
      assert_eq(head, get)
      let lines = head.split("\n").map(line => line.to_owned()).collect()
      let length = "Content-Length: \{@utf8.encode(body).length()}"
      let allow = lines.filter(line => line.has_prefix("Allow: "))
      out.push(
        "\{path}: \{lines[0]}, \{allow.join(", ")}, the length of GET's body: \{lines.contains(length)}, after the head: \{after.escape()}",
      )
    }
    inspect(
      out.join("\n"),
      content=(
        #|/v1/mocks/m/stubs/s: HTTP/1.1 405 Method Not Allowed, Allow: DELETE, the length of GET's body: true, after the head: ""
        #|/v1/mocks/m/scenarios/s: HTTP/1.1 405 Method Not Allowed, Allow: PUT, the length of GET's body: true, after the head: ""
        #|/v1/mocks/m/variables/v: HTTP/1.1 405 Method Not Allowed, Allow: PUT, DELETE, the length of GET's body: true, after the head: ""
        #|/v1/reset: HTTP/1.1 405 Method Not Allowed, Allow: POST, the length of GET's body: true, after the head: ""
        #|/v1/journal/query: HTTP/1.1 405 Method Not Allowed, Allow: POST, the length of GET's body: true, after the head: ""
        #|/v1/journal/verify: HTTP/1.1 405 Method Not Allowed, Allow: POST, the length of GET's body: true, after the head: ""
        #|/v1/stubs/s/render: HTTP/1.1 405 Method Not Allowed, Allow: POST, the length of GET's body: true, after the head: ""
      ),
    )
  })
}

///|
/// docs/admin-api.md, Responses and errors, of an answer to HEAD, "with the
/// header fields that GET gets, but no body": "That holds for an error too,
/// also for a request that is not valid HTTP/1.1 or is over a limit, once
/// smock has read its method." Content-Length is among those fields (RFC
/// 9110, sections 8.6 and 9.3.2). The codes are those that
/// openapi/admin.json, ErrorCode, gives (#560).
async test "the Admin API's refusal of a HEAD that is not valid HTTP/1.1, or is over a limit, has the header fields that a GET gets, Content-Length included, and no body, but for a HEAD whose method smock has not read" {
  let _ = with_smock(["--port", "0", "--header-size-limit", "1024"], smock => {
    // What comes after the method. Each request is short, so that smock has
    // read all of it when it closes the connection.
    let host = "Host: localhost\r\n"
    let cases = [
      (
        "a header field too long",
        " /v1/status HTTP/1.1\r\n\{host}X: \{"x".repeat(1024)}\r\n\r\n",
      ),
      (
        "a request target too long",
        " /\{"x".repeat(1024)} HTTP/1.1\r\n\{host}\r\n",
      ),
      (
        "a space in a field name",
        " /v1/status HTTP/1.1\r\n\{host}Bad Name: x\r\n\r\n",
      ),
      (
        "another transfer coding",
        " /v1/status HTTP/1.1\r\n\{host}Transfer-Encoding: gzip, chunked\r\n\r\n",
      ),
      (
        "a bad chunk size after a whole head",
        " /v1/status HTTP/1.1\r\n\{host}Transfer-Encoding: chunked\r\n\r\nx\r\n",
      ),
      (
        "a body too long",
        " /v1/status HTTP/1.1\r\n\{host}Content-Length: 99999999999\r\n\r\n",
      ),
      ("another HTTP version", " /v1/status HTTP/2.0\r\n\{host}\r\n"),
      ("no space after the method", "\r\n\{host}\r\n"),
    ]
    let out = []
    for case in cases {
      let (name, rest) = case
      let (get, body) = smock.admin_answer("GET\{rest}")
      let (head, after) = smock.admin_answer("HEAD\{rest}")
      assert_eq(head, get)
      let lines = head.split("\n").map(line => line.to_owned()).collect()
      assert_true(lines.contains("Connection: close"))
      assert_true(
        lines.contains("Content-Length: \{@utf8.encode(body).length()}"),
      )
      guard @json.parse(body) is Object({ "error": String(code), .. }) else {
        fail("not an error: \{body}")
      }
      let after = if after == "" {
        "no body"
      } else if after == body {
        "GET's body"
      } else {
        after
      }
      out.push("\{name}: \{lines[0]}, \{code}; HEAD gets \{after}")
    }
    inspect(
      out.join("\n"),
      content=(
        #|a header field too long: HTTP/1.1 431 Request Header Fields Too Large, header_fields_too_large; HEAD gets no body
        #|a request target too long: HTTP/1.1 431 Request Header Fields Too Large, header_fields_too_large; HEAD gets no body
        #|a space in a field name: HTTP/1.1 400 Bad Request, bad_request; HEAD gets no body
        #|another transfer coding: HTTP/1.1 501 Not Implemented, not_implemented; HEAD gets no body
        #|a bad chunk size after a whole head: HTTP/1.1 400 Bad Request, bad_request; HEAD gets no body
        #|a body too long: HTTP/1.1 413 Content Too Large, content_too_large; HEAD gets no body
        #|another HTTP version: HTTP/1.1 505 HTTP Version Not Supported, http_version_not_supported; HEAD gets no body
        #|no space after the method: HTTP/1.1 400 Bad Request, bad_request; HEAD gets GET's body
      ),
    )
  })
}

///|
async test "with more than one replica, every JSON response, errors included, warns that state is per replica" {
  let (_, uname) = @process.collect_stdout("uname", ["-n"])
  let host = uname.text().trim().to_owned()
  let warnings = []
  let _ = with_smock(["--port", "0"], env={ "SMOCK_REPLICAS": "3" }, smock => {
    for call in each_kind(smock) {
      let (_, _, response) = call
      guard response.json() is Object(body) && body.get("warnings") is Some(w) else {
        fail("no warnings in \{response.body}")
      }
      warnings.push(w.stringify().replace_all(old=host, new="<host>"))
    }
  })
  let distinct = Set::from_array(warnings)
  inspect(
    "\{warnings.length()} responses, \{distinct.length()} kind of warnings:\n\{distinct.iter().collect().join("\n")}",
    content=(
      #|6 responses, 1 kind of warnings:
      #|[{"code":"per_replica_state","message":"This deployment runs 3 replicas (--replicas), and each one keeps its own Ephemeral Stubs, Scenario state, Variables, copies of Data buckets and Journal. This response comes from <host> alone."}]
    ),
  )
}

///|
async test "with one replica, the default, warnings are empty" {
  let _ = with_smock(["--port", "0"], smock => {
    let out = []
    for call in each_kind(smock) {
      let (_, _, response) = call
      guard response.json() is Object(body) && body.get("warnings") is Some(w) else {
        fail("no warnings in \{response.body}")
      }
      out.push(w.stringify())
    }
    inspect(out.join(" "), content="[] [] [] [] [] []")
  })
}
