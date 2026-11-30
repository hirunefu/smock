///|
test "search returns the byte span of the leftmost match" {
  let re = @re2.compile("abc")
  debug_inspect(
    re.search(b"xxabcxabc"[:]),
    content="Some({ start: 2, end: 5 })",
  )
  debug_inspect(re.search(b"xxabx"[:]), content="None")
}

///|
test "where search differs from RE2: two adjacent lazy repetitions of one character or class in a repeated group" {
  // The README's "Differences from RE2": "In a group repeated greedily with
  // no upper bound (`*`, `+` or `{n,}`) that holds two adjacent lazy
  // repetitions of the same character or class that can each match the
  // empty string (`*?`, `??`, or a count from 0 such as `{0,2}?`), `search`
  // can return a longer match than RE2. RE2 reads `(?:a|b)` as the class
  // `[ab]`, and a non-capturing group around either repetition leaves the
  // two adjacent. RE2 joins the two repetitions into one before it compiles
  // the pattern; here they are compiled as written." and "`full_match`
  // agrees with RE2: only the span of `search` differs." The rows of #452,
  // each with RE2 2024-07-02's answer through google-re2 1.1.20240702 in a
  // comment beside it.
  // RE2: search 0-1, full false.
  inspect(on("(?:a*?a*?)*\\B", "aab"), content="search 0-2, full false")
  // RE2: search 0-1, full false.
  inspect(on("(?:b*?b??)+\\B", "bbb"), content="search 0-2, full false")
  // RE2: search 0-2, full true.
  inspect(on("(?:[ab]*?[ab]*?)*b", "abab"), content="search 0-4, full true")
  // RE2: search 0-2, full false.
  inspect(
    on("(?:[ab]*?(?:a|b)??){2,}b", "abba"),
    content="search 0-3, full false",
  )
  // The same patterns with the two repetitions joined into one, as RE2
  // joins them, give RE2's answers here too (RE2 2024-07-02 gives the same
  // for these as for the rows above).
  inspect(on("(?:a*?)*\\B", "aab"), content="search 0-1, full false")
  inspect(on("(?:b*?)+\\B", "bbb"), content="search 0-1, full false")
  inspect(on("(?:[ab]*?)*b", "abab"), content="search 0-2, full true")
  inspect(on("(?:[ab]*?){2,}b", "abba"), content="search 0-2, full false")
  // The rest of the README's class, beyond #452's rows: a group repeated
  // with {3,}, a lazy count from 0, and a non-capturing group around the
  // second repetition. RE2 2024-07-02 through google-re2 1.1.20240702 gives
  // search 0-2 and a full match for each on abab. Here search starts where
  // RE2's match starts and ends after it, and full_match agrees.
  for
    pattern in [
      "(?:[ab]*?[ab]*?){3,}b", "(?:[ab]*?[ab]{0,2}?)*b", "(?:[ab]*?(?:[ab]*?))*b",
    ] {
    let re = @re2.compile(pattern)
    guard re.search(b"abab"[:]) is Some(m) else { fail("\{pattern}: none") }
    assert_eq(m.start, 0, msg=pattern)
    assert_true(m.end > 2, msg="\{pattern}: search ends at \{m.end}")
    assert_true(re.full_match(b"abab"[:]), msg=pattern)
  }
  // A capturing group around the second repetition keeps RE2 from joining
  // the two, so RE2 matches them as written, as here (RE2 2024-07-02:
  // search 0-4, full true).
  inspect(on("(?:[ab]*?([ab]*?))*b", "abab"), content="search 0-4, full true")
}

///|
test "full_match is true only when the pattern matches the entire input" {
  let re = @re2.compile("abc")
  assert_true(re.full_match(b"abc"[:]))
  assert_false(re.full_match(b"abcd"[:]))
  assert_false(re.full_match(b"xabc"[:]))
  assert_false(re.full_match(b""[:]))
}

///|
test "a compile error position counts characters, not bytes" {
  // é is two bytes in UTF-8 and 😀 four (two UTF-16 code units). No
  // document states the words of "missing closing ]"; the maintainer
  // confirmed them as the code has them on 2026-11-29 (the thirty-second
  // round of #275's answers, #326).
  // No document states the words of "unexpected )" either; the maintainer
  // confirmed them as the code has them on 2026-11-29 (the thirty-fourth
  // round of #275's answers, #326). The messages ledger's M100 and M80 say
  // where each error is reported: at the ), and at the class's [.
  inspect(error_of("é😀a)"), content="position 3: unexpected )")
  inspect(error_of("é😀[a"), content="position 2: missing closing ]")
}

///|
test "an escaped metacharacter matches itself" {
  let re = @re2.compile("a\\.b\\*\\\\\\(\\)\\[\\]\\{\\}\\|\\^\\$\\+\\?\\-\\/")
  assert_true(re.full_match(b"a.b*\\()[]{}|^$+?-/"[:]))
  assert_false(re.full_match(b"axb*\\()[]{}|^$+?-/"[:]))
}

///|
test "a compile error carries its position in the pattern and a message" {
  // No document states the words of "trailing backslash at end of
  // pattern"; the maintainer confirmed them as the code has them on
  // 2026-11-29 (the thirty-fourth round of #275's answers, #326). The
  // messages ledger's M109 says where the error is reported: at that
  // backslash.
  let error = try @re2.compile("ab\\") catch {
    e => Some(e)
  } noraise {
    _ => None
  }
  guard error is Some(CompileError(position~, message~)) else {
    fail("expected a compile error")
  }
  inspect(position, content="2")
  inspect(message, content="trailing backslash at end of pattern")
  inspect(
    error.unwrap().to_string(),
    content="position 2: trailing backslash at end of pattern",
  )
}
