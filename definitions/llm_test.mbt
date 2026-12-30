// Tests of LLM responses in Definition files and Ephemeral Stubs: how
// `llm` is read and checked.

///|
test "llm is a body kind of a response: api is required, and a response gives at most one of the five" {
  // Its problems `must be an object` and `needs "<name>"` take forms that
  // many fields share (docs/definition-files.md, "Checking a definitions
  // directory"; the use-case ledger's rows M138 and M143). The maintainer
  // confirmed their words as the code has them on 2026-12-11 (the
  // fifty-seventh round of #275's answers, point 14, #334).
  inspect(
    problems([
      (
        "a.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [
          #|    { "id": "ok", "mock": "m",
          #|      "response": { "status": 200, "llm": { "api": "openai-chat", "text": "Hi" } } },
          #|    { "id": "no-text", "mock": "m",
          #|      "responses": [{ "status": 200, "llm": { "api": "openai-chat" } }] },
          #|    { "id": "no-api", "mock": "m",
          #|      "response": { "status": 200, "llm": { "text": "Hi" } } },
          #|    { "id": "unknown-api", "mock": "m",
          #|      "responses": [
          #|        { "status": 429, "json": { "error": "slow down" } },
          #|        { "status": 200, "llm": { "api": "gemini" } } ] },
          #|    { "id": "api-not-a-string", "mock": "m",
          #|      "response": { "status": 200, "llm": { "api": ["openai-chat"] } } },
          #|    { "id": "unknown-field", "mock": "m",
          #|      "response": { "status": 200,
          #|        "llm": { "api": "openai-chat", "text": "Hi", "stream": true } } },
          #|    { "id": "text-not-a-string", "mock": "m",
          #|      "response": { "status": 200, "llm": { "api": "openai-chat", "text": 1 } } },
          #|    { "id": "not-an-object", "mock": "m",
          #|      "response": { "status": 200, "llm": "openai-chat" } },
          #|    { "id": "beside-json", "mock": "m",
          #|      "response": { "status": 200, "json": {},
          #|        "llm": { "api": "openai-chat" } } },
          #|    { "id": "beside-events", "mock": "m",
          #|      "responses": [{ "status": 200, "events": [{ "data": "x" }],
          #|        "llm": { "api": "openai-chat" } }] },
          #|    { "id": "no-status", "mock": "m",
          #|      "response": { "llm": { "api": "openai-chat" } } } ] }
        ),
      ),
    ]),
    content=(
      #|a.json: /stubs/2/response/llm: needs "api"
      #|a.json: /stubs/3/responses/1/llm/api: must be "openai-chat", "openai-responses" or "anthropic-messages"
      #|a.json: /stubs/4/response/llm/api: must be "openai-chat", "openai-responses" or "anthropic-messages"
      #|a.json: /stubs/5/response/llm/stream: is not a known field
      #|a.json: /stubs/6/response/llm/text: must be a string
      #|a.json: /stubs/7/response/llm: must be an object
      #|a.json: /stubs/8/response: has "json" and "llm"; give at most one of "body", "bodyFile", "json", "events" and "llm"
      #|a.json: /stubs/9/responses/0: has "events" and "llm"; give at most one of "body", "bodyFile", "json", "events" and "llm"
      #|a.json: /stubs/10/response: needs "status"
    ),
  )
}

///|
test "usage gives two counts, integers from 0 to 2^53-1, and stopReason a word of the Stub's API" {
  // Its problems `must be an object`, `must be an integer from <a> to <b>`
  // and `needs "<name>"` take forms that many fields share
  // (docs/definition-files.md, "Checking a definitions directory"; the
  // use-case ledger's rows M138, M142 and M143). The maintainer confirmed
  // their words as the code has them on 2026-12-11 (the fifty-seventh
  // round of #275's answers, point 14, #334).
  inspect(
    problems([
      (
        "a.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [
          #|    { "id": "ok", "mock": "m",
          #|      "responses": [
          #|        { "status": 200, "llm": { "api": "openai-chat",
          #|          "usage": { "input": 9007199254740991, "output": 0 } } },
          #|        { "status": 200, "llm": { "api": "openai-chat", "usage": {} } },
          #|        { "status": 200, "llm": { "stopReason": "stop", "api": "openai-chat" } },
          #|        { "status": 200, "llm": { "api": "openai-chat", "stopReason": "length" } },
          #|        { "status": 200, "llm": { "api": "openai-chat", "stopReason": "tool_calls" } },
          #|        { "status": 200, "llm": { "api": "openai-chat", "stopReason": "content_filter" } },
          #|        { "status": 200, "llm": { "api": "openai-chat", "stopReason": "function_call" } } ] },
          #|    { "id": "counts", "mock": "m",
          #|      "responses": [
          #|        { "status": 200, "llm": { "api": "openai-chat",
          #|          "usage": { "input": -1, "output": 1.5 } } },
          #|        { "status": 200, "llm": { "api": "openai-chat",
          #|          "usage": { "input": 9007199254740992, "output": "3" } } },
          #|        { "status": 200, "llm": { "api": "openai-chat",
          #|          "usage": { "input": 1, "cached": 0 } } },
          #|        { "status": 200, "llm": { "api": "openai-chat", "usage": [1, 2] } } ] },
          #|    { "id": "reasons", "mock": "m",
          #|      "responses": [
          #|        { "status": 200, "llm": { "api": "openai-chat", "stopReason": "end_turn" } },
          #|        { "status": 200, "llm": { "stopReason": "max_output_tokens", "api": "openai-chat" } },
          #|        { "status": 200, "llm": { "api": "openai-chat", "stopReason": null } },
          #|        { "status": 200, "llm": { "api": "gemini", "stopReason": "STOP" } },
          #|        { "status": 200, "llm": { "stopReason": "stop" } } ] } ] }
        ),
      ),
    ]),
    content=(
      #|a.json: /stubs/1/responses/0/llm/usage/input: must be an integer from 0 to 9007199254740991
      #|a.json: /stubs/1/responses/0/llm/usage/output: must be an integer from 0 to 9007199254740991
      #|a.json: /stubs/1/responses/1/llm/usage/input: must be an integer from 0 to 9007199254740991
      #|a.json: /stubs/1/responses/1/llm/usage/output: must be an integer from 0 to 9007199254740991
      #|a.json: /stubs/1/responses/2/llm/usage/cached: is not a known field
      #|a.json: /stubs/1/responses/3/llm/usage: must be an object
      #|a.json: /stubs/2/responses/0/llm/stopReason: must be a stop reason of openai-chat: "stop", "length", "tool_calls", "content_filter" or "function_call"
      #|a.json: /stubs/2/responses/1/llm/stopReason: must be a stop reason of openai-chat: "stop", "length", "tool_calls", "content_filter" or "function_call"
      #|a.json: /stubs/2/responses/2/llm/stopReason: must be a stop reason of openai-chat: "stop", "length", "tool_calls", "content_filter" or "function_call"
      #|a.json: /stubs/2/responses/3/llm/api: must be "openai-chat", "openai-responses" or "anthropic-messages"
      #|a.json: /stubs/2/responses/4/llm: needs "api"
    ),
  )
}

