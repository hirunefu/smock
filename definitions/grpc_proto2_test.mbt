// gRPC Stubs on methods whose types come from proto2 files, at load: they
// are served, with their required fields checked in static replies and
// closed enums in conditions, groups and extended types included; a type
// of an editions file and a MessageSet are load errors, per method. The
// set is
// fixtures/protobuf/shipping/shipping.proto (shipping_set_test.mbt), which
// imports labels.proto, an editions file; and, for the ways a type reaches
// another, fixtures/protobuf/shipping/printing.proto
// (printing_set_test.mbt), which imports labels.proto too; and, for the
// order of the problems at one path, fixtures/protobuf/shipping/sorting.proto
// (sorting_set_test.mbt), which imports labels.proto too.

///|
/// Loads `a.yaml`, which declares the Mock `shipping`, whose set is
/// shipping.proto, and then `stubs`, the lines of its `stubs` array.
/// Renders what `smock check` would print: every problem, one per line; or,
/// for a valid set, each Stub with its kind.
fn check_shipping(stubs : String) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: shipping, grpc: { descriptorSet: shipping.binpb } }
    #|stubs:
    #|
  match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml + stubs))],
      body_files: [("shipping.binpb", set_bytes(shipping_set))],
    }) {
    Ok(snapshot) => {
      let lines = []
      for mock in snapshot.mocks {
        for stub in mock.stubs {
          let kind = match stub.serves {
            Ordinary({ grpc_method: Some(rpc), .. }) =>
              "gRPC Stub of \{rpc.name}"
            Ordinary(_) | Crud(_) => "HTTP Stub"
          }
          lines.push("\{mock.name}: \{stub.id}: \{kind}")
        }
      }
      lines.join("\n")
    }
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
}

///|
test "the ticket's example: a method of proto2 types is served, and a static reply without the required id is a load error" {
  inspect(
    check_shipping(
      (
        #|  - id: place
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Place, body: { json: { id: 7 } } }
        #|    response: { json: { id: 7 } }
        #|  - id: track
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Track, body: { json: { state: SHIPPED, history: [1] } } }
        #|    response: { json: { state: 2, sizes: [1, 2], order: { id: 1 } } }
        #|  - id: templated
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Place }
        #|    response: { template: true, json: { note: "${body.note}" } }
      ),
    ),
    content=(
      #|shipping: place: gRPC Stub of Place
      #|shipping: track: gRPC Stub of Track
      #|shipping: templated: gRPC Stub of Place
    ),
  )
  inspect(
    check_shipping(
      (
        #|  - id: place
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Place }
        #|    response: { json: { note: no id } }
        #|  - id: track
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Track }
        #|    responses:
        #|      - json: { orders: [{ id: 1 }, { note: x }] }
        #|      - json: { state: 9 }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/response/json: lacks the required field id of shipping.Order
      #|a.yaml: /stubs/1/responses/0/json/orders/1: lacks the required field id of shipping.Order
      #|a.yaml: /stubs/1/responses/1/json/state: must be the name or the number of a value of shipping.State: the field state of shipping.Parcel has the type shipping.State
    ),
  )
}

///|
test "a condition on a closed enum takes only the numbers it defines" {
  inspect(
    check_shipping(
      (
        #|  - id: track
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Track, body: { json: { state: 9, history: [0, 7] } } }
        #|    response: { json: {} }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/body/json/state: must be the name or the number of a value of shipping.State: the field state of shipping.Parcel has the type shipping.State
      #|a.yaml: /stubs/0/request/body/json/history/1: must be the name or the number of a value of shipping.State: the elements of the field history of shipping.Parcel have the type shipping.State
    ),
  )
}

