// Faults: the delay and the connection fault of a Stub's `fault`, and their
// reader.

///|
/// The Faults a Stub injects when it matches. Their random draws come from
/// the Stub's own generator when it has a seed, and otherwise from the
/// process generator.
#derive(Debug, Eq)
pub struct Fault {
  /// A delay before the status line is written.
  delay : Delay?
  /// A connection Fault, injected instead of the response.
  connection : ConnectionFault?
  /// The seed of the Stub's own generator, from 0 to `max_seed`.
  seed : UInt64?
}

///|
/// The longest duration a Definition file can give, in milliseconds, such
/// as a delay: the largest `Int`, about 24 days.
let max_milliseconds : Int32 = @int.MAX_VALUE

///|
/// The largest seed, 2^53 - 1: up to it, a JSON number holds every integer
/// exactly.
pub let max_seed : UInt64 = 9007199254740991

///|
/// A delay drawn from a distribution, applied to a share of the matched
/// requests.
#derive(Debug, Eq)
pub struct Delay {
  distribution : Distribution
  /// The share of matched requests the delay applies to, from 0 to 1.
  probability : Double
}

///|
/// A distribution of delays, in whole milliseconds.
#derive(Debug, Eq)
pub enum Distribution {
  /// Always this many milliseconds.
  Fixed(Int32)
  /// A whole number of milliseconds drawn uniformly from `min` to `max`,
  /// both included. `min` does not exceed `max`.
  Uniform(min~ : Int32, max~ : Int32)
  /// A number of milliseconds drawn from a log-normal distribution with
  /// this median, where `sigma` is the standard deviation of its natural
  /// logarithm.
  Lognormal(median~ : Int32, sigma~ : Double)
}

///|
/// A connection Fault, applied to a share of the matched requests.
#derive(Debug, Eq)
pub struct ConnectionFault {
  kind : ConnectionKind
  /// The share of matched requests the Fault applies to, from 0 to 1.
  probability : Double
}

///|
/// How a connection Fault ends the connection.
#derive(Debug, Eq)
pub enum ConnectionKind {
  /// Read the whole request, then reset the connection (an RST) without
  /// writing anything.
  Reset
  /// Close the connection without writing anything.
  Close
  /// Write the status line, the headers and the first half of the body,
  /// then close the connection.
  Partial
}

///|
/// The kind's name, as Definition files and the Journal write it: `reset`,
/// `close` or `partial`.
pub fn ConnectionKind::name(self : ConnectionKind) -> String {
  match self {
    Reset => "reset"
    Close => "close"
    Partial => "partial"
  }
}

///|
/// The kinds of connection Fault, in the order messages list them.
let connection_kinds : Array[ConnectionKind] = [Reset, Close, Partial]

///|
/// The kind with the name `name`, if any.
fn connection_kind(name : String) -> ConnectionKind? {
  connection_kinds.iter().find_first(kind => kind.name() == name)
}

///|
/// Reads the Faults of a Stub.
fn File::read_fault(self : File, pointer : String, json : Json) -> Fault? {
  guard json is Object(fault) else {
    self.error(pointer, "must be an object")
    return None
  }
  let mut delay = None
  let mut connection = None
  let mut seed = None
  for key, value in fault {
    let field = child_pointer(pointer, key)
    match key {
      "delay" => delay = self.read_delay(field, value)
      "connection" => connection = self.read_connection_fault(field, value)
      "seed" => seed = self.read_seed(field, value)
      _ => self.unknown_field(field)
    }
  }
  Some({ delay, connection, seed, })
}

///|
/// Reads a delay: exactly one distribution, and a probability.
fn File::read_delay(self : File, pointer : String, json : Json) -> Delay? {
  let mut probability = 1.0
  let distribution = self.read_distribution(pointer, json, (key, field, value) => {
    if key == "probability" {
      probability = self.read_probability(field, value)
    } else {
      self.unknown_field(field)
    }
  })
  distribution.map(distribution => { distribution, probability, })
}

///|
/// Reads a wait of an LLM reply's stream: exactly one distribution, as a
/// delay gives it, but without a probability, since every stream waits.
fn File::read_wait(self : File, pointer : String, json : Json) -> Distribution? {
  self.read_distribution(pointer, json, (_, field, _) => {
    self.unknown_field(field)
  })
}

