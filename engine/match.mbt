// Matching a request against the conditions of a Stub. An omitted
// condition matches anything; every given condition must hold.

///|
/// A request being matched and answered. The parts that conditions compare
/// are decoded, and the Session's Scenario states looked up, at most once,
/// whatever the number of Stubs the request is matched against, and only
/// when a condition or a Scenario clause needs them.
priv struct Incoming {
  request : Request
  /// Whether it is an HTTP request or a gRPC call.
  kind : Kind
  /// The request's Session, or `None` without one.
  session : String?
  /// The percent-decoded path, without the query.
  path : String
  /// The decoded query parameters, as (name, value), in request order,
  /// once a query condition needs them.
  mut query : Array[(String, String)]?
  /// The body parsed as JSON, once a `json` condition needs it.
  mut json : ParsedBody
  /// The body read as a form, once a `form` condition needs it.
  mut form : FormBody
  /// The body parsed as XML, once an `xml` condition needs it.
  mut xml : ParsedXml
  /// The Mock that answers the request, whose Scenarios the clauses name.
  /// `None` when none does, or when no Scenario clause is asked.
  mock : @definitions.Mock?
  /// The states of every Scenario, where those that clauses compare are
  /// looked up.
  scenarios : ScenarioStates
  /// The states of the Session's Scenarios in `mock` that are not in
  /// `Started`, once a Scenario clause needs them.
  mut states : Map[String, String]?
  /// Whether `states` has been looked up.
  mut states_known : Bool
}

///|
/// What a request is. It says which Stubs the request is tried against, and
/// the form of smock's own answers to it.
priv enum Kind {
  /// An HTTP request, for the HTTP Stubs.
  HttpRequest
  /// A gRPC call to the method that its target names, for the gRPC Stubs on
  /// that method. `None` for a call that no Stub can match, since the set of
  /// its Mock has no unary method there, or no Mock answers it.
  GrpcCall(CalledMethod?)
}

///|
/// The request body as JSON: not parsed yet, parsed, or not JSON.
priv enum ParsedBody {
  NotParsed
  Parsed(Json)
  NotJson
}

///|
/// The request body as a form: not read yet, read into where each of its
/// fields starts, in request order, as `field_starts` finds them, or not a
/// form. Names and values are decoded only when they are compared.
priv enum FormBody {
  NotRead
  Fields(FixedArray[Int32])
  NotForm
}

///|
/// The request body as XML: not parsed yet, parsed, or not a document that
/// the XML module accepts.
priv enum ParsedXml {
  XmlNotParsed
  XmlParsed(@xml.Document)
  NotXml
}

///|
/// `request`, of `session`, which `mock` answers, for which nothing is
/// decoded yet. `scenarios` are the states that Scenario clauses compare. By
/// default there is no Mock and there are no states, for a request that is
/// only compared with request conditions, or rendered.
fn Incoming::new(
  request : Request,
  kind~ : Kind = HttpRequest,
  mock? : @definitions.Mock,
  session? : String,
  scenarios~ : ScenarioStates = no_scenario_states,
) -> Incoming {
  {
    request,
    kind,
    session,
    path: decoded_path(request.target),
    query: None,
    json: NotParsed,
    form: NotRead,
    xml: XmlNotParsed,
    mock,
    scenarios,
    states: None,
    states_known: false,
  }
}

///|
/// The state that the Scenario `name` of the Mock that answers the request
/// is in for the request's Session, before the request moves it.
fn Incoming::scenario_state(self : Incoming, name : String) -> String {
  if !self.states_known {
    if self.mock is Some(mock) {
      self.states = self.scenarios.of(mock.name, self.session)
    }
    self.states_known = true
  }
  current_state(self.states, name)
}

