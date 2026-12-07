// `full_match` against the Pike VM, which decides it by following every
// way through the program: for random patterns over every construct of
// smock's RE2 subset, assertions and flags included, random inputs,
// ill-formed UTF-8 included, and inputs spelt from the pattern, both must
// agree. The first test is a property, with core's QuickCheck: it reports
// its input classes, and a failure shrinks to its smallest pattern and
// inputs (#295). So is the second, on regexes whose DFA would outgrow its
// budget (#326). The last compares the two on every pattern and input up to
// a small size (#326).

///|
/// The seed of the property that `full_match` agrees with the Pike VM. The
/// tests run with it on every push, in mutation runs and in kill
/// confirmations, so a failure reproduces. Each week,
/// `scripts/random-seeds.py` writes a random seed here in a working copy and
/// prints it (CONTRIBUTING.md, "Seeds").
const FULL_MATCH_SEED : UInt64 = 17552659360335093416

///|
/// Pieces of patterns: characters of one and two bytes, a `\n`, classes,
/// Perl classes and every assertion.
let atoms : Array[String] = [
  "a", "b", "_", " ", "é", "\n", "1", ".", "[ab]", "[^a]", "[a-zé]", "[^\n]", "\\w",
  "\\W", "\\d", "\\s", "^", "$", "\\A", "\\z", "\\b", "\\B",
]

///|
/// The assertions among `atoms`.
let assertions : Array[String] = ["^", "$", "\\A", "\\z", "\\b", "\\B"]

///|
/// The classes among `atoms`: `.`, bracketed classes and Perl classes.
let classes : Array[String] = [
  ".", "[ab]", "[^a]", "[a-zé]", "[^\n]", "\\w", "\\W", "\\d", "\\s",
]

///|
/// How a group of a pattern opens: capturing, not capturing, or with a flag.
let group_openers : Array[String] = ["(", "(?:", "(?i:", "(?s:", "(?m:"]

///|
/// The repetitions of a pattern, greedy and lazy, with and without counts.
let repetitions : Array[String] = [
  "*", "+", "?", "{0,2}", "{1,3}", "{2}", "*?", "+?",
]

///|
/// The flags a whole pattern may start with.
let flag_sets : Array[String] = ["", "(?m)", "(?s)", "(?i)", "(?ms)"]

///|
/// Characters of the inputs, and bytes that are not well-formed UTF-8: a
/// lone continuation byte, a truncated two-byte sequence and a byte that
/// never starts one.
let input_pieces : Array[Bytes] = [
  b"a", b"b", b"A", b"_", b" ", b"1", b"\n", b"\xc3\xa9", b"\xe2\x82\xac", b"\x80",
  b"\xc3", b"\xff",
]

///|
/// The number of random inputs of each case, as the old random test had
/// for each pattern.
const RANDOM_INPUTS : Int32 = 40

///|
/// The number of inputs of each case spelt from its pattern, after the
/// random ones. Most random inputs miss the pattern early; these reach
/// further into it, and match or nearly match.
const SPELT_INPUTS : Int32 = 20

///|
/// The most pieces an input spelt from a pattern has: past it, the spelling
/// stops, and the input is cut short.
const MAX_SPELT_PIECES : Int32 = 16

///|
/// A pattern as the tree it was generated from, so that a failing pattern
/// shrinks to a smaller one. Its text is its parts written one after
/// another, so an alternation inside a concatenation reads as a wider
/// alternation, as in the text the old random test wrote.
#derive(Debug)
priv enum Pattern {
  /// One of `atoms`.
  Atom(String)
  /// The patterns one after another.
  Sequence(Array[Pattern])
  /// One pattern, `|`, the other.
  Either(Pattern, Pattern)
  /// The pattern in a group that opens with one of `group_openers`.
  Grouped(String, Pattern)
  /// The pattern in a group without capture, followed by one of
  /// `repetitions`.
  Repeated(Pattern, String)
}

///|
/// One case of the property: a pattern, after its flags, and the inputs
/// matched with one regex compiled from it, in order. Each input is a list
/// of `input_pieces`.
#derive(Debug)
priv struct Case {
  flags : String
  pattern : Pattern
  inputs : Array[Array[Bytes]]
}

///|
/// The index of a random one of `n` choices.
fn below(state : @quickcheck.RandomState, n : Int32) -> Int32 {
  state.next_uint(limit=n.reinterpret_as_uint()).reinterpret_as_int()
}

///|
/// A random pattern of nested concatenations, alternations, groups and
/// repetitions, `depth` levels deep at most.
fn Pattern::random(state : @quickcheck.RandomState, depth : Int32) -> Pattern {
  let pick = (items : Array[String]) => items[below(state, items.length())]
  if depth == 0 || below(state, 3) == 0 {
    return Atom(pick(atoms))
  }
  match below(state, 4) {
    0 => {
      let parts = []
      for _ in 0..<(1 + below(state, 4)) {
        parts.push(Pattern::random(state, depth - 1))
      }
      Sequence(parts)
    }
    1 => {
      let left = Pattern::random(state, depth - 1)
      Either(left, Pattern::random(state, depth - 1))
    }
    2 => {
      let open = pick(group_openers)
      Grouped(open, Pattern::random(state, depth - 1))
    }
    _ => {
      let inner = Pattern::random(state, depth - 1)
      Repeated(inner, pick(repetitions))
    }
  }
}

///|
/// A random input of up to eight pieces; one piece in twelve, on average,
/// is ill-formed UTF-8.
fn random_input(state : @quickcheck.RandomState) -> Array[Bytes] {
  let well_formed = input_pieces.length() - 3
  let pieces = []
  for _ in 0..<below(state, 9) {
    pieces.push(
      if below(state, 12) == 0 {
        input_pieces[well_formed + below(state, 3)]
      } else {
        input_pieces[below(state, well_formed)]
      },
    )
  }
  pieces
}

