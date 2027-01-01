// Seam 1 property test of the match index: for generated definition sets
// and requests, the engine that finds Stubs through the index gives the
// same outcome as the one that tries every Stub in matching order. Some
// Stubs have Scenario clauses, and each case sends a sequence of requests
// with Sessions, so both engines must also make the same moves. Some are
// CRUD Stubs, whose paths ordinary Stubs share, and some ordinary Stubs
// write data with `dataWrites`; the requests list, read, create, replace,
// update and delete, so both engines must also leave the same data.
//
// Each case is generated from its own seed, derived from its number. A
// failure names the case; `check_index_case(<case>, IndexTally())` in a test
// of its own replays it.

///|
/// One engine that finds Stubs through the match index and one that tries
/// every Stub in matching order, serving the same snapshot.
struct Twins {
  indexed : @engine.Engine
  linear : @engine.Engine
}

///|
/// Builds both engines from Definition files given as (name, JSON text)
/// pairs. Fails if the set is invalid.
fn twins(files : Array[(String, String)]) -> Twins raise {
  let set : @definitions.DefinitionSet = {
    files: files.map(file => (file.0, @utf8.encode(file.1))),
    body_files: [],
  }
  match @definitions.load(set) {
    Ok(snapshot) =>
      {
        indexed: @engine.Engine(snapshot),
        linear: @engine.Engine(snapshot, match_index=false),
      }
    Err(diagnostics) => fail(diagnostics.map(d => d.to_string()).join("\n"))
  }
}

///|
/// Sends `request`, with `session`, by default none, to both engines, each with a random
/// source seeded the same way, and returns the outcome. Fails, showing both,
/// when the outcomes differ in any part: the response plan, the Journal
/// entry, the Near miss or the Scenario move.
fn Twins::send(
  self : Twins,
  request : @engine.Request,
  session~ : String? = None,
) -> @engine.Outcome raise {
  let indexed = self.indexed.handle(
    request,
    session~,
    now=fixed_now,
    rand=@prng.Generator(1),
  )
  let linear = self.linear.handle(
    request,
    session~,
    now=fixed_now,
    rand=@prng.Generator(1),
  )
  let (with_index, in_order) = (
    "\{describe(indexed)}\nentry: \{entry_json(indexed)}\nscenario: \{moved(indexed)}",
    "\{describe(linear)}\nentry: \{entry_json(linear)}\nscenario: \{moved(linear)}",
  )
  if with_index != in_order {
    fail("with the index:\n\{with_index}\n\nin matching order:\n\{in_order}")
  }
  indexed
}

///|
/// The Journal entry of `outcome` as compact JSON, or `none`.
fn entry_json(outcome : @engine.Outcome) -> String {
  match outcome.journal {
    Some(entry) => entry.to_json().stringify()
    None => "none"
  }
}

///|
/// The value of the bucket `items` of each generated Mock, as each
/// generated Session sees it, one per line, in the engine `engine`.
fn generated_data(engine : @engine.Engine) -> String raise {
  let out = []
  for mock in ["m", "o"] {
    for session in generated_sessions {
      let bucket = engine.read_data(mock~, session~, bucket="items")
      out.push(
        "\{mock} \{@debug.to_string(session)}: \{bucket.value.stringify()}",
      )
    }
  }
  out.join("\n")
}

///|
/// How many definition sets the property test generates.
let index_cases : Int32 = 300

///|
/// How many requests each generated definition set is checked with.
let index_requests_per_case : Int32 = 40

///|
/// What the generated requests matched, to show that the property test
/// reaches every kind of Stub and requests that match nothing, Stubs with
/// operators, cookie, `form` or `xml` conditions, Stubs that move a
/// Scenario or keep its state, CRUD Stubs, and writes.
struct IndexTally {
  /// The number of requests per kind of Stub that answered them: `exact
  /// path`, `path pattern`, `no path` or `crud` for a Stub from a
  /// Definition file, `ephemeral` for an Ephemeral Stub, or `no match`; the
  /// numbers answered
  /// by a Stub from a Definition file with an operator, with a cookie
  /// condition, with a `form` condition and with an `xml` condition; the
  /// number answered by a
  /// Stub with a Scenario clause that moved its Scenario to another state,
  /// or kept it in the same one; the number of each CRUD operation, from a
  /// file or an Ephemeral Stub, whatever its answer; and the numbers of
  /// requests that wrote a Data bucket by a CRUD Stub and by `dataWrites`.
  counts : Map[String, Int32]
}

