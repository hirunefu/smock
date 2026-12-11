// The checks of the file before it is written. Converting a document
// cannot pass the bound without a document of many megabytes, and cannot
// fail the self-check unless smock has a bug, so these tests give the
// checks a file of their own.

///|
/// An OpenAPI 3.1 document with nothing in it, for the checks of the file,
/// which do not read it.
fn no_document() -> Document {
  { top: {}, openapi: "3.1.0", title: "", info_version: "", prefix: "", }
}

///|
/// The problems that checking `text` as the file gives, with the bound
/// `max_bytes`, one per line, then whether it passed.
fn checked(
  text : String,
  max_bytes~ : Int32 = max_file_bytes,
  output~ : String = "defs/m.json",
  declare_mock~ : Bool = true,
) -> String {
  let conversion = in_memory(
    Options(root="api.json", mock="m", output~, declare_mock~),
    no_document(),
  )
  let passed = conversion.checked(@utf8.encode(text), max_bytes~)
  let lines = conversion.report.problems().map(problem => problem.to_string())
  lines.push("passed: \{passed}")
  lines.join("\n")
}

///|
test "a file above the bound is an error with the file that gives its size" {
  inspect(
    checked("{ \"version\": 1 }\n", max_bytes=16),
    content=(
      #|defs/m.json: the file would be 17 bytes, more than 16 bytes
      #|passed: false
    ),
  )
  inspect(checked("{ \"version\": 1 }\n", max_bytes=17), content="passed: true")
  inspect(size_text(max_file_bytes), content="64 MiB")
  // The file of the imported operations keeps to the bound that
  // Conversion::file is given, max_file_bytes unless one is: "The file is
  // at most 64 MiB. A larger output is an error that gives its size, and
  // nothing is written" (the guide's Limits), and "Problems with
  // `--output` come first, named by `--output` as given, with no pointer"
  // (the guide's Problems and exit codes). A file of 64 MiB is more than
  // a test may build, so, as #275's fifty-seventh round asked, the bound
  // is set at the size of a file of one operation, which is then written,
  // and at one byte less, where it is an error and nothing is written.
  let stub : Stub = {
    id: "m.a.200",
    meth: "GET",
    path: Exact("/a"),
    response: "200",
    status: 200,
    selected: false,
    example: None,
    named: false,
    cut: false,
    payload: no_payload,
    headers: [],
  }
  let imported : Array[Imported] = [
    {
      key: "/a",
      summary: "",
      deprecated: false,
      segments: [Literal, Literal],
      stubs: [stub],
    },
  ]
  let conversion = () => {
    in_memory(
      Options(root="api.json", mock="m", output="defs/m.json"),
      no_document(),
    )
  }
  guard conversion().file(imported) is Converted(file~, ..) else {
    fail("the file of one operation is written under the default bound")
  }
  let size = file.length()
  let shown = (outcome : Outcome) => {
    match outcome {
      Converted(file=written, ..) =>
        "written, the same file: \{written == file}"
      Failed(problems) =>
        problems
        .map(problem => {
          match problem {
            Error(error) =>
              "error with \{error.file}, pointer \{error.pointer.escape()}, gives its size: \{error.message.contains("\{size} bytes")}"
            Warning(warning) => "warning with \{warning.file}"
          }
        })
        .join("\n")
      Needs(_) => "needs documents"
    }
  }
  inspect(
    [
      shown(conversion().file(imported, max_bytes=size)),
      shown(conversion().file(imported, max_bytes=size - 1)),
    ].join("\n"),
    content=(
      #|written, the same file: true
      #|error with defs/m.json, pointer "", gives its size: true
    ),
  )
}

///|
test "messages write counts in groups of three digits" {
  inspect(
    [0, 7, 999, max_documents, 12345, 1234567].map(count_text).join(" "),
    content=(
      #|0 7 999 1,000 12,345 1,234,567
    ),
  )
}

///|
test "a file that would not load, or would give a warning, is an error with the file, with no pointer, that calls it a smock bug and names where the problem is" {
  inspect(
    checked(
      (
        #|{ "version": 1, "stubs": [{ "id": "a", "mock": "m", "response": { "status": 99 } }] }
      ),
    ),
    content=(
      #|defs/m.json: smock bug: the file would not load: defs/m.json: /stubs/0/response/status: must be an integer from 200 to 599
      #|defs/m.json: smock bug: the file would not load: defs/m.json: /stubs/0/mock: no file declares the Mock "m"
      #|passed: false
    ),
  )
  inspect(
    checked(
      (
        #|{ "version": 1, "mocks": [{ "name": "m" }], "stubs": [
        #|  { "id": "a", "mock": "m", "request": { "path": "/a" }, "response": { "status": 200 } },
        #|  { "id": "b", "mock": "m", "request": { "path": "/a" }, "response": { "status": 200 } } ] }
      ),
    ),
    content=(
      #|defs/m.json: smock bug: the file would give the warning: defs/m.json: /stubs/1: warning: the Stub "b" can never match: the Stub "a" at defs/m.json: /stubs/0 is tried first and matches every request this one would
      #|passed: false
    ),
  )
  // The file of the imported operations goes through the same check before
  // it is written: "If not, nothing is written, and the message calls it a
  // smock bug" (the guide's Problems and exit codes), and a problem with
  // the output is named by it, with no pointer. An operation of the test's
  // own, whose Stub answers the status 99, which no conversion gives,
  // stands for such a bug.
  let conversion = in_memory(
    Options(root="api.json", mock="m", output="defs/m.json"),
    no_document(),
  )
  let stub : Stub = {
    id: "m.a.200",
    meth: "GET",
    path: Exact("/a"),
    response: "200",
    status: 99,
    selected: false,
    example: None,
    named: false,
    cut: false,
    payload: no_payload,
    headers: [],
  }
  let outcome = conversion.file([
    {
      key: "/a",
      summary: "",
      deprecated: false,
      segments: [Literal, Literal],
      stubs: [stub],
    },
  ])
  let shown = match outcome {
    Failed(problems) =>
      problems
      .map(problem => {
        match problem {
          Error(error) =>
            "error with \{error.file}, pointer \{error.pointer.escape()}, a smock bug: \{error.message.has_prefix("smock bug: ")}"
          Warning(warning) => "warning with \{warning.file}"
        }
      })
      .join("\n")
    Converted(..) => "written"
    Needs(_) => "needs documents"
  }
  inspect(
    shown,
    content=(
      #|error with defs/m.json, pointer "", a smock bug: true
    ),
  )
}