///|
/// The well-formed input pieces that an atom matches without flags, by
/// RE2's syntax: `.` matches any character but `\n`, `\w` is `[0-9A-Za-z_]`,
/// `\d` is `[0-9]` and `\s` is `[\t\n\f\r ]`. An assertion matches none.
fn matching_pieces(atom : String) -> Array[Bytes] {
  let any_but_newline = [
    b"a", b"b", b"A", b"_", b" ", b"1", b"\xc3\xa9", b"\xe2\x82\xac",
  ]
  match atom {
    "a" => [b"a"]
    "b" => [b"b"]
    "_" => [b"_"]
    " " => [b" "]
    "é" => [b"\xc3\xa9"]
    "\n" => [b"\n"]
    "1" => [b"1"]
    "." | "[^\n]" => any_but_newline
    "[ab]" => [b"a", b"b"]
    "[^a]" =>
      [b"b", b"A", b"_", b" ", b"1", b"\n", b"\xc3\xa9", b"\xe2\x82\xac"]
    "[a-zé]" => [b"a", b"b", b"\xc3\xa9"]
    "\\w" => [b"a", b"b", b"A", b"_", b"1"]
    "\\W" => [b" ", b"\n", b"\xc3\xa9", b"\xe2\x82\xac"]
    "\\d" => [b"1"]
    "\\s" => [b" ", b"\n"]
    _ => []
  }
}

///|
/// The least and the most times a repetition repeats in a spelt input:
/// up to 3 where it has no bound.
fn repeat_range(repetition : String) -> (Int32, Int32) {
  match repetition {
    "+" | "+?" | "{1,3}" => (1, 3)
    "?" => (0, 1)
    "{0,2}" => (0, 2)
    "{2}" => (2, 2)
    _ => (0, 3)
  }
}

///|
/// Spells a random input from the pattern into `out`: a piece that each
/// atom matches without flags, one side of each alternation, and each
/// repetition repeated as often as it allows. Assertions and flags are not
/// heeded, so the input may not match.
fn Pattern::spell(
  self : Pattern,
  state : @quickcheck.RandomState,
  out : Array[Bytes],
) -> Unit {
  match self {
    Atom(atom) => {
      let pieces = matching_pieces(atom)
      if !pieces.is_empty() && out.length() < MAX_SPELT_PIECES {
        out.push(pieces[below(state, pieces.length())])
      }
    }
    Sequence(parts) =>
      for part in parts {
        part.spell(state, out)
      }
    Either(left, right) =>
      if below(state, 2) == 0 {
        left.spell(state, out)
      } else {
        right.spell(state, out)
      }
    Grouped(_, inner) => inner.spell(state, out)
    Repeated(inner, repetition) => {
      let (least, most) = repeat_range(repetition)
      for _ in 0..<(least + below(state, most - least + 1)) {
        inner.spell(state, out)
      }
    }
  }
}

///|
/// The pattern's text.
fn Pattern::write(self : Pattern, out : StringBuilder) -> Unit {
  match self {
    Atom(atom) => out.write_string(atom)
    Sequence(parts) =>
      for part in parts {
        part.write(out)
      }
    Either(left, right) => {
      left.write(out)
      out.write_char('|')
      right.write(out)
    }
    Grouped(open, inner) => {
      out.write_string(open)
      inner.write(out)
      out.write_char(')')
    }
    Repeated(inner, repetition) => {
      out.write_string("(?:")
      inner.write(out)
      out.write_char(')')
      out.write_string(repetition)
    }
  }
}

///|
/// Whether some atom of the pattern is one of `items`.
fn Pattern::has_atom(self : Pattern, items : Array[String]) -> Bool {
  match self {
    Atom(atom) => items.contains(atom)
    Sequence(parts) => parts.iter().any(part => part.has_atom(items))
    Either(left, right) => left.has_atom(items) || right.has_atom(items)
    Grouped(_, inner) | Repeated(inner, _) => inner.has_atom(items)
  }
}

///|
/// Whether the pattern repeats some part of it.
fn Pattern::repeats(self : Pattern) -> Bool {
  match self {
    Atom(_) => false
    Sequence(parts) => parts.iter().any(Pattern::repeats)
    Either(left, right) => left.repeats() || right.repeats()
    Grouped(_, inner) => inner.repeats()
    Repeated(_, _) => true
  }
}

///|
/// Whether the pattern has an alternation.
fn Pattern::alternates(self : Pattern) -> Bool {
  match self {
    Atom(_) => false
    Sequence(parts) => parts.iter().any(Pattern::alternates)
    Either(_, _) => true
    Grouped(_, inner) | Repeated(inner, _) => inner.alternates()
  }
}

///|
/// Whether some group of the pattern sets a flag.
fn Pattern::sets_flags(self : Pattern) -> Bool {
  match self {
    Atom(_) => false
    Sequence(parts) => parts.iter().any(Pattern::sets_flags)
    Either(left, right) => left.sets_flags() || right.sets_flags()
    Grouped(open, inner) =>
      ["(?i:", "(?s:", "(?m:"].contains(open) || inner.sets_flags()
    Repeated(inner, _) => inner.sets_flags()
  }
}

///|
/// Smaller patterns: the pattern's parts in its place, its labels made the
/// simplest, and each part made smaller in place. Each has fewer nodes, or
/// as many with more of the simplest labels, so shrinking ends.
fn Pattern::smaller(self : Pattern) -> Array[Pattern] {
  match self {
    Atom(atom) => if atom == "a" { [] } else { [Atom("a")] }
    Sequence(parts) => {
      let out = parts.copy()
      if parts.length() > 1 {
        for i in 0..<parts.length() {
          let rest = parts.copy()
          rest.remove(i) |> ignore
          out.push(Sequence(rest))
        }
      }
      for i, part in parts {
        for smaller in part.smaller() {
          let changed = parts.copy()
          changed[i] = smaller
          out.push(Sequence(changed))
        }
      }
      out
    }
    Either(left, right) =>
      [
        left,
        right,
        ..left.smaller().map(left => Either(left, right)),
        ..right.smaller().map(right => Either(left, right)),
      ]
    Grouped(open, inner) =>
      [
        inner,
        ..if open == "(?:" {
          []
        } else {
          [Grouped("(?:", inner)]
        },
        ..inner.smaller().map(inner => Grouped(open, inner)),
      ]
    Repeated(inner, repetition) =>
      [
        inner,
        ..if repetition == "*" {
          []
        } else {
          [Repeated(inner, "*")]
        },
        ..inner.smaller().map(inner => Repeated(inner, repetition)),
      ]
  }
}

///|
/// Smaller inputs: each without one of its pieces, and each piece that is
/// not `a` made `a`.
fn smaller_inputs(input : Array[Bytes]) -> Array[Array[Bytes]] {
  let out = []
  for i in 0..<input.length() {
    let rest = input.copy()
    rest.remove(i) |> ignore
    out.push(rest)
  }
  for i, piece in input {
    if piece != b"a" {
      let changed = input.copy()
      changed[i] = b"a"
      out.push(changed)
    }
  }
  out
}

///|
/// The pattern's text, after its flags.
fn Case::text(self : Case) -> String {
  let out = StringBuilder()
  out.write_string(self.flags)
  self.pattern.write(out)
  out.to_string()
}

