// Delays and deadlines of gRPC calls. A gRPC Stub's delay waits before the
// reply's HEADERS, in the stream's task, as spec E's delays wait on HTTP/2
// (`H2Connection::wait`), and a call the client cancels during it ends
// there, its Journal entry as planned. A call's deadline comes from its
// `grpc-timeout` and counts from the arrival of its HEADERS
// (`check_head`); a call without one has none, nor has one whose timeout
// no delay can outlast. A delay that would end after the deadline ends at
// the deadline instead, with Trailers-Only DEADLINE_EXCEEDED `deadline
// exceeded`, which the Journal entry records, and so does a client reset
// that arrives while such a delay runs, in the last 100 ms before the
// deadline, as clients that keep deadlines reset the stream at theirs. The
// deadline is watched only while a delay runs: once the reply's HEADERS
// are out, the reply finishes as planned. The stream's task sleeps until
// the earlier of the delay's end and the deadline, so a deadline adds no
// task and no timer. Since clients that keep deadlines reset each call that
// times out, spec E's defences count neither such a reset nor the first
// reset of a call smock ended at its deadline (http2_defences.mbt).

///|
/// The fixed `grpc-message` of the DEADLINE_EXCEEDED that ends a call
/// whose delay outlasts its deadline.
let deadline_message : String = "deadline exceeded"

///|
/// How long before a gRPC call's deadline a client reset counts as the
/// client's own deadline, while the call's delay runs past it: 100 ms.
/// Clients that keep deadlines, such as grpc-go, grpc-java and grpcurl's
/// `-max-time`, reset the stream with CANCEL at their own deadline, and
/// `grpc-timeout` carries the time left when the client built the HEADERS,
/// so smock's deadline trails the client's by about one transit.
let deadline_tolerance_ms : Int64 = 100

///|
/// A gRPC call whose delay runs past its deadline, while it runs.
priv struct PastDeadline {
  /// When its deadline passes, in `@async.now()` milliseconds.
  deadline : Int64
  /// Its Journal entry, still to commit.
  entry : @engine.JournalEntry?
}

///|
/// The delay of `stream`, a gRPC call that the engine decided `outcome` for,
/// would end after the call's deadline, `deadline`. Returns the outcome
/// without the plan's connection Fault: it would come after the delay, so it
/// never comes, whatever ends the call, and the call's Journal entry has the
/// plan's HTTP status. Scenario moves, Variables and data writes stand, as
/// after any delay. While the delay runs, the call is among those
/// `past_deadline` holds, so that a client reset near the deadline ends it as
/// DEADLINE_EXCEEDED (`reset_near_deadline`); any other reset leaves its
/// entry as planned.
fn H2Connection::will_pass_deadline(
  self : H2Connection,
  stream : Int32,
  deadline : Int64,
  outcome : @engine.Outcome,
) -> @engine.Outcome {
  let outcome = outcome.without_fault()
  self.past_deadline[stream] = { deadline, entry: outcome.journal, }
  outcome
}

///|
/// How long a task that waits for `deadline` sleeps, in milliseconds. A
/// deadline that has already passed, as a timeout of 0 gives, ends the call
/// at once: 0, so that the task always waits once.
fn time_left(deadline : Int64) -> Int32 {
  let left = deadline - @async.now()
  if left > 0L {
    left.to_int()
  } else {
    0
  }
}

///|
/// Ends `stream`, a gRPC call that the engine decided `outcome` for, at its
/// deadline, with Trailers-Only DEADLINE_EXCEEDED `deadline exceeded`, which
/// the call's Journal entry records before it is committed.
///
/// Keeps the stream's ID until the client's reset of it arrives
/// (`deadline_reset`), since a client that keeps deadlines resets the
/// stream at its own, about when smock's passes. A client that read the
/// answer first sends none, so at most `--http2-max-concurrent-streams` IDs
/// are kept, the oldest dropped first.
fn H2Connection::end_at_deadline(
  self : H2Connection,
  stream : Int32,
  outcome : @engine.Outcome,
) -> Unit {
  self.past_deadline.remove(stream)
  self.answer_own(
    stream,
    outcome,
    DeadlineExceeded,
    deadline_message,
    date=self.ports.dates.at(@async.now()),
  )
  let ended = self.deadline_ended
  if ended.length() >= self.max_concurrent_streams {
    let _ = ended.remove(0)
  }
  ended.push(stream)
}

///|
/// The client has reset `stream`, whose response may wait in a task, and
/// returns whether the reset ends a gRPC call as DEADLINE_EXCEEDED: a call
/// whose delay runs past its deadline, reset at or after that deadline
/// less `deadline_tolerance_ms`. The call's Journal entry then records
/// DEADLINE_EXCEEDED, as if smock had ended the call at its deadline,
/// before the task commits it (`stop_waiting`). So the entry does not
/// depend on which comes first, the client's reset or smock's deadline.
/// Any other reset leaves the entry as planned. A connection without such
/// a call pays one test.
fn H2Connection::reset_near_deadline(
  self : H2Connection,
  stream : Int32,
) -> Bool {
  if self.past_deadline.is_empty() {
    return false
  }
  guard self.past_deadline.get(stream) is Some({ deadline, entry, }) &&
    self.read_at >= deadline - deadline_tolerance_ms else {
    return false
  }
  if entry is Some(entry) {
    entry.set_grpc_status(DeadlineExceeded)
  }
  true
}

///|
/// Whether a client reset of `stream`, a stream already closed, is the
/// first to land on a gRPC call that smock ended at its deadline with
/// DEADLINE_EXCEEDED, and so does not count among the frames that do no
/// work. The stream's ID is then no longer kept, so that a second reset of
/// it counts. A connection that ended no call at its deadline pays one
/// test.
fn H2Connection::deadline_reset(self : H2Connection, stream : Int32) -> Bool {
  let ended = self.deadline_ended
  // The newest first: a client resets a call at its deadline, about when
  // smock ends it.
  for i = ended.length() - 1; i >= 0; i = i - 1 {
    if ended[i] == stream {
      let _ = ended.remove(i)
      return true
    }
  }
  false
}
