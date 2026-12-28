// The connection policy: whether a connection stays open after a response,
// what the response says about it, HEAD responses, HTTP/1.0 clients and
// `Expect: 100-continue`.

///|
/// The request that `head`, a request without a body, parses to.
fn request_of(head : String) -> @http1.Request {
  let parser = @http1.Parser()
  parser.feed(@utf8.encode(head))
  guard parser.next() is Complete(request) else {
    abort("not a complete request: \{head}")
  }
  request
}

///|
/// `bytes` with each CRLF shown as `|`.
fn one_line(bytes : Bytes) -> String {
  @utf8.decode_lossy(bytes).replace_all(old="\r\n", new="|")
}

///|
test "HTTP/1.1 keeps the connection open unless the request says Connection: close; HTTP/1.0 closes it unless the request says Connection: keep-alive; tokens are compared case-insensitively" {
  let cases = [
    ("HTTP/1.1", ""),
    ("HTTP/1.1", "Connection: close\r\n"),
    ("HTTP/1.1", "Connection: CLOSE\r\n"),
    ("HTTP/1.1", "Connection: Upgrade, Close\r\n"),
    ("HTTP/1.1", "Connection: keep-alive\r\nConnection: close\r\n"),
    ("HTTP/1.1", "Connection: keep-alive\r\n"),
    ("HTTP/1.1", "Connection: closed\r\n"),
    ("HTTP/1.1", "X-Connection: close\r\n"),
    ("HTTP/1.0", ""),
    ("HTTP/1.0", "Connection: keep-alive\r\n"),
    ("HTTP/1.0", "Connection: KEEP-ALIVE\r\n"),
    ("HTTP/1.0", "Connection: Upgrade,\tKeep-Alive \r\n"),
    ("HTTP/1.0", "Connection: keep-alive, close\r\n"),
    ("HTTP/1.0", "Connection: keep-alived\r\n"),
  ]
  inspect(
    cases
    .map(case => {
      let (version, fields) = case
      let request = request_of("GET / \{version}\r\nHost: a\r\n\{fields}\r\n")
      let decision = if request.keep_alive { "keep-alive" } else { "close" }
      "\{version} \{shown(fields)} -> \{decision}"
    })
    .join("\n"),
    content=(
      #|HTTP/1.1 "" -> keep-alive
      #|HTTP/1.1 "Connection: close\r\n" -> close
      #|HTTP/1.1 "Connection: CLOSE\r\n" -> close
      #|HTTP/1.1 "Connection: Upgrade, Close\r\n" -> close
      #|HTTP/1.1 "Connection: keep-alive\r\nConnection: close\r\n" -> close
      #|HTTP/1.1 "Connection: keep-alive\r\n" -> keep-alive
      #|HTTP/1.1 "Connection: closed\r\n" -> keep-alive
      #|HTTP/1.1 "X-Connection: close\r\n" -> keep-alive
      #|HTTP/1.0 "" -> close
      #|HTTP/1.0 "Connection: keep-alive\r\n" -> keep-alive
      #|HTTP/1.0 "Connection: KEEP-ALIVE\r\n" -> keep-alive
      #|HTTP/1.0 "Connection: Upgrade,\tKeep-Alive \r\n" -> keep-alive
      #|HTTP/1.0 "Connection: keep-alive, close\r\n" -> close
      #|HTTP/1.0 "Connection: keep-alived\r\n" -> close
    ),
  )
}