///|
/// An input's bytes.
fn joined(input : Array[Bytes]) -> Bytes {
  let out = @buffer.Buffer()
  for piece in input {
    out.write_bytes(piece)
  }
  out.to_bytes()
}

///|
/// The size is the patterns' depth, up to the three levels of the old
/// random test, so the first cases are the smallest.
impl @quickcheck.Arbitrary for Case with fn arbitrary(size, state) {
  let flags = flag_sets[below(state, flag_sets.length())]
  let pattern = Pattern::random(state, if size < 3 { size } else { 3 })
  let inputs = []
  for _ in 0..<RANDOM_INPUTS {
    inputs.push(random_input(state))
  }
  for _ in 0..<SPELT_INPUTS {
    let input = []
    pattern.spell(state, input)
    inputs.push(input)
  }
  { flags, pattern, inputs, }
}

///|
/// Fewer inputs first (each one alone, then all but one), then no flags, a
/// smaller pattern, and smaller inputs.
impl @quickcheck.Shrink for Case with fn shrink(self) {
  let out : Array[Case] = []
  let inputs = self.inputs
  if inputs.length() > 1 {
    for input in inputs {
      out.push({ ..self, inputs: [input], })
    }
    for i in 0..<inputs.length() {
      let rest = inputs.copy()
      rest.remove(i) |> ignore
      out.push({ ..self, inputs: rest, })
    }
  }
  if self.flags != "" {
    out.push({ ..self, flags: "", })
  }
  for pattern in self.pattern.smaller() {
    out.push({ ..self, pattern, })
  }
  for i, input in inputs {
    for smaller in smaller_inputs(input) {
      let changed = inputs.copy()
      changed[i] = smaller
      out.push({ ..self, inputs: changed, })
    }
  }
  out.iter()
}

///|
/// What a regex compiled from a case says of its inputs.
priv struct Outcome {
  /// Whether the pattern compiles; if it does not, nothing else is known.
  compiles : Bool
  /// For each input, in order: what `full_match` says, and what the Pike VM
  /// says.
  answers : Array[(Bool, Bool)]
  /// Whether the DFA still decides `full_match` after the last input, rather
  /// than the Pike VM it falls back to over its budget.
  by_dfa : Bool
}

///|
/// Compiles the case's pattern once and matches each input with it, with
/// `full_match` and with the Pike VM.
fn Case::run(self : Case) -> Outcome {
  let re = compile(self.text()) catch {
    _ => return { compiles: false, answers: [], by_dfa: false, }
  }
  let answers = self.inputs.map(input => {
    let bytes = joined(input)
    (re.full_match(bytes[:]), run(re.insts, bytes[:], Full).0 is Some(_))
  })
  { compiles: true, answers, by_dfa: re.dfa is Built(_), }
}

///|
/// The property: `full_match` agrees with the Pike VM on every input, and
/// its DFA, not the Pike VM it falls back to, decided them. A pattern that
/// does not compile has nothing to compare.
fn Outcome::holds(self : Outcome) -> Bool {
  !self.compiles || (self.by_dfa && self.answers.iter().all(a => a.0 == a.1))
}

///|
/// A failing case as it reads: the pattern's text, and each input with
/// both answers.
fn Case::describe(self : Case) -> String {
  let outcome = self.run()
  let out = StringBuilder()
  out.write_string("pattern \{@debug.to_string(self.text())}")
  if !outcome.compiles {
    out.write_string(" does not compile")
  } else if !outcome.by_dfa {
    out.write_string(", whose DFA was dropped")
  }
  for i, answer in outcome.answers {
    let (dfa, vm) = answer
    out.write_string("\ninput b\"")
    for byte in joined(self.inputs[i]) {
      match byte {
        b'\n' => out.write_string("\\n")
        b'"' | b'\\' => out.write_string("\\\{byte.to_char()}")
        b' '..<=b'~' => out.write_char(byte.to_char())
        _ => out.write_string("\\x\{byte.to_hex()}")
      }
    }
    out.write_string("\": full_match \{dfa}, Pike VM \{vm}")
  }
  out.to_string()
}

///|
test "full_match agrees with the Pike VM on random patterns and inputs" {
  // The outcome of the case the property passed last, which `observe` is
  // given next; no case is matched twice.
  let mut last : (Case, Outcome)? = None
  let mut compared = 0
  let mut matched = 0
  @quickcheck.check(
    (case : Case) => {
      let outcome = case.run()
      last = Some((case, outcome))
      outcome.holds()
    },
    observe=case => {
      let outcome = match last {
        Some((seen, outcome)) if physical_equal(seen, case) => outcome
        _ => case.run()
      }
      let answers = outcome.answers
      let random = answers[:@cmp.minimum(RANDOM_INPUTS, answers.length())]
      let random_matches = random.iter().filter(a => a.1).count()
      compared += random.length()
      matched += random_matches
      let spelt = answers[random.length():]
      [
        @quickcheck.classify(!outcome.compiles, "the pattern does not compile"),
        @quickcheck.classify(case.pattern.repeats(), "the pattern repeats"),
        @quickcheck.classify(
          case.pattern.alternates(),
          "the pattern alternates",
        ),
        @quickcheck.classify(
          case.pattern.has_atom(assertions),
          "the pattern asserts",
        ),
        @quickcheck.classify(
          case.pattern.has_atom(classes),
          "the pattern has a class",
        ),
        @quickcheck.classify(
          case.flags != "" || case.pattern.sets_flags(),
          "the pattern sets a flag",
        ),
        @quickcheck.classify(random_matches > 0, "a random input matches"),
        @quickcheck.classify(
          spelt.iter().any(a => a.1),
          "an input spelt from the pattern matches",
        ),
        @quickcheck.classify(
          answers.iter().any(a => !a.1),
          "an input does not match",
        ),
      ]
    },
    counterexample_context=Case::describe,
    count=3000,
    max_shrinks=1000,
    seed=FULL_MATCH_SEED,
  )
  // Enough of the random inputs match for the comparison to mean
  // something, as in the old random test.
  assert_true(matched * 20 > compared)
}

///|
/// The seed of the property that a regex whose DFA would outgrow its budget
/// drops it and gets the same results from the Pike VM. The tests run with
/// it on every push, in mutation runs and in kill confirmations, so a
/// failure reproduces. Each week, `scripts/random-seeds.py` writes a random
/// seed here in a working copy and prints it (CONTRIBUTING.md, "Seeds").
const OVER_BUDGET_SEED : UInt64 = 11880894484732572750

