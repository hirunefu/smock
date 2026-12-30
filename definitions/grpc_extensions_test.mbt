// gRPC Stubs on methods whose types have extensions and groups, at load:
// conditions and replies may give an extension under its `[full.name]`
// key, which must name an extension of the set that extends the type at
// its place; groups are checked as messages. The sets are
// fixtures/protobuf/extensions/shop.proto (extensions_set_test.mbt) and
// edition.proto, which extends shop.Order from an editions file
// (edition_extensions_set_test.mbt), reach.proto, whose extension of
// shop.Order has a type of an editions file (reach_extensions_set_test.mbt),
// and box.proto, whose message has a field of shop.Order, in a set with
// edition.proto (box_extensions_set_test.mbt).

///|
/// Loads `a.yaml`, which declares the Mock `shop`, whose set is shop.proto,
/// the Mock `edition`, whose set is edition.proto's, the Mock `reach`,
/// whose set is reach.proto's, and the Mock `box`, whose set is box.proto's
/// with edition.proto, and then `stubs`, the lines of its `stubs` array.
/// Renders what the loader makes of them: every problem, one per line, as
/// `smock check` prints it; or, for a valid set, each Stub's `json` body
/// condition as matching sees it.
fn shop_conditions(stubs : String) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: shop, grpc: { descriptorSet: shop.binpb } }
    #|  - { name: edition, grpc: { descriptorSet: edition.binpb } }
    #|  - { name: reach, grpc: { descriptorSet: reach.binpb } }
    #|  - { name: box, grpc: { descriptorSet: box.binpb } }
    #|stubs:
    #|
  match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml + stubs))],
      body_files: [
        ("shop.binpb", set_bytes(extensions_set)),
        ("edition.binpb", set_bytes(edition_extensions_set)),
        ("reach.binpb", set_bytes(reach_extensions_set)),
        ("box.binpb", set_bytes(box_extensions_set)),
      ],
    }) {
    Ok(snapshot) => {
      let lines = []
      for mock in snapshot.mocks {
        for stub in mock.stubs {
          let condition = match stub.serves {
            Grpc({ request: { body: Some(Json(condition)), .. }, .. }, ..) =>
              condition.to_json().stringify()
            _ => "no json condition"
          }
          lines.push("\{stub.id}: \{condition}")
        }
      }
      lines.join("\n")
    }
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
}

///|
test "the ticket's example: a condition and a reply may give the extension shop.priority under its [full.name] key" {
  inspect(
    shop_conditions(
      (
        #|  - id: example
        #|    mock: shop
        #|    request: { path: /shop.Orders/Place, body: { json: { "[shop.priority]": 3 } } }
        #|    response: { json: { id: 7, "[shop.priority]": 3 } }
      ),
    ),
    content=(
      #|example: {"[shop.priority]":3}
    ),
  )
}

///|
test "an extension's value is checked and normalised at its place, as a field's is, and groups are messages" {
  inspect(
    shop_conditions(
      (
        #|  - id: every-kind
        #|    mock: shop
        #|    request:
        #|      path: /shop.Orders/Place
        #|      body:
        #|        json:
        #|          "[shop.priority]": 1e1
        #|          "[shop.codes]": { $includes: a }
        #|          "[shop.label]": { text: { pattern: "^frag" } }
        #|          "[shop.Gift.gift]": { wrap: red }
        #|          urgent: true
        #|    response: { json: { "[shop.codes]": [a, b], "[shop.label]": {}, "[shop.Gift.gift]": { wrap: red } } }
        #|  - id: groups
        #|    mock: shop
        #|    request:
        #|      path: /shop.Orders/Plan
        #|      body: { json: { stop: [{ city: Paris, window: { opens: 9 } }], note: { text: { $exists: true } } } }
        #|    response: { json: { stop: [{ city: Lyon, window: {} }], note: { text: x } } }
      ),
    ),
    content=(
      #|every-kind: {"[shop.priority]":10,"[shop.codes]":{"$includes":"a"},"[shop.label]":{"text":{"pattern":"^frag"}},"[shop.Gift.gift]":{"wrap":"red"},"urgent":true}
      #|groups: {"stop":[{"city":"Paris","window":{"opens":9}}],"note":{"text":{"$exists":true}}}
    ),
  )
}

