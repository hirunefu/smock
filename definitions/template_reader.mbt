// Reading the strings and JSON values of a Stub as templates: those of its
// responses, its Variables and its data writes.

///|
/// Reads the strings and JSON values of a Stub as templates.
priv struct TemplateReader {
  file : File
  /// The JSON Pointer of the Stub: a template's own pointer is within it.
  stub_pointer : String
  /// The Data buckets the templates may read.
  buckets : @template.Buckets
  /// Whether they are templates, or, with `template` off, as written.
  templated : Bool
  /// How a text body is escaped, once the headers are read.
  mut escaping : @template.Escaping
  /// Whether one of the templates read so far reads Variables, and Data
  /// buckets.
  mut reads_variables : Bool
  mut reads_data : Bool
}

///|
/// Reads the templates of the Stub at `stub_pointer`, which may read the
/// Data buckets `buckets`, or, unless `templated`, its values as written.
fn File::template_reader(
  self : File,
  stub_pointer : String,
  buckets : @template.Buckets,
  templated~ : Bool,
) -> TemplateReader {
  {
    file: self,
    stub_pointer,
    buckets,
    templated,
    escaping: Plain,
    reads_variables: false,
    reads_data: false,
  }
}

///|
/// The JSON Pointer `pointer`, of a field of the Stub at `stub_pointer`,
/// made relative to the Stub, as a template's pointer is.
fn template_pointer(stub_pointer : String, pointer : String) -> String {
  pointer[stub_pointer.length():].to_owned()
}

///|
/// What stands for a template with a problem, in a set that is not loaded:
/// it inserts a value, so nothing takes it for literal text.
let broken_text : @template.Text = match
  @template.Text::parse("${path}", pointer="", kind=Body(Plain)) {
  Ok(text) => text
  Err(_) => abort("a reference to the path is a template")
}

///|
/// As `broken_text`, for a structured template.
let broken_json : @template.Structured = match
  @template.Structured::parse(Json::string("${path}"), pointer="") {
  Ok(json) => json
  Err(_) => abort("a reference to the path is a template")
}

///|
/// Reports `problem`, one of a template, at its pointer within the file.
fn TemplateReader::report(
  self : TemplateReader,
  problem : @template.Problem,
) -> Unit {
  self.file.error(self.stub_pointer + problem.pointer, problem.message)
}

///|
/// Reads `source`, the string at `pointer`, of the kind `kind`, and reports
/// its problem, if it has one.
fn TemplateReader::text(
  self : TemplateReader,
  source : String,
  pointer : String,
  kind : @template.TextKind,
) -> @template.Text {
  let pointer = template_pointer(self.stub_pointer, pointer)
  if !self.templated {
    return @template.Text::as_written(source, pointer~)
  }
  match
    @template.Text::parse(
      source,
      pointer~,
      kind~,
      env=self.file.env,
      buckets=self.buckets,
    ) {
    Ok(text) => {
      self.reads_variables = self.reads_variables || text.reads_vars()
      self.reads_data = self.reads_data || text.reads_data()
      text
    }
    Err(problem) => {
      self.report(problem)
      broken_text
    }
  }
}

///|
/// Reads `source`, the string at `pointer`, as a text whose values are
/// inserted as they are: nothing escapes them.
fn TemplateReader::plain_text(
  self : TemplateReader,
  source : String,
  pointer : String,
) -> @template.Text {
  self.text(source, pointer, Body(Plain))
}

///|
/// Reads `source`, the JSON value at `pointer`, which messages name as
/// `role` says, by default `json`, and reports every problem in it.
fn TemplateReader::json(
  self : TemplateReader,
  source : Json,
  pointer : String,
  role? : String,
) -> @template.Structured {
  let pointer = template_pointer(self.stub_pointer, pointer)
  if !self.templated {
    return @template.Structured::as_written(source, pointer~)
  }
  match
    @template.Structured::parse(
      source,
      pointer~,
      env=self.file.env,
      buckets=self.buckets,
      role?,
    ) {
    Ok(json) => {
      self.reads_variables = self.reads_variables || json.reads_vars()
      self.reads_data = self.reads_data || json.reads_data()
      json
    }
    Err(problems) => {
      for problem in problems {
        self.report(problem)
      }
      broken_json
    }
  }
}

///|
/// Reads the values of `headers`, the header fields of the response as
/// (name, value, JSON Pointer of the value), and how its `Content-Type`,
/// which is never templated, escapes a text body.
fn TemplateReader::headers(
  self : TemplateReader,
  headers : Array[(String, String, String)],
) -> ReadOnlyArray[(String, @template.Text)] {
  let fields = []
  for header in headers {
    let (name, value, pointer) = header
    if name.to_lower() == "content-type" {
      self.escaping = @template.escaping_for(Some(value))
      if self.templated && value.contains("${") {
        self.file.error(
          pointer, "template: Content-Type is never templated, so it cannot contain ${",
        )
        continue
      }
    }
    fields.push((name, self.text(value, pointer, HeaderValue)))
  }
  ReadOnlyArray::from_array(fields)
}

///|
/// Reads the body `source`, at `pointer`: `body`, or a body file as text.
fn TemplateReader::body(
  self : TemplateReader,
  source : String,
  pointer : String,
) -> BodyTemplate {
  Value(Text(self.text(source, pointer, Body(self.escaping))))
}

///|
/// The body of a response that gives none: an empty text.
fn TemplateReader::no_body(self : TemplateReader) -> BodyTemplate {
  self.body("", child_pointer(self.stub_pointer, "response"))
}

///|
/// Reads the body file `bytes`, which `bodyFile` at `pointer` names: its
/// bytes as they are, or, as a template, its text.
fn TemplateReader::body_file(
  self : TemplateReader,
  bytes : Bytes,
  pointer : String,
) -> BodyTemplate {
  if !self.templated {
    return Bytes(bytes)
  }
  try @utf8.decode(bytes) catch {
    _ => {
      self.file.error(
        pointer, "template: the body file is not UTF-8, so it cannot be a template",
      )
      Value(Text(broken_text))
    }
  } noraise {
    source => self.body(source, pointer)
  }
}