///|
/// How the regexes `X*aX{k}` of that property write `X`: as `(?:a|b)`, and
/// as the bracket class `[a-f]` written whole, as two ranges that adjoin, as
/// two that share `d`, in the other order, and with an item inside a range
/// and one after it. With k = 14, these are the six regexes of the random
/// test that the property replaced (#326).
let over_budget_parts : Array[String] = [
  "(?:a|b)", "[a-f]", "[a-cd-f]", "[a-dd-f]", "[d-fa-c]", "[fa-ed]",
]

///|
/// The least count k for which the DFA of `X*aX{k}` would outgrow its
/// budget: by `OverBudgetModel`'s count, all its states take 49,162 Ints,
/// against 23,562 for k = 10.
const LEAST_OVER_BUDGET : Int32 = 11

///|
/// The largest count k that the property draws: all the states of
/// `X*aX{k}` would take 58 times the budget.
const MOST_OVER_BUDGET : Int32 = 16

///|
/// The most inputs a case of the property has after the one that drops its
/// DFA.
const MOST_AFTER_DROP : Int32 = 20

///|
/// The most inputs a case of the property has when they keep its DFA.
const MOST_FEW_INPUTS : Int32 = 10

///|
/// The budget of a DFA, in Ints: 128 KiB (the README's "Linear time") of
/// four-byte Ints (DFA_BUDGET's doc comment: "The most Ints a DFA may hold in
/// its transition table and its states together").
const BUDGET_INTS : Int32 = 32768

///|
/// What the DFA of `X*aX{k}` holds after inputs of `a` and `b`, counted
/// without the DFA. A state is the set of instructions that the Pike VM's
/// threads are at (the README's "Linear time"). After an input, one thread
/// is in the loop `X*`, and one has consumed the pattern's `a` and then i
/// characters of `X{k}` for each `a` of the last k + 1 characters that is i
/// characters from the end, each at an instruction of its own. So a state
/// is the set of those `a`s, kept here as the bits of an Int, and its key
/// holds an instruction for each, one for the loop, and the context (the
/// doc comment of `states`; these programs have no assertion). A state takes
/// its key and a row of the table (the doc comment of `size`), one Int for
/// each byte class, and these programs have four whichever way `X` is
/// written: a class starts at byte 0, at `a`, at `b`, and after `b` or after
/// `f` (the doc comment of `classes`). Dfa::new builds the dead state, whose
/// key is empty (the doc comment of DEAD), and the start state, whose key is
/// the first instruction and the context: 4 + 6 Ints. The first state that
/// does not fit drops the DFA (the doc comment of DfaSlot's `TooLarge`).
priv struct OverBudgetModel {
  count : Int32
  /// The states built, by the bits of their `a`s.
  built : Map[Int32, Bool]
  mut size : Int32
  /// Whether an input has dropped the DFA.
  mut dropped : Bool
}

///|
/// The DFA of `X*aX{count}` as Dfa::new leaves it.
fn OverBudgetModel::new(count : Int32) -> OverBudgetModel {
  { count, built: Map([]), size: 4 + 6, dropped: false, }
}

///|
/// Reads an input of `a` and `b` as the DFA does, one character at a time,
/// until a state that does not fit drops the DFA.
fn OverBudgetModel::read(self : OverBudgetModel, input : Bytes) -> Unit {
  let window = (1 << (self.count + 1)) - 1
  let mut threads = 0
  for byte in input {
    if self.dropped {
      return
    }
    threads = ((threads << 1) | (if byte == b'a' { 1 } else { 0 })) & window
    if !self.built.contains(threads) {
      let ints = threads.popcnt() + 2 + 4
      if self.size + ints > BUDGET_INTS {
        self.dropped = true
      } else {
        self.built[threads] = true
        self.size += ints
      }
    }
  }
}

///|
/// One case of the property: the regex `X*aX{k}`, `X` written as the
/// `part`th of `over_budget_parts` and k its `count`, and the inputs matched
/// with one regex compiled from it, in order, each of `a` and `b`.
priv struct OverBudget {
  part : Int32
  count : Int32
  inputs : Array[Bytes]
}

///|
/// The regex's pattern.
fn OverBudget::text(self : OverBudget) -> String {
  let part = over_budget_parts[self.part]
  "\{part}*a\{part}{\{self.count}}"
}

///|
/// An input of `a` and `b` as text.
fn ab_text(input : Bytes) -> String {
  let out = StringBuilder()
  for byte in input {
    out.write_char(byte.to_char())
  }
  out.to_string()
}

///|
/// A case as a failure shows it: the pattern, then its inputs as text, in
/// order.
impl @debug.Debug for OverBudget with fn to_repr(self) {
  let inputs = @debug.to_string(self.inputs.map(ab_text))
  @debug.Repr::literal("\{@debug.to_string(self.text())} on \{inputs}")
}

///|
/// Whether the pattern matches the whole of an input of `a` and `b`, by
/// RE2's syntax: `X` matches either, so the input matches when it has more
/// than k characters and the (k + 1)th from the end is `a`.
fn OverBudget::means(self : OverBudget, input : Bytes) -> Bool {
  input.length() > self.count && input[input.length() - 1 - self.count] == b'a'
}

///|
/// An input as the random test that the property replaced drew it: 15 to
/// 54 characters, each `a` or `b` as likely.
fn over_budget_input(state : @quickcheck.RandomState) -> Bytes {
  let out = @buffer.Buffer()
  for _ in 0..<(15 + below(state, 40)) {
    out.write_byte(if below(state, 2) == 0 { b'a' } else { b'b' })
  }
  out.to_bytes()
}

///|
/// Each part and each count as likely. In 1 case of 10, inputs until they
/// drop the DFA (by `OverBudgetModel`), then up to MOST_AFTER_DROP more; in
/// the others, up to MOST_FEW_INPUTS inputs, which keep it: a character
/// builds one state at most, of at most k + 3 + 4 Ints, so 10 inputs build
/// at most 540 states of at most 23 Ints each, 12,420 Ints.
impl @quickcheck.Arbitrary for OverBudget with fn arbitrary(_size, state) {
  let part = below(state, over_budget_parts.length())
  let count = LEAST_OVER_BUDGET +
    below(state, MOST_OVER_BUDGET - LEAST_OVER_BUDGET + 1)
  let inputs = []
  if below(state, 10) == 0 {
    let model = OverBudgetModel::new(count)
    while !model.dropped {
      let input = over_budget_input(state)
      model.read(input)
      inputs.push(input)
    }
    for _ in 0..<below(state, MOST_AFTER_DROP + 1) {
      inputs.push(over_budget_input(state))
    }
  } else {
    for _ in 0..<(1 + below(state, MOST_FEW_INPUTS)) {
      inputs.push(over_budget_input(state))
    }
  }
  { part, count, inputs, }
}