///|
test "the declaration holds the usage, 0 for a count left out, and the stop reason as written, or none to derive it" {
  let file =
    #|{ "mocks": [{ "name": "m" }],
    #|  "stubs": [
    #|    { "id": "s", "mock": "m",
    #|      "responses": [
    #|        { "status": 200, "llm": { "api": "openai-chat",
    #|          "usage": { "input": 31, "output": 18 }, "stopReason": "length" } },
    #|        { "status": 200, "llm": { "api": "openai-chat", "usage": { "output": 9 } } },
    #|        { "status": 200, "llm": { "api": "openai-chat" } },
    #|        { "status": 200, "llm": { "api": "openai-chat", "usage": { "input": 7 } } },
    #|        { "status": 200, "llm": { "api": "openai-chat", "usage": {} } } ] } ] }
  // Each count of `usage` left out is 0: "Default 0" for `input` and for
  // `output` (schema/v1/definitions.json), "both 0" for `usage` left out
  // (docs/definition-files/llm-responses.md, the table of `llm`'s fields).
  let set : @definitions.DefinitionSet = {
    files: [("a.json", @utf8.encode(file))],
    body_files: [],
  }
  guard @definitions.load(set) is Ok(snapshot) else { fail("not loaded") }
  guard snapshot.mocks[0].stubs[0].serves is Ordinary(ordinary) else {
    fail("not an ordinary Stub")
  }
  let out = []
  for weighted in ordinary.responses {
    guard weighted.response.content is Written({ body: Llm(reply, _), .. }) else {
      fail("not an LLM reply")
    }
    let declaration = reply.declaration
    let stop_reason = match declaration.stop_reason {
      Some(reason) => reason.word
      None => "derived"
    }
    out.push(
      "input \{declaration.usage.input}, output \{declaration.usage.output}, stop reason \{stop_reason}",
    )
  }
  inspect(
    out.join("\n"),
    content=(
      #|input 31, output 18, stop reason length
      #|input 0, output 9, stop reason derived
      #|input 0, output 0, stop reason derived
      #|input 7, output 0, stop reason derived
      #|input 0, output 0, stop reason derived
    ),
  )
}

///|
test "id and model are text, the empty string included; any other value is refused" {
  inspect(
    problems([
      (
        "a.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [
          #|    { "id": "ok", "mock": "m",
          #|      "response": { "status": 200,
          #|        "llm": { "api": "openai-chat", "id": "chatcmpl-test-1", "model": "test-model" } } },
          #|    { "id": "empty", "mock": "m",
          #|      "response": { "status": 200, "llm": { "api": "openai-chat", "id": "", "model": "" } } },
          #|    { "id": "id-not-text", "mock": "m",
          #|      "response": { "status": 200, "llm": { "api": "openai-chat", "id": 1 } } },
          #|    { "id": "model-not-text", "mock": "m",
          #|      "responses": [{ "status": 200, "llm": { "api": "openai-chat", "model": null } }] },
          #|    { "id": "both-not-text", "mock": "m",
          #|      "response": { "status": 200,
          #|        "llm": { "api": "openai-chat", "id": ["chatcmpl-test-1"], "model": { "name": "m" } } } } ] }
        ),
      ),
    ]),
    content=(
      #|a.json: /stubs/2/response/llm/id: must be a string
      #|a.json: /stubs/3/responses/0/llm/model: must be a string
      #|a.json: /stubs/4/response/llm/id: must be a string
      #|a.json: /stubs/4/response/llm/model: must be a string
    ),
  )
}