///|
/// Whether the request matches `stub`: it meets the Stub's request
/// conditions, and then the Stub's Scenario clause, if any, has no
/// `requires`, or the Scenario is in the state it requires. A CRUD Stub
/// matches the requests it serves, by their method and path
/// (`@definitions.Crud::operation`).
fn Incoming::matches(self : Incoming, stub : @definitions.Stub) -> Bool {
  match stub.serves {
    Http({ request, scenario, .. }) | Grpc({ request, scenario, .. }, ..) =>
      self.meets(request, None) &&
      (match scenario {
        Some({ requires: Some(required), name, .. }) =>
          self.scenario_state(name) == required
        _ => true
      })
    Crud(crud) => crud.operation(self.request.meth, self.path) is Some(_)
  }
}

///|
/// The first of `stubs`, file Stubs in the order they are tried, that the
/// request matches (`matches`), or `None` when it matches none. A plain
/// loop, as `handle` needs.
fn Incoming::first_match(
  self : Incoming,
  stubs : ReadOnlyArray[@definitions.Stub],
) -> @definitions.Stub? {
  for i in 0..<stubs.length() {
    if self.matches(stubs[i]) {
      return Some(stubs[i])
    }
  }
  None
}

///|
/// The first of `list`, the Ephemeral Stubs of the request's Mock and
/// Session, that the request matches, or `None` when it matches none. Each
/// is tried only for what it answers.
fn Incoming::first_ephemeral(
  self : Incoming,
  list : Array[EphemeralStub]?,
) -> EphemeralStub? {
  guard list is Some(list) else { return None }
  for i in 0..<list.length() {
    let own = list[i]
    let tried = match self.kind {
      HttpRequest => own.answers is HttpRequests
      GrpcCall(_) => own.answers_call(self.request.target)
    }
    if tried && self.matches(own.stub) {
      return Some(own)
    }
  }
  None
}

///|
/// Whether the request meets every one of `conditions`, checked in the order
/// method, path, query parameters, headers, cookies, body. It stops at the
/// first that fails. Given `failed`, for a Near miss, it checks them all: one
/// that fails is added to `failed`, and passes.
fn Incoming::meets(
  self : Incoming,
  conditions : @definitions.Conditions,
  failed : Array[Failed]?,
) -> Bool {
  // Plain loops, with no closure or iterator per Stub, since a request may
  // be matched against many.
  let { meth, path, query, headers, cookies, body, } = conditions
  if meth is Some(meth) && meth != self.request.meth {
    guard failed is Some(failed) else { return false }
    failed.push(Method(meth))
  }
  if path is Some(path) && !path.meets(self.path) {
    guard failed is Some(failed) else { return false }
    failed.push(Path(path))
  }
  for i in 0..<query.length() {
    if !self.query_meets(query[i], failed) {
      return false
    }
  }
  for i in 0..<headers.length() {
    if !self.header_meets(headers[i], failed) {
      return false
    }
  }
  for i in 0..<cookies.length() {
    if !self.cookie_meets(cookies[i], failed) {
      return false
    }
  }
  match body {
    Some(condition) => self.body_meets(condition, failed)
    None => true
  }
}

///|
/// Whether `condition`, on a query parameter, holds for the request: an
/// exact value or a pattern holds when one of the parameter's decoded
/// values meets it, so a repeated parameter matches when any of its values
/// does; an operator is about all of them (see `ValueCondition::holds`).
/// Given `failed`, one that fails is added to it, and passes, as for `meets`.
fn Incoming::query_meets(
  self : Incoming,
  condition : (String, @definitions.ValueCondition),
  failed : Array[Failed]?,
) -> Bool {
  let (name, value) = condition
  let wanted = value.value_test()
  let parameters = self.query_parameters()
  let mut found = false
  for i in 0..<parameters.length() {
    let parameter = parameters[i]
    if parameter.0 == name && wanted.meets(parameter.1) {
      found = true
      break
    }
  }
  if !value.holds(found~) {
    guard failed is Some(failed) else { return false }
    failed.push(Query(name, value))
  }
  true
}

///|
/// The decoded query parameters of the request, as (name, value), in
/// request order. They are decoded at most once.
fn Incoming::query_parameters(self : Incoming) -> Array[(String, String)] {
  match self.query {
    Some(query) => query
    None => {
      let query = query_parameters(self.request.target)
      self.query = Some(query)
      query
    }
  }
}

