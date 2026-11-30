///|
/// Compiles `pattern` and shows the error, or `compiled`.
fn error_of(pattern : String) -> String {
  try @re2.compile(pattern) catch {
    e => e.to_string()
  } noraise {
    _ => "compiled"
  }
}

///|
/// Compiles each pattern and shows `pattern => error`, one per line.
fn errors(patterns : Array[String]) -> String {
  patterns.map(pattern => "\{pattern} => \{error_of(pattern)}").join("\n")
}

///|
test "RE2 syntax left out of the subset is rejected as not supported in it" {
  // No document states the words of "octal escape \17 is not supported in
  // smock's RE2 subset" and the like, of "POSIX class [:<name>:] is not
  // supported in smock's RE2 subset", or of "non-ASCII capture group name
  // (?P<...> is not supported in smock's RE2 subset", for any non-ASCII
  // character in a name, U+0080 included; the maintainer confirmed them as
  // the code has them on 2026-11-29 (the thirty-second round of #275's
  // answers, #326).
  // No document states the words of "escape \n is not supported in smock's
  // RE2 subset" and the like, of "hexadecimal escape \x ...", "quoting with
  // \Q...\E ...", "\C (any byte) ...", "flag U ..." or "named group
  // (?<name>...) ...; use (?P<name>...)" either; the maintainer confirmed
  // them as the code has them on 2026-11-29 (the thirty-fourth round of
  // #275's answers, #326). The messages ledger's rows say where each error
  // is reported (M81, M82, M88, M89 and M121 to M126), and the README that
  // an escape's error is reported at its backslash.
  inspect(
    errors([
      "\\pL", "\\p{Greek}", "\\PN", "\\P{L}", "a[\\p{L}]", "\\n", "\\t", "\\r", "\\f",
      "\\v", "\\a", "\\x41", "\\x{263a}", "\\0", "\\12", "[\\101]", "\\Qa.b\\E",
      "\\C", "[[:alpha:]]", "[x[:^digit:]]", "(?U)a*", "(?iU)a*", "(?<name>a)", "(?P<é>x)",
    ]),
    content=(
      #|\pL => position 0: Unicode class \pL is not supported in smock's RE2 subset
      #|\p{Greek} => position 0: Unicode class \p{Greek} is not supported in smock's RE2 subset
      #|\PN => position 0: Unicode class \PN is not supported in smock's RE2 subset
      #|\P{L} => position 0: Unicode class \P{L} is not supported in smock's RE2 subset
      #|a[\p{L}] => position 2: Unicode class \p{L} is not supported in smock's RE2 subset
      #|\n => position 0: escape \n is not supported in smock's RE2 subset
      #|\t => position 0: escape \t is not supported in smock's RE2 subset
      #|\r => position 0: escape \r is not supported in smock's RE2 subset
      #|\f => position 0: escape \f is not supported in smock's RE2 subset
      #|\v => position 0: escape \v is not supported in smock's RE2 subset
      #|\a => position 0: escape \a is not supported in smock's RE2 subset
      #|\x41 => position 0: hexadecimal escape \x is not supported in smock's RE2 subset
      #|\x{263a} => position 0: hexadecimal escape \x is not supported in smock's RE2 subset
      #|\0 => position 0: octal escape \0 is not supported in smock's RE2 subset
      #|\12 => position 0: octal escape \12 is not supported in smock's RE2 subset
      #|[\101] => position 1: octal escape \10 is not supported in smock's RE2 subset
      #|\Qa.b\E => position 0: quoting with \Q...\E is not supported in smock's RE2 subset
      #|\C => position 0: \C (any byte) is not supported in smock's RE2 subset
      #|[[:alpha:]] => position 1: POSIX class [:alpha:] is not supported in smock's RE2 subset
      #|[x[:^digit:]] => position 2: POSIX class [:^digit:] is not supported in smock's RE2 subset
      #|(?U)a* => position 2: flag U is not supported in smock's RE2 subset
      #|(?iU)a* => position 3: flag U is not supported in smock's RE2 subset
      #|(?<name>a) => position 0: named group (?<name>...) is not supported in smock's RE2 subset; use (?P<name>...)
      #|(?P<é>x) => position 0: non-ASCII capture group name (?P<é> is not supported in smock's RE2 subset
    ),
  )
  // U+0080, the first code point past ASCII, makes a non-ASCII group name,
  // which the README lists as not in the subset ("non-ASCII group names").
  inspect(
    error_of("(?P<\u{80}>x)"),
    content="position 0: non-ASCII capture group name (?P<\u{80}> is not supported in smock's RE2 subset",
  )
  // 7, the last octal digit, after 1 makes an octal escape (RE2's syntax
  // page: "\123 octal character code (up to three digits)"; RE2 2024-07-02
  // through google-re2 1.1.20240702 matches \17 on U+000F), which the README
  // lists as left out.
  inspect(
    error_of("\\17"),
    content="position 0: octal escape \\17 is not supported in smock's RE2 subset",
  )
  // Without braces a Unicode class's name is one letter (RE2's syntax page:
  // "\pN Unicode character class (one-letter name)"), so \pLu is \pL, then u
  // (RE2 2024-07-02 matches \pLu on "Au", not on "AU"); the README lists \pL
  // as left out, and its example words the message.
  inspect(
    error_of("\\pLu"),
    content="position 0: Unicode class \\pL is not supported in smock's RE2 subset",
  )
  // Every POSIX class RE2 has (its syntax page lists alnum, alpha, ascii,
  // blank, cntrl, digit, graph, lower, print, punct, space, upper, word and
  // xdigit, and RE2 2024-07-02 compiles each) is one the README lists as left
  // out ("POSIX classes such as [[:alpha:]]"), also with more of the bracket
  // class after it.
  inspect(
    errors([
      "[[:alnum:]]", "[[:ascii:]]", "[[:blank:]]", "[[:cntrl:]]", "[[:graph:]]",
      "[[:lower:]]", "[[:print:]]", "[[:punct:]]", "[[:space:]]", "[[:upper:]]",
      "[[:word:]]", "[[:xdigit:]]", "[[:alpha:]x]",
    ]),
    content=(
      #|[[:alnum:]] => position 1: POSIX class [:alnum:] is not supported in smock's RE2 subset
      #|[[:ascii:]] => position 1: POSIX class [:ascii:] is not supported in smock's RE2 subset
      #|[[:blank:]] => position 1: POSIX class [:blank:] is not supported in smock's RE2 subset
      #|[[:cntrl:]] => position 1: POSIX class [:cntrl:] is not supported in smock's RE2 subset
      #|[[:graph:]] => position 1: POSIX class [:graph:] is not supported in smock's RE2 subset
      #|[[:lower:]] => position 1: POSIX class [:lower:] is not supported in smock's RE2 subset
      #|[[:print:]] => position 1: POSIX class [:print:] is not supported in smock's RE2 subset
      #|[[:punct:]] => position 1: POSIX class [:punct:] is not supported in smock's RE2 subset
      #|[[:space:]] => position 1: POSIX class [:space:] is not supported in smock's RE2 subset
      #|[[:upper:]] => position 1: POSIX class [:upper:] is not supported in smock's RE2 subset
      #|[[:word:]] => position 1: POSIX class [:word:] is not supported in smock's RE2 subset
      #|[[:xdigit:]] => position 1: POSIX class [:xdigit:] is not supported in smock's RE2 subset
      #|[[:alpha:]x] => position 1: POSIX class [:alpha:] is not supported in smock's RE2 subset
    ),
  )
  // Every \p and \P escape is named as a Unicode class the subset leaves
  // out, whatever its name (CompileError's doc comment): an empty name, with
  // text after its braces, and names RE2 does not have, which RE2 2024-07-02
  // through google-re2 1.1.20240702 refuses ("invalid character class
  // range: \p{}", and so for the others). The maintainer confirmed the words
  // "Unicode class \p{...} is not supported in smock's RE2 subset" for every
  // \p and \P on 2026-11-29 (the thirty-second round of #275's answers,
  // #326).
  inspect(
    errors(["\\p{}x", "\\P{}", "\\pX", "\\p{Foo}"]),
    content=(
      #|\p{}x => position 0: Unicode class \p{} is not supported in smock's RE2 subset
      #|\P{} => position 0: Unicode class \P{} is not supported in smock's RE2 subset
      #|\pX => position 0: Unicode class \pX is not supported in smock's RE2 subset
      #|\p{Foo} => position 0: Unicode class \p{Foo} is not supported in smock's RE2 subset
    ),
  )
}

