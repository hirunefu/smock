///|
/// `n` copies of `s`.
fn repeat(s : String, n : Int32) -> String {
  let b = StringBuilder()
  for _ in 0..<n {
    b.write_string(s)
  }
  b.to_string()
}

///|
fn ascii(s : String) -> BytesView {
  @utf8.encode(s)[:]
}

///|
test "repetition counts up to 1000 are allowed, as in RE2" {
  let re = @re2.compile("a{1000}")
  assert_true(re.full_match(ascii(repeat("a", 1000))))
  assert_false(re.full_match(ascii(repeat("a", 999))))
  assert_true(
    @re2.compile("a{0,1000}b").full_match(ascii(repeat("a", 1000) + "b")),
  )
  // No document states the words of "invalid repetition size <text>"; the
  // maintainer confirmed them as the code has them on 2026-11-29 (the
  // thirty-fourth round of #275's answers, #326). The messages ledger's
  // M104 says where the error is reported, at the {, and that a maximum
  // below the minimum gets it too, as RE2 2024-07-02 through google-re2
  // 1.1.20240702 refuses it ("invalid repetition size: {2,1}").
  inspect(
    errors(["a{1001}", "a{0,1001}", "a{1001,}", "ab{999999999}", "a{2,1}"]),
    content=(
      #|a{1001} => position 1: invalid repetition size {1001}
      #|a{0,1001} => position 1: invalid repetition size {0,1001}
      #|a{1001,} => position 1: invalid repetition size {1001,}
      #|ab{999999999} => position 2: invalid repetition size {999999999}
      #|a{2,1} => position 1: invalid repetition size {2,1}
    ),
  )
}

///|
test "nested repetition counts may multiply to at most 1000, as in RE2" {
  for
    pattern in [
      "(a{2}){500}", "((a{10}){10}){10}", "(a{2,}){500}", "(a{0,2}){500}", "(a*){1000}",
      "(?:a{1000}){1}", "(?:a{1000}){0}", "a{1000}b{1000}",
    ] {
    @re2.compile(pattern) |> ignore
  }
  // No document states the words of "nested repetition counts multiply to
  // more than 1000 at <op>"; the maintainer confirmed them as the code has
  // them on 2026-11-29 (the thirty-fourth round of #275's answers, #326).
  // The messages ledger's M105 says where the error is reported: at the
  // counted repetition whose count takes the product past 1000.
  inspect(
    errors([
      "(a{2}){501}", "((a{10}){10}){11}", "(a{0,2}){501}", "x(?:a{2,}b{3}){334}",
    ]),
    content=(
      #|(a{2}){501} => position 6: nested repetition counts multiply to more than 1000 at {501}
      #|((a{10}){10}){11} => position 13: nested repetition counts multiply to more than 1000 at {11}
      #|(a{0,2}){501} => position 8: nested repetition counts multiply to more than 1000 at {501}
      #|x(?:a{2,}b{3}){334} => position 14: nested repetition counts multiply to more than 1000 at {334}
    ),
  )
  // A count of 0 enters the product as 1 (the README's Limits, as RE2
  // 2024-07-02 counts it: through google-re2 1.1.20240702, "invalid
  // repetition size: {2}"), so a group around (?:a{1000}){0} repeated twice
  // multiplies to 2000. A {0} that made the product 0 would let it compile.
  inspect(
    error_of("(?:(?:a{1000}){0}){2}"),
    content="position 18: nested repetition counts multiply to more than 1000 at {2}",
  )
  // An alternation enters the product by its largest, as a sequence does
  // (the README's Limits, as RE2 2024-07-02 counts it: through google-re2
  // 1.1.20240702, (?:a{2}|b{3}){333} compiles and (?:a{2}|b{3}){334} gets
  // "invalid repetition size: {334}"). So b{3} decides: by a{2} alone the
  // second would compile, and by both together the first would not.
  @re2.compile("(?:a{2}|b{3}){333}") |> ignore
  inspect(
    error_of("(?:a{2}|b{3}){334}"),
    content="position 13: nested repetition counts multiply to more than 1000 at {334}",
  )
  // Only counted repetitions multiply: an empty group, an assertion, a
  // sequence and an alternation repeated 1000 times compile, as in RE2
  // (RE2 2024-07-02 through google-re2 1.1.20240702).
  for
    pattern in [
      "(?:){1000}", "(?:^a|\\b){1000}", "(?:ab){1000}", "(?:a|b){1000}", "(?:(?:ab){10}){100}",
    ] {
    @re2.compile(pattern) |> ignore
  }
}

