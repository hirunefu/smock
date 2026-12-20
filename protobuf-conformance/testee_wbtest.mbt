///|
/// The Descriptor set of protobuf's conformance messages, which the fixture
/// script builds.
let set_path = "fixtures/protobuf/conformance/conformance.binpb"

///|
/// Checks the testee's answer to the request of
/// `fixtures/protobuf/conformance/<name>.txtpb`, as protoc encodes it,
/// against the response of `<name>-response.txtpb`, as protoc encodes it.
async fn check(name : String) -> Unit {
  let dir = "fixtures/protobuf/conformance"
  let set = @protobuf.read_descriptor_set(@fs.read_file(set_path).binary()[:])
  let request = @fs.read_file("\{dir}/\{name}.binpb").binary()
  let expected = @fs.read_file("\{dir}/\{name}-response.binpb").binary()
  let got = answer(set, request[:])
  if got != expected {
    fail(
      "\{name}: the answer is \{@hex.encode(got[:])}, not \{@hex.encode(expected[:])}",
    )
  }
}

///|
/// The member of the oneof `result` that `response`, a ConformanceResponse
/// in protobuf's binary encoding, holds: its field number, as
/// conformance.proto numbers the members, and its value. Fails unless the
/// response holds that one field.
fn result_member(response : Bytes) -> (Int32, Bytes) raise {
  let reader = @protobuf.Reader(response[:])
  let field = reader.tag()
  reader.expect(Len)
  let value = reader.length_delimited().to_owned()
  if !reader.at_end() {
    fail("the response holds more than one field")
  }
  (field, value)
}

///|
/// Checks which member of the oneof `result` the testee answers the request
/// of `fixtures/protobuf/conformance/<name>.txtpb` with, as protoc encodes
/// it: the member of `<name>-response.txtpb`, as protoc encodes it. Unlike
/// `check`, it compares the member alone, for the cases whose member
/// conformance.proto names and whose text no document states.
async fn check_member(name : String) -> Unit {
  let dir = "fixtures/protobuf/conformance"
  let set = @protobuf.read_descriptor_set(@fs.read_file(set_path).binary()[:])
  let request = @fs.read_file("\{dir}/\{name}.binpb").binary()
  let expected = @fs.read_file("\{dir}/\{name}-response.binpb").binary()
  let (got, _) = result_member(answer(set, request[:]))
  let (wanted, _) = result_member(expected)
  if got != wanted {
    fail("\{name}: the answer holds the member of field \{got}, not \{wanted}")
  }
}

///|
async test "a binary message asked for as JSON is answered in canonical ProtoJSON" {
  check("binary-to-json")
}

///|
async test "a JSON message asked for in the binary encoding is encoded as protoc encodes it" {
  check("json-to-binary")
}

///|
async test "a JSON message asked for as JSON is answered in canonical ProtoJSON" {
  check("json-to-json")
}

///|
async test "JSON asked for as JSON is answered at the bound on its length, and is a serialize error one octet under it" {
  // answer's doc comment: "The JSON it prints for the message is at most
  // `limit` octets". decode_json's doc comment, which
  // decode_canonical_json's extends ("and so are the errors it raises,
  // `TooLarge` past `limit` included"): "The text that is returned never
  // takes more than `limit` octets", and it "Raises `TooLarge` when the
  // JSON ... passes `limit`". respond's doc comment: "JSON to JSON: JSON
  // to binary, then binary to JSON, whose error is a serialize error";
  // README.md, "What is here": "a serialize error when it writes the
  // answer after that"; conformance.proto: serialize_error, field 6, is
  // set "If the input was successfully parsed but errors occurred when
  // serializing it to the requested output format". The answer's JSON is
  // the json_payload of json-to-json-response.txtpb, as protoc encodes it.
  let dir = "fixtures/protobuf/conformance"
  let set = @protobuf.read_descriptor_set(@fs.read_file(set_path).binary()[:])
  let request = @fs.read_file("\{dir}/json-to-json.binpb").binary()
  let expected = @fs.read_file("\{dir}/json-to-json-response.binpb").binary()
  let (field, json) = result_member(expected)
  assert_eq(field, 4)
  let size = json.length()
  let got = answer(set, request[:], limit=size)
  if got != expected {
    fail(
      "at a bound of \{size} octets, the answer is \{@hex.encode(got[:])}, not \{@hex.encode(expected[:])}",
    )
  }
  let (field, _) = result_member(answer(set, request[:], limit=size - 1))
  assert_eq(field, 6)
}

