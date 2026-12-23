// The size of samples: a sample is first made with every property. When its
// compact JSON would pass 64 KiB, it is made again with only the required
// parts below the first level. When that would pass 1 MiB, the body is left
// empty, with a warning. The sampler stops as soon as a bound is passed.

///|
/// Converts a document whose only operation is `GET /r`, whose `200`
/// response is `application/json` with the schema `schema` and whose
/// `components.schemas` are `schemas`, into a YAML file, and renders the
/// problems, each on a line, then the Stub's comment, then its body as
/// compact JSON, `no body`, or `nothing written`. A body longer than 200
/// characters is given by its length. Pointers into the media type are
/// written from `/schema`.
fn sized(schema : String, schemas~ : String = "{}") -> String raise {
  let document = "{ \"openapi\": \"3.1.0\", \"paths\": { \"/r\": { \"get\": { \"responses\": { \"200\": { \"content\": { \"application/json\": { \"schema\": \{schema} } } } } } } }, \"components\": { \"schemas\": \{schemas} } }"
  let conversion = @importopenapi.convert(
    [("petstore.json", @utf8.encode(document))],
    @importopenapi.Options(root="petstore.json", mock="m", output="m.yaml"),
  )
  let out = StringBuilder()
  for problem in conversion.problems() {
    out.write_string(
      problem
      .to_string()
      .replace(
        old="/paths/~1r/get/responses/200/content/application~1json",
        new="",
      ),
    )
    out.write_char('\n')
  }
  guard conversion is Converted(file~, ..) else {
    out.write_string("nothing written")
    return out.to_string()
  }
  let text = @utf8.decode_lossy(file)
  for line in text.split("\n") {
    if line.has_prefix("  # ") {
      out.write_string("\{line[4:]}\n")
    }
  }
  let json = @yaml.parse(text) catch { _ => fail("the file is not YAML") }
  match json {
    Object(
      { "stubs": Array([Object({ "response": Object(response), .. })]), .. }
    ) =>
      match response.get("json") {
        Some(json) => {
          let body = @template.compact_json(json)
          if body.length() > 200 {
            out.write_string("a body of \{body.length()} bytes")
          } else {
            out.write_string(body)
          }
        }
        None => out.write_string("no body")
      }
    _ => fail("unexpected file: \{json.stringify()}")
  }
  out.to_string()
}

///|
test "a sample whose compact JSON would pass 64 KiB is made again with only the required properties, and only minItems items, in every object and array nested more than one level below the body; the Stub's comment says sample cut" {
  let schemas =
    #|{
    #|  "Item": {
    #|    "type": "object",
    #|    "required": ["id"],
    #|    "properties": { "id": { "type": "string" }, "blob": { "type": "string", "minLength": 30000 } }
    #|  }
    #|}
  let schema =
    #|{
    #|  "type": "object",
    #|  "properties": {
    #|    "items": { "type": "array", "minItems": 3, "items": { "$ref": "#/components/schemas/Item" } },
    #|    "meta": {
    #|      "type": "object",
    #|      "properties": {
    #|        "a": { "type": "string" },
    #|        "inner": { "type": "object", "required": ["x"], "properties": { "x": { "type": "integer" }, "y": { "type": "integer" } } },
    #|        "tags": { "type": "array", "items": { "type": "string" } },
    #|        "pair": { "type": "array", "minItems": 2, "items": { "type": "boolean" } }
    #|      }
    #|    },
    #|    "note": { "type": "string", "minLength": 10 }
    #|  }
    #|}
  inspect(
    sized(schema, schemas~),
    content=(
      #|GET /r, 200, sample cut
      #|{"items":[{"id":"string"},{"id":"string"},{"id":"string"}],"meta":{"a":"string","inner":{"x":0},"tags":[],"pair":[true,true]},"note":"stringstri"}
    ),
  )
}