///|
test "conditions on extensions and groups hold for the messages protoc encodes, as smock decodes them" {
  // fixtures/protobuf/extensions/order.binpb, order-full.binpb and
  // itinerary.binpb.
  let messages = [
    printed_message(extensions_set, "shop.Order", "0807a00603"),
    printed_message(
      extensions_set, "shop.Order", "0808120467696674a006feffffffffffffffff01aa060161aa0600b3060a0766726167696c65b406f206050a03726564c00c01",
    ),
    printed_message(
      extensions_set, "shop.Itinerary", "0a04746f7572131a05506172697323280930112414131a044c796f6e143b4208627920747261696e3c",
    ),
  ]
  inspect(
    grpc_verdicts(
      "shop",
      extensions_set,
      (
        #|  - id: example
        #|    mock: shop
        #|    request: { path: /shop.Orders/Place, body: { json: { "[shop.priority]": 3 } } }
        #|    response: {}
        #|  - id: full
        #|    mock: shop
        #|    request:
        #|      path: /shop.Orders/Place
        #|      body:
        #|        json:
        #|          "[shop.codes]": { $includes: "" }
        #|          "[shop.label]": { text: fragile }
        #|          "[shop.Gift.gift]": { wrap: red }
        #|    response: {}
        #|  - id: tour
        #|    mock: shop
        #|    request:
        #|      path: /shop.Orders/Plan
        #|      body: { json: { stop: { $includes: { city: Paris, window: { opens: 9 } } }, note: { text: by train } } }
        #|    response: {}
      ),
      messages,
    ),
    content=(
      #|example: {"[shop.priority]":3} true false false
      #|full: {"[shop.codes]":{"$includes":""},"[shop.label]":{"text":"fragile"},"[shop.Gift.gift]":{"wrap":"red"}} false true false
      #|tour: {"stop":{"$includes":{"city":"Paris","window":{"opens":9}}},"note":{"text":"by train"}} false false true
    ),
  )
}