///|
test "chunkSize is an integer from 1 to 1,000,000, and chunks a list of at least one text in place of text" {
  // Its problems `must be an array` and
  // `must be an integer from <a> to <b>` take forms that many fields share
  // (docs/definition-files.md, "Checking a definitions directory"; the
  // use-case ledger's rows M139 and M142). The maintainer confirmed their
  // words as the code has them on 2026-12-11 (the fifty-seventh round of
  // #275's answers, point 14, #334).
  inspect(
    problems([
      (
        "a.yaml",
        (
          #|mocks: [{ name: m }]
          #|stubs:
          #|  - { id: size-1, mock: m, response: { status: 200, llm: { api: openai-chat, text: Hi, chunkSize: 1 } } }
          #|  - { id: size-max, mock: m, response: { status: 200, llm: { api: openai-chat, chunkSize: 1000000 } } }
          #|  - { id: chunks, mock: m, response: { status: 200, llm: { api: openai-chat, chunks: [Hel, "", lo] } } }
          #|  - { id: one-empty-chunk, mock: m, response: { status: 200, llm: { api: openai-chat, chunks: [""], chunkSize: 2 } } }
          #|  - { id: size-0, mock: m, response: { status: 200, llm: { api: openai-chat, chunkSize: 0 } } }
          #|  - { id: size-above, mock: m, response: { status: 200, llm: { api: openai-chat, chunkSize: 1000001 } } }
          #|  - { id: size-fraction, mock: m, response: { status: 200, llm: { api: openai-chat, chunkSize: 2.5 } } }
          #|  - { id: size-string, mock: m, response: { status: 200, llm: { api: openai-chat, chunkSize: "4" } } }
          #|  - { id: text-and-chunks, mock: m, response: { status: 200, llm: { api: openai-chat, text: Hi, chunks: [H, i] } } }
          #|  - { id: empty-text-and-chunks, mock: m, responses: [{ status: 200, llm: { api: openai-chat, text: "", chunks: [Hi] } }] }
          #|  - { id: no-chunk, mock: m, response: { status: 200, llm: { api: openai-chat, chunks: [] } } }
          #|  - { id: chunks-a-string, mock: m, response: { status: 200, llm: { api: openai-chat, chunks: Hi } } }
          #|  - { id: chunk-not-a-string, mock: m, response: { status: 200, llm: { api: openai-chat, chunks: [Hi, 1, null] } } }
        ),
      ),
    ]),
    content=(
      #|a.yaml: /stubs/4/response/llm/chunkSize: must be an integer from 1 to 1000000
      #|a.yaml: /stubs/5/response/llm/chunkSize: must be an integer from 1 to 1000000
      #|a.yaml: /stubs/6/response/llm/chunkSize: must be an integer from 1 to 1000000
      #|a.yaml: /stubs/7/response/llm/chunkSize: must be an integer from 1 to 1000000
      #|a.yaml: /stubs/8/response/llm: has "text" and "chunks"; give at most one of them
      #|a.yaml: /stubs/9/responses/0/llm: has "text" and "chunks"; give at most one of them
      #|a.yaml: /stubs/10/response/llm/chunks: must not be an empty array
      #|a.yaml: /stubs/11/response/llm/chunks: must be an array
      #|a.yaml: /stubs/12/response/llm/chunks/1: must be a string
      #|a.yaml: /stubs/12/response/llm/chunks/2: must be a string
    ),
  )
}

///|
test "the snapshot holds chunkSize, 4 when left out, and the chunks as written, with their join as the text" {
  let file =
    #|mocks: [{ name: m }]
    #|stubs:
    #|  - id: s
    #|    mock: m
    #|    responses:
    #|      - { status: 200, llm: { api: openai-chat, text: Hello } }
    #|      - { status: 200, llm: { api: openai-chat, text: Hello, chunkSize: 1 } }
    #|      - { status: 200, llm: { api: openai-chat, chunks: [Hel, "", lo], chunkSize: 9 } }
    #|      - { status: 200, llm: { api: openai-chat, chunks: [""] } }
  let set : @definitions.DefinitionSet = {
    files: [("a.yaml", @utf8.encode(file))],
    body_files: [],
  }
  guard @definitions.load(set) is Ok(snapshot) else { fail("not loaded") }
  guard snapshot.mocks[0].stubs[0].serves is Ordinary(ordinary) else {
    fail("not an ordinary Stub")
  }
  let out = []
  for weighted in ordinary.responses {
    guard weighted.response.content
      is Written({ body: Llm(reply, strings), .. }) else {
      fail("not an LLM reply as written")
    }
    let chunks = match strings.chunks {
      Some(chunks) => "[\{chunks.map(chunk => chunk.escape()).join(", ")}]"
      None => "none"
    }
    out.push(
      "chunkSize \{reply.declaration.chunk_size}, text \{strings.text.escape()}, chunks \{chunks}",
    )
  }
  inspect(
    out.join("\n"),
    content=(
      #|chunkSize 4, text "Hello", chunks none
      #|chunkSize 1, text "Hello", chunks none
      #|chunkSize 9, text "Hello", chunks ["Hel", "", "lo"]
      #|chunkSize 4, text "", chunks [""]
    ),
  )
}

///|
/// A wait of `timing` as the Definition file gives it, or `none`.
fn wait(distribution : @definitions.Distribution?) -> String {
  match distribution {
    None => "none"
    Some(Fixed(ms)) => "fixed \{ms}"
    Some(Uniform(min~, max~)) => "uniform \{min} to \{max}"
    Some(Lognormal(median~, sigma~)) =>
      "lognormal, median \{median}, sigma \{sigma}"
  }
}

