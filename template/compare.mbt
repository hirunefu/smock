// Comparing JSON values by what they mean rather than how they are written:
// numbers by their value, which `json` conditions, the conditions of `$if`,
// `find` and list filters share, and list sorts order by, and members with
// a value taken as text, as `find` and list filters compare them.

///|
/// Whether two parsed JSON numbers, `a` and `b`, have the same value.
///
/// The parser keeps a number's source text, `a_text` or `b_text`, when its
/// Double cannot hold it: an integer written with no point and no exponent
/// whose magnitude is 2^53 or more, or a number beyond a Double's range,
/// which becomes an infinity. Two such numbers are compared by their text,
/// as exact decimals, so that two 64-bit IDs that differ in their last
/// digit differ, except that a number whose exponent has more than 18
/// digits is the same only as one with the same exponent:
/// `1e1000000000000000000` is not `10e999999999999999999`. Any other pair
/// is compared by their Doubles.
pub fn same_number(
  a : Double,
  a_text : String?,
  b : Double,
  b_text : String?,
) -> Bool {
  match (a_text, b_text) {
    (Some(a_text), Some(b_text)) =>
      canonical_number(a_text) == canonical_number(b_text)
    _ => a == b
  }
}

///|
/// How two parsed JSON numbers, `a` and `b`, order by their value: negative
/// when `a` is below `b`, positive when above, and 0 when `same_number`
/// finds them the same, but for an exponent of 10^18 or more, or of -10^18
/// or less, and for two numbers that did not both keep their text and whose
/// Doubles are equal, as below. Two numbers that kept their source text,
/// `a_text` and `b_text`, are ordered by it, as exact decimals, so that two
/// 64-bit IDs that differ in their last digit order exactly. In such a
/// text, an exponent of 10^18 or more counts as above every smaller one,
/// and one of -10^18 or less as below every larger one, whatever its
/// digits, for a number that is not zero: so `1e1000000000000000000` comes
/// after `100e999999999999999999`, though it is the smaller, as
/// docs/definition-files/crud-stubs.md, "Sort", says of a list's sort, and
/// two numbers whose exponents are both 10^18 or more, or both -10^18 or
/// less, are ordered as if those exponents were the same: by where the
/// point stands among their digits, then by the digits. Any other pair is
/// ordered by their Doubles, so two numbers whose Doubles are equal give 0,
/// as `same_number` finds them the same, though their values may differ:
/// `9007199254740993`, which keeps its text, against `9007199254740992.5`,
/// which keeps none, and `1.00000000000000001` against `1`, neither of
/// which keeps its text.
pub fn compare_numbers(
  a : Double,
  a_text : String?,
  b : Double,
  b_text : String?,
) -> Int32 {
  match (a_text, b_text) {
    (Some(a_text), Some(b_text)) =>
      ExactNumber::parse(a_text).compare(ExactNumber::parse(b_text))
    _ => a.compare(b)
  }
}

///|
/// A JSON number as an exact decimal: its sign, its significant digits and
/// the power of ten of the first of them.
priv struct ExactNumber {
  /// -1, 0 or 1.
  sign : Int32
  /// The significant digits, without leading or trailing zeros: none for
  /// zero.
  digits : String
  /// The power of ten of the first significant digit. An exponent of more
  /// than 18 digits counts as one of 4 * 10^18, with its sign, beyond what
  /// any shorter exponent and the length of a text give.
  power : Int64
}

///|
/// The number that `text`, a JSON number, writes.
fn ExactNumber::parse(text : String) -> ExactNumber {
  let parts = scan_number(text)
  if parts.digits == "" {
    return { sign: 0, digits: "", power: 0L, }
  }
  // The first significant digit stands `digits.length() - 1` places before
  // the last.
  {
    sign: if parts.negative {
      -1
    } else {
      1
    },
    digits: parts.digits,
    power: parts.last + (parts.digits.length() - 1).to_int64(),
  }
}

///|
/// How two exact numbers order: by sign, then by the power of ten of
/// their first digit, then digit by digit.
fn ExactNumber::compare(self : ExactNumber, other : ExactNumber) -> Int32 {
  if self.sign != other.sign || self.sign == 0 {
    return self.sign.compare(other.sign)
  }
  let magnitude = if self.power != other.power {
    self.power.compare(other.power)
  } else {
    let a = self.digits
    let b = other.digits
    let mut order = a.length().compare(b.length())
    for i in 0..<a.length().min(b.length()) {
      if a[i] != b[i] {
        order = a[i].compare(b[i])
        break
      }
    }
    order
  }
  self.sign * magnitude
}