///|
test "a [full.name] key that names no extension of the set, or one that extends another type, is a problem in a condition and in a reply" {
  inspect(
    shop_conditions(
      (
        #|  - id: unknown
        #|    mock: shop
        #|    request: { path: /shop.Orders/Place, body: { json: { "[shop.urgency]": 1 } } }
        #|    response: { json: { "[shop.urgency]": 1 } }
        #|  - id: another-type
        #|    mock: shop
        #|    request: { path: /shop.Orders/Plan, body: { json: { note: {}, "[shop.priority]": 1 } } }
        #|    response: { json: { "[shop.priority]": 1 } }
        #|  - id: values
        #|    mock: shop
        #|    request: { path: /shop.Orders/Place, body: { json: { "[shop.priority]": "3", "[shop.codes]": [1], "[shop.Gift.gift]": { wrap: 1 } } } }
        #|    response: { json: {} }
        #|  - id: unbracketed
        #|    mock: shop
        #|    request: { path: /shop.Orders/Place, body: { json: { priority: 3 } } }
        #|    response: { json: {} }
        #|  - id: one-character
        #|    mock: shop
        #|    request: { path: /shop.Orders/Place, body: { json: { "[x]": 1 } } }
        #|    response: { json: {} }
        #|  - id: half-bracketed
        #|    mock: shop
        #|    request: { path: /shop.Orders/Place, body: { json: { "[shop.priority": 1, "shop.priority]": 1, "(shop.priority]": 1 } } }
        #|    response: { json: {} }
      ),
    ),
    // An extension's key is its full name in brackets
    // (docs/definition-files/grpc.md, "gRPC Stub conditions"). `[x]` is a
    // key in brackets, with a name of one character that no extension of
    // the set has, so it gets the problem that docs/grpc/messages.md
    // ("Extensions") words for such a key. A key that keeps only one
    // bracket of shop.priority's, or whose opening bracket is another
    // character, is not in brackets: it names no field, and gets the
    // problem that the same documents word for a key that names no field
    // (`usr_id: is not a field of users.Query`). The number 1 for an
    // element of `[shop.codes]` and for `wrap`, both of the type string,
    // gets `must be a string of Unicode text`, then what it is a value of
    // (docs/grpc/messages.md, "Conditions on the message": "A literal for a
    // value of a `string` field, an element of a repeated one or a map's
    // value included, that is not a string gets [...]"). The maintainer
    // confirmed these words as the code has them on 2026-12-11 (#334).
    content=(
      #|a.yaml: /stubs/0/request/body/json/[shop.urgency]: is not an extension of shop.Order: the Descriptor set has no extension shop.urgency
      #|a.yaml: /stubs/0/response/json/[shop.urgency]: is not an extension of shop.Order: the Descriptor set has no extension shop.urgency
      #|a.yaml: /stubs/1/request/body/json/[shop.priority]: is not an extension of shop.Itinerary: shop.priority extends shop.Order
      #|a.yaml: /stubs/1/response/json/[shop.priority]: is not an extension of shop.Itinerary: shop.priority extends shop.Order
      #|a.yaml: /stubs/2/request/body/json/[shop.priority]: must be written 3, as smock prints it: the extension shop.priority of shop.Order has the type int32
      #|a.yaml: /stubs/2/request/body/json/[shop.codes]/0: must be a string of Unicode text: the elements of the extension shop.codes of shop.Order have the type string
      #|a.yaml: /stubs/2/request/body/json/[shop.Gift.gift]/wrap: must be a string of Unicode text: the field wrap of shop.Gift has the type string
      #|a.yaml: /stubs/3/request/body/json/priority: is not a field of shop.Order
      #|a.yaml: /stubs/4/request/body/json/[x]: is not an extension of shop.Order: the Descriptor set has no extension x
      #|a.yaml: /stubs/5/request/body/json/[shop.priority: is not a field of shop.Order
      #|a.yaml: /stubs/5/request/body/json/shop.priority]: is not a field of shop.Order
      #|a.yaml: /stubs/5/request/body/json/(shop.priority]: is not a field of shop.Order
    ),
  )
  // `[]` holds no name between its brackets, so it is no extension's full
  // name in brackets: like a key with one bracket, it names no field, and
  // gets the problem for a key that names no field, in a condition and in a
  // reply. The maintainer confirmed this as the code has it on 2026-12-05
  // (#469). That decision names the condition; for the reply,
  // docs/grpc/messages.md says "A key in brackets, in a condition or a reply,
  // must name an extension" ("Extensions") and "A key that names no field is
  // a problem" ("The reply"), and docs/definition-files/grpc.md's reply
  // example words it (`/stubs/0/response/json/mesage: is not a field of
  // helloworld.HelloReply`, "gRPC Stubs").
  inspect(
    shop_conditions(
      (
        #|  - id: empty-brackets
        #|    mock: shop
        #|    request: { path: /shop.Orders/Place, body: { json: { "[]": 1 } } }
        #|    response: { json: { "[]": 1 } }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/[]: is not a field of shop.Order
      #|a.yaml: /stubs/0/response/json/[]: is not a field of shop.Order
    ),
  )
}

///|
test "a [full.name] key that names an extension of another type is a problem in a condition and in a reply, though an extension of the type at its place has its number" {
  // parcel.proto, proto2, in a FileDescriptorSet: the message parcel.Parcel,
  // with 100 to 199 for extensions, and the int32 parcel.weight, an
  // extension of it numbered 100, as shop.priority of shop.Order is. Two
  // sets after one another are the set of the files of both.
  let parcel = b"\x0a\x47\x0a\x0cparcel.proto\x12\x06parcel\x22\x0f\x0a\x06Parcel\x2a\x05\x08\x64\x10\xc8\x01\x3a\x1e\x0a\x06weight\x12\x0e.parcel.Parcel\x18\x64\x20\x01\x28\x05"
  let yaml =
    #|mocks: [{ name: shop, grpc: { descriptorSet: shop.binpb } }]
    #|stubs:
    #|  - id: place
    #|    mock: shop
    #|    request: { path: /shop.Orders/Place, body: { json: { "[parcel.weight]": 1 } } }
    #|    response: { json: { "[parcel.weight]": 1 } }
  let problems = match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml))],
      body_files: [("shop.binpb", set_bytes(extensions_set) + parcel)],
    }) {
    Ok(_) => "loaded"
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
  inspect(
    problems,
    content=(
      #|a.yaml: /stubs/0/request/body/json/[parcel.weight]: is not an extension of shop.Order: parcel.weight extends parcel.Parcel
      #|a.yaml: /stubs/0/response/json/[parcel.weight]: is not an extension of shop.Order: parcel.weight extends parcel.Parcel
    ),
  )
}