///|
/// The `timing` of the `llm` of each response of the first Stub in the
/// Definition file `file`, one line per response, or the problems that
/// loading it reports.
fn llm_timings(file : String) -> String {
  let set : @definitions.DefinitionSet = {
    files: [("a.json", @utf8.encode(file))],
    body_files: [],
  }
  match @definitions.load(set) {
    Err(diagnostics) => diagnostics.map(d => d.to_string()).join("\n")
    Ok(snapshot) => {
      guard snapshot.mocks[0].stubs[0].serves is Ordinary(ordinary) else {
        return "not an ordinary Stub"
      }
      let out = []
      for i, weighted in ordinary.responses {
        guard weighted.response.content
          is (Written({ body: Llm(reply, _), .. })
          | Templated({ body: Llm(reply, _), .. })) else {
          out.push("\{i}: not an LLM reply")
          continue
        }
        out.push(
          "\{i}: first \{wait(reply.timing.first)}, interval \{wait(reply.timing.interval)}",
        )
      }
      out.join("\n")
    }
  }
}

///|
test "timing takes one distribution of the delay Fault for first and for interval, in whole milliseconds, and either may be left out" {
  inspect(
    llm_timings(
      (
        #|{ "mocks": [{ "name": "m" }],
        #|  "stubs": [{ "id": "s", "mock": "m", "responses": [
        #|    { "status": 200, "llm": { "api": "openai-chat" } },
        #|    { "status": 200, "llm": { "api": "openai-chat", "timing": {} } },
        #|    { "status": 200, "llm": { "api": "openai-chat",
        #|      "timing": { "first": { "fixed": 400 }, "interval": { "fixed": 0 } } } },
        #|    { "status": 200, "llm": { "api": "openai-chat",
        #|      "timing": { "first": { "uniform": { "min": 100, "max": 300 } } } } },
        #|    { "status": 200, "llm": { "api": "openai-chat",
        #|      "timing": { "interval": { "uniform": { "min": 15, "max": 40 } } } } },
        #|    { "status": 200, "template": true, "llm": { "api": "openai-chat",
        #|      "timing": { "first": { "lognormal": { "median": 400, "sigma": 0.5 } },
        #|        "interval": { "lognormal": { "median": 25, "sigma": 0 } } } } } ] }] }
      ),
    ),
    content=(
      #|0: first none, interval none
      #|1: first none, interval none
      #|2: first fixed 400, interval fixed 0
      #|3: first uniform 100 to 300, interval none
      #|4: first none, interval uniform 15 to 40
      #|5: first lognormal, median 400, sigma 0.5, interval lognormal, median 25, sigma 0
    ),
  )
}

///|
test "timing refuses probability, an unknown or a second distribution, a negative or fractional wait and an unknown member, as a delay does" {
  // Its problems `must be an object` and
  // `must be an integer from <a> to <b>` take forms that many fields share
  // (docs/definition-files.md, "Checking a definitions directory"; the
  // use-case ledger's rows M138 and M142). The maintainer confirmed their
  // words as the code has them on 2026-12-11 (the fifty-seventh round of
  // #275's answers, point 14, #334).
  //
  // Its waits with no distribution or more than one, and its `uniform`
  // whose `min` exceeds its `max`, get a delay's words
  // (docs/definition-files/llm-responses.md, "Timing", and
  // docs/definition-files/faults.md, "Delays"; the use-case ledger's rows
  // M144 to M146). The maintainer confirmed these words as the code has
  // them on 2026-12-11 (the fifty-seventh round of #275's answers, point
  // 14, #334).
  inspect(
    problems([
      (
        "a.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [{ "id": "s", "mock": "m", "responses": [
          #|    { "status": 200, "llm": { "api": "openai-chat",
          #|      "timing": { "first": { "fixed": 400, "probability": 0.5 } } } },
          #|    { "status": 200, "llm": { "api": "openai-chat",
          #|      "timing": { "interval": { "exponential": { "mean": 20 } } } } },
          #|    { "status": 200, "llm": { "api": "openai-chat",
          #|      "timing": { "first": { "fixed": 1, "uniform": { "min": 1, "max": 2 } } } } },
          #|    { "status": 200, "llm": { "api": "openai-chat",
          #|      "timing": { "first": { "fixed": -1 }, "interval": { "fixed": 2.5 } } } },
          #|    { "status": 200, "llm": { "api": "openai-chat",
          #|      "timing": { "interval": { "uniform": { "min": 40, "max": 15 } } } } },
          #|    { "status": 200, "llm": { "api": "openai-chat",
          #|      "timing": { "first": { "fixed": 400 }, "last": { "fixed": 0 } } } },
          #|    { "status": 200, "llm": { "api": "openai-chat", "timing": 400 } },
          #|    { "status": 200, "llm": { "api": "openai-chat",
          #|      "timing": { "first": 400 } } } ] }] }
        ),
      ),
    ]),
    content=(
      #|a.json: /stubs/0/responses/0/llm/timing/first/probability: is not a known field
      #|a.json: /stubs/0/responses/1/llm/timing/interval/exponential: is not a known field
      #|a.json: /stubs/0/responses/1/llm/timing/interval: needs one of "fixed", "uniform" and "lognormal"
      #|a.json: /stubs/0/responses/2/llm/timing/first: has "fixed" and "uniform"; give exactly one of "fixed", "uniform" and "lognormal"
      #|a.json: /stubs/0/responses/3/llm/timing/first/fixed: must be an integer from 0 to 2147483647
      #|a.json: /stubs/0/responses/3/llm/timing/interval/fixed: must be an integer from 0 to 2147483647
      #|a.json: /stubs/0/responses/4/llm/timing/interval/uniform: "min" (40) must not exceed "max" (15)
      #|a.json: /stubs/0/responses/5/llm/timing/last: is not a known field
      #|a.json: /stubs/0/responses/6/llm/timing: must be an object
      #|a.json: /stubs/0/responses/7/llm/timing/first: must be an object
    ),
  )
}