///|
test "a method whose types are, or reach, types of an editions file or a MessageSet is a load error; one with a group or a type that an extension extends is served" {
  inspect(
    check_shipping(
      (
        #|  - id: print
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Print }
        #|    response: { json: {} }
        #|  - id: scan
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Scan }
        #|    response: { json: { id: 1 } }
        #|  - id: pack
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Pack }
        #|    response: { json: { id: 1 } }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/path: the output type shipping.Sheet is not served yet: labels.proto, which defines labels.Color, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/request/path: the output type shipping.Sheet is not served yet: labels.proto, which defines labels.Label, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/1/request/path: the input type labels.Label is not served yet: labels.proto, which defines it, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/2/request/path: the input type shipping.Crate is not served: shipping.Bag, a type it reaches, is a MessageSet, whose extensions use another wire form, and smock serves no MessageSet types
    ),
  )
  // Plan takes an Itinerary, which has a group, and Stamp returns a
  // Stamped, which the extension shipping.stamp extends.
  inspect(
    check_shipping(
      (
        #|  - id: plan
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Plan, body: { json: { stop: [{ city: Paris }] } } }
        #|    response: { json: { id: 1 } }
        #|  - id: stamp
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Stamp }
        #|    response: { json: { by: me, "[shipping.stamp]": paid } }
      ),
    ),
    content=(
      #|shipping: plan: gRPC Stub of Plan
      #|shipping: stamp: gRPC Stub of Stamp
    ),
  )
  // The ways a type reaches another, in printing.proto, whose methods each
  // take and return one type: Tint's has a field of labels.Color, an enum
  // of labels.proto; Paint's has that enum as a map's values; Mix's has two
  // fields of it; Wind's has a repeated field of labels.Label; and File's
  // has labels.Label as the first of two message fields. Each reaches a type
  // of an editions file, an enum included, through its fields, which is a
  // problem at the Stub's path (docs/grpc/messages.md, "What is not served";
  // docs/definition-files/grpc.md, "reaches a type, an enum included, of
  // one"), for each side on its own (#205: "checked for each side on its
  // own"; #220: "per method"), so two at each path. The problem is the type
  // that is not served ("Each is a problem"), so Mix's two fields of one
  // enum make one problem a side. Copy's type reaches the file's own enum
  // and messages in each of those ways: proto2 types are served
  // (docs/grpc/messages.md, "proto2 types"), so it has none.
  inspect(
    problems_at_paths([
      ("tint", "Tint"),
      ("paint", "Paint"),
      ("mix", "Mix"),
      ("wind", "Wind"),
      ("file", "File"),
      ("copy", "Copy"),
    ]),
    content=(
      #|tint: 2 problems at its path
      #|paint: 2 problems at its path
      #|mix: 2 problems at its path
      #|wind: 2 problems at its path
      #|file: 2 problems at its path
      #|copy: 0 problems at its path
    ),
  )
  // A type that is not served is checked no further: smock checks neither
  // the Stub's `json` condition, nor its replies, nor its details against
  // that type, and their own problems show once the type is served
  // (docs/grpc/messages.md, "What is not served";
  // docs/definition-files/grpc.md, the list of the types gRPC Stubs never
  // serve). The maintainer confirmed this as the code has it on 2026-12-05
  // (the fifty-fourth round of #275's answers, point 35, #468). Each Stub
  // names a field, `nope`, that its type lacks: Tint's condition and reply,
  // on printing.Tinted, which reaches labels.Color; Scan's condition, on
  // labels.Label, a type of labels.proto itself; and a detail of
  // printing.Tinted on Copy. Only the types are problems. The last two
  // Stubs, on Copy, whose type printing.Plain is served, show the problems
  // that `nope` gives in a condition, a reply and a detail of a type that
  // is served.
  inspect(
    check_printing(
      (
        #|  - id: tint
        #|    mock: printing
        #|    request: { path: /printing.Printer/Tint, body: { json: { nope: 1 } } }
        #|    response: { json: { nope: 1 } }
        #|  - id: scan
        #|    mock: shipping
        #|    request: { path: /shipping.Orders/Scan, body: { json: { nope: 1 } } }
        #|    response: { json: { id: 1 } }
        #|  - id: tinted-detail
        #|    mock: printing
        #|    request: { path: /printing.Printer/Copy }
        #|    response: { grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/printing.Tinted, nope: 1 }] } }
        #|  - id: copy
        #|    mock: printing
        #|    request: { path: /printing.Printer/Copy, body: { json: { nope: 1 } } }
        #|    response: { json: { nope: 1 } }
        #|  - id: plain-detail
        #|    mock: printing
        #|    request: { path: /printing.Printer/Copy }
        #|    response: { grpc: { status: NOT_FOUND, details: [{ "@type": type.googleapis.com/printing.Plain, nope: 1 }] } }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/path: the input type printing.Tinted is not served yet: labels.proto, which defines labels.Color, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/request/path: the output type printing.Tinted is not served yet: labels.proto, which defines labels.Color, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/1/request/path: the input type labels.Label is not served yet: labels.proto, which defines it, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/2/response/grpc/details/0/@type: the detail type printing.Tinted is not served yet: labels.proto, which defines labels.Color, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/3/request/body/json/nope: is not a field of printing.Plain
      #|a.yaml: /stubs/3/response/json/nope: is not a field of printing.Plain
      #|a.yaml: /stubs/4/response/grpc/details/0/nope: is not a field of printing.Plain
    ),
  )
}