///|
/// The first half of the inputs and all but the last first, then `[a-f]`
/// written whole and a smaller count, then each input alone and all but
/// one, then inputs with a character fewer or an `a` made `b`. A case that
/// fails only once its inputs drop the DFA keeps those inputs, so the
/// cheaper candidates come first. Each has fewer inputs, or as many with
/// the class written whole, a smaller count, fewer characters or fewer
/// `a`s, so shrinking ends.
impl @quickcheck.Shrink for OverBudget with fn shrink(self) {
  let out : Array[OverBudget] = []
  let inputs = self.inputs
  let n = inputs.length()
  if n > 1 {
    out.push({ ..self, inputs: inputs[:n / 2].to_owned(), })
    out.push({ ..self, inputs: inputs[:n - 1].to_owned(), })
  }
  if self.part != 1 {
    out.push({ ..self, part: 1, })
  }
  if self.count > LEAST_OVER_BUDGET {
    out.push({ ..self, count: self.count - 1, })
  }
  if n > 1 {
    for input in inputs {
      out.push({ ..self, inputs: [input], })
    }
    for i in 0..<n {
      let rest = inputs.copy()
      rest.remove(i) |> ignore
      out.push({ ..self, inputs: rest, })
    }
  }
  for i, input in inputs {
    let smaller = []
    for j in 0..<input.length() {
      smaller.push(
        Bytes::makei(input.length() - 1, k => {
          input[if k < j { k } else { k + 1 }]
        }),
      )
    }
    for j, byte in input {
      if byte == b'a' {
        smaller.push(
          Bytes::makei(input.length(), k => if k == j { b'b' } else { input[k] }),
        )
      }
    }
    for input in smaller {
      let changed = inputs.copy()
      changed[i] = input
      out.push({ ..self, inputs: changed, })
    }
  }
  out.iter()
}

///|
/// What a regex compiled from a case says of its inputs.
priv struct OverBudgetOutcome {
  /// Whether the pattern compiles; its counts are far below RE2's limit of
  /// 1000 (the README's "Limits"), so it should.
  compiles : Bool
  /// For each input, in order: what `full_match` says, what the Pike VM
  /// says, and what the pattern means (`OverBudget::means`).
  answers : Array[(Bool, Bool, Bool)]
  /// After each input: whether the regex has dropped its DFA, and whether
  /// `OverBudgetModel` says it has.
  drops : Array[(Bool, Bool)]
}

///|
/// Compiles the case's pattern once and matches each input with it, with
/// `full_match` and with the Pike VM.
fn OverBudget::run(self : OverBudget) -> OverBudgetOutcome {
  let re = compile(self.text()) catch {
    _ => return { compiles: false, answers: [], drops: [], }
  }
  let model = OverBudgetModel::new(self.count)
  let answers = []
  let drops = []
  for input in self.inputs {
    let full = re.full_match(input[:])
    let vm = run(re.insts, input[:], Full).0 is Some(_)
    answers.push((full, vm, self.means(input)))
    model.read(input)
    drops.push((re.dfa is TooLarge, model.dropped))
  }
  { compiles: true, answers, drops, }
}

///|
/// The property: the pattern compiles, `full_match`, the Pike VM and the
/// pattern's meaning agree on every input, and the regex has its DFA after
/// each input exactly while its states fit in the budget.
fn OverBudgetOutcome::holds(self : OverBudgetOutcome) -> Bool {
  self.compiles &&
  self.answers.iter().all(a => a.0 == a.1 && a.1 == a.2) &&
  self.drops.iter().all(d => d.0 == d.1)
}

///|
/// The input after which a case's regex had dropped its DFA, if it did:
/// as the regex says when `by_regex`, else as `OverBudgetModel` says.
fn OverBudgetOutcome::dropped_at(
  self : OverBudgetOutcome,
  by_regex : Bool,
) -> Int32? {
  for i, drop in self.drops {
    if (if by_regex { drop.0 } else { drop.1 }) {
      return Some(i)
    }
  }
  None
}

///|
/// A failing case as it reads: the pattern, the seed, where the DFA was
/// dropped and where it should have been, and each input whose answers
/// differ.
fn OverBudget::describe(self : OverBudget) -> String {
  let outcome = self.run()
  let out = StringBuilder()
  out.write_string(
    "pattern \{@debug.to_string(self.text())}, \{self.inputs.length()} inputs, with OVER_BUDGET_SEED = \{OVER_BUDGET_SEED}",
  )
  if !outcome.compiles {
    out.write_string(": it does not compile")
    return out.to_string()
  }
  let at = (input : Int32?) => {
    match input {
      Some(i) => "at input \{i}"
      None => "never"
    }
  }
  out.write_string(
    "\nthe regex dropped its DFA \{at(outcome.dropped_at(true))}; by its budget, \{at(outcome.dropped_at(false))}",
  )
  for i, answer in outcome.answers {
    let (full, vm, means) = answer
    if full != vm || vm != means {
      out.write_string(
        "\ninput \{i}, \{@debug.to_string(ab_text(self.inputs[i]))}: full_match \{full}, Pike VM \{vm}, the pattern \{means}",
      )
    }
  }
  out.to_string()
}