///|
/// The JSON number `text` written so that two numbers whose exponents have
/// at most 18 digits have the same canonical text exactly when they have
/// the same value: `0`, or an optional `-`, the significant digits without
/// leading or trailing zeros, `e` and the power of ten of the last digit.
/// It takes time linear in the length of `text`, however large its
/// exponent.
fn canonical_number(text : String) -> String {
  let parts = scan_number(text)
  if parts.digits == "" {
    return "0"
  }
  let sign = if parts.negative { "-" } else { "" }
  let exponent = parts.exponent
  // An Int64 holds any exponent of at most 18 digits plus the shift, which
  // the length of `text` bounds. A longer one is kept as written, with the
  // shift apart: such numbers are equal only when written alike.
  if exponent.length() <= 18 {
    "\{sign}\{parts.digits}e\{parts.last}"
  } else {
    let exponent_sign = if parts.exponent_negative { "-" } else { "" }
    "\{sign}\{parts.digits}e\{exponent_sign}\{exponent}+\{parts.shift}"
  }
}

///|
/// A JSON number's text, read into its parts, as `canonical_number`,
/// `ExactNumber::parse` and `decimal_digits` read it.
priv struct NumberParts {
  /// Whether it is written with `-`.
  negative : Bool
  /// The significant digits, without leading or trailing zeros: empty for
  /// zero.
  digits : String
  /// The power of ten of the last significant digit, not of use for zero.
  /// An exponent of more than 18 digits counts as one of 4 * 10^18, with
  /// its sign, beyond what any shorter exponent and the length of a text
  /// give.
  last : Int64
  /// The power of ten of the last significant digit, less the exponent:
  /// the trailing zeros dropped, less the digits after the point.
  shift : Int32
  /// Whether the exponent is written with `-`.
  exponent_negative : Bool
  /// The exponent's digits, without leading zeros: empty when it has none,
  /// or is 0.
  exponent : String
}

///|
/// The parts of `text`, a JSON number: its sign, significant digits, the
/// power of ten of the last of them, shift and exponent, read in one pass.
fn scan_number(text : String) -> NumberParts {
  let negative = text.has_prefix("-")
  let digits = StringBuilder()
  let mut fraction_digits = 0
  let mut in_fraction = false
  let exponent = StringBuilder()
  let mut exponent_kept = false
  let mut exponent_negative = false
  let mut in_exponent = false
  for c in text {
    match c {
      '-' if in_exponent => exponent_negative = true
      '-' | '+' => ()
      '.' => in_fraction = true
      'e' | 'E' => in_exponent = true
      _ if in_exponent =>
        // Leading zeros do not count.
        if exponent_kept || c != '0' {
          exponent.write_char(c)
          exponent_kept = true
        }
      _ => {
        digits.write_char(c)
        if in_fraction {
          fraction_digits += 1
        }
      }
    }
  }
  let digits = digits.to_string()
  let exponent = exponent.to_string()
  let mut start = 0
  while start < digits.length() && digits[start] == '0' {
    start += 1
  }
  let mut end = digits.length()
  while end > start && digits[end - 1] == '0' {
    end -= 1
  }
  let shift = digits.length() - end - fraction_digits
  let mut power = 0L
  if exponent.length() > 18 {
    power = 4_000_000_000_000_000_000L
  } else {
    for c in exponent {
      power = power * 10L + (c.to_int() - '0'.to_int()).to_int64()
    }
  }
  if exponent_negative {
    power = -power
  }
  {
    negative,
    digits: digits[start:end].to_owned(),
    last: power + shift.to_int64(),
    shift,
    exponent_negative,
    exponent,
  }
}

///|
/// The sign of `text`, a JSON number, its significant digits, without
/// leading or trailing zeros, none for zero, and the power of ten of the
/// last of them, as `NumberParts` holds them. It is public so that the
/// OpenAPI import reads a number as `template` does.
pub fn decimal_digits(text : String) -> (Bool, String, Int64) {
  let parts = scan_number(text)
  (parts.negative, parts.digits, parts.last)
}

///|
/// A value that members are compared with, as `find` and list filters
/// compare them: a text, such as a query parameter's value, and the JSON
/// number it is, if it is one, read once for every member compared with
/// it.
struct FilterValue {
  text : String
  number : Json?
}

///|
/// The value whose text is `text`.
pub fn FilterValue::FilterValue(text : String) -> FilterValue {
  { text, number: number_of(text), }
}

///|
/// Whether the member value `actual` meets the value: a string equal to
/// its text; a number, when the text is a JSON number of equal value,
/// compared as `json` conditions compare numbers (see `same_number`), so
/// `12.50` meets `12.5` and integers beyond 2^53 compare exactly; or
/// `true`, `false` or `null`, when the text is that word. An object or an
/// array never meets it.
pub fn FilterValue::matches(self : FilterValue, actual : Json) -> Bool {
  match actual {
    String(text) => text == self.text
    Number(n, repr~) =>
      self.number is Some(Number(m, repr=m_text)) &&
      same_number(n, repr, m, m_text)
    True => self.text == "true"
    False => self.text == "false"
    Null => self.text == "null"
    Object(_) | Array(_) => false
  }
}