///|
test "openai-responses takes its incomplete reasons as stop reasons; a word of another API is refused at stopReason" {
  inspect(
    problems([
      (
        "a.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [
          #|    { "id": "ok", "mock": "m",
          #|      "responses": [
          #|        { "status": 200, "llm": { "api": "openai-responses", "text": "Hi",
          #|          "usage": { "input": 37, "output": 11 }, "id": "resp_test_1", "model": "test-model" } },
          #|        { "status": 200, "llm": { "api": "openai-responses", "stopReason": "max_output_tokens" } },
          #|        { "status": 200, "llm": { "stopReason": "max_messages", "api": "openai-responses" } },
          #|        { "status": 200, "llm": { "api": "openai-responses", "stopReason": "content_filter" } },
          #|        { "status": 200, "llm": { "api": "openai-responses", "stopReason": "steered" } } ] },
          #|    { "id": "chat-words", "mock": "m",
          #|      "responses": [
          #|        { "status": 200, "llm": { "api": "openai-responses", "text": "Hi", "stopReason": "stop" } },
          #|        { "status": 200, "llm": { "stopReason": "length", "api": "openai-responses" } },
          #|        { "status": 200, "llm": { "api": "openai-responses", "stopReason": "end_turn" } } ] },
          #|    { "id": "responses-word-on-chat", "mock": "m",
          #|      "response": { "status": 200,
          #|        "llm": { "api": "openai-chat", "stopReason": "max_output_tokens" } } } ] }
        ),
      ),
    ]),
    content=(
      #|a.json: /stubs/1/responses/0/llm/stopReason: must be a stop reason of openai-responses: "max_output_tokens", "max_messages", "content_filter" or "steered"
      #|a.json: /stubs/1/responses/1/llm/stopReason: must be a stop reason of openai-responses: "max_output_tokens", "max_messages", "content_filter" or "steered"
      #|a.json: /stubs/1/responses/2/llm/stopReason: must be a stop reason of openai-responses: "max_output_tokens", "max_messages", "content_filter" or "steered"
      #|a.json: /stubs/2/response/llm/stopReason: must be a stop reason of openai-chat: "stop", "length", "tool_calls", "content_filter" or "function_call"
    ),
  )
}

///|
test "a Stub without stopReason moves from openai-chat to openai-responses by changing api alone" {
  let loaded = (api : String) => {
    let file =
      $|{ "mocks": [{ "name": "m" }],
      $|  "stubs": [
      $|    { "id": "s", "mock": "m",
      $|      "response": { "status": 200, "llm": { "api": "\{api}", "text": "Hi",
      $|        "usage": { "input": 31, "output": 9 }, "id": "fixed-1", "model": "test-model" } } } ] }
    let set : @definitions.DefinitionSet = {
      files: [("a.json", @utf8.encode(file))],
      body_files: [],
    }
    guard @definitions.load(set) is Ok(snapshot) else { fail("not loaded") }
    guard snapshot.mocks[0].stubs[0].serves is Ordinary(ordinary) else {
      fail("not an ordinary Stub")
    }
    guard ordinary.responses[0].response.content
      is Written({ body: Llm({ declaration, .. }, strings), .. }) else {
      fail("not an LLM reply as written")
    }
    let stop_reason = match declaration.stop_reason {
      Some(reason) => reason.word
      None => "derived"
    }
    "\{declaration.api.name()}: input \{declaration.usage.input}, output \{declaration.usage.output}, stop reason \{stop_reason}, text \{strings.text}, id \{strings.id.unwrap_or("-")}, model \{strings.model.unwrap_or("-")}"
  }
  inspect(
    [loaded("openai-chat"), loaded("openai-responses")].join("\n"),
    content=(
      #|openai-chat: input 31, output 9, stop reason derived, text Hi, id fixed-1, model test-model
      #|openai-responses: input 31, output 9, stop reason derived, text Hi, id fixed-1, model test-model
    ),
  )
}

///|
test "anthropic-messages takes Anthropic's stop reasons; a Chat word on it is a load error at stopReason, and changing api alone moves a Stub without one" {
  inspect(
    problems([
      (
        "a.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [
          #|    { "id": "ok", "mock": "m",
          #|      "responses": [
          #|        { "status": 200, "llm": { "api": "anthropic-messages", "text": "Hello!",
          #|          "usage": { "input": 12, "output": 6 } } },
          #|        { "status": 200, "llm": { "api": "anthropic-messages", "stopReason": "end_turn" } },
          #|        { "status": 200, "llm": { "api": "anthropic-messages", "stopReason": "max_tokens" } },
          #|        { "status": 200, "llm": { "stopReason": "stop_sequence", "api": "anthropic-messages" } },
          #|        { "status": 200, "llm": { "api": "anthropic-messages", "stopReason": "tool_use" } },
          #|        { "status": 200, "llm": { "api": "anthropic-messages", "stopReason": "pause_turn" } },
          #|        { "status": 200, "llm": { "api": "anthropic-messages", "stopReason": "refusal" } },
          #|        { "status": 200, "llm": { "api": "anthropic-messages",
          #|          "stopReason": "model_context_window_exceeded" } } ] },
          #|    { "id": "reasons", "mock": "m",
          #|      "responses": [
          #|        { "status": 200, "llm": { "api": "anthropic-messages", "text": "Hi", "stopReason": "stop" } },
          #|        { "status": 200, "llm": { "stopReason": "length", "api": "anthropic-messages" } },
          #|        { "status": 200, "llm": { "api": "anthropic-messages", "stopReason": "max_output_tokens" } },
          #|        { "status": 200, "llm": { "api": "openai-chat", "stopReason": "end_turn" } },
          #|        { "status": 200, "llm": { "api": "anthropic", "stopReason": "end_turn" } } ] } ] }
        ),
      ),
    ]),
    content=(
      #|a.json: /stubs/1/responses/0/llm/stopReason: must be a stop reason of anthropic-messages: "end_turn", "max_tokens", "stop_sequence", "tool_use", "pause_turn", "refusal" or "model_context_window_exceeded"
      #|a.json: /stubs/1/responses/1/llm/stopReason: must be a stop reason of anthropic-messages: "end_turn", "max_tokens", "stop_sequence", "tool_use", "pause_turn", "refusal" or "model_context_window_exceeded"
      #|a.json: /stubs/1/responses/2/llm/stopReason: must be a stop reason of anthropic-messages: "end_turn", "max_tokens", "stop_sequence", "tool_use", "pause_turn", "refusal" or "model_context_window_exceeded"
      #|a.json: /stubs/1/responses/3/llm/stopReason: must be a stop reason of openai-chat: "stop", "length", "tool_calls", "content_filter" or "function_call"
      #|a.json: /stubs/1/responses/4/llm/api: must be "openai-chat", "openai-responses" or "anthropic-messages"
    ),
  )
}

