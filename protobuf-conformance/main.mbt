// The testee of protobuf's conformance suite (README.md): protobuf's
// conformance_test_runner starts it with the path of the Descriptor set of
// the suite's messages, then writes requests to its stdin and reads its
// responses from its stdout, each a message in protobuf's binary encoding
// after its length, 4 octets in little-endian order. It answers until its
// stdin ends.

///|
/// Ends the process with `code`, through `moonbitlang/x`'s supported exit,
/// as cmd/smock does.
fn exit(code : Int32) -> Unit {
  @sys.exit(code)
}

///|
async fn main {
  exit(run(@env.args(), @stdio.stdin, @stdio.stdout))
}

///|
/// Runs the testee with `args`, the program's name and its arguments:
/// reads the Descriptor set that the one argument names, then answers the
/// requests of `input` on `output`, one turn of the loop each, until
/// `input` ends. Returns the status to exit with: 2 after the usage line
/// on stderr, given no argument or more than one, and 1 after the line
/// that names the set and the reason on stderr, when the set cannot be
/// read, each before it reads `input`; 0 once `input` ends where a request
/// would start, before the first or right after a whole one.
async fn run(
  args : Array[String],
  input : &@io.Reader,
  output : &@io.Writer,
) -> Int32 {
  guard args.length() == 2 else {
    eprintln("usage: protobuf-conformance <Descriptor set>")
    return 2
  }
  let set = @protobuf.read_descriptor_set(@fs.read_file(args[1]).binary()[:]) catch {
    error => {
      eprintln("protobuf-conformance: \{args[1]}: \{error}")
      return 1
    }
  }
  while step(set, input, output) {
    // Each turn has answered one request.
  }
  0
}

///|
/// Reads the next request from `input` and writes its answer to `output`,
/// with the types of `set`: one turn of the testee's loop. Returns whether
/// it read a request: `false`, with nothing written, once `input` ends.
async fn step(
  set : @protobuf.DescriptorSet,
  input : &@io.Reader,
  output : &@io.Writer,
) -> Bool {
  guard read_frame(input) is Some(request) else { return false }
  write_frame(output, answer(set, request[:]))
  true
}

///|
/// The next request from `input`, without its length, or `None` once
/// `input` ends.
async fn read_frame(input : &@io.Reader) -> Bytes? {
  let length = input.read_exactly(4) catch {
    @io.ReaderClosed => return None
    error => raise error
  }
  let length = length[0].to_int() |
    (length[1].to_int() << 8) |
    (length[2].to_int() << 16) |
    (length[3].to_int() << 24)
  Some(input.read_exactly(length))
}

///|
/// Writes `response` to `output`, after its length.
async fn write_frame(output : &@io.Writer, response : Bytes) -> Unit {
  let length = response.length()
  let framed = FixedArray::make(4 + length, b'\x00')
  for i in 0..<4 {
    framed[i] = (length >> (8 * i)).to_byte()
  }
  framed.blit_from_bytes(4, response, 0, length)
  output.write(framed.unsafe_reinterpret_as_bytes())
}