///|
test "a regex whose DFA would outgrow its budget drops it and gets the same results from the Pike VM" {
  // Telling whether the (k + 1)th character from the end is an `a` takes a
  // state for each of the 2^(k + 1) ways the last k + 1 characters can be.
  // The property's regexes are `X*aX{k}`, for k from 11 to 16 and `X` in
  // six ways, and their inputs are the random test's that it replaced: 15
  // to 54 characters of `a` and `b`. However a bracket class is written, it
  // is one set of characters, which CharSet keeps as "sorted,
  // non-overlapping, non-adjacent ranges" (its doc comment), so every
  // spelling of `[a-f]` compiles to the same program, and its states take as
  // much of the budget: `OverBudgetModel` counts them alike.
  //
  // A run draws, in 1 case of 6 each, `(?:a|b)`, `[a-f]` written whole and
  // each of its other four spellings, and each k from 11 to 16: all the
  // states would take 1.5, 3.1, 6.5, 13.5, 28 and 58 times the budget. In 1
  // case of 10, the inputs fill the budget and drop the DFA (the replaced
  // test's 300 inputs drop it at the 91st for k = 16 and at the 178th for
  // k = 11), and up to 20 inputs follow, which the Pike VM decides; the other
  // cases have 1 to 10 inputs, which keep it. Half of the characters are `a`,
  // so an input of more than k characters matches 1 time in 2.
  //
  // The maintainer confirmed these shares on 2026-12-01 (the forty-second
  // round of #275's answers, #326): 1 case in 10 fills the budget, and a
  // case ends at most 20 inputs after the one that drops the DFA, where the
  // replaced test fed each regex 202 more.
  let mut last : (OverBudget, OverBudgetOutcome)? = None
  let mut dropped = 0
  @quickcheck.check(
    (case : OverBudget) => {
      let outcome = case.run()
      last = Some((case, outcome))
      outcome.holds()
    },
    observe=case => {
      let outcome = match last {
        Some((seen, outcome)) if physical_equal(seen, case) => outcome
        _ => case.run()
      }
      let answers = outcome.answers
      let after = match outcome.dropped_at(true) {
        Some(i) => answers[i + 1:]
        None => answers[answers.length():]
      }
      if outcome.dropped_at(true) is Some(_) {
        dropped += 1
      }
      [
        @quickcheck.classify(case.part == 0, "X is (?:a|b)"),
        @quickcheck.classify(case.part == 1, "X is [a-f] written whole"),
        @quickcheck.classify(case.part > 1, "X is [a-f] written another way"),
        @quickcheck.classify(
          case.count == 14,
          "k is 14, as in the replaced random test",
        ),
        @quickcheck.classify(
          case.count <= 12,
          "the states would take under 4 budgets (k is 11 or 12)",
        ),
        @quickcheck.classify(
          case.count == 13 || case.count == 14,
          "the states would take 4 to 16 budgets (k is 13 or 14)",
        ),
        @quickcheck.classify(
          case.count >= 15,
          "the states would take over 16 budgets (k is 15 or 16)",
        ),
        @quickcheck.classify(
          outcome.dropped_at(true) is Some(_),
          "the inputs drop the DFA",
        ),
        @quickcheck.classify(
          after.length() > 0,
          "the Pike VM decides inputs after the drop",
        ),
        @quickcheck.classify(answers.iter().any(a => a.1), "an input matches"),
        @quickcheck.classify(
          answers.iter().any(a => !a.1),
          "an input does not match",
        ),
        @quickcheck.classify(
          after.iter().any(a => a.1),
          "an input after the drop matches",
        ),
      ]
    },
    counterexample_context=OverBudget::describe,
    count=300,
    max_shrinks=1000,
    seed=OVER_BUDGET_SEED,
  )
  // Some case dropped its DFA, as each regex of the replaced random test
  // did.
  assert_true(dropped > 0)
  // At the budget and one Int past it. The budget is 32768 Ints, 128 KiB
  // (the README's "Linear time"; DFA_BUDGET's doc comment: "The most Ints a
  // DFA may hold in its transition table and its states together"). The
  // DFA counts, for each state, its key and its row of the table, and four
  // Ints for each entry of the map (the doc comment of `size`; of `wide`:
  // "Each entry counts as four Ints against the budget"). A state's key is
  // the instructions its threads are at followed by the context, which is
  // always `EDGE` in a program without assertions, as in each of those
  // below (the doc comment of `states`), and its row an Int for each byte
  // class (of `table`); an entry of the map holds the next state for one
  // character beyond ASCII. A class starts at byte 0 and at each byte that
  // some instruction may tell from the byte before (the doc comment of
  // `classes`):`.` takes all but `\n`, and `a` is 0x61, so `.*aaaa` has
  // five, from 0x00, 0x0A, 0x0B, 0x61 and 0x62. Its dead state, whose key
  // is empty (the doc comments of `states` and `DEAD`), and its start state
  // (one instruction and the context) hold 5 + 7 Ints; `b` reaches the
  // loop's state, one instruction past `.` (7); each new character beyond
  // ASCII leads back there and adds an entry to the map (4); then each `a`
  // adds a state with one instruction more (8, 9, 10 and 11).
  let at_budget = compile(".*aaaa")
  // 12 + 7 + 4 * 8183 + 8 + 9 = 32768, reached by a state: kept.
  assert_false(at_budget.full_match(spread("b", 8183, "aa")[:]))
  assert_true(at_budget.dfa is Built(_))
  // At the budget, what the DFA has built already costs nothing more. Each
  // set of threads is one state (the README's "Linear time"), whose next
  // states are computed once and then looked up (the comment at the top of
  // re2/dfa.mbt). After `\n`, which `.` does not match, no thread is left:
  // the dead state, which Dfa::new builds. U+007F is ASCII, so the table
  // gives its next state (the doc comments of `byte_class` and `table`), in
  // the start state's row that `b` began. U+0100 after `b` is in the map
  // already (of `wide`), from the input before.
  assert_false(at_budget.full_match(b"\n"[:]))
  assert_true(at_budget.dfa is Built(_))
  assert_false(at_budget.full_match(b"\x7f"[:]))
  assert_true(at_budget.dfa is Built(_))
  assert_false(at_budget.full_match(spread("b", 1, "")[:]))
  assert_true(at_budget.dfa is Built(_))
  let entry_at_budget = compile(".*aaaa")
  // 12 + 7 + 4 * 8182 + 8 + 9 + 4 = 32768, reached by an entry of the map:
  // a character beyond ASCII after `aa` is new to the state `aa` reached.
  // Kept.
  assert_false(entry_at_budget.full_match(spread("b", 8182, "aa\u{100}")[:]))
  assert_true(entry_at_budget.dfa is Built(_))
  let past_budget = compile(".*aaaa")
  // 12 + 7 + 4 * 8178 + 8 + 9 + 10 + 11 = 32769: dropped, and the Pike VM
  // answers.
  assert_true(past_budget.full_match(spread("b", 8178, "aaaa")[:]))
  assert_true(past_budget.dfa is TooLarge)
  // An entry of the map crosses it too. `.*` has three classes, from 0x00,
  // 0x0A and 0x0B: its dead and start states hold 3 + 5 Ints, and `a`
  // reaches the loop's state (5).
  let by_entries = compile(".*")
  // 8 + 5 + 4 * 8188 = 32765: kept.
  assert_true(by_entries.full_match(spread("a", 8188, "")[:]))
  assert_true(by_entries.dfa is Built(_))
  // One new character more: 32769, dropped.
  assert_true(by_entries.full_match(spread("a", 8189, "")[:]))
  assert_true(by_entries.dfa is TooLarge)
  // A set of threads that the DFA reaches again is the same state, however
  // it is reached. `a*|.*` has five classes, from 0x00, 0x0A, 0x0B, 0x61 and
  // 0x62: its dead and start states hold 5 + 7 Ints, `b` reaches `.*`'s loop
  // alone (7), each new character beyond ASCII leads back there (4), `a`
  // reaches both loops (8), and the second `a` reaches both loops again.
  let both_loops = compile("a*|.*")
  // 12 + 7 + 4 * 8184 + 8 = 32763: kept. A second state for the two loops
  // would make 32771.
  assert_true(both_loops.full_match(spread("b", 8184, "")[:]))
  assert_true(both_loops.full_match(b"aa"[:]))
  assert_true(both_loops.dfa is Built(_))
  // A state that a character beyond ASCII leads to and that does not fit
  // drops the DFA, though an entry of the map would still fit (Dfa::add and
  // Dfa::full_match: over the budget, the Pike VM decides). `.*éé` has three
  // classes, from 0x00, 0x0A and 0x0B: its dead and start states hold 3 + 5
  // Ints, `b` reaches the loop's state (5), each new character beyond ASCII
  // leads back there (4), the first `é` adds a state of the loop and that
  // `é` (6) and an entry (4), and the second `é` needs a state of the loop
  // and both (7).
  let state_past = compile(".*éé")
  // 8 + 5 + 4 * 8185 + 6 + 4 = 32763: the state would make 32770, an entry
  // only 32767. Dropped, and the Pike VM answers.
  assert_true(state_past.full_match(spread("b", 8185, "éé")[:]))
  assert_true(state_past.dfa is TooLarge)
}