///|
fn IndexTally::IndexTally() -> IndexTally {
  {
    counts: Map::from_array([
      ("exact path", 0),
      ("path pattern", 0),
      ("no path", 0),
      ("crud", 0),
      ("ephemeral", 0),
      ("no match", 0),
      ("with an operator", 0),
      ("with a cookie condition", 0),
      ("with a form condition", 0),
      ("with an xml condition", 0),
      ("Scenario moved", 0),
      ("Scenario kept", 0),
      ("crud list", 0),
      ("crud create", 0),
      ("crud read", 0),
      ("crud replace", 0),
      ("crud update", 0),
      ("crud delete", 0),
      ("written by a CRUD Stub", 0),
      ("written by dataWrites", 0),
    ]),
  }
}

///|
fn IndexTally::to_string(self : IndexTally) -> String {
  self.counts.iter().map(entry => "\{entry.0}: \{entry.1}").join("\n")
}

///|
test "the match index picks the same Stub, makes the same Scenario moves and leaves the same data as the matching order, for generated definition sets, Ephemeral Stubs and requests with Sessions" {
  let tally = IndexTally()
  for case in 0..<index_cases {
    check_index_case(case, tally)
  }
  inspect(
    tally.to_string(),
    content=(
      #|exact path: 424
      #|path pattern: 1147
      #|no path: 1119
      #|crud: 927
      #|ephemeral: 428
      #|no match: 7955
      #|with an operator: 596
      #|with a cookie condition: 204
      #|with a form condition: 8
      #|with an xml condition: 3
      #|Scenario moved: 139
      #|Scenario kept: 373
      #|crud list: 193
      #|crud create: 163
      #|crud read: 321
      #|crud replace: 116
      #|crud update: 127
      #|crud delete: 128
      #|written by a CRUD Stub: 147
      #|written by dataWrites: 225
    ),
  )
}

