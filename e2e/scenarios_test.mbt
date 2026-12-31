// Seam 2 test of Scenarios: Stubs whose scenario clause requires or moves
// the state of a Session's Scenario, driven over HTTP by real clients, one
// connection per request.

///|
async test "over HTTP, each Session walks the checkout Scenario on its own: test-a pays and sees paid, test-b still sees pending, and its second payment matches nothing" {
  with_definitions([("payments.json", checkout)], dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let out = []
      let step = (label : String, result : String) => {
        out.push("\{label}: \{result}")
      }
      step("test-a GET", smock.order("GET", "/orders/42", session="test-a"))
      step(
        "test-a pays",
        smock.order("POST", "/orders/42/pay", session="test-a"),
      )
      step("test-a GET", smock.order("GET", "/orders/42", session="test-a"))
      step("test-b GET", smock.order("GET", "/orders/42", session="test-b"))
      step(
        "test-b pays",
        smock.order("POST", "/orders/42/pay", session="test-b"),
      )
      step(
        "test-b pays again",
        smock.order("POST", "/orders/42/pay", session="test-b"),
      )
      step("test-b GET", smock.order("GET", "/orders/42", session="test-b"))
      step("no Session GET", smock.order("GET", "/orders/42"))
      inspect(
        out.join("\n"),
        content=(
          #|test-a GET: 200 {"status":"pending"}
          #|test-a pays: 200, no body
          #|test-a GET: 200 {"status":"paid"}
          #|test-b GET: 200 {"status":"pending"}
          #|test-b pays: 200, no body
          #|test-b pays again: 404 {"error":"no Stub matched"}
          #|test-b GET: 200 {"status":"paid"}
          #|no Session GET: 200 {"status":"pending"}
        ),
      )
    })
  })
}