///|
/// Reads exactly one distribution, `fixed`, `uniform` or `lognormal`, from
/// the object `json` at `pointer`. Each other member goes to `other`, with
/// its key, its JSON Pointer and its value.
fn File::read_distribution(
  self : File,
  pointer : String,
  json : Json,
  other : (String, String, Json) -> Unit,
) -> Distribution? {
  guard json is Object(fields) else {
    self.error(pointer, "must be an object")
    return None
  }
  let mut distribution = None
  for key, value in fields {
    let field = child_pointer(pointer, key)
    match key {
      "fixed" =>
        distribution = self.read_milliseconds(field, value).map(ms => Fixed(ms))
      "uniform" => distribution = self.read_uniform(field, value)
      "lognormal" => distribution = self.read_lognormal(field, value)
      _ => other(key, field, value)
    }
  }
  let given = ["fixed", "uniform", "lognormal"].filter(key => {
    fields.contains(key)
  })
  match given.length() {
    0 =>
      self.error(
        pointer, "needs one of \"fixed\", \"uniform\" and \"lognormal\"",
      )
    1 => ()
    _ => {
      let given = given.map(key => "\"\{key}\"").join(" and ")
      self.error(
        pointer,
        "has \{given}; give exactly one of \"fixed\", \"uniform\" and \"lognormal\"",
      )
    }
  }
  distribution
}

///|
/// Reads a uniform distribution: `min` and `max`, where `min` does not
/// exceed `max`.
fn File::read_uniform(
  self : File,
  pointer : String,
  json : Json,
) -> Distribution? {
  guard json is Object(uniform) else {
    self.error(pointer, "must be an object")
    return None
  }
  let mut min = None
  let mut max = None
  for key, value in uniform {
    let field = child_pointer(pointer, key)
    match key {
      "min" => min = self.read_milliseconds(field, value)
      "max" => max = self.read_milliseconds(field, value)
      _ => self.unknown_field(field)
    }
  }
  self.require(uniform, pointer, "min")
  self.require(uniform, pointer, "max")
  guard min is Some(min) && max is Some(max) else { return None }
  if min > max {
    self.error(pointer, "\"min\" (\{min}) must not exceed \"max\" (\{max})")
    return None
  }
  Some(Uniform(min~, max~))
}

///|
/// Reads a log-normal distribution: its `median` and its `sigma`.
fn File::read_lognormal(
  self : File,
  pointer : String,
  json : Json,
) -> Distribution? {
  guard json is Object(lognormal) else {
    self.error(pointer, "must be an object")
    return None
  }
  let mut median = None
  let mut sigma = None
  for key, value in lognormal {
    let field = child_pointer(pointer, key)
    match key {
      "median" => median = self.read_milliseconds(field, value)
      "sigma" =>
        match value {
          Number(n, ..) if n >= 0.0 => sigma = Some(n)
          _ => self.error(field, "must be a number of 0 or more")
        }
      _ => self.unknown_field(field)
    }
  }
  self.require(lognormal, pointer, "median")
  self.require(lognormal, pointer, "sigma")
  guard median is Some(median) && sigma is Some(sigma) else { return None }
  Some(Lognormal(median~, sigma~))
}

///|
/// Reads a connection Fault: its kind and a probability.
fn File::read_connection_fault(
  self : File,
  pointer : String,
  json : Json,
) -> ConnectionFault? {
  guard json is Object(connection) else {
    self.error(pointer, "must be an object")
    return None
  }
  let mut kind = None
  let mut probability = 1.0
  for key, value in connection {
    let field = child_pointer(pointer, key)
    match key {
      "kind" =>
        match value {
          String(name) if connection_kind(name) is Some(named) =>
            kind = Some(named)
          _ => {
            let names = connection_kinds.map(kind => kind.name())
            self.error(field, "must be \{quoted_list(names, "or")}")
          }
        }
      "probability" => probability = self.read_probability(field, value)
      _ => self.unknown_field(field)
    }
  }
  self.require(connection, pointer, "kind")
  kind.map(kind => { kind, probability, })
}

///|
/// Reads a probability: a number from 0 to 1.
fn File::read_probability(self : File, pointer : String, json : Json) -> Double {
  match json {
    Number(n, ..) if n >= 0.0 && n <= 1.0 => n
    _ => {
      self.error(pointer, "must be a number from 0 to 1")
      1.0
    }
  }
}

///|
/// Reads a duration in whole milliseconds: an integer from 0 to
/// `max_milliseconds`.
fn File::read_milliseconds(
  self : File,
  pointer : String,
  json : Json,
) -> Int32? {
  self
  .read_integer(pointer, json, min=0L, max=max_milliseconds.to_int64())
  .map(n => n.to_int())
}

///|
/// Reads a seed: an integer from 0 to `max_seed`.
fn File::read_seed(self : File, pointer : String, json : Json) -> UInt64? {
  self
  .read_integer(pointer, json, min=0L, max=max_seed.reinterpret_as_int64())
  .map(n => n.reinterpret_as_uint64())
}