///|
test "a method whose types are extended from an editions file is a load error, as a type of an editions file is; one whose types are not loads" {
  // Source of the words: docs/grpc/messages.md, "What is not served": for
  // a type that is neither of an editions file nor a MessageSet, but that
  // extensions declared in editions files extend, "the problem names one
  // of them, the one with the lowest field number, [...] and the file that
  // declares it", with the example of
  // shop.edition.counts. The maintainer confirmed these words as the code has
  // them on 2026-12-11 (#334).
  inspect(
    shop_conditions(
      (
        #|  - id: place
        #|    mock: edition
        #|    request: { path: /shop.Orders/Place }
        #|    response: { json: { id: 7 } }
        #|  - id: plan
        #|    mock: edition
        #|    request: { path: /shop.Orders/Plan }
        #|    response: { json: {} }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/path: the input type shop.Order is not served yet: edition.proto, which declares shop.edition.counts, an extension of it, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/request/path: the output type shop.Order is not served yet: edition.proto, which declares shop.edition.counts, an extension of it, is an editions file, and editions come in a later spec
    ),
  )
  // A type that is not served is one problem, at the Stub's path for each
  // side of its method (docs/grpc/messages.md, "What is not served": "Each
  // is a problem at the `path` of a Stub whose method's input or output type
  // is one"; "The reply": a Stub whose output type reaches one "is a problem
  // at its `path`"), and at its `@type` for a detail, which "goes through
  // the checks of a method's types" (docs/definition-files/grpc.md, "gRPC
  // error details"). A reply and a detail that give the very extension that
  // edition.proto declares are messages of shop.Order, so they are not
  // problems a second time for it. Only the places are shown: the words of
  // the first two are those above.
  inspect(
    shop_problem_places(
      (
        #|  - id: place
        #|    mock: edition
        #|    request: { path: /shop.Orders/Place }
        #|    response: { json: { id: 7, "[shop.edition.counts]": [1] } }
        #|  - id: plan
        #|    mock: edition
        #|    request: { path: /shop.Orders/Plan }
        #|    response:
        #|      grpc:
        #|        status: NOT_FOUND
        #|        details: [{ "@type": type.googleapis.com/shop.Order, "[shop.edition.counts]": [1] }]
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/path
      #|a.yaml: /stubs/0/request/path
      #|a.yaml: /stubs/1/response/grpc/details/0/@type
    ),
  )
  // A method whose type reaches such a type through its fields is a problem
  // at the Stub's path too (docs/grpc/messages.md, "What is not served":
  // "Each is a problem at the `path` of a Stub whose method's input or
  // output type is one, or reaches one through its fields or its
  // extensions"). box.Box's field order is a shop.Order, which
  // edition.proto extends in box.proto's set. The words name the type
  // reached, as the problem for a type of an editions file that a method
  // reaches does. The maintainer confirmed this text as the code has it on
  // 2026-12-05 (#468).
  inspect(
    shop_conditions(
      (
        #|  - id: pack
        #|    mock: box
        #|    request: { path: /box.Boxes/Pack }
        #|    response: { json: {} }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/path: the input type box.Box is not served yet: edition.proto, which declares shop.edition.counts, an extension of shop.Order, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/request/path: the output type box.Box is not served yet: edition.proto, which declares shop.edition.counts, an extension of shop.Order, a type it reaches, is an editions file, and editions come in a later spec
    ),
  )
}

///|
/// Loads `stubs` as `shop_conditions` does, and renders where each problem
/// is: its file and its JSON Pointer, one per line, in the order the load
/// reports them; or `loaded`, for a valid set.
fn shop_problem_places(stubs : String) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: shop, grpc: { descriptorSet: shop.binpb } }
    #|  - { name: edition, grpc: { descriptorSet: edition.binpb } }
    #|  - { name: reach, grpc: { descriptorSet: reach.binpb } }
    #|  - { name: box, grpc: { descriptorSet: box.binpb } }
    #|stubs:
    #|
  match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml + stubs))],
      body_files: [
        ("shop.binpb", set_bytes(extensions_set)),
        ("edition.binpb", set_bytes(edition_extensions_set)),
        ("reach.binpb", set_bytes(reach_extensions_set)),
        ("box.binpb", set_bytes(box_extensions_set)),
      ],
    }) {
    Ok(_) => "loaded"
    Err(problems) =>
      problems.map(problem => "\{problem.file}: \{problem.pointer}").join("\n")
  }
}

