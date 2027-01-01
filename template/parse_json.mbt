// Reading a whole JSON text that smock did not write: a request's body, a
// Definition file, an OpenAPI document. The parser of moonbitlang/core has
// no bound on nesting, and smock walks a JSON value by recursion, so the
// bound is here. A number, a string or a flag's value needs none, and goes
// to `@json.parse`.

///|
/// The most arrays and objects that may be open at once in a JSON text:
/// what smock/yaml allows in a YAML one.
const MAX_LEVELS : Int32 = 1024

///|
/// Why a text is not JSON that smock reads, as a phrase that follows
/// `not valid JSON: `.
pub suberror InvalidJson {
  InvalidJson(String)
}

///|
/// Shows the reason alone.
pub impl Show for InvalidJson with fn output(self, logger) {
  let InvalidJson(reason) = self
  logger.write_string(reason)
}

///|
pub extend InvalidJson with Show::{to_string}

///|
/// The value of the JSON text `text`. A key that repeats in an object keeps
/// its last value. Raises `InvalidJson` when `text` is not JSON, or nests
/// deeper than 1024 levels of arrays and objects, empty ones included.
pub fn parse_json(text : String) -> Json raise InvalidJson {
  if nests_deeper(text, MAX_LEVELS) {
    raise InvalidJson("nesting is deeper than \{MAX_LEVELS} levels")
  }
  @json.parse(text) catch {
    err => raise InvalidJson(err.to_string())
  }
}

///|
/// Whether more than `levels` arrays and objects are open at once in the
/// JSON text `text`. Of a text that is not JSON, it says so at least when
/// more are open before the first error.
fn nests_deeper(text : String, levels : Int32) -> Bool {
  // Most texts are too short to open that many, or open fewer in all. Then
  // nothing needs to tell a bracket from one inside a string.
  if text.length() <= levels || opening_brackets(text) <= levels {
    return false
  }
  let mut open = 0
  let mut in_string = false
  let mut escaped = false
  for c in text.code_units() {
    if in_string {
      if escaped {
        escaped = false
      } else if c == '\\' {
        escaped = true
      } else if c == '"' {
        in_string = false
      }
    } else if c == '"' {
      in_string = true
    } else if opens(c) {
      open += 1
      if open > levels {
        return true
      }
    } else if c == ']' || c == '}' {
      open -= 1
    }
  }
  false
}

///|
/// Whether `c` is `[` or `{`. The two differ in one bit alone, so one
/// comparison finds both.
fn opens(c : UInt16) -> Bool {
  (c | 0x20) == '{'
}

///|
/// How many `[` and `{` the text holds, those inside its strings included.
fn opening_brackets(text : String) -> Int32 {
  let mut count = 0
  for c in text.code_units() {
    if opens(c) {
      count += 1
    }
  }
  count
}
