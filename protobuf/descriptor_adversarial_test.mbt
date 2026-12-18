// Adversarial Descriptor sets, through the public interface: truncated
// and corrupted sets, wrong wire types and lengths in every part of the
// model, and nesting without end. Each is read or refused, and none
// crashes.

///|
/// How reading `bytes` ends: `read`, `not decoded` or `invalid`.
fn set_outcome(bytes : BytesView) -> String {
  try @protobuf.read_descriptor_set(bytes) catch {
    NotDecoded(_) => "not decoded"
    Invalid(_) => "invalid"
  } noraise {
    _ => "read"
  }
}

///|
/// How many of `outcomes` are each outcome.
fn tally(outcomes : Array[String]) -> String {
  let counts : Map[String, Int32] = Map([])
  for outcome in outcomes {
    counts[outcome] = counts.get(outcome).unwrap_or(0) + 1
  }
  counts.iter().map(entry => "\{entry.0}: \{entry.1}").collect().join(", ")
}

///|
test "every prefix of a protoc-built set is read or refused" {
  let bytes = @hex.decode(shop_set.replace_all(old="\n", new=""))
  let outcomes = []
  for length in 0..<bytes.length() {
    outcomes.push(set_outcome(bytes[:length]))
  }
  outcomes.push(set_outcome(bytes[:]))
  // The empty set, the prefix that ends after common.proto, and the whole
  // set read; the prefix that also holds legacy.proto reads too.
  inspect(tally(outcomes), content="read: 4, not decoded: 1309")
}

///|
test "every octet of a protoc-built set changed to 0x00, 0x7f or 0xff is read or refused" {
  let bytes = @hex.decode(shop_set.replace_all(old="\n", new=""))
  let outcomes = []
  for at in 0..<bytes.length() {
    for octet in [b'\x00', b'\x7f', b'\xff'] {
      let changed = bytes.to_array()
      changed[at] = octet
      outcomes.push(set_outcome(Bytes::from_array(changed)[:]))
    }
  }
  inspect(
    tally(outcomes),
    content=(
      #|not decoded: 2237, invalid: 859, read: 840
    ),
  )
}

///|
test "a field the model keeps, at any depth, with another wire type than descriptor.proto gives it is refused at its tag" {
  // Each case: a file, holding a message, holding what the case writes.
  let message_with = (write : (@protobuf.Writer) -> Unit) => {
    nested(w => {
      message_field(
        w,
        1,
        nested(w => {
          string_field(w, 1, "a.proto")
          message_field(
            w,
            4,
            nested(w => {
              string_field(w, 1, "M")
              write(w)
            }),
          )
        }),
      )
    })
  }
  let cases : Array[(String, (@protobuf.Writer) -> Unit)] = [
    ("a nested message as a varint", w => varint_field(w, 3, 1)),
    ("an enum as a varint", w => varint_field(w, 4, 1)),
    ("an extension range as a varint", w => varint_field(w, 5, 1)),
    ("an extension as a varint", w => varint_field(w, 6, 1)),
    ("a oneof as a varint", w => varint_field(w, 8, 1)),
    (
      "an extension range's start as a string",
      w => message_field(w, 5, nested(w => string_field(w, 1, "1"))),
    ),
    (
      "map_entry as a string",
      w => message_field(w, 7, nested(w => string_field(w, 7, "1"))),
    ),
    (
      "a oneof's name as a varint",
      w => message_field(w, 8, nested(w => varint_field(w, 1, 1))),
    ),
    (
      "a field's extendee as a varint",
      w => message_field(w, 2, nested(w => varint_field(w, 2, 1))),
    ),
    (
      "a field's packed as a string",
      w => {
        message_field(
          w,
          2,
          nested(w => message_field(w, 8, nested(w => string_field(w, 2, "")))),
        )
      },
    ),
    (
      "a field's oneof_index as a string",
      w => message_field(w, 2, nested(w => string_field(w, 9, "0"))),
    ),
    (
      "a field's json_name as a varint",
      w => message_field(w, 2, nested(w => varint_field(w, 10, 1))),
    ),
    (
      "a field's proto3_optional as a string",
      w => message_field(w, 2, nested(w => string_field(w, 17, ""))),
    ),
    (
      "an enum value as a varint",
      w => message_field(w, 4, nested(w => varint_field(w, 2, 1))),
    ),
    (
      "an enum value's number as a string",
      w => {
        message_field(
          w,
          4,
          nested(w => message_field(w, 2, nested(w => string_field(w, 2, "1")))),
        )
      },
    ),
  ]
  let out = []
  for case in cases {
    let (name, write) = case
    out.push("\{name}: \{read(message_with(write))}")
  }
  inspect(
    out.join("\n"),
    content=(
      #|a nested message as a varint: error: octet 16: field 3 has wire type VARINT, not LEN
      #|an enum as a varint: error: octet 16: field 4 has wire type VARINT, not LEN
      #|an extension range as a varint: error: octet 16: field 5 has wire type VARINT, not LEN
      #|an extension as a varint: error: octet 16: field 6 has wire type VARINT, not LEN
      #|a oneof as a varint: error: octet 16: field 8 has wire type VARINT, not LEN
      #|an extension range's start as a string: error: octet 18: field 1 has wire type LEN, not VARINT
      #|map_entry as a string: error: octet 18: field 7 has wire type LEN, not VARINT
      #|a oneof's name as a varint: error: octet 18: field 1 has wire type VARINT, not LEN
      #|a field's extendee as a varint: error: octet 18: field 2 has wire type VARINT, not LEN
      #|a field's packed as a string: error: octet 20: field 2 has wire type LEN, not VARINT
      #|a field's oneof_index as a string: error: octet 18: field 9 has wire type LEN, not VARINT
      #|a field's json_name as a varint: error: octet 18: field 10 has wire type VARINT, not LEN
      #|a field's proto3_optional as a string: error: octet 18: field 17 has wire type LEN, not VARINT
      #|an enum value as a varint: error: octet 18: field 2 has wire type VARINT, not LEN
      #|an enum value's number as a string: error: octet 20: field 2 has wire type LEN, not VARINT
    ),
  )
}