///|
async test "a binary message asked for in the binary encoding is encoded again as protoc encodes it" {
  check("binary-to-binary")
}

///|
async test "a message in protobuf's text format is skipped, and so is one asked for in it" {
  check("text-format")
  check("text-format-output")
}

///|
async test "a message of a type of an editions file is skipped" {
  check("editions")
}

///|
async test "bytes that are not protobuf give smock/protobuf's error as a parse error" {
  check("not-protobuf")
}

///|
async test "a type that the Descriptor set lacks gives a runtime error" {
  check("unknown-type")
}

///|
async test "a message in JSPB is skipped, and so is one asked for in it" {
  // conformance.proto: jspb_payload is "Only used inside Google. Opensource
  // testees just skip it", and so is the WireFormat JSPB. README.md: a
  // request that "gives or asks for JSPB ... is skipped".
  check_member("jspb-payload")
  check_member("jspb-output")
}

///|
async test "a request that asks for no output format gives a runtime error" {
  // conformance.proto: the testee serializes the message "in the requested
  // format", and this request leaves requested_output_format at
  // UNSPECIFIED; runtime_error "should be set if some other error
  // occurred". protobuf's own Python testee, conformance_python.py at
  // release 36.2, answers it with runtime_error too.
  // README.md, "What is here": "Apart from the requests skipped above,
  // ... a request whose output format is none of the four (binary, JSON,
  // JSPB, text) are answered with `runtime_error`", the sentence that the
  // maintainer chose on 2026-12-20 (the sixty-fifth round of #275's
  // answers, point 4, #347).
  check_member("no-output-format")
}

///|
async test "a request without a message gives a runtime error" {
  // conformance.proto: the testee parses "the protobuf or JSON payload in
  // \"payload\"", and this request sets no member of that oneof;
  // runtime_error "should be set if some other error occurred". protobuf's
  // own Python testee, conformance_python.py at release 36.2, answers it
  // with runtime_error too.
  // README.md, "What is here": "Apart from the requests skipped above,
  // ... a request without a message, ... are answered with
  // `runtime_error`", the sentence that the maintainer chose on 2026-12-20
  // (the sixty-fifth round of #275's answers, point 4, #347).
  check_member("no-payload")
}

///|
async test "JSON that does not parse, or that names no field of the type, gives a parse error" {
  // conformance.proto: parse_error "should be set to indicate parsing
  // failed", and a JSON_TEST, unlike a JSON_IGNORE_UNKNOWN_PARSING_TEST,
  // does not ignore unknown fields. ProtoJSON (protobuf.dev, "ProtoJSON
  // Format", "JSON Options"): "The Protobuf JSON parser should reject
  // unknown fields by default".
  check_member("json-not-json")
  check_member("json-unknown-field")
}

///|
async test "bytes that are not a ConformanceRequest give a runtime error" {
  // conformance.proto: the testee first parses the request, "which should
  // always succeed", then the payload, which "may fail" and then gives
  // parse_error; runtime_error, field 2 of the oneof result, "should be set
  // if some other error occurred". 08 is the tag of field 1 with the varint
  // wire type, which protobuf_payload, a bytes field, does not have.
  // README.md, "What is here": "Apart from the requests skipped above,
  // bytes that the testee cannot read as a `ConformanceRequest`, ... are
  // answered with `runtime_error`", the sentence that the maintainer chose
  // on 2026-12-20 (the sixty-fifth round of #275's answers, point 4,
  // #347).
  let set = @protobuf.read_descriptor_set(@fs.read_file(set_path).binary()[:])
  let (field, _) = result_member(answer(set, b"\x08"[:]))
  assert_eq(field, 2)
}

///|
test "a serialize error is the member serialize_error of the response" {
  // conformance.proto: `string serialize_error = 6;` in the oneof result.
  assert_eq(result_member(SerializeError("smock").to_bytes()), (6, b"smock"))
}
