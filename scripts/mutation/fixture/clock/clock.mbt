// The fixture of the schema's tests (scripts/mutation/test_schema.py): this
// package and the program cmd/tell, which imports it, stand for smock's
// server and cmd/smock, which only tests that run the program reach. A
// comment in each function gives the outcome its BODY mutant has with tests
// that run the program and read its exit status, with the reason.

///|
/// An hour of the day, from 0 to 23.
pub struct Hour {
  value : Int32
}

///|
/// What comes before noon or after it.
pub(open) trait Halved {
  fn is_morning(Self) -> Bool
}

///|
/// Whether `n` is an hour of the day.
pub fn is_hour(n : Int32) -> Bool {
  // BODY `{ false }`: killed, by `tell valid 9`.
  0 <= n && n < 24
}

///|
/// The hour that it is `n` hours after midnight.
pub fn Hour::after_midnight(n : Int32) -> Hour {
  // BODY: no default, since the type is the program's own.
  { value: n % 24, }
}

///|
pub impl Halved for Hour with fn is_morning(self) {
  // BODY: no default in operator set v1, since the implementation writes no
  // return type, as some of server's do not. As a listed mutant,
  // `{ false }`: killed, by `tell morning 9`.
  self.value < 12
}

///|
/// The hour in words, which the program prints.
pub fn Hour::words(self : Hour) -> String {
  // BODY `{ "" }`: survives, since it changes no exit status.
  "\{self.value} o'clock"
}

///|
/// How far one turn of `count_down` goes.
fn step() -> Int32 {
  // BODY `{ 0 }`: timed out, by `tell turns 3`, since the count never ends.
  1
}

///|
/// Counts from `n` down to 0, and gives how many turns that took.
pub fn count_down(n : Int32) -> Int32 {
  // BODY `{ 0 }`: killed, by `tell turns 3`, whose status is 3.
  let mut left = n
  let mut turns = 0
  while left > 0 {
    left -= step()
    turns += 1
  }
  turns
}