///|
test "a response after which the connection closes says Connection: close, and keeps_open says so; a response to HTTP/1.0 that keeps it open says Connection: keep-alive" {
  let cases = [
    ("GET / HTTP/1.1\r\nHost: a\r\n\r\n", false),
    ("GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n", false),
    ("GET / HTTP/1.0\r\n\r\n", false),
    ("GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n", false),
    // The server closes the connection anyway, such as when it stops.
    ("GET / HTTP/1.1\r\nHost: a\r\n\r\n", true),
    ("GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n", true),
  ]
  inspect(
    cases
    .map(case => {
      let (head, close) = case
      let request = request_of(head)
      let response = @http1.encode_response(
        200,
        [("X-A", "1")],
        b"hello",
        request~,
        close~,
      )
      let after = if @http1.keeps_open(request~, close~) {
        "open"
      } else {
        "closed"
      }
      "\{shown(head)} close=\{close}\n  -> \{one_line(response)} then \{after}"
    })
    .join("\n"),
    content=(
      #|"GET / HTTP/1.1\r\nHost: a\r\n\r\n" close=false
      #|  -> HTTP/1.1 200 OK|X-A: 1|Content-Length: 5||hello then open
      #|"GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n" close=false
      #|  -> HTTP/1.1 200 OK|X-A: 1|Connection: close|Content-Length: 5||hello then closed
      #|"GET / HTTP/1.0\r\n\r\n" close=false
      #|  -> HTTP/1.1 200 OK|X-A: 1|Connection: close|Content-Length: 5||hello then closed
      #|"GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n" close=false
      #|  -> HTTP/1.1 200 OK|X-A: 1|Connection: keep-alive|Content-Length: 5||hello then open
      #|"GET / HTTP/1.1\r\nHost: a\r\n\r\n" close=true
      #|  -> HTTP/1.1 200 OK|X-A: 1|Connection: close|Content-Length: 5||hello then closed
      #|"GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n" close=true
      #|  -> HTTP/1.1 200 OK|X-A: 1|Connection: close|Content-Length: 5||hello then closed
    ),
  )
}

///|
test "a response that answers no parsed request says Connection: close only when the connection closes" {
  inspect(
    one_line(@http1.encode_response(400, [], b"", close=true)) +
    " \{@http1.keeps_open(close=true)}\n" +
    one_line(@http1.encode_response(404, [], b"")) +
    " \{@http1.keeps_open()}",
    content=(
      #|HTTP/1.1 400 Bad Request|Connection: close|Content-Length: 0|| false
      #|HTTP/1.1 404 Not Found|Content-Length: 0|| true
    ),
  )
}

///|
test "a response to HEAD carries the Content-Length its body would have, but no body; the request after HEAD is parsed as usual" {
  let parser = @http1.Parser()
  parser.feed(
    b"HEAD /a HTTP/1.1\r\nHost: a\r\n\r\nGET /a HTTP/1.1\r\nHost: a\r\n\r\n",
  )
  let responses = []
  while parser.next() is Complete(request) {
    responses.push(
      one_line(
        @http1.encode_response(
          200,
          [("Content-Type", "text/plain")],
          b"hello",
          request~,
        ),
      ),
    )
  }
  inspect(
    responses.join("\n"),
    content=(
      #|HTTP/1.1 200 OK|Content-Type: text/plain|Content-Length: 5||
      #|HTTP/1.1 200 OK|Content-Type: text/plain|Content-Length: 5||hello
    ),
  )
  inspect(
    one_line(
      @http1.encode_response(
        404,
        [],
        b"",
        request=request_of("HEAD /a HTTP/1.0\r\nConnection: keep-alive\r\n\r\n"),
      ),
    ),
    content="HTTP/1.1 404 Not Found|Connection: keep-alive|Content-Length: 0||",
  )
}

///|
/// A parser that takes heads of 64 bytes with 2 header fields, and bodies of
/// 16 bytes, at most, so that a short stream passes each limit.
fn small_parser() -> @http1.Parser {
  @http1.Parser(header_size_limit=64, header_count_limit=2, body_limit=16)
}

///|
/// How `parser` refuses the bytes fed to it, past the requests before them:
/// the status, and whether it says that the refused request is a HEAD.
fn refusal(parser : @http1.Parser) -> String {
  for ;; {
    match parser.next() {
      Complete(_) | Continue => ()
      NeedMore => break "nothing refused, HEAD: \{parser.invalid_is_head()}"
      Invalid(status~) => break "\{status}, HEAD: \{parser.invalid_is_head()}"
    }
  }
}

