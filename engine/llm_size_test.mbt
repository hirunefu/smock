// Seam 1 tests of the size bound of LLM responses for each request: a
// reply that a template or a long request value pushes over 1 MiB once
// encoded gets the 500 `template failed`, with `at` at the `llm` field,
// and no stream. A rendered string, or a tool call's `arguments`, that
// passes 1 MiB before the reply is encoded, by itself or together with the
// strings rendered before it, gets that 500 with `at` at its own field.

///|
/// The status of `outcome`, and its error body, or the Content-Type of a
/// reply, with the template error the Journal records.
fn bounded(outcome : @engine.Outcome) -> String {
  let journaled = match outcome.journal {
    Some({ template_error: Some(error), .. }) =>
      "; journal: \{error.at}: \{error.message}"
    _ => ""
  }
  let shown = match outcome.plan.body {
    Bytes(body) if outcome.plan.status == 500 => @utf8.decode_lossy(body)
    Bytes(_) => "JSON"
    Events(_) => "stream"
  }
  "\{outcome.plan.status} \{shown}\{journaled}"
}

///|
test "a long echo that pushes the stream over 1 MiB gets the 500 template failed at the llm field and no stream; the JSON reply of the same request is sent" {
  let h = harness([echo_mock("text: \"${last(body.messages).content}\"")])
  // About 1.3 MiB as a stream at 4 code points per piece.
  let long = "a".repeat(30_000)
  inspect(
    [
      bounded(h.chat(body=said(long, stream=true))),
      bounded(h.chat(body=said(long))),
      bounded(h.chat(body=said("a".repeat(5_000), stream=true))),
    ].join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"echo","at":"/response/llm","message":"the reply takes more than 1 MiB as a stream"}; journal: /response/llm: the reply takes more than 1 MiB as a stream
      #|200 JSON
      #|200 stream
    ),
  )
}

///|
test "copied tools that push a Responses stream over 1 MiB, three copies of them, get the 500; the JSON reply, with one copy, is sent" {
  let h = harness([responses_mock()])
  let tools = (stream : Bool) => {
    let description = Json::string("d".repeat(400_000)).stringify()
    "{\"model\":\"gpt-6-astra\",\"input\":\"Hi\",\"stream\":\{stream},\"tools\":[{\"type\":\"function\",\"name\":\"f\",\"description\":\{description},\"parameters\":{}}]}"
  }
  inspect(
    [bounded(h.responses(tools(true))), bounded(h.responses(tools(false)))].join(
      "\n",
    ),
    content=(
      #|500 {"error":"template failed","stub":"responses","at":"/response/llm","message":"the reply takes more than 1 MiB as a stream"}; journal: /response/llm: the reply takes more than 1 MiB as a stream
      #|200 JSON
    ),
  )
}

///|
test "instructions that take a Responses stream's two opening events over 1 MiB get the 500 too; the JSON reply, with one copy, is sent" {
  let h = harness([responses_mock()])
  let body = (stream : Bool) => {
    let instructions = Json::string("i".repeat(600_000)).stringify()
    "{\"model\":\"gpt-6-astra\",\"input\":\"Hi\",\"stream\":\{stream},\"instructions\":\{instructions}}"
  }
  inspect(
    [bounded(h.responses(body(true))), bounded(h.responses(body(false)))].join(
      "\n",
    ),
    content=(
      #|500 {"error":"template failed","stub":"responses","at":"/response/llm","message":"the reply takes more than 1 MiB as a stream"}; journal: /response/llm: the reply takes more than 1 MiB as a stream
      #|200 JSON
    ),
  )
}

///|
test "a long model from the request, in every chunk of a Chat stream, pushes an untemplated reply over 1 MiB and gets the 500" {
  let h = harness([chat_mock])
  let model = "m".repeat(100_000)
  let body = (stream : Bool) => {
    "{\"model\":\"\{model}\",\"stream\":\{stream},\"messages\":[{\"role\":\"user\",\"content\":\"Hi\"}]}"
  }
  inspect(
    [bounded(h.chat(body=body(true))), bounded(h.chat(body=body(false)))].join(
      "\n",
    ),
    content=(
      #|500 {"error":"template failed","stub":"chat","at":"/response/llm","message":"the reply takes more than 1 MiB as a stream"}; journal: /response/llm: the reply takes more than 1 MiB as a stream
      #|200 JSON
    ),
  )
}

///|
test "a rendered error message that pushes the stream over 1 MiB gets the 500 template failed at the llm field and no stream; the JSON reply, which leaves the error out, is sent" {
  let h = harness([
    echo_mock(
      "text: Hi, error: { after: 2, type: server_error, message: \"${last(body.messages).content}\" }",
    ),
  ])
  // 600,000 quotes render as 600,000 bytes, under the bound of the
  // rendered output, and take twice as many in the error frame's JSON.
  let quotes = "\"".repeat(600_000)
  inspect(
    [
      bounded(h.chat(body=said(quotes, stream=true))),
      bounded(h.chat(body=said(quotes))),
      bounded(h.chat(body=said("\"".repeat(1_000), stream=true))),
    ].join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"echo","at":"/response/llm","message":"the reply takes more than 1 MiB as a stream"}; journal: /response/llm: the reply takes more than 1 MiB as a stream
      #|200 JSON
      #|200 stream
    ),
  )
}

