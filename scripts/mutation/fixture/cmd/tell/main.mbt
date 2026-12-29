// The program of the schema's fixture (clock/clock.mbt says what for). Each
// command's exit status shows what a function of clock gives, as smock's
// output and exit status show what server does.

///|
/// What the command of a name does with its number, which gives the exit
/// status.
fn command(name : String) -> (Int32) -> Int32 {
  // BODY: no default, since it returns a function.
  match name {
    "valid" => n => if @clock.is_hour(n) { 0 } else { 1 }
    "morning" =>
      n => {
        let hour = @clock.Hour::after_midnight(n)
        if @clock.Halved::is_morning(hour) {
          0
        } else {
          1
        }
      }
    "say" =>
      n => {
        println(@clock.Hour::after_midnight(n).words())
        0
      }
    "turns" => @clock.count_down
    _ => _ => usage()
  }
}

///|
/// Runs a command on its number, and gives the exit status.
fn run(name : String, number : Int32) -> Int32 {
  // BODY `{ 0 }`: killed, by `tell valid 24`, whose status is 1.
  command(name)(number)
}

///|
/// Says how to call the program, and gives the status of a wrong call.
fn usage() -> Int32 {
  // BODY `{ 0 }`: killed, by a command that `tell` does not have.
  println("usage: tell valid|morning|say|turns <number>")
  2
}

///|
fn main {
  // `tell help` calls no function that has a mutant, as `smock --help` does
  // not.
  match @env.args()[1:] {
    ["help"] => println("tell tells the hour.")
    [name, number] => {
      let n = @string.parse_int(number) catch { _ => @env.exit(usage()) }
      @env.exit(run(name, n))
    }
    _ => @env.exit(usage())
  }
}
