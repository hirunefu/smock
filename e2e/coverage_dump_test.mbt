// Seam 2 tests of the coverage dump (#341): with SMOCK_COVERAGE_DUMP set,
// smock writes its coverage counters to stdout as it exits, after all else
// it writes there, and nothing else in what it does changes. The harness
// relies on it when the tests run with coverage: it gives the variable to
// every smock it starts and takes the counters out of what the tests see.
// The last test checks, with no smock run, where it takes them from.

///|
/// What `lines`, smock's stdout from its coverage counters on, hold: the
/// form core's coverage runtime prints them in (`@coverage.end`), which is
/// `----- BEGIN MOONBIT COVERAGE -----`, a JSON object of one array of
/// counts for each instrumented file (none in a build without coverage),
/// then `----- END MOONBIT COVERAGE -----`. Anything else is shown as it
/// is.
fn counters_shape(lines : ArrayView[String]) -> String {
  let shown = lines.join("\n")
  guard lines.length() >= 3 &&
    lines[0] == "----- BEGIN MOONBIT COVERAGE -----" &&
    lines[lines.length() - 1] == "----- END MOONBIT COVERAGE -----" else {
    return "not the coverage counters:\n\{shown}"
  }
  let object = @json.parse(lines[1:lines.length() - 1].join("\n")) catch {
    _ => return "not a JSON object of counters:\n\{shown}"
  }
  guard object is Object(files) &&
    files
    .values()
    .all(counts => {
      counts is Array(counts) &&
      counts.iter().all(count => count is Number(count, ..) && count >= 0.0)
    }) else {
    return "not a JSON object of counters:\n\{shown}"
  }
  "the coverage counters"
}

///|
async test "with SMOCK_COVERAGE_DUMP set, smock check writes its coverage counters to stdout as it exits, after the same output, with the same exit status and stderr" {
  // #341: "With the variable set, it writes its counters to stdout as it
  // exits; with it unset, its output and behaviour are unchanged, byte for
  // byte." An invalid definition set, so that smock check writes problems
  // to stdout and exits with 1 (docs/commands.md). The first run is as
  // every test sees smock: without the variable, or, when the tests collect
  // coverage, with it and with the counters taken out by the harness.
  with_definitions(
    [
      (
        "10-users.json",
        (
          #|{ "mocks": [{ "name": "users" }, { "name": "users" }] }
        ),
      ),
    ],
    dir => {
      let (status, stdout, stderr) = smock_output(["check", dir])
      let (dumped_status, dumped, dumped_stderr) = smock_output(
        ["check", dir],
        dump=true,
      )
      let lines = dumped.split("\n").map(line => line.to_owned()).collect()
      guard lines.search("----- BEGIN MOONBIT COVERAGE -----") is Some(begin) else {
        fail("no coverage counters on stdout:\n\{dumped}")
      }
      // The output ends with a newline, so the last piece is empty.
      let before = lines[:begin].iter().map(line => "\{line}\n").join("")
      inspect(
        (
          $|exit status \{status}, and \{dumped_status} with the counters
          $|stdout as tests see it is empty: \{stdout == ""}
          $|stdout with the counters, before them, the same: \{before == stdout}
          $|then: \{counters_shape(lines[begin:lines.length() - 1])}
          $|then the end of stdout: \{lines[lines.length() - 1] == ""}
          $|stderr the same: \{dumped_stderr == stderr}
        ),
        content=(
          #|exit status 1, and 1 with the counters
          #|stdout as tests see it is empty: false
          #|stdout with the counters, before them, the same: true
          #|then: the coverage counters
          #|then the end of stdout: true
          #|stderr the same: true
        ),
      )
    },
  )
}

///|
async test "with SMOCK_COVERAGE_DUMP set, smock serve writes its coverage counters to stdout as it exits after SIGTERM, after its last log line in the mockoon log format" {
  // #341, as above. docs/running.md: on SIGTERM, smock drains and exits
  // with 0, and the mockoon format "also writes `Server stopped` for each
  // Mock served, right after `drain ended`": here only the Default Mock,
  // with no definitions directory. The first run is as every test sees
  // smock, as above.
  let env = { "SMOCK_LOG_FORMAT": "mockoon" }
  let stopped = with_smock(["--port", "0"], env~, _ => ())
  let dumped = with_smock(["--port", "0"], env~, dump=true, _ => ())
  guard dumped.stdout.search("----- BEGIN MOONBIT COVERAGE -----")
    is Some(begin) else {
    fail("no coverage counters on stdout:\n\{dumped.stdout.join("\n")}")
  }
  let last = (lines : ArrayView[String]) => {
    match lines {
      [.., line] => message_of(line)
      [] => "none"
    }
  }
  inspect(
    (
      $|exit status \{stopped.status}, and \{dumped.status} with the counters
      $|the last log line as tests see them: \{last(stopped.stdout)}
      $|with the counters, before them, as many log lines: \{begin == stopped.stdout.length()}, the last: \{last(dumped.stdout[:begin])}
      $|then: \{counters_shape(dumped.stdout[begin:])}
    ),
    content=(
      #|exit status 0, and 0 with the counters
      #|the last log line as tests see them: Server stopped
      #|with the counters, before them, as many log lines: true, the last: Server stopped
      #|then: the coverage counters
    ),
  )
}