///|
/// The UTF-8 bytes of `prefix`, then of the `count` characters from U+0100
/// up, each once, then of `suffix`. `.` matches each of those characters,
/// and each is beyond ASCII.
fn spread(prefix : String, count : Int32, suffix : String) -> Bytes {
  let out = @buffer.Buffer()
  out.write_string_utf8(prefix)
  for i in 0..<count {
    out.write_char_utf8((0x100 + i).to_char().unwrap())
  }
  out.write_string_utf8(suffix)
  out.to_bytes()
}

///|
test "matching the same inputs again computes no next state or acceptance again" {
  // A next state is "computed once and then looked up" (the comment at the
  // top of re2/dfa.mbt), in the table for an ASCII byte and in the map for
  // a character beyond ASCII, and so is whether the input may end in a
  // state (the doc comments of `table`, `wide` and `accepts`). Each of these
  // computations runs Dfa::follow, which raises the stamp by one each time
  // it runs, and nothing else changes the stamp (the doc comment of
  // `stamp`). So a second round of the same inputs leaves the stamp where
  // the first round left it. `ab` reads two ASCII characters and ends where
  // the input may end; `x` leaves no thread through the table, and `é`
  // through the map; `a` ends where the input may not end, and so does the
  // empty input, in the start state.
  let re = compile("ab")
  let inputs = [b"ab", b"x", b"\xc3\xa9", b"a", b""]
  let answers = inputs.map(input => re.full_match(input[:]))
  guard re.dfa is Built(dfa) else { fail("`ab` dropped its DFA") }
  let stamp = dfa.stamp
  assert_eq(inputs.map(input => re.full_match(input[:])), answers)
  assert_eq(dfa.stamp, stamp)
}

///|
test "a regex keeps each state's next states beyond ASCII apart from every other state's" {
  // The DFA keeps the next state of each state for each character beyond
  // ASCII in a map, at `state * 0x110000 + character` (the doc comment of
  // `wide`), built the first time an input reaches it and then looked up
  // (the README's "Linear time"). A character beyond ASCII is U+0080 to
  // U+10FFFF, so two states' keys stay apart only while the multiplier is
  // larger than the difference of any two such characters. `.` has two
  // states that read one: the start state, and the state after one
  // character (`a` leads there through the table). Each of two regexes
  // reads first, from the start state, one set of characters, and then,
  // after `a`, the other: 530 characters from U+10FFFF down, 2100 apart
  // (none a surrogate), and the 4200 from U+0080 up. A character of the
  // first set minus one of the second takes every value from 0 to
  // 0x10FF7F, so with a key that met another state's, some `a` and
  // character would match. Each regex keeps its DFA: 4730 entries of the
  // map, four Ints each (the doc comment of `size`). `.` matches one code
  // point, so each character alone matches as a whole and `a` followed by
  // one does not; RE2 (google-re2 1.1.20240702, `fullmatch` on the UTF-8
  // bytes) gives the same for every input here.
  let high = []
  for c = 0x10FFFF; c >= 0x80; c = c - 2100 {
    if c < 0xD800 || c > 0xDFFF {
      high.push(c)
    }
  }
  let low = Array::makei(4200, i => 0x80 + i)
  let encode = (prefix : String, c : Int32) => {
    let out = @buffer.Buffer()
    out.write_string_utf8(prefix)
    out.write_char_utf8(c.to_char().unwrap())
    out.to_bytes()
  }
  let differ = []
  for sets in [(high, low), (low, high)] {
    let (first, second) = sets
    let re = compile(".")
    for c in first {
      if !re.full_match(encode("", c)[:]) {
        differ.push("U+\{c.to_string(radix=16)} alone does not match")
      }
    }
    for c in second {
      if re.full_match(encode("a", c)[:]) {
        differ.push("a and U+\{c.to_string(radix=16)} match")
      }
    }
    assert_true(re.dfa is Built(_))
  }
  assert_eq(high.length(), 530)
  debug_inspect(differ, content="[]")
}

///|
/// The leaves of the exhaustive comparison's patterns: a character of ASCII
/// and one beyond it, `.`, a negated class, and the six assertions: `^` and
/// `$` of the input, of a line with `(?m)`, `\b` and `\B`.
let small_leaves : Array[String] = [
  "a", "é", ".", "[^a]", "^", "$", "(?m:^)", "(?m:$)", "\\b", "\\B",
]

///|
/// How a node of the exhaustive comparison's trees repeats its child.
let small_repetitions : Array[String] = ["*", "+", "?", "{2}"]

///|
/// The characters of the exhaustive comparison's inputs: `a`, which the
/// patterns name, `b`, which none names, `\n`, and `é`, of two bytes.
let small_characters : Array[Bytes] = [b"a", b"b", b"\n", b"\xc3\xa9"]

///|
/// The most nodes of a tree of the exhaustive comparison.
const SMALL_NODES : Int32 = 5