///|
/// Streams that a `small_parser` refuses, each with what is refused in it.
/// In the first ones that is a HEAD, whose method was read whole, with the
/// space after it.
let refused_heads : Array[(String, String)] = [
  ("a field name with a space", "HEAD /a HTTP/1.1\r\nBad Name: x\r\n\r\n"),
  ("no Host", "HEAD /a HTTP/1.1\r\n\r\n"),
  ("a head too long", "HEAD /a HTTP/1.1\r\nX: \{"p".repeat(64)}\r\n\r\n"),
  ("too many fields", "HEAD /a HTTP/1.1\r\nA: 1\r\nB: 2\r\nC: 3\r\n\r\n"),
  ("a target too long", "HEAD /\{"a".repeat(64)} HTTP/1.1\r\n"),
  ("no target", "HEAD  HTTP/1.1\r\n"),
  ("a target only for OPTIONS", "HEAD * HTTP/1.1\r\nHost: a\r\n\r\n"),
  ("another major version", "HEAD /a HTTP/2.0\r\nHost: a\r\n\r\n"),
  (
    "another transfer coding", "HEAD /a HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: gzip\r\n\r\n",
  ),
  (
    "a body too long", "HEAD /a HTTP/1.1\r\nHost: a\r\nContent-Length: 17\r\n\r\n",
  ),
  (
    "a chunk size, after a whole head", "HEAD /a HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\nx\r\n",
  ),
  (
    "a later chunk too long", "HEAD /a HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n1\r\na\r\n10\r\n",
  ),
  (
    "a HEAD after empty lines", "\r\n\r\nHEAD /a HTTP/1.1\r\nBad Name: x\r\n\r\n",
  ),
  (
    "a HEAD after a GET", "GET /a HTTP/1.1\r\nHost: a\r\n\r\nHEAD /a HTTP/1.1\r\n\r\n",
  ),
  (
    "a HEAD after a body", "PUT /a HTTP/1.1\r\nHost: a\r\nContent-Length: 3\r\n\r\nabcHEAD /a HTTP/2.0\r\n\r\n",
  ),
]

///|
/// More streams that a `small_parser` refuses, in which no HEAD is refused,
/// or none whose method was read whole.
let refused_others : Array[(String, String)] = [
  ("a GET", "GET /a HTTP/1.1\r\nBad Name: x\r\n\r\n"),
  (
    "a GET's chunk size, after a whole head", "GET /a HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\nHEAD \r\n",
  ),
  (
    "a GET after a HEAD", "HEAD /a HTTP/1.1\r\nHost: a\r\n\r\nGET /a HTTP/1.1\r\n\r\n",
  ),
  ("a GET with HEAD as its target", "GET HEAD HTTP/1.1\r\nHost: a\r\n\r\n"),
  ("a longer method", "HEADER /a HTTP/1.1\r\nBad Name: x\r\n\r\n"),
  ("a shorter method", "HEA /a HTTP/1.1\r\nBad Name: x\r\n\r\n"),
  ("a method in lower case", "head /a HTTP/1.1\r\nBad Name: x\r\n\r\n"),
  ("a line of HEAD alone", "HEAD\r\n"),
  ("a tab after HEAD", "HEAD\t/a HTTP/1.1\r\nHost: a\r\n\r\n"),
  ("a space before HEAD", " HEAD /a HTTP/1.1\r\nHost: a\r\n\r\n"),
]