///|
/// Generates definition set number `case` and its requests from the seed
/// of `case`, adds the same generated Ephemeral Stubs to both engines,
/// drawn from a seed of their own, and checks every request against both
/// engines, adding what it matched to `tally`. After the requests, both
/// engines must hold the same data.
fn check_index_case(case : Int32, tally : IndexTally) -> Unit raise {
  let rand = @random.Rand::chacha8(seed=index_case_seed(case))
  let generated = gen_definition_set(rand)
  let files = generated.files
  let twins = twins(files) catch {
    Failure(message) =>
      fail(
        "case \{case}: the generated set is invalid:\n\{message}\n\{show_files(files)}",
      )
    e => raise e
  }
  let sessions = @random.Rand::chacha8(seed=ephemeral_case_seed(case))
  let ephemeral = gen_ephemeral_stubs(sessions)
  for stub in ephemeral {
    let (mock, session, json) = stub
    let _ = twins.indexed.add_ephemeral_stub(mock~, session~, json)
    let _ = twins.linear.add_ephemeral_stub(mock~, session~, json)
  }
  let shown_files = show_files(files) +
    ephemeral
    .map(stub => {
      "\nEphemeral Stub of \{stub.0} for \{@debug.to_string(stub.1)}: \{stub.2.stringify()}"
    })
    .join("")
  for _ in 0..<index_requests_per_case {
    let request = gen_request(rand)
    let session = gen_session(sessions)
    let outcome = twins.send(request, session~) catch {
      Failure(message) =>
        fail(
          (
            $|case \{case}: the engines disagree on
            $|  \{request.meth} \{request.target}
            $|  headers: \{@debug.to_string(request.headers)}
            $|  body: \{text(request.body)}
            $|  session: \{@debug.to_string(session)}
            $|Definition files:
            $|\{shown_files}
            $|
            $|\{message}
          ),
        )
      e => raise e
    }
    let kind = match matched_id(outcome) {
      Some(id) if id.has_prefix("eph-") => "ephemeral"
      Some(id) => generated.kinds.get(id).unwrap_or("unknown Stub \{id}")
      None => "no match"
    }
    tally.counts[kind] = tally.counts.get(kind).unwrap_or(0) + 1
    if matched_id(outcome) is Some(id) && generated.with_operators.contains(id) {
      tally.counts["with an operator"] = tally.counts["with an operator"] + 1
    }
    if matched_id(outcome) is Some(id) && generated.with_cookies.contains(id) {
      tally.counts["with a cookie condition"] = tally.counts["with a cookie condition"] +
        1
    }
    if matched_id(outcome) is Some(id) && generated.with_form.contains(id) {
      tally.counts["with a form condition"] = tally.counts["with a form condition"] +
        1
    }
    if matched_id(outcome) is Some(id) && generated.with_xml.contains(id) {
      tally.counts["with an xml condition"] = tally.counts["with an xml condition"] +
        1
    }
    if outcome.scenario is Some({ from, to, .. }) {
      let kind = if from == to { "Scenario kept" } else { "Scenario moved" }
      tally.counts[kind] = tally.counts.get(kind).unwrap_or(0) + 1
    }
    if outcome.journal is Some(entry) {
      if entry.crud is Some(call) {
        let kind = "crud \{call.op.name()}"
        tally.counts[kind] = tally.counts[kind] + 1
      }
      if entry.data_written.length() > 0 {
        let kind = if entry.crud is Some(_) {
          "written by a CRUD Stub"
        } else {
          "written by dataWrites"
        }
        tally.counts[kind] = tally.counts[kind] + 1
      }
    }
  }
  let (with_index, in_order) = (
    generated_data(twins.indexed),
    generated_data(twins.linear),
  )
  if with_index != in_order {
    fail(
      (
        $|case \{case}: the engines hold different data
        $|Definition files:
        $|\{shown_files}
        $|
        $|with the index:
        $|\{with_index}
        $|
        $|in matching order:
        $|\{in_order}
      ),
    )
  }
}

///|
/// The 32-byte seed of case number `case`.
fn index_case_seed(case : Int32) -> Bytes {
  let number = case.to_string().pad_start(5, '0')
  @utf8.encode("smock-match-index-property-\{number}")
}

///|
/// The 32-byte seed of the Ephemeral Stubs and Sessions of case number
/// `case`.
fn ephemeral_case_seed(case : Int32) -> Bytes {
  let number = case.to_string().pad_start(5, '0')
  @utf8.encode("smock-match-index-sessions-\{number}")
}

///|
/// Definition files as (name, JSON text), one per line.
fn show_files(files : Array[(String, String)]) -> String {
  files.map(file => "\{file.0}: \{file.1}").join("\n")
}

///|
/// The Sessions of the generated requests and Ephemeral Stubs.
let generated_sessions : Array[String?] = [None, Some("s"), Some("t")]

///|
/// One of the Sessions, drawn from `rand`.
fn gen_session(rand : @random.Rand) -> String? {
  generated_sessions[rand.int(limit=generated_sessions.length())]
}

///|
/// Generates up to four Ephemeral Stubs, as (Mock, Session, Stub without
/// `id` and `mock`), in the order they are added.
fn gen_ephemeral_stubs(rand : @random.Rand) -> Array[(String, String?, Json)] {
  let out = []
  for i in 0..<rand.int(limit=5) {
    guard gen_stub(rand, "e\{i}").0 is Object(stub) else { continue }
    let mock = match stub.get("mock") {
      Some(String(mock)) => mock
      _ => "m"
    }
    let ephemeral = stub.copy()
    ephemeral.remove("id")
    ephemeral.remove("mock")
    out.push((mock, gen_session(rand), Json::object(ephemeral)))
  }
  out
}

///|
/// A generated definition set: its Definition files as (name, JSON text),
/// the kind of path condition of each Stub, by Stub ID, the IDs of the
/// Stubs with an operator in a query, header, cookie, `json`, `form` or
/// `xml` condition, and the IDs of the Stubs with a cookie condition, with
/// a `form` condition and with an `xml` condition.
struct GeneratedSet {
  files : Array[(String, String)]
  kinds : Map[String, String]
  with_operators : Set[String]
  with_cookies : Set[String]
  with_form : Set[String]
  with_xml : Set[String]
}

