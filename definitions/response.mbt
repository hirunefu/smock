// What the responses of HTTP and gRPC Stubs share. A value as written is a
// template that inserts nothing, so a response has one form, its templates,
// and one way from them to what is sent, `render`. With `template` off, it
// is taken once, when the definition set is loaded or the Stub is added, and
// what it gives is kept, so that a request renders nothing.
//
// The members of a response are checked first, in the order written. Then
// its strings and JSON values are read as templates (`TemplateReader`), in
// the order they render, since how a body escapes depends on its
// Content-Type: a reader of a member returns what reads its templates.

///|
/// What a response sends, by its `template`: `W` once rendered, `T` as
/// templates.
#derive(Debug, Eq)
pub enum Content[W, T] {
  /// Off: as written, the same for every request.
  Written(W)
  /// On: templates, rendered for each request.
  Templated(T)
}

///|
/// A response as written inserts nothing, no bound holds it, and what its
/// rendering checks was checked as it was read, so it never fails to render.
fn[T] failed_as_written(error : @template.RenderError) -> T {
  let RenderError(at~, message~) = error
  abort("a value as written at \{at}: \{message}")
}

///|
/// Reads `responses`, the value `json` at `pointer`: 1 to `max_responses`
/// responses, each the shape of `response`, which `read_response` reads,
/// plus `weight`, an integer from 1 to `max_weight`, by default 1. Returns
/// them in the order written, with the sum of their weights.
fn[R] File::read_responses(
  self : File,
  pointer : String,
  json : Json,
  read_response : (String, Json) -> R?,
) -> (Array[WeightedResponse[R]], Int32) {
  let items = self.array(pointer, json)
  if json is Array(_) && (items.length() < 1 || items.length() > max_responses) {
    self.error(pointer, "must hold 1 to \{max_responses} responses")
  }
  let responses = []
  let mut total = 0
  for i, item in items {
    let at = child_pointer(pointer, i.to_string())
    let mut weight = 1
    let mut item = item
    if item is Object(fields) && fields.get("weight") is Some(value) {
      weight = self
        .read_integer(
          child_pointer(at, "weight"),
          value,
          min=1L,
          max=max_weight.to_int64(),
        )
        .map_or(1, n => n.to_int())
      // The rest is a response like any other.
      let fields = fields.copy()
      fields.remove("weight")
      item = Json::object(fields)
    }
    if read_response(at, item) is Some(response) {
      responses.push(WeightedResponse::{ weight, response, })
    }
    total += weight
  }
  (responses, total)
}

///|
/// The members of a response that are read in one way whatever the kind of
/// its Stub. A gRPC Stub's has them too: those that make no sense on it are
/// refused once its members are read (`File::refuse_reply`).
priv struct ResponseFields {
  /// Whether `template` is on.
  templated : Bool
  /// The rules `headers` keeps.
  rules : FieldRules
  mut status : Int32
  /// The fields of `headers`, as (name, value, JSON Pointer of the value).
  headers : Array[(String, String, String)]
  /// What reads the templates of the body, or of the last one given.
  mut body : (TemplateReader) -> BodyTemplate
}

///|
/// The members of `response`, none of which is read yet.
fn ResponseFields::new(
  response : Map[String, Json],
  rules : FieldRules,
) -> ResponseFields {
  {
    templated: response.get("template") is Some(True),
    rules,
    status: 0,
    headers: [],
    body: TemplateReader::no_body,
  }
}

///|
/// Reads `value`, the member `key` of the response, at `at`.
fn ResponseFields::read(
  self : ResponseFields,
  file : File,
  key : String,
  value : Json,
  at : String,
) -> Unit {
  match key {
    "status" => self.status = file.read_status(at, value)
    "headers" => self.headers.append(file.read_headers(at, value, self.rules))
    "template" =>
      if !(value is (True | False)) {
        file.error(at, "must be true or false")
      }
    _ =>
      match file.read_body(key, value, at, templated=self.templated) {
        Some(body) => self.body = body
        None => file.unknown_field(at)
      }
  }
}

///|
/// Reports a response, `response` at `pointer`, that gives more than one
/// body.
fn File::check_one_body(
  self : File,
  pointer : String,
  response : Map[String, Json],
) -> Unit {
  let bodies = response_bodies.filter(key => response.contains(key))
  if bodies.length() > 1 {
    let given = bodies.map(key => "\"\{key}\"").join(" and ")
    self.error(
      pointer,
      "has \{given}; give at most one of \{quoted_list(response_bodies, "and")}",
    )
  }
}