///|
test "a length that runs past the end of the message it is in is refused, however deep" {
  // A set whose file's message's nested message claims 9 octets, of which
  // the message holds 1.
  let set = b"\x0a\x0b\x0a\x01a\x22\x06\x0a\x01M\x1a\x09\x0a"
  inspect(
    read(set),
    content=(
      #|error: octet 11: a length of 9 runs past the end of the input, which has 1 octets left
    ),
  )
}

///|
/// The number of octets that `value` takes as a varint.
fn varint_length(value : Int32) -> Int32 {
  let mut length = 1
  let mut rest = value
  while rest >= 0x80 {
    rest = rest >> 7
    length = length + 1
  }
  length
}

///|
/// A set of one file holding `depth` messages, each named `M` and nested in
/// the one before, written in one pass.
fn nest(depth : Int32) -> Bytes {
  // sizes[k] is the size of a message with k messages nested in it.
  let sizes = [3]
  for k in 1..<depth {
    let inner = sizes[k - 1]
    sizes.push(3 + 1 + varint_length(inner) + inner)
  }
  let top = sizes[depth - 1]
  let file = 3 + 1 + varint_length(top) + top
  let w = @protobuf.Writer()
  w.tag(1, Len)
  w.varint(file.to_uint64())
  string_field(w, 1, "a")
  w.tag(4, Len)
  w.varint(top.to_uint64())
  for k = depth - 1; k >= 0; k = k - 1 {
    string_field(w, 1, "M")
    if k > 0 {
      w.tag(3, Len)
      w.varint(sizes[k - 1].to_uint64())
    }
  }
  w.to_bytes()
}

///|
test "messages nested deeper than 100 are refused, as protobuf's parsers refuse them" {
  inspect(set_outcome(nest(100)[:]), content="read")
  inspect(
    read(nest(101)),
    content=(
      #|error: octet 584: messages nest deeper than 100
    ),
  )
  inspect(set_outcome(nest(100000)[:]), content="not decoded")
}

///|
/// The name of the message of `names_set`, 65,529 letters, built once and
/// with `String::make`, as CONTRIBUTING says of a large input.
let long_message_name : String = String::make(65529, 'M')