///|
test "a refused request is a HEAD once its method was read whole, with the space after it, whatever is refused after that, and as no other request is" {
  // RFC 9110, section 9.3.2: "The HEAD method is identical to GET except
  // that the server MUST NOT send content in the response." So a server
  // needs to know it of a request that the parser refuses (#560). A method
  // ends at the space after it (RFC 9112, section 3), and is case-sensitive
  // (RFC 9110, section 9.1). The empty lines before a request line are no
  // part of it (RFC 9112, section 2.2).
  let shown = (cases : Array[(String, String)]) => {
    cases
    .map(case => {
      let (name, stream) = case
      let parser = small_parser()
      parser.feed(@utf8.encode(stream))
      "\{name}: \{refusal(parser)}"
    })
    .join("\n")
  }
  inspect(
    shown(refused_heads),
    content=(
      #|a field name with a space: 400, HEAD: true
      #|no Host: 400, HEAD: true
      #|a head too long: 431, HEAD: true
      #|too many fields: 431, HEAD: true
      #|a target too long: 431, HEAD: true
      #|no target: 400, HEAD: true
      #|a target only for OPTIONS: 400, HEAD: true
      #|another major version: 505, HEAD: true
      #|another transfer coding: 501, HEAD: true
      #|a body too long: 413, HEAD: true
      #|a chunk size, after a whole head: 400, HEAD: true
      #|a later chunk too long: 413, HEAD: true
      #|a HEAD after empty lines: 400, HEAD: true
      #|a HEAD after a GET: 400, HEAD: true
      #|a HEAD after a body: 505, HEAD: true
    ),
  )
  inspect(
    shown(refused_others),
    content=(
      #|a GET: 400, HEAD: false
      #|a GET's chunk size, after a whole head: 400, HEAD: false
      #|a GET after a HEAD: 400, HEAD: false
      #|a GET with HEAD as its target: 400, HEAD: false
      #|a longer method: 400, HEAD: false
      #|a shorter method: 400, HEAD: false
      #|a method in lower case: 400, HEAD: false
      #|a line of HEAD alone: 400, HEAD: false
      #|a tab after HEAD: 400, HEAD: false
      #|a space before HEAD: 400, HEAD: false
    ),
  )
}

///|
test "whether a refused request is a HEAD does not change with how its bytes are split, nor with bytes fed after the refusal" {
  // Parser's documentation: "However the bytes are split into pieces, it
  // takes out the same requests". So a method that the parser refused
  // before it read the method's end is not read from the bytes behind.
  let differ = []
  for case in [..refused_heads, ..refused_others] {
    let (name, stream) = case
    let bytes = @utf8.encode(stream)
    let whole = small_parser()
    whole.feed(bytes)
    let expected = refusal(whole)
    for i in 0..<=bytes.length() {
      let parser = small_parser()
      parser.feed(bytes[:i])
      let first = refusal(parser)
      parser.feed(bytes[i:])
      let second = refusal(parser)
      // A refusal stays as it was: the parser says no more after it.
      if second != expected ||
        !(first == expected || first == "nothing refused, HEAD: false") {
        differ.push((name, i))
      }
    }
    // More than the buffer holds, so that the parser moves the bytes.
    whole.feed(Bytes::make(10_000, b'x'))
    if refusal(whole) != expected {
      differ.push((name, -1))
    }
  }
  debug_inspect(differ, content="[]")
}

///|
test "a head that passes the header size limit within its method is not known to be a HEAD, even when the rest of the method has arrived; one that passes it at the space after the method is" {
  // `Parser::Parser`: "A head that grows past it gets 431 at once."
  // `Parser::invalid_is_head`: "The parser knows that once it has read the
  // method whole, with the space after it".
  let refused_at = (limit : Int32, pieces : Array[Bytes]) => {
    let parser = @http1.Parser(header_size_limit=limit)
    for piece in pieces {
      parser.feed(piece)
      ignore(parser.next())
    }
    "limit \{limit}: \{refusal(parser)}"
  }
  inspect(
    [
      refused_at(3, [b"HEAD /a HTTP/1.1\r\n"]),
      refused_at(3, [b"HEAD", b" /a HTTP/1.1\r\n"]),
      refused_at(4, [b"HEAD /a HTTP/1.1\r\n"]),
      refused_at(4, [b"HEAD ", b"/a HTTP/1.1\r\n"]),
    ].join("\n"),
    content=(
      #|limit 3: 431, HEAD: false
      #|limit 3: 431, HEAD: false
      #|limit 4: 431, HEAD: true
      #|limit 4: 431, HEAD: true
    ),
  )
}