///|
test "a pattern whose compiled program is too large is a compile error" {
  // Each x{1000} compiles to a thousand instructions. The limit is 100 000.
  // No document states the words of "pattern too large: it compiles to more
  // than 100000 instructions"; the maintainer confirmed them as the code
  // has them on 2026-11-29 (the thirty-second round of #275's answers,
  // #326).
  // The messages ledger's M90 says where the error is reported: at
  // position 0, whatever the pattern.
  let fits = repeat("x{1000}", 50)
  assert_true(@re2.compile(fits).full_match(ascii(repeat("x", 50000))))
  for
    pattern in [
      repeat("x{1000}", 101),
      repeat("(?:abcdefghij|klmnopqrst){100}", 100),
    ] {
    inspect(
      error_of(pattern),
      content="position 0: pattern too large: it compiles to more than 100000 instructions",
    )
  }
  // The largest program and the smallest one past it. The README's Limits:
  // "A pattern of n characters that are not metacharacters (none of
  // `\ . * + ? ( ) | [ { ^ $`) compiles to exactly n + 1 instructions: one
  // per character and one that ends the program. So 99 999 such characters
  // compile, and 100 000 do not." compile's doc comment: a program of more
  // than 100 000 instructions raises CompileError.
  let largest = repeat("x", 99999)
  assert_true(@re2.compile(largest).full_match(ascii(largest)))
  let refused = try @re2.compile(repeat("x", 100000)) catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
}

///|
test "groups may nest 100 deep" {
  // No document states the words of "groups nest more than 100 deep"; the
  // maintainer confirmed them as the code has them on 2026-11-29 (the
  // thirty-second round of #275's answers, #326).
  // The messages ledger's M83 says where the error is reported: at the ( of
  // the first group nested 101 deep.
  let deep = repeat("(", 100) + "a" + repeat(")", 100)
  assert_true(@re2.compile(deep).full_match(ascii("a")))
  let deep_repeats = repeat("(?:", 100) + "a" + repeat(")*", 100)
  assert_true(@re2.compile(deep_repeats).full_match(ascii("aaa")))
  let deep_alternations = repeat("(?:b|", 100) + "a" + repeat(")+", 100)
  assert_true(@re2.compile(deep_alternations).full_match(ascii("abba")))
  inspect(
    error_of(repeat("(", 101) + "a" + repeat(")", 101)),
    content="position 100: groups nest more than 100 deep",
  )
  inspect(
    error_of("x" + repeat("(?i:", 101) + "a" + repeat(")", 101)),
    content="position 401: groups nest more than 100 deep",
  )
  // Nesting counts the groups open at a place (the README: "groups nest at
  // most 100 deep"), not the groups before it: 101 groups one after another
  // compile, and a group closed before 100 nested ones leaves room for them
  // and none more.
  assert_true(
    @re2.compile(repeat("(a)", 101)).full_match(ascii(repeat("a", 101))),
  )
  let after_one = "(a)" + repeat("(", 100) + "a" + repeat(")", 100)
  assert_true(@re2.compile(after_one).full_match(ascii("aa")))
  inspect(
    error_of("(a)" + repeat("(", 101) + "a" + repeat(")", 101)),
    content="position 103: groups nest more than 100 deep",
  )
}