///|
test "a rendered string that passes 1 MiB by itself gets the 500 at its own field; one of exactly 1 MiB passes the bound only once encoded, at the llm field" {
  let h = harness([echo_mock("text: \"${last(body.messages).content}\"")])
  // docs/definition-files/llm-responses.md, "The size bound": "A rendered
  // string, or a tool call's `arguments`, that passes 1 MiB by itself, or
  // together with the reply's strings rendered before it, is reported at
  // its own field, not at the `llm` field, such as
  // `"at":"/response/llm/text","message":"the rendered body or events take
  // more than 1 MiB"`." 1 MiB is 1,048,576 bytes. A text of as many is not
  // past it, but its JSON body, with the text and more, is: "`the reply
  // takes more than 1 MiB as a JSON body`", with "`at` at the `llm` field".
  // templates.md, "Missing values and render errors": "The Journal entry
  // records the 500 and `templateError`." The maintainer asked for this
  // test and the three below on 2026-12-26 (the seventieth round of #275's
  // answers, point 4, #332).
  inspect(
    [
      bounded(h.chat(body=said("a".repeat(1_048_577)))),
      bounded(h.chat(body=said("a".repeat(1_048_576)))),
    ].join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"echo","at":"/response/llm/text","message":"the rendered body or events take more than 1 MiB"}; journal: /response/llm/text: the rendered body or events take more than 1 MiB
      #|500 {"error":"template failed","stub":"echo","at":"/response/llm","message":"the reply takes more than 1 MiB as a JSON body"}; journal: /response/llm: the reply takes more than 1 MiB as a JSON body
    ),
  )
}

///|
test "two rendered strings that pass 1 MiB together, each of them within it, get the 500 at the later one's field; two of exactly 1 MiB together are sent" {
  let h = harness([
    echo_mock(
      "text: \"${last(body.messages).content}\", error: { after: 2, type: server_error, message: \"${last(body.messages).content}\" }",
    ),
  ])
  // The same sentence of llm-responses.md: "or together with the reply's
  // strings rendered before it". The render order (the same document,
  // "Templates in LLM replies") has "the text or each chunk in order"
  // before "the error's `message`", its last, so the two strings take
  // 1,048,578 bytes at `message`, or 1,048,576, which is 1 MiB. The reply
  // sent holds the text alone: "A request that does not stream gets the
  // ordinary reply, whole" (llm-errors.md, "Mid-stream errors"). The case
  // is one of those that the maintainer asked for (the seventieth round of
  // #275's answers, 2026-12-26, point 4, #332).
  inspect(
    [
      bounded(h.chat(body=said("a".repeat(524_289)))),
      bounded(h.chat(body=said("a".repeat(524_288)))),
    ].join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"echo","at":"/response/llm/error/message","message":"the rendered body or events take more than 1 MiB"}; journal: /response/llm/error/message: the rendered body or events take more than 1 MiB
      #|200 JSON
    ),
  )
}

///|
test "a value inside a tool call's arguments that takes them past 1 MiB gets the 500 at that value; when only what follows it does, at arguments" {
  let h = harness([
    echo_mock(
      "toolCalls: [{ name: f, arguments: { city: \"${last(body.messages).content}\" } }]",
    ),
  ])
  // The same item of llm-responses.md: "For `arguments` given as an object,
  // `at` is the first of its strings with an `${ }` after which the count
  // is past 1 MiB, such as `/response/llm/toolCalls/0/arguments/city`, or
  // `arguments` itself when there is none." Before the value's end the
  // count has the name rendered before it, `f`, 1 byte, and `{"city":"`
  // and `"`, 10; the `}` after it is 1 more. So a value of 1,048,566 bytes
  // gives 1,048,577 at the value, and one of 1,048,565 gives 1,048,576
  // there, 1 MiB, and one byte more with the `}` (the seventieth round of
  // #275's answers, 2026-12-26, point 4, #332).
  inspect(
    [
      bounded(h.chat(body=said("a".repeat(1_048_566)))),
      bounded(h.chat(body=said("a".repeat(1_048_565)))),
    ].join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"echo","at":"/response/llm/toolCalls/0/arguments/city","message":"the rendered body or events take more than 1 MiB"}; journal: /response/llm/toolCalls/0/arguments/city: the rendered body or events take more than 1 MiB
      #|500 {"error":"template failed","stub":"echo","at":"/response/llm/toolCalls/0/arguments","message":"the rendered body or events take more than 1 MiB"}; journal: /response/llm/toolCalls/0/arguments: the rendered body or events take more than 1 MiB
    ),
  )
}

///|
test "an arguments object counts with the escapes of its strings, so 600,000 quotes in one get the 500 at their field; in the text they count as they are and get it at the llm field" {
  let quotes = said("\"".repeat(600_000))
  let bounded_with = (fields : String) => {
    bounded(harness([echo_mock(fields)]).chat(body=quotes))
  }
  // The same item of llm-responses.md: "A string counts here as it is
  // rendered, before the reply escapes it, but an `arguments` object counts
  // as the compact JSON it renders to, with the quotes and escapes of the
  // strings in it." The quotes take 600,000 bytes as they are, within
  // 1 MiB, and 1,200,000 as `\"`, past it: in the object's own JSON, and
  // for the text only in the reply's JSON body (the seventieth round of
  // #275's answers, 2026-12-26, point 4, #332).
  inspect(
    [
      bounded_with(
        "toolCalls: [{ name: f, arguments: { a: \"${last(body.messages).content}\" } }]",
      ),
      bounded_with("text: \"${last(body.messages).content}\""),
    ].join("\n"),
    content=(
      #|500 {"error":"template failed","stub":"echo","at":"/response/llm/toolCalls/0/arguments/a","message":"the rendered body or events take more than 1 MiB"}; journal: /response/llm/toolCalls/0/arguments/a: the rendered body or events take more than 1 MiB
      #|500 {"error":"template failed","stub":"echo","at":"/response/llm","message":"the reply takes more than 1 MiB as a JSON body"}; journal: /response/llm: the reply takes more than 1 MiB as a JSON body
    ),
  )
}