///|
/// A set of one file in the package `pkg`, holding one message named
/// `long_message_name` with 255 fields of type int32, numbered 1 to 255 and
/// named `aa` to `po`, the first with `extra` more letters `a`. Counted as
/// docs/grpc.md counts them under "What smock checks", the package takes 3
/// characters and the message's full name 65,533, which make 65,536; the
/// full name of each field, such as `pkg.MMM….aa`, takes 65,536 as well. So
/// its full names take 256 times 65,536 characters, 16 MiB, and `extra`
/// more.
fn names_set(extra : Int32) -> Bytes {
  let letter = (n : Int32) => ('a'.to_int() + n).unsafe_to_char()
  nested(w => {
    message_field(
      w,
      1,
      nested(w => {
        string_field(w, 1, "a.proto")
        string_field(w, 2, "pkg")
        message_field(
          w,
          4,
          nested(w => {
            string_field(w, 1, long_message_name)
            for i in 0..<255 {
              let name = String::from_array([letter(i / 16), letter(i % 16)])
              message_field(
                w,
                2,
                nested(w => {
                  string_field(
                    w,
                    1,
                    if i == 0 {
                      name + String::make(extra, 'a')
                    } else {
                      name
                    },
                  )
                  varint_field(w, 3, (i + 1).to_uint64())
                  varint_field(w, 5, 5)
                }),
              )
            }
          }),
        )
      }),
    )
  })
}

///|
/// A set whose full names take 16 MiB exactly.
let names_of_16_mib : Bytes = names_set(0)

///|
/// A set whose full names take one character more than 16 MiB.
let names_past_16_mib : Bytes = names_set(1)

///|
/// A set of one file in no package, holding one message named by 65530
/// letters `M`, with 255 fields of type int32 numbered 1 to 255 and named
/// `aa` to `po`, the first with `extra` more letters `a`, and a service
/// named by 33146 letters `S` with one method `Get`, which takes and returns
/// the message. Counted as docs/grpc.md counts them under "What smock
/// checks", the message and the service count nothing, having nothing
/// before them; each field counts 65533 characters, 16,710,915 in all; and
/// the method counts its full name, 33150 characters, and its path, 33151.
/// So its full names take 16,777,216 characters, 16 MiB, and `extra` more.
fn method_set(extra : Int32) -> Bytes {
  let letter = (n : Int32) => ('a'.to_int() + n).unsafe_to_char()
  let message_name = String::make(65530, 'M')
  nested(w => {
    message_field(
      w,
      1,
      nested(w => {
        string_field(w, 1, "a.proto")
        message_field(
          w,
          4,
          nested(w => {
            string_field(w, 1, message_name)
            for i in 0..<255 {
              let name = String::from_array([letter(i / 16), letter(i % 16)])
              message_field(
                w,
                2,
                nested(w => {
                  string_field(
                    w,
                    1,
                    if i == 0 {
                      name + String::make(extra, 'a')
                    } else {
                      name
                    },
                  )
                  varint_field(w, 3, (i + 1).to_uint64())
                  varint_field(w, 5, 5)
                }),
              )
            }
          }),
        )
        message_field(
          w,
          6,
          nested(w => {
            string_field(w, 1, String::make(33146, 'S'))
            message_field(
              w,
              2,
              nested(w => {
                string_field(w, 1, "Get")
                string_field(w, 2, "." + message_name)
                string_field(w, 3, "." + message_name)
              }),
            )
          }),
        )
      }),
    )
  })
}