///|
test "problems with the file come before the document's" {
  let conversion = in_memory(
    Options(root="api.json", mock="m", output="defs/m.json"),
    no_document(),
  )
  conversion.warning_at(Place::root("/webhooks"), "webhooks are not imported")
  conversion.report.end_document()
  conversion.error_at(
    Place::root("/paths/~1a/get/operationId"),
    "must be a non-empty string",
  )
  let _ = conversion.checked(b"{ \"version\": 1 }\n", max_bytes=16)
  conversion.late_document_warning(
    Place::root("/paths"),
    "there is no operation to import",
  )
  inspect(
    conversion.report.problems().map(problem => problem.to_string()).join("\n"),
    content=(
      #|defs/m.json: the file would be 17 bytes, more than 16 bytes
      #|api.json: /webhooks: warning: webhooks are not imported
      #|api.json: /paths: warning: there is no operation to import
      #|api.json: /paths/~1a/get/operationId: must be a non-empty string
    ),
  )
}

///|
test "a file the YAML writer cannot write is an error with the file, with no pointer, that calls it a smock bug" {
  let conversion = in_memory(
    Options(root="api.json", mock="m", output="defs/m.yaml"),
    no_document(),
  )
  let file : Json = {
    "version": 1,
    "stubs": [{ "id": Json::number(0.0 / 0.0) }],
  }
  assert_true(conversion.yaml_file(file, []) is None)
  inspect(
    conversion.report.problems().map(problem => problem.to_string()).join("\n"),
    content=(
      #|defs/m.yaml: smock bug: the file cannot be written as YAML at /stubs/0/id: a number must be finite, or keep the text it was read from
    ),
  )
  // So is the file of the imported operations: Conversion::file writes it
  // with yaml_file when the output's name ends in `.yaml` (its doc
  // comment), and yaml_file gives `None` "after reporting why the writer
  // could not write it, which is a smock bug" (its doc comment). Then
  // nothing is written, as when the self-check fails: "nothing is written,
  // and the message calls it a smock bug" (the guide's Problems and exit
  // codes), and "Problems with `--output` come first, named by `--output`
  // as given, with no pointer" (the same section). An operation of the
  // test's own, whose Stub answers a JSON body of a number that is not
  // finite, which no conversion gives, stands for such a bug.
  let conversion = in_memory(
    Options(root="api.json", mock="m", output="defs/m.yaml"),
    no_document(),
  )
  let stub : Stub = {
    id: "m.a.200",
    meth: "GET",
    path: Exact("/a"),
    response: "200",
    status: 200,
    selected: false,
    example: None,
    named: false,
    cut: false,
    payload: { content_type: None, body: JsonValue(Json::number(0.0 / 0.0)), },
    headers: [],
  }
  let outcome = conversion.file([
    {
      key: "/a",
      summary: "",
      deprecated: false,
      segments: [Literal, Literal],
      stubs: [stub],
    },
  ])
  let shown = match outcome {
    Failed(problems) =>
      problems
      .map(problem => {
        match problem {
          Error(error) =>
            "error with \{error.file}, pointer \{error.pointer.escape()}, a smock bug: \{error.message.has_prefix("smock bug: ")}"
          Warning(warning) => "warning with \{warning.file}"
        }
      })
      .join("\n")
    Converted(..) => "written"
    Needs(_) => "needs documents"
  }
  inspect(
    shown,
    content=(
      #|error with defs/m.yaml, pointer "", a smock bug: true
    ),
  )
}

///|
test "a YAML file is checked as YAML, by its name" {
  inspect(
    checked(
      (
        #|# A comment.
        #|version: 1
        #|mocks:
        #|  - name: m
        #|stubs:
        #|  - id: a
        #|    mock: m
        #|    response:
        #|      status: "200"
      ),
      output="defs/m.yaml",
    ),
    content=(
      #|defs/m.yaml: smock bug: the file would not load: defs/m.yaml: /stubs/0/response/status: must be an integer from 200 to 599
      #|passed: false
    ),
  )
}

///|
test "a file that does not declare its Mock is checked with a stand-in that declares it, so its Stubs load, and a file that declares it all the same fails; a problem in the stand-in names the stand-in" {
  let stubs =
    #|"stubs": [{ "id": "a", "mock": "m", "response": { "status": 200 } }]
  inspect(
    checked("{ \"version\": 1, \{stubs} }", declare_mock=false),
    content="passed: true",
  )
  inspect(
    checked(
      "{ \"version\": 1, \"mocks\": [{ \"name\": \"m\" }], \{stubs} }",
      declare_mock=false,
    ),
    content=(
      #|defs/m.json: smock bug: the file would not load: defs/m.json.mock.json: /mocks/0/name: the Mock name "m" is already declared at defs/m.json: /mocks/0/name
      #|passed: false
    ),
  )
}
