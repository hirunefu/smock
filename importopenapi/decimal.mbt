// Exact decimal numbers, for the bounds of sampled numbers. A bound has at
// most 18 digits before the point and 18 after. The sampler only adds or
// subtracts 1, halves a sum of two bounds and rounds to a whole number, so
// a number is kept as an integer count of 10^-19, one place more than a
// bound has, and halving a sum is exact. The arithmetic uses no float, so
// every target gives the same digits.

///|
/// The most digits a bound has before its point, and after it.
let max_places : Int32 = 18

///|
/// The places a number keeps after its point.
let places : Int32 = max_places + 1

///|
/// 10^19, the number 1 in units of 10^-19.
let one_unit : @bigint.BigInt = 10N.pow(@bigint.BigInt::from_int(places))

///|
/// An exact decimal number.
priv struct Decimal {
  /// The number times 10^19.
  units : @bigint.BigInt
}

///|
/// The number that `text` writes, or `None` when it has more than 18 digits
/// before the point or after it. `text` is a JSON number as
/// `@template.number_text` writes it, such as `-1.50` or `2.5e-3`. Leading
/// and trailing zeros do not count.
fn Decimal::parse(text : String) -> Decimal? {
  let (negative, digits, last) = @template.decimal_digits(text)
  if digits == "" {
    return Some({ units: 0N, })
  }
  if last + digits.length().to_int64() > max_places.to_int64() ||
    -last > max_places.to_int64() {
    return None
  }
  let units = @string.parse_bigint(digits + "0".repeat(places + last.to_int())) catch {
    _ => return None
  }
  Some({ units: if negative { -units } else { units }, })
}

///|
/// The number as a plain decimal: no exponent, no leading zeros and no
/// trailing zeros after the point, such as `-2.5` or `0`.
fn Decimal::text(self : Decimal) -> String {
  let negative = self.units < 0N
  let digits = (if negative { -self.units } else { self.units }).to_string()
  let digits = digits.pad_start(places + 1, '0')
  let point = digits.length() - places
  let mut end = digits.length()
  while end > point && digits[end - 1] == '0' {
    end -= 1
  }
  let out = StringBuilder()
  if negative {
    out.write_char('-')
  }
  out.write_string(digits.exact_view(end=point).to_owned())
  if end > point {
    out.write_char('.')
    out.write_string(digits.exact_view(start=point, end~).to_owned())
  }
  out.to_string()
}

///|
/// The number as JSON: its text, kept so that the file writes its exact
/// digits, and the nearest double. The text is a plain decimal, which
/// `@string.parse_double` always reads: it raises only for a text that is
/// no number, or for a number past the largest double, and a sampled
/// number has at most 19 digits before its point.
fn Decimal::to_json(self : Decimal) -> Json {
  let text = self.text()
  // The text is a plain decimal, which always parses.
  let value = @string.parse_double(text) catch {
    _ => abort("a plain decimal parses as a double")
  }
  Json::number(value, repr=text)
}

///|
/// Compares two numbers.
fn Decimal::compare(self : Decimal, other : Decimal) -> Int32 {
  self.units.compare(other.units)
}

///|
/// Zero.
fn Decimal::zero() -> Decimal {
  { units: 0N, }
}

///|
/// The number plus `n`.
fn Decimal::plus(self : Decimal, n : Int32) -> Decimal {
  { units: self.units + @bigint.BigInt::from_int(n) * one_unit, }
}

///|
/// The number halfway between `self` and `other`. The sum of two numbers
/// with at most 18 places is a whole count of 10^-18, so its half is exact
/// in units of 10^-19.
fn Decimal::middle(self : Decimal, other : Decimal) -> Decimal {
  { units: (self.units + other.units) / 2N, }
}

///|
/// What the number is above the whole number at or below it, in units of
/// 10^-19: from 0 up to, not including, 10^19.
fn Decimal::fraction_units(self : Decimal) -> @bigint.BigInt {
  let rest = self.units % one_unit
  if rest < 0N {
    rest + one_unit
  } else {
    rest
  }
}

///|
/// Whether the number is whole.
fn Decimal::is_whole(self : Decimal) -> Bool {
  self.fraction_units() == 0N
}

///|
/// The largest whole number at or below the number.
fn Decimal::floor(self : Decimal) -> Decimal {
  { units: self.units - self.fraction_units(), }
}

///|
/// The smallest whole number at or above the number.
fn Decimal::ceil(self : Decimal) -> Decimal {
  if self.is_whole() {
    self
  } else {
    self.floor().plus(1)
  }
}