///|
test "the bound is on the compact JSON of the sample: 64 KiB exactly is not cut, one byte more is" {
  // {"a":{"b":{"s":"…"}}} is 20 bytes and the string's length.
  let schema = fn(length : Int32) {
    "{ \"type\": \"object\", \"properties\": { \"a\": { \"type\": \"object\", \"properties\": { \"b\": { \"type\": \"object\", \"properties\": { \"s\": { \"type\": \"string\", \"minLength\": \{length} } } } } } } }"
  }
  inspect(
    sized(schema(65516)) + "\n" + sized(schema(65517)),
    content=(
      #|GET /r, 200
      #|a body of 65536 bytes
      #|GET /r, 200, sample cut
      #|{"a":{"b":{}}}
    ),
  )
  // A value that would nest deeper than the file's 1024 levels is left out
  // of its body, with a warning (the guide's Limits), so it is not in the
  // sample's compact JSON and takes none of the 64 KiB. Deep's const is
  // 1019 arrays, which would sit from the file's seventh level, in the
  // object `a` of the body, to its 1025th. {"a":{},"s":"…"} is 15 bytes
  // and the string's length.
  let deep = "[".repeat(1019) + "]".repeat(1019)
  let left_out = fn(length : Int32) raise {
    unworded(
      sized(
        "{ \"type\": \"object\", \"properties\": { \"a\": { \"type\": \"object\", \"properties\": { \"deep\": { \"$ref\": \"#/components/schemas/Deep\" } } }, \"s\": { \"type\": \"string\", \"minLength\": \{length} } } }",
        schemas="{ \"Deep\": { \"const\": \{deep} } }",
      ),
    )
  }
  inspect(
    left_out(65521) + "\n" + left_out(65522),
    content=(
      #|petstore.json: /components/schemas/Deep/const: warning
      #|GET /r, 200
      #|a body of 65536 bytes
      #|petstore.json: /components/schemas/Deep/const: warning
      #|GET /r, 200, sample cut
      #|a body of 65537 bytes
    ),
  )
  // So it takes none of them in any item of an array either: every item
  // that items gives is the same sample. Each Item names Deep's const first,
  // which would sit at the file's levels 8 to 1026 and is left out, then the
  // required string t.
  // {"s":"…","list":[{"t":"…"},{"t":"…"}]} is 2,083 bytes and the length
  // of s, with t of 1,024 characters in each item. The cut sample keeps the
  // required t, and leaves deep out, so it reaches no part that gives the
  // warning (Sample size, Problems).
  let in_items = fn(length : Int32) raise {
    unworded(
      sized(
        "{ \"type\": \"object\", \"properties\": { \"s\": { \"type\": \"string\", \"minLength\": \{length} }, \"list\": { \"type\": \"array\", \"minItems\": 2, \"items\": { \"$ref\": \"#/components/schemas/Item\" } } } }",
        schemas="{ \"Deep\": { \"const\": \{deep} }, \"Item\": { \"type\": \"object\", \"required\": [\"t\"], \"properties\": { \"deep\": { \"$ref\": \"#/components/schemas/Deep\" }, \"t\": { \"type\": \"string\", \"minLength\": 1024 } } } }",
      ),
    )
  }
  inspect(
    in_items(63453) + "\n" + in_items(63454),
    content=(
      #|petstore.json: /components/schemas/Deep/const: warning
      #|GET /r, 200
      #|a body of 65536 bytes
      #|GET /r, 200, sample cut
      #|a body of 65537 bytes
    ),
  )
  // A value copied as data counts with its compact JSON too, as written: it
  // is not cut (Depth: "Values copied from const, examples, example, default
  // and enum are not cut"), so the second sample holds it whole. A const
  // array ["x…",0] is 6 bytes and the length of the string, an object
  // {"a":"x…","b":0} 14; the last row is the object whose members before its
  // last one make 64 KiB exactly.
  let copied = fn(value : String) raise { sized("{ \"const\": \{value} }") }
  let x = fn(length : Int32) { "\"" + "x".repeat(length) + "\"" }
  inspect(
    [
      copied("[\{x(65530)}, 0]"),
      copied("[\{x(65531)}, 0]"),
      copied("{ \"a\": \{x(65522)}, \"b\": 0 }"),
      copied("{ \"a\": \{x(65523)}, \"b\": 0 }"),
      copied("{ \"a\": \{x(65527)}, \"b\": 0 }"),
    ].join("\n"),
    content=(
      #|GET /r, 200
      #|a body of 65536 bytes
      #|GET /r, 200, sample cut
      #|a body of 65537 bytes
      #|GET /r, 200
      #|a body of 65536 bytes
      #|GET /r, 200, sample cut
      #|a body of 65537 bytes
      #|GET /r, 200, sample cut
      #|a body of 65541 bytes
    ),
  )
  // One `x` more, and the members before the last make 64 KiB and one
  // byte, so the sample passes its bound before its last member, where the
  // sampler may stop ("The sampler stops as soon as a sample passes its
  // bound", Sample size, Bounded work). It is made again, cut (Sample size,
  // Cut), and holds the value whole (Depth): 14 bytes and the string's
  // 65,528.
  inspect(
    copied("{ \"a\": \{x(65528)}, \"b\": 0 }"),
    content=(
      #|GET /r, 200, sample cut
      #|a body of 65542 bytes
    ),
  )
}

