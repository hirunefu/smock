// Tests of the two variables that the harness reads for the runs of the
// mutants of server and cmd/smock through e2e (CONTRIBUTING.md, "Build and
// test", and #344). They run no smock.

///|
test "the harness gives SMOCK_MUTANT to the smock it starts, beside its environment and the coverage variable, when it is set and not empty" {
  // CONTRIBUTING.md: "With SMOCK_MUTANT set and not empty, it gives the
  // variable to every smock it starts". #344: the harness "passes the
  // mutant variable to every smock process it starts, as it passes the
  // coverage variable". Both functions that start smock take its
  // environment from smock_variables.
  let env = { "SMOCK_PORT": "0" }
  let mutant_with = (mutant : String?) => {
    smock_variables(env, dump=false, mutant~)
    .get("SMOCK_MUTANT")
    .unwrap_or("not given")
  }
  let both = smock_variables(env, dump=true, mutant=Some("17"))
  inspect(
    (
      $|set to 17: \{mutant_with(Some("17"))}
      $|set to any: \{mutant_with(Some("any"))}
      $|empty: \{mutant_with(Some(""))}
      $|unset: \{mutant_with(None)}
      $|with the counters: \{both["SMOCK_MUTANT"]}, \{both["SMOCK_COVERAGE_DUMP"]}
      $|with smock's own: \{both["SMOCK_PORT"]}, of \{both.length()} variables
      $|the environment it was given still has \{env.length()} variable
    ),
    content=(
      #|set to 17: 17
      #|set to any: any
      #|empty: not given
      #|unset: not given
      #|with the counters: 17, 1
      #|with smock's own: 0, of 3 variables
      #|the environment it was given still has 1 variable
    ),
  )
}

///|
test "a test waits 20,000 ms for smock, or as many as SMOCK_E2E_PATIENCE_MS says when it is set and not empty" {
  // CONTRIBUTING.md: "SMOCK_E2E_PATIENCE_MS is how many milliseconds a test
  // waits for what smock has to do [...]: 20,000 when the variable is unset
  // or empty."
  inspect(
    "unset \{patience(None)}, empty \{patience(Some(""))}, 8000 \{patience(Some("8000"))}",
    content="unset 20000, empty 20000, 8000 8000",
  )
}
