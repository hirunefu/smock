///|
/// The root document, parsed.
priv struct Document {
  top : Map[String, Json]
  /// The `openapi` field as written, such as `3.1.0`.
  openapi : String
  /// The `title` and `version` of its `info`, or `""` where it has none.
  title : String
  info_version : String
  /// The prefix of every path whose Path Item and operation have no
  /// `servers`: the path of the document's first server, or `""` for none.
  /// With a base path, it is the prefix of every path.
  prefix : String
}

///|
/// The conversion of the root document, whose content is `root`, with the
/// options `options`, the documents given, `documents`, and `report` for
/// its problems: once the document is parsed, with its version checked, or
/// `None` after reporting why it cannot be read. Then it reports the
/// document-level parts that are left out.
fn Conversion::new(
  options : Options,
  documents : Documents,
  report : Report,
  root : Content,
) -> Conversion? {
  let label = options.root_label
  let json = match root {
    Parsed(json) => json
    Invalid(pointer~, message~) => {
      report.error(label, pointer, message)
      return None
    }
    Unread(reason) => {
      report.error(label, "", "cannot be read: \{reason.to_string()}")
      return None
    }
  }
  guard json is Object(top) else {
    report.error(label, "", "must be an object")
    return None
  }
  // Until the Conversion is built, its document has only `top` and, once
  // the version is read, `openapi`: `title`, `info_version` and `prefix`
  // are "", and the steps that run here (`info`, `prefix`) do not read them.
  let reading = {
    options,
    documents,
    needed: Set([]),
    document: { top, openapi: "", title: "", info_version: "", prefix: "", },
    report,
  }
  guard reading.version(top) is Some(openapi) else { return None }
  let reading = { ..reading, document: { ..reading.document, openapi, }, }
  let (title, info_version) = reading.info(top)
  let prefix = match options.base_path {
    Some(path) => trimmed_prefix(path)
    None => reading.prefix(Place::root(""), top, outer="")
  }
  let conversion = {
    ..reading,
    document: { top, openapi, title, info_version, prefix, },
  }
  conversion.left_out_parts()
  report.end_document()
  Some(conversion)
}

///|
/// The document `name`, parsed by the parser its extension picks:
/// `.yaml` and `.yml` as YAML 1.2, as OpenAPI recommends, with
/// smock/yaml's mode for OpenAPI documents, and `.json` as JSON, where a
/// repeated key is an error. Or why it cannot be parsed. The input must be
/// UTF-8, and one leading byte order mark is skipped, and no more.
fn parse(name : String, bytes : Bytes) -> Content {
  if !@definitions.is_json_or_yaml_name(name) {
    return Invalid(
      pointer="",
      message="an OpenAPI document's name ends in .json, .yaml or .yml",
    )
  }
  let yaml = @definitions.is_yaml_name(name)
  // smock/yaml drops a byte order mark that starts its text and refuses
  // one after it, so a YAML document keeps its mark here; the JSON parser
  // drops none, so a JSON document's is dropped here.
  let text = @utf8.decode(bytes, ignore_bom=!yaml) catch {
    _ => return Invalid(pointer="", message="not valid UTF-8")
  }
  if yaml {
    let json = @yaml.parse(text, openapi=true) catch {
      ParseError(pointer~, message~) => return Invalid(pointer~, message~)
    }
    return Parsed(json)
  }
  let json = @template.parse_json(text) catch {
    err => return Invalid(pointer="", message="not valid JSON: \{err}")
  }
  if @definitions.first_duplicate_key(text) is Some(pointer) {
    return Invalid(pointer~, message="duplicate key")
  }
  Parsed(json)
}