///|
/// One of `choices`, drawn from `rand`.
fn pick(rand : @random.Rand, choices : Array[String]) -> String {
  choices[rand.int(limit=choices.length())]
}

///|
/// Whether a draw from `rand` that succeeds `percent` times in 100
/// succeeds.
fn chance(rand : @random.Rand, percent : Int32) -> Bool {
  rand.int(limit=100) < percent
}

///|
/// Generates a definition set of two Mocks, `m`, the Default Mock, and
/// `o`, each with the keyed Data bucket `items`, whose Stubs are spread
/// over one to four files. The Stubs mix exact, pattern, operator, `json`,
/// `form` and `xml` conditions, and CRUD Stubs, some with a priority and
/// some without, and many share exact paths and priorities, so that ties
/// are decided by file-name order and position in the file.
fn gen_definition_set(rand : @random.Rand) -> GeneratedSet {
  let names = ["a.json", "B.json", "b.json", "aa.json", "10.json", "9.json"]
  rand.shuffle(names.length(), (i, j) => names.swap(i, j))
  let files = [
    (
      "mocks.json",
      (
        #|{ "mocks": [
        #|  { "name": "m", "hosts": ["m.test"], "default": true },
        #|  { "name": "o", "hosts": ["o.test"] } ],
        #|  "data": [
        #|  { "mock": "m", "name": "items", "key": "id", "json": [{ "id": "b" }, { "id": 1 }, { "id": "a b" }] },
        #|  { "mock": "o", "name": "items", "key": "id", "json": [{ "id": "c" }] } ] }
      ),
    ),
  ]
  let kinds = Map([])
  let with_operators = Set([])
  let with_cookies = Set([])
  let with_form = Set([])
  let with_xml = Set([])
  let mut next_id = 0
  for name in names[:1 + rand.int(limit=4)] {
    let stubs = []
    for _ in 0..<rand.int(limit=9) {
      let id = "s\{next_id}"
      next_id += 1
      let (stub, kind) = gen_stub(rand, id)
      stubs.push(stub)
      kinds[id] = kind
      if stub.stringify().contains("\"$") {
        with_operators.insert(id)
      }
      if stub.stringify().contains("\"cookies\"") {
        with_cookies.insert(id)
      }
      if stub.stringify().contains("\"form\"") {
        with_form.insert(id)
      }
      if stub.stringify().contains("\"xml\"") {
        with_xml.insert(id)
      }
    }
    let file : Json = { "stubs": Json::array(stubs) }
    files.push((name, file.stringify()))
  }
  { files, kinds, with_operators, with_cookies, with_form, with_xml, }
}

