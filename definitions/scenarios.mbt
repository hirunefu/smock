// Scenarios: the clause of a Stub and its reader, and the states that the
// Stubs of a Mock name.

///|
/// The file states of a Scenario that a Mock's Stubs name: the Scenario's
/// name, and the states that the Stubs in the Definition files name for it.
/// A Scenario is a named state machine within the Mock, identified by the
/// Mock and its name.
#derive(Debug, Eq)
pub struct ScenarioFileStates {
  /// The Scenario's name, within its Mock.
  name : String
  /// `initial_state` first, then every other state that the `requires` and
  /// `moveTo` of the Mock's Stubs name for the Scenario, in byte-wise
  /// order.
  states : ReadOnlyArray[String]
}

///|
/// The state every Scenario starts in, compared case-sensitively.
pub let initial_state : String = "Started"

///|
/// A Stub's Scenario clause: the state a Scenario of the Stub's Mock must
/// be in for the Stub to match, the state the Stub moves it to when it is
/// chosen, or both. It is not a request condition: it depends on the
/// engine's state, not on the request alone.
#derive(Debug, Eq)
pub struct ScenarioClause {
  /// The Scenario's name.
  name : String
  /// The state the Scenario must be in. Without it, the Stub matches in
  /// every state.
  requires : String?
  /// The state the Scenario moves to when the Stub is chosen.
  move_to : String?
}

///|
/// The Scenarios that `stubs`, the Stubs of one Mock, name, in byte-wise
/// order of their names, each with its states: `initial_state`, then every
/// other state that the Stubs' `requires` and `moveTo` name for it, in
/// byte-wise order.
fn scenarios_of(
  stubs : ReadOnlyArray[Stub],
) -> ReadOnlyArray[ScenarioFileStates] {
  let by_scenario = StatesByScenario::new()
  for stub in stubs {
    if stub.scenario() is Some(clause) {
      by_scenario.add_clause(clause)
    }
  }
  let scenarios = []
  for name, states in by_scenario.sorted() {
    scenarios.push(ScenarioFileStates::{
      name,
      states: ReadOnlyArray::from_array(states),
    })
  }
  ReadOnlyArray::from_array(scenarios)
}

///|
/// Scenario names, each with the states gathered for it, such as the
/// states that the `requires` and `moveTo` of a Mock's Stubs name. Every
/// Scenario has `initial_state`, so it is never gathered, and a Scenario
/// gathered without a state has only that one.
pub struct StatesByScenario {
  /// The states gathered, other than `initial_state`, by Scenario name.
  priv states : Map[String, Set[String]]
}

///|
/// No Scenario gathered yet.
pub fn StatesByScenario::new() -> StatesByScenario {
  { states: Map([]), }
}

///|
/// Gathers the Scenario `name`, and `state` for it unless it is `None` or
/// `initial_state`.
pub fn StatesByScenario::add(
  self : StatesByScenario,
  name : String,
  state : String?,
) -> Unit {
  let states = match self.states.get(name) {
    Some(states) => states
    None => {
      let states = Set([])
      self.states[name] = states
      states
    }
  }
  if state is Some(state) && state != initial_state {
    states.add(state)
  }
}

///|
/// Gathers the Scenario of `clause`, with the states its `requires` and
/// `moveTo` name.
pub fn StatesByScenario::add_clause(
  self : StatesByScenario,
  clause : ScenarioClause,
) -> Unit {
  self.add(clause.name, clause.requires)
  self.add(clause.name, clause.move_to)
}

///|
/// The Scenarios gathered, in byte-wise order of their names, each with its
/// states: `initial_state` first, then the others in byte-wise order.
pub fn StatesByScenario::sorted(
  self : StatesByScenario,
) -> Map[String, Array[String]] {
  let names = self.states.keys().collect()
  names.sort_by(compare_bytes)
  let sorted = Map([])
  for name in names {
    let others = self.states[name].iter().collect()
    others.sort_by(compare_bytes)
    sorted[name] = [initial_state, ..others]
  }
  sorted
}

///|
/// Reads a Scenario clause: the Scenario's `name`, and `requires`,
/// `moveTo` or both, each a non-empty name.
fn File::read_scenario(
  self : File,
  pointer : String,
  json : Json,
) -> ScenarioClause? {
  guard json is Object(clause) else {
    self.error(pointer, "must be an object")
    return None
  }
  let mut name = None
  let mut requires = None
  let mut move_to = None
  for key, value in clause {
    let field = child_pointer(pointer, key)
    match key {
      "name" => name = self.name(field, value)
      "requires" => requires = self.name(field, value)
      "moveTo" => move_to = self.name(field, value)
      _ => self.unknown_field(field)
    }
  }
  self.require(clause, pointer, "name")
  // A clause without either does nothing, which is surely a mistake.
  if !clause.contains("requires") && !clause.contains("moveTo") {
    self.error(pointer, "must give requires, moveTo or both")
  }
  name.map(name => { name, requires, move_to, })
}