///|
test "toolCalls is a list of calls, each with a non-empty name and arguments that are an object or a string, and an id that is text; two calls with one id are refused" {
  // Its problems `must be an object`, `must be an array`,
  // `must be a non-empty string` and `needs "<name>"` take forms that many
  // fields share (docs/definition-files.md, "Checking a definitions
  // directory"; the use-case ledger's rows M138, M139, M140 and M143). The
  // maintainer confirmed their words as the code has them on 2026-12-11
  // (the fifty-seventh round of #275's answers, point 14, #334).
  inspect(
    problems([
      (
        "a.yaml",
        (
          #|mocks: [{ name: m }]
          #|stubs:
          #|  - id: ok
          #|    mock: m
          #|    response:
          #|      status: 200
          #|      llm:
          #|        api: openai-chat
          #|        toolCalls:
          #|          - { name: get_weather, arguments: { city: Paris } }
          #|          - { name: broken, arguments: '{"city": "Par', id: call_1 }
          #|          - { name: "名前 with spaces/and.dots", arguments: "", id: "" }
          #|          - { name: get_weather, arguments: {}, id: call_2 }
          #|  - { id: none, mock: m, response: { status: 200, llm: { api: openai-chat, toolCalls: [] } } }
          #|  - id: missing
          #|    mock: m
          #|    response:
          #|      status: 200
          #|      llm: { api: openai-chat, toolCalls: [{ id: call_1 }, { name: f }, { arguments: {} }] }
          #|  - id: wrong-kinds
          #|    mock: m
          #|    responses:
          #|      - status: 200
          #|        llm:
          #|          api: openai-chat
          #|          toolCalls:
          #|            - { name: "", arguments: 1 }
          #|            - { name: 1, arguments: [1], id: 2 }
          #|            - { name: f, arguments: null, id: null }
          #|            - { name: f, arguments: true, type: function }
          #|            - f
          #|  - { id: not-a-list, mock: m, response: { status: 200, llm: { api: openai-chat, toolCalls: { name: f, arguments: {} } } } }
          #|  - id: same-id
          #|    mock: m
          #|    response:
          #|      status: 200
          #|      llm:
          #|        api: openai-chat
          #|        toolCalls:
          #|          - { name: f, arguments: {}, id: call_1 }
          #|          - { name: g, arguments: {} }
          #|          - { name: h, arguments: {}, id: call_1 }
          #|          - { name: i, arguments: {}, id: call_1 }
          #|          - { name: j, arguments: {}, id: "" }
          #|          - { name: k, arguments: {}, id: "" }
          #|  - id: same-id-in-two-replies
          #|    mock: m
          #|    responses:
          #|      - { status: 200, llm: { api: openai-chat, toolCalls: [{ name: f, arguments: {}, id: call_1 }] } }
          #|      - { status: 200, llm: { api: openai-chat, toolCalls: [{ name: f, arguments: {}, id: call_1 }] } }
        ),
      ),
    ]),
    content=(
      #|a.yaml: /stubs/2/response/llm/toolCalls/0: needs "name"
      #|a.yaml: /stubs/2/response/llm/toolCalls/0: needs "arguments"
      #|a.yaml: /stubs/2/response/llm/toolCalls/1: needs "arguments"
      #|a.yaml: /stubs/2/response/llm/toolCalls/2: needs "name"
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/0/name: must be a non-empty string
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/0/arguments: must be an object or a string
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/1/name: must be a non-empty string
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/1/arguments: must be an object or a string
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/1/id: must be a string
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/2/arguments: must be an object or a string
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/2/id: must be a string
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/3/arguments: must be an object or a string
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/3/type: is not a known field
      #|a.yaml: /stubs/3/responses/0/llm/toolCalls/4: must be an object
      #|a.yaml: /stubs/4/response/llm/toolCalls: must be an array
      #|a.yaml: /stubs/5/response/llm/toolCalls/2/id: the tool call id "call_1" is already used at a.yaml: /stubs/5/response/llm/toolCalls/0/id
      #|a.yaml: /stubs/5/response/llm/toolCalls/3/id: the tool call id "call_1" is already used at a.yaml: /stubs/5/response/llm/toolCalls/0/id
      #|a.yaml: /stubs/5/response/llm/toolCalls/5/id: the tool call id "" is already used at a.yaml: /stubs/5/response/llm/toolCalls/4/id
    ),
  )
}

