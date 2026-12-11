// Tests of the size bound of LLM responses at load: an `llm` as written
// is encoded as the JSON reply and as a stream, and either one over 1 MiB
// is a load error at the `llm` field.

///|
/// A Definition file whose Stubs give, in order, the responses
/// `responses`, each a JSON object.
fn stubs_answering(responses : Array[String]) -> String {
  let stubs = []
  for i, response in responses {
    stubs.push(
      "{ \"id\": \"s\{i}\", \"mock\": \"m\", \"responses\": [{ \"status\": 429 }, \{response}] }",
    )
  }
  "{ \"mocks\": [{ \"name\": \"m\" }], \"stubs\": [\{stubs.join(", ")}] }"
}

///|
test "an llm as written whose JSON reply or stream passes 1 MiB is a load error at llm; a templated one is checked for each request" {
  // Its problems `must be an integer from <a> to <b>` take a form that
  // many fields share (docs/definition-files.md, "Checking a definitions
  // directory"; the use-case ledger's row M142). The maintainer confirmed
  // its words as the code has them on 2026-12-11 (the fifty-seventh round
  // of #275's answers, point 14, #334).
  let text = (length : Int32) => Json::string("a".repeat(length)).stringify()
  inspect(
    problems([
      (
        "a.json",
        stubs_answering([
          "{ \"status\": 200, \"llm\": { \"api\": \"openai-chat\", \"text\": \{text(6_000)} } }",
          "{ \"status\": 200, \"llm\": { \"api\": \"openai-chat\", \"text\": \{text(6_000)}, \"chunkSize\": 1 } }",
          "{ \"status\": 200, \"llm\": { \"api\": \"anthropic-messages\", \"text\": \{text(1_048_576)} } }",
          "{ \"status\": 200, \"template\": true, \"llm\": { \"api\": \"openai-chat\", \"text\": \{text(6_000)}, \"chunkSize\": 1 } }",
        ]),
      ),
    ]),
    content=(
      #|a.json: /stubs/1/responses/1/llm: the reply takes more than 1 MiB as a stream
      #|a.json: /stubs/2/responses/1/llm: the reply takes more than 1 MiB as a JSON body and as a stream
    ),
  )
  // A count of `usage` with a problem of its own is 0 for the size bound
  // (docs/definition-files/llm-responses.md, after its list of load
  // errors), as a count left out is. The maintainer confirmed this as the
  // code has it on 2026-12-05 (the fifty-fourth round of #275's answers,
  // point 35, #471). Each Stub's stream passes the bound. With 1,048,053
  // a's and an input count of 9, the JSON reply takes 1 MiB at most (the
  // first Stub, whose output is left out); an output of 1 makes its total
  // 10, one byte longer, and the JSON reply passes the bound (the second).
  // An output that is no count is 0, as the first Stub's is (the third).
  let usage = (output : String) => {
    "{ \"status\": 200, \"llm\": { \"api\": \"openai-chat\", \"text\": \{text(1_048_053)}, \"usage\": { \"input\": 9\{output} } } }"
  }
  inspect(
    problems([
      (
        "a.json",
        stubs_answering([
          usage(""),
          usage(", \"output\": 1"),
          usage(", \"output\": \"x\""),
        ]),
      ),
    ]),
    content=(
      #|a.json: /stubs/0/responses/1/llm: the reply takes more than 1 MiB as a stream
      #|a.json: /stubs/1/responses/1/llm: the reply takes more than 1 MiB as a JSON body and as a stream
      #|a.json: /stubs/2/responses/1/llm/usage/output: must be an integer from 0 to 9007199254740991
      #|a.json: /stubs/2/responses/1/llm: the reply takes more than 1 MiB as a stream
    ),
  )
}

///|
test "a declared error ends the stream early, so the JSON reply as written can pass 1 MiB alone and be the load error, and a long stream cut early loads" {
  let text = (length : Int32) => Json::string("a".repeat(length)).stringify()
  let error = (after : Int32) => {
    "\"error\": { \"after\": \{after}, \"type\": \"server_error\", \"message\": \"Overloaded\" }"
  }
  inspect(
    problems([
      (
        "a.json",
        stubs_answering([
          "{ \"status\": 200, \"llm\": { \"api\": \"openai-chat\", \"text\": \{text(1_048_576)}, \{error(0)} } }",
          "{ \"status\": 200, \"llm\": { \"api\": \"openai-chat\", \"text\": \{text(6_000)}, \"chunkSize\": 1, \{error(10)} } }",
        ]),
      ),
    ]),
    content=(
      #|a.json: /stubs/0/responses/1/llm: the reply takes more than 1 MiB as a JSON body
    ),
  )
  // An error with a problem of its own counts as left out in the other
  // checks, so it ends no stream early (docs/definition-files/
  // llm-responses.md, after its list of load errors). The maintainer
  // confirmed this as the code has it on 2026-12-05 (the fifty-fourth round
  // of #275's answers, point 35, #471). A text of 19,401 a's takes more
  // than 1 MiB as an openai-chat stream (the first Stub). An error after
  // the whole text ends that stream early, without its closing events, and
  // it loads (the second). An error whose `after` is past the end of the
  // text has a problem of its own, so the reply is counted as the first
  // Stub's is, without the error (the third).
  inspect(
    problems([
      (
        "a.json",
        stubs_answering([
          "{ \"status\": 200, \"llm\": { \"api\": \"openai-chat\", \"text\": \{text(19_401)} } }",
          "{ \"status\": 200, \"llm\": { \"api\": \"openai-chat\", \"text\": \{text(19_401)}, \{error(19_401)} } }",
          "{ \"status\": 200, \"llm\": { \"api\": \"openai-chat\", \"text\": \{text(19_401)}, \{error(19_402)} } }",
        ]),
      ),
    ]),
    content=(
      #|a.json: /stubs/0/responses/1/llm: the reply takes more than 1 MiB as a stream
      #|a.json: /stubs/2/responses/1/llm/error/after: is past the end of the text, which has 19401 code points
      #|a.json: /stubs/2/responses/1/llm: the reply takes more than 1 MiB as a stream
    ),
  )
}
