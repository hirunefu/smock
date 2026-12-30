# E2e tests and the tests in the process that check the same

This file is temporary: it is deleted before its branch reaches main
(#564). For each e2e test of the files below, it says whether a test in
the process checks the same, for the person who checks that before the
e2e test goes. The tables are as they were before any test went.

The commits bfb1bbf1 to 0bed2a12 removed the tests, and each message names
the tests that stand for them; 9af03ca2 names the one test of operators,
which 1bba168b removed. Gone are the 122 covered and moved tests, and the
15 of these rows that "could go":

- as another e2e test shows the same: faults 9, render 8, check 5,
  verify 3, variable_admin 4 and data_admin 4;
- after the same commit extended another: responses 2 (by responses 1),
  host 2 (host 1), operators 1 (cookies 1), admin 2 (admin 1),
  grpc_state 4 (grpc_status 3) and grpc_request_metadata 3
  (grpc_request_metadata 1);
- import_openapi 28 to 30, for one new test without a server, `smock
  import-openapi hands --hosts, --declare-mock off and --base-path on ...`.

No test was cut, and no covered or moved test was kept.

Two tests that stay were extended, since `Smock::admin` compares each reply
with openapi/admin.json and no other test gets these replies: render 4 has a
rendering with `variables` and `dataWrites`, one with events and one with a
template error, for render 15 and 16, templates 4, llm 5 and crud 2, and
crud 4 has a CRUD Stub's Near miss, for crud 3.

How to read a row:

- **stays**: the reason follows: a socket, a process, TLS, the clock, the
  octets on the wire, an exit status, the log stream, the Admin API's
  routing, authentication or contract, or "the test that keeps ... wired":
  the one that shows a documented feature from end to end. The package
  server is native only, so what only server does has no test in the
  process. "Could be cut to" says which part would be enough, since the
  tests named there have the rest; "could go" names the e2e test that shows
  the same, and "could go if" what that test lacks today.
- **covered**: the tests named check every assertion of the e2e test, some
  of them after an addition, which the row says. "Wire" names a test that
  stays and takes the same path through the socket or the process.
- **moved**: the test named was written for this row, or the one of the
  tests named that the row says was.
- A test is given by its file and the start of its name, which no other test
  of that file has. "responses 4" is row 4 of the section responses, and the
  rows have the order of the file.

"Lines that could go" counts the covered and the moved tests, with the
helpers of their file that nothing else uses; it counts no cut. The six
tests that "could go" for another e2e test would add 168 lines, and
`writes_response_and_error` in e2e/harness_test.mbt 12.

| File | Tests | Stays | Covered | Moved | Lines | Lines that could go |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| responses | 9 | 3 | 6 | 0 | 395 | 221 |
| sse | 6 | 6 | 0 | 0 | 371 | 0 |
| llm | 6 | 0 | 6 | 0 | 421 | 421 |
| llm_timing | 3 | 3 | 0 | 0 | 189 | 0 |
| llm_conversation | 1 | 1 | 0 | 0 | 308 | 0 |
| patterns | 5 | 1 | 4 | 0 | 157 | 122 |
| host | 5 | 2 | 3 | 0 | 197 | 122 |
| templates | 4 | 1 | 3 | 0 | 273 | 151 |
| template_env | 4 | 3 | 1 | 0 | 184 | 39 |
| scenarios | 3 | 1 | 2 | 0 | 152 | 85 |
| crud | 4 | 1 | 3 | 0 | 375 | 197 |
| variables | 2 | 2 | 0 | 0 | 106 | 0 |
| state_bound | 2 | 2 | 0 | 0 | 120 | 0 |
| range | 2 | 1 | 1 | 0 | 85 | 26 |
| near_miss | 2 | 0 | 2 | 0 | 87 | 87 |
| xml | 1 | 1 | 0 | 0 | 83 | 0 |
| operators | 1 | 1 | 0 | 0 | 110 | 0 |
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
| admin | 14 | 13 | 1 | 0 | 639 | 14 |
| journal | 11 | 9 | 2 | 0 | 625 | 131 |
| journal_bound | 4 | 4 | 0 | 0 | 224 | 0 |
| verify | 8 | 7 | 1 | 0 | 447 | 36 |
| contract | 3 | 3 | 0 | 0 | 1283 | 0 |
| variable_admin | 4 | 4 | 0 | 0 | 300 | 0 |
| scenario_admin | 4 | 4 | 0 | 0 | 235 | 0 |
| data_admin | 4 | 4 | 0 | 0 | 293 | 0 |
| data_reset | 2 | 2 | 0 | 0 | 157 | 0 |
| scenario_reset | 1 | 1 | 0 | 0 | 85 | 0 |
| mockoon_log | 15 | 15 | 0 | 0 | 678 | 0 |
| mockoon_envelope | 4 | 4 | 0 | 0 | 324 | 0 |
| mockoon_error_lines | 4 | 3 | 1 | 0 | 173 | 32 |
| mockoon_golden | 2 | 2 | 0 | 0 | 438 | 0 |
| mockoon_started_stopped | 5 | 5 | 0 | 0 | 256 | 0 |
| metrics | 4 | 4 | 0 | 0 | 163 | 0 |
| prometheus | 1 | 1 | 0 | 0 | 81 | 0 |
| traffic | 8 | 8 | 0 | 0 | 365 | 0 |
| probes | 4 | 4 | 0 | 0 | 235 | 0 |
| process_metrics | 4 | 4 | 0 | 0 | 494 | 0 |
| import_openapi | 41 | 30 | 4 | 7 | 3007 | 857 |
| import_openapi_golden | 4 | 4 | 0 | 0 | 165 | 0 |
| reload | 18 | 18 | 0 | 0 | 969 | 0 |
| settings | 5 | 4 | 0 | 1 | 282 | 13 |
| bench | 8 | 8 | 0 | 0 | 873 | 0 |
| http2_llm | 4 | 3 | 1 | 0 | 240 | 33 |
| http2_mockoon_log | 12 | 12 | 0 | 0 | 734 | 0 |
| http2_mapping | 8 | 6 | 1 | 1 | 640 | 118 |
| http2_responses | 7 | 6 | 1 | 0 | 443 | 72 |
| http2_events | 7 | 7 | 0 | 0 | 553 | 0 |
| http2_bodies | 4 | 4 | 0 | 0 | 455 | 0 |
| grpc | 8 | 6 | 2 | 0 | 461 | 98 |
| grpc_checks | 5 | 4 | 1 | 0 | 518 | 23 |
| grpc_collections | 4 | 1 | 3 | 0 | 238 | 129 |
| grpc_conditions | 5 | 2 | 1 | 2 | 295 | 182 |
| grpc_deadline_resets | 4 | 4 | 0 | 0 | 351 | 0 |
| grpc_deadlines | 3 | 3 | 0 | 0 | 288 | 0 |
| grpc_details | 7 | 4 | 3 | 0 | 393 | 157 |
| grpc_detection | 6 | 6 | 0 | 0 | 514 | 0 |
| grpc_dynamic | 4 | 1 | 2 | 1 | 287 | 148 |
| grpc_ephemeral | 3 | 3 | 0 | 0 | 229 | 0 |
| grpc_extensions | 4 | 1 | 1 | 2 | 256 | 136 |
| grpc_failures | 4 | 3 | 1 | 0 | 356 | 90 |
| grpc_faults | 8 | 8 | 0 | 0 | 748 | 0 |
| grpc_headers | 1 | 1 | 0 | 0 | 165 | 0 |
| grpc_health | 8 | 8 | 0 | 0 | 594 | 0 |
| grpc_journal | 5 | 2 | 2 | 1 | 251 | 118 |
| grpc_limits | 7 | 4 | 3 | 0 | 613 | 216 |
| grpc_messages | 4 | 1 | 2 | 1 | 250 | 146 |
| grpc_metadata | 5 | 4 | 1 | 0 | 407 | 51 |
| grpc_metadata_size | 5 | 5 | 0 | 0 | 354 | 0 |
| grpc_mockoon_log | 1 | 1 | 0 | 0 | 121 | 0 |
| grpc_proto2 | 4 | 1 | 2 | 1 | 285 | 147 |
| grpc_reflection | 10 | 10 | 0 | 0 | 874 | 0 |
| grpc_render | 5 | 2 | 3 | 0 | 331 | 164 |
| grpc_replies | 5 | 1 | 4 | 0 | 363 | 278 |
| grpc_request_metadata | 6 | 6 | 0 | 0 | 410 | 0 |
| grpc_sets | 3 | 3 | 0 | 0 | 279 | 0 |
| grpc_state | 4 | 4 | 0 | 0 | 403 | 0 |
| grpc_status | 4 | 3 | 1 | 0 | 266 | 32 |
| grpc_stubs | 5 | 0 | 5 | 0 | 242 | 242 |
| grpc_unmatched | 3 | 1 | 2 | 0 | 174 | 94 |
| grpc_well_known | 5 | 2 | 2 | 1 | 300 | 197 |
| All | 506 | 384 | 99 | 23 | 34609 | 6227 |

## The e2e test that shows each documented feature

| Document | Feature | E2e test that stays |
| --- | --- | --- |
| docs/definition-files.md | Hosts, the Default Mock, an absolute-form target | host 1, responses 1, host 2 |
| | YAML | directory 2, e2e/serve_test.mbt `smock serve answers a request that matches a Stub declared ...` |
| | reloading | reload 1 and 2 |
| | checking, warnings | check 1, 2 and 4 |
| docs/definition-files/matching.md | method, path, query, headers, body; the Near miss | responses 1 |
| | patterns | patterns 1 |
| | `$not`, `$exists` | cookies 1, operators 1 |
| | operators in a `json` condition | grpc_collections 4; only the grpc_* files have them |
| | cookies, forms, XML | cookies 1, form 1, xml 1 |
| | `noMatch.headers` | date 3 |
| | unmatched requests | verify 6 |
| docs/definition-files/responses.md | static responses, body files, array headers | responses 1, 2 and 3 |
| | ranges | range 1 |
| | Server-Sent Events | sse 1 to 6 |
| | several responses | render 14, http2_responses 6 |
| docs/definition-files/faults.md | delays, connection Faults, seeds | faults 1 to 10 without 5 |
| docs/definition-files/scenarios.md | Scenarios | scenarios 1 |
| docs/definition-files/templates.md | templates, render errors | templates 3 |
| | environment variables | template_env 1 |
| docs/definition-files/variables.md | Variables, their reset | variables 1 and 2, variable_admin 1 |
| | the state bound | state_bound 1 and 2 |
| docs/definition-files/crud-stubs.md | CRUD Stubs, `crud.headers` | crud 4 |
| docs/definition-files/data-buckets.md | `dataWrites`, Session copies | crud 4, data_admin 1 |
| docs/definition-files/llm-*.md | LLM replies, tool calls, timing | llm_conversation 1, llm_timing 1 to 3 |
| docs/definition-files/grpc.md | Descriptor sets | descriptor_set 5, grpc_sets 1 |
| | `health`, `reflection` | grpc_health 1, grpc_reflection 1 |
| | gRPC Stubs, Ephemeral ones | grpc 1, grpc_ephemeral 1 |
| | status, reply metadata, error details | grpc_status 1 and 2, grpc_metadata 1 and 2, grpc_details 1 |
| | conditions on the message | grpc_conditions 1 |
| docs/grpc.md | the quick start's Stubs | grpc_render 2, grpc_details 1 |
| | ports and detection, other subtypes, HTTP requests | grpc_detection 1, 2 and 3, grpc 6 |
| | building a set, one per Mock, reloads | descriptor_set 5, grpc_sets 1, 2 and 3 |
| | the call's Mock | grpc_sets 1, grpc_headers 1 |
| | gRPC Stubs, Ephemeral ones | grpc 1, grpc_ephemeral 1 to 3 |
| | what smock does not serve | grpc_headers 1 (streaming); a type it does not serve is a problem at load, as in check 4 |
| docs/grpc/messages.md | the request message as JSON, its reply | grpc_messages 1, grpc_replies 1, grpc 7 |
| | well-known types | grpc_well_known 1 and 4 |
| | Struct, Value, ListValue, NullValue, Any | grpc_dynamic 2 |
| | conditions, JSON names in templates | grpc_conditions 1 and 4 |
| | lists, maps, a oneof | grpc_collections 4 |
| | proto2 types, extensions | grpc_proto2 1, grpc_extensions 1 |
| docs/grpc/metadata-and-status.md | request metadata, `-bin` fields | grpc_request_metadata 1, 2 and 4 |
| | Sessions of calls | grpc_request_metadata 5 and 6 |
| | reply metadata, Trailers-Only | grpc_metadata 1 to 4 |
| | status, message, error details | grpc_status 1 and 2, grpc_details 1 |
| | metadata size | grpc_metadata_size 1 to 5 |
| docs/grpc/state-and-faults.md | Scenarios, Variables, Data buckets | grpc_state 1, 2 and 3 |
| | weighted responses | grpc_state 4, grpc_status 3 |
| | deadlines, a client that resets | grpc_deadlines 1 to 3, grpc_deadline_resets 1 to 4 |
| | Faults | grpc_faults 1 to 8 |
| docs/grpc/unmatched-and-refused-calls.md | unmatched calls, the Near miss trailer | grpc_unmatched 1 |
| | calls answered from their HEADERS | grpc_headers 1 |
| | smock's own failures | grpc 5, grpc_failures 1, 3 and 4, grpc_ephemeral 3 and grpc_proto2 1 (a reply that does not fit) |
| | compression, protocol checks | grpc_checks 1 to 4 |
| | the body limit, the decoder's limits | grpc_checks 2, grpc 4, grpc_limits 1, 2, 5 and 7 |
| docs/grpc/rendering-and-journal.md | rendering a gRPC Stub | grpc_render 2 and 3 |
| | the Journal and the metrics | grpc_journal 1, grpc 1, grpc_mockoon_log 1 |
| docs/grpc/services-and-connections.md | reflection, health | grpc_reflection 1, grpc_health 1 |
| | the drain | grpc_health 4 |
| docs/commands.md | `check`, `render`, `import-openapi` | check 1, render 1, import_openapi 1 |
| docs/importing-openapi.md | the guide's example, served | import_openapi_golden 3 and 4 |
| | an override, a Session's Ephemeral Stub | import_openapi 23 and 24 |
| | `--hosts`, `--declare-mock off`, `--base-path` | import_openapi 28, 29 and 30 |
| docs/admin-api.md | Ephemeral Stubs, reset | sessions 1 and 4 |
| | rendering a Stub | render 4 and 6 |
| | authentication, status, errors, replicas | admin 3, 1, 9 and 13 |
| | probes, metrics | probes 1, traffic 1, process_metrics 1, journal 11 |
| | Journal queries, verification, unmatched requests | journal 2, verify 1 and 6 |
| | Scenarios, Variables, Data buckets | scenario_admin 1, variable_admin 1, data_admin 1 |
| docs/running.md | settings, body-file subdirectory, Session header | settings 1, 2 and 3, responses 3, sessions 7 |
| | limits, framing | framing 1 to 3 |
| | the `Date` header | date 1 to 3 |
| | logs, the drain, HTTPS | serve, drain, tls, certificates and self_signed, whole |
| docs/migrating-from-mockoon.md | the mockoon log format | mockoon_log 1, mockoon_error_lines 1, mockoon_golden 1 |
| docs/http2.md | requests, responses | http2_mapping 2, http2_responses 6 |
| | events, LLM streams | http2_events 1, http2_llm 1 |
| | h2c, h2, limits, Faults, the drain | the http2_* files that stay whole |
| bench/README.md | the benchmark's mixes | bench 1, 3, 5 and 7 |

## What else goes with a test

Besides the helpers of a test's file, the commit that removes one of these
tests takes out the files that only it reads, or changes the comment that
names it:

- descriptor_set 4: the sets `twice` and `unresolved` in
  fixtures/protobuf/invalid/, a `.txtpb` and a `.binpb` each, with their
  lines in scripts/gen-protobuf-fixtures.sh and their words in
  fixtures/protobuf/README.md. `duplicate-name` stays, since the Schema's
  fixtures hold a copy of it.
- render 12: the comment in settings/render_settings_test.mbt says that it
  pins the parser's words too.
- import_openapi 15: the same in settings/import_openapi_settings_test.mbt.
- grpc_messages 4 and grpc_replies 5: the sets fixtures/protobuf/stamped/ and
  fixtures/protobuf/unserved/, with their lines in the script and in the
  README. grpc_messages 4 alone reads the first; both read the second.
- grpc_collections 1 to 3, grpc_messages 2 and 3, grpc_checks 5 and
  grpc_well_known 3: messages in fixtures/protobuf/ that nothing else reads,
  each a `.txtpb` and a `.binpb` with its line in the script: `lists-more`,
  `maps-gaps`, `tagged-counts` and `tagged-tags` in collections/,
  `every-floats`, `every-infinity`, `every-specials` and `order-not-utf8` in
  scalars/, `now` in wellknown/. The messages whose octets a test in the
  process gives, and names, stay. The types `TaggedOnTheWire` and `Int32Entry`
  of collections.proto went with the last two.

## The files that stay whole

The tests of these files need a socket, HTTP/2 frames, TLS, a signal, the
clock or an exit status, but for the few that the table names, so they have
no rows.

| File | Tests | Lines | Why |
| --- | ---: | ---: | --- |
| serve | 9 | 288 | process: the ports, exit status, the log's order, `--version`, the usage text. Its first and third tests ask only for the engine's answers to one Stub (engine/engine_test.mbt); whether they could go is not examined here |
| connection | 12 | 739 | socket, clock: keep-alive, pipelining, HEAD, 100 Continue, limits, the read and idle timeouts |
| http1 | 2 | 87 | socket: one connection for several requests, 400 and the close |
| write_timeout | 4 | 208 | socket, clock: a client that stops reading |
| drain | 5 | 355 | signals, clock, exit status |
| tls | 10 | 684 | TLS, ALPN, SNI, renegotiation, exit status |
| tls_http2 | 3 | 196 | TLS, ALPN, `--tls-http2` |
| certificates | 13 | 874 | TLS, file system, clock: rotation, SNI, exit status |
| self_signed | 9 | 499 | TLS, exit status: the certificate smock generates |
| http2 | 12 | 616 | HTTP/2 frames: the preface, flow control, resets, GOAWAY; `/metrics` |
| http2_checks | 5 | 400 | HTTP/2 frames: 400 and stream resets for malformed requests |
| http2_concurrency | 3 | 166 | HTTP/2 frames: the concurrent-streams limit and its setting |
| http2_connect | 5 | 356 | HTTP/2 frames: CONNECT |
| http2_continuation | 3 | 314 | HTTP/2 frames, clock, log stream: CONTINUATION floods |
| http2_defences | 11 | 889 | HTTP/2 frames, TLS, clock, log stream: the other floods |
| http2_drain | 11 | 890 | HTTP/2 frames, signals, clock, exit status |
| http2_faults | 6 | 496 | HTTP/2 frames, clock: connection Faults |
| http2_flow | 12 | 851 | HTTP/2 frames: windows and the order of the streams that wait for them |
| http2_header_limits | 6 | 370 | HTTP/2 frames: 431 and the bound on header blocks |
| http2_hpack | 5 | 596 | HTTP/2 frames: HPACK's table, bombs and decoding errors |
| http2_memory | 5 | 311 | process: the RSS of connections and of the Journal; the last test checks how the file prints a bound |
| http2_output | 3 | 324 | HTTP/2 frames, clock, process: the RSS when a client does not read |
| http2_rapid_reset | 8 | 790 | HTTP/2 frames, clock, log stream: resets |
| http2_stream_ids | 5 | 254 | HTTP/2 frames: stream IDs that are used again |
| http2_streams | 6 | 327 | HTTP/2 frames, clock: delays of streams on one connection |
| http2_timeouts | 8 | 534 | HTTP/2 frames, clock: the read and idle timeouts |
| http2_tls | 12 | 1012 | TLS, HTTP/2 frames, clock: ALPN, renegotiation, key updates |
| http2_write_timeout | 5 | 426 | HTTP/2 frames, clock: the write timeout |
| All | 198 | 13852 | |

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
| 1 | `requests reach the Mock whose Hosts include ...` | Hosts by case, port, trailing dot and address, on both ports | stays | the test that keeps Hosts wired; TLS: the name sent by SNI does not choose the Mock. engine/host_test.mbt `Hosts are compared case-insensitively, ...` has each form, so it could be cut to one request for each Mock |
| 2 | `the authority of an absolute-form target ...` | absolute-form targets win over the Host header, and an unknown one reaches the Default Mock | stays | the only test whose target names another Host than its `Host` header: in the targets that mockoon_log 1 sends, the two agree. engine/host_test.mbt `the authority of an absolute-form target ...`, to which the Default Mock was added, and engine/host_test.mbt `an absolute-form target is matched on ...` have each form, so it could be cut to its first request. Could go if host 1 sent that one |
| 3 | `the Default Mock answers an unknown Host ...` | the Default Mock for an unknown Host and for none, and `Smock-Mock` | covered | engine/host_test.mbt `the Mock marked default answers a request ...`, engine/host_test.mbt `Smock-Mock follows the Stub's own headers`, engine/host_test.mbt `a request without a Host resolves like ...`. Wire: host 1, responses 1 |
| 4 | `without a Default Mock, an unknown Host or ...` | no Default Mock: 404 with the accepted Hosts | covered | engine/host_test.mbt `without a Default Mock, a request whose ...`, engine/host_test.mbt `a request without a Host resolves like ...`. Wire: journal 2, verify 6 |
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
| 4 | `a name --template-env may not list is a usage ...` | names the setting refuses, on the three commands | covered | settings/template_env_test.mbt `a name that is not letters, digits and ...`. Exit status 2 and each command's prefix: settings 5, check 6, render 11 |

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
| 2 | `smock render and the Admin render operation ...` | render of a list and of a create from the sample's data; a sample that fits no operation | covered | engine/crud_render_test.mbt `rendering the orders CRUD Stub for a ...`, engine/crud_render_test.mbt `rendering a create, replace, update or ...`, to which the create from the sample's data was added; engine/crud_render_test.mbt `a sample whose method and path fit no ...`. That the command and the Admin API agree: render 4. The Admin API's 400 `invalid_request` comes from the match arm of server/admin.mbt that the unknown response index of render 14 takes too, so a change that splits the arm needs a test of this one |
| 3 | `smock check warns about an override placed ...` | the warning about a later override; the Near miss of a method the Stub does not serve | covered | definitions/crud_warnings_test.mbt `an earlier CRUD Stub shadows a later ordinary ...`, engine/crud_near_miss_test.mbt `the ticket's example: with only the CRUD ...`, engine/crud_near_miss_test.mbt `a CRUD Stub fails method when it does ...`, engine/crud_near_miss_test.mbt `the Journal's unmatched listing shows ...`. Wire: check 2, verify 6 |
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
| 1 | `over HTTP, $not and $exists decide which ...` | `$not` and `$exists` on headers and the query, in the Near miss and in a Journal filter | stays | the test that keeps `$exists` wired: no other has it on a header or a query parameter. engine/operators_test.mbt `a failed operator counts once in the ...`, engine/operators_test.mbt `the Near miss shows a failed operator ...`, engine/operators_test.mbt `the Journal and render show a failed ...` and engine/operators_test.mbt `a Journal filter's header values take ...` have the rest, so it could be cut to the first and the third request. Could go if cookies 1 gave a query parameter `$exists: false` |

## form

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over HTTP, a form POST matches a Stub by ...` | form fields, and the failed ones in the header and the Journal | stays | the test that keeps `form` wired. engine/form_test.mbt `the Near miss shows a failed form field ...` has the Journal's part, so it could be cut to the two requests |

## cookies

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over HTTP, cookies from two Cookie lines ...` | cookies of two Cookie lines, `$not`, a pattern, and the failed one in the header and the Journal | stays | the test that keeps `cookies` and `$not` wired; two lines of one field on the wire |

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
| 1 | `smock check passes a Mock whose descriptorSet ...` | the set of gRPC's helloworld.proto loads | covered | definitions/descriptor_set_test.mbt `a Mock's grpc.descriptorSet names a Descriptor ...`; definitions/grpc_stubs_test.mbt loads this very set. Wire: grpc_sets 1 |
| 2 | `a descriptorSet that names no file, leaves ...` | a `descriptorSet` that names no file, leaves the subdirectory, names a dot file or does not decode | covered | definitions/descriptor_set_test.mbt `a descriptorSet that names no body file, ...`, definitions/descriptor_set_test.mbt `a descriptorSet whose file does not decode ...`. Wire: check 4 |
| 3 | `smock check refuses a set built without --include_imports, ...` | a set that lacks an import | covered | definitions/descriptor_set_test.mbt `a descriptorSet that decodes but is not ...`, protobuf/descriptor_checks_test.mbt `a file that imports one the set lacks ...`. Wire: check 4 |
| 4 | `smock check refuses a set with a file twice, ...` | a file twice, a name twice, types the set lacks | covered | definitions/descriptor_set_test.mbt `a descriptorSet that decodes but is not ...`, protobuf/descriptor_checks_test.mbt `a file in the set more than once is one ...`, protobuf/descriptor_checks_test.mbt `a full name defined twice is a problem ...`, protobuf/descriptor_checks_test.mbt `a type that a field, a method or an extension ...`. Wire: check 4 |
| 5 | `smock check passes a set with source info ...` | a set with source info and custom options; the image `buf build` writes | stays | the only test that reads the image of the real buf, from fixtures/. protobuf/descriptor_test.mbt `fields the model does not keep are skipped, ...` has the rest, so it could be cut to that image |
| 6 | `smock check passes two Mocks whose sets define ...` | two Mocks with two versions of one package | moved | definitions/descriptor_set_test.mbt `two Mocks whose sets define one package ...`. Wire: grpc_sets 1 |
| 7 | `a descriptorSet that a symlink leads outside ...` | a symlink out of the subdirectory: the symlink's problem, and no body file at `descriptorSet` | covered | defdir/read_test.mbt `a directory that a symlink in the body-file ...`, definitions/descriptor_set_test.mbt `a descriptorSet that names no body file, ...`. Wire: check 7 |
| 8 | `smock serve does not start with a set that ...` | `smock serve` does not start with a set that does not decode | covered | definitions/descriptor_set_test.mbt `a descriptorSet whose file does not decode ...`. Wire: e2e/serve_test.mbt `with an invalid definition set, smock ...` |
| 9 | `a reload swaps a set rebuilt with one more ...` | a reload swaps a changed set; one that does not decode or lacks an import keeps the digest | moved | engine/reload_test.mbt `a reload swaps in a Mock's Descriptor ...`. Wire: reload 2, grpc_sets 3 |

## render

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock render prints the named Stub's status, ...` | `smock render` on a sample that meets the conditions | stays | process, stdout; the test that keeps `smock render` wired |
| 2 | `smock render still renders the Stub when ...` | a sample that fails conditions: rendered, with each one listed | covered | engine/render_test.mbt `a sample request that fails several conditions ...`. Wire: render 4 |
| 3 | `smock render reads the directory as smock ...` | `render` reads the directory as `serve` does, by flag and by variable | stays | file system, environment |
| 4 | `smock render and the Admin render operation give ...` | the command and the Admin API give one rendering | stays | process and Admin API: other rows lean on it |
| 5 | `the Admin render operation renders against ...` | the Admin API renders from the set served after a reload | moved | engine/render_test.mbt `after a reload, a Stub renders from the ...`. Wire: render 6, reload 1 |
| 6 | `the Admin render operation answers with the ...` | the JSON of the Admin render operation | stays | Admin API contract; the test that keeps it wired |
| 7 | `an unknown Stub ID gets a clear error: smock ...` | an unknown Stub ID: exit status 1, and 404 `unknown_stub` | stays | exit status, Admin API code. The text is engine/render_test.mbt `rendering a Stub ID that no Stub from ...` |
| 8 | `the Admin render operation needs the bearer ...` | the operation needs the token | stays | Admin API authentication. Could go: admin 3, sessions 1 |
| 9 | `an invalid definitions directory gives the ...` | an invalid directory: the messages on stderr, exit status 1 | stays | exit status, stderr |
| 10 | `a malformed sample request gets a clear error: ...` | malformed samples: exit status 1, and 400 | stays | exit status, stderr, Admin API codes. The shapes are engine/render_test.mbt `a sample request that does not have the ...`, so it could be cut to a text that is not JSON, one wrong shape, a missing file and an empty body |
| 11 | `the time and the seed can be given to smock ...` | `--time` and `--seed`, and `time` and `seed` of the Admin API; values they refuse | stays | Admin API query. settings/render_settings_test.mbt `render: --time takes an RFC 3339 date-time, ...` and settings/render_settings_test.mbt `render: --seed takes 0 and 2^53 - 1, ...` have the command's part, so it could be cut to the Admin API's |
| 12 | `smock render needs the definitions directory, ...` | a missing directory, sample or Stub ID is a usage error | covered | settings/render_settings_test.mbt `render: without --dir or SMOCK_DIR, without ...`, to which the Stub ID was added. Exit status 2: check 10 |
| 13 | `smock render --help names its argument, its ...` | the text of `smock render --help` | moved | settings/render_settings_test.mbt `render: --help names its argument, its ...`. Exit status 0 and stdout: e2e/serve_test.mbt `smock, smock help and smock --help print ...`, settings 1 |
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

## admin

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `status shows the build smock --version prints, ...` | the build and the Mocks in the status | stays | process, Admin API contract; the test that keeps the status wired |
| 2 | `without Definition files, status shows the ...` | the empty Default Mock without Definition files | stays | Admin API contract: the only test of the JSON of a Mock without Hosts, which the server writes. The Mock itself is engine/status_test.mbt `without Definition files, status lists ...`, and directory 3 and mockoon_started_stopped 2 run without `--dir`. Could go if admin 1 had a Mock without Hosts |
| 3 | `a missing or wrong bearer token gets 401 ...` | 401 for a missing and a wrong token, 200 for the right one | stays | Admin API authentication, for every operation at one gate; the test that keeps it wired |
| 4 | `with --admin-auth off, no operation needs ...` | `--admin-auth off`, and the startup entry that says so | stays | Admin API authentication, log stream |
| 5 | `authentication is on by default, and the ...` | authentication is on by default | stays | Admin API authentication, log stream |
| 6 | `with authentication on, smock refuses to ...` | no token, or two, stops the start | stays | exit status, environment, file system, log stream |
| 7 | `the token can come from a file, without the ...` | `--admin-token-file` | stays | file system, Admin API authentication |
| 8 | `every Admin API response, errors included, ...` | `Smock-Replica` on every response | stays | wire octets, the host name of the process |
| 9 | `errors take the form {error, message, warnings}: ...` | the shape of an error, and its codes | stays | Admin API codes and contract |
| 10 | `the Admin API answers HEAD where it answers ...` | HEAD where GET is answered | stays | wire octets |
| 11 | `the Admin API's 405 to a HEAD, on each path ...` | 405 to HEAD, with the fields GET gets | stays | wire octets, Admin API routing |
| 12 | `the Admin API's refusal of a HEAD that is ...` | a refused HEAD, on each limit and syntax error | stays | wire octets |
| 13 | `with more than one replica, every JSON response, ...` | the warning of `--replicas` 2 on every JSON response | stays | the server adds it at one place; the test that keeps it wired. The text is engine/replica_test.mbt `with more than one replica, every Admin ...` |
| 14 | `with one replica, the default, warnings are ...` | no warning with one replica | covered | engine/replica_test.mbt `with one replica, Admin API responses ...`. Wire: admin 1, admin 9 (`"warnings":[]` on errors) |

## journal

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a request is in the Journal as soon as its ...` | an entry is there once its response has been read | stays | socket: the order of the write and the commit |
| 2 | `a query returns the calling Session's entries, ...` | a query's entries: Stub, Near miss, unknown Host | stays | Admin API contract; the test that keeps the Journal query wired |
| 3 | `a stream of Server-Sent Events is in the ...` | an event stream's entry comes after its last event | stays | socket, clock |
| 4 | `a request ended by a close or partial connection ...` | the entry of a close and of a partial Fault | stays | socket |
| 5 | `a request ended by a reset Fault is in the ...` | the entry of a reset Fault | stays | socket |
| 6 | `a query is refused with journal_off when ...` | `journal_off`, for one Mock and globally | stays | Admin API status and code |
| 7 | `a query that does not have the shape of the ...` | a query of the wrong shape: 400, every problem named | stays | Admin API code and message. The shapes are engine/journal_test.mbt `a query or a filter that does not have ...`, so it could be cut to no body and one wrong shape |
| 8 | `the Journal bound and body truncation are ...` | `--journal-max-entries` and `--journal-body-limit` | stays | settings of the process, by flag and by variable. The rules are engine/journal_test.mbt `when the entry bound is reached, the ...`, engine/journal_test.mbt `a body over the body limit is truncated, ...` |
| 9 | `reset clears the calling Session's Journal ...` | a Session's reset clears its entries and counts them | covered | engine/journal_test.mbt `reset clears the calling Session's entries ...`. Wire: scenario_reset 1, data_reset 1 |
| 10 | `a query and the unmatched requests carry ...` | the `scenario` member of an entry, and the Near miss that failed a state | covered | engine/journal_test.mbt `an entry records the Scenario move of ...`, engine/unmatched_test.mbt `a second payment matches nothing, and ...`, engine/near_miss_test.mbt `a Stub that fails only the state it requires ...`. Wire: bench 3, verify 6 |
| 11 | `/metrics shows the Journal's entries, bytes ...` | the Journal's metrics | stays | `/metrics` |

## journal_bound

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `journal byte bound: a quarter of the memory ...` | the byte bound from the cgroup, the flag and the variable | stays | process, cgroup, log stream |
| 2 | `byte bounds: both are 64 MiB, and the log says why, when smock cannot ...` | 64 MiB where no memory limit can be read | stays | process, namespaces, log stream, `/metrics` |
| 3 | `byte bounds: both are 64 MiB, and the log says why, when smock's ...` | 64 MiB where the cgroup has no `memory.max` | stays | process, cgroup, log stream |
| 4 | `journal byte bound: the Journal holds no ...` | the Journal keeps to the bound it logs | stays | process, `/metrics` |

## verify

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `verify counts the calling Session's requests ...` | exactly, at least and at most N | stays | Admin API contract; the test that keeps verification wired. The counts are engine/verify_test.mbt `exactly, at least and at most N check ...`, so it could be cut to one check that holds and one that fails |
| 2 | `after the bound evicts a Session's requests, ...` | after an eviction, at most 0 fails and at least counts on | covered | engine/verify_test.mbt `after the bound evicts a Session's entries, ...`, to which at least 0 and 1 were added. Wire: verify 1, journal 8 |
| 3 | `verify and the unmatched requests need the ...` | verification and the unmatched requests need the token | stays | Admin API authentication. Could go: admin 3, by the same gate |
| 4 | `a verification that does not have the shape ...` | a verification of the wrong shape: 400, every problem named | stays | Admin API code and message. The shapes are engine/verify_test.mbt `a verification that does not have the ...`, so it could be cut to no body and one wrong shape |
| 5 | `verification whose filter names a Mock whose ...` | `journal_off`, for one Mock and globally | stays | Admin API status and code. The rule is engine/verify_test.mbt `verification whose filter names a Mock ...`, engine/unmatched_test.mbt `while the Journal is off globally, the ...` |
| 6 | `the unmatched requests list the calling Session's ...` | the unmatched requests, each with its Near miss | stays | Admin API contract; the test that keeps the unmatched requests wired |
| 7 | `the unmatched requests come at most limit ...` | `limit`, and the values it refuses | stays | Admin API query parameter. The pages are engine/unmatched_test.mbt `the unmatched requests come at most limit ...` |
| 8 | `a query and the unmatched requests page after ...` | `after`, and the values it refuses | stays | Admin API query parameter. The pages are engine/journal_test.mbt `each entry has a sequence number, and ...` |

## contract

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `every reference in the Admin API document ...` | every `$ref` of the Admin API's document resolves | stays | tests the suite's own checker of that document and starts no smock; CONTRIBUTING.md keeps it |
| 2 | `the contract checker rejects responses that ...` | the checker rejects responses that break the document | stays | as contract 1 |
| 3 | `the contract checker applies then where if ...` | the checker applies `then` and `else` | stays | as contract 1 |

## variable_admin

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over the authenticated Admin API, a test ...` | set, list and delete a Session's Variable | stays | Admin API contract; the test that keeps these operations wired |
| 2 | `Admin API errors on Variables: an unknown ...` | the errors of the three operations | stays | Admin API routing and codes, `Allow`. The rules are engine/variable_admin_test.mbt `set refuses an unknown Mock and a name ...`, engine/variable_admin_test.mbt `set refuses a value above 1 MiB of compact ...`, engine/variable_admin_test.mbt `delete unsets one of the calling Session's ...`, so it could be cut to one request for each code |
| 3 | `--state-max-bytes: a set that would pass ...` | 507 at the state bound, its metrics, and the bytes a delete gives back | stays | Admin API status, `/metrics`. The counts are engine/variable_admin_test.mbt `set counts against the bound on per-Session ...`, engine/variable_admin_test.mbt `delete gives the Variable's bytes back ...` |
| 4 | `with more than one replica, every reply of ...` | the warning of more than one replica | stays | Admin API. Could go: admin 13, since the server adds it at one place |

## scenario_admin

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over the authenticated Admin API, a test ...` | list a Session's Scenarios and set one | stays | Admin API contract; the test that keeps these operations wired |
| 2 | `Admin API errors on Scenarios: an unknown ...` | the errors of the two operations | stays | Admin API routing and codes. The rules are engine/scenario_admin_test.mbt `list and set refuse an unknown Mock; ...`, so it could be cut to one request for each code |
| 3 | `a Mock or Scenario name that is not a plain ...` | names percent-encoded in the path | stays | Admin API routing |
| 4 | `setting a Scenario's state writes a JSON ...` | the log entry of a set | stays | log stream |

## data_admin

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over the authenticated Admin API, a test ...` | set, list, read and drop a Session's copy | stays | Admin API contract; the test that keeps these operations wired |
| 2 | `Admin API errors on Data buckets: an unknown ...` | the errors of the four operations | stays | Admin API routing and codes, `Allow`. The rules are engine/data_admin_test.mbt `errors: an unknown Mock, a bucket the ...`, so it could be cut to one request for each code |
| 3 | `--state-max-bytes: a set of a copy that would ...` | 507 at the state bound, its metrics, and the bytes a drop gives back | stays | Admin API status, `/metrics` |
| 4 | `with more than one replica, every reply of ...` | the warning of more than one replica | stays | Admin API. Could go: admin 13, since the server adds it at one place |

## data_reset

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over the Admin API, each reset scope drops ...` | each reset scope drops copies and counts them | stays | Admin API reply, log stream, `/metrics`. What each scope drops is engine/data_reset_test.mbt `each reset scope drops the copies in ...`, so it could be cut to one scope |
| 2 | `a reload by editing the files keeps the copy ...` | a reload keeps and drops copies, and logs how many | stays | file system, log stream. The rule is engine/data_reset_test.mbt `a reload that swaps keeps the copies ...`, engine/data_reset_test.mbt `a reload that swaps drops the copies ...` |

## scenario_reset

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `over the Admin API, each reset scope also ...` | each reset scope clears states and counts them | stays | Admin API reply and code, log stream. What each scope clears is engine/scenario_reset_test.mbt `the prototype's reset scopes: a Session ...`, engine/scenario_reset_test.mbt `a reset of the no-Session space clears ...`, so it could be cut to one scope |

## mockoon_log

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `with SMOCK_LOG_FORMAT=mockoon, each request ...` | one line for each request, on both ports | stays | log stream, TLS; the test that keeps the mockoon log format wired. It sends absolute-form targets |
| 2 | `--log-format mockoon wins over SMOCK_LOG_FORMAT, ...` | `--log-format` over its variable; the Default Mock's name | stays | environment, log stream |
| 3 | `a Mock that a reload adds is named on the ...` | a Mock that a reload adds | stays | file system, log stream |
| 4 | `a request that waits for its delay while ...` | a delayed request whose Mock a reload removes | stays | file system, clock, log stream |
| 5 | `with the reading end of stdout closed, smock ...` | the reader of stdout has gone | stays | process, exit status |
| 6 | `with a reader of stdout that stops reading, ...` | the reader of stdout stops | stays | process, log stream |
| 7 | `a request the codec rejects, an Admin API ...` | refused requests, Admin API calls, probes and scrapes give no line | stays | socket, log stream |
| 8 | `with the json log format, the default, smock ...` | the json format writes nothing to stdout | stays | process |
| 9 | `a reset or a close Fault logs fault and no ...` | the line of each connection Fault | stays | socket, TLS, log stream |
| 10 | `a delayed response logs after its delay, ...` | the line of a delayed response and of an event stream | stays | clock, log stream |
| 11 | `a request whose client goes away during its ...` | a client that goes away during the delay | stays | socket, clock, log stream |
| 12 | `a request whose write times out against a ...` | a write that times out | stays | socket, TLS, clock, log stream |
| 13 | `a stream and a delayed response that the ...` | responses that the drain cuts | stays | signal, clock, log stream |
| 14 | `three pipelined requests log three lines, ...` | three pipelined requests | stays | socket, log stream |
| 15 | `with no codec rejection, the Transaction ...` | as many lines as `smock_requests_total` counts | stays | log stream, `/metrics` |

## mockoon_envelope

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `with SMOCK_LOG_FORMAT=mockoon, smock's own ...` | smock's own lines go to stdout in the envelope | stays | process, log stream. The form is log/envelope_test.mbt |
| 2 | `every line of a run with a reload, a failed ...` | every line of a run with reloads and a drain | stays | process, log stream |
| 3 | `in the mockoon format, invalid definitions, ...` | the lines before exit status 1 | stays | exit status, log stream |
| 4 | `in the mockoon format, a usage error is still ...` | a usage error stays plain text on stderr | stays | exit status 2, stderr |

## mockoon_error_lines

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a template failure, a data write failure ...` | the error line of each kind of failure, before the request's line | stays | log stream; the test that keeps the error line wired |
| 2 | `after a delay, a template failure writes ...` | the error line after a delay | stays | clock, log stream |
| 3 | `when a reset Fault replaces the 500 of a ...` | the error line when a reset Fault replaces the 500 | stays | socket, log stream |
| 4 | `a 507 from the state bound, a CRUD Stub's ...` | 507, a CRUD Stub's 404 and 400 and a no-match write no error line | covered | engine/outcome_errors_test.mbt `an outcome carries its template error ...`: these four outcomes carry no error, and one guard for every outcome, `serving_error` of server/mockoon_lines.mbt, lets the line out only for one that does. The requests' own lines: log/mockoon_test.mbt `a Transaction recorded line names the ...`. Wire: mockoon_log 1, whose 404s with no Stub matched pass that guard; no test that stays has the 507 or the CRUD Stub's answers in this format |

## mockoon_golden

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock's Mockoon-equivalent lines for the ...` | smock's lines equal Mockoon's | stays | golden, kept on purpose; log stream |
| 2 | `the assertions of Mockoon's own logging test ...` | the assertions of Mockoon's own logging test | stays | golden, kept on purpose; log stream |

## mockoon_started_stopped

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `two Mocks get a Server started line each, ...` | a started line for each Mock | stays | log stream, the port picked |
| 2 | `with no definitions directory, the lines ...` | the lines of the empty Default Mock | stays | signal, log stream |
| 3 | `a reload that adds a Mock, one that changes ...` | reloads write none; SIGTERM writes a stopped line for each Mock | stays | file system, signal, log stream |
| 4 | `SIGINT and SIGHUP, which end smock at once, ...` | SIGINT and SIGHUP write none | stays | signal, log stream |
| 5 | `invalid definitions, a plain or a TLS port ...` | a start that fails writes none | stays | exit status, log stream |

## metrics

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the build-info metric carries the version, ...` | the build-info metric | stays | `/metrics`, process |
| 2 | `/metrics needs no token, also with authentication ...` | `/metrics` without a token | stays | Admin API authentication |
| 3 | `Smock-Replica is the host name also where ...` | `Smock-Replica` without `/proc` or without a host name | stays | process, namespaces |
| 4 | `smock starts under a host name that is not ...` | a host name that is not UTF-8 | stays | process, namespaces, wire octets |

## prometheus

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the reader takes what Prometheus takes and ...` | the reader of the Prometheus text format takes and rejects what Prometheus does | stays | tests the suite's own reader and starts no smock |

## traffic

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `after a matched request, two Ephemeral Stub ...` | requests counted by Mock and Stub, on both ports | stays | `/metrics`, TLS; the test that keeps the traffic metrics wired |
| 2 | `requests the codec rejects are counted on ...` | refused requests are counted, and not in the Journal | stays | socket, TLS, `/metrics` |
| 3 | `a request the Default Mock answers because ...` | an unknown Host counts for the Default Mock | stays | `/metrics` |
| 4 | `Admin API, probe and /metrics requests on ...` | the admin port's requests are not traffic | stays | Admin API, `/metrics` |
| 5 | `the latency histogram runs from the request ...` | the latency of delays and streams | stays | clock, `/metrics` |
| 6 | `the latency of a request pipelined behind ...` | the latency of a pipelined request | stays | socket, clock, `/metrics` |
| 7 | `the latency buckets resolve sub-millisecond ...` | the bounds of the buckets | stays | `/metrics`: only the server has them |
| 8 | `smock writes no log line per request: traffic ...` | no log line for a request | stays | log stream |

## probes

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the probes need no token while authentication ...` | the probes pass without a token | stays | Admin API authentication; the test that keeps the probes wired |
| 2 | `until the first definition set has loaded, ...` | before the first set has loaded | stays | process, clock |
| 3 | `after the first definition set has loaded ...` | before the ports open | stays | process, clock |
| 4 | `after a failed reload, /readyz still passes ...` | after a failed reload | stays | file system |

## process_metrics

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `process metrics: smock's CPU time and RSS ...` | CPU time, RSS and the start time | stays | process, `/proc` |
| 2 | `scheduling metrics: smock's scheduling delay ...` | scheduling delay, context switches, steal time | stays | process, `/proc` |
| 3 | `cgroup metrics: under a CPU quota and a memory ...` | the cgroup's metrics under limits | stays | process, cgroup |
| 4 | `cgroup metrics: in whatever cgroup smock ...` | the cgroup's metrics in any cgroup | stays | process, cgroup |

## import_openapi

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock import-openapi writes the Definition ...` | the file, the summary line, exit status 0 | stays | exit status, file system; the test that keeps `smock import-openapi` wired |
| 2 | `smock import-openapi names --output in its ...` | a newline in the summary's file name | stays | file system, stdout: the command writes the summary |
| 3 | `smock import-openapi prints each warning ...` | a warning with the document as given, before the summary | covered | importopenapi/import_test.mbt `callbacks and webhooks get one warning ...` (this text), importopenapi/files_test.mbt `a problem in another document is reported ...` (the document as given). Wire: import_openapi 32 prints and counts one |
| 4 | `smock import-openapi writes nothing and exits 1 when the ...` | an error or an unreadable document: nothing written | stays | exit status 1, file system |
| 5 | `smock import-openapi without --overwrite on refuses ...` | an `--output` that exists, without `--overwrite on` | stays | exit status 1, file system |
| 6 | `smock import-openapi without --overwrite on keeps ...` | an `--output` that appears meanwhile | stays | exit status 1, file system |
| 7 | `smock import-openapi makes no directory when ...` | a directory that is removed meanwhile | stays | exit status 1, file system |
| 8 | `smock import-openapi --overwrite on replaces ...` | `--overwrite on` | stays | file system |
| 9 | `smock import-openapi tries the temporary ...` | the names of the temporary files | stays | file system |
| 10 | `smock import-openapi writes an --output whose name ...` | a file name of 255 bytes | stays | file system |
| 11 | `smock import-openapi writes nothing and exits 1 when --output's ...` | a file name over 255 bytes | stays | exit status 1, file system |
| 12 | `smock import-openapi writes nothing and exits 1 when it has ...` | no permission in the directory | stays | exit status 1, file system |
| 13 | `smock import-openapi writes nothing and exits 1 when it may ...` | a permission that is lost meanwhile | stays | exit status 1, file system |
| 14 | `smock import-openapi writes an --output whose directory ...` | a directory named by another user's symlink | stays | file system |
| 15 | `smock import-openapi rejects bad arguments ...` | 27 usage errors | covered | settings/import_openapi_settings_test.mbt `import-openapi: the document is its argument, ...`, settings/import_openapi_settings_test.mbt `import-openapi: --mock names the Mock, ...`, settings/import_openapi_settings_test.mbt `import-openapi: --output names a .json, ...`, settings/import_openapi_settings_test.mbt `import-openapi: without --mock, without ...` (the missing document was added), settings/import_openapi_settings_test.mbt `import-openapi: --declare-mock, on by ...`, settings/import_openapi_settings_test.mbt `import-openapi: --hosts lists Hosts a ...` (two values were added), settings/import_openapi_settings_test.mbt `import-openapi: --base-path starts with ...`. Exit status 2 and the command's prefix: import_openapi 36; the parser's own message: check 10 |
| 16 | `smock import-openapi --help names its argument ...` | the text of `smock import-openapi --help` | moved | settings/import_openapi_settings_test.mbt `import-openapi: --help names its argument ...`. Exit status 0 and stdout: e2e/serve_test.mbt `smock, smock help and smock --help print ...`, settings 1 |
| 17 | `smock serves an imported file like any other: ...` | an imported file answers, and the Journal names its Stub | moved | engine/imported_test.mbt `an imported file answers with the main ...`. Wire: import_openapi_golden 4 |
| 18 | `smock import-openapi refuses a symlink, a ...` | what `--output` may not be, even with `--overwrite on` | stays | exit status 1, file system |
| 19 | `smock import-openapi writes a .yaml --output ...` | a YAML `--output`, with its comments | covered | importopenapi/yaml_output_test.mbt `an --output whose name ends in .yaml ...`. Wire: import_openapi_golden 3 and 4 |
| 20 | `smock import-openapi reads a .yaml document ...` | a YAML document, and one with a problem | covered | importopenapi/yaml_input_test.mbt `a YAML document is read as YAML 1.2: ...`, importopenapi/yaml_input_test.mbt `each YAML problem is an error at its ...`, importopenapi/yaml_input_test.mbt `a YAML document imports into a YAML Definition ...`, importopenapi/yaml_input_test.mbt `the extension of the root document's ...`. Wire: import_openapi_golden 2 and 3; nothing written: import_openapi 4 |
| 21 | `smock import-openapi writes the same bytes ...` | the same bytes from two working directories | stays | process, file system |
| 22 | `smock serves an imported file with Smock-Status: ...` | `Smock-Status` selects a response, and the Journal names its Stub | moved | engine/imported_test.mbt `an imported file answers with the main ...`; the file is importopenapi/responses_test.mbt `each other response gets a Stub of its ...`. Wire: import_openapi_golden 4 |
| 23 | `a test whose requests cannot set Smock-Status ...` | the guide's Ephemeral Stub for one Session | stays | a documented example, end to end over the Admin API |
| 24 | `the guide's override in another file survives ...` | the guide's override survives a new import | stays | a documented example, with the warnings of `smock check` |
| 25 | `smock serves an imported response's sampled ...` | a sampled body with its Content-Type | moved | engine/imported_test.mbt `an imported response is sent with its ...`; the file is importopenapi/bodies_test.mbt `a response's body is one fixed sample ...`. Wire: import_openapi_golden 4 |
| 26 | `smock serves an imported file with a pattern: ...` | a concrete path before a pattern, and an encoded `/` | moved | engine/imported_test.mbt `an imported file answers under its server's ...`; the file is importopenapi/paths_test.mbt `a path with parameters becomes a pattern ...`. Wire: import_openapi_golden 4 |
| 27 | `smock serves an imported file with Smock-Example: ...` | `Smock-Example`, alone and with `Smock-Status` | moved | engine/imported_test.mbt `an imported file answers with the main ...`; the file is importopenapi/examples_test.mbt `every further named example gets a Stub ...`. Wire: import_openapi_golden 4 |
| 28 | `a Mock imported with --hosts answers requests ...` | `--hosts` beside a Default Mock | stays | a documented example; the test that keeps `--hosts` wired. The answers are engine/imported_test.mbt `an imported file serves the Hosts of ...`, and the file is importopenapi/mock_test.mbt `the Mock is declared with the Hosts given, ...`, so it could be cut to the import and the file's `mocks` |
| 29 | `a file imported with --declare-mock off holds ...` | `--declare-mock off` beside a Mock declared by hand | stays | a documented example; the test that keeps `--declare-mock` wired. The answers are engine/imported_test.mbt `an imported file serves the Hosts of ...`, and the file is importopenapi/mock_test.mbt `with declare_mock off, the file holds ...`, so it could be cut to the import and the file, without `mocks` |
| 30 | `smock serves an imported file under its server's ...` | the server's path, and `--base-path` | stays | a documented example; the test that keeps `--base-path` wired. The answers are engine/imported_test.mbt `an imported file answers under its server's ...`, and the files are importopenapi/servers_test.mbt `the path of the document's server is ...` and importopenapi/servers_test.mbt `a base path replaces every prefix, and ...`, so it could be cut to the import with `--base-path` and the file's first path. Cut so, import_openapi 28 to 30 could be one test that starts no server |
| 31 | `smock serves an imported response's documented ...` | documented headers, without those smock sets | moved | engine/imported_test.mbt `an imported response is sent with its ...`; the file is importopenapi/headers_test.mbt `each header a response documents is written ...`, importopenapi/headers_test.mbt `Content-Type, Content-Length, Transfer-Encoding ...`. Wire: responses 1 |
| 32 | `smock import-openapi follows references to ...` | references to other files under `--ref-dir` | stays | file system |
| 33 | `smock import-openapi reports a referenced file that is ...` | a referenced file that is missing or outside | stays | file system, exit status 1 |
| 34 | `smock import-openapi reports a referenced file that it ...` | a referenced file without permission | stays | file system, exit status 1 |
| 35 | `smock import-openapi reports a referenced file whose ...` | a referenced file whose real path is too long | stays | file system, exit status 1 |
| 36 | `smock import-openapi refuses a document outside --ref-dir, ...` | a document outside `--ref-dir` | stays | file system, exit status 2 |
| 37 | `smock import-openapi refuses a document whose ...` | a document whose real path is too long | stays | file system, exit status 2 |
| 38 | `smock import-openapi refuses a document outside --ref-dir also ...` | the same, above a directory that may not be searched | stays | file system, exit status 2 |
| 39 | `smock import-openapi refuses a referenced ...` | a referenced document as `--output` | stays | file system, exit status 1 |
| 40 | `smock import-openapi --overwrite on refuses ...` | an `--output` that cannot be told from the documents | stays | file system, exit status 1 |
| 41 | `smock import-openapi --overwrite on does ...` | the document as `--output`, below a directory that may not be searched | stays | file system, exit status 1 |

## import_openapi_golden

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock import-openapi imports the Admin API's ...` | the Admin API's own document | stays | golden, kept on purpose; exit status, `smock check` |
| 2 | `smock import-openapi imports the OAI's Petstore ...` | the OAI's Petstore | stays | golden, kept on purpose; exit status, `smock check` |
| 3 | `smock import-openapi imports the guide's ...` | the guide's example | stays | golden, kept on purpose; exit status, `smock check` |
| 4 | `smock serves the guide's example as its quick ...` | the guide's example, served | stays | a documented example; the test that keeps the import wired to serving |

## reload

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `adding, editing, renaming or removing a Definition ...` | each kind of change to the files reloads | stays | file system; the test that keeps reloading wired |
| 2 | `an invalid set keeps the current one serving ...` | an invalid set, in the status, the log and the metric | stays | file system, log stream, `/metrics`; the test that keeps a failed reload wired |
| 3 | `two Definition files rewritten in place one ...` | two files 100 ms apart give one reload | stays | file system, clock |
| 4 | `a reload by editing a file keeps a state ...` | states kept and sent back, and the log entry | stays | file system, log stream. The rule is engine/scenario_reload_test.mbt `the prototype's reload walkthrough: a ...`, engine/scenario_reload_test.mbt `a state stays when a file Stub of its ...`, so it could be cut to one renamed state |
| 5 | `a large body written to a slow reader during ...` | a slow reader during a reload | stays | socket, file system |
| 6 | `without a definitions directory, nothing ...` | no definitions directory | stays | file system, clock, log stream |
| 7 | `a definitions directory that does not exist ...` | a directory that appears later | stays | file system, clock, log stream |
| 8 | `a ConfigMap update, which swaps the ..data ...` | a ConfigMap update | stays | file system: symlinks, kept on purpose |
| 9 | `a git-sync update, which points the symlink ...` | a git-sync update | stays | file system: symlinks, kept on purpose |
| 10 | `a body file edited through a symlink that ...` | a body file edited behind a symlink | stays | file system: symlinks, kept on purpose; clock |
| 11 | `a body file added under a symlink that leads ...` | a body file added behind a symlink | stays | as reload 10 |
| 12 | `a body file removed under a symlink that ...` | a body file removed behind a symlink | stays | as reload 10 |
| 13 | `a ConfigMap-style ..data swap behind a symlink ...` | a `..data` swap behind a symlink | stays | as reload 10 |
| 14 | `a git-sync update that keeps the old worktree ...` | a git-sync update that keeps the old worktree | stays | as reload 10 |
| 15 | `a Definition file whose modification time ...` | a modification time ahead of the clock | stays | file system, clock, log stream |
| 16 | `a symlink outside the definitions directory ...` | a symlink to a file with the same times | stays | as reload 10 |
| 17 | `while a reload hashes a large body file, ...` | requests while a large body file is hashed | stays | socket, file system, clock |
| 18 | `files created, written and removed in the ...` | files that change for seconds | stays | file system, clock |

## settings

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `every serve setting is a flag with a matching ...` | the text of `smock serve --help` | stays | exit status 0, stdout; the test that keeps the settings wired |
| 2 | `settings can come from SMOCK_ environment ...` | settings from variables | stays | environment, process |
| 3 | `limits and timeouts can come from SMOCK_ ...` | limits and timeouts from variables | stays | environment, socket, clock |
| 4 | `a flag wins over its environment variable` | a flag wins over its variable, valid or not | moved | settings/serve_values_test.mbt `values: a flag wins over its variable, ...`. Wire: mockoon_log 2 |
| 5 | `an invalid value stops startup with a message ...` | each value that stops the start | stays | exit status 2, stderr. The refusals are settings/serve_ranges_test.mbt and settings/serve_values_test.mbt, to which `8_080` and the empty port were added, so it could be cut to one flag and one variable |

## bench

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `bench/each request of the mix gets its status ...` | the mix gets its answers, over both ports and HTTP versions | stays | guards the benchmark's own files; socket, TLS |
| 2 | `bench/the mix reaches several Mocks by Host ...` | the mix reaches the Mocks and Stubs it names | stays | guards the benchmark's own files |
| 3 | `bench/in the Scenario variant, each request ...` | the Scenario variant | stays | guards the benchmark's own files; socket, TLS |
| 4 | `bench/smock check finds nothing to warn about in the Scenario ...` | `smock check` on the Scenario variant | stays | guards the benchmark's own files; exit status |
| 5 | `bench/in the CRUD variant, each request of ...` | the CRUD variant | stays | guards the benchmark's own files; socket, TLS |
| 6 | `bench/smock check finds nothing to warn about in the CRUD ...` | `smock check` on the CRUD variant | stays | guards the benchmark's own files; exit status |
| 7 | `bench/in the gRPC variant, each call of its ...` | the gRPC variant | stays | guards the benchmark's own files; HTTP/2 frames |
| 8 | `bench/smock check finds nothing to warn about in the gRPC ...` | `smock check` on the gRPC variant | stays | guards the benchmark's own files; exit status |

## http2_llm

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `h2c: a streamed request to an openai-chat ...` | a streamed chat completion | stays | HTTP/2 frames; the test that keeps LLM streams wired over HTTP/2 |
| 2 | `h2c: the same request without stream gets ...` | the same request without `stream` | covered | engine/llm_test.mbt `an llm Stub answers with one chat.completion ...`, llm/chat_test.mbt `the content is the text, in UTF-8 as ...`. Wire: http2_llm 1, http2_responses 6 |
| 3 | `h2c: an llm stream with fixed waits sends ...` | the waits of a paced stream | stays | HTTP/2 frames, clock |
| 4 | `h2c: an llm stream that the client resets ...` | a stream the client resets | stays | HTTP/2 frames, clock |

## http2_mockoon_log

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `h2c and h2: with SMOCK_LOG_FORMAT=mockoon, ...` | one line for each request, over h2c and h2 | stays | HTTP/2 frames, TLS, log stream |
| 2 | `h2c: a delayed response logs after its delay, ...` | a delayed response, a fast one and an event stream | stays | HTTP/2 frames, clock, log stream |
| 3 | `h2c: a reset Fault (RST_STREAM) or a close ...` | the line of each connection Fault | stays | HTTP/2 frames, clock, log stream |
| 4 | `h2c: a stream the client resets while its ...` | a stream reset while its response waits | stays | HTTP/2 frames, clock, log stream |
| 5 | `h2c: a close Fault ends the connection's ...` | the streams beside a close Fault | stays | HTTP/2 frames, clock, log stream |
| 6 | `h2c: a response the write timeout cuts logs ...` | a response the write timeout cuts | stays | HTTP/2 frames, clock, log stream |
| 7 | `h2c: a stream whose client closes the connection ...` | a connection that closes during a delay | stays | socket, clock, log stream |
| 8 | `h2c: a stream whose response waits when a ...` | streams that a defence ends | stays | HTTP/2 frames, clock, log stream |
| 9 | `h2c: a stream and a delayed response that ...` | responses that the drain cuts | stays | HTTP/2 frames, signal, clock, log stream |
| 10 | `h2c: a template failure and a data write ...` | error lines | stays | HTTP/2 frames, clock, log stream |
| 11 | `h2c: a stream smock refuses before it reaches ...` | refused streams give no line | stays | HTTP/2 frames, log stream |
| 12 | `h2c and h2: with no request refused, the ...` | as many lines as `smock_requests_total` counts | stays | HTTP/2 frames, TLS, log stream, `/metrics` |

## http2_mapping

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `h2c: cookie fields are joined into one with ...` | cookie fields are joined | stays | HTTP/2 frames: the server maps the fields |
| 2 | `h2c: :method and :path reach the Stubs as ...` | `:method`, `:path`, `:authority` and `host` | stays | HTTP/2 frames; the test that keeps requests over HTTP/2 wired |
| 3 | `h2c: OPTIONS * is the asterisk form and reaches ...` | `OPTIONS *` | stays | HTTP/2 frames |
| 4 | `h2c: streams of one connection, all sent ...` | streams for several Mocks | stays | HTTP/2 frames |
| 5 | `h2c: request trailers are accepted and ignored, ...` | request trailers | stays | HTTP/2 frames, chunked trailers |
| 6 | `h2c: header conditions and header.NAME, written ...` | header names in any case: conditions, templates, the Near miss | covered | engine/index_test.mbt `with the index, header names are still ...`, engine/conditions_test.mbt `each listed header must be present with ...`, engine/template_rules_test.mbt `templates read the method, the decoded ...`, engine/ephemeral_test.mbt `Ephemeral Stubs are Near miss candidates ...` (`failed=header:x-api-key` for `X-Api-Key`). Wire: http2_responses 4 and 6 |
| 7 | `h2c: each stream's Session comes from its ...` | the Sessions of streams on one connection | stays | HTTP/2 frames |
| 8 | `h2c: Journal queries, verification and the ...` | the Journal query, verification and unmatched requests count both versions | moved | engine/journal_test.mbt `a query, a verification and the unmatched ...`; engine/journal_test.mbt `an entry of an HTTP/2 request shows its ...`. Wire: http2_mapping 2 and 7, verify 1 |

## http2_responses

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `h2c: a Stub's header names go out in lower ...` | the names and values of the fields | stays | wire octets, over both HTTP versions |
| 2 | `h2c: HEAD gets the headers with the length ...` | HEAD, 204 and 304 | stays | HTTP/2 frames |
| 3 | `h2c: a byte range gets 206 and an unsatisfiable ...` | byte ranges | covered | engine/range_test.mbt `a GET with one satisfiable byte range ...`, engine/range_test.mbt `a range that starts at or past the end ...`, engine/range_test.mbt `first-last, first- and -suffix are taken, ...`, engine/range_test.mbt `Accept-Ranges is on a 200 to GET and ...`. Wire: range 1, http2_responses 6 |
| 4 | `h2c: an unmatched request gets the Near miss ...` | `smock-near-miss` and `smock-mock` | stays | wire octets |
| 5 | `h2c: a non-ASCII templated header value goes ...` | a templated value that is not ASCII | stays | wire octets |
| 6 | `h2c: templates, a body file and weighted ...` | templates, a body file, weighted responses | stays | HTTP/2 frames; the test that keeps responses over HTTP/2 wired |
| 7 | `h2c: a Stub that gives its own Date sends ...` | a Stub's own `Date` | stays | wire octets |

## http2_events

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `h2c: an events Stub sends HEADERS with text/event-stream ...` | an event stream | stays | HTTP/2 frames, clock |
| 2 | `h2c: several event streams on one connection ...` | several streams and a fast response | stays | HTTP/2 frames, clock |
| 3 | `h2c: an event stream that the client resets, ...` | streams that the client resets | stays | HTTP/2 frames, clock |
| 4 | `h2c: an event stream that the client opens ...` | a stream reset before its first event | stays | HTTP/2 frames, socket |
| 5 | `h2c: an event larger than the client's frame ...` | events larger than a frame and than the window | stays | HTTP/2 frames |
| 6 | `h2c: an events response with no body, to ...` | HEAD, 204 and no events | stays | HTTP/2 frames, clock |
| 7 | `h2c: a 2xx events response to a CONNECT is ...` | a CONNECT | stays | HTTP/2 frames, clock |

## http2_bodies

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `h2c: a content-length over --body-limit gets ...` | a `content-length` over the body limit | stays | HTTP/2 frames, `/metrics` |
| 2 | `h2c: a body that passes --body-limit gets ...` | a body that passes the body limit | stays | HTTP/2 frames |
| 3 | `h2c: on one connection, several uploads past ...` | refused uploads give their window back | stays | HTTP/2 frames |
| 4 | `h2c: a request whose HEADERS ask for 100-continue ...` | `expect: 100-continue` | stays | HTTP/2 frames |

## grpc

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a call over h2c gets HEADERS, one DATA frame ...` | a unary call: the reply's octets, the entry, the metric | stays | wire octets; the test that keeps a gRPC Stub wired |
| 2 | `a call meets the json body condition of a ...` | a `json` condition chooses between two Stubs | covered | engine/grpc_calls_test.mbt `a gRPC call matches only the gRPC Stubs ...`, whose reply is the message's JSON; its octets are engine/grpc_replies_test.mbt `the plan of a reply, as written or templated, ...`. Wire: grpc 1, grpc_messages 1 |
| 3 | `an unmatched call gets Trailers-Only UNIMPLEMENTED, ...` | an unmatched call: the answer, the entry, a Near miss that names a gRPC Stub, the metric | covered | engine/grpc_calls_test.mbt `an unmatched call's Near miss is chosen ...`, to which the entry's Near miss was added, engine/grpc_unmatched_test.mbt `an unmatched call is planned UNIMPLEMENTED ...`, engine/grpc_unmatched_test.mbt `an unmatched call's entry records its ...`. Wire of the answer and the metric: grpc_unmatched 1 |
| 4 | `a call whose message does not decode gets ...` | a message that does not decode: INTERNAL, no entry, the metric | stays | wire octets, `/metrics`; the test that keeps the refusal of a message wired |
| 5 | `a gRPC Stub whose template fails gets Trailers-Only ...` | a template that fails: INTERNAL, never 500, and its entry | stays | wire octets, Admin API JSON; the test that keeps smock's own INTERNAL wired for a template that fails. The plan and the entry are engine/grpc_failures_test.mbt `a gRPC Stub that cannot serve its content ...`. For a reply that does not fit, the server writes the entry: grpc_ephemeral 3 and grpc_proto2 1 |
| 6 | `HTTP requests to the port that serves gRPC ...` | HTTP requests to the port that serves gRPC | stays | socket: HTTP/1.1, and h2c without a gRPC content type |
| 7 | `a reply larger than the windows is sent as ...` | a reply larger than the windows, at once and after a delay | stays | flow control, clock |
| 8 | `a call that the client resets while its delayed ...` | a call the client resets while its reply waits for window | stays | flow control, resets |

## grpc_checks

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `on HEADERS, a method other than POST gets ...` | a wrong method, a malformed timeout, the order of the checks | stays | wire octets, HEADERS checked before the Mock's |
| 2 | `a body over --body-limit, its prefix included, ...` | a body over `--body-limit`, as soon as it shows | stays | wire octets, flow control, RST_STREAM |
| 3 | `a message's prefix is checked as soon as ...` | a message's flag and `grpc-encoding` | stays | wire octets |
| 4 | `once the request ends, one that ends inside ...` | a cut prefix or message, none or several messages | stays | wire octets |
| 5 | `a message of zero octets, 00 00 00 00 00, ...` | a message of zero octets is a message at its defaults, for a method that takes Empty | covered | engine/grpc_octets_test.mbt `a call's message is decoded with the ...` (no octets), definitions/grpc_well_known_test.mbt `a well-known type as a method's whole ...`, protobuf/well_known_test.mbt `a well-known type is printed in its form ...`. Wire of `00 00 00 00 00`: grpc_limits 7, grpc_health 1 |

## grpc_collections

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: two encodings of one ...` | two encodings of one message: one text, one Stub, and the Near miss | covered | protobuf/collections_test.mbt `the ticket's example: two encodings of ...`, to which the tags alone were added, engine/grpc_calls_test.mbt `an unmatched call's Near miss is chosen ...` (the Near miss on a message). That a condition on a list and a map holds for a decoded message: definitions/grpc_conditions_test.mbt `conditions by proto names, enum numbers ...`. Wire: grpc_conditions 1, grpc_collections 4 |
| 2 | `repeated fields are journaled as arrays: ...` | repeated fields: packed or not, joined, empty | covered | protobuf/collections_test.mbt `repeated fields print as arrays: packed ...`, protobuf/collections_test.mbt `the records of a repeated scalar are ...`, protobuf/collections_test.mbt `an empty repeated field prints [], and ...`. Conditions on a list: definitions/grpc_conditions_test.mbt `conditions by proto names, enum numbers ...`. Wire: grpc_collections 4 |
| 3 | `maps are journaled as objects in key order, ...` | maps in key order, gaps, a repeated key, empty maps | covered | protobuf/collections_test.mbt `map entries print in key order: signed, ...`, protobuf/collections_test.mbt `a map entry without a key or a value ...`, protobuf/collections_test.mbt `an empty repeated field prints [], and ...`. Conditions on a map: definitions/grpc_conditions_test.mbt `conditions by proto names, enum numbers ...`; a bool key in one: protobuf/printed_test.mbt `a map key is in the form smock prints ...`. Wire: grpc_conditions 1 |
| 4 | `a oneof member is journaled only when set, ...` | a oneof and a merged message field, met by operators | stays | the test that keeps `$exists` and the other operators of a `json` condition wired, on which matching.md's row leans |

## grpc_conditions

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: a condition with a ...` | a proto name and an enum number, and the Near miss that shows them normalised | stays | the test that keeps the normalised condition wired, up to the Journal's JSON |
| 2 | `conditions written with proto names, enum ...` | proto names, enum numbers and an alias; map keys as data | moved | definitions/grpc_conditions_test.mbt `conditions by proto names, enum numbers ...`. A body's `size` is engine/grpc_calls_test.mbt `a call's entry records the decoded JSON, ...`. Wire: grpc_conditions 1 |
| 3 | `float conditions 0.1 and 9.99 meet calls ...` | float conditions 0.1, 9.99 and 16777217 | moved | definitions/grpc_conditions_test.mbt `conditions by proto names, enum numbers ...`. Wire: grpc_messages 1 (9.99) |
| 4 | `templates, find, $each, Variables and data ...` | templates, `find`, `$each`, Variables and data writes read JSON names | stays | the only test in which these read a decoded message with names of two words; the sets of the engine's tests have none in a list |
| 5 | `smock check reports each condition that does ...` | `smock check` on conditions that do not fit, and a shadowed Stub | covered | definitions/grpc_conditions_test.mbt `the ticket's example: a proto name becomes ...`, definitions/grpc_conditions_test.mbt `each key must name a field of the type ...`, definitions/grpc_conditions_test.mbt `each literal must be a value of its field's ...`, definitions/grpc_conditions_test.mbt `gRPC Stubs' conditions are compared once ...`. Wire of the command and its exit status: check 4 |

## grpc_deadline_resets

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: 500 calls on one connection, ...` | 500 calls reset at their deadlines | stays | clock, resets, GOAWAY |
| 2 | `the exemption: 101 calls each reset in the ...` | the exemption, and the bound on second resets | stays | clock, resets, GOAWAY |
| 3 | `other resets of gRPC calls count as spec ...` | other resets count as an HTTP/2 stream's | stays | clock, resets, GOAWAY |
| 4 | `smock keeps the IDs of at most --http2-max-concurrent-streams ...` | the IDs kept after a deadline | stays | clock, resets, a flag of the process |

## grpc_deadlines

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: a Stub with a delay ...` | a delay under and over `grpc-timeout` | stays | clock; the test that keeps deadlines wired |
| 2 | `a call the client cancels during a delay ...` | a call the client cancels, near its deadline and not | stays | clock, resets |
| 3 | `a delay shorter than the call's deadline ...` | a long timeout, and a timeout of 0 | stays | clock, stream slots |

## grpc_details

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: hello-unknown answers ...` | `hello-unknown`'s details, decoded by the client | stays | wire octets of `grpc-status-details-bin`; the test that keeps error details wired. The bytes are protobuf/status_test.mbt `the ticket's example: NOT_FOUND, its ...` |
| 2 | `details as written: a RetryInfo's Duration, ...` | details as written, in the trailers after initial metadata | stays | wire octets: the trailers of an error with initial metadata. The bytes are protobuf/status_test.mbt `a RetryInfo's Duration and a BadRequest's ...`, protobuf/status_test.mbt `details go in the order given, a map's ...`, so it could be cut to one case |
| 3 | `templated details render from the call, then ...` | templated details, and two that do not fit | covered | engine/grpc_octets_test.mbt `an error with rendered details carries ...`, engine/grpc_octets_test.mbt `a rendered reply or detail that does ...` (the same words at the detail's pointer). Wire: grpc_details 1 for the field, grpc_ephemeral 3 and grpc_proto2 1 for the INTERNAL and its entry |
| 4 | `rendered details count toward the trailers' ...` | details that take the trailers past `--header-size-limit` | stays | the server measures the block it sends |
| 5 | `an error with details that a delay holds ...` | an error with details after a delay | stays | clock |
| 6 | `smock check reports a detail type the set ...` | `smock check` on a type the set lacks and on details with OK | covered | definitions/grpc_details_test.mbt `details with OK are a load error, since ...`. Wire of the command and its exit status: check 4 |
| 7 | `an Ephemeral gRPC Stub's details as written ...` | an Ephemeral Stub's details after a reload swaps the set | covered | engine/grpc_octets_test.mbt `once a reload swaps the Mock's set, calls ...`. Wire of such a reload: grpc_ephemeral 3 |

## grpc_detection

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `on h2c and over TLS, a call whose content ...` | the content types of a call, over h2c and TLS | stays | wire octets, TLS; the test that keeps detection wired |
| 2 | `on h2c and over TLS, a call with another ...` | other subtypes: UNIMPLEMENTED from the HEADERS | stays | wire octets, TLS, RST_STREAM, `/metrics` |
| 3 | `on h2c and over TLS, every other content ...` | other content types, and gRPC over HTTP/1.1, go to the HTTP Stubs | stays | socket, TLS |
| 4 | `on h2c and over TLS, spec E's checks come ...` | 431 and 400 come before the call's checks | stays | wire octets, TLS |
| 5 | `with --tls-http2 off, the TLS port serves ...` | `--tls-http2 off` | stays | TLS, ALPN, a flag of the process |
| 6 | `the method is checked before the subtype: ...` | the method is checked before the subtype | stays | wire octets |

## grpc_dynamic

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: an Any that holds a ...` | an Any of a message, of a Duration and of an Empty | covered | protobuf/dynamic_test.mbt `the ticket's example: an Any prints its ...`, protobuf/dynamic_test.mbt `the ticket's example: an Any is read ...`, definitions/grpc_dynamic_test.mbt `the ticket's example: conditions on an ...`, definitions/grpc_dynamic_test.mbt `conditions on Struct, Value, ListValue ...` (the Empty). Wire: grpc_dynamic 2 |
| 2 | `every type, from protoc-encoded requests: ...` | Struct, Value, ListValue, NullValue and Any, in and out | stays | the test that keeps these types wired. The bytes and texts are protobuf/dynamic_test.mbt `every type at every place: a Struct in ...`, protobuf/dynamic_test.mbt `replies of every type have protoc's bytes, ...` |
| 3 | `an Any whose type the set lacks: a request ...` | an Any whose type the set lacks, in a call and in a rendered reply | moved | engine/grpc_octets_test.mbt `an Any whose type the set lacks: a call ...`; the decoder's refusal is protobuf/dynamic_test.mbt `an Any that holds a type the set lacks, ...`. Wire: grpc 4 for the call, grpc_ephemeral 3 and grpc_proto2 1 for the reply |
| 4 | `smock check refuses an Any whose type the ...` | `smock check` on an Any's type and members | covered | definitions/grpc_dynamic_test.mbt `an Any's type that the set lacks, in ...`. Wire of the command and its exit status: check 4 |

## grpc_ephemeral

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `an Ephemeral gRPC Stub added through the ...` | an Ephemeral gRPC Stub answers its Session's calls first | stays | Admin API contract; the test that keeps Ephemeral gRPC Stubs wired. The matching is engine/grpc_ephemeral_test.mbt `an Ephemeral Stub on a unary method of ...` |
| 2 | `an Ephemeral gRPC Stub that does not fit ...` | one that does not fit the set: 400 `invalid_stub`, as `smock check` says | stays | Admin API status and code. The problems are engine/grpc_ephemeral_test.mbt `an Ephemeral gRPC Stub is checked against ...` |
| 3 | `an Ephemeral gRPC Stub is not read again ...` | one whose reply or method a reload takes away | stays | file system, the answer from the HEADERS. The decoding is engine/grpc_octets_test.mbt `once a reload swaps the Mock's set, calls ...`. It and grpc_proto2 1 are the tests that keep the entry of a reply that does not fit wired: the server, not the engine, puts INTERNAL and the `templateError` in it. So its step of version 1 stays, whatever else is cut |

## grpc_extensions

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: an Order with shop.priority ...` | an extension in a call, a condition and a reply | stays | the test that keeps extensions wired |
| 2 | `extensions of every kind meet conditions ...` | extensions of every kind, in a condition and a reply | moved | definitions/grpc_extensions_test.mbt `conditions on extensions and groups hold ...`, written for this row, protobuf/extensions_test.mbt `extensions print in field-number order ...`, protobuf/extensions_test.mbt `a reply that sets extensions under their ...`. Wire: grpc_extensions 1 |
| 3 | `groups decode and encode in both directions, ...` | groups in and out, and a group whose end does not match | moved | definitions/grpc_extensions_test.mbt `conditions on extensions and groups hold ...`, written for this row, protobuf/extensions_test.mbt `groups decode as messages, repeated and ...`, protobuf/extensions_test.mbt `a reply with groups, repeated and nested, ...`, protobuf/extensions_test.mbt `a group whose end does not match, or ...`, engine/grpc_octets_test.mbt `a message that does not decode raises ...`. Wire of the answer, the empty Journal and the metric: grpc 4 |
| 4 | `smock check refuses a [full.name] key that ...` | `smock check` on a `[full.name]` key that names no extension of the type | covered | definitions/grpc_extensions_test.mbt `a [full.name] key that names no extension ...`; in a group, protobuf/extensions_test.mbt `a [full.name] key that names no extension ...`, to which it was added. Wire of the command and its exit status: check 4 |

## grpc_failures

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: a gRPC Stub whose writes ...` | the state bound: RESOURCE_EXHAUSTED; an item read back by a CRUD Stub | stays | a setting of the process; the test that keeps the state bound of a call wired |
| 2 | `a template that fails in variables, in a ...` | a template or a data write that fails: each place, its answer and its entry | covered | engine/grpc_failures_test.mbt `a gRPC Stub that cannot serve its content ...`, with the same Stubs; the JSON of a `dataError` is engine/data_writes_test.mbt `every Journal entry records the Data ...`. Wire: grpc 5, for a template. No e2e test that stays has `data write failed`, on a call or on HTTP: the server sends the status and the message of smock's own answer as the engine gives them, which grpc 5 and grpc_failures 1 show with two others |
| 3 | `smock's own failure is sent as it is, never ...` | smock's own failure to a client with a small header list limit | stays | SETTINGS, the server measures the block it sends |
| 4 | `smock's own failure under a partial Fault ...` | smock's own failure under a partial Fault | stays | wire octets, resets |

## grpc_faults

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: a gRPC Stub with a ...` | a reset Fault: the client sees INTERNAL, another call goes on | stays | resets; the test that keeps Faults of a gRPC Stub wired |
| 2 | `a reset Fault reads the whole call, its message ...` | a reset Fault after the whole call is read | stays | resets, wire octets |
| 3 | `a partial Fault sends the reply's HEADERS, ...` | a partial Fault: half the framed message | stays | wire octets, resets |
| 4 | `a close Fault sends GOAWAY NO_ERROR, then ...` | a close Fault: GOAWAY, then the close | stays | socket, GOAWAY |
| 5 | `a Fault with a delay comes in its call's ...` | a Fault with a delay | stays | clock, socket |
| 6 | `a deadline that cuts a delay short comes ...` | a deadline before the Fault | stays | clock |
| 7 | `the half of a framed message that a partial ...` | a partial Fault's half larger than the windows | stays | flow control |
| 8 | `a partial Fault's HEADERS too large for the ...` | a partial Fault's HEADERS too large for the client | stays | SETTINGS, wire octets |

## grpc_headers

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `calls that cannot reach a gRPC Stub get Trailers-Only ...` | calls answered from their HEADERS | stays | wire octets, RST_STREAM; the test that keeps those answers wired. The plans are engine/grpc_unserved_test.mbt `a call to a Mock without a set, to a ...`, engine/grpc_unserved_test.mbt `a call whose Host reaches no Mock, with ...` |

## grpc_health

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `health: a Check for \"\", sent as a message ...` | Check: SERVING, NOT_FOUND, no entry, the metric | stays | a service of the server, wire octets; the test that keeps health wired |
| 2 | `health: List gives SERVING for \"\" and each ...` | List, and Mocks without a set or without health | stays | a service of the server |
| 3 | `health: Watch, which streams, gets UNIMPLEMENTED ...` | Watch: UNIMPLEMENTED from the HEADERS | stays | wire octets, RST_STREAM |
| 4 | `health: once SIGTERM starts the drain, every ...` | NOT_SERVING during the drain | stays | signal, process |
| 5 | `health: a gRPC Stub on a health method answers ...` | a gRPC Stub on a health method | stays | a service of the server beside the Stubs |
| 6 | `health: a reply larger than the stream's ...` | a List larger than the window | stays | flow control |
| 7 | `health: gRPC's protocol checks come first, ...` | the protocol checks come first | stays | wire octets, `/metrics` |
| 8 | `health: the service answers over h2 on the ...` | health over TLS | stays | TLS |

## grpc_journal

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a call's entry records grpcStatus OK beside ...` | `grpcStatus` in entries, queries, verification and the unmatched list | stays | Admin API contract; the test that keeps a call's entry wired |
| 2 | `smock's INTERNAL answers to calls that reached ...` | a template that fails and a reply that does not fit: INTERNAL in the entry | covered | engine/grpc_failures_test.mbt `a gRPC Stub that cannot serve its content ...`, engine/grpc_octets_test.mbt `a rendered reply or detail that does ...`, engine/grpc_journal_test.mbt `the final-status method sets the gRPC ...`. Wire: grpc 5 for the template, grpc_ephemeral 3 and grpc_proto2 1 for the reply |
| 3 | `with --journal off, a call whose rendered ...` | the same with `--journal off` | stays | a setting of the process: the answers of a server without a Journal |
| 4 | `a rendered reply that a Variable set through ...` | a rendered reply deeper than 1024 levels, through a Variable | moved | engine/grpc_octets_test.mbt `a call whose rendered reply nests deeper ...`. The server has no copy of these words now, which the comment of the e2e test still names. Wire: grpc_ephemeral 3 and grpc_proto2 1; a Variable of the Admin API: variable_admin 1 |
| 5 | `a call's decoded body longer than --journal-body-limit ...` | a body cut at `--journal-body-limit`, its size the octets received | covered | engine/grpc_calls_test.mbt `a call's JSON is cut at the Journal's ...`. Wire of the setting: journal 8 |

## grpc_limits

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: a message of 10 MiB ...` | 10 MiB of empty Items refused, and its memory | stays | the process's memory, `/metrics` |
| 2 | `strings whose JSON passes --body-limit get ...` | strings whose JSON is larger than they are, and their memory | stays | the process's memory |
| 3 | `a message nested deeper than 100 gets INTERNAL, ...` | a depth of 100 and of 101, on each path | covered | protobuf/limits_test.mbt `messages nest 100 deep and no deeper through each ...`, protobuf/limits_test.mbt `messages nest 100 deep and no deeper through an ...`, engine/grpc_octets_test.mbt `a message that does not decode raises ...`. Wire of the answer, the empty Journal and the metric: grpc 4 |
| 4 | `a length that runs past its message, or past ...` | a length that runs past its message, in seven places | covered | protobuf/limits_test.mbt `a length that runs past its message, ...`, engine/grpc_octets_test.mbt `a message that does not decode raises ...`. Wire of the answer, the empty Journal and the metric: grpc 4 |
| 5 | `the JSON's limit is --body-limit, on every ...` | `--body-limit` on the JSON, for a health call too | stays | a setting of the process, a service of the server |
| 6 | `a message whose decoded JSON holds more values ...` | the bound on values, at one octet under and over | covered | engine/grpc_octets_test.mbt `the bounds on a decoded message are those ...`. Wire of the text with its two numbers: grpc_limits 7 |
| 7 | `9,500 empty Rows: a message of 19,000 octets ...` | 9,500 empty Rows refused, and its memory | stays | the process's memory; the test that keeps the bound on values wired |

## grpc_messages

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: an Order with the largest ...` | the Order of messages.md: Journal, condition, template, Near miss | stays | the test that keeps the decoded form wired |
| 2 | `every scalar type, 64-bit integers at their ...` | every scalar type, defaults, presence, enums, unknown fields, the last of two values | moved | protobuf/message_test.mbt `each scalar type at its largest value, ...`, protobuf/message_test.mbt `each signed scalar type at its smallest ...`, protobuf/message_test.mbt `fields without presence are printed at ...`, protobuf/message_test.mbt `a float prints in the shortest form that ...`, protobuf/message_test.mbt `an enum prints its value's name, the ...`, protobuf/message_test.mbt `the last value of a field wins, and unknown ...`, definitions/grpc_conditions_test.mbt `a field without presence meets a condition ...`, written for this row, with the texts of `order-twice` and `order-newer`. Wire: grpc_messages 1 |
| 3 | `a request message that does not parse, such ...` | a message that does not parse | covered | protobuf/message_test.mbt `a message that does not parse is an error ...`, engine/grpc_octets_test.mbt `a message that does not decode raises ...`. Wire of the answer, the empty Journal and the metric: grpc 4 |
| 4 | `smock check accepts a gRPC Stub whose input ...` | `smock check` passes input types with Timestamps and Structs | covered | definitions/grpc_stubs_test.mbt `an input type of fields of every scalar ...`, definitions/grpc_well_known_test.mbt `the ticket's example: a condition in ...`, definitions/grpc_well_known_test.mbt `conditions on a FieldMask, the wrappers ...`, definitions/grpc_dynamic_test.mbt `conditions on Struct, Value, ListValue ...`. None has a map of Timestamps, but the third has a list of them and a map of Durations, and the check follows the type of a map's values whatever it is. Wire: check 1 |

## grpc_metadata

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: an error with initial ...` | an error with initial metadata: HEADERS, then trailers | stays | wire octets; the test that keeps trailing metadata wired |
| 2 | `an OK reply sends its initial metadata in ...` | an OK reply's initial and trailing metadata | stays | wire octets |
| 3 | `an error without initial metadata is Trailers-Only, ...` | Trailers-Only, and when it is not | stays | wire octets |
| 4 | `with template on, metadata values render ...` | templated metadata, and a value that cannot be sent | stays | the only test in which a call's octets above 0x7E reach a template of its metadata. The rest is engine/grpc_metadata_test.mbt `with template on, metadata values render ...`, engine/grpc_metadata_test.mbt `a rendered metadata value outside 0x20 ...`, so it could be cut to that value |
| 5 | `smock check reports reserved names, names ...` | `smock check` on names and values of metadata | covered | definitions/grpc_metadata_test.mbt `names that gRPC reserves, that HTTP/2 ...`, definitions/grpc_metadata_test.mbt `names and values outside gRPC's grammar ...`, to which a `-bin` value in `headers` was added, grpc/metadata_test.mbt `a binary metadata value that is not base64 ...`. Wire of the command and its exit status: check 4 |

## grpc_metadata_size

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: under the default --header-size-limit, ...` | 20 KiB of static trailers refused, 9 KiB warned about | stays | exit status, log stream. The sizes are definitions/grpc_metadata_size_test.mbt `the ticket's example: under the default ...`, so it could be cut to `smock serve` |
| 2 | `smock check reads --header-size-limit and ...` | `--header-size-limit` in `smock check` and `smock serve` | stays | a setting of both commands |
| 3 | `an Ephemeral gRPC Stub whose static reply's ...` | an Ephemeral Stub over the limit: 400 | stays | Admin API status, a setting of the process |
| 4 | `the ticket's example: a templated reply that ...` | rendered trailers over the client's header list limit | stays | SETTINGS, the server measures the block it sends |
| 5 | `a templated reply whose trailers or header ...` | rendered metadata over `--header-size-limit` | stays | the server measures the block it sends |

## grpc_mockoon_log

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `mockoon: a gRPC call that a Stub answers, ...` | the Transaction lines of gRPC calls | stays | log stream; the test that keeps the mockoon format wired for calls |

## grpc_proto2

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: an Order with the id ...` | a proto2 message without a required field, in and out | stays | the test that keeps proto2 types wired. Its templated call and grpc_ephemeral 3 keep the entry of a reply that does not fit wired, so that call stays, whatever else is cut |
| 2 | `proto2 fields are journaled only when set; ...` | presence, closed enums, packed scalars, strings that are not UTF-8 | moved | protobuf/proto2_test.mbt `the ticket's example: an Order with the ...`, protobuf/proto2_test.mbt `proto2 fields print only when set, at ...`, to which the unpacked `sizes` were added, protobuf/proto2_test.mbt `an unknown value of a closed enum is ...`, protobuf/proto2_test.mbt `a proto2 string that is not UTF-8 is ...`, definitions/grpc_proto2_test.mbt `a condition on a proto2 message sees ...`, written for this row. Wire: grpc_proto2 1 |
| 3 | `a reply of a proto2 type has protoc's bytes: ...` | a proto2 reply has protoc's bytes | covered | protobuf/proto2_test.mbt `a Parcel has protoc's bytes: proto2 fields ...`. Wire: grpc_proto2 1 |
| 4 | `smock check refuses a static reply without ...` | `smock check` on required fields, closed enums, editions files and MessageSets | covered | definitions/grpc_proto2_test.mbt `the ticket's example: a method of proto2 ...`, definitions/grpc_proto2_test.mbt `a condition on a closed enum takes only ...`, definitions/grpc_proto2_test.mbt `a method whose types are, or reach, types ...`. Wire of the command and its exit status: check 4 |

## grpc_reflection

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `reflection: each request kind, v1 and v1alpha ...` | each request kind, v1 and v1alpha | stays | a service of the server; the test that keeps reflection wired |
| 2 | `reflection: a request on a stream the client ...` | a stream the client keeps open | stays | wire octets, RST_STREAM |
| 3 | `reflection: a reload that turns reflection ...` | a reload between HEADERS and message | stays | file system, socket |
| 4 | `reflection: a reply larger than the stream's window, to a request on ...` | a large reply to an open stream | stays | flow control |
| 5 | `reflection: a reply larger than the stream's window, to a request that ...` | a large reply to a stream that ends meanwhile | stays | flow control |
| 6 | `reflection: the health service is described ...` | the health service's descriptor | stays | a service of the server |
| 7 | `reflection: a Mock that does not turn health ...` | a Mock without health | stays | a service of the server |
| 8 | `reflection: a Mock that does not turn reflection ...` | a Mock without reflection, and the protocol checks | stays | wire octets |
| 9 | `reflection: a gRPC Stub on reflection's method, ...` | a gRPC Stub on reflection's method | stays | a service of the server beside the Stubs |
| 10 | `reflection: the service answers over h2 on ...` | reflection over TLS | stays | TLS |

## grpc_render

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a gRPC Stub's static reply: smock render ...` | a static reply rendered by the command and the Admin API | covered | engine/grpc_render_test.mbt `a gRPC Stub's static reply renders as ...`: the same JSON, but for `time` and `seed`, which it sets otherwise. Wire of both ways, with `grpc` and the initial metadata's place: grpc_render 2 |
| 2 | `the ticket's example: smock render and the ...` | `hello-unknown` rendered: status, message, trailer, detail | stays | exit status, stdout, Admin API contract; the test that keeps rendering a gRPC Stub wired |
| 3 | `a sample whose body is not a message of the ...` | a sample that is not a message: status 1, and 400 | stays | exit status, stderr, Admin API code |
| 4 | `a sample made with GET and no gRPC content ...` | a sample with GET and no gRPC content type | covered | engine/grpc_render_test.mbt `the Stub's kind decides: a gRPC Stub ...`. Wire: grpc_render 2; a failed condition in the output: render 4 |
| 5 | `a sample whose message would hold more values ...` | a sample over the bound on values | covered | engine/grpc_render_test.mbt `a sample's body that is not a message ...`, with the same 618 and 619 rows and words. Wire of a refused sample: grpc_render 3 |

## grpc_replies

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the gRPC Stubs' example: a static reply with ...` | a static reply of an int64, an enum and a list | stays | wire octets; the test that keeps the encoded reply wired |
| 2 | `static replies with both spellings of names, ...` | static replies of the other types | covered | protobuf/encode_test.mbt `every scalar type at its largest value, ...`, protobuf/encode_test.mbt `every signed scalar type at its smallest ...`, protobuf/encode_test.mbt `repeated fields are packed, unless a ...`, protobuf/encode_test.mbt `map entries are sorted by key, each with ...`, protobuf/encode_test.mbt `a message, a proto3 optional field and ...`, definitions/grpc_stubs_test.mbt `a static reply is encoded when the files ...`, engine/grpc_octets_test.mbt `a Stub without json answers an empty ...` (no `json`). Wire: grpc_replies 1 |
| 3 | `a templated reply is rendered from the request, ...` | a templated reply is rendered, read as ProtoJSON and encoded | covered | engine/grpc_replies_test.mbt `the plan of a reply, as written or templated, ...`, engine/grpc_octets_test.mbt `a Stub without json answers an empty ...`, engine/grpc_metadata_test.mbt `with template on, metadata values render ...` (its header). Wire: grpc_messages 1, grpc_conditions 4, grpc_metadata 4 |
| 4 | `a templated reply that does not fit the output ...` | a templated reply that does not fit | covered | engine/grpc_octets_test.mbt `a rendered reply or detail that does ...`; the words for each kind of value are protobuf/encode_test.mbt `JSON that is not a message of the type ...`. Wire: grpc_ephemeral 3 and grpc_proto2 1 |
| 5 | `smock check reports a static reply that is ...` | `smock check` on a static reply, and on output types that reach Struct and Value | covered | definitions/grpc_stubs_test.mbt `a gRPC Stub's json reply is read as ProtoJSON ...`, protobuf/encode_test.mbt `JSON that is not a message of the type ...`, definitions/grpc_stubs_test.mbt `a gRPC Stub's json reply gets no Content-Type, ...` (a templated one), definitions/grpc_dynamic_test.mbt `conditions on Struct, Value, ListValue ...`, definitions/grpc_stubs_test.mbt `a method whose input or output type comes ...` (a type of a proto2 file). Wire of the command and its exit status: check 4 |

## grpc_request_metadata

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: a -bin condition written ...` | a `-bin` condition, padded and unpadded calls, `baggage` | stays | the server strips the padding; the test that keeps request metadata wired |
| 2 | `every field of a call's metadata is a header, ...` | every metadata field is a header | stays | wire octets as HPACK carries them |
| 3 | `-bin values lose their padding in each comma-separated ...` | `-bin` values with commas, in conditions, `$not` and a pattern | stays | only the server strips the padding of a call, and no other e2e test sends a value with a comma. The rest is engine/grpc_render_test.mbt `binary metadata in the sample loses its ...`, to which the ten cases were added, definitions/grpc_metadata_test.mbt `a gRPC Stub's exact headers conditions ...`, grpc/metadata_test.mbt `a call's binary metadata loses the padding ...`, so it could be cut to `AAA=,BBB=`. Could go if grpc_request_metadata 1 sent that value |
| 4 | `Journal filters see a call's -bin metadata ...` | the Journal's filters on `-bin` values; HTTP requests keep their padding | stays | only the server strips the padding, for gRPC calls alone |
| 5 | `each call's Session comes from its baggage ...` | two Sessions on one connection | stays | the only test of two Sessions on one HTTP/2 connection |
| 6 | `--session-header and --session-member say ...` | `--session-header` and `--session-member` | stays | settings of the process |

## grpc_sets

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `two Mocks whose sets define one package in ...` | two Mocks with two versions of a package | stays | the test that keeps one set per Mock wired, on which the rows of descriptor_set lean |
| 2 | `a reload between a call's HEADERS and the ...` | a reload between HEADERS and the end of the request | stays | file system, socket |
| 3 | `a set swapped by reloads while calls run: ...` | reloads while calls run | stays | file system, socket; the row of descriptor_set leans on it |

## grpc_state

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a create, then get Scenario over gRPC: a ...` | a Scenario over gRPC and HTTP | stays | the test that keeps Scenarios of gRPC Stubs wired |
| 2 | `gRPC Stubs write and read Variables: a call's ...` | Variables over gRPC and HTTP | stays | the test that keeps Variables of gRPC Stubs wired |
| 3 | `gRPC Stubs write and read Data buckets: an ...` | Data buckets over gRPC and HTTP | stays | the test that keeps Data buckets of gRPC Stubs wired |
| 4 | `weighted responses pick a reply for each ...` | weighted responses, each entry with the one picked | stays | Admin API JSON: the only e2e test that reads a `responseIndex` in the Journal. The rest is engine/grpc_status_test.mbt `weighted responses that mix OK and an ...`, to which three responses and their indexes were added. Could go if grpc_status 3 read it |

## grpc_status

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a Stub answers with each of gRPC's seventeen ...` | the seventeen statuses | stays | wire octets; the test that keeps statuses wired. The numbers are grpc/status_test.mbt `the seventeen status codes have gRPC's ...`, so it could be cut to OK and one error |
| 2 | `a message is percent-encoded and decoded ...` | percent-encoded messages, one on OK | stays | wire octets: the server encodes the message, in HEADERS and in trailers. The encoding is grpc/status_message_test.mbt `gRPC's interop message, with controls, ...`, grpc/status_message_test.mbt `a space at either end becomes %20, and ...` |
| 3 | `weighted responses that mix OK and an error ...` | weighted responses with an error | stays | the test that keeps weighted responses of gRPC Stubs wired. The choice is engine/grpc_status_test.mbt `weighted responses that mix OK and an ...` |
| 4 | `smock check reports an error reply that also ...` | `smock check` on `json` with an error, `grpc` on an HTTP Stub, an unknown status | covered | definitions/grpc_status_test.mbt `an error reply that also gives json is ...`, definitions/grpc_status_test.mbt `grpc on an HTTP Stub is a load error`, definitions/grpc_status_test.mbt `a status that is not one of gRPC's seventeen ...`. Wire of the command and its exit status: check 4 |

## grpc_stubs

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `smock check passes a gRPC Stub without status, ...` | `smock check` passes a gRPC Stub without `status`, and names an unknown field | covered | definitions/grpc_stubs_test.mbt `a Stub whose exact path names a unary ...`, definitions/grpc_stubs_test.mbt `a gRPC Stub's json reply is read as ProtoJSON ...`. Wire: check 1 and 4 |
| 2 | `an HTTP/1.1 POST to a gRPC Stub's path gets ...` | an HTTP POST to a gRPC Stub's path | covered | engine/grpc_stubs_test.mbt `an HTTP POST to a gRPC Stub's path matches ...`, engine/grpc_unmatched_test.mbt `an unmatched call is planned UNIMPLEMENTED ...` (`noMatch`). Wire: grpc_detection 3 |
| 3 | `smock check refuses each field that makes ...` | `smock check` on fields that make no sense on a gRPC Stub, and on the method | covered | definitions/grpc_stubs_test.mbt `fields that make no sense on a gRPC Stub ...`, definitions/grpc_stubs_test.mbt `a gRPC Stub's method may be left out, ...`. Wire of the command and its exit status: check 4 |
| 4 | `llm in a gRPC Stub's response or in an element ...` | `llm` on a gRPC Stub: a reload, an Ephemeral Stub, `smock check`, the startup | covered | definitions/grpc_stubs_test.mbt `fields that make no sense on a gRPC Stub ...`, to which `llm` in a single response was added; every way reads a Stub by the same code. Wire: reload 2, grpc_ephemeral 2, check 4, e2e/serve_test.mbt `with an invalid definition set, smock ...` |
| 5 | `smock check warns about an HTTP Stub of a ...` | `smock check` warns about a path that looks like a gRPC method | covered | definitions/grpc_stubs_test.mbt `an HTTP Stub of a Mock with a set whose ...`, definitions/grpc_stubs_test.mbt `a Stub whose exact path names a unary ...`. Wire of a warning and exit status 0: check 2 |

## grpc_unmatched

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `a call without the metadata a Stub requires ...` | an unmatched call: the answer, the whole entry, the unmatched list, the metric | stays | wire octets, Admin API contract, `/metrics`; the test that keeps the unmatched call and its trailer wired |
| 2 | `a Mock's noMatch status and headers never ...` | `noMatch` never reaches a call, and answers an HTTP request to the same path | covered | engine/grpc_unmatched_test.mbt `an unmatched call is planned UNIMPLEMENTED ...`, to which the HTTP request and its entry were added. Wire: grpc_unmatched 1, date 3 (`noMatch.headers`) |
| 3 | `an unmatched call to a Mock without gRPC ...` | no Near miss and no trailer for a Mock without gRPC Stubs | covered | engine/grpc_calls_test.mbt `an unmatched call's Near miss is chosen ...`, to which this Mock was added. Wire: grpc_unmatched 1; an answer without the trailer: grpc_headers 1 |

## grpc_well_known

| Row | Test | Checks | Verdict | Why, or where |
| ---: | --- | --- | --- | --- |
| 1 | `the ticket's example: a Timestamp 1.5 s after ...` | a Timestamp and a Duration, in and out | stays | the test that keeps well-known types wired |
| 2 | `every type in its printed form, from protoc-encoded ...` | every type in its printed form, conditions on it, replies in other forms | moved | protobuf/well_known_test.mbt `every type in its printed form: Timestamp, ...`, protobuf/well_known_test.mbt `a message of a well-known type is printed ...`, protobuf/well_known_test.mbt `replies in the printed forms have protoc's ...`, definitions/grpc_well_known_test.mbt `conditions in the printed forms hold ...`, written for this row, definitions/grpc_well_known_test.mbt `conditions on a FieldMask, the wrappers ...`. Wire: grpc_well_known 1 |
| 3 | `a well-known type as a method's whole input ...` | a type as a method's whole input or output | covered | definitions/grpc_well_known_test.mbt `a well-known type as a method's whole ...`, to which the messages that meet the conditions were added, protobuf/well_known_test.mbt `a well-known type is printed in its form ...`, protobuf/well_known_test.mbt `a well-known type as a method's whole ...`, to which `"0.1"` was added, engine/grpc_octets_test.mbt `a call's message is decoded with the ...`. Wire: grpc_well_known 1, grpc_dynamic 2 (whole types) |
| 4 | `a templated reply renders a request's Timestamp ...` | a templated Timestamp and Duration, one out of range, and a request out of range | stays | the only test in which a well-known type goes through a templated reply; the sets of the engine's tests have no message with one. The two failures are engine/grpc_octets_test.mbt `a rendered reply or detail that does ...` (a Duration, by the same words), protobuf/well_known_test.mbt `a Timestamp or a Duration out of its ...` and engine/grpc_octets_test.mbt `a message that does not decode raises ...`, so it could be cut to its first call: grpc_ephemeral 3 and grpc_proto2 1 keep the entry of a reply that does not fit wired, and grpc 4 a call that does not decode |
| 5 | `smock check refuses a condition that ProtoJSON ...` | `smock check` on conditions in forms smock never prints, and a reply out of range | covered | definitions/grpc_well_known_test.mbt `the ticket's example: a condition in ...`, definitions/grpc_well_known_test.mbt `conditions on a FieldMask, the wrappers ...`, definitions/grpc_well_known_test.mbt `a static reply with a value out of its ...`. Wire of the command and its exit status: check 4 |