///|
test "the snapshot holds each tool call in the order written, its arguments' object as compact JSON with members in the order written, and a string as written" {
  let reply_of = (name : String, file : String) => {
    let set : @definitions.DefinitionSet = {
      files: [(name, @utf8.encode(file))],
      body_files: [],
    }
    let snapshot = match @definitions.load(set) {
      Ok(snapshot) => snapshot
      Err(diagnostics) => return diagnostics.map(d => d.to_string()).join("\n")
    }
    guard snapshot.mocks[0].stubs[0].serves is Ordinary(ordinary) else {
      abort("not an ordinary Stub")
    }
    guard ordinary.responses[0].response.content
      is Written({ body: Llm(_, strings), .. }) else {
      abort("not an LLM reply as written")
    }
    strings.tool_calls
    .iter()
    .map(call => {
      let id = match call.id {
        Some(id) => id.escape()
        None => "generated"
      }
      "\{call.name.escape()}, id \{id}: \{call.arguments.escape()}"
    })
    .collect()
    .join("\n")
  }
  inspect(
    [
      reply_of(
        "a.json",
        (
          #|{ "mocks": [{ "name": "m" }],
          #|  "stubs": [{ "id": "s", "mock": "m", "response": { "status": 200,
          #|    "llm": { "api": "openai-chat", "toolCalls": [
          #|      { "name": "f", "arguments": { "z": 1.50, "a": [1e3, -0, 12345678901234567890, "é\n"], "m": {} } },
          #|      { "id": "call_1", "name": "g", "arguments": "{ \"z\": 1.50 }" } ] } } }] }
        ),
      ),
      reply_of(
        "a.yaml",
        (
          #|mocks: [{ name: m }]
          #|stubs:
          #|  - id: s
          #|    mock: m
          #|    response:
          #|      status: 200
          #|      llm:
          #|        api: openai-chat
          #|        toolCalls:
          #|          - name: f
          #|            arguments: { z: 1.50, a: [1e3, 12, true, null], s: "é\n" }
          #|          - { name: g, arguments: "not JSON", id: "" }
        ),
      ),
    ].join("\n---\n"),
    content=(
      #|"f", id generated: "{\"z\":1.5,\"a\":[1000,0,12345678901234567890,\"é\\n\"],\"m\":{}}"
      #|"g", id "call_1": "{ \"z\": 1.50 }"
      #|---
      #|"f", id generated: "{\"z\":1.5,\"a\":[1000,12,true,null],\"s\":\"é\\n\"}"
      #|"g", id "": "not JSON"
    ),
  )
}