///|
/// Generates the Stub `id` and the kind of its path condition: `exact
/// path`, `path pattern` or `no path`; or a CRUD Stub of the bucket
/// `items`, at a path that ordinary Stubs and requests use too, and its
/// kind, `crud`. Some ordinary Stubs write `items` with `dataWrites`.
fn gen_stub(rand : @random.Rand, id : String) -> (Json, String) {
  let stub : Map[String, Json] = {
    "id": Json::string(id),
    "mock": Json::string(if chance(rand, 85) { "m" } else { "o" }),
    "response": { "status": 200, "body": Json::string(id) },
  }
  if chance(rand, 60) {
    stub["priority"] = Json::number(
      [-1, 0, 0, 1, 2][rand.int(limit=5)].to_double(),
    )
  }
  if chance(rand, 12) {
    stub.remove("response")
    stub["crud"] = {
      "bucket": "items",
      "path": Json::string(pick(rand, ["/a", "/a", "/a/b", "/A", "/b"])),
    }
    return (Json::object(stub), "crud")
  }
  let request : Map[String, Json] = Map([])
  if chance(rand, 70) {
    request["method"] = Json::string(pick(rand, ["GET", "GET", "POST", "get"]))
  }
  let kind = match rand.int(limit=100) {
    n if n < 60 => {
      request["path"] = Json::string(
        pick(rand, ["/", "/a", "/a/b", "/A", "/a b", "/é", "/a/"]),
      )
      "exact path"
    }
    n if n < 85 => {
      request["path"] = gen_pattern(rand, [
        "/a.*", "/[aA]", ".*", "/a/[^/]+", "/(é|a b)",
      ])
      "path pattern"
    }
    _ => "no path"
  }
  if chance(rand, 25) {
    request["query"] = gen_value_conditions(
      rand,
      ["q", "tag"],
      ["1", "2", "a b"],
      ["[0-9]+", "a.*"],
    )
  }
  if chance(rand, 25) {
    request["headers"] = gen_value_conditions(
      rand,
      ["X-Id", "x-id", "Accept"],
      ["1", "2", "json"],
      ["[0-9]", "j.*"],
    )
  }
  if chance(rand, 20) {
    request["cookies"] = gen_value_conditions(
      rand,
      ["s", "S"],
      ["1", "\"1\""],
      ["[0-9]+", "\".*\""],
    )
  }
  if chance(rand, 25) {
    request["body"] = match rand.int(limit=5) {
      0 => Json::string(pick(rand, ["hi", "{\"k\":1}"]))
      1 => gen_pattern(rand, ["h.*", "\\{.*"])
      3 =>
        if chance(rand, 10) {
          { "form": Json::empty_object() }
        } else {
          {
            "form": gen_value_conditions(
              rand,
              ["k", "v", "a b"],
              ["1", "2", "a b"],
              ["[0-9]+"],
            ),
          }
        }
      2 =>
        {
          "xml": gen_value_conditions(
            rand,
            ["/k", "/k/@v", "/a/k"],
            ["1", "2"],
            ["[0-9]+"],
          ),
        }
      _ => {
        let values : Array[Json] = [
          { "k": 1 },
          { "k": [1, 2] },
          Json::empty_object(),
          { "k": { "$includes": 2 } },
          { "z": { "$exists": false } },
          { "$not": { "k": 1 } },
        ]
        { "json": values[rand.int(limit=values.length())] }
      }
    }
  }
  if request.length() > 0 {
    stub["request"] = Json::object(request)
  }
  if chance(rand, 35) {
    stub["scenario"] = gen_scenario_clause(rand)
  }
  if chance(rand, 15) {
    stub["dataWrites"] = gen_data_writes(rand)
  }
  (Json::object(stub), kind)
}

///|
/// One or two writes to the keyed bucket `items`, of every op, some by a
/// key that items have, some by one that none has, and some by a key the
/// request's path gives.
fn gen_data_writes(rand : @random.Rand) -> Json {
  let writes : Array[Json] = [
    { "op": "append", "bucket": "items", "value": { "n": 1 } },
    { "op": "append", "bucket": "items", "value": { "id": "b" } },
    { "op": "merge", "bucket": "items", "key": "1", "value": { "seen": true } },
    {
      "op": "merge",
      "bucket": "items",
      "key": "${path[1] ?? 'x'}",
      "value": { "seen": "${path}" },
    },
    { "op": "set", "bucket": "items", "key": "b", "value": { "v": 2 } },
    { "op": "set", "bucket": "items", "value": [{ "id": 1 }] },
    { "op": "remove", "bucket": "items", "key": "${path[1] ?? 'x'}" },
    { "op": "remove", "bucket": "items", "key": "a b" },
  ]
  Json::array(
    Array::makei(1 + rand.int(limit=2), _ => {
      writes[rand.int(limit=writes.length())]
    }),
  )
}

///|
/// A Scenario clause on one of two Scenarios, with `requires`, `moveTo` or
/// both, each one of three states, `Started` among them.
fn gen_scenario_clause(rand : @random.Rand) -> Json {
  let states = ["Started", "X", "Y"]
  let clause : Map[String, Json] = {
    "name": Json::string(pick(rand, ["a", "b"])),
  }
  match rand.int(limit=3) {
    0 => clause["requires"] = Json::string(pick(rand, states))
    1 => clause["moveTo"] = Json::string(pick(rand, states))
    _ => {
      clause["requires"] = Json::string(pick(rand, states))
      clause["moveTo"] = Json::string(pick(rand, states))
    }
  }
  Json::object(clause)
}

