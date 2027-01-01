// Tests of parse_json, the bound that it sets on nesting above all.

///|
/// What `parse_json` makes of `text`: that it reads it, or why it does not.
fn read(text : String) -> String {
  try @template.parse_json(text) catch {
    err => err.to_string()
  } noraise {
    _ => "read"
  }
}

///|
test "a JSON text nests at most 1024 arrays and objects, empty ones included, and a bracket inside a string is no level" {
  // Source: docs/definition-files/matching.md, on a `json` condition: "nor
  // does one whose arrays and objects nest deeper than 1024 levels", and the
  // doc comment of `parse_json`.
  let arrays = (levels : Int32) => "[".repeat(levels) + "]".repeat(levels)
  let objects = (levels : Int32) => {
    "{\"a\":".repeat(levels - 1) + "{}" + "}".repeat(levels - 1)
  }
  let mixed = (levels : Int32) => {
    "[{\"a\":".repeat(levels / 2) +
    (if levels % 2 == 0 { "1" } else { "[]" }) +
    "}]".repeat(levels / 2)
  }
  let out = []
  for levels in [1, 1023, 1024, 1025, 5000] {
    out.push("\{levels} arrays: \{read(arrays(levels))}")
    out.push("\{levels} objects: \{read(objects(levels))}")
    out.push("\{levels} of both: \{read(mixed(levels))}")
  }
  let brackets = "[{".repeat(2000)
  for
    case in [
      // Each of these opens more than 1024 in all, and never many at once.
      ("2000 arrays side by side", "[" + "[],".repeat(1999) + "[]]"),
      ("a string of brackets", "[\"\{brackets}\"]"),
      ("a name of brackets", "{\"\{brackets}\":[]}"),
      ("brackets after an escaped quote", "[\"\\\"\{brackets}\"]"),
      // The string ends at the quote after the escaped backslash.
      (
        "1025 levels after a string that ends in a backslash",
        "[\"\\\\\"," + arrays(1024) + "]",
      ),
      (
        "1024 levels after a string that ends in a backslash",
        "[\"\\\\\"," + arrays(1023) + "]",
      ),
      ("5000 arrays that nothing closes", "[".repeat(5000)),
      ("1024 arrays that nothing closes", "[".repeat(1024)),
      ("a text that is not JSON", "{a: 1}"),
    ] {
    out.push("\{case.0}: \{read(case.1)}")
  }
  inspect(
    out.join("\n"),
    content=(
      #|1 arrays: read
      #|1 objects: read
      #|1 of both: read
      #|1023 arrays: read
      #|1023 objects: read
      #|1023 of both: read
      #|1024 arrays: read
      #|1024 objects: read
      #|1024 of both: read
      #|1025 arrays: nesting is deeper than 1024 levels
      #|1025 objects: nesting is deeper than 1024 levels
      #|1025 of both: nesting is deeper than 1024 levels
      #|5000 arrays: nesting is deeper than 1024 levels
      #|5000 objects: nesting is deeper than 1024 levels
      #|5000 of both: nesting is deeper than 1024 levels
      #|2000 arrays side by side: read
      #|a string of brackets: read
      #|a name of brackets: read
      #|brackets after an escaped quote: read
      #|1025 levels after a string that ends in a backslash: nesting is deeper than 1024 levels
      #|1024 levels after a string that ends in a backslash: read
      #|5000 arrays that nothing closes: nesting is deeper than 1024 levels
      #|1024 arrays that nothing closes: Unexpected end of file
      #|a text that is not JSON: Invalid character 'a' at line 1, column 1
    ),
  )
}