///|
test "syntax RE2 does not have is rejected as not RE2 syntax" {
  // No document states the words of "escape \b inside a character class is
  // not RE2 syntax" and the like, or of "escape \<c> is not RE2 syntax", for
  // an escape RE2 does not define, U+0080 included; the maintainer confirmed
  // them as the code has them on 2026-11-29 (the thirty-second round of
  // #275's answers, #326).
  // No document states the words of "backreference \k is not RE2 syntax"
  // and the like, of the texts of other dialects' groups ("lookahead (?= is
  // not RE2 syntax" and the others) or of "possessive quantifier <ops> is
  // not RE2 syntax" either; the maintainer confirmed them as the code has
  // them on 2026-11-29 (the thirty-fourth round of #275's answers, #326).
  // The messages ledger's rows say where each error is reported (M78, M86,
  // M87, M106 and M111 to M120), and the README that an escape's error is
  // reported at its backslash.
  inspect(
    errors([
      "(a)\\1", "\\8", "\\k<a>", "\\g1", "(?P<a>x)(?P=a)", "(?=a)", "(?!a)", "(?<=a)",
      "(?<!a)", "(?>a)", "(?#note)", "(?|a)", "(?R)", "(?1)", "(?-1)", "(?+1)", "(?&a)",
      "(?P>a)", "(?'a'x)", "(?C1)", "(?x)a", "(?i-x)a", "a++", "a*+", "a?+", "a{2}+",
      "\\Z", "\\G", "\\K", "\\R", "\\X", "\\h", "\\N", "\\e", "\\o{101}", "\\q",
      "\\é", "\\E", "[\\b]", "[a\\A]", "[\\Qa\\E]", "[\\C]",
    ]),
    content=(
      #|(a)\1 => position 3: backreference \1 is not RE2 syntax
      #|\8 => position 0: backreference \8 is not RE2 syntax
      #|\k<a> => position 0: backreference \k is not RE2 syntax
      #|\g1 => position 0: backreference \g is not RE2 syntax
      #|(?P<a>x)(?P=a) => position 8: backreference (?P=name) is not RE2 syntax
      #|(?=a) => position 0: lookahead (?= is not RE2 syntax
      #|(?!a) => position 0: lookahead (?! is not RE2 syntax
      #|(?<=a) => position 0: lookbehind (?<= is not RE2 syntax
      #|(?<!a) => position 0: lookbehind (?<! is not RE2 syntax
      #|(?>a) => position 0: atomic group (?> is not RE2 syntax
      #|(?#note) => position 0: comment (?# is not RE2 syntax
      #|(?|a) => position 0: branch reset (?| is not RE2 syntax
      #|(?R) => position 0: recursion (?R is not RE2 syntax
      #|(?1) => position 0: recursion (?1 is not RE2 syntax
      #|(?-1) => position 0: recursion (?-1 is not RE2 syntax
      #|(?+1) => position 0: recursion (?+ is not RE2 syntax
      #|(?&a) => position 0: recursion (?& is not RE2 syntax
      #|(?P>a) => position 0: recursion (?P> is not RE2 syntax
      #|(?'a'x) => position 0: named group (?'name' is not RE2 syntax
      #|(?C1) => position 0: callout (?C is not RE2 syntax
      #|(?x)a => position 2: flag x is not RE2 syntax
      #|(?i-x)a => position 4: flag x is not RE2 syntax
      #|a++ => position 1: possessive quantifier ++ is not RE2 syntax
      #|a*+ => position 1: possessive quantifier *+ is not RE2 syntax
      #|a?+ => position 1: possessive quantifier ?+ is not RE2 syntax
      #|a{2}+ => position 1: possessive quantifier {2}+ is not RE2 syntax
      #|\Z => position 0: escape \Z is not RE2 syntax
      #|\G => position 0: escape \G is not RE2 syntax
      #|\K => position 0: escape \K is not RE2 syntax
      #|\R => position 0: escape \R is not RE2 syntax
      #|\X => position 0: escape \X is not RE2 syntax
      #|\h => position 0: escape \h is not RE2 syntax
      #|\N => position 0: escape \N is not RE2 syntax
      #|\e => position 0: escape \e is not RE2 syntax
      #|\o{101} => position 0: escape \o is not RE2 syntax
      #|\q => position 0: escape \q is not RE2 syntax
      #|\é => position 0: escape \é is not RE2 syntax
      #|\E => position 0: escape \E is not RE2 syntax
      #|[\b] => position 1: escape \b inside a character class is not RE2 syntax
      #|[a\A] => position 2: escape \A inside a character class is not RE2 syntax
      #|[\Qa\E] => position 1: escape \Q inside a character class is not RE2 syntax
      #|[\C] => position 1: escape \C inside a character class is not RE2 syntax
    ),
  )
  // U+0080, the first code point past ASCII, escaped is no escape RE2
  // defines (RE2 2024-07-02 through google-re2 1.1.20240702: "invalid escape
  // sequence"), while U+007F escaped stands for itself (the conformance
  // table).
  inspect(
    error_of("\\\u{80}"),
    content="position 0: escape \\\u{80} is not RE2 syntax",
  )
  // 8 is no octal digit, so \1 before it is the backreference \1 (RE2's
  // syntax page: "\1 backreference (NOT SUPPORTED)"; RE2 2024-07-02:
  // "invalid escape sequence: \1" for \18), with the message the README's
  // example gives for \1.
  inspect(
    error_of("\\18"),
    content="position 0: backreference \\1 is not RE2 syntax",
  )
  // After `(?`, an ASCII letter that is no flag is syntax RE2 does not have
  // (RE2's syntax page lists the flags i, m, s and U), but for the P of a
  // named group `(?P<name>`; R and C have texts of their own (above): a and
  // z, A and Z, the letters at each end of the two ranges. RE2 2024-07-02
  // through google-re2 1.1.20240702 refuses each ("invalid perl operator:
  // (?a", and so for the others). No document states the words of "flag <c>
  // is not RE2 syntax", at the letter; the maintainer confirmed them as the
  // code has them on 2026-11-29 (the thirty-second round of #275's answers,
  // #326).
  inspect(
    errors(["(?a)", "(?z)", "(?A)", "(?Z)"]),
    content=(
      #|(?a) => position 2: flag a is not RE2 syntax
      #|(?z) => position 2: flag z is not RE2 syntax
      #|(?A) => position 2: flag A is not RE2 syntax
      #|(?Z) => position 2: flag Z is not RE2 syntax
    ),
  )
}

