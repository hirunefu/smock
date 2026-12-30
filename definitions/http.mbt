// HTTP Stubs, other than CRUD Stubs: their responses and their reader.

///|
/// A response of an HTTP Stub.
#derive(Debug, Eq)
pub struct HttpResponse {
  status : Int32
  /// What the response sends beside its status.
  content : Content[HttpRendered, HttpTemplates]
  /// Whether the response serves single byte ranges of its body to Range
  /// requests: it is not a template, its status is 200, its body comes from
  /// a body file, and its headers give neither `Content-Range` nor
  /// `Accept-Ranges`.
  serves_ranges : Bool
  /// Whether one of the response's templates reads Variables, as
  /// `vars.NAME`: only then does its rendering look them up.
  reads_variables : Bool
  /// Whether one of the response's templates reads Data buckets, as
  /// `data.NAME`: only then does its rendering look up the Session's copies
  /// of them.
  reads_data : Bool
}

///|
/// The templates of an HTTP Stub's response.
#derive(Debug, Eq)
pub struct HttpTemplates {
  /// The header fields, in the order written. A header given an array has
  /// one field per value, in array order. A `json` body adds
  /// `Content-Type: application/json` at the end unless one is given, and
  /// `Content-Type` inserts nothing.
  headers : ReadOnlyArray[(String, @template.Text)]
  body : BodyTemplate
}

///|
/// What an HTTP Stub's response sends beside its status, once rendered.
#derive(Debug, Eq)
pub struct HttpRendered {
  headers : ReadOnlyArray[(String, String)]
  body : RenderedBody
}

///|
/// Renders the response in `context`, in the order the helpers draw: its
/// header values, then its body, which is returned. The header fields go at
/// the end of `headers`, a list of the caller's.
///
/// Raises `RenderError` when a template cannot be rendered, or when a tool
/// call's rendered id is an earlier call's.
pub fn HttpTemplates::render(
  self : HttpTemplates,
  context : @template.Context,
  headers : Array[(String, String)],
) -> RenderedBody raise @template.RenderError {
  let fields = self.headers
  for i in 0..<fields.length() {
    let (name, text) = fields[i]
    headers.push((name, text.render(context)))
  }
  self.body.render(context)
}

///|
/// What the response sends to every request, when it is as written.
fn HttpTemplates::written(self : HttpTemplates) -> HttpRendered {
  let headers = []
  let body = self.render(@template.Context::as_written(), headers) catch {
    error => failed_as_written(error)
  }
  { headers: ReadOnlyArray::from_array(headers), body, }
}

///|
/// Reads an HTTP Stub that is not a CRUD Stub.
priv struct HttpReader {
  ordinary : OrdinaryReader[HttpResponse]
}

///|
fn HttpReader::new(stub : WrittenStub) -> HttpReader {
  {
    ordinary: OrdinaryReader::new(stub, (at, json) => {
      stub.read_http_response(at, json)
    }),
  }
}

///|
impl KindReader for HttpReader with fn read(self, key, value, at) {
  self.ordinary.read(key, value, at)
}

///|
impl KindReader for HttpReader with fn serves(self) {
  Http(self.ordinary.serves(response => response))
}

///|
/// Reads the response of an HTTP Stub, the value `json` at `pointer`. It
/// needs a status, and cannot give `grpc`.
fn WrittenStub::read_http_response(
  self : WrittenStub,
  pointer : String,
  json : Json,
) -> HttpResponse? {
  let file = self.file
  guard json is Object(response) else {
    file.error(pointer, "must be an object")
    return None
  }
  let fields = ResponseFields::new(
    response,
    http_fields(response_names_set_by_smock),
  )
  for key, value in response {
    let at = child_pointer(pointer, key)
    if key == "grpc" {
      file.error(
        at, "is only for gRPC Stubs, and this is an HTTP Stub: its exact path names no method of its Mock's Descriptor set",
      )
    } else {
      fields.read(file, key, value, at)
    }
  }
  file.require(response, pointer, "status")
  file.check_one_body(pointer, response)
  let { status, headers, body, templated, .. } = fields
  // A JSON body is sent as JSON unless the Stub says otherwise.
  if response.contains("json") &&
    !headers.iter().any(header => header.0.to_lower() == "content-type") {
    headers.push(("Content-Type", "application/json", pointer))
  }
  let reader = file.template_reader(
    self.pointer,
    self.buckets.templates,
    templated~,
  )
  let templates = HttpTemplates::{
    headers: reader.headers(headers),
    body: body(reader),
  }
  Some({
    status,
    content: if templated {
      Templated(templates)
    } else {
      Written(templates.written())
    },
    // A 200 from a body file, without templates, serves byte ranges, unless
    // its headers give Content-Range or Accept-Ranges themselves.
    serves_ranges: status == 200 &&
    templates.body is Bytes(_) &&
    !headers
    .iter()
    .any(header => header.0.to_lower() is ("content-range" | "accept-ranges")),
    reads_variables: reader.reads_variables,
    reads_data: reader.reads_data,
  })
}
