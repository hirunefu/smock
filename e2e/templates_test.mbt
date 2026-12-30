// Seam 2 test of response templates: a templated stream and a failed
// template on the wire.

///|
/// A Mock that streams templated prices, with a seed, and answers
/// `/greeting` from a templated body file.
let templated_definitions : Array[(String, String)] = [
  (
    "market.yaml",
    (
      #|mocks:
      #|  - name: market
      #|stubs:
      #|  - id: price-stream
      #|    mock: market
      #|    request: { method: GET, path: /v1/prices/stream, query: { symbol: { pattern: "[A-Z]{1,5}" } } }
      #|    response:
      #|      status: 200
      #|      template: true
      #|      headers: { Cache-Control: no-cache }
      #|      events:
      #|        - { event: price, id: "1", json: { symbol: "${query.symbol}", price: "${fake.decimal(90, 110, 2)}", at: "${now()}" } }
      #|        - { delay: 50, data: "${query.note ?? 'line 1'}\nline 2" }
      #|    fault: { seed: 7 }
      #|  - id: greeting
      #|    mock: market
      #|    request: { method: GET, path: /greeting }
      #|    response:
      #|      status: 200
      #|      template: true
      #|      headers: { Content-Type: text/html, X-Name: "${query.name}" }
      #|      bodyFile: greeting.html
    ),
  ),
  ("files/greeting.html", "<p>Hello, ${query.name ?? 'guest'}</p>\n"),
]

///|
async test "a templated stream reaches the client with a templated line break as several data lines, and a failed template gets the 500 that the Journal records" {
  with_definitions(templated_definitions, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = @http.Client("http://127.0.0.1:\{smock.port}")
      defer client.close()
      let response = client.get(
        "/v1/prices/stream?symbol=ABC&note=first%0Asecond",
      )
      let out = [render_response(response, "").trim_end(chars="\n").to_owned()]
      for _ in 0..<2 {
        let event = @async.with_timeout_opt(patience_ms, () => {
          client.read_until("\n\n")
        })
        guard event is Some(Some(event)) else {
          fail("the stream ended early:\n\{out.join("\n")}")
        }
        // The time the event was rendered at changes from run to run.
        let event = match event.find("\"at\":\"") {
          Some(i) => "\{event[:i + 6]}<time>\"}"
          None => event
        }
        out.push(event)
      }
      out.push(smock.get("/greeting?name=%3Cb%3EAnn%3C%2Fb%3E"))
      out.push(smock.get("/greeting"))
      let journal = smock.admin(
        "POST",
        "/v1/journal/query",
        body="{ \"filter\": { \"path\": \"/greeting\" } }",
      )
      guard journal.json() is { "entries": Array(entries), .. } else {
        fail("no entries")
      }
      for entry in entries {
        guard entry is { "status": status, "templateError": error, .. } else {
          fail("not an entry")
        }
        out.push(
          "Journal: status \{status.stringify()}, templateError \{error.stringify()}",
        )
      }
      inspect(
        out.join("\n"),
        content=(
          #|200 OK
          #|Content-Type: text/event-stream
          #|Cache-Control: no-cache
          #|Smock-Mock: market; via=default
          #|Date: <now>
          #|Transfer-Encoding: chunked
          #|event: price
          #|id: 1
          #|data: {"symbol":"ABC","price":105.49,"at":"<time>"}
          #|data: first
          #|data: second
          #|data: line 2
          #|200 OK
          #|Content-Type: text/html
          #|X-Name: <b>Ann</b>
          #|Smock-Mock: market; via=default
          #|Date: <now>
          #|Content-Length: 37
          #|
          #|<p>Hello, &lt;b&gt;Ann&lt;/b&gt;</p>
          #|
          #|500 Internal Server Error
          #|Content-Type: application/json
          #|Smock-Mock: market; via=default
          #|Date: <now>
          #|Content-Length: 111
          #|
          #|{"error":"template failed","stub":"greeting","at":"/response/headers/X-Name","message":"query.name is missing"}
          #|Journal: status 200, templateError null
          #|Journal: status 500, templateError {"at":"/response/headers/X-Name","message":"query.name is missing"}
        ),
      )
    })
  })
}