///|
/// Whether `condition`, on a header whose name is in lower case, holds for
/// the request, as `query_meets` says for a query parameter. Names are
/// compared case-insensitively, and each header field line is one value.
fn Incoming::header_meets(
  self : Incoming,
  condition : (String, @definitions.ValueCondition),
  failed : Array[Failed]?,
) -> Bool {
  let (lower_name, value) = condition
  let wanted = value.value_test()
  let headers = self.request.headers
  let mut found = false
  for i in 0..<headers.length() {
    let header = headers[i]
    if is_name(header.0, lower_name) && wanted.meets(header.1) {
      found = true
      break
    }
  }
  if !value.holds(found~) {
    guard failed is Some(failed) else { return false }
    failed.push(Header(lower_name, value))
  }
  true
}

///|
/// Whether the header name `name` is `lower_name`, which is in lower case,
/// in any case. Header names are ASCII.
fn is_name(name : StringView, lower_name : String) -> Bool {
  if name.length() != lower_name.length() {
    return false
  }
  for i in 0..<name.length() {
    let c = name[i]
    let lower = if c >= 'A' && c <= 'Z' { c + 0x20 } else { c }
    if lower != lower_name[i] {
      return false
    }
  }
  true
}

///|
/// Whether the request body meets `condition`. Given `failed`, one that
/// fails is added to it, and passes, as for `meets`: the fields of a `form`
/// condition and the paths of an `xml` condition one by one, in the Stub's
/// order, and any other condition, or one with no field or path, as the body.
fn Incoming::body_meets(
  self : Incoming,
  condition : @definitions.BodyCondition,
  failed : Array[Failed]?,
) -> Bool {
  let met = match condition {
    Exact(body) => body == self.request.body
    Pattern(pattern) => pattern.matches(self.request.body)
    Json(expected) =>
      match self.body_json() {
        Some(body) => expected.matches(body)
        None => false
      }
    // A body that is not a form, or not XML, fails even a condition with no
    // field or path, as a body that is not JSON fails `json: {}`.
    Form([]) => self.form_fields() is Some(_)
    Form(fields) => {
      for i in 0..<fields.length() {
        if !self.form_meets(fields[i], failed) {
          return false
        }
      }
      true
    }
    Xml([]) => self.body_xml() is Some(_)
    Xml(paths) => {
      for i in 0..<paths.length() {
        if !self.xml_meets(paths[i], failed) {
          return false
        }
      }
      true
    }
  }
  if !met {
    guard failed is Some(failed) else { return false }
    failed.push(Body(condition))
  }
  true
}

///|
/// Whether `condition`, on a field of a form body, holds for the request,
/// as `query_meets` says for a query parameter. A body that is not a form
/// fails it, whatever its operators.
fn Incoming::form_meets(
  self : Incoming,
  condition : (String, @definitions.ValueCondition),
  failed : Array[Failed]?,
) -> Bool {
  let (name, value) = condition
  let mut met = false
  if self.form_fields() is Some(starts) {
    let body = self.request.body
    let wanted = value.value_test()
    let mut found = false
    for i in 0..<starts.length() {
      let start = starts[i]
      let end = piece_end(body, start)
      let equals = name_end(body, start, end)
      if form_text_is(body[start:equals], name) &&
        form_value_meets(field_value(body, equals, end), wanted) {
        found = true
        break
      }
    }
    met = value.holds(found~)
  }
  if !met {
    guard failed is Some(failed) else { return false }
    failed.push(Form(name, value))
  }
  true
}

///|
/// Whether the encoded form value `value` passes `wanted`. Only a pattern
/// needs the value decoded; an exact value is compared in place.
fn form_value_meets(value : BytesView, wanted : @definitions.ValueTest) -> Bool {
  match wanted {
    Any => true
    Exact(text) => form_text_is(value, text)
    Pattern(pattern) => pattern.matches(form_utf8(value))
  }
}

