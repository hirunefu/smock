// The e2e tests of the fixture's program, cmd/tell, for the tests of the
// runs through e2e (scripts/mutation/test_e2e.py): as smock's own, they run
// the binary that `SMOCK_E2E_BINARY` names as a black box, with
// moonbitlang/async, some at once. They read its exit status alone, so each
// function's mutant has the outcome that a comment in it gives
// (clock/clock.mbt, cmd/tell/main.mbt).

///|
/// The exit status of a shell command, whose environment is the tests' own,
/// so what the runner sets there reaches the program.
async fn status(command : String) -> Int32 {
  @process.run("sh", ["-c", command])
}

///|
/// The exit status of `tell` with its arguments. `TELL_UNDER`, when set, is
/// a command that runs it as its last arguments: with `env -u SMOCK_MUTANT`,
/// the program never sees which mutant is on, as with a harness that does
/// not pass the variable on.
async fn tell(arguments : String) -> Int32 {
  status("$TELL_UNDER \"$SMOCK_E2E_BINARY\" \{arguments} >/dev/null 2>&1")
}

///|
async test "the machine lets the test do what TELL_ALSO asks for" {
  // The runner's tests give `TELL_ALSO`, a shell command, to see each run or
  // to make this test fail or skip: the status 77 stands for a machine that
  // lacks what a test needs, which is told as smock's e2e tests tell it. The
  // test is the first one, so it starts in every run, one that the time
  // limit stops too.
  let also = @env.get_env_var("TELL_ALSO").unwrap_or("true")
  match status(also) {
    77 =>
      println(
        "skipped \"what TELL_ALSO asks for\" (e2e/tell_test.mbt): this machine lacks it",
      )
    ended => inspect(ended, content="0")
  }
}

///|
async test "tell says what it is for" {
  // Calls no function that has a mutant.
  inspect(tell("help"), content="0")
}

///|
async test "9 is an hour of the day" {
  inspect(tell("valid 9"), content="0")
}

///|
async test "24 is no hour of the day" {
  inspect(tell("valid 24"), content="1")
}

///|
async test "9 comes before noon" {
  inspect(tell("morning 9"), content="0")
}

///|
async test "an hour is told in words" {
  // Reads no word of them.
  inspect(tell("say 9"), content="0")
}

///|
async test "it takes 3 turns to count down from 3" {
  inspect(tell("turns 3"), content="3")
}

///|
async test "a command that tell does not have is a wrong call" {
  inspect(tell("what 3"), content="2")
}