///|
test "malformed patterns are rejected where the problem is" {
  // No document states the words of "missing closing ]", "invalid POSIX
  // class [<text>]", "invalid named capture group (?P<...>" or "escape \b
  // inside a character class is not RE2 syntax"; the maintainer confirmed
  // them as the code has them on 2026-11-29 (the thirty-second round of
  // #275's answers, #326).
  // No document states the words of "unexpected )", "missing argument to
  // repetition operator <op>", "bad repetition operator <ops>", "invalid
  // character class range <text>", "<escape> cannot end a character class
  // range", "invalid group <text>" or "trailing backslash at end of
  // pattern" either, and the README's example gives "missing closing )"
  // for a group that ( opens; the maintainer confirmed them as the code has
  // them on 2026-11-29 (the thirty-fourth round of #275's answers, #326),
  // with (? and (?i at the end of a pattern as a group left open. The
  // messages ledger's rows say where each error is reported (M79, M80, M84,
  // M85, M86, M100 to M103 and M107 to M110): "missing closing )" at the (
  // of the innermost group left open, as (a(b shows. The README says that
  // an escape's error is reported at its backslash.
  inspect(
    errors([
      "a)", "a(b))", "(a", "x(?:a(b)", "(a(b", "(?i", "(?", "[a", "[]", "[^]", "ab[c\\]",
      "[z-a]", "[a-\\d]", "[[:foo:]]", "*", "a|*", "(*)", "(?i)*", "+a", "?", "{5}",
      "a**", "a*??", "a{2}{3}", "a{2}*", "(?P<>a)", "(?P<a", "(?P<a-b>x)", "(?P",
      "(?Px)", "(?i-)", "(?-)", "(?i$)", "ab\\",
    ]),
    content=(
      #|a) => position 1: unexpected )
      #|a(b)) => position 4: unexpected )
      #|(a => position 0: missing closing )
      #|x(?:a(b) => position 1: missing closing )
      #|(a(b => position 2: missing closing )
      #|(?i => position 0: missing closing )
      #|(? => position 0: missing closing )
      #|[a => position 0: missing closing ]
      #|[] => position 0: missing closing ]
      #|[^] => position 0: missing closing ]
      #|ab[c\] => position 2: missing closing ]
      #|[z-a] => position 1: invalid character class range z-a
      #|[a-\d] => position 3: \d cannot end a character class range
      #|[[:foo:]] => position 1: invalid POSIX class [:foo:]
      #|* => position 0: missing argument to repetition operator *
      #|a|* => position 2: missing argument to repetition operator *
      #|(*) => position 1: missing argument to repetition operator *
      #|(?i)* => position 4: missing argument to repetition operator *
      #|+a => position 0: missing argument to repetition operator +
      #|? => position 0: missing argument to repetition operator ?
      #|{5} => position 0: missing argument to repetition operator {5}
      #|a** => position 1: bad repetition operator **
      #|a*?? => position 1: bad repetition operator *??
      #|a{2}{3} => position 1: bad repetition operator {2}{3}
      #|a{2}* => position 1: bad repetition operator {2}*
      #|(?P<>a) => position 0: invalid named capture group (?P<>
      #|(?P<a => position 0: invalid named capture group (?P<a
      #|(?P<a-b>x) => position 0: invalid named capture group (?P<a-b>
      #|(?P => position 0: invalid group (?P
      #|(?Px) => position 0: invalid group (?Px
      #|(?i-) => position 0: invalid flags (?i-)
      #|(?-) => position 0: invalid flags (?-)
      #|(?i$) => position 0: invalid flags (?i$
      #|ab\ => position 2: trailing backslash at end of pattern
    ),
  )
  // U+007F, the last ASCII code point, is no letter, digit or _ (the
  // README: "names are ASCII letters, digits and _"), so a name with it is
  // invalid, as RE2 2024-07-02 says through google-re2 1.1.20240702
  // ("invalid named capture group: (?P<" and U+007F ">").
  inspect(
    error_of("(?P<\u{7f}>x)"),
    content="position 0: invalid named capture group (?P<\u{7f}>",
  )
  // A POSIX class's name is one of RE2's, between [: and :]. An empty name,
  // or one that differs from RE2's in case or length, makes an invalid
  // class, as RE2 2024-07-02 says ("invalid character class range: [::]",
  // and so for [:Word:] and [:words:]).
  inspect(
    errors(["[[::]]", "[[:Word:]]", "[[:words:]]"]),
    content=(
      #|[[::]] => position 1: invalid POSIX class [::]
      #|[[:Word:]] => position 1: invalid POSIX class [:Word:]
      #|[[:words:]] => position 1: invalid POSIX class [:words:]
    ),
  )
  // A bracket class that the pattern leaves open after an escape RE2 does not
  // define fails on that escape, not on the missing ], as RE2 2024-07-02
  // does ("invalid escape sequence: \b" for [\b).
  inspect(
    error_of("[\\b"),
    content="position 1: escape \\b inside a character class is not RE2 syntax",
  )
  // After `(?`, only the groups that the parser names and refuses have texts
  // of their own, such as `=` or `#` (named in "syntax RE2 does not have
  // ..."). Any other character that is no ASCII letter and no part of the
  // flags' syntax makes invalid flags (the messages ledger's M79, as the
  // maintainer decided on 2026-11-29, the thirty-fourth round of #275's
  // answers, #326): `, {, @ and [, the characters just outside the two
  // ranges of ASCII letters, `{` though RE2's syntax page lists Perl's
  // (?{code}), and the ( of the syntax page's conditional branch,
  // (?(cond)true|false). RE2 2024-07-02 through google-re2 1.1.20240702
  // refuses each ("invalid perl operator: (?`", and so for the others). No
  // document states the words of "invalid flags (?<text>", at the group's
  // (; the maintainer confirmed them as the code has them on 2026-11-29
  // (the thirty-second round of #275's answers, #326).
  inspect(
    errors(["(?`)", "(?{)", "(?@)", "(?[)", "(?(a)b|c)"]),
    content=(
      #|(?`) => position 0: invalid flags (?`
      #|(?{) => position 0: invalid flags (?{
      #|(?@) => position 0: invalid flags (?@
      #|(?[) => position 0: invalid flags (?[
      #|(?(a)b|c) => position 0: invalid flags (?(
    ),
  )
  // A bracket class that a backslash at the end of the pattern leaves open,
  // after an item, alone, after ^ or as the end of a range, is refused, as
  // RE2 2024-07-02 through google-re2 1.1.20240702 refuses each ("trailing
  // \"). No document states the words of "missing closing ]"; the
  // maintainer confirmed them as the code has them on 2026-11-29 (the
  // thirty-second round of #275's answers, #326), also for a class left
  // open by a trailing backslash. The messages ledger's M80 says where: at
  // the class's [.
  inspect(
    errors(["[a\\", "[\\", "[^\\", "[a-\\"]),
    content=(
      #|[a\ => position 0: missing closing ]
      #|[\ => position 0: missing closing ]
      #|[^\ => position 0: missing closing ]
      #|[a-\ => position 0: missing closing ]
    ),
  )
}