///|
/// A pattern condition with one of `patterns`.
fn gen_pattern(rand : @random.Rand, patterns : Array[String]) -> Json {
  { "pattern": Json::string(pick(rand, patterns)) }
}

///|
/// One or two query, header or cookie conditions, named from `names`, each
/// exactly one of `exact` or one of `patterns`, sometimes negated with
/// `$not`, or `$exists`, true or false.
fn gen_value_conditions(
  rand : @random.Rand,
  names : Array[String],
  exact : Array[String],
  patterns : Array[String],
) -> Json {
  let conditions : Map[String, Json] = Map([])
  for _ in 0..<(1 + rand.int(limit=2)) {
    let condition = if chance(rand, 70) {
      Json::string(pick(rand, exact))
    } else {
      gen_pattern(rand, patterns)
    }
    conditions[pick(rand, names)] = match rand.int(limit=10) {
      0 | 1 => { "$not": condition }
      2 => { "$exists": Json::boolean(chance(rand, 50)) }
      _ => condition
    }
  }
  Json::object(conditions)
}

///|
/// Generates a request to one of the Mocks, or to an unknown Host that the
/// Default Mock answers. Paths are written as clients send them, sometimes
/// percent-encoded, some query parameters and headers are repeated,
/// cookies come in up to two Cookie fields, and some bodies are forms, with
/// or without the form Content-Type. Some paths are item paths of the
/// generated CRUD Stubs, with keys that items have, and some bodies are
/// JSON objects, with or without a key, for creates, replaces and updates.
fn gen_request(rand : @random.Rand) -> @engine.Request {
  let path = pick(rand, [
    "/", "/a", "/a", "/a/b", "/a/b", "/A", "/a%20b", "/%C3%A9", "/a/", "/a/c", "/b",
    "/a%2Fb", "", "http://o.test/a", "/a/1", "/a/a%20b", "/b/c", "/a/b/1", "/A/2",
  ])
  let query = pick(rand, [
    "", "", "?q=1", "?tag=1&tag=2", "?tag=2&tag=1", "?q=a+b", "?q=a%20b&tag=1", "?q=12",
    "?q", "?tag=3&q=2",
  ])
  let headers = [
    ("Host", pick(rand, ["m.test", "o.test", "x.test", "M.TEST:8080"])),
  ]
  for _ in 0..<rand.int(limit=4) {
    headers.push(
      (
        pick(rand, ["X-Id", "x-id", "X-ID", "accept", "Accept"]),
        pick(rand, ["1", "2", "json", "x"]),
      ),
    )
  }
  for _ in 0..<rand.int(limit=3) {
    headers.push(
      (
        pick(rand, ["Cookie", "cookie"]),
        pick(rand, ["s=1", "s=\"1\"; S=2", "S=1;s=12", "s", "a=1; s=x"]),
      ),
    )
  }
  if chance(rand, 30) {
    headers.push(
      (
        pick(rand, ["Content-Type", "content-type"]),
        pick(rand, [
          "application/x-www-form-urlencoded", "Application/X-WWW-Form-URLEncoded; charset=UTF-8",
          "application/json", "text/xml",
        ]),
      ),
    )
  }
  let body = pick(rand, [
    "", "hi", "{\"k\":1}", "{\"k\":[1,2]}", "{\"k\": 1, \"z\": 0}", "[1]", "hello",
    "<k>1</k>", "<k v='2'>1</k>", "<k/>", "<a><k>2</k></a>", "k=1", "k=2&v=a+b",
    "a+b=1&k=12", "v=1&k", "k=%31", "{\"id\":\"b\"}", "{\"id\":7,\"k\":2}", "{\"id\":null}",
  ])
  {
    meth: pick(rand, [
      "GET", "GET", "GET", "POST", "POST", "PUT", "PATCH", "DELETE", "get",
    ]),
    target: path + query,
    version: "HTTP/1.1",
    headers,
    body: @utf8.encode(body),
  }
}
