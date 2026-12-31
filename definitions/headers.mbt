// Header fields of a response: the rules of their names and values, and
// their reader. Those of a gRPC reply are in grpc_metadata.mbt.

///|
/// The header names, in lower case, that smock sets on a Stub's response,
/// so that the Stub cannot give them.
let response_names_set_by_smock : Array[String] = [
  "content-length", "transfer-encoding", "connection", "smock-mock",
]

///|
/// The header names, in lower case, that smock sets on a Mock's response
/// when no Stub matches: those of a Stub's response, and the Content-Type
/// of its JSON body and the Near miss.
let no_match_names_set_by_smock : Array[String] = [
  ..response_names_set_by_smock, "content-type", "smock-near-miss",
]

///|
/// The rules that a list of fields keeps, beside those of every such list
/// (`File::read_headers`): HTTP's (`http_fields`), or gRPC's for the
/// metadata of a reply (`metadata_fields`).
priv struct FieldRules {
  /// Why a name, as written, cannot be given, or `None` when it can.
  name_problem : (String) -> String?
  /// The field with a name and a value, as written, as it is sent, or why
  /// the value cannot be.
  sent : (String, String) -> Result[(String, String), String]
}

///|
/// The rules of HTTP header fields, where smock sets those named
/// `set_by_smock`, in lower case, itself. A field is sent as written.
fn http_fields(set_by_smock : Array[String]) -> FieldRules {
  {
    name_problem: name => {
      if !@http1.is_token(name) {
        Some("is not a valid header name")
      } else if set_by_smock.contains(name.to_lower()) {
        Some("is set by smock and cannot be given")
      } else {
        None
      }
    },
    sent: (name, value) => {
      if @http1.is_field_value(value) {
        Ok((name, value))
      } else {
        Err(control_characters)
      }
    },
  }
}

///|
/// What is wrong with a value that HTTP cannot carry.
let control_characters : String = "must not contain control characters other than tab"

///|
/// Reads a list of header fields: an object whose members are field names
/// and values. A value is a string, or a non-empty array of strings to send
/// the field once per value, in order; Content-Type takes one string.
/// Returns the fields, as `rules` sends them, as (name, value, JSON Pointer
/// of the value). Names are case-insensitive, so no two may differ only in
/// case, a rule the JSON Schema cannot express, and each name and value
/// keeps `rules`.
fn File::read_headers(
  self : File,
  pointer : String,
  json : Json,
  rules : FieldRules,
) -> Array[(String, String, String)] {
  let out = []
  guard json is Object(headers) else {
    self.error(pointer, "must be an object")
    return out
  }
  // Each header name so far, as given, by its lower case.
  let names : Map[String, String] = Map([])
  for name, value in headers {
    let field = child_pointer(pointer, name)
    let lower = name.to_lower()
    let problem = (rules.name_problem)(name)
    if problem is Some(problem) {
      self.error(field, problem)
    } else if names.get(lower) is Some(earlier) {
      self.error(
        field,
        "the header name \{earlier.escape()} is already given: header names are case-insensitive",
      )
    } else {
      names[lower] = name
    }
    let push_field = (text : String, at : String) => {
      match (rules.sent)(name, text) {
        Ok((name, value)) => out.push((name, value, at))
        Err(problem) => self.error(at, problem)
      }
    }
    match value {
      String(text) => push_field(text, field)
      // smock reads Content-Type, to escape a templated body, so it takes
      // one string, where it can be given.
      _ if lower == "content-type" && problem is None =>
        self.error(field, "must be a string")
      Array([]) => self.error(field, "must not be an empty array")
      Array(items) =>
        for i, item in items {
          let at = child_pointer(field, i.to_string())
          match item {
            String(text) => push_field(text, at)
            _ => self.error(at, "must be a string")
          }
        }
      _ => self.error(field, "must be a string or an array of strings")
    }
  }
  out
}