///|
/// The document's version, its `openapi` field as written, when it is
/// OpenAPI 3.0, 3.1 or 3.2; else `None`, after reporting why it is not.
/// Only the minor version counts: the patch is ignored, as the
/// specification asks.
fn Conversion::version(self : Conversion, top : Map[String, Json]) -> String? {
  match (top.get("openapi"), top.get("swagger")) {
    (Some(_), Some(_)) => {
      self.error_at(
        Place::root("/swagger"),
        "a document has \"openapi\" or \"swagger\", not both",
      )
      None
    }
    // YAML reads an unquoted `swagger: 2.0` as a number.
    (None, Some(String("2.0"))) | (None, Some(Number(2.0, ..))) => {
      self.error_at(
        Place::root("/swagger"),
        "Swagger 2.0 is not supported: convert the document to OpenAPI 3.0 first",
      )
      None
    }
    (None, Some(_)) => {
      self.error_at(
        Place::root("/swagger"),
        "not a version smock imports: it imports OpenAPI 3.0, 3.1 and 3.2",
      )
      None
    }
    (None, None) => {
      self.error_at(
        Place::root(""),
        "needs \"openapi\", the OpenAPI version, such as \"3.1.0\"",
      )
      None
    }
    (Some(Number(_)), None) => {
      self.error_at(
        Place::root("/openapi"),
        "must be a string such as \"3.1.0\": quote the version, and give its patch",
      )
      None
    }
    (Some(String(text)), None) =>
      match text.split(".").collect() {
        [major, minor, patch] if [major, minor, patch].all(is_digits) =>
          match (major, minor) {
            ("3", "0" | "1" | "2") => Some(text)
            _ => {
              self.error_at(
                Place::root("/openapi"),
                "not a version smock imports: it imports OpenAPI 3.0, 3.1 and 3.2",
              )
              None
            }
          }
        _ => {
          self.error_at(
            Place::root("/openapi"),
            "must be a version 3.<minor>.<patch> of digits, such as \"3.1.0\"",
          )
          None
        }
      }
    (Some(_), None) => {
      self.error_at(
        Place::root("/openapi"),
        "must be a string such as \"3.1.0\"",
      )
      None
    }
  }
}

///|
/// The `title` and `version` of the document's `info`, which the comment
/// at the top of a YAML file names, or `""` for each it does not have.
/// Either of the wrong type, or an `info` that is not an object, is
/// ignored, with a warning, and the comment leaves it out: only the
/// comment reads them, so the file can still be faithful. A version that
/// is a number, as an unquoted `1.0` reads in YAML, says to quote it.
fn Conversion::info(
  self : Conversion,
  top : Map[String, Json],
) -> (String, String) {
  let info = match top.get("info") {
    None => return ("", "")
    Some(Object(info)) => info
    Some(_) => {
      self.warning_at(Place::root("/info"), "ignored: must be an object")
      return ("", "")
    }
  }
  let title = match info.get("title") {
    None => ""
    Some(String(title)) => title
    Some(_) => {
      self.warning_at(Place::root("/info/title"), "ignored: must be a string")
      ""
    }
  }
  let version = match info.get("version") {
    None => ""
    Some(String(version)) => version
    Some(Number(_)) => {
      self.warning_at(
        Place::root("/info/version"),
        "ignored: must be a string: quote the version",
      )
      ""
    }
    Some(_) => {
      self.warning_at(Place::root("/info/version"), "ignored: must be a string")
      ""
    }
  }
  (title, version)
}

///|
/// Whether `s` is one or more ASCII digits.
fn is_digits(s : StringView) -> Bool {
  s.length() > 0 && s.iter().all(c => c >= '0' && c <= '9')
}

///|
/// Reports the document-level parts that are not imported: webhooks,
/// which are requests the API sends, not ones it answers.
fn Conversion::left_out_parts(self : Conversion) -> Unit {
  if self.document.top.get("webhooks") is Some(Object(webhooks)) &&
    !webhooks.is_empty() {
    self.warning_at(
      Place::root("/webhooks"),
      "webhooks are not imported: they are requests the API sends, not ones it answers",
    )
  }
}