///|
async test "with SMOCK_COVERAGE_DUMP set, smock import-openapi writes its coverage counters after its summary line, even when the output it names holds a line that reads as their first" {
  // #341, as above: the harness "strips the dump from each process's stdout
  // into a log, and leaves stdout as the test expects it". docs/commands.md:
  // smock import-openapi ends with the summary line `wrote <file>: <n> Stubs
  // from <m> operations, <w> warnings`, here with a file name that holds a
  // newline and then the counters' first line. The counters come after all
  // else smock writes to stdout (CONTRIBUTING, "Build and test"), so the
  // last such line begins them. The first run is as every test sees smock,
  // as above.
  // #482 (the maintainer's decision of 2026-12-02, #275, round 53): the
  // summary line names the file as a problem's line does, with each newline
  // written `\n`, so the name's line that reads as the counters' first stays
  // inside the summary line, and the counters' own first line is the only
  // such line on stdout. So this test no longer tells a harness that takes
  // the last such line from one that takes the first: the test below does,
  // on a made-up stdout (the maintainer's decision of 2026-12-05, #275,
  // round 55).
  with_definitions(
    [
      (
        "petstore.json",
        (
          #|{
          #|  "openapi": "3.1.0",
          #|  "info": { "title": "Petstore", "version": "1.0.0" },
          #|  "paths": {
          #|    "/pets": {
          #|      "get": {
          #|        "operationId": "listPets",
          #|        "responses": { "200": { "description": "A list of pets" } }
          #|      }
          #|    }
          #|  }
          #|}
        ),
      ),
    ],
    dir => {
      let args = [
        "import-openapi",
        "\{dir}/petstore.json",
        "--mock",
        "petstore",
        "--output",
        "\{dir}/a\n----- BEGIN MOONBIT COVERAGE -----\nb.json",
        "--overwrite",
        "on",
      ]
      let (status, stdout, stderr) = smock_output(args)
      let (dumped_status, dumped, dumped_stderr) = smock_output(args, dump=true)
      guard dumped.rev_find("\n----- BEGIN MOONBIT COVERAGE -----\n")
        is Some(at) else {
        fail("no coverage counters on stdout:\n\{dumped}")
      }
      // The output ends with a newline, so the last piece is empty.
      let lines = dumped[at + 1:]
        .split("\n")
        .map(line => line.to_owned())
        .collect()
      inspect(
        (
          $|exit status \{status}, and \{dumped_status} with the counters
          $|stdout as tests see it:
          $|\{stdout.replace_all(old=dir, new="<dir>")}stdout with the counters, before the last line that begins them, the same: \{dumped[:at + 1].to_owned() == stdout}
          $|then: \{counters_shape(lines[:lines.length() - 1])}
          $|then the end of stdout: \{lines[lines.length() - 1] == ""}
          $|stderr the same: \{dumped_stderr == stderr}
        ),
        content=(
          #|exit status 0, and 0 with the counters
          #|stdout as tests see it:
          #|wrote <dir>/a\n----- BEGIN MOONBIT COVERAGE -----\nb.json: 1 Stubs from 1 operations, 0 warnings
          #|stdout with the counters, before the last line that begins them, the same: true
          #|then: the coverage counters
          #|then the end of stdout: true
          #|stderr the same: true
        ),
      )
    },
  )
}

///|
test "the harness takes smock's coverage counters from the last line that reads as their first, and an earlier such line stays in the rest of stdout" {
  // #482 (the maintainer's decision of 2026-12-05, #275, round 55): the rule
  // of split_counters' doc comment, on a made-up stdout that holds the
  // counters' first line twice. It splits stdout "into what it wrote
  // besides its coverage counters, and the counters, from their first line
  // to their last", and "The counters come after all else smock writes
  // there, so they begin at the last line that reads as their first". So the
  // counters run from the second such line to their own last line, and the
  // rest is all else, in order: the first such line with the lines after
  // it, and the line after the counters. keep_counters, which smock_output
  // gives the counters to, takes "the lines of one smock's coverage
  // counters from the first to the last, each with its newline". The lines
  // after the first such line read as counters of their own, counts and a
  // last line, in the form core's coverage runtime prints them
  // (`@coverage.end`): so the counters' last line is the one after their
  // first line, not the first such line in stdout.
  let stdout =
    #|a line of smock's own
    #|----- BEGIN MOONBIT COVERAGE -----
    #|{ "smock/smock/first": [2]
    #|}
    #|----- END MOONBIT COVERAGE -----
    #|----- BEGIN MOONBIT COVERAGE -----
    #|{ "smock/smock/last": [1, 0]
    #|}
    #|----- END MOONBIT COVERAGE -----
    #|a line after them
    #|
  let (rest, counters) = split_counters(stdout)
  inspect(
    (
      $|what smock wrote besides the counters:
      $|\{rest}the counters:
      $|\{counters.unwrap_or("none\n")}
    ),
    content=(
      #|what smock wrote besides the counters:
      #|a line of smock's own
      #|----- BEGIN MOONBIT COVERAGE -----
      #|{ "smock/smock/first": [2]
      #|}
      #|----- END MOONBIT COVERAGE -----
      #|a line after them
      #|the counters:
      #|----- BEGIN MOONBIT COVERAGE -----
      #|{ "smock/smock/last": [1, 0]
      #|}
      #|----- END MOONBIT COVERAGE -----
      #|
    ),
  )
}
