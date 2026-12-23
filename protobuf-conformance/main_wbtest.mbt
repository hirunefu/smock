// Tests of the testee's frames, of one turn of its loop, and of `run`, its
// start-up, with the status it returns, all with streams in memory in place
// of its stdin and stdout.
//
// The protocol on the pipe is protobuf's. conformance.proto says that
// "Information about how to do this is in conformance_test_runner.cc", and
// that file's comment, at protobuf's release 36.2, which
// scripts/build-conformance-runner.sh builds the runner from, states it:
//
//   1. tester sends 4-byte length N (little endian)
//   2. tester sends N bytes representing a ConformanceRequest proto
//   3. testee sends 4-byte length M (little endian)
//   4. testee sends M bytes representing a ConformanceResponse proto
//
// The testee answers "until its stdin ends" (README.md, "What is here").

///|
/// A stream in memory that holds `data` and ends after it. Each read gives
/// at most `most` octets, as a pipe may give a frame in pieces.
priv struct Source {
  data : Bytes
  most : Int32
  mut at : Int32
  /// A pipe that nothing writes to, whose buffer the reader's methods use,
  /// as server's TlsStream does.
  buffer : @io.PipeRead
}

///|
/// A stream that holds `data` and gives at most `most` octets a read.
fn Source::new(data : Bytes, most~ : Int32 = 4096) -> Source {
  let (buffer, _) = @io.pipe()
  { data, most, at: 0, buffer, }
}

///|
/// The buffer of the reader's methods.
impl @io.Reader for Source with fn _get_internal_buffer(self) {
  @io.Reader::_get_internal_buffer(self.buffer)
}

///|
/// The next octets of `data`, at most `max_len` and `most` of them, or none
/// at its end.
impl @io.Reader for Source with fn _direct_read(self, buf, offset~, max_len~) {
  let left = self.data.length() - self.at
  let n = if max_len < left { max_len } else { left }
  let n = if self.most < n { self.most } else { n }
  buf.blit_from_bytes(offset, self.data, self.at, n)
  self.at += n
  n
}

///|
/// The failure of a read from `Broken`.
priv suberror ReadFailed

///|
/// A stream whose every read fails, as a read of a pipe can fail.
priv struct Broken {
  /// A pipe that nothing writes to, whose buffer the reader's methods use.
  buffer : @io.PipeRead
}

///|
/// The buffer of the reader's methods.
impl @io.Reader for Broken with fn _get_internal_buffer(self) {
  @io.Reader::_get_internal_buffer(self.buffer)
}

///|
/// Fails.
impl @io.Reader for Broken with fn _direct_read(_, _, offset~, max_len~) {
  ignore(offset)
  ignore(max_len)
  raise ReadFailed
}

///|
/// A stream in memory that keeps every octet written to it.
priv struct Sink {
  written : Array[Byte]
}

///|
/// Keeps the octets, all of them.
impl @io.Writer for Sink with fn write_once(self, data, offset~, len~) {
  for i in offset..<(offset + len) {
    self.written.push(data[i])
  }
  len
}

///|
/// What was written to the sink.
fn Sink::bytes(self : Sink) -> Bytes {
  Bytes::from_array(self.written[:])
}

///|
/// `message` after its length, 4 octets in little-endian order, as steps 1
/// and 3 of the protocol send it.
fn frame(message : Bytes) -> Bytes {
  let length = message.length()
  let framed : Array[Byte] = [
    (length & 0xff).to_byte(),
    ((length >> 8) & 0xff).to_byte(),
    ((length >> 16) & 0xff).to_byte(),
    ((length >> 24) & 0xff).to_byte(),
  ]
  framed.append(message.to_array())
  Bytes::from_array(framed[:])
}

///|
/// A message of 66,051 octets, whose length is 03 02 01 00 in
/// little-endian order: its first three octets differ, and none is 0.
let long_message : Bytes = Bytes::makei(66051, i => (i % 251).to_byte())

///|
async test "a request is read as its length, 4 octets in little-endian order, then that many octets, until the input ends" {
  // Steps 1 and 2 of the protocol, for two frames, then the input's end.
  let input = Source::new(b"\x03\x02\x01\x00" + long_message + frame(b"smock"))
  guard read_frame(input) is Some(first) else {
    fail("the first frame is not read")
  }
  if first != long_message {
    fail("the first frame is read as \{first.length()} octets, not 66051")
  }
  assert_eq(read_frame(input), Some(b"smock"))
  // "until its stdin ends": no frame is left.
  assert_eq(read_frame(input), None)
}

///|
async test "a response is written as its length, 4 octets in little-endian order, then the response" {
  // Steps 3 and 4 of the protocol.
  let output = Sink::{ written: [], }
  write_frame(output, long_message)
  let written = output.bytes()
  assert_eq(written[:4].to_owned(), b"\x03\x02\x01\x00")
  if written[4:].to_owned() != long_message {
    fail("the response is written as \{written.length() - 4} octets, not 66051")
  }
  let output = Sink::{ written: [], }
  write_frame(output, b"")
  assert_eq(output.bytes(), b"\x00\x00\x00\x00")
}

