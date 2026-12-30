# E2e tests and the tests in the process that check the same

This file is temporary: it is deleted before its branch reaches main
(#564). For each e2e test of the files below, it says whether a test in
the process checks the same, for the person who checks that before the
e2e test goes. No e2e test has been removed or cut yet.

How to read a row:

- **stays**: the reason follows: a socket, a process, TLS, the clock, the
  octets on the wire, an exit status, the log stream, the Admin API's
  routing, authentication or contract, or "the test that keeps ... wired":
  the one that shows a documented feature from end to end. The package
  server is native only, so what only server does has no test in the
  process. "Could be cut to" says which part would be enough, since the
  tests named there have the rest; "could go" names the e2e test that shows
  the same.
- **covered**: the tests named check every assertion of the e2e test, some
  of them after an addition, which the row says. "Wire" names a test that
  stays and takes the same path through the socket or the process.
- **moved**: the test named was written for this row.
- A test is given by its file and the start of its name, which no other test
  of that file has. "responses 4" is row 4 of the section responses, and the
  rows have the order of the file.

"Lines that could go" counts the covered and the moved tests, with the
helpers of their file that nothing else uses; it counts no cut. The three
tests that "could go" for another e2e test would add 72 lines, and
`writes_response_and_error` in e2e/harness_test.mbt 12.

| File | Tests | Stays | Covered | Moved | Lines | Lines that could go |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| responses | 9 | 3 | 6 | 0 | 395 | 221 |
| sse | 6 | 6 | 0 | 0 | 371 | 0 |
| llm | 6 | 0 | 6 | 0 | 421 | 421 |
| llm_timing | 3 | 3 | 0 | 0 | 189 | 0 |
| llm_conversation | 1 | 1 | 0 | 0 | 308 | 0 |
| patterns | 5 | 1 | 4 | 0 | 157 | 122 |
| host | 5 | 1 | 4 | 0 | 197 | 155 |
| templates | 4 | 1 | 3 | 0 | 273 | 151 |
| template_env | 4 | 3 | 1 | 0 | 184 | 39 |
| scenarios | 3 | 1 | 2 | 0 | 152 | 85 |
| crud | 4 | 1 | 3 | 0 | 375 | 197 |
| variables | 2 | 2 | 0 | 0 | 106 | 0 |
| state_bound | 2 | 2 | 0 | 0 | 120 | 0 |
| range | 2 | 1 | 1 | 0 | 85 | 26 |
| near_miss | 2 | 0 | 2 | 0 | 87 | 87 |
| xml | 1 | 1 | 0 | 0 | 83 | 0 |
| operators | 1 | 0 | 1 | 0 | 110 | 110 |
| form | 1 | 1 | 0 | 0 | 111 | 0 |
| cookies | 1 | 1 | 0 | 0 | 73 | 0 |
| faults | 11 | 9 | 2 | 0 | 406 | 57 |
| sessions | 7 | 5 | 2 | 0 | 435 | 77 |
| directory | 3 | 3 | 0 | 0 | 154 | 0 |
| date | 3 | 3 | 0 | 0 | 236 | 0 |
| descriptor_set | 9 | 1 | 6 | 2 | 275 | 238 |
| render | 17 | 11 | 4 | 2 | 1144 | 347 |
| check | 12 | 10 | 1 | 1 | 420 | 83 |
| framing | 3 | 3 | 0 | 0 | 270 | 0 |
| All | 127 | 74 | 48 | 5 | 7137 | 2416 |

## The e2e test that shows each documented feature

| Document | Feature | E2e test that stays |
| --- | --- | --- |
| docs/definition-files.md | Hosts, the Default Mock | host 1, responses 1 |
| | YAML | directory 2, e2e/serve_test.mbt `smock serve answers a request that matches a Stub declared ...` |
| | reloading | e2e/reload_test.mbt `adding, editing, renaming or removing ...`, e2e/reload_test.mbt `an invalid set keeps the current one ...` |
| | checking, warnings | check 1, 2 and 4 |
| docs/definition-files/matching.md | method, path, query, headers, body; the Near miss | responses 1 |
| | patterns | patterns 1 |
| | `$not`; `$exists`, in a `json` condition | cookies 1; e2e/grpc_collections_test.mbt `a oneof member is journaled only when ...` |
| | cookies, forms, XML | cookies 1, form 1, xml 1 |
| | `noMatch.headers` | date 3 |
| | unmatched requests | e2e/verify_test.mbt `the unmatched requests list the calling ...` |
| docs/definition-files/responses.md | static responses, body files, array headers | responses 1, 2 and 3 |
| | ranges | range 1 |
| | Server-Sent Events | sse 1 to 6 |
| | several responses | render 14, e2e/http2_responses_test.mbt `h2c: templates, a body file and weighted ...` |
| docs/definition-files/faults.md | delays, connection Faults, seeds | faults 1 to 10 without 5 |
| docs/definition-files/scenarios.md | Scenarios | scenarios 1 |
| docs/definition-files/templates.md | templates, render errors | templates 3 |
| | environment variables | template_env 1 |
| docs/definition-files/variables.md | Variables, their reset | variables 1 and 2, e2e/variable_admin_test.mbt `over the authenticated Admin API, a test ...` |
| | the state bound | state_bound 1 and 2 |
| docs/definition-files/crud-stubs.md | CRUD Stubs, `crud.headers` | crud 4 |
| docs/definition-files/data-buckets.md | `dataWrites`, Session copies | crud 4, e2e/data_admin_test.mbt `over the authenticated Admin API, a test ...` |
| docs/definition-files/llm-*.md | LLM replies, tool calls, timing | llm_conversation 1, llm_timing 1 to 3 |
| docs/definition-files/grpc.md | Descriptor sets | descriptor_set 5, e2e/grpc_sets_test.mbt `two Mocks whose sets define one package ...` |
| docs/commands.md | `check`, `render` | check 1, render 1 |
| docs/admin-api.md | Ephemeral Stubs, reset | sessions 1 and 4 |
| | rendering a Stub | render 4 and 6 |
| docs/running.md | settings, body-file subdirectory, Session header | e2e/settings_test.mbt `every serve setting is a flag with a ...`, responses 3, sessions 7 |
| | limits, framing | framing 1 to 3 |
| | the `Date` header | date 1 to 3 |

## responses

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock serve answers from a body file, matches ...` | a static Stub end to end: a body file from disk, exact and json conditions, the reason phrases, the Mock's no-match status with its Near miss | stays | the test that keeps static responses and body files wired; octets |
| 2 | `smock serve sends a header given an array ...` | one field line per value of an array header, in order | stays | octets: no other test shows a repeated field line over HTTP/1.1. The plan's fields are engine/responses_test.mbt `a header given an array is sent once ...`. Could go if responses 1 gave one header an array |
| 3 | `smock serve reads body files from the body-file ...` | `--body-file-dir` for `smock serve` | stays | setting of the process, file system; its values are settings/serve_values_test.mbt `values: --body-file-dir, by its flag ...` |
| 4 | `a missing body file or a body-file path that ...` | a missing body file and a path that leaves the subdirectory, in the log and in `smock check` | covered | definitions/stub_fields_test.mbt `a body file is named by a path relative ...`, definitions/stub_fields_test.mbt `a body-file path that would leave the ...`. Wire: e2e/serve_test.mbt `with an invalid definition set, smock ...`, check 4 |
| 5 | `two header names in a response that differ ...` | two header names that differ only in case | covered | definitions/definitions_test.mbt `two names in a response's headers that ...`, definitions/definitions_test.mbt `names that differ only in case, and names ...`. Wire: as responses 4 |
| 6 | `an empty header array and an array for Content-Type ...` | an empty header array, an array for Content-Type | covered | definitions/definitions_test.mbt `a header given an array must be a non-empty ...`. Wire: as responses 4 |
| 7 | `a Smock-Mock response header stops smock ...` | `Smock-Mock` given by a Stub | covered | definitions/definitions_test.mbt `Smock-Mock, in any case, is set by smock ...`. Wire: as responses 4 |
| 8 | `a cross-origin request that no Stub matches ...` | `noMatch.headers` on a no-match, not on a match, beside a preflight Stub | covered | engine/responses_test.mbt `a Mock's noMatch.headers are sent, untemplated, ...`, to which the preflight Stub was added; 204 without Content-Length: http1/response_test.mbt `204 and 304 responses have neither Content-Length ...`. Wire: date 3 sends a `noMatch` header |
| 9 | `a noMatch header that smock sets stops smock ...` | `Content-Type` and `Smock-Near-Miss` in `noMatch.headers` | covered | definitions/stub_fields_test.mbt `a Mock's noMatch.headers follow the rules ...`. Wire: as responses 4 |

## sse

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `an events Stub streams to a real HTTP/1.1 ...` | a stream to a real HTTP/1.1 client, each event after its delay | stays | the test that keeps Server-Sent Events wired; socket, clock |
| 2 | `an events Stub streams to an HTTP/1.0 client ...` | a stream to HTTP/1.0, unframed, ended by the close | stays | socket, clock, both ports |
| 3 | `an events Stub with an empty list sends its ...` | an empty event list: the head, then the end of the stream | stays | socket: the connection carries on, or closes |
| 4 | `while a stream waits for an event's delay, ...` | other connections are answered while a stream waits | stays | socket, clock |
| 5 | `a client that closes the connection mid-stream ...` | a client that leaves mid-stream | stays | socket |
| 6 | `a response to HEAD from an events Stub is ...` | HEAD of an events Stub: the head at once, its Journal entry, the next request | stays | socket, clock |

## llm

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `POST /v1/chat/completions to an llm Stub ...` | one chat.completion body, UTF-8 text, a generated request id | covered | engine/llm_test.mbt `an llm Stub answers with one chat.completion ...`, llm/chat_test.mbt `the content is the text, in UTF-8 as ...`. Wire: llm_conversation 1 |
| 2 | `stream: true over HTTP/1.1 gets the chunks ...` | the chunks as a chunked stream with `[DONE]`; the next request's ids are the seed's next | covered | engine/llm_stream_test.mbt `a request whose JSON body has stream: ...`, llm/chat_stream_test.mbt `pieces hold 4 code points, the last one ...` (this text), engine/llm_ids_test.mbt `with fault.seed, the n-th request a Stub ...`, http1/sse_test.mbt `a streamed response to HTTP/1.1 is chunked: ...`. Wire: llm_conversation 1, sse 1 and 3 |
| 3 | `stream: true over HTTP/1.0 gets the chunks ...` | the same stream to HTTP/1.0, unframed | covered | engine/llm_stream_test.mbt `a request whose JSON body has stream: ...`, http1/sse_test.mbt `a streamed response to HTTP/1.0 is never ...`. Wire: sse 2 |
| 4 | `a partial Fault sends the first half of the ...` | a partial Fault on the stream and on the JSON reply | covered | engine/llm_stream_test.mbt `with a partial Fault and a delay, the ...`. Half the events and half the body, whatever made them: faults 6 and 7 |
| 5 | `smock render and the Admin render operation ...` | render of a stream with its waits and of the JSON reply, for a given time and seed | covered | engine/llm_render_test.mbt `render shows a streamed sample's events, ...`, engine/llm_render_test.mbt `the same seed renders the same ids and ...`, engine/llm_stream_test.mbt `render shows the events for a sample ...`, engine/llm_timing_test.mbt `render shows each event with the wait ...` (the waits 824, 27, 20, 38). That the command and the Admin API agree: render 4 |
| 6 | `over the Admin API, an Ephemeral Stub takes ...` | Ephemeral Stubs with `llm` in `response` and `responses`: listed as given, answering | covered | engine/llm_render_test.mbt `an Ephemeral Stub takes llm in response ...`, engine/llm_ids_test.mbt `id fixes the reply's id in the JSON reply ...`, engine/llm_ids_test.mbt `a Stub's own x-request-id, in any case, ...`, engine/llm_stream_test.mbt `the JSON reply carries the Stub's usage ...`, engine/llm_timing_test.mbt `a JSON reply is planned whole, with no ...`. Wire: sessions 1 |

## llm_timing

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over a real socket, the head and the opening ...` | the waits of a paced stream | stays | socket, clock |
| 2 | `a client that leaves mid-stream ends the ...` | a client that leaves mid-stream, and its Journal entry | stays | socket |
| 3 | `on SIGTERM, a drain waits for a stream in ...` | a drain waits for a stream | stays | process, signal, exit status, clock |

## llm_conversation

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the spec's example over real sockets: the ...` | an agent's two requests: tool call, `$last`, templated text, the same ids and waits on a second run | stays | the test that keeps LLM responses wired; process, clock |

## patterns

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock serve answers a request whose path ...` | a path pattern matches as a whole | stays | the test that keeps patterns wired |
| 2 | `smock check reports a pattern that does not ...` | patterns that do not compile, on the path and on a header, in `smock check` | covered | definitions/stub_fields_test.mbt `a pattern that does not compile is a ...`, to which the header's pattern was added; definitions/stub_fields_test.mbt `a pattern with syntax outside smock's ...`. Wire: check 4 |
| 3 | `smock serve exits with status 1 at startup ...` | the same in the log of `smock serve` | covered | as patterns 2. Wire: e2e/serve_test.mbt `with an invalid definition set, smock ...` |
| 4 | `smock serve matches a pattern on a member ...` | a pattern on a member of a JSON body; the pattern object itself as a body does not match | covered | engine/patterns_test.mbt `an object whose only member is a pattern, ...`, engine/near_miss_test.mbt `a json condition with a pattern fails ...`. Wire: patterns 1 |
| 5 | `smock check reports a pattern inside a json ...` | a pattern in a `json` array that does not compile | covered | definitions/stub_fields_test.mbt `a pattern object in a json condition ...`, engine/ephemeral_test.mbt `an Ephemeral Stub's json condition may ...` (`missing closing ]`). Wire: check 4 |

## host

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `requests reach the Mock whose Hosts include ...` | Hosts by case, port, trailing dot and address, on both ports | stays | the test that keeps Hosts wired; TLS: the name sent by SNI does not choose the Mock. engine/host_test.mbt `Hosts are compared case-insensitively, ...` has each form, so it could be cut to one request for each Mock, one of them absolute-form |
| 2 | `the authority of an absolute-form target ...` | absolute-form targets win over the Host header, and an unknown one reaches the Default Mock | covered | engine/host_test.mbt `the authority of an absolute-form target ...`, to which the Default Mock was added; engine/host_test.mbt `an absolute-form target is matched on ...`. Wire: e2e/mockoon_log_test.mbt sends absolute-form targets; see host 1 |
| 3 | `the Default Mock answers an unknown Host ...` | the Default Mock for an unknown Host and for none, and `Smock-Mock` | covered | engine/host_test.mbt `the Mock marked default answers a request ...`, engine/host_test.mbt `Smock-Mock follows the Stub's own headers`, engine/host_test.mbt `a request without a Host resolves like ...`. Wire: host 1, responses 1 |
| 4 | `without a Default Mock, an unknown Host or ...` | no Default Mock: 404 with the accepted Hosts | covered | engine/host_test.mbt `without a Default Mock, a request whose ...`, engine/host_test.mbt `a request without a Host resolves like ...`. Wire: e2e/journal_test.mbt `a query returns the calling Session's ...`, e2e/verify_test.mbt `the unmatched requests list the calling ...` |
| 5 | `two Mocks claiming one Host, or two Default ...` | one Host in two Mocks, two Default Mocks | covered | definitions/definitions_test.mbt `two Mocks that claim the same Host after ...`, definitions/definitions_test.mbt `more than one Mock marked default is ...`. Wire: as responses 4 |

## templates

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock check reports a template syntax error ...` | a syntax error of each templated field, at its pointer, line and column | covered | engine/template_errors_test.mbt `a text template that does not parse is ...`, engine/template_errors_test.mbt `a template of several lines is reported ...`, engine/template_errors_test.mbt `a header value is a text template, but ...`, engine/template_errors_test.mbt `a structured template that does not parse ...`. Wire: check 4 |
| 2 | `smock serve logs a template syntax error ...` | a syntax error in the log of `smock serve` | covered | engine/template_errors_test.mbt `a text template that does not parse is ...`. Wire: e2e/serve_test.mbt `with an invalid definition set, smock ...` |
| 3 | `a templated stream reaches the client with ...` | a templated stream with a line break, and the 500 of a failed template with its Journal entry | stays | the test that keeps templates wired; octets |
| 4 | `smock render and the Admin render operation ...` | render of templated events, the same for a given time and seed | covered | engine/templates_test.mbt `rendering a templated Stub shows its ...`. That the command and the Admin API agree: render 4 and 11 |

## template_env

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock serve reads the variables --template-env ...` | `serve` reads the variables once; no value in the log or in the Admin status | stays | environment, log stream; the test that keeps `--template-env` wired |
| 2 | `without --template-env, a template that reads ...` | without the setting, a template that reads `env` does not load | stays | environment, exit status. The text is definitions/template_env_test.mbt `without listed variables, a template ...`, so it could be cut to `check` with and without the flag |
| 3 | `smock render reads the variables it lists ...` | `render` reads its own environment | stays | environment |
| 4 | `a name --template-env may not list is a usage ...` | names the setting refuses, on the three commands | covered | settings/template_env_test.mbt `a name that is not letters, digits and ...`. Exit status 2 and each command's prefix: e2e/settings_test.mbt `an invalid value stops startup with a ...`, check 6, render 11 |

## scenarios

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over HTTP, each Session walks the checkout ...` | the checkout Scenario, for each Session on its own | stays | the test that keeps Scenarios wired |
| 2 | `an Ephemeral Stub added over the Admin API ...` | an Ephemeral Stub with a Scenario clause: listed, sharing its Session's state, deleted | covered | engine/scenarios_test.mbt `an Ephemeral Stub that names a Scenario ...`, engine/scenarios_test.mbt `Ephemeral Stubs may name Scenarios and ...`, engine/scenarios_test.mbt `an Ephemeral Stub's Scenario clause is ...`. Wire: sessions 1 |
| 3 | `a real HTTP client that retries sees two ...` | two resets, then 200: a reset moves the Scenario | covered | engine/scenarios_test.mbt `the state moves at the match decision, ...`. Wire: faults 3 |

## crud

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a browser's cross-origin list and read of ...` | list, read and 404 with `crud.headers` and the counts | covered | engine/crud_test.mbt `a CRUD Stub lists its bucket at its path ...`, engine/crud_test.mbt `crud.headers goes on every answer of ...`. Wire: crud 4 |
| 2 | `smock render and the Admin render operation ...` | render of a list and of a create from the sample's data; a sample that fits no operation | covered | engine/crud_render_test.mbt `rendering the orders CRUD Stub for a ...`, engine/crud_render_test.mbt `rendering a create, replace, update or ...`, to which the create from the sample's data was added; engine/crud_render_test.mbt `a sample whose method and path fit no ...`. That the command and the Admin API agree: render 4. The Admin API's 400 is the one of an unknown response index: render 14 |
| 3 | `smock check warns about an override placed ...` | the warning about a later override; the Near miss of a method the Stub does not serve | covered | definitions/crud_warnings_test.mbt `an earlier CRUD Stub shadows a later ordinary ...`, engine/crud_near_miss_test.mbt `the ticket's example: with only the CRUD ...`, engine/crud_near_miss_test.mbt `a CRUD Stub fails method when it does ...`, engine/crud_near_miss_test.mbt `the Journal's unmatched listing shows ...`. Wire: check 2, e2e/verify_test.mbt `the unmatched requests list the calling ...` |
| 4 | `the spec's example over real sockets: a Session ...` | create, list, pay and the Journal's `crud`, for two Sessions | stays | the test that keeps CRUD Stubs, `crud.headers` and `dataWrites` wired |

## variables

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over HTTP, a POST stores a value that a GET ...` | a Variable stored and read by one Session | stays | the test that keeps Variables wired |
| 2 | `over the Admin API, a Session reset clears ...` | a Session reset counts the Variables it clears | stays | Admin API reply and log entry. What it clears is engine/variable_reset_test.mbt `each reset scope clears the Variables ...` |

## state_bound

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `state byte bound: an eighth of the memory ...` | the bound from the cgroup's limit, the flag or the variable | stays | process, cgroup, environment, log stream |
| 2 | `--state-max-bytes: a request whose writes ...` | 507 at the bound, and the two metrics | stays | Admin API (`/metrics`), log stream |

## range

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a byte range gets 206 and an unsatisfiable ...` | 206 and 416 on one connection | stays | the test that keeps ranges wired; octets |
| 2 | `a partial Fault on a 206 sends the head, ...` | a partial Fault on a 206 | covered | engine/range_test.mbt `a delay and a partial Fault apply to ...`. Half the body, whatever made it: faults 6 |

## near_miss

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `an unmatched request gets the Smock-Near-Miss ...` | the header on a no-match only, with the closest Stub and its failed conditions | covered | engine/near_miss_test.mbt `an unmatched request gets the Smock-Near-Miss ...`, engine/near_miss_test.mbt `a request that matches gets no Near miss ...`, engine/near_miss_test.mbt `method, path, each listed query parameter, ...`, engine/near_miss_test.mbt `the Near miss is the candidate with the ...`. Wire: responses 1 |
| 2 | `over HTTP, a second payment that only the ...` | a failed state as `scenario:<name>`, percent-encoded; no other header | covered | engine/near_miss_test.mbt `a Stub that fails only the state it requires ...`, engine/near_miss_test.mbt `the Smock-Near-Miss header percent-encodes ...`, engine/near_miss_test.mbt `Scenarios add no response header: a Stub ...`. Wire: responses 1, scenarios 1 |

## xml

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over HTTP, an xml condition matches a SOAP ...` | XML paths of a SOAP request, whatever its prefixes; the failed paths in the header and the Journal | stays | the test that keeps `xml` wired. engine/xml_test.mbt `the Near miss shows a failed XML path's ...` has the Journal's part, so it could be cut to the two requests |

## operators

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over HTTP, $not and $exists decide which ...` | `$not` and `$exists` on headers and the query, in the Near miss and in a Journal filter | covered | engine/operators_test.mbt `a failed operator counts once in the ...`, engine/operators_test.mbt `the Near miss shows a failed operator ...`, engine/operators_test.mbt `the Journal and render show a failed ...`, engine/operators_test.mbt `a Journal filter's header values take ...`. Wire: cookies 1 (`$not`) |

## form

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over HTTP, a form POST matches a Stub by ...` | form fields, and the failed ones in the header and the Journal | stays | the test that keeps `form` wired. engine/form_test.mbt `the Near miss shows a failed form field ...` has the Journal's part, so it could be cut to the two requests |

## cookies

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over HTTP, cookies from two Cookie lines ...` | cookies of two Cookie lines, `$not`, a pattern, and the failed one in the header and the Journal | stays | the test that keeps `cookies` and operators wired; two lines of one field on the wire |

## faults

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a delay holds back the status line, while ...` | a delay holds the status line back; other connections go on | stays | socket, clock; the test that keeps delays wired |
| 2 | `a close Fault ends the connection with a ...` | a close Fault: FIN, no octet | stays | socket |
| 3 | `a reset Fault reads the whole request, body ...` | a reset Fault: RST after the whole request | stays | socket |
| 4 | `a client that waits for 100 Continue gets ...` | `100 Continue` before a close or a reset | stays | socket |
| 5 | `a reset Fault with a probability resets only ...` | a seeded reset Fault takes the same requests | covered | engine/faults_test.mbt `a seeded reset Fault with a probability ...` (this seed, the same twelve outcomes). Wire: faults 3 |
| 6 | `a partial Fault sends the status line, the ...` | a partial Fault: half the body, then FIN | stays | socket, octets |
| 7 | `a partial Fault on Server-Sent Events sends ...` | a partial Fault on a stream: half the events | stays | socket, octets |
| 8 | `a partial Fault on a response without body ...` | a partial Fault without a body: half a head | stays | socket, octets |
| 9 | `a real HTTP client sees a partial response ...` | a real HTTP client reports the cut | stays | socket. Could go: faults 6 shows the same octets |
| 10 | `the process generator's seed is logged, and ...` | the process generator's seed is logged and replays the Faults, by flag and by variable | stays | process, environment, log stream; the test that keeps seeds wired |
| 11 | `--seed fixes the process generator's seed` | the largest seed is taken and logged with every digit | covered | settings/serve_ranges_test.mbt `ranges: --seed, by its flag or SMOCK_SEED, ...`, log/envelope_test.mbt `numbers are written as the json format ...`. That a given seed is logged: faults 10 |

## sessions

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over the authenticated Admin API, Ephemeral ...` | add, list, delete and reset Ephemeral Stubs, for their Session only | stays | Admin API routing, authentication and contract; the test that keeps Ephemeral Stubs wired |
| 2 | `an Ephemeral Stub may give a header an array: ...` | an Ephemeral Stub with an array header | covered | engine/ephemeral_test.mbt `an Ephemeral Stub may give a header an ...`. Wire: sessions 1, responses 2 |
| 3 | `an invalid Ephemeral Stub gets 400 invalid_stub ...` | an invalid Ephemeral Stub gets the messages of a Definition file | covered | engine/ephemeral_test.mbt `Ephemeral Stubs are validated and compiled ...` (the same texts). 400 `invalid_stub`: sessions 4 |
| 4 | `Admin API errors on Ephemeral Stubs and reset: ...` | the Admin API's errors on Ephemeral Stubs and reset | stays | Admin API codes and contract |
| 5 | `a Mock name that is not a plain path segment ...` | a Mock name percent-encoded in the path | stays | Admin API routing |
| 6 | `adding, deleting and resetting each write ...` | a log entry for each change | stays | log stream |
| 7 | `the Session header and member are settings, ...` | `--session-header` and `--session-member`, by flag and by variable | stays | settings of the process. engine/session_test.mbt `the header and the member are settings: ...` and settings have the values, so it could be cut to the run with flags |

## directory

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `Definition files are the regular top-level ...` | which files of a directory are Definition files, symlinks included, and their order | stays | file system |
| 2 | `YAML and JSON Definition files mix in one ...` | YAML and JSON files in one directory | stays | file system. The order is definitions/definitions_test.mbt `YAML and JSON files are read together, ...` and engine/yaml_definitions_test.mbt `YAML and JSON Definition files mix, read ...`, so it could be cut to `.yml` and the names that are skipped |
| 3 | `a missing or empty definitions directory, ...` | a missing, empty or no directory | stays | file system, process |

## date

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `every response on the plain and the TLS port ...` | one current Date on each response of both ports | stays | clock, octets, TLS |
| 2 | `every Admin API response carries one Date, ...` | one current Date on each Admin API response | stays | clock, Admin API |
| 3 | `a Stub, a CRUD Stub or noMatch.headers that ...` | a Date that a Stub, a CRUD Stub or `noMatch.headers` gives | stays | octets; the test that keeps `noMatch.headers` wired. http1/response_test.mbt `a response whose headers give a Date ...` and http1/sse_test.mbt `a streamed response given a Date value ...` have the rule, so it could be cut to the plain port |

## descriptor_set

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock check passes a Mock whose descriptorSet ...` | the set of gRPC's helloworld.proto loads | covered | definitions/descriptor_set_test.mbt `a Mock's grpc.descriptorSet names a Descriptor ...`; definitions/grpc_stubs_test.mbt loads this very set. Wire: e2e/grpc_sets_test.mbt `two Mocks whose sets define one package ...` |
| 2 | `a descriptorSet that names no file, leaves ...` | a `descriptorSet` that names no file, leaves the subdirectory, names a dot file or does not decode | covered | definitions/descriptor_set_test.mbt `a descriptorSet that names no body file, ...`, definitions/descriptor_set_test.mbt `a descriptorSet whose file does not decode ...`. Wire: check 4 |
| 3 | `smock check refuses a set built without --include_imports, ...` | a set that lacks an import | covered | definitions/descriptor_set_test.mbt `a descriptorSet that decodes but is not ...`, protobuf/descriptor_checks_test.mbt `a file that imports one the set lacks ...`. Wire: check 4 |
| 4 | `smock check refuses a set with a file twice, ...` | a file twice, a name twice, types the set lacks | covered | definitions/descriptor_set_test.mbt `a descriptorSet that decodes but is not ...`, protobuf/descriptor_checks_test.mbt `a file in the set more than once is one ...`, protobuf/descriptor_checks_test.mbt `a full name defined twice is a problem ...`, protobuf/descriptor_checks_test.mbt `a type that a field, a method or an extension ...`. Wire: check 4 |
| 5 | `smock check passes a set with source info ...` | a set with source info and custom options; the image `buf build` writes | stays | the only test that reads the image of the real buf, from fixtures/. protobuf/descriptor_test.mbt `fields the model does not keep are skipped, ...` has the rest, so it could be cut to that image |
| 6 | `smock check passes two Mocks whose sets define ...` | two Mocks with two versions of one package | moved | definitions/descriptor_set_test.mbt `two Mocks whose sets define one package ...`. Wire: e2e/grpc_sets_test.mbt `two Mocks whose sets define one package ...` |
| 7 | `a descriptorSet that a symlink leads outside ...` | a symlink out of the subdirectory: the symlink's problem, and no body file at `descriptorSet` | covered | defdir/read_test.mbt `a directory that a symlink in the body-file ...`, definitions/descriptor_set_test.mbt `a descriptorSet that names no body file, ...`. Wire: check 7 |
| 8 | `smock serve does not start with a set that ...` | `smock serve` does not start with a set that does not decode | covered | definitions/descriptor_set_test.mbt `a descriptorSet whose file does not decode ...`. Wire: e2e/serve_test.mbt `with an invalid definition set, smock ...` |
| 9 | `a reload swaps a set rebuilt with one more ...` | a reload swaps a changed set; one that does not decode or lacks an import keeps the digest | moved | engine/reload_test.mbt `a reload swaps in a Mock's Descriptor ...`. Wire: e2e/reload_test.mbt `an invalid set keeps the current one ...`, e2e/grpc_sets_test.mbt `a set swapped by reloads while calls ...` |

## render

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock render prints the named Stub's status, ...` | `smock render` on a sample that meets the conditions | stays | process, stdout; the test that keeps `smock render` wired |
| 2 | `smock render still renders the Stub when ...` | a sample that fails conditions: rendered, with each one listed | covered | engine/render_test.mbt `a sample request that fails several conditions ...`. Wire: render 4 |
| 3 | `smock render reads the directory as smock ...` | `render` reads the directory as `serve` does, by flag and by variable | stays | file system, environment |
| 4 | `smock render and the Admin render operation give ...` | the command and the Admin API give one rendering | stays | process and Admin API: other rows lean on it |
| 5 | `the Admin render operation renders against ...` | the Admin API renders from the set served after a reload | moved | engine/render_test.mbt `after a reload, a Stub renders from the ...`. Wire: render 6, e2e/reload_test.mbt `adding, editing, renaming or removing ...` |
| 6 | `the Admin render operation answers with the ...` | the JSON of the Admin render operation | stays | Admin API contract; the test that keeps it wired |
| 7 | `an unknown Stub ID gets a clear error: smock ...` | an unknown Stub ID: exit status 1, and 404 `unknown_stub` | stays | exit status, Admin API code. The text is engine/render_test.mbt `rendering a Stub ID that no Stub from ...` |
| 8 | `the Admin render operation needs the bearer ...` | the operation needs the token | stays | Admin API authentication. Could go: e2e/admin_test.mbt `a missing or wrong bearer token gets ...`, sessions 1 |
| 9 | `an invalid definitions directory gives the ...` | an invalid directory: the messages on stderr, exit status 1 | stays | exit status, stderr |
| 10 | `a malformed sample request gets a clear error: ...` | malformed samples: exit status 1, and 400 | stays | exit status, stderr, Admin API codes. The shapes are engine/render_test.mbt `a sample request that does not have the ...`, so it could be cut to a text that is not JSON, one wrong shape, a missing file and an empty body |
| 11 | `the time and the seed can be given to smock ...` | `--time` and `--seed`, and `time` and `seed` of the Admin API; values they refuse | stays | Admin API query. settings/render_settings_test.mbt `render: --time takes an RFC 3339 date-time, ...` and settings/render_settings_test.mbt `render: --seed takes 0 and 2^53 - 1, ...` have the command's part, so it could be cut to the Admin API's |
| 12 | `smock render needs the definitions directory, ...` | a missing directory, sample or Stub ID is a usage error | covered | settings/render_settings_test.mbt `render: without --dir or SMOCK_DIR, without ...`, to which the Stub ID was added. Exit status 2: check 10 |
| 13 | `smock render --help names its argument, its ...` | the text of `smock render --help` | moved | settings/render_settings_test.mbt `render: --help names its argument, its ...`. Exit status 0 and stdout: e2e/serve_test.mbt `smock, smock help and smock --help print ...`, e2e/settings_test.mbt `every serve setting is a flag with a ...` |
| 14 | `smock render --response and the Admin render ...` | `--response` and `response`, up to index 99, and an index the Stub lacks | stays | Admin API query and codes. engine/weighted_test.mbt `rendering shows the index of the response ...` and settings/render_settings_test.mbt `render: --response takes 0 and 99, and ...` have the choice and the range, so it could be cut to one index and the Admin API's refusals |
| 15 | `smock render and the Admin render operation read the sample's vars, ...` | the sample's `vars`, and that live Variables are neither read nor written | covered | engine/variables_test.mbt `rendering shows the values a Stub would ...`, engine/variables_test.mbt `rendering reads the sample's vars, never ...`, engine/variables_test.mbt `a value that fails to render shows the ...`, engine/variables_test.mbt `a sample's vars must be an object that ...`. That the command and the Admin API agree: render 4 |
| 16 | `smock render and the Admin render operation read the sample's data, ...` | the sample's `data`, and that a Session's copies are neither read nor written | covered | engine/data_render_test.mbt `the sample's data is what templates read ...`, engine/data_render_test.mbt `rendering the pay-order Stub for an order ...`, engine/data_render_test.mbt `a write that fails to render or to apply ...`, engine/data_render_test.mbt `a rendering neither reads nor writes ...`. That the command and the Admin API agree: render 4 |
| 17 | `sample data that names a bucket the Mock ...` | sample data that breaks the bucket's rules: exit status 1, and 400 `invalid_data` | stays | exit status, Admin API code. The rules are engine/data_render_test.mbt `sample data for a bucket the Mock does ...`, so it could be cut to one sample |

## check

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock check exits 0 and prints nothing when ...` | a valid directory: no output, exit status 0 | stays | exit status; the test that keeps `smock check` wired |
| 2 | `smock check warns about a Stub that can never ...` | a shadowed Stub: one warning line, exit status 0 | stays | exit status with a warning |
| 3 | `smock check understands Scenarios: Stubs ...` | Scenarios in the warnings: states that shadow nothing, a state no Stub moves to | covered | definitions/warnings_test.mbt `a Stub that an earlier Stub of its Mock ...`, definitions/warnings_test.mbt `a Stub gated on one state of a Scenario ...`, definitions/warnings_test.mbt `with the same request, t shadows s when ...`, definitions/warnings_test.mbt `a Stub that requires a state no Stub ...`. Wire: check 2 |
| 4 | `smock check prints every problem, one line ...` | every problem on one line, exit status 1 | stays | exit status; the problems of other rows lean on it |
| 5 | `smock check reads the definitions directory ...` | the files `check` reads are those `serve` reads | stays | file system. Could go: directory 1, by the same reader |
| 6 | `smock check names the body-file subdirectory ...` | `--body-file-dir` for `check`, by flag and by variable, and a value it refuses | stays | file system, environment, exit status 2 |
| 7 | `a body file or directory that a symlink leads ...` | a symlink out of the body-file subdirectory | stays | file system |
| 8 | `smock check names the definitions directory ...` | a directory that cannot be read, named as given | stays | file system |
| 9 | `smock check passes a missing definitions ...` | a missing directory passes, with a line on stderr | stays | file system, stderr |
| 10 | `smock check needs the definitions directory ...` | without a directory: a usage error | stays | exit status 2, usage on stderr. The help below its first line is that of check 11, so it could be cut to the first line |
| 11 | `smock check --help names its argument and ...` | the text of `smock check --help` | moved | settings/check_settings_test.mbt `check: --help names its argument and ...`. Exit status 0 and stdout: as render 13 |
| 12 | `a definitions directory that passes smock ...` | `check` and `serve` agree on eight directories | stays | exit status of both commands |

## framing

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `after malformed or ambiguous framing, smock ...` | twenty refused requests: the answer before them, the error status, the close | stays | socket, both ports, log stream. http1/http1_test.mbt has each refusal, so it could be cut to one 400, one 501, one 505 and the TLS handshake |
| 2 | `pipelining: requests sent in one write are ...` | pipelined requests are answered in order | stays | socket, both ports |
| 3 | `split reads: requests sent in pieces, with ...` | requests in pieces of 7 octets and of 1 | stays | socket, both ports. http1/split_test.mbt `valid requests split in two at any byte ...` and http1/split_test.mbt `valid requests fed one byte at a time ...` have every cut, so it could be cut to the pieces of 7 |