///|
/// The most characters of an input of the exhaustive comparison.
const SMALL_LENGTH : Int32 = 3

///|
/// A pattern written from a tree, and what it needs inside a larger one: a
/// leaf takes a repetition as it is, anything else in `(?:` and `)`, and an
/// alternation is grouped when it is put after or before another tree.
priv struct Written {
  text : String
  leaf : Bool
  alternation : Bool
}

///|
/// The patterns written from every tree of exactly n nodes, at index n, for
/// each n up to `nodes`: a leaf is one of `small_leaves`, a node of one
/// child repeats it with one of `small_repetitions`, and a node of two
/// children puts them one after the other or as alternatives.
fn small_trees(nodes : Int32) -> Array[Array[Written]] {
  let by_nodes : Array[Array[Written]] = [[]]
  let group = (tree : Written) => {
    if tree.alternation {
      "(?:\{tree.text})"
    } else {
      tree.text
    }
  }
  for n in 1..<=nodes {
    let trees = []
    if n == 1 {
      for leaf in small_leaves {
        trees.push({ text: leaf, leaf: true, alternation: false, })
      }
    }
    for child in by_nodes[n - 1] {
      let inner = if child.leaf { child.text } else { "(?:\{child.text})" }
      for repetition in small_repetitions {
        trees.push({
          text: inner + repetition,
          leaf: false,
          alternation: false,
        })
      }
    }
    for left_nodes in 1..<(n - 1) {
      for left in by_nodes[left_nodes] {
        for right in by_nodes[n - 1 - left_nodes] {
          trees.push({
            text: group(left) + group(right),
            leaf: false,
            alternation: false,
          })
          trees.push({
            text: "\{left.text}|\{right.text}",
            leaf: false,
            alternation: true,
          })
        }
      }
    }
    by_nodes.push(trees)
  }
  by_nodes
}

///|
/// Every input of up to `length` of `small_characters`, the shorter first.
fn small_inputs(length : Int32) -> Array[Bytes] {
  let inputs = [b""]
  let mut from = 0
  for _ in 0..<length {
    let to = inputs.length()
    for i in from..<to {
      for character in small_characters {
        let out = @buffer.Buffer()
        out.write_bytes(inputs[i])
        out.write_bytes(character)
        inputs.push(out.to_bytes())
      }
    }
    from = to
  }
  inputs
}

///|
test "full_match agrees with the Pike VM on every pattern and input up to a small size" {
  // Every pattern written from a tree of at most 5 nodes, where a leaf is
  // one of `small_leaves`, a node of one child repeats it with `*`, `+`, `?`
  // or `{2}`, and a node of two children puts them one after the other or as
  // alternatives: 10 trees of 1 node, 40 of 2, 360 of 3, 3,040 of 4 and
  // 29,760 of 5, 33,210 in all. A sequence or an alternation of three leaves
  // is written alike from both its trees, which takes 2,000 away: 31,210
  // patterns, and each compiles. Each is compiled once and matched with
  // every input of up to 3 of `small_characters`, 1 + 4 + 16 + 64 = 85, in
  // order: 2,652,850 comparisons of what `full_match` says with what the
  // Pike VM says.
  //
  // The DFA decides `full_match` alone; `search` and the step counts run
  // the Pike VM (the README's "Linear time"). So `full_match` is compared,
  // as in the first property. The leaves are what the DFA tells apart: a
  // character it reads through its table and one through its map (the doc
  // comments of `table` and `wide`), sets that hold characters beyond ASCII,
  // `\n` in one of them, and the six assertions, for which a state keeps the
  // context of the last character (the doc comment of `states`) and the byte
  // classes split at `\n` and the word characters (of `classes`). The
  // repetitions are the three, and a counted one. The inputs hold `b`, which
  // no pattern names, `\n` and `é`. A byte of ill-formed UTF-8, which ends
  // the DFA's run at once, is left to the first property, which draws one
  // in each twelve pieces.
  //
  // Both engines run on every input: a regex whose DFA cannot decide an
  // input within its budget drops it for good, and the Pike VM decides from
  // then on (the doc comment of DfaSlot's `TooLarge`), so a regex that still
  // has its DFA after its last input had every input decided by it. Each
  // does, as the test checks.
  //
  // The bounds: re2's tests run in the arm64 native test job that bounds
  // CI's wall time, and with every re2 mutant of every mutation run, so the
  // maintainer gave this test about 1 s on wasm-gc (#326). On an arm64
  // laptop it takes about 0.6 s on wasm-gc and 1.2 s natively. Inputs of up
  // to 4 characters build 1% more states than inputs of up to 3 for these
  // patterns, and patterns of up to 4 nodes ten times fewer; the next
  // sizes, 5 nodes with 4 characters and 4 nodes with 6, take about 2 s and
  // 3 s on wasm-gc.
  //
  // The maintainer confirmed this size on 2026-12-01 (the forty-second round
  // of #275's answers, #326): 5 nodes and 3 characters, as the largest
  // within about 1 s. The other sizes under 1 s on wasm-gc that no other
  // such size matches or exceeds in both bounds were 4 nodes with 5
  // characters (0.74 s) and 3 nodes with 6 (0.32 s); 3 nodes with 7 take
  // 1.17 s.
  let trees = small_trees(SMALL_NODES)
  let inputs = small_inputs(SMALL_LENGTH)
  let patterns : Map[String, Bool] = Map([])
  let mut comparisons = 0
  let differ = []
  for trees_of_n in trees {
    for tree in trees_of_n {
      if patterns.contains(tree.text) {
        continue
      }
      patterns[tree.text] = true
      let pattern = @debug.to_string(tree.text)
      let re = compile(tree.text) catch {
        _ => {
          differ.push("\{pattern} does not compile")
          continue
        }
      }
      for input in inputs {
        comparisons += 1
        let dfa = re.full_match(input[:])
        let vm = run(re.insts, input[:], Full).0 is Some(_)
        if dfa != vm && differ.length() < 20 {
          differ.push(
            "\{pattern} on \{@debug.to_string(input)}: full_match \{dfa}, Pike VM \{vm}",
          )
        }
      }
      if !(re.dfa is Built(_)) {
        differ.push("\{pattern} dropped its DFA")
      }
    }
  }
  assert_eq(trees.map(trees_of_n => trees_of_n.length()), [
    0, 10, 40, 360, 3040, 29760,
  ])
  assert_eq(patterns.length(), 31210)
  assert_eq(inputs.length(), 85)
  assert_eq(comparisons, 2652850)
  debug_inspect(differ, content="[]")
}