///|
test "when the second sample would pass 1 MiB, the body is left empty, with a warning; 1 MiB exactly is written" {
  inspect(
    sized("{ \"type\": \"string\", \"minLength\": 1048574 }") +
    "\n" +
    sized("{ \"type\": \"string\", \"minLength\": 1048575 }"),
    content=(
      #|GET /r, 200, sample cut
      #|a body of 1048576 bytes
      #|petstore.json: /schema: warning: left out: the body is empty, since its sample would be more than 1 MiB, even cut to its required parts
      #|GET /r, 200
      #|no body
    ),
  )
}

///|
test "only the problems of the sample that is written are reported: those of a sample that is made again are not" {
  let schema =
    #|{
    #|  "type": "object",
    #|  "properties": {
    #|    "a": {
    #|      "type": "object",
    #|      "properties": {
    #|        "b": {
    #|          "type": "object",
    #|          "required": ["kept"],
    #|          "properties": {
    #|            "kept": { "type": "string", "maxLength": "3" },
    #|            "dropped": { "type": "string", "minLength": 70000, "format": 5 }
    #|          }
    #|        }
    #|      }
    #|    }
    #|  }
    #|}
  inspect(
    sized(schema),
    content=(
      #|petstore.json: /schema/properties/a/properties/b/properties/kept/maxLength: warning: ignored: must be a non-negative integer
      #|GET /r, 200, sample cut
      #|{"a":{"b":{"kept":"string"}}}
    ),
  )
  // An error that only the first sample reached is not reported either: a
  // $ref to a part the document does not have, which is an error at the
  // $ref (References and bundling), under a property that the cut sample
  // leaves out, reached once, and reached twice through a schema that two
  // such properties name, where it is written once. With no error, the
  // file is written (the guide's Problems and exit codes: exit status 0).
  let dropped = fn(properties : String) {
    "{ \"type\": \"object\", \"properties\": { \"a\": { \"type\": \"object\", \"properties\": { \"b\": { \"type\": \"object\", \"required\": [\"kept\"], \"properties\": { \"kept\": { \"type\": \"string\" }, \{properties}, \"blob\": { \"type\": \"string\", \"minLength\": 70000 } } } } } } }"
  }
  inspect(
    sized(dropped("\"gone\": { \"$ref\": \"#/components/schemas/Nowhere\" }")) +
    "\n" +
    sized(
      dropped(
        "\"first\": { \"$ref\": \"#/components/schemas/Twice\" }, \"second\": { \"$ref\": \"#/components/schemas/Twice\" }",
      ),
      schemas="{ \"Twice\": { \"type\": \"object\", \"properties\": { \"x\": { \"$ref\": \"#/components/schemas/Nowhere\" } } } }",
    ),
    content=(
      #|GET /r, 200, sample cut
      #|{"a":{"b":{"kept":"string"}}}
      #|GET /r, 200, sample cut
      #|{"a":{"b":{"kept":"string"}}}
    ),
  )
  // An array with no items reads neither `prefixItems` nor `items` (the
  // guide's sentence on keywords of the wrong type): the maintainer
  // confirmed this as the code has it on 2026-12-05 (the fifty-fourth round
  // of #275's answers, point 19, #477). In the cut sample, `b`, an array two
  // levels below the body without `minItems`, has no items (Sample size,
  // Cut), so its `prefixItems` of the wrong type gives no warning; the first
  // sample's, where `b` has an item, is not reported either. With `minItems:
  // 1`, `b` has one item, from `items`, and `prefixItems` gets a warning at
  // its pointer. The body is {"a":{"b":[]},"blob":"…"}, 24 bytes and the
  // string's 70,000, and one more with b's item, 0. The words of the warning
  // are left out.
  let array_b = fn(min_items : String) {
    "{ \"type\": \"object\", \"properties\": { \"a\": { \"type\": \"object\", \"properties\": { \"b\": { \"type\": \"array\", \"prefixItems\": 5, \"items\": { \"type\": \"integer\" }\{min_items} } } }, \"blob\": { \"type\": \"string\", \"minLength\": 70000 } } }"
  }
  inspect(
    unworded(sized(array_b(""))) +
    "\n" +
    unworded(sized(array_b(", \"minItems\": 1"))),
    content=(
      #|GET /r, 200, sample cut
      #|a body of 70024 bytes
      #|petstore.json: /schema/properties/a/properties/b/prefixItems: warning
      #|GET /r, 200, sample cut
      #|a body of 70025 bytes
    ),
  )
}