///|
test "error gives after, type and message, or code in place of type for openai-responses, each checked with its JSON Pointer" {
  // The limit and just past it (the boundary ledger's row L69). Sources:
  // docs/definition-files/llm-errors.md, "Mid-stream errors", the bullet
  // "Counted in code points": an `after` past the end of a text as written
  // gets `is past the end of the text, which has N code points`, and "An
  // `after` above 2147483647 gets `must be an integer from 0 to
  // 2147483647` in its place"; the Schema's
  // $defs/llm/properties/error/properties/after, from 0 to 2147483647. The
  // Stub `past-the-text`'s fourth response, at 2147483647, is in the range
  // and past its text of 6 code points; its fifth, at 2147483648, gets the
  // range's words in place of the text's.
  //
  // Its problems `must be an object`, `must be a non-empty string`,
  // `must be an integer from <a> to <b>` and `needs "<name>"` take forms
  // that many fields share (docs/definition-files.md, "Checking a
  // definitions directory"; the use-case ledger's rows M138, M140, M142
  // and M143). The maintainer confirmed their words as the code has them
  // on 2026-12-11 (the fifty-seventh round of #275's answers, point 14,
  // #334).
  //
  // The Stub `wrong-member` gets `is not a field of an <api> error; give
  // "<member>" in its place`, and the first response of `values` the list
  // of the Anthropic error types (docs/definition-files/llm-errors.md,
  // "Mid-stream errors", the bullet "Per API"; the use-case ledger's rows
  // M147 and M148). The maintainer confirmed these words as the code has
  // them on 2026-12-11 (the fifty-seventh round of #275's answers, point
  // 14, #334).
  inspect(
    problems([
      (
        "a.yaml",
        (
          #|mocks: [{ name: m }]
          #|stubs:
          #|  - id: ok
          #|    mock: m
          #|    responses:
          #|      - { status: 200, llm: { api: openai-chat, text: Hello!,
          #|          error: { after: 6, type: server_error, message: Overloaded } } }
          #|      - { status: 200, llm: { error: { code: server_error, message: Overloaded },
          #|          api: openai-responses } }
          #|      - { status: 200, llm: { api: anthropic-messages, chunks: ["", Hi],
          #|          error: { after: 2, type: overloaded_error, message: Overloaded } } }
          #|      - { status: 200, llm: { api: openai-chat, toolCalls: [{ name: f, arguments: {} }],
          #|          error: { after: 0, type: x, message: "." } } }
          #|  - id: wrong-member
          #|    mock: m
          #|    responses:
          #|      - { status: 200, llm: { api: openai-chat,
          #|          error: { code: server_error, message: Overloaded } } }
          #|      - { status: 200, llm: { api: openai-responses,
          #|          error: { type: server_error, message: Overloaded } } }
          #|      - { status: 200, llm: { api: anthropic-messages,
          #|          error: { type: overloaded_error, code: overloaded_error, message: Overloaded } } }
          #|  - id: values
          #|    mock: m
          #|    responses:
          #|      - { status: 200, llm: { api: anthropic-messages,
          #|          error: { type: server_error, message: Overloaded } } }
          #|      - { status: 200, llm: { api: openai-chat, error: { type: "", message: "" } } }
          #|      - { status: 200, llm: { api: openai-responses,
          #|          error: { code: 529, message: [Overloaded], after: -1 } } }
          #|      - { status: 200, llm: { api: openai-chat,
          #|          error: { type: server_error, message: Overloaded, after: 1.5, status: 529 } } }
          #|      - { status: 200, llm: { api: openai-chat, error: {} } }
          #|      - { status: 200, llm: { api: openai-chat, error: server_error } }
          #|  - id: past-the-text
          #|    mock: m
          #|    responses:
          #|      - { status: 200, llm: { api: openai-chat, text: Hello!,
          #|          error: { after: 7, type: server_error, message: Overloaded } } }
          #|      - { status: 200, llm: { error: { after: 3, type: server_error, message: Overloaded },
          #|          api: openai-chat, chunks: ["", Hi, ""] } }
          #|      - { status: 200, llm: { api: openai-chat, toolCalls: [{ name: f, arguments: {} }],
          #|          error: { after: 1, type: server_error, message: Overloaded } } }
          #|      - { status: 200, llm: { api: openai-chat, text: Hello!,
          #|          error: { after: 2147483647, type: server_error, message: Overloaded } } }
          #|      - { status: 200, llm: { api: openai-chat, text: Hello!,
          #|          error: { after: 2147483648, type: server_error, message: Overloaded } } }
          #|  - id: no-api
          #|    mock: m
          #|    response: { status: 200, llm: { error: { code: x, message: Overloaded } } }
        ),
      ),
    ]),
    content=(
      #|a.yaml: /stubs/1/responses/0/llm/error/code: is not a field of an openai-chat error; give "type" in its place
      #|a.yaml: /stubs/1/responses/1/llm/error/type: is not a field of an openai-responses error; give "code" in its place
      #|a.yaml: /stubs/1/responses/2/llm/error/code: is not a field of an anthropic-messages error; give "type" in its place
      #|a.yaml: /stubs/2/responses/0/llm/error/type: must be an error type of anthropic-messages: "invalid_request_error", "authentication_error", "billing_error", "permission_error", "not_found_error", "conflict_error", "request_too_large", "rate_limit_error", "api_error", "timeout_error" or "overloaded_error"
      #|a.yaml: /stubs/2/responses/1/llm/error/type: must be a non-empty string
      #|a.yaml: /stubs/2/responses/1/llm/error/message: must be a non-empty string
      #|a.yaml: /stubs/2/responses/2/llm/error/code: must be a non-empty string
      #|a.yaml: /stubs/2/responses/2/llm/error/message: must be a non-empty string
      #|a.yaml: /stubs/2/responses/2/llm/error/after: must be an integer from 0 to 2147483647
      #|a.yaml: /stubs/2/responses/3/llm/error/after: must be an integer from 0 to 2147483647
      #|a.yaml: /stubs/2/responses/3/llm/error/status: is not a known field
      #|a.yaml: /stubs/2/responses/4/llm/error: needs "type"
      #|a.yaml: /stubs/2/responses/4/llm/error: needs "message"
      #|a.yaml: /stubs/2/responses/5/llm/error: must be an object
      #|a.yaml: /stubs/3/responses/0/llm/error/after: is past the end of the text, which has 6 code points
      #|a.yaml: /stubs/3/responses/1/llm/error/after: is past the end of the text, which has 2 code points
      #|a.yaml: /stubs/3/responses/2/llm/error/after: is past the end of the text, which has 0 code points
      #|a.yaml: /stubs/3/responses/3/llm/error/after: is past the end of the text, which has 6 code points
      #|a.yaml: /stubs/3/responses/4/llm/error/after: must be an integer from 0 to 2147483647
      #|a.yaml: /stubs/4/response/llm: needs "api"
    ),
  )
}

///|
test "the snapshot holds the error's after, 0 when left out, its type or code as written, and its message among the strings" {
  let file =
    #|mocks: [{ name: m }]
    #|stubs:
    #|  - id: s
    #|    mock: m
    #|    responses:
    #|      - { status: 200, llm: { api: openai-chat, text: Hello!,
    #|          error: { after: 6, type: server_error, message: Overloaded } } }
    #|      - { status: 200, llm: { api: openai-responses,
    #|          error: { message: "Rate limit reached.", code: rate_limit_exceeded } } }
    #|      - { status: 200, llm: { api: anthropic-messages, text: Hi,
    #|          error: { type: overloaded_error, message: Overloaded, after: 1 } } }
    #|      - { status: 200, llm: { api: openai-chat, text: Hello! } }
  let set : @definitions.DefinitionSet = {
    files: [("a.yaml", @utf8.encode(file))],
    body_files: [],
  }
  guard @definitions.load(set) is Ok(snapshot) else { fail("not loaded") }
  guard snapshot.mocks[0].stubs[0].serves is Ordinary(ordinary) else {
    fail("not an ordinary Stub")
  }
  let out = []
  for weighted in ordinary.responses {
    guard weighted.response.content
      is Written({ body: Llm(reply, strings), .. }) else {
      fail("not an LLM reply as written")
    }
    let error = match reply.declaration.error {
      Some(error) => "after \{error.after}, \{error.kind.text}"
      None => "no error"
    }
    out.push("\{error}, message \{strings.error_message.escape()}")
  }
  inspect(
    out.join("\n"),
    content=(
      #|after 6, server_error, message "Overloaded"
      #|after 0, rate_limit_exceeded, message "Rate limit reached."
      #|after 1, overloaded_error, message "Overloaded"
      #|no error, message ""
    ),
  )
}