///|
test "the types that an extension reaches are checked as a field's are" {
  // reach.proto extends shop.Order with shop.reach.note, a shop.note.Note,
  // a message of note.proto, an editions file.
  inspect(
    shop_conditions(
      (
        #|  - id: place
        #|    mock: reach
        #|    request: { path: /shop.Orders/Place }
        #|    response: { json: { id: 7 } }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/path: the input type shop.Order is not served yet: note.proto, which defines shop.note.Note, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/request/path: the output type shop.Order is not served yet: note.proto, which defines shop.note.Note, a type it reaches, is an editions file, and editions come in a later spec
    ),
  )
}

///|
/// A FileDescriptorSet built by hand, since its extensions are declared in
/// another order than that of their numbers: shop.proto, proto2, with the
/// message `shop.Order`, whose extension range is 100 to 199, and the
/// service `shop.Orders`, whose method `Place` takes and returns it;
/// edition.proto, an editions file of the package `shop.edition`, which
/// declares the extensions `late`, numbered 121, then `early`, numbered
/// 120; and plain.proto, proto2, of the package `shop.plain`, which
/// declares the extension `low`, numbered 110. Each extension is an int32
/// of shop.Order.
fn editions_order_set() -> Bytes {
  let message = (write : (@protobuf.Writer) -> Unit) => {
    let writer = @protobuf.Writer()
    write(writer)
    writer.to_bytes()
  }
  let text = (writer : @protobuf.Writer, number : Int32, value : String) => {
    writer.tag(number, Len)
    writer.length_delimited(@utf8.encode(value))
  }
  let varint = (writer : @protobuf.Writer, number : Int32, value : UInt64) => {
    writer.tag(number, Varint)
    writer.varint(value)
  }
  let embedded = (writer : @protobuf.Writer, number : Int32, value : Bytes) => {
    writer.tag(number, Len)
    writer.length_delimited(value)
  }
  // A FieldDescriptorProto of an extension: its name (1), the message it
  // extends (2), its number (3), its label (4), 1 for optional, and its
  // type (5), 5 for int32.
  let extension = (name : String, number : UInt64) => {
    message(w => {
      text(w, 1, name)
      text(w, 2, ".shop.Order")
      varint(w, 3, number)
      varint(w, 4, 1)
      varint(w, 5, 5)
    })
  }
  // FileDescriptorProtos: name (1), package (2), dependency (3), message
  // types (4), services (6), extensions (7), syntax (12) and edition (14),
  // 1000 for 2023.
  let shop = message(w => {
    text(w, 1, "shop.proto")
    text(w, 2, "shop")
    embedded(
      w,
      4,
      message(m => {
        text(m, 1, "Order")
        embedded(
          m,
          5,
          message(range => {
            varint(range, 1, 100)
            varint(range, 2, 200)
          }),
        )
      }),
    )
    embedded(
      w,
      6,
      message(s => {
        text(s, 1, "Orders")
        embedded(
          s,
          2,
          message(rpc => {
            text(rpc, 1, "Place")
            text(rpc, 2, ".shop.Order")
            text(rpc, 3, ".shop.Order")
          }),
        )
      }),
    )
  })
  let edition = message(w => {
    text(w, 1, "edition.proto")
    text(w, 2, "shop.edition")
    text(w, 3, "shop.proto")
    embedded(w, 7, extension("late", 121))
    embedded(w, 7, extension("early", 120))
    text(w, 12, "editions")
    varint(w, 14, 1000)
  })
  let plain = message(w => {
    text(w, 1, "plain.proto")
    text(w, 2, "shop.plain")
    text(w, 3, "shop.proto")
    embedded(w, 7, extension("low", 110))
  })
  message(w => {
    embedded(w, 1, shop)
    embedded(w, 1, edition)
    embedded(w, 1, plain)
  })
}

///|
test "of the extensions of a type that editions files declare, the problem names the one with the lowest number, whatever order they are declared in" {
  // Source: docs/grpc/messages.md, "What is not served": "For a type that
  // is neither of an editions file nor a MessageSet, but that extensions
  // declared in editions files extend, the problem names one of them, the
  // one with the lowest field number, whatever order the files declare them
  // in, and the file that declares it". shop.Order is of shop.proto, proto2,
  // and is no MessageSet. edition.proto declares `late`, 121, before `early`,
  // 120, and plain.proto's `low`, 110, is not declared in an editions file.
  // The maintainer confirmed these words as the code has them on 2026-12-11
  // (#334).
  let yaml =
    #|mocks: [{ name: shop, grpc: { descriptorSet: shop.binpb } }]
    #|stubs:
    #|  - { id: place, mock: shop, request: { path: /shop.Orders/Place }, response: { json: {} } }
  let problems = match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml))],
      body_files: [("shop.binpb", editions_order_set())],
    }) {
    Ok(_) => "loaded"
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
  inspect(
    problems,
    content=(
      #|a.yaml: /stubs/0/request/path: the input type shop.Order is not served yet: edition.proto, which declares shop.edition.early, an extension of it, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/request/path: the output type shop.Order is not served yet: edition.proto, which declares shop.edition.early, an extension of it, is an editions file, and editions come in a later spec
    ),
  )
}