///|
test "while the parser has refused nothing, no refused request is a HEAD: before any byte, within a HEAD's head or its body, and after it" {
  let outcomes = []
  let parser = small_parser()
  for
    piece in [
      "", "HEAD ", "/a HTTP/1.1\r\nHost: a\r\nContent-Length: 2\r\n\r\n", "a", "b",
    ] {
    parser.feed(@utf8.encode(piece))
    outcomes.push("\{piece.escape()}: \{refusal(parser)}")
  }
  inspect(
    outcomes.join("\n"),
    content=(
      #|"": nothing refused, HEAD: false
      #|"HEAD ": nothing refused, HEAD: false
      #|"/a HTTP/1.1\r\nHost: a\r\nContent-Length: 2\r\n\r\n": nothing refused, HEAD: false
      #|"a": nothing refused, HEAD: false
      #|"b": nothing refused, HEAD: false
    ),
  )
}

///|
test "a response to HTTP/1.0 is framed by Content-Length, never chunked" {
  let body = b"x".repeat(100_000)
  let response = one_line(
    @http1.encode_response(
      200,
      [],
      body,
      request=request_of("GET / HTTP/1.0\r\n\r\n"),
    ),
  )
  let head_end = response.find("||").unwrap_or(0)
  inspect(
    response[:head_end],
    content="HTTP/1.1 200 OK|Connection: close|Content-Length: 100000",
  )
  inspect(response[head_end + 2:] == "x".repeat(100_000), content="true")
}

///|
test "1xx responses carry neither Content-Length nor a body" {
  inspect(
    one_line(@http1.encode_response(100, [], b"")) +
    "\n" +
    one_line(@http1.encode_response(103, [("Link", "</a>")], b"ignored")),
    content=(
      #|HTTP/1.1 100 Continue||
      #|HTTP/1.1 103 |Link: </a>||
    ),
  )
}

///|
test "the parser tells whether part of a request has arrived, so that the server knows which timeout runs" {
  let parser = @http1.Parser()
  let steps = []
  let step = (bytes : String) => {
    parser.feed(@utf8.encode(bytes))
    let taken = []
    for ;; {
      match parser.next() {
        Complete(request) => taken.push(request.target)
        Continue => taken.push("continue")
        NeedMore => break
        Invalid(status~) => break taken.push("invalid \{status}")
      }
    }
    steps.push(
      "\{shown(bytes)} -> \{taken.join(", ")} | in request: \{parser.in_request()}",
    )
  }
  steps.push("nothing fed | in request: \{parser.in_request()}")
  step("G")
  step("ET /a HTTP/1.1\r\nHost: a\r\n\r\n")
  step("\r\n\r\n")
  step("GET /b HTTP/1.1\r\nHost: a\r\n\r\nGET /c HTTP/1.1\r\n")
  step("Host: a\r\n\r\n")
  step("POST /d HTTP/1.1\r\nHost: a\r\nContent-Length: 2\r\n\r\n")
  step("ok")
  step(
    "POST /e HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nok\r\n",
  )
  step("0\r\n\r\n")
  step(
    "POST /f HTTP/1.1\r\nHost: a\r\nExpect: 100-continue\r\nContent-Length: 2\r\n\r\n",
  )
  step("ok")
  inspect(
    steps.join("\n"),
    content=(
      #|nothing fed | in request: false
      #|"G" ->  | in request: true
      #|"ET /a HTTP/1.1\r\nHost: a\r\n\r\n" -> /a | in request: false
      #|"\r\n\r\n" ->  | in request: false
      #|"GET /b HTTP/1.1\r\nHost: a\r\n\r\nGET /c HTTP/1.1\r\n" -> /b | in request: true
      #|"Host: a\r\n\r\n" -> /c | in request: false
      #|"POST /d HTTP/1.1\r\nHost: a\r\nContent-Length: 2\r\n\r\n" ->  | in request: true
      #|"ok" -> /d | in request: false
      #|"POST /e HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nok\r\n" ->  | in request: true
      #|"0\r\n\r\n" -> /e | in request: false
      #|"POST /f HTTP/1.1\r\nHost: a\r\nExpect: 100-continue\r\nContent-Length: 2\r\n\r\n" -> continue | in request: true
      #|"ok" -> /f | in request: false
    ),
  )
}