///|
/// Loads `a.yaml`, which declares the Mock `printing`, whose set is
/// printing.proto, the Mock `shipping`, whose set is shipping.proto, and
/// the Mock `sorting`, whose set is sorting.proto, and then `stubs`, the
/// lines of its `stubs` array. Renders every problem, one per line, or
/// `loaded` for a valid set.
fn check_printing(stubs : String) -> String raise {
  let yaml =
    #|mocks:
    #|  - { name: printing, grpc: { descriptorSet: printing.binpb } }
    #|  - { name: shipping, grpc: { descriptorSet: shipping.binpb } }
    #|  - { name: sorting, grpc: { descriptorSet: sorting.binpb } }
    #|stubs:
    #|
  match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml + stubs))],
      body_files: [
        ("printing.binpb", set_bytes(printing_set)),
        ("shipping.binpb", set_bytes(shipping_set)),
        ("sorting.binpb", set_bytes(sorting_set)),
      ],
    }) {
    Ok(_) => "loaded"
    Err(problems) => problems.map(problem => problem.to_string()).join("\n")
  }
}

///|
/// Loads `a.yaml`, which declares the Mock `printing`, whose set is
/// printing.proto, and a gRPC Stub of it for each of `stubs`, an id and the
/// name of a method of `printing.Printer`, in order, each with an empty
/// reply. Renders how many problems the load reports at each Stub's
/// `request.path`, one Stub per line, then every other problem whole.
fn problems_at_paths(stubs : Array[(String, String)]) -> String raise {
  let yaml = StringBuilder()
  yaml.write_string(
    (
      #|mocks:
      #|  - { name: printing, grpc: { descriptorSet: printing.binpb } }
      #|stubs:
      #|
    ),
  )
  for stub in stubs {
    yaml.write_string(
      "  - { id: \{stub.0}, mock: printing, request: { path: /printing.Printer/\{stub.1} }, response: { json: {} } }\n",
    )
  }
  let problems = match
    @definitions.load({
      files: [("a.yaml", @utf8.encode(yaml.to_string()))],
      body_files: [("printing.binpb", set_bytes(printing_set))],
    }) {
    Ok(_) => []
    Err(problems) => problems
  }
  let lines = []
  let paths = []
  for i, stub in stubs {
    let path = "/stubs/\{i}/request/path"
    paths.push(path)
    let count = problems
      .iter()
      .filter(problem => problem.file == "a.yaml" && problem.pointer == path)
      .count()
    lines.push("\{stub.0}: \{count} problems at its path")
  }
  for problem in problems {
    if !(problem.file == "a.yaml" && paths.contains(problem.pointer)) {
      lines.push(problem.to_string())
    }
  }
  lines.join("\n")
}

///|
test "the problems at one Stub's path come in the order in which its type's fields reach the types, a map reaching its values' type" {
  // sorting.Batch's map `tinted` reaches sorting.Tinted, its values' type,
  // and through it labels.Color, an enum of an editions file; its field
  // `labelled` then reaches sorting.Labelled, and through it labels.Label,
  // a message of the same file; its field `again` reaches sorting.Tinted
  // once more. Each side of the method reaches both types, each a problem
  // at the Stub's path (docs/grpc/messages.md, "What is not served"),
  // input first. Problems at one place come in the order in which the
  // type's fields reach the types, and a map reaches its value's type
  // (validate's doc comment, as the maintainer's fifty-fourth round of
  // #275's answers had it say, 2026-12-05, point 39, #468): labels.Color's
  // problem comes before labels.Label's on each side. No user document
  // promises this order.
  inspect(
    check_printing(
      (
        #|  - id: sort
        #|    mock: sorting
        #|    request: { path: /sorting.Sorter/Sort }
        #|    response: { json: {} }
      ),
    ),
    content=(
      #|a.yaml: /stubs/0/request/path: the input type sorting.Batch is not served yet: labels.proto, which defines labels.Color, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/request/path: the input type sorting.Batch is not served yet: labels.proto, which defines labels.Label, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/request/path: the output type sorting.Batch is not served yet: labels.proto, which defines labels.Color, a type it reaches, is an editions file, and editions come in a later spec
      #|a.yaml: /stubs/0/request/path: the output type sorting.Batch is not served yet: labels.proto, which defines labels.Label, a type it reaches, is an editions file, and editions come in a later spec
    ),
  )
}