///|
/// The decoded values of the field `name` of the request body, in request
/// order, none when the body is not a form, as `is_form` says.
fn Incoming::form_values(self : Incoming, name : String) -> Array[String] {
  let values = []
  guard self.form_fields() is Some(starts) else { return values }
  let body = self.request.body
  for i in 0..<starts.length() {
    let start = starts[i]
    let end = piece_end(body, start)
    let equals = name_end(body, start, end)
    if form_text_is(body[start:equals], name) {
      values.push(form_decode(field_value(body, equals, end)))
    }
  }
  values
}

///|
/// Where each field of the request body starts, as `field_starts` finds
/// them, or `None` when the body is not a form, as `is_form` says. They are
/// found at most once.
fn Incoming::form_fields(self : Incoming) -> FixedArray[Int32]? {
  match self.form {
    Fields(starts) => return Some(starts)
    NotForm => return None
    NotRead => ()
  }
  self.form = if is_form(self.request.headers) {
    Fields(field_starts(self.request.body))
  } else {
    NotForm
  }
  self.form_fields()
}

///|
/// Whether the request's Content-Type, its first Content-Type field, says
/// that its body is a form: its media type, compared case-insensitively and
/// without its parameters, is application/x-www-form-urlencoded.
fn is_form(headers : Array[(String, String)]) -> Bool {
  for i in 0..<headers.length() {
    let header = headers[i]
    if is_name(header.0, "content-type") {
      let value = header.1
      let media_type = match value.find(";") {
        Some(end) => value[:end]
        None => value[:]
      }
      return is_name(
        media_type.trim(chars=" \t"),
        "application/x-www-form-urlencoded",
      )
    }
  }
  false
}

///|
/// The request body parsed as JSON, or `None` when it is not JSON in UTF-8.
/// It is parsed at most once.
fn Incoming::body_json(self : Incoming) -> Json? {
  match self.json {
    Parsed(json) => return Some(json)
    NotJson => return None
    NotParsed => ()
  }
  let parsed = try @json.parse(@utf8.decode(self.request.body)) catch {
    _ => NotJson
  } noraise {
    json => Parsed(json)
  }
  self.json = parsed
  self.body_json()
}

///|
/// Whether `condition`, on the values at a path into an XML body, holds for
/// the request, as `query_meets` says for a query parameter: the nodes the
/// path selects are the values of a name, which is absent when there are
/// none. A body that is not XML fails every such condition.
fn Incoming::xml_meets(
  self : Incoming,
  condition : (@xml.Path, @definitions.ValueCondition),
  failed : Array[Failed]?,
) -> Bool {
  let (path, value) = condition
  let mut met = false
  if self.body_xml() is Some(document) {
    let wanted = value.value_test()
    // The selected nodes are walked one at a time, with no list of them or
    // of their values: `$exists` reads no value, an exact value is compared
    // in place, and only a pattern may need a value decoded.
    let mut found = false
    let mut node = document.first_node(path)
    while node >= 0 {
      let meets = match wanted {
        Any => true
        Exact(text) => document.value_is(path, node, text)
        Pattern(pattern) => pattern.matches(document.utf8_value(path, node))
      }
      if meets {
        found = true
        break
      }
      node = document.next_node(path, node)
    }
    met = value.holds(found~)
  }
  if !met {
    guard failed is Some(failed) else { return false }
    failed.push(Xml(path, value))
  }
  true
}

///|
/// The request body parsed as XML, or `None` when it is not a document that
/// the XML module accepts. It is parsed at most once.
fn Incoming::body_xml(self : Incoming) -> @xml.Document? {
  match self.xml {
    XmlParsed(document) => return Some(document)
    NotXml => return None
    XmlNotParsed => ()
  }
  let parsed = try @xml.parse(self.request.body) catch {
    _ => NotXml
  } noraise {
    document => XmlParsed(document)
  }
  self.xml = parsed
  self.body_xml()
}