///|
test "Expect: 100-continue on an HTTP/1.1 request with a body within the body limit asks for 100 Continue once its head has arrived, before its body" {
  let parser = @http1.Parser(body_limit=16)
  let steps = [
    limited(
      parser,
      post("Expect: 100-continue\r\nContent-Length: 16\r\n") + "b".repeat(15),
    ),
    limited(parser, "b"),
  ]
  inspect(
    steps.join("\n"),
    content=(
      #|continue, need more
      #|POST /p body=16, need more
    ),
  )
}

///|
test "Expect: 100-continue is answered whatever the case, with a chunked body too, and also when the body came without waiting" {
  inspect(
    [
      limited(
        @http1.Parser(),
        post("Expect: 100-Continue\r\nTransfer-Encoding: chunked\r\n") +
        "5\r\nhello\r\n0\r\n\r\n",
      ),
      limited(
        @http1.Parser(),
        post("Content-Length: 5\r\nEXPECT: 100-CONTINUE\r\n") +
        "hello" +
        post("Content-Length: 2\r\n") +
        "hi",
      ),
    ].join("\n"),
    content=(
      #|continue, POST /p body=5, need more
      #|continue, POST /p body=5, POST /p body=2, need more
    ),
  )
}

///|
test "Expect: 100-continue with a declared body length over the body limit gets 413, without 100 Continue" {
  inspect(
    limited(
      @http1.Parser(body_limit=16),
      post("Expect: 100-continue\r\nContent-Length: 17\r\n"),
    ),
    content="invalid 413",
  )
}

///|
test "100 Continue is never asked for HTTP/1.0, for a request without a body, or for another expectation" {
  inspect(
    [
      limited(
        @http1.Parser(),
        "POST /p HTTP/1.0\r\nExpect: 100-continue\r\nContent-Length: 5\r\n\r\nhello",
      ),
      limited(
        @http1.Parser(),
        post("Expect: 100-continue\r\nContent-Length: 0\r\n"),
      ),
      limited(@http1.Parser(), post("Expect: 100-continue\r\n")),
      limited(
        @http1.Parser(),
        post("Expect: 100-continued\r\nContent-Length: 5\r\n") + "hello",
      ),
    ].join("\n"),
    content=(
      #|POST /p body=5, need more
      #|POST /p body=0, need more
      #|POST /p body=0, need more
      #|POST /p body=5, need more
    ),
  )
}

///|
test "100 Continue is asked for at the same point however the request is split" {
  let stream = @utf8.encode(
    post("Expect: 100-continue\r\nContent-Length: 5\r\n") +
    "hello" +
    post("Expect: 100-continue\r\nTransfer-Encoding: chunked\r\n") +
    "2\r\nhi\r\n0\r\n\r\n",
  )
  let steps = (0)
    .until(stream.length(), inclusive=true)
    .map(i => {
      let parser = @http1.Parser()
      let first = limited(parser, @utf8.decode_lossy(stream[:i]))
      let second = limited(parser, @utf8.decode_lossy(stream[i:]))
      "\{first}, \{second}"
      .replace_all(old="need more, ", new="")
      .replace_all(old=", need more", new="")
    })
    .collect()
  let distinct : Map[String, Unit] = Map([])
  for step in steps {
    distinct[step] = ()
  }
  debug_inspect(
    distinct.keys().collect(),
    content=(
      #|["continue, POST /p body=5, continue, POST /p body=2"]
    ),
  )
}
