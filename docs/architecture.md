# Architecture

This document is for a person who is about to change smock. It follows a
request through the code, says what each package may import and which
rules keep the code simple, and lists [what to touch](#what-to-touch) for
each common kind of change. The [glossary](../GLOSSARY.md) defines the
terms, and [Layout](../CONTRIBUTING.md#layout) says what each package and
directory holds.

smock is a pure core with a thin edge. The core takes a request and gives
an answer, with no I/O. The edge, which is native only, carries octets,
files and the time to it:

```text
cmd/smock -> server       sockets, TLS, HTTP/1.1 and HTTP/2 loops, Admin API
              -> engine       match, state, render, Journal
                  -> definitions  Definition files to a Snapshot
                      -> template, llm, and the protocol modules
```

## From Definition files to a Snapshot

1. `defdir` reads the definitions directory into a `DefinitionSet`, names
   and bytes: `load` at the start, for `smock check` and for
   `smock render`, and `read` for a reload (`Reloader::check`,
   `server/reload.mbt`).
2. `validate` (`definitions/definitions.mbt`) parses each file
   (`parse_file`), notes the Mocks, buckets and Descriptor sets that the
   files declare, then reads the rest (`Reader::read_file`). A problem is a
   `Diagnostic`, a file, a JSON Pointer and a message, and reading goes on
   after it, so one run reports them all.
3. `File::read_stub` (`definitions/stub.mbt`) reads what every Stub has. The
   `KindReader` of the Stub's kind reads the rest: `http.mbt`, `grpc.mbt` or
   `crud.mbt`. HTTP and gRPC Stubs share `OrdinaryReader`: the request
   conditions (`conditions.mbt`, `json_condition.mbt`), the Scenario clause,
   the responses (`response.mbt`, `body.mbt`) and the writes.
4. `TemplateReader` parses every template. A response as written is rendered
   once, as soon as it is read, and keeps the result
   (`HttpTemplates::written`, `File::written_reply`).
5. `ValidSet::snapshot` makes the `Snapshot`: each Mock with its Stubs in
   matching order, its match index (`match_index.mbt`) and its gRPC Stubs by
   path. `Snapshot::warnings` (`warnings.mbt`) finds the Stubs that can
   never match.

`Engine::reload` swaps a new Snapshot in, in one step. An Ephemeral Stub
goes through the same reader (`definitions/ephemeral.mbt`).

## From the socket to the Journal

Over HTTP/1.1:

1. `MockPorts::accept` (`server/listeners.mbt`) takes the connection. On the
   TLS port, `MockPorts::serve_tls` does the handshake, and ALPN chooses
   HTTP/1.1 or HTTP/2.
2. `serve_connection` (`server/http1.mbt`) reads and feeds `@http1.Parser`.
   On the plain port, a connection that opens with HTTP/2's preface goes to
   `MockPorts::serve_http2`.
3. `H1Connection::respond` makes the engine's request (`to_engine_request`),
   and `MockPorts::decide` (`server/requests.mbt`) finds the Session and
   calls `Engine::handle`.
4. `Engine::answer` (`engine/engine.mbt`) takes the steps of every request:
   the Mock by its Host; the first Stub that matches, Ephemeral Stubs before
   the others (`engine/match.mbt`); the Scenario's move; the Near miss, when
   nothing matched (`engine/near_miss.mbt`); the decision; and the Journal
   entry, not yet committed (`Journal::entry`).
5. `decide` (`engine/decide.mbt`) makes the writes, picks a response and
   plans it (`Reply::plan`, in `engine/http.mbt` and `engine/grpc.mbt`), or
   runs a CRUD Stub's operation (`engine/crud.mbt`). `with_faults`
   (`engine/fault.mbt`) adds the delay and the connection Fault.
   `smock render` calls the same `decide`, over a store made from the sample.
6. `H1Connection::respond` writes the `ResponsePlan`, or
   `H1Connection::carry_out` does when it has a delay, a Fault or a stream.
   `MockPorts::commit` appends the entry to the Journal just before the last
   bytes, and `MockPorts::done` gives it its duration and counts the request.

Over HTTP/2, `H2Connection::serve` (`server/http2.mbt`) reads frames, and
moonhttp's `Conn` turns them into events. `H2Connection::hand`
(`server/http2_received.mbt`) handles each event. `H2Connection::respond`
(`server/http2_answers.mbt`) takes steps 3 to 6 for one stream, and
`send_answer` queues the answer as the windows allow.

A gRPC call is an HTTP/2 stream that `answer_call` (`server/grpc.mbt`)
answers. It checks the framing and takes the message out of it.
`Engine::handle_call` (`engine/grpc.mbt`) decodes the message with the Mock's
Descriptor set, goes through the same `Engine::answer`, and gives an answer
whose message is encoded. `queue_reply` frames it and adds the trailers.
A call whose Host reaches no Mock, or whose path names no unary method of its
Mock's Descriptor set, goes the same way as soon as its HEADERS arrive, without
its message (`answer_from_headers`). A call to a Mock's
built-in health or reflection service, on a method that no Stub is on, is
answered in `server` (`grpc_health.mbt`, `grpc_reflection.mbt`), and reaches
neither `Engine::answer` nor the Journal.

## What each package may import

| Package | Imports, besides core |
|---|---|
| `template` | `cookies`, `log`, `prng`, `unicode`, which import nothing of smock |
| `llm` | `template`, `prng` |
| `definitions` | `llm`, `template`, the protocol modules |
| `engine` | the packages above, the protocol modules |
| `serverparsers`, `importopenapi` | the packages above but `engine`, the protocol modules |

`scripts/check-no-io.sh` holds these packages, the protocol modules and every
other package free of I/O, but for those it names, such as `server`: they
import only each other and core, read no environment, bind no C, and build for
`wasm-gc`. It does not check the direction. An import that makes a
cycle does not compile, but only a review stops one that makes none, such as
`engine` in `importopenapi`. The time and the random numbers come in as
arguments (`now~`, `rand~`). `cmd/smock` and `server` run the engine;
`settings` imports it for its limits and defaults alone.

## The rules that keep it simple

- **One idea has one place.** Two functions that take the same steps become
  one, such as `Engine::answer` or `decide`, and what differs is passed in.
- **A kind is a variant, not a flag.** `Serves` is `Http`, `Grpc` or `Crud`,
  and each has a file in `definitions` and one in `engine`. A `match` on it
  has no catch-all, so the compiler points at each place a new kind needs.
- **A state that cannot happen cannot be written.** What one kind alone has
  is inside its variant: only a gRPC answer holds trailers (`Body::Grpc`).
- **A value as written is a template that inserts nothing.** A field has one
  type and one reader, with `template` on or off (`Content`).
- **What depends only on the Definition files is done at load**, such as
  compiling patterns and encoding a reply as written. The path of a request
  allocates as little as it can: see the comments in `Engine::answer`.
- **A function is one list of steps.** `Startup::run` (`server/server.mbt`)
  is the list of the start-up's steps. Split a long function where its steps
  part, not in the middle of one. A `match` with an arm for each case may be
  long.
- **`pub` is for another package**, or for a test of the package from outside.

## What to touch

The files are in the order to edit them. **A place in bold is easy to forget:
neither the compiler nor a plain test of the new feature points at it.** For
the others, `moon check --deny-warn --target all` or that test does.

What the table and the lists leave out:

- A change to the format of Definition files also changes
  `schema/v1/definitions.json`, with a file in `schema/v1/fixtures/valid/` and
  one in `invalid/`.
- A change to `openapi/admin.json`, or to a part of the Schema that it refers
  to, may change `e2e/golden/admin.yaml`, which `smock import-openapi` makes
  from it. **Only an e2e test shows it**, and prints the command that writes
  the file again.
- A user sees most of these changes: add an entry to `CHANGELOG.md`, and a new
  term to `GLOSSARY.md`.
- Some tests quote a whole list, such as the operators in a message or the
  settings in the help. They fail when the list grows, and change with it.

A document named without a directory is in `docs/definition-files/`, and a
file named without one is in the directory named before it.

Moving a function to another file of its package changes nothing else: its
callers do not name the file.

Four kinds of change have a list after the table:
[a request condition](#a-request-condition), [an operator](#an-operator),
[a setting of `smock serve`](#a-setting-of-smock-serve) and
[a connection Fault](#a-connection-fault).

| To add | Code | Tests | Documents and contracts |
|---|---|---|---|
| A kind of response body | `definitions/body.mbt`: `BodyTemplate`, `response_bodies`, with why a gRPC Stub cannot give it, `File::read_body` and `BodyTemplate::render`. When what it sends is neither bytes, events nor an LLM reply: `RenderedBody`, `Body` (`engine/engine.mbt`), `engine/http.mbt`, `server/http1_responses.mbt`, `server/http2_answers.mbt`. | `definitions/stub_fields_test.mbt`, `engine/responses_test.mbt`, `engine/render_test.mbt` | `responses.md`, `grpc.md` |
| A member of a response | `definitions/response.mbt`: `response_members`, with why a gRPC Stub cannot give it, or `None`, and `ResponseFields`. `definitions/http.mbt`: `HttpResponse`, `read_http_response`. `engine/http.mbt`: `plan`, with **`room`** for each header field it adds. A member of `grpc` goes in `definitions/grpc_reply.mbt` and `engine/grpc.mbt`. | `definitions/stub_fields_test.mbt`, `engine/responses_test.mbt` | `responses.md` or `grpc.md` |
| A template value, such as `host` | `template/expr.mbt`: the grammar at the top, `Root`, `Parser::reference` and **`root_names`**, or a loop variable of that name hides the value. `template/render.mbt`: `Context::reference`, and `Context::elements` when `$each` walks its values. When the request gives it: `Input` (`template/render.mbt`), `template_input` (`engine/respond.mbt`) and, when it comes through `Incoming`, **`Engine::render`**, which takes it from the sample. | `template/template_test.mbt`, `engine/template_rules_test.mbt`; a loop variable of that name in `schema/v1/fixtures/invalid-beyond-schema/` | `templates.md`: the table of names and the names that `as` cannot take. When a sample gives it, where from: `templates.md`, "Rendering a template"; `docs/commands.md`, `smock render`; `docs/migrating-from-mockoon.md`; `openapi/admin.json`, `SampleRequest`. `docs/mockoon/mapping-reference.md`, when Mockoon has it. `CHANGELOG.md`: also under Changed, since a file with such a loop variable stops loading |
| A template helper | The file of its family, such as `template/strings.mbt`: the enum, its `name`, the list of helpers, the function that gives the value. A new family: `Helper` and `families` in `template/expr.mbt`, `Context::eval` in `template/render.mbt`. | The family's test in `template`, such as `strings_test.mbt` | `template-helpers.md`; `docs/mockoon/mapping-reference.md`, when Mockoon has it |
| An LLM API | A new file in `llm` with its `Form`, its JSON body and its stream, such as `llm/chat.mbt`. `llm/api.mbt`: `Api`, `Api::form`, `apis`, or no Definition file can name it. | New files in `llm`, `engine/llm_golden_test.mbt`, `llm-sdks/` | `llm-apis.md`, `llm-errors.md` |
| An Admin API operation | `openapi/admin.json` first. `engine`: a method of `Engine` in the file of its subject, such as `engine/data.mbt`; a new way to fail is a variant of `AdminError` (`engine/admin.mbt`), answered in `Admin::refused` (`server/ephemeral.mbt`). `server`: a handler in the file of its subject, and its row in `routes` (`server/admin.mbt`). | `engine/data_admin_test.mbt` and `e2e/data_admin_test.mbt`, or those of its subject; the e2e tests check each reply against the contract | `docs/admin-api.md` |
| A metric | The struct of its subject in `server`, such as `Traffic`, `JournalMetrics`, `StateMetrics`, `ProcessMetrics` or `LogMetrics`: a field and its registration in `register`. A value that is read, not counted, also goes in `update`, which `refresh_metrics` (`server/admin.mbt`) calls before a scrape; one that the engine holds gets a field in `JournalStats` (`engine/journal.mbt`) or `StateStats` (`engine/state.mbt`) first. | `e2e/traffic_test.mbt`, `metrics_test.mbt`, `process_metrics_test.mbt` | `docs/admin-api.md` |
| A kind of Stub | `definitions/stub.mbt`: `Serves`, `WrittenStub::kind` and **the message in `OrdinaryReader::serves`**, for a Stub of no kind. A new file in `definitions` with its type and its `KindReader`, and one in `engine` with its answer. Then where the compiler points: `match_index.mbt` and `warnings.mbt` in `definitions`; `match.mbt`, `near_miss.mbt`, `decide.mbt` and `render.mbt` in `engine`. | A new test file in both packages | A new document, listed in `docs/README.md` |
| A CLI command | A new file in `settings` with its `Command` and `from_matches`. `cmd/smock/main.mbt`: `subcommands`, and the arm of its name, or the command prints the help. | A new settings test and a new e2e test | `docs/commands.md` |
| A field of the Journal entry | `engine/journal.mbt`: `JournalEntry`, `Journal::entry`, `vacated`, `to_json` and `JournalEntry::counted`, which counts it when its size varies. A value that the decision gives comes through `Decision` (`engine/decide.mbt`). | `engine/journal_test.mbt`, `engine/journal_wbtest.mbt` | `openapi/admin.json`: `JournalEntry`; `docs/admin-api.md` |

### A request condition

- `definitions/conditions.mbt`: `Conditions`, `no_conditions`,
  `request_members`, with why it makes no sense on a gRPC Stub, or `None`, and
  `File::read_conditions`.
- `definitions/warnings.mbt`: `request_shadows`.
- `engine/match.mbt`: `Incoming::meets`.
- `engine/near_miss.mbt`: `Condition`, `Condition::parts`,
  `Condition::from_body`, `Failed`, `Incoming::failed` and
  `Incoming::explain`.
- Tests: `definitions/stub_fields_test.mbt` and `warnings_test.mbt`;
  `engine/conditions_test.mbt` and `near_miss_test.mbt`.
- Documents and contracts: `matching.md` and, for gRPC Stubs, `grpc.md`;
  `openapi/admin.json`, the names of a `FailedCondition`.

### An operator

- `definitions/json_condition.mbt`: `Expected`, `Operator`, `json_operators`,
  `read_json_operator`, `contains` and `missing_meets`.
- `definitions/conditions.mbt`: `read_value_condition`; when it is also for
  values outside `json`, `ValueCondition`, `ValueTest` and `value_operators`
  too.
- `definitions/grpc_conditions.mbt`: `unpadded_condition` and
  `ConditionCheck::operator_condition`.
- `engine`, when it is also for values outside `json`: `near_miss.mbt`,
  `match.mbt`, `cookies.mbt` and `decide.mbt`.
- Tests: `operators_test.mbt` and `json_operators_test.mbt`, in `definitions`
  and in `engine`; `definitions/grpc_conditions_test.mbt`.
- Documents: `matching.md`.

### A setting of `smock serve`

- `settings/serve.mbt`: a field of `ServeSettings`, its value in `unread`, and
  its row in `serve_settings`.
- Where it is used: most often `Startup::new` or `Startup::mock_ports` in
  `server/server.mbt`.
- When it changes how files load, it is a field of `LoadingSettings` and a row
  of `loading_settings` (`settings/loading.mbt`) instead. It is used where the
  files load: `load_definitions` (`cmd/smock/main.mbt`), and
  `Startup::load_definitions` and `Startup::reloader` (`server/server.mbt`).
- Tests: `settings/serve_values_test.mbt` or `serve_ranges_test.mbt`;
  `e2e/settings_test.mbt`, for the help.
- Documents: `docs/running.md`; `docs/commands.md`, when `smock check` takes
  it; `charts/smock/`, only when the chart sets it itself.

### A connection Fault

- `definitions/faults.mbt`: `ConnectionKind`, `name` and `connection_kinds`.
- `engine/journal.mbt`: the status in `Journal::entry`.
- `server`: `H1Connection::carry_out`, `MockoonLines::transaction_line` and
  `send_answer`, which says what goes out over HTTP/2: the whole answer, a part
  or nothing.
- Tests: `definitions/fault_fields_test.mbt`, `engine/faults_test.mbt`;
  `e2e/faults_test.mbt`, `http2_faults_test.mbt` and `grpc_faults_test.mbt`.
- Documents and contracts: `faults.md`; `openapi/admin.json`, the `fault` of a
  `JournalEntry`.
