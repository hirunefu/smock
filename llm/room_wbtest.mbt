// The room that llm's capacities and size hints ask for, at and around the
// counts where an Int32 sum of them would wrap, up to the largest Int32,
// with numbers alone: no array or builder is made.

///|
/// The call `room(count, more~, each~, fixed~)` as the source writes it,
/// with only the arguments given, and what it gives.
fn room_text(
  count : Int32,
  more? : Int32,
  each? : Int32,
  fixed~ : Int32,
) -> String {
  let (call, held) = match (more, each) {
    (None, None) => ("room(\{count}, fixed=\{fixed})", room(count, fixed~))
    (Some(more), None) =>
      (
        "room(\{count}, more=\{more}, fixed=\{fixed})",
        room(count, more~, fixed~),
      )
    (None, Some(each)) =>
      (
        "room(\{count}, each=\{each}, fixed=\{fixed})",
        room(count, each~, fixed~),
      )
    (Some(more), Some(each)) =>
      (
        "room(\{count}, more=\{more}, each=\{each}, fixed=\{fixed})",
        room(count, more~, each~, fixed~),
      )
  }
  "\{call}: \{held}"
}

///|
test "a capacity or a size hint is the sum of its counts, added without wrapping, and held at the largest Int32 where the sum passes it" {
  // Source: room's doc comment, which the maintainer's fiftieth round of
  // #275's answers asked for (point 8): `count`, `each` for each of
  // `more`, and `fixed`, with `more` 0 and `each` 1 unless given, added in
  // Int64 and capped, so that a sum that an Int32 does not hold gives the
  // largest Int32, 2,147,483,647, and never a number below 0. The sums are
  // worked by hand: 4 x 536,870,909 = 2,147,483,636, 4 x 536,870,910 =
  // 2,147,483,640 and 4 x 536,870,911 = 2,147,483,644.
  inspect(
    [
      // The calls of today's replies: a Chat stream of 3 pieces and 2 tool
      // calls, a Responses stream of 1 piece and 2 tool calls (17, as the
      // round's reading page gives it), a Messages stream of 1 piece and 2
      // tool calls, the output of a reply with 2 tool calls, and the hint
      // of the shortest Chat chunk: a head of 76 code units, the delta
      // `{}` and 59 more.
      room_text(3, more=2, fixed=4),
      room_text(1, more=2, each=4, fixed=8),
      room_text(1, more=2, each=4, fixed=5),
      room_text(2, fixed=1),
      room_text(76, more=2, fixed=59),
      // Nothing to hold, and `each` given with no `more`.
      room_text(0, fixed=0),
      room_text(5, each=4, fixed=0),
      // Sums that an Int32 holds, up to the largest.
      room_text(1, more=536_870_909, each=4, fixed=8),
      room_text(2_147_483_643, fixed=4),
      room_text(2_147_483_646, fixed=1),
      room_text(0, more=2_147_483_647, fixed=0),
      // Sums that would wrap as an Int32: a Responses stream of no piece
      // and 536,870,910 tool calls, a Messages stream of 536,870,911, a Chat
      // stream whose pieces, tool calls and 4 more pass the largest Int32,
      // an array of 2,147,483,647 tool calls and one item more, a Chat chunk
      // whose head and delta each take nearly 2^31 code units, and every
      // count at its largest.
      room_text(0, more=536_870_910, each=4, fixed=8),
      room_text(0, more=536_870_911, each=4, fixed=5),
      room_text(2_147_483_600, more=44, fixed=4),
      room_text(2_147_483_647, fixed=1),
      room_text(2_147_483_600, more=2_147_483_600, fixed=84),
      room_text(2_147_483_647, more=2_147_483_647, each=4, fixed=2_147_483_647),
    ].join("\n"),
    content=(
      #|room(3, more=2, fixed=4): 9
      #|room(1, more=2, each=4, fixed=8): 17
      #|room(1, more=2, each=4, fixed=5): 14
      #|room(2, fixed=1): 3
      #|room(76, more=2, fixed=59): 137
      #|room(0, fixed=0): 0
      #|room(5, each=4, fixed=0): 5
      #|room(1, more=536870909, each=4, fixed=8): 2147483645
      #|room(2147483643, fixed=4): 2147483647
      #|room(2147483646, fixed=1): 2147483647
      #|room(0, more=2147483647, fixed=0): 2147483647
      #|room(0, more=536870910, each=4, fixed=8): 2147483647
      #|room(0, more=536870911, each=4, fixed=5): 2147483647
      #|room(2147483600, more=44, fixed=4): 2147483647
      #|room(2147483647, fixed=1): 2147483647
      #|room(2147483600, more=2147483600, fixed=84): 2147483647
      #|room(2147483647, more=2147483647, each=4, fixed=2147483647): 2147483647
    ),
  )
}

///|
test "a capacity or a size hint never wraps below its counts, for every count up to the largest Int32" {
  // Source: room's doc comment: the sum is added without wrapping and held
  // at the largest Int32, so it is never below 0, nor below any one of the
  // counts it adds. That each call returns is what the test's end shows.
  // The counts: 0, 1, each power of two, one less and one more, and the
  // largest Int32; `each` as the streams give it, 1 and 4; `fixed` 0, the
  // Chat stream's 4 and the largest of a Chat chunk's, 84.
  let counts = [0, 1, 0x7fffffff]
  for k in 1..<31 {
    counts.append([(1 << k) - 1, 1 << k, (1 << k) + 1])
  }
  let wrong = []
  for count in counts {
    for more in counts {
      for each in [1, 4] {
        for fixed in [0, 4, 84] {
          let held = room(count, more~, each~, fixed~)
          if (held < count || held < more || held < fixed) && wrong.length() < 5 {
            wrong.push((count, more, each, fixed, held))
          }
        }
      }
    }
  }
  debug_inspect(wrong, content="[]")
}
