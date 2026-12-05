// The size hint of a Mockoon-equivalent line's builder, at and around the
// largest Int32 and up to the longest line its parts can make, with numbers
// alone: no line is built.

///|
/// `line_hint(length)` as text, with the numbers in hexadecimal.
fn line_hint_hex(length : Int64) -> String {
  "0x\{length.to_string(radix=16)}: 0x\{line_hint(length).to_string(radix=16)}"
}

///|
test "a line's size hint is its length up to the largest Int32, and the largest Int32 past it, so that it never wraps below 0" {
  // Source: line_hint's doc comment, which the maintainer's fiftieth round
  // of #275's answers (2026-12-02, point 3) asked for: the hint is the
  // length while an Int32 holds it, and the largest Int32, 0x7fffffff,
  // past it, so that it never wraps below 0, where core's StringBuilder
  // aborts. The longest lengths its callers make: a prefix of 0x7fffffff
  // code units and the room of the Server started line, 96; a prefix and a
  // target of 0x7fffffff each and the room of the Transaction recorded
  // line, 192; and a prefix, a message and a Stub ID of 0x7fffffff each and
  // the room of the error line, 160.
  inspect(
    [
      // An Int32 holds the length: the hint is the length.
      line_hint_hex(0L),
      line_hint_hex(1L),
      line_hint_hex(0x7ffffffeL),
      line_hint_hex(0x7fffffffL),
      // Past the largest Int32, the hint stays there, where the length's
      // low 32 bits would be negative, 0, or small.
      line_hint_hex(0x80000000L),
      line_hint_hex(0x80000001L),
      line_hint_hex(0xffffffffL),
      line_hint_hex(0x100000000L),
      line_hint_hex(0x100000060L),
      // The longest lengths of the lines' parts.
      line_hint_hex(0x7fffffffL + 96L),
      line_hint_hex(2L * 0x7fffffffL + 192L),
      line_hint_hex(3L * 0x7fffffffL + 160L),
    ].join("\n"),
    content=(
      #|0x0: 0x0
      #|0x1: 0x1
      #|0x7ffffffe: 0x7ffffffe
      #|0x7fffffff: 0x7fffffff
      #|0x80000000: 0x7fffffff
      #|0x80000001: 0x7fffffff
      #|0xffffffff: 0x7fffffff
      #|0x100000000: 0x7fffffff
      #|0x100000060: 0x7fffffff
      #|0x8000005f: 0x7fffffff
      #|0x1000000be: 0x7fffffff
      #|0x18000009d: 0x7fffffff
    ),
  )
}