///|
test "a set whose full names would take more than 16 MiB is refused as soon as they do" {
  // docs/grpc.md, "What smock checks": smock refuses a set when "the full
  // names of the set take more than 16 MiB", and "The 16 MiB of full names
  // is 16,777,216 UTF-16 code units". "Each full name made by joining a
  // name to a package, a message or a service with a dot counts", and "A
  // package counts itself". So the set of 16 MiB exactly is read, and the
  // one of a character more is refused with that problem. Only the problem
  // is shown, so that a set read by mistake is not rendered whole.
  inspect(set_outcome(names_of_16_mib[:]), content="read")
  let problem = try @protobuf.read_descriptor_set(names_past_16_mib[:]) catch {
    err => "error: \{err}"
  } noraise {
    _ => "read"
  }
  inspect(
    problem,
    content=(
      #|error: the full names of the set take more than 16 MiB
    ),
  )
  // A message with a name of 65535 letters, in no package, and fields
  // without a name. The message's name has nothing before it, so it "counts
  // nothing"; each field's full name takes 65536 characters, so the 257th
  // field passes 16 MiB.
  let fields = (count : Int32) => {
    nested(w => {
      message_field(
        w,
        1,
        nested(w => {
          string_field(w, 1, "a.proto")
          message_field(
            w,
            4,
            nested(w => {
              string_field(w, 1, String::make(65535, 'M'))
              for _ in 0..<count {
                message_field(w, 2, b"")
              }
            }),
          )
        }),
      )
    })
  }
  // A package of 8192 one-letter names, a.a.a and so on, counts itself and
  // each prefix of it that ends before a dot, which take more than 16 MiB
  // together.
  let package_of = (count : Int32) => {
    let package_name = Array::make(count, "a").join(".")
    nested(w => {
      message_field(
        w,
        1,
        nested(w => {
          string_field(w, 1, "a.proto")
          string_field(w, 2, package_name)
        }),
      )
    })
  }
  // At the bound, the set is read whole, and refused for its 256 fields
  // with one number and one name.
  inspect(set_outcome(fields(256)[:]), content="invalid")
  // One field more passes the bound while the set is read. Its fields
  // still share one number and one name, but the set is refused with the
  // bound's problem alone: "A set whose full names would take more than 16
  // MiB is refused as soon as they do, with that problem alone in place of
  // the problems listed above" (read_descriptor_set's doc comment). The
  // maintainer confirmed it on 2026-12-17 (the sixty-first round of #275's
  // answers, point 7, #331).
  inspect(
    read(fields(257)),
    content=(
      #|error: the full names of the set take more than 16 MiB
    ),
  )
  inspect(
    set_outcome(package_of(4000)[:]),
    content=(
      #|read
    ),
  )
  inspect(
    read(package_of(8192)),
    content=(
      #|error: the full names of the set take more than 16 MiB
    ),
  )
  // At the bound while the set is read, and then octets that do not decode:
  // the 256 fields again, then the tag of a file whose length runs past the
  // end. The full names take 16 MiB, not more, so the set is not refused
  // for them; it is refused as bytes that "are not a FileDescriptorSet in
  // protobuf's binary encoding", NotDecoded's doc comment.
  inspect(set_outcome((fields(256) + b"\x0a\x05")[:]), content="not decoded")
  // One character past the bound while the set is read: the 256 fields
  // again, the last named `a`, so that its full name takes 65537
  // characters. The set decodes, so it is refused for its full names, as
  // above: Invalid, whose doc comment is "The set decodes, but is not
  // self-contained, or not consistent".
  let one_past = nested(w => {
    message_field(
      w,
      1,
      nested(w => {
        string_field(w, 1, "a.proto")
        message_field(
          w,
          4,
          nested(w => {
            string_field(w, 1, String::make(65535, 'M'))
            for _ in 0..<255 {
              message_field(w, 2, b"")
            }
            message_field(w, 2, nested(w => string_field(w, 1, "a")))
          }),
        )
      }),
    )
  })
  // Its 255 fields without a name share one number and one name, and its
  // problem is still the bound's alone, as read_descriptor_set's doc
  // comment says: "with that problem alone in place of the problems
  // listed above" (the sixty-first round of #275's answers, point 7,
  // #331).
  inspect(
    read(one_past),
    content=(
      #|error: the full names of the set take more than 16 MiB
    ),
  )
  // "A package counts itself and each prefix of it that ends before a dot,
  // once for each file that declares it." A package of 4096 one-letter
  // names counts 1, 3, 5 and so on up to 8191 characters, 4096 times 4096
  // in all, which is 16 MiB exactly: the set is read. A second file whose
  // package is `_`, one character, counts 1 more, and the set is refused.
  // The two sets are joined by concatenation, which the encoding guide
  // says parses as the two merged ("Last One Wins"), so that the set holds
  // both files.
  inspect(set_outcome(package_of(4096)[:]), content="read")
  let underscore = nested(w => {
    message_field(
      w,
      1,
      nested(w => {
        string_field(w, 1, "b.proto")
        string_field(w, 2, "_")
      }),
    )
  })
  inspect(
    read(package_of(4096) + underscore),
    content=(
      #|error: the full names of the set take more than 16 MiB
    ),
  )
  // "A method also counts its path: `shop.Orders.Get` counts 15, and
  // `/shop.Orders/Get` 16 more." With a method whose full name and path
  // take 66,301 characters, the set of 16 MiB exactly is read, and the one
  // of a character more is refused. As above, only the problem is shown.
  inspect(set_outcome(method_set(0)[:]), content="read")
  let method_problem = try
    @protobuf.read_descriptor_set(method_set(1)[:])
  catch {
    err => "error: \{err}"
  } noraise {
    _ => "read"
  }
  inspect(
    method_problem,
    content=(
      #|error: the full names of the set take more than 16 MiB
    ),
  )
}