///|
test "a schema whose full sample would be enormous ends quickly, with a bounded result" {
  // 40 levels of objects with 12 properties each, every one naming the next
  // level: 12^40 values with every property.
  let levels = []
  for i in 0..<40 {
    let properties = []
    for p in 0..<12 {
      properties.push(
        "\"p\{p}\": { \"$ref\": \"#/components/schemas/L\{i + 1}\" }",
      )
    }
    levels.push(
      "\"L\{i}\": { \"type\": \"object\", \"required\": [\"p0\"], \"properties\": { \{properties.join(", ")} } }",
    )
  }
  levels.push("\"L40\": { \"type\": \"integer\" }")
  let wide = sized(
    "{ \"$ref\": \"#/components/schemas/L0\" }",
    schemas="{ \{levels.join(", ")} }",
  )
  // Arrays of 100 arrays, 6 levels: 100^6 items.
  let mut arrays = "{ \"type\": \"string\", \"format\": \"uuid\" }"
  for _ in 0..<6 {
    arrays = "{ \"type\": \"array\", \"minItems\": 100, \"items\": \{arrays} }"
  }
  inspect(
    [
      wide,
      sized(arrays),
      sized("{ \"type\": \"string\", \"minLength\": 1000000000 }"),
    ].join("\n"),
    content=(
      #|GET /r, 200, sample cut
      #|a body of 31791 bytes
      #|petstore.json: /schema: warning: left out: the body is empty, since its sample would be more than 1 MiB, even cut to its required parts
      #|GET /r, 200
      #|no body
      #|petstore.json: /schema: warning: left out: the body is empty, since its sample would be more than 1 MiB, even cut to its required parts
      #|GET /r, 200
      #|no body
    ),
  )
}

///|
test "in YAML, the Stub's comment says sample cut after the response key, before deprecated" {
  let document =
    #|{
    #|  "openapi": "3.1.0",
    #|  "paths": {
    #|    "/r": {
    #|      "get": {
    #|        "summary": "Read it",
    #|        "deprecated": true,
    #|        "responses": {
    #|          "200": { "content": { "application/json": { "schema": { "type": "string", "minLength": 70000 } } } },
    #|          "404": { "content": { "application/json": { "schema": { "type": "string" } } } }
    #|        }
    #|      }
    #|    }
    #|  }
    #|}
  let conversion = @importopenapi.convert(
    [("petstore.json", @utf8.encode(document))],
    @importopenapi.Options(root="petstore.json", mock="m", output="m.yaml"),
  )
  guard conversion is Converted(file~, ..) else { fail("nothing written") }
  let comments = []
  for line in @utf8.decode_lossy(file).split("\n") {
    if line.has_prefix("  # ") {
      comments.push(line[4:].to_owned())
    }
  }
  inspect(
    comments.join("\n"),
    content=(
      #|GET /r, 404, deprecated: Read it
      #|GET /r, 200, sample cut, deprecated: Read it
    ),
  )
}