///|
async test "each turn of the loop answers one request with its response, in order, until the input ends" {
  // conformance.proto: "For each test, the suite will send a
  // ConformanceRequest message and expect a ConformanceResponse message".
  // The responses are those of fixtures/protobuf/conformance/, as protoc
  // encodes them, which `check` compares the testee's answers with. The
  // input gives one octet a read.
  let dir = "fixtures/protobuf/conformance"
  let set = @protobuf.read_descriptor_set(@fs.read_file(set_path).binary()[:])
  let fixture = (name : String) => {
    @fs.read_file("\{dir}/\{name}.binpb").binary()
  }
  let input = Source::new(
    frame(fixture("binary-to-json")) + frame(fixture("json-to-binary")),
    most=1,
  )
  let output = Sink::{ written: [], }
  assert_eq(step(set, input, output), true)
  let first = frame(fixture("binary-to-json-response"))
  assert_eq(output.bytes(), first)
  assert_eq(step(set, input, output), true)
  let both = first + frame(fixture("json-to-binary-response"))
  assert_eq(output.bytes(), both)
  // "until its stdin ends": the turn after the last request reads none,
  // and writes nothing.
  assert_eq(step(set, input, output), false)
  assert_eq(output.bytes(), both)
}

///|
async test "a read that fails is not the end of the input" {
  // The testee answers "until its stdin ends" (README.md; main.mbt's
  // header). A read that fails is no end of the input, so the turn does
  // not say that the input ended: the failure comes out of it, and no
  // response is written, since no request was read.
  // README.md, "What is here": "A read of its stdin that fails is not the
  // end of stdin: the testee stops with that failure and writes no answer
  // for it.", the sentence that the maintainer chose on 2026-12-20 (the
  // sixty-fifth round of #275's answers, point 4, #347).
  let set = @protobuf.read_descriptor_set(@fs.read_file(set_path).binary()[:])
  let output = Sink::{ written: [], }
  let (buffer, _) = @io.pipe()
  let failed = try {
    step(set, Broken::{ buffer, }, output) |> ignore
    false
  } catch {
    _ => true
  }
  assert_eq(failed, true)
  assert_eq(output.bytes(), b"")
}

///|
async test "the testee given no argument, or more than one, exits with 2 and answers nothing" {
  // #275's sixty-fourth round (2026-12-17, point 10) gave run, the
  // testee's start-up, the statuses that main exits with, and run's doc
  // comment states them: it returns "2 after the usage line on stderr,
  // given no argument or more than one, ... before it reads `input`". So
  // the request in the input is not answered, and nothing is written.
  // README.md, "What is here": "Started with no argument, or with more
  // than one, the testee prints its usage to stderr and exits with 2", the
  // sentence that the maintainer chose on 2026-12-20 (the sixty-fifth
  // round of #275's answers, point 3, #347).
  let request = @fs.read_file(
    "fixtures/protobuf/conformance/binary-to-json.binpb",
  ).binary()
  let output = Sink::{ written: [], }
  let status = run(
    ["protobuf-conformance"],
    Source::new(frame(request)),
    output,
  )
  assert_eq(status, 2)
  assert_eq(output.bytes(), b"")
  let output = Sink::{ written: [], }
  let status = run(
    ["protobuf-conformance", set_path, set_path],
    Source::new(frame(request)),
    output,
  )
  assert_eq(status, 2)
  assert_eq(output.bytes(), b"")
}

///|
async test "the testee given a Descriptor set that it cannot read exits with 1 and answers nothing" {
  // #275's sixty-fourth round (2026-12-17, point 10); run's doc comment:
  // it returns "1 after the line that names the set and the reason on
  // stderr, when the set cannot be read, ... before it reads `input`".
  // The set's path names no file, in a temporary directory of the test's
  // own.
  // README.md, "What is here": "given a Descriptor set that it cannot
  // read, it prints the path and the reason to stderr and exits with 1",
  // the sentence that the maintainer chose on 2026-12-20 (the sixty-fifth
  // round of #275's answers, point 3, #347).
  let dir = @fs.tmpdir(prefix="smock-conformance-")
  defer @fs.rmdir(dir, recursive=true)
  let request = @fs.read_file(
    "fixtures/protobuf/conformance/binary-to-json.binpb",
  ).binary()
  let output = Sink::{ written: [], }
  let status = run(
    ["protobuf-conformance", "\{dir}/conformance.binpb"],
    Source::new(frame(request)),
    output,
  )
  assert_eq(status, 1)
  assert_eq(output.bytes(), b"")
}

///|
async test "the testee answers each request of its input in turn, then exits with 0 once the input ends" {
  // The testee answers "until its stdin ends" (README.md, "What is here"),
  // each answer after its length (steps 3 and 4 of the protocol above).
  // #275's sixty-fourth round (2026-12-17, point 10); run's doc comment:
  // it returns "0 once `input` ends where a request would start, before
  // the first or right after a whole one". The responses are those of
  // fixtures/protobuf/conformance/, as protoc encodes them.
  // README.md, "What is here": "once its stdin ends where a request would
  // start, before the first or right after a whole one, it exits with 0",
  // the sentence that the maintainer chose on 2026-12-20 (the sixty-fifth
  // round of #275's answers, point 3, #347).
  let dir = "fixtures/protobuf/conformance"
  let fixture = (name : String) => {
    @fs.read_file("\{dir}/\{name}.binpb").binary()
  }
  let input = Source::new(
    frame(fixture("binary-to-json")) + frame(fixture("json-to-binary")),
  )
  let output = Sink::{ written: [], }
  let status = run(["protobuf-conformance", set_path], input, output)
  assert_eq(status, 0)
  assert_eq(
    output.bytes(),
    frame(fixture("binary-to-json-response")) +
    frame(fixture("json-to-binary-response")),
  )
}
