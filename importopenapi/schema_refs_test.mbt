// Schema references, identifiers and recursion: a `$ref` in a schema is
// followed, by the rules of other references, and a schema reached again
// through the `$ref` it is generated from ends the sample there.

///|
/// The body that a `200` response of the media type `application/json`
/// gets, in a document of the OpenAPI version `openapi`, when its schema is
/// `schema` and the document's `components.schemas` are `schemas`, both
/// given as JSON text, as `body_of` renders it.
fn referenced_sample(
  schema : String,
  schemas : String,
  openapi~ : String = "3.1.0",
) -> String raise {
  body_of(
    "{ \"openapi\": \"\{openapi}\", \"paths\": { \"/r\": { \"get\": { \"responses\": { \"200\": { \"content\": { \"application/json\": { \"schema\": \{schema} } } } } } } }, \"components\": { \"schemas\": \{schemas} } }",
  )
}

///|
/// The body of the one Stub that converting `document`, whose only
/// operation is `GET /r` with a `200` response of the media type
/// `application/json`, gives: the problems, each on a line, then its
/// `json` as compact JSON, or `no body`, or `nothing written`. Pointers
/// into the media type are written from `/schema`.
fn body_of(document : String) -> String raise {
  let conversion = @importopenapi.convert(
    [("petstore.json", @utf8.encode(document))],
    @importopenapi.Options(root="petstore.json", mock="m", output="m.json"),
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
  let json = @json.parse(@utf8.decode_lossy(file)) catch {
    _ => fail("the file is not JSON")
  }
  match json {
    Object(
      { "stubs": Array([Object({ "response": Object(response), .. })]), .. }
    ) =>
      match response.get("json") {
        Some(json) => out.write_string(json.stringify())
        None => out.write_string("no body")
      }
    _ => fail("unexpected file: \{json.stringify()}")
  }
  out.to_string()
}

///|
test "a schema $ref is followed within the document, as if the schema it names were written in place, in a property, in items and in a branch too" {
  let schemas =
    #|{
    #|  "Pet": { "type": "object", "properties": { "name": { "type": "string" }, "tag": { "$ref": "#/components/schemas/Tag" } } },
    #|  "Tag": { "type": "string", "format": "uuid" },
    #|  "Named": { "$ref": "#/components/schemas/Pet" }
    #|}
  inspect(
    referenced_sample("{ \"$ref\": \"#/components/schemas/Pet\" }", schemas),
    content=(
      #|{"name":"string","tag":"00000000-0000-4000-8000-000000000000"}
    ),
  )
  inspect(
    referenced_sample(
      "{ \"type\": \"array\", \"items\": { \"$ref\": \"#/components/schemas/Named\" } }",
      schemas,
    ),
    content=(
      #|[{"name":"string","tag":"00000000-0000-4000-8000-000000000000"}]
    ),
  )
  inspect(
    referenced_sample(
      "{ \"allOf\": [{ \"$ref\": \"#/components/schemas/Pet\" }, { \"properties\": { \"id\": { \"type\": \"integer\" } } }] }",
      schemas,
      openapi="3.0.3",
    ),
    content=(
      #|{"name":"string","tag":"00000000-0000-4000-8000-000000000000","id":0}
    ),
  )
}

///|
test "in 3.1 and 3.2, the keywords beside a $ref come first, and the schema it names counts as part of the schema itself, not as an allOf branch, so its example is used on an object too; in 3.0, the keywords beside a $ref are ignored" {
  let schemas =
    #|{
    #|  "Name": { "type": "string", "maxLength": 3, "example": "Rex" },
    #|  "Pet": { "type": "object", "required": ["name"], "properties": { "name": { "type": "string" } }, "example": { "name": "Tom" } },
    #|  "Animal": { "type": "object", "required": ["name"], "properties": { "name": { "type": "string" } } }
    #|}
  let with_siblings = [
    "{ \"$ref\": \"#/components/schemas/Name\", \"example\": \"Max\" }", "{ \"$ref\": \"#/components/schemas/Name\", \"minLength\": 5 }",
    "{ \"$ref\": \"#/components/schemas/Pet\", \"description\": \"A pet\" }", "{ \"$ref\": \"#/components/schemas/Pet\", \"example\": { \"name\": \"Kit\" } }",
    "{ \"$ref\": \"#/components/schemas/Animal\", \"properties\": { \"age\": { \"type\": \"integer\" } } }",
    "{ \"$ref\": \"#/components/schemas/Animal\", \"allOf\": [{ \"properties\": { \"id\": { \"format\": \"uuid\" } } }] }",
    "{ \"allOf\": [{ \"$ref\": \"#/components/schemas/Pet\" }, { \"properties\": { \"age\": { \"type\": \"integer\" } } }] }",
  ]
  let out = StringBuilder()
  for openapi in ["3.1.0", "3.2.0", "3.0.3"] {
    out.write_string("\{openapi}:\n")
    for schema in with_siblings {
      out.write_string(
        "\{schema} => \{referenced_sample(schema, schemas, openapi~)}\n",
      )
    }
  }
  inspect(
    out.to_string(),
    content=(
      #|3.1.0:
      #|{ "$ref": "#/components/schemas/Name", "example": "Max" } => "Max"
      #|{ "$ref": "#/components/schemas/Name", "minLength": 5 } => "Rex"
      #|{ "$ref": "#/components/schemas/Pet", "description": "A pet" } => {"name":"Tom"}
      #|{ "$ref": "#/components/schemas/Pet", "example": { "name": "Kit" } } => {"name":"Kit"}
      #|{ "$ref": "#/components/schemas/Animal", "properties": { "age": { "type": "integer" } } } => {"age":0,"name":"string"}
      #|{ "$ref": "#/components/schemas/Animal", "allOf": [{ "properties": { "id": { "format": "uuid" } } }] } => {"name":"string","id":"00000000-0000-4000-8000-000000000000"}
      #|{ "allOf": [{ "$ref": "#/components/schemas/Pet" }, { "properties": { "age": { "type": "integer" } } }] } => {"name":"string","age":0}
      #|3.2.0:
      #|{ "$ref": "#/components/schemas/Name", "example": "Max" } => "Max"
      #|{ "$ref": "#/components/schemas/Name", "minLength": 5 } => "Rex"
      #|{ "$ref": "#/components/schemas/Pet", "description": "A pet" } => {"name":"Tom"}
      #|{ "$ref": "#/components/schemas/Pet", "example": { "name": "Kit" } } => {"name":"Kit"}
      #|{ "$ref": "#/components/schemas/Animal", "properties": { "age": { "type": "integer" } } } => {"age":0,"name":"string"}
      #|{ "$ref": "#/components/schemas/Animal", "allOf": [{ "properties": { "id": { "format": "uuid" } } }] } => {"name":"string","id":"00000000-0000-4000-8000-000000000000"}
      #|{ "allOf": [{ "$ref": "#/components/schemas/Pet" }, { "properties": { "age": { "type": "integer" } } }] } => {"name":"string","age":0}
      #|3.0.3:
      #|{ "$ref": "#/components/schemas/Name", "example": "Max" } => "Rex"
      #|{ "$ref": "#/components/schemas/Name", "minLength": 5 } => "Rex"
      #|{ "$ref": "#/components/schemas/Pet", "description": "A pet" } => {"name":"Tom"}
      #|{ "$ref": "#/components/schemas/Pet", "example": { "name": "Kit" } } => {"name":"Tom"}
      #|{ "$ref": "#/components/schemas/Animal", "properties": { "age": { "type": "integer" } } } => {"name":"string"}
      #|{ "$ref": "#/components/schemas/Animal", "allOf": [{ "properties": { "id": { "format": "uuid" } } }] } => {"name":"string"}
      #|{ "allOf": [{ "$ref": "#/components/schemas/Pet" }, { "properties": { "age": { "type": "integer" } } }] } => {"name":"string","age":0}
      #|
    ),
  )
}

///|
/// What `referenced_sample` gives for each of `schemas`, each after the
/// schema, in a document whose `components.schemas` are `components`.
fn referenced_samples(
  schemas : Array[String],
  components : String,
  openapi~ : String = "3.1.0",
) -> String raise {
  let out = StringBuilder()
  for schema in schemas {
    out.write_string(
      "\{schema} => \{referenced_sample(schema, components, openapi~)}\n",
    )
  }
  out.to_string()
}

///|
/// What converting the document of `referenced_sample` gives for each of
/// `schemas`, after the schema: each problem as `problem_kinds` writes it,
/// its file, its pointer and whether it is an error or a warning, without
/// the words the guide does not state, then `written` and the body as
/// compact JSON, or `nothing written`.
fn referenced_kinds(
  schemas : Array[String],
  components : String,
  openapi~ : String = "3.1.0",
) -> String raise {
  let out = StringBuilder()
  for schema in schemas {
    let document = "{ \"openapi\": \"\{openapi}\", \"paths\": { \"/r\": { \"get\": { \"responses\": { \"200\": { \"content\": { \"application/json\": { \"schema\": \{schema} } } } } } } }, \"components\": { \"schemas\": \{components} } }"
    let conversion = @importopenapi.convert(
      [("petstore.json", @utf8.encode(document))],
      @importopenapi.Options(root="petstore.json", mock="m", output="m.json"),
    )
    let kinds = problem_kinds(conversion).replace_all(
      old="/paths/~1r/get/responses/200/content/application~1json",
      new="",
    )
    out.write_string("\{schema} => \{kinds}")
    guard conversion is Converted(file~, ..) else { continue }
    let json = @json.parse(@utf8.decode_lossy(file)) catch {
      _ => fail("the file is not JSON")
    }
    match json {
      Object(
        { "stubs": Array([Object({ "response": Object(response), .. })]), .. }
      ) =>
        match response.get("json") {
          Some(json) => out.write_string("\{json.stringify()}\n")
          None => out.write_string("no body\n")
        }
      _ => fail("unexpected file: \{json.stringify()}")
    }
  }
  out.to_string()
}

///|
/// What `conversion`, the last of a conversion in rounds, gives, as
/// `referenced_kinds` renders it: each problem as `problem_kinds` writes
/// it, then `written` and the body of the one Stub as compact JSON, or
/// `nothing written`.
fn kinds_and_body(conversion : @importopenapi.Outcome) -> String {
  let kinds = problem_kinds(conversion)
  guard conversion is Converted(file~, ..) else { return kinds }
  let json = @json.parse(@utf8.decode_lossy(file)) catch {
    _ => return "\{kinds}the file is not JSON\n"
  }
  guard json
    is Object(
      { "stubs": Array([Object({ "response": Object(response), .. })]), .. }
    ) else {
    return "\{kinds}unexpected file: \{json.stringify()}\n"
  }
  match response.get("json") {
    Some(body) => "\{kinds}\{body.stringify()}\n"
    None => "\{kinds}no body\n"
  }
}

///|
test "a schema $ref that cannot be followed is an error at the $ref, as for other references: one that is not a string, that names nothing, whose fragment is not a JSON Pointer, that is a URL or an absolute path, or that leads outside --ref-dir" {
  inspect(
    referenced_samples(
      [
        "{ \"$ref\": 7 }", "{ \"type\": \"object\", \"properties\": { \"a\": { \"$ref\": \"#/components/schemas/Missing\" } } }",
        "{ \"items\": { \"$ref\": \"#Pet\" } }", "{ \"allOf\": [{ \"$ref\": \"https://example.com/pet.json\" }] }",
        "{ \"$ref\": \"/schemas/pet.json\" }", "{ \"$ref\": \"../pet.json#/Pet\" }",
      ],
      "{}",
    ),
    content=(
      #|{ "$ref": 7 } => petstore.json: /schema/$ref: must be a string
      #|nothing written
      #|{ "type": "object", "properties": { "a": { "$ref": "#/components/schemas/Missing" } } } => petstore.json: /schema/properties/a/$ref: the document has nothing at /components/schemas/Missing
      #|nothing written
      #|{ "items": { "$ref": "#Pet" } } => petstore.json: /schema/items/$ref: the fragment must be a JSON Pointer, such as #/components/responses/Ok: smock does not look up $anchor names
      #|nothing written
      #|{ "allOf": [{ "$ref": "https://example.com/pet.json" }] } => petstore.json: /schema/allOf/0/$ref: smock reads no URLs and no absolute paths: bundle the document into one file first, with another tool
      #|nothing written
      #|{ "$ref": "/schemas/pet.json" } => petstore.json: /schema/$ref: smock reads no URLs and no absolute paths: bundle the document into one file first, with another tool
      #|nothing written
      #|{ "$ref": "../pet.json#/Pet" } => petstore.json: /schema/$ref: the file is outside --ref-dir: smock follows references only to files under it, by default the root document's directory
      #|nothing written
      #|
    ),
  )
}

///|
test "a schema reached again through a $ref it is already being generated from is left out as an optional property, gives [] as array items, and null otherwise" {
  let node =
    #|{
    #|  "Node": {
    #|    "type": "object",
    #|    "required": ["name"],
    #|    "properties": {
    #|      "name": { "type": "string" },
    #|      "parent": { "$ref": "#/components/schemas/Node" },
    #|      "children": { "type": "array", "items": { "$ref": "#/components/schemas/Node" } }
    #|    }
    #|  }
    #|}
  for openapi in ["3.0.3", "3.1.0"] {
    inspect(
      referenced_sample(
        "{ \"$ref\": \"#/components/schemas/Node\" }",
        node,
        openapi~,
      ),
      content=(
        #|{"name":"string","children":[]}
      ),
    )
  }
  let schemas =
    #|{
    #|  "Person": {
    #|    "type": "object",
    #|    "required": ["manager", "pair"],
    #|    "properties": {
    #|      "name": { "type": "string" },
    #|      "manager": { "$ref": "#/components/schemas/Boss" },
    #|      "pair": { "type": "array", "prefixItems": [{ "type": "integer" }, { "$ref": "#/components/schemas/Person" }, { "type": "integer" }] },
    #|      "next": { "oneOf": [{ "type": "null" }, { "$ref": "#/components/schemas/Person" }] },
    #|      "pets": { "type": "array", "items": { "$ref": "#/components/schemas/Pet" } }
    #|    }
    #|  },
    #|  "Boss": { "$ref": "#/components/schemas/Person", "description": "Another person" },
    #|  "Pet": {
    #|    "type": "object",
    #|    "required": ["owner"],
    #|    "properties": { "owner": { "allOf": [{ "$ref": "#/components/schemas/Person" }] }, "vet": { "$ref": "#/components/schemas/Vet" } }
    #|  },
    #|  "Vet": { "type": "object", "properties": { "name": { "type": "string" } } }
    #|}
  inspect(
    referenced_sample("{ \"$ref\": \"#/components/schemas/Person\" }", schemas),
    content=(
      #|{"name":"string","manager":null,"pair":[0],"pets":[{"owner":null,"vet":{"name":"string"}}]}
    ),
  )
  // A schema written in place is being generated too.
  inspect(
    referenced_sample(
      "{ \"type\": \"object\", \"properties\": { \"name\": { \"type\": \"string\" }, \"self\": { \"$ref\": \"#/paths/~1r/get/responses/200/content/application~1json/schema\" } } }",
      "{}",
    ),
    content=(
      #|{"name":"string"}
    ),
  )
  // The same schema in two places that do not hold each other is sampled
  // in both.
  inspect(
    referenced_sample(
      "{ \"type\": \"object\", \"properties\": { \"a\": { \"$ref\": \"#/components/schemas/Vet\" }, \"b\": { \"$ref\": \"#/components/schemas/Vet\" } } }",
      schemas,
    ),
    content=(
      #|{"a":{"name":"string"},"b":{"name":"string"}}
    ),
  )
  // A schema that an allOf branch's $ref names is being sampled too, even
  // one that adds nothing: true, or in 3.0 a cycle of $refs, whose keywords
  // beside each $ref are ignored. A property that names it again is left
  // out, as an optional property reached again through a $ref it is being
  // sampled from (Recursion).
  let by_version = [
    ("3.1.0", "Any", "{ \"Any\": true }"),
    (
      "3.0.3", "X", "{ \"X\": { \"$ref\": \"#/components/schemas/Y\" }, \"Y\": { \"$ref\": \"#/components/schemas/X\" } }",
    ),
  ]
  let out = StringBuilder()
  for row in by_version {
    let (openapi, name, components) = row
    let schema = "{ \"type\": \"object\", \"allOf\": [{ \"$ref\": \"#/components/schemas/\{name}\" }], \"properties\": { \"p\": { \"$ref\": \"#/components/schemas/\{name}\" }, \"q\": { \"type\": \"boolean\" } } }"
    out.write_string(
      "\{openapi}: \{referenced_sample(schema, components, openapi~)}\n",
    )
  }
  inspect(
    out.to_string(),
    content=(
      #|3.1.0: {"q":true}
      #|3.0.3: {"q":true}
      #|
    ),
  )
}

///|
test "in 3.1 and 3.2, a writeOnly property beside a $ref is left out without following it; in 3.0, writeOnly beside a $ref is ignored, and the schema it names decides; a $ref in example data is data" {
  let schemas =
    #|{
    #|  "Secret": { "type": "string", "writeOnly": true },
    #|  "Plain": { "type": "string" }
    #|}
  let schemas_of = [
    "{ \"type\": \"object\", \"properties\": { \"pin\": { \"$ref\": \"#/components/schemas/Missing\", \"writeOnly\": true }, \"a\": { \"$ref\": \"#/components/schemas/Secret\" } } }",
    "{ \"type\": \"object\", \"properties\": { \"pin\": { \"$ref\": \"#/components/schemas/Plain\", \"writeOnly\": true } } }",
    "{ \"allOf\": [{ \"$ref\": \"#/components/schemas/Plain\" }], \"example\": { \"$ref\": \"#/x\" } }",
  ]
  inspect(
    referenced_samples(schemas_of, schemas),
    content=(
      #|{ "type": "object", "properties": { "pin": { "$ref": "#/components/schemas/Missing", "writeOnly": true }, "a": { "$ref": "#/components/schemas/Secret" } } } => {}
      #|{ "type": "object", "properties": { "pin": { "$ref": "#/components/schemas/Plain", "writeOnly": true } } } => {}
      #|{ "allOf": [{ "$ref": "#/components/schemas/Plain" }], "example": { "$ref": "#/x" } } => {"$ref":"#/x"}
      #|
    ),
  )
  inspect(
    referenced_samples(schemas_of, schemas, openapi="3.0.3"),
    content=(
      #|{ "type": "object", "properties": { "pin": { "$ref": "#/components/schemas/Missing", "writeOnly": true }, "a": { "$ref": "#/components/schemas/Secret" } } } => petstore.json: /schema/properties/pin/$ref: the document has nothing at /components/schemas/Missing
      #|nothing written
      #|{ "type": "object", "properties": { "pin": { "$ref": "#/components/schemas/Plain", "writeOnly": true } } } => {"pin":"string"}
      #|{ "allOf": [{ "$ref": "#/components/schemas/Plain" }], "example": { "$ref": "#/x" } } => {"$ref":"#/x"}
      #|
    ),
  )
}

///|
test "a $ref met again while merging allOf is skipped, so a cycle of schemas is allowed, unlike a cycle of other Reference Objects" {
  let schemas =
    #|{
    #|  "A": { "allOf": [{ "$ref": "#/components/schemas/B" }, { "properties": { "a": { "type": "string" } } }] },
    #|  "B": { "allOf": [{ "$ref": "#/components/schemas/A" }, { "properties": { "b": { "type": "integer" } } }] },
    #|  "X": { "$ref": "#/components/schemas/Y" },
    #|  "Y": { "$ref": "#/components/schemas/X" },
    #|  "Z": { "$ref": "#/components/schemas/Z", "type": "boolean" },
    #|  "D": { "allOf": [{ "$ref": "#/components/schemas/E" }, { "$ref": "#/components/schemas/E" }] },
    #|  "E": { "type": "object", "properties": { "e": { "format": "date" } } }
    #|}
  let schemas_of = [
    "{ \"$ref\": \"#/components/schemas/A\" }", "{ \"$ref\": \"#/components/schemas/X\" }",
    "{ \"$ref\": \"#/components/schemas/Z\" }", "{ \"$ref\": \"#/components/schemas/D\" }",
  ]
  inspect(
    referenced_samples(schemas_of, schemas),
    content=(
      #|{ "$ref": "#/components/schemas/A" } => {"b":0,"a":"string"}
      #|{ "$ref": "#/components/schemas/X" } => null
      #|{ "$ref": "#/components/schemas/Z" } => true
      #|{ "$ref": "#/components/schemas/D" } => {"e":"2000-01-01"}
      #|
    ),
  )
  inspect(
    referenced_samples(schemas_of, schemas, openapi="3.0.3"),
    content=(
      #|{ "$ref": "#/components/schemas/A" } => {"b":0,"a":"string"}
      #|{ "$ref": "#/components/schemas/X" } => null
      #|{ "$ref": "#/components/schemas/Z" } => null
      #|{ "$ref": "#/components/schemas/D" } => {"e":"2000-01-01"}
      #|
    ),
  )
  // The same cycle when one of the two schemas is written in place, as the
  // response's own schema or as an allOf branch, and the other names it by
  // its pointer: two schemas whose allOf name each other are merged once
  // each (the guide's Cycles in allOf), and the schema a $ref names is
  // sampled in its place (Schema references and recursion). So each samples
  // as A does above, where a $ref names it: allOf in order, a nested allOf
  // included (Composed schemas), the branch that names it back first, with
  // its property, then its own other branch.
  let in_place_schemas =
    #|{
    #|  "Back": { "allOf": [{ "$ref": "#/paths/~1r/get/responses/200/content/application~1json/schema" }, { "properties": { "b": { "type": "integer" } } }] },
    #|  "Holder": { "allOf": [{ "allOf": [{ "$ref": "#/components/schemas/C" }, { "properties": { "a": { "type": "string" } } }] }] },
    #|  "C": { "allOf": [{ "$ref": "#/components/schemas/Holder/allOf/0" }, { "properties": { "c": { "type": "integer" } } }] }
    #|}
  let in_place = [
    "{ \"allOf\": [{ \"$ref\": \"#/components/schemas/Back\" }, { \"properties\": { \"a\": { \"type\": \"string\" } } }] }",
    "{ \"$ref\": \"#/components/schemas/Holder\" }",
  ]
  inspect(
    referenced_samples(in_place, in_place_schemas),
    content=(
      #|{ "allOf": [{ "$ref": "#/components/schemas/Back" }, { "properties": { "a": { "type": "string" } } }] } => {"b":0,"a":"string"}
      #|{ "$ref": "#/components/schemas/Holder" } => {"c":0,"a":"string"}
      #|
    ),
  )
  inspect(
    referenced_samples(in_place, in_place_schemas, openapi="3.0.3"),
    content=(
      #|{ "allOf": [{ "$ref": "#/components/schemas/Back" }, { "properties": { "a": { "type": "string" } } }] } => {"b":0,"a":"string"}
      #|{ "$ref": "#/components/schemas/Holder" } => {"c":0,"a":"string"}
      #|
    ),
  )
}

///|
/// How many collections `json` nests, at most, and the first value that
/// sits that deep, as compact JSON: `[[1]]` nests 2, and holds `1` there.
fn deepest(json : Json) -> (Int32, String) {
  let mut best = (0, json.stringify())
  match json {
    Array(items) =>
      for item in items {
        let (levels, value) = deepest(item)
        if levels + 1 > best.0 {
          best = (levels + 1, value)
        }
      }
    Object(members) =>
      for _, value in members {
        let (levels, inner) = deepest(value)
        if levels + 1 > best.0 {
          best = (levels + 1, inner)
        }
      }
    _ => ()
  }
  if best.0 == 0 {
    (0, json.stringify())
  } else {
    best
  }
}

///|
test "a sample nests at most 32 levels: an object or an array inside 32 others is null; values copied as data are not cut" {
  // Arrays inside arrays, 40 levels, written in place.
  let mut arrays = "{ \"type\": \"boolean\" }"
  for _ in 0..<40 {
    arrays = "{ \"type\": \"array\", \"items\": \{arrays} }"
  }
  // Objects inside objects, 40 levels, through references.
  let levels = []
  for i in 0..<40 {
    levels.push(
      "\"L\{i}\": { \"type\": \"object\", \"properties\": { \"n\": { \"type\": \"integer\" }, \"next\": { \"$ref\": \"#/components/schemas/L\{i + 1}\" } } }",
    )
  }
  levels.push("\"L40\": { \"type\": \"boolean\" }")
  let schemas = "{ \{levels.join(", ")} }"
  // 31 levels of arrays, then a value of 5 levels.
  let mut data = "{ \"const\": [[[[[1]]]]] }"
  for _ in 0..<31 {
    data = "{ \"type\": \"array\", \"items\": \{data} }"
  }
  let out = []
  for schema in [arrays, "{ \"$ref\": \"#/components/schemas/L0\" }", data] {
    let sample = referenced_sample(schema, schemas)
    let json = @json.parse(sample) catch { _ => fail(sample) }
    let (levels, value) = deepest(json)
    out.push("\{levels} levels, with \{value} there")
  }
  inspect(
    out.join("\n"),
    content=(
      #|32 levels, with null there
      #|32 levels, with 0 there
      #|36 levels, with 1 there
    ),
  )
  // Items from prefixItems are inside their array as items' are: arrays
  // whose first item is the next array, 40 levels, written in place, are
  // null inside 32 others (Depth: "an object or an array inside 32 others
  // is null").
  let mut prefixed = "{ \"type\": \"boolean\" }"
  for _ in 0..<40 {
    prefixed = "{ \"type\": \"array\", \"prefixItems\": [\{prefixed}] }"
  }
  let sample = referenced_sample(prefixed, schemas)
  let json = @json.parse(sample) catch { _ => fail(sample) }
  let (levels, value) = deepest(json)
  inspect(
    "\{levels} levels, with \{value} there",
    content="32 levels, with null there",
  )
}

///|
test "$id inside the document is an error when a $ref lies under it, since it would change what that $ref names; without one, it is ignored" {
  let schemas =
    #|{
    #|  "Tag": { "type": "string" },
    #|  "Pet": { "$id": "https://example.com/pet", "type": "object", "properties": { "tag": { "$ref": "#/components/schemas/Tag" } } },
    #|  "Plain": { "$id": "plain.json", "type": "object", "properties": { "name": { "type": "string" } }, "example": { "$ref": "#/x" } }
    #|}
  let schemas_of = [
    "{ \"$ref\": \"#/components/schemas/Pet\" }", "{ \"$id\": \"https://example.com/r\", \"type\": \"array\", \"items\": { \"$ref\": \"#/components/schemas/Tag\" } }",
    "{ \"$id\": \"r\", \"$ref\": \"#/components/schemas/Tag\" }", "{ \"$id\": \"r\", \"type\": \"object\", \"properties\": { \"a\": { \"$id\": \"a\", \"items\": { \"$ref\": \"#/components/schemas/Tag\" } } } }",
    "{ \"$ref\": \"#/components/schemas/Plain\" }", "{ \"type\": \"object\", \"properties\": { \"$id\": { \"$ref\": \"#/components/schemas/Tag\" }, \"tag\": { \"$ref\": \"#/components/schemas/Tag\" } } }",
  ]
  inspect(
    referenced_samples(schemas_of, schemas),
    content=(
      #|{ "$ref": "#/components/schemas/Pet" } => petstore.json: /components/schemas/Pet/$id: a $ref lies under this $id, which would change what the $ref names: smock does not resolve $id
      #|nothing written
      #|{ "$id": "https://example.com/r", "type": "array", "items": { "$ref": "#/components/schemas/Tag" } } => petstore.json: /schema/$id: a $ref lies under this $id, which would change what the $ref names: smock does not resolve $id
      #|nothing written
      #|{ "$id": "r", "$ref": "#/components/schemas/Tag" } => petstore.json: /schema/$id: a $ref lies under this $id, which would change what the $ref names: smock does not resolve $id
      #|nothing written
      #|{ "$id": "r", "type": "object", "properties": { "a": { "$id": "a", "items": { "$ref": "#/components/schemas/Tag" } } } } => petstore.json: /schema/$id: a $ref lies under this $id, which would change what the $ref names: smock does not resolve $id
      #|petstore.json: /schema/properties/a/$id: a $ref lies under this $id, which would change what the $ref names: smock does not resolve $id
      #|nothing written
      #|{ "$ref": "#/components/schemas/Plain" } => {"$ref":"#/x"}
      #|{ "type": "object", "properties": { "$id": { "$ref": "#/components/schemas/Tag" }, "tag": { "$ref": "#/components/schemas/Tag" } } } => {"$id":"string","tag":"string"}
      #|
    ),
  )
  // In 3.0, the fields beside a $ref are ignored, $id among them.
  inspect(
    referenced_samples(
      ["{ \"$id\": \"r\", \"$ref\": \"#/components/schemas/Tag\" }"],
      schemas,
      openapi="3.0.3",
    ),
    content=(
      #|{ "$id": "r", "$ref": "#/components/schemas/Tag" } => "string"
      #|
    ),
  )
  // In a oneOf or anyOf branch too, even one whose $ref names a schema that
  // is only null, which the branch would be skipped for: a $id beside the
  // branch's $ref, beside a $ref the branch's $ref leads to, or above the
  // branch is an error (the guide's Identifiers), and an error means
  // nothing is written (Problems and exit codes). In 3.0, a $id beside a
  // $ref is ignored with the other fields there, and the branch is skipped.
  let nulls =
    #|{
    #|  "Null": { "type": "null" },
    #|  "M": { "$id": "m", "$ref": "#/components/schemas/Null" }
    #|}
  let branches = [
    "{ \"oneOf\": [{ \"$id\": \"b\", \"$ref\": \"#/components/schemas/Null\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/M\" }, { \"type\": \"boolean\" }] }",
    "{ \"$id\": \"s\", \"oneOf\": [{ \"$ref\": \"#/components/schemas/Null\" }, { \"type\": \"boolean\" }] }",
  ]
  inspect(
    referenced_kinds(branches, nulls),
    content=(
      #|{ "oneOf": [{ "$id": "b", "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => petstore.json: /schema/oneOf/0/$id: error
      #|nothing written
      #|{ "anyOf": [{ "$ref": "#/components/schemas/M" }, { "type": "boolean" }] } => petstore.json: /components/schemas/M/$id: error
      #|nothing written
      #|{ "$id": "s", "oneOf": [{ "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => petstore.json: /schema/$id: error
      #|nothing written
      #|
    ),
  )
  inspect(
    referenced_kinds([branches[0], branches[1]], nulls, openapi="3.0.3"),
    content=(
      #|{ "oneOf": [{ "$id": "b", "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => written
      #|true
      #|{ "anyOf": [{ "$ref": "#/components/schemas/M" }, { "type": "boolean" }] } => written
      #|true
      #|
    ),
  )
}

///|
test "$dynamicRef is an error; $id at the root of the document, $schema and jsonSchemaDialect are ignored" {
  inspect(
    referenced_samples(
      [
        "{ \"type\": \"object\", \"properties\": { \"a\": { \"$dynamicRef\": \"#node\" } } }",
        "{ \"$dynamicRef\": \"#node\", \"$ref\": \"#/components/schemas/Tag\" }",
      ],
      "{ \"Tag\": { \"type\": \"string\" } }",
    ),
    content=(
      #|{ "type": "object", "properties": { "a": { "$dynamicRef": "#node" } } } => petstore.json: /schema/properties/a/$dynamicRef: smock does not follow $dynamicRef: write a $ref with a JSON Pointer, such as #/components/schemas/Pet
      #|nothing written
      #|{ "$dynamicRef": "#node", "$ref": "#/components/schemas/Tag" } => petstore.json: /schema/$dynamicRef: smock does not follow $dynamicRef: write a $ref with a JSON Pointer, such as #/components/schemas/Pet
      #|nothing written
      #|
    ),
  )
  inspect(
    referenced_samples(
      ["{ \"$dynamicRef\": \"#node\", \"$ref\": \"#/components/schemas/Tag\" }"],
      "{ \"Tag\": { \"type\": \"string\" } }",
      openapi="3.0.3",
    ),
    content=(
      #|{ "$dynamicRef": "#node", "$ref": "#/components/schemas/Tag" } => "string"
      #|
    ),
  )
  inspect(
    body_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "$id": "https://example.com/openapi.json",
        #|  "jsonSchemaDialect": "https://spec.openapis.org/oas/3.1/dialect/base",
        #|  "paths": { "/r": { "get": { "responses": { "200": { "content": { "application/json": {
        #|    "schema": { "$schema": "https://json-schema.org/draft/2020-12/schema", "$ref": "#/components/schemas/Pet" }
        #|  } } } } } } },
        #|  "components": {
        #|    "schemas": { "Pet": { "$schema": 7, "type": "object", "properties": { "tag": { "$ref": "#/components/schemas/Tag" } } }, "Tag": { "type": "string" } }
        #|  }
        #|}
      ),
    ),
    content=(
      #|{"tag":"string"}
    ),
  )
}

///|
test "oneOf and anyOf skip a branch whose $ref names a schema that is only null or false, through a chain of $refs too; a branch whose $ref cannot be followed is merged, and reported once" {
  let schemas =
    #|{
    #|  "Null": { "type": "null" },
    #|  "Nothing": { "$ref": "#/components/schemas/Null" },
    #|  "Never": false,
    #|  "Pet": { "type": "object", "properties": { "name": { "type": "string" } } }
    #|}
  inspect(
    referenced_samples(
      [
        "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/Null\" }, { \"$ref\": \"#/components/schemas/Pet\" }] }",
        "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/Nothing\" }, { \"$ref\": \"#/components/schemas/Pet\" }] }",
        "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/Never\" }, { \"$ref\": \"#/components/schemas/Pet\" }] }",
        "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/Null\" }] }", "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/Missing\" }, { \"$ref\": \"#/components/schemas/Pet\" }] }",
      ],
      schemas,
    ),
    content=(
      #|{ "oneOf": [{ "$ref": "#/components/schemas/Null" }, { "$ref": "#/components/schemas/Pet" }] } => {"name":"string"}
      #|{ "anyOf": [{ "$ref": "#/components/schemas/Nothing" }, { "$ref": "#/components/schemas/Pet" }] } => {"name":"string"}
      #|{ "oneOf": [{ "$ref": "#/components/schemas/Never" }, { "$ref": "#/components/schemas/Pet" }] } => {"name":"string"}
      #|{ "oneOf": [{ "$ref": "#/components/schemas/Null" }] } => null
      #|{ "oneOf": [{ "$ref": "#/components/schemas/Missing" }, { "$ref": "#/components/schemas/Pet" }] } => petstore.json: /schema/oneOf/0/$ref: the document has nothing at /components/schemas/Missing
      #|nothing written
      #|
    ),
  )
  inspect(
    referenced_samples(
      [
        "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/Null\" }, { \"$ref\": \"#/components/schemas/Pet\" }] }",
      ],
      schemas,
      openapi="3.0.3",
    ),
    content=(
      #|{ "oneOf": [{ "$ref": "#/components/schemas/Null" }, { "$ref": "#/components/schemas/Pet" }] } => {"name":"string"}
      #|
    ),
  )
  // "Of a `oneOf` or `anyOf` branch that is `false`, as written or at the
  // end of its chain of `$ref`s, only the `$ref`s that lead to `false` are
  // followed, on the same terms, and no problem of it is reported, a
  // `$dynamicRef` beside one of them included" (References and bundling;
  // the maintainer's fifty-fifth round of #275's answers, point 33, #480):
  // `oneOf` and `anyOf` skip `false`, "as written or named by a `$ref`"
  // (Composed schemas). So in 3.1 and 3.2, a branch whose $ref names Never,
  // beside a `$dynamicRef` of its own or through DN, which has one beside
  // its $ref, gives no problem, and the next branch is taken. In `allOf`
  // the same schemas are merged, and there each `$dynamicRef` "is an error"
  // at its place (Identifiers; the test of $dynamicRef above pins it), so
  // nothing is written. In 3.0, the keywords beside a $ref are ignored
  // (Keywords beside a $ref): no branch gives a problem, and in `allOf`
  // Never leaves no value, which "as the whole body [...] gives an empty
  // body" (Samples from schemas).
  let dynamic =
    #|{
    #|  "Never": false,
    #|  "DN": { "$dynamicRef": "#n", "$ref": "#/components/schemas/Never" }
    #|}
  let falses = [
    "{ \"oneOf\": [{ \"$dynamicRef\": \"#n\", \"$ref\": \"#/components/schemas/Never\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/DN\" }, { \"type\": \"boolean\" }] }",
    "{ \"allOf\": [{ \"$dynamicRef\": \"#n\", \"$ref\": \"#/components/schemas/Never\" }] }",
    "{ \"allOf\": [{ \"$ref\": \"#/components/schemas/DN\" }] }",
  ]
  for openapi in ["3.1.0", "3.2.0"] {
    inspect(
      referenced_kinds(falses, dynamic, openapi~),
      content=(
        #|{ "oneOf": [{ "$dynamicRef": "#n", "$ref": "#/components/schemas/Never" }, { "type": "boolean" }] } => written
        #|true
        #|{ "anyOf": [{ "$ref": "#/components/schemas/DN" }, { "type": "boolean" }] } => written
        #|true
        #|{ "allOf": [{ "$dynamicRef": "#n", "$ref": "#/components/schemas/Never" }] } => petstore.json: /schema/allOf/0/$dynamicRef: error
        #|nothing written
        #|{ "allOf": [{ "$ref": "#/components/schemas/DN" }] } => petstore.json: /components/schemas/DN/$dynamicRef: error
        #|nothing written
        #|
      ),
    )
  }
  inspect(
    referenced_kinds(falses, dynamic, openapi="3.0.3"),
    content=(
      #|{ "oneOf": [{ "$dynamicRef": "#n", "$ref": "#/components/schemas/Never" }, { "type": "boolean" }] } => written
      #|true
      #|{ "anyOf": [{ "$ref": "#/components/schemas/DN" }, { "type": "boolean" }] } => written
      #|true
      #|{ "allOf": [{ "$dynamicRef": "#n", "$ref": "#/components/schemas/Never" }] } => written
      #|no body
      #|{ "allOf": [{ "$ref": "#/components/schemas/DN" }] } => written
      #|no body
      #|
    ),
  )
  // The item goes on: "But when one of the `$ref`s that lead to that schema
  // or to `false` lies under a `$id` inside a document, or in 3.1 and 3.2
  // beside one, the branch is taken, and its problems are reported, the
  // `$id` among them, as below" (points 33, 46 and 53 of the same round,
  // #480). Below, "a `$id` inside a document is an error, at the `$id`,
  // when a `$ref` lies under it or beside it" (References and bundling),
  // and an error means nothing is written (Problems and exit codes). So in
  // 3.1 and 3.2: a `$id` beside the branch's $ref to Never, or beside FI's,
  // or above the branch, in the schema that holds the `oneOf`, is an error;
  // beside a `$dynamicRef` too, whose error then comes first, by the order
  // sentence of Sampler::branch_target's doc comment (quoted further down
  // in this test; confirmed in point 31 of the same round).
  // In 3.0, a `$id` and a `$dynamicRef` beside a $ref are ignored with the
  // other fields there (Keywords beside a $ref), so the first three
  // branches are `false`, skipped with no problem, and the next one is
  // taken; a `$id` above the branch is still an error.
  let identified =
    #|{
    #|  "Never": false,
    #|  "FI": { "$id": "fi", "$ref": "#/components/schemas/Never" }
    #|}
  let under_ids = [
    "{ \"oneOf\": [{ \"$id\": \"x\", \"$ref\": \"#/components/schemas/Never\" }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"$dynamicRef\": \"#n\", \"$id\": \"x\", \"$ref\": \"#/components/schemas/Never\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/FI\" }, { \"type\": \"boolean\" }] }",
    "{ \"$id\": \"s\", \"oneOf\": [{ \"$ref\": \"#/components/schemas/Never\" }, { \"type\": \"boolean\" }] }",
  ]
  for openapi in ["3.1.0", "3.2.0"] {
    inspect(
      referenced_kinds(under_ids, identified, openapi~),
      content=(
        #|{ "oneOf": [{ "$id": "x", "$ref": "#/components/schemas/Never" }, { "type": "boolean" }] } => petstore.json: /schema/oneOf/0/$id: error
        #|nothing written
        #|{ "oneOf": [{ "$dynamicRef": "#n", "$id": "x", "$ref": "#/components/schemas/Never" }, { "type": "boolean" }] } => petstore.json: /schema/oneOf/0/$dynamicRef: error
        #|petstore.json: /schema/oneOf/0/$id: error
        #|nothing written
        #|{ "anyOf": [{ "$ref": "#/components/schemas/FI" }, { "type": "boolean" }] } => petstore.json: /components/schemas/FI/$id: error
        #|nothing written
        #|{ "$id": "s", "oneOf": [{ "$ref": "#/components/schemas/Never" }, { "type": "boolean" }] } => petstore.json: /schema/$id: error
        #|nothing written
        #|
      ),
    )
  }
  inspect(
    referenced_kinds(under_ids, identified, openapi="3.0.3"),
    content=(
      #|{ "oneOf": [{ "$id": "x", "$ref": "#/components/schemas/Never" }, { "type": "boolean" }] } => written
      #|true
      #|{ "oneOf": [{ "$dynamicRef": "#n", "$id": "x", "$ref": "#/components/schemas/Never" }, { "type": "boolean" }] } => written
      #|true
      #|{ "anyOf": [{ "$ref": "#/components/schemas/FI" }, { "type": "boolean" }] } => written
      #|true
      #|{ "$id": "s", "oneOf": [{ "$ref": "#/components/schemas/Never" }, { "type": "boolean" }] } => petstore.json: /schema/$id: error
      #|nothing written
      #|
    ),
  )
  // The sentence holds of both kinds of branch: "that schema" is the one
  // that makes a branch only null, "Of a branch that a schema along its
  // chain of `$ref`s makes only null" (the same list). So in 3.1 and 3.2, a
  // branch whose $ref names M, whose `$id` lies beside its $ref to Null, is
  // taken, and so is one whose $ref names FI, which leads to `false`: each
  // reports its `$id`, and the $ref of the allOf beside the branch's $ref,
  // "a reference to a part the document does not have", is "an error at
  // the `$ref`" (References and bundling); the schema a $ref names is
  // merged before "those of an `allOf` beside the `$ref`" (Keywords beside
  // a $ref). H's `$id` lies above the $refs of YH and YF, which lead to
  // Null and to Never, so it is an error in every version. K's `$id` lies
  // above YN and NF themselves, but above no $ref that leads to them, and
  // "Without one, it is ignored" (Identifiers): those branches are skipped
  // with no problem. In 3.0, M's and FI's `$id`s, beside their $refs, are
  // ignored, and so is the allOf beside the branch's $ref (Keywords beside
  // a $ref): those branches are skipped, and the next one is taken.
  // Composed schemas points to the sentence for both kinds (point 53): "A
  // `$id` above or beside a `$ref` that leads to that schema can make the
  // branch taken all the same", and `oneOf` and `anyOf` skip `false`
  // "unless a `$id` above or beside a `$ref` that leads to it makes them
  // take it".
  let along_ids =
    #|{
    #|  "Null": { "type": "null" },
    #|  "Never": false,
    #|  "M": { "$id": "m", "$ref": "#/components/schemas/Null" },
    #|  "FI": { "$id": "fi", "$ref": "#/components/schemas/Never" },
    #|  "H": { "$id": "h", "$defs": { "YH": { "$ref": "#/components/schemas/Null" }, "YF": { "$ref": "#/components/schemas/Never" } } },
    #|  "K": { "$id": "k", "$defs": { "YN": { "type": "null" }, "NF": false } }
    #|}
  let along_branches = [
    "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/M\", \"allOf\": [{ \"$ref\": \"#/components/schemas/Missing\" }] }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/FI\", \"allOf\": [{ \"$ref\": \"#/components/schemas/Missing\" }] }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/H/$defs/YH\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/H/$defs/YF\" }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/K/$defs/YN\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/K/$defs/NF\" }, { \"type\": \"boolean\" }] }",
  ]
  for openapi in ["3.1.0", "3.2.0"] {
    inspect(
      referenced_kinds(along_branches, along_ids, openapi~),
      content=(
        #|{ "oneOf": [{ "$ref": "#/components/schemas/M", "allOf": [{ "$ref": "#/components/schemas/Missing" }] }, { "type": "boolean" }] } => petstore.json: /components/schemas/M/$id: error
        #|petstore.json: /schema/oneOf/0/allOf/0/$ref: error
        #|nothing written
        #|{ "anyOf": [{ "$ref": "#/components/schemas/FI", "allOf": [{ "$ref": "#/components/schemas/Missing" }] }, { "type": "boolean" }] } => petstore.json: /components/schemas/FI/$id: error
        #|petstore.json: /schema/anyOf/0/allOf/0/$ref: error
        #|nothing written
        #|{ "oneOf": [{ "$ref": "#/components/schemas/H/$defs/YH" }, { "type": "boolean" }] } => petstore.json: /components/schemas/H/$id: error
        #|nothing written
        #|{ "anyOf": [{ "$ref": "#/components/schemas/H/$defs/YF" }, { "type": "boolean" }] } => petstore.json: /components/schemas/H/$id: error
        #|nothing written
        #|{ "oneOf": [{ "$ref": "#/components/schemas/K/$defs/YN" }, { "type": "boolean" }] } => written
        #|true
        #|{ "anyOf": [{ "$ref": "#/components/schemas/K/$defs/NF" }, { "type": "boolean" }] } => written
        #|true
        #|
      ),
    )
  }
  inspect(
    referenced_kinds(along_branches, along_ids, openapi="3.0.3"),
    content=(
      #|{ "oneOf": [{ "$ref": "#/components/schemas/M", "allOf": [{ "$ref": "#/components/schemas/Missing" }] }, { "type": "boolean" }] } => written
      #|true
      #|{ "anyOf": [{ "$ref": "#/components/schemas/FI", "allOf": [{ "$ref": "#/components/schemas/Missing" }] }, { "type": "boolean" }] } => written
      #|true
      #|{ "oneOf": [{ "$ref": "#/components/schemas/H/$defs/YH" }, { "type": "boolean" }] } => petstore.json: /components/schemas/H/$id: error
      #|nothing written
      #|{ "anyOf": [{ "$ref": "#/components/schemas/H/$defs/YF" }, { "type": "boolean" }] } => petstore.json: /components/schemas/H/$id: error
      #|nothing written
      #|{ "oneOf": [{ "$ref": "#/components/schemas/K/$defs/YN" }, { "type": "boolean" }] } => written
      #|true
      #|{ "anyOf": [{ "$ref": "#/components/schemas/K/$defs/NF" }, { "type": "boolean" }] } => written
      #|true
      #|
    ),
  )
  // The `$ref`s that lead to that schema are not its own: "its `$ref` is
  // not followed, so nothing that `$ref` names is read" (Composed schemas),
  // and "a `$ref` under or beside a `$id`" is "no error any more in the
  // schema at which a branch's chain now stops" (CHANGELOG, point 32 of the
  // same round). So in 3.1 and 3.2, a branch whose $ref names Y5, only null
  // by its own `type`, with a `$id` beside its $ref to Str, is skipped with
  // no problem, and so is the same schema written as the branch, "a `oneOf`
  // or `anyOf` branch that is only null by its own keywords" (References
  // and bundling's list of parts that are not read): the next branch is
  // taken. An `anyOf` branch whose $ref names Y6, only null by its own
  // `type`, whose $ref to Str lies under H6's `$id`, is skipped too: the
  // one $ref that leads to Y6, the branch's, lies under no `$id`. In 3.0,
  // the keywords beside a $ref are ignored, the `$id` and the `type` among
  // them (Keywords beside a $ref), so the first two branches are Str, which
  // gives "string" (Samples from schemas), and Y6 is Str too: its $ref lies
  // under H6's `$id`, which is "an error, at the `$id`" (References and
  // bundling), so nothing is written.
  let own_ids =
    #|{
    #|  "Str": { "type": "string" },
    #|  "Y5": { "$id": "y", "type": "null", "$ref": "#/components/schemas/Str" },
    #|  "H6": { "$id": "h6", "$defs": { "Y6": { "type": "null", "$ref": "#/components/schemas/Str" } } }
    #|}
  let own_branches = [
    "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/Y5\" }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"$id\": \"b\", \"type\": \"null\", \"$ref\": \"#/components/schemas/Str\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/H6/$defs/Y6\" }, { \"type\": \"boolean\" }] }",
  ]
  for openapi in ["3.1.0", "3.2.0"] {
    inspect(
      referenced_kinds(own_branches, own_ids, openapi~),
      content=(
        #|{ "oneOf": [{ "$ref": "#/components/schemas/Y5" }, { "type": "boolean" }] } => written
        #|true
        #|{ "oneOf": [{ "$id": "b", "type": "null", "$ref": "#/components/schemas/Str" }, { "type": "boolean" }] } => written
        #|true
        #|{ "anyOf": [{ "$ref": "#/components/schemas/H6/$defs/Y6" }, { "type": "boolean" }] } => written
        #|true
        #|
      ),
    )
  }
  inspect(
    referenced_kinds(own_branches, own_ids, openapi="3.0.3"),
    content=(
      #|{ "oneOf": [{ "$ref": "#/components/schemas/Y5" }, { "type": "boolean" }] } => written
      #|"string"
      #|{ "oneOf": [{ "$id": "b", "type": "null", "$ref": "#/components/schemas/Str" }, { "type": "boolean" }] } => written
      #|"string"
      #|{ "anyOf": [{ "$ref": "#/components/schemas/H6/$defs/Y6" }, { "type": "boolean" }] } => petstore.json: /components/schemas/H6/$id: error
      #|nothing written
      #|
    ),
  )
  // "Inside a document" leaves out a `$id` at the root of a document: "So
  // is a `$id` at the root of a document, the one given or another file"
  // ignored (Identifiers; points 46 and 53). So in rounds, as the CLI
  // converts, with a `$id` at the root of the root document and of each
  // other file: a branch whose $ref names S in o2.json, whose $ref names
  // N, `false`, or T, whose $ref names Z, which is only null, and a branch
  // whose $ref names o3.json or o3n.json, whose root holds a `$id` beside a
  // $ref to the root document's Never or Null, are skipped once the file
  // is read, and the next branch is taken: true, in every version. In
  // o4.json, the same schemas lie under the `$id` of `x`, inside the
  // document, which is an error at it, so nothing is written.
  let identified_at = fn(openapi : String, branch : String) {
    (
      $|openapi: \{openapi}
      $|$id: https://example.com/openapi.yaml
      $|paths:
      $|  /r:
      $|    get:
      $|      responses:
      $|        200:
      $|          content:
      $|            application/json:
      $|              schema:
      $|                oneOf:
      $|                  - $ref: "\{branch}"
      $|                  - type: boolean
      $|components:
      $|  schemas:
      $|    Null: { type: "null" }
      $|    Never: false
    )
  }
  let id_files = [
    (
      "o2.json", "{ \"$id\": \"o2\", \"S\": { \"$ref\": \"#/N\" }, \"N\": false, \"T\": { \"$ref\": \"#/Z\" }, \"Z\": { \"type\": \"null\" } }",
    ),
    (
      "o3.json", "{ \"$id\": \"o3\", \"$ref\": \"openapi.yaml#/components/schemas/Never\" }",
    ),
    (
      "o3n.json", "{ \"$id\": \"o3n\", \"$ref\": \"openapi.yaml#/components/schemas/Null\" }",
    ),
    (
      "o4.json", "{ \"x\": { \"$id\": \"o4\", \"S\": { \"$ref\": \"#/x/N\" }, \"N\": false, \"T\": { \"$ref\": \"#/x/Z\" }, \"Z\": { \"type\": \"null\" } } }",
    ),
  ]
  let id_branches = [
    "o2.json#/S", "o2.json#/T", "o3.json", "o3n.json", "o4.json#/x/S", "o4.json#/x/T",
  ]
  for openapi in ["3.0.3", "3.1.0", "3.2.0"] {
    let out = StringBuilder()
    for branch in id_branches {
      let root = ("openapi.yaml", identified_at(openapi, branch))
      out.write_string(
        "\{branch}:\n\{in_rounds([root, ..id_files], render=kinds_and_body)}",
      )
    }
    inspect(
      out.to_string(),
      content=(
        #|o2.json#/S:
        #|round 1 asks for o2.json
        #|written
        #|true
        #|o2.json#/T:
        #|round 1 asks for o2.json
        #|written
        #|true
        #|o3.json:
        #|round 1 asks for o3.json
        #|written
        #|true
        #|o3n.json:
        #|round 1 asks for o3n.json
        #|written
        #|true
        #|o4.json#/x/S:
        #|round 1 asks for o4.json
        #|api/o4.json: /x/$id: error
        #|nothing written
        #|o4.json#/x/T:
        #|round 1 asks for o4.json
        #|api/o4.json: /x/$id: error
        #|nothing written
        #|
      ),
    )
  }
  // A branch whose $ref names true, which adds nothing, is taken, as true
  // is (the guide's `true` and `false`). So is a branch whose chain of
  // $refs is a cycle of schemas, which is allowed (Cycles in allOf): in
  // 3.1 and 3.2, the keywords beside each $ref count, so X samples as Y's
  // boolean.
  let others =
    #|{
    #|  "Any": true,
    #|  "X": { "$ref": "#/components/schemas/Y" },
    #|  "Y": { "$ref": "#/components/schemas/X", "type": "boolean" }
    #|}
  inspect(
    referenced_kinds(
      [
        "{ \"type\": \"string\", \"oneOf\": [{ \"$ref\": \"#/components/schemas/Any\" }, { \"format\": \"date\" }] }",
        "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/X\" }, { \"type\": \"string\" }] }",
      ],
      others,
    ),
    content=(
      #|{ "type": "string", "oneOf": [{ "$ref": "#/components/schemas/Any" }, { "format": "date" }] } => written
      #|"string"
      #|{ "oneOf": [{ "$ref": "#/components/schemas/X" }, { "type": "string" }] } => written
      #|true
      #|
    ),
  )
  // In 3.0, the keywords beside a $ref are ignored (Keywords beside a
  // $ref), so a schema with `enum: [null]` beside its $ref is the schema
  // it names, not one that is only null. A branch whose chain leads through
  // one is taken: through a cycle of schemas, which samples as null, as X
  // does in the test of cycles; to a part the document does not have, which
  // is an error at that $ref (References and bundling), so nothing is
  // written.
  let ignored =
    #|{
    #|  "A": { "$ref": "#/components/schemas/B", "enum": [null] },
    #|  "B": { "$ref": "#/components/schemas/A" },
    #|  "C": { "$ref": "#/components/schemas/Missing", "enum": [null] }
    #|}
  inspect(
    referenced_kinds(
      [
        "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/A\" }, { \"type\": \"boolean\" }] }",
        "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/C\" }, { \"type\": \"boolean\" }] }",
      ],
      ignored,
      openapi="3.0.3",
    ),
    content=(
      #|{ "oneOf": [{ "$ref": "#/components/schemas/A" }, { "type": "boolean" }] } => written
      #|null
      #|{ "oneOf": [{ "$ref": "#/components/schemas/C" }, { "type": "boolean" }] } => petstore.json: /components/schemas/C/$ref: error
      #|nothing written
      #|
    ),
  )
  // The same holds for the branch itself (#480): in 3.0, no keyword beside
  // a $ref is read when deciding whether a branch is only null, so only the
  // schema at the end of its chain counts. A branch with `enum: [null]`, or
  // `type: "null"`, beside a $ref to Pet is Pet, and is taken; one beside a
  // $ref to a part the document does not have is taken too, and that $ref
  // is an error ("a reference to a part the document does not have",
  // References and bundling), so nothing is written.
  let pets =
    #|{
    #|  "Pet": { "type": "object", "properties": { "name": { "type": "string" } } }
    #|}
  inspect(
    referenced_kinds(
      [
        "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/Pet\", \"enum\": [null] }, { \"type\": \"boolean\" }] }",
        "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/Pet\", \"type\": \"null\" }, { \"type\": \"boolean\" }] }",
        "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/Missing\", \"enum\": [null] }, { \"type\": \"boolean\" }] }",
      ],
      pets,
      openapi="3.0.3",
    ),
    content=(
      #|{ "oneOf": [{ "$ref": "#/components/schemas/Pet", "enum": [null] }, { "type": "boolean" }] } => written
      #|{"name":"string"}
      #|{ "anyOf": [{ "$ref": "#/components/schemas/Pet", "type": "null" }, { "type": "boolean" }] } => written
      #|{"name":"string"}
      #|{ "oneOf": [{ "$ref": "#/components/schemas/Missing", "enum": [null] }, { "type": "boolean" }] } => petstore.json: /schema/oneOf/0/$ref: error
      #|nothing written
      #|
    ),
  )
  // In 3.1 and 3.2, the keywords beside a $ref count: the schema it names
  // counts as part of the schema that holds the $ref (Keywords beside a
  // $ref). So a branch is decided as it would be merged with the schemas
  // along its chain of $refs (#480). A branch that is only null by its own
  // keywords is skipped, whatever its $ref names, and so is a branch whose
  // $ref names such a schema, X: "a branch that is a $ref to such a schema
  // ... counts as only null too" (Composed schemas). X's `type: "null"`
  // comes before Str's `type: string`, and the first `type` wins. A branch
  // that is only null by its own keywords is skipped as only null before
  // its $ref is followed (the maintainer's fifty-fifth round of #275's
  // answers, point 9), so the `false` that its $ref names is not read, and
  // when every branch is only null, the sample is null (Composed schemas).
  let along =
    #|{
    #|  "Str": { "type": "string" },
    #|  "X": { "type": "null", "$ref": "#/components/schemas/Str" },
    #|  "Never": false
    #|}
  let chains = [
    "{ \"oneOf\": [{ \"type\": \"null\", \"$ref\": \"#/components/schemas/Str\" }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/X\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"type\": \"null\", \"$ref\": \"#/components/schemas/Never\" }] }",
  ]
  for openapi in ["3.1.0", "3.2.0"] {
    inspect(
      referenced_kinds(chains, along, openapi~),
      content=(
        #|{ "oneOf": [{ "type": "null", "$ref": "#/components/schemas/Str" }, { "type": "boolean" }] } => written
        #|true
        #|{ "oneOf": [{ "$ref": "#/components/schemas/X" }, { "type": "boolean" }] } => written
        #|true
        #|{ "anyOf": [{ "type": "null", "$ref": "#/components/schemas/Never" }] } => written
        #|null
        #|
      ),
    )
  }
  // A schema along the chain at which the keywords read so far are only
  // null, as Y's `type: "null"` makes them here, is decided as that schema
  // would be written in place as the branch, which is skipped before its
  // $ref is followed (point 9). So the chain ends there: its $ref is not
  // followed, and other.json, a file under --ref-dir that it names and
  // that is not given, is not asked for (Composed schemas).
  let file =
    #|{
    #|  "Y": { "type": "null", "$ref": "other.json#/S" }
    #|}
  inspect(
    referenced_kinds(
      [
        "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/Y\" }, { \"type\": \"boolean\" }] }",
      ],
      file,
    ),
    content=(
      #|{ "anyOf": [{ "$ref": "#/components/schemas/Y" }, { "type": "boolean" }] } => written
      #|true
      #|
    ),
  )
  // In rounds, as the CLI converts: "its `$ref` is not followed, so
  // nothing that `$ref` names is read, a file included, once the files
  // along the chain are read" (Composed schemas; the maintainer's
  // fifty-fifth round of #275's answers, point 48, #480). Until then, "the
  // branch is read as if it were taken" (References and bundling). Here
  // the branch's chain passes through a.json, whose W names the root's Y,
  // which is only null and whose $ref names c.json, and an allOf beside
  // the branch's $ref names Y too. So in 3.1 and 3.2, round 1, which reads
  // the branch as taken while it waits for a.json, follows Y's $ref from
  // the allOf, and asks for a.json and c.json; once a.json is read, the
  // chain ends at Y, and c.json, given or missing, gives no problem: the
  // sample is the next branch's, true. With a.json given before round 1,
  // c.json is not asked for. In 3.0, Y is the schema its $ref names
  // (Keywords beside a $ref), so c.json is along the chain, and is asked
  // for once a.json is read; missing, it is an error at Y's $ref, "a file
  // that cannot be read" (References and bundling), and nothing is
  // written.
  let back_to_y = fn(openapi : String) {
    (
      $|openapi: \{openapi}
      $|paths:
      $|  /r:
      $|    get:
      $|      responses:
      $|        200:
      $|          content:
      $|            application/json:
      $|              schema:
      $|                oneOf:
      $|                  - $ref: "a.json#/W"
      $|                    allOf:
      $|                      - $ref: "#/components/schemas/Y"
      $|                  - type: boolean
      $|components:
      $|  schemas:
      $|    Y: { type: "null", $ref: "c.json#/S" }
    )
  }
  let w = (
    "a.json", "{ \"W\": { \"$ref\": \"openapi.yaml#/components/schemas/Y\" } }",
  )
  let c = ("c.json", "{ \"S\": { \"type\": \"string\" } }")
  for openapi in ["3.1.0", "3.2.0"] {
    let root = ("openapi.yaml", back_to_y(openapi))
    inspect(
      [
        in_rounds([root, w], render=kinds_and_body),
        in_rounds([root, w, c], render=kinds_and_body),
        in_rounds([root, w], first=["a.json"], render=kinds_and_body),
      ].join("--\n"),
      content=(
        #|round 1 asks for a.json, c.json
        #|written
        #|true
        #|--
        #|round 1 asks for a.json, c.json
        #|written
        #|true
        #|--
        #|written
        #|true
        #|
      ),
    )
  }
  inspect(
    in_rounds([("openapi.yaml", back_to_y("3.0.3")), w], render=kinds_and_body),
    content=(
      #|round 1 asks for a.json
      #|round 2 asks for c.json
      #|api/openapi.yaml: /components/schemas/Y/$ref: error
      #|nothing written
      #|
    ),
  )
  // The schemas along the chain combine as merging takes them: "for any
  // other keyword the first that has one" (Keywords beside a $ref), and a
  // keyword of the wrong type is ignored, so that the next that has it
  // gives it (Composed schemas, Wrong types). So a branch is only null when
  // the first `type`, `const` or `enum` along its chain is (Composed
  // schemas; #480's second box, "the first `type` wins"). `type: string`
  // beside a $ref to Null comes before Null's `type: "null"`, directly or
  // through X2, so the branch is a string, and is taken; so is one whose
  // first `type` is `["null", "string"]`, whose type is "the first type
  // other than `null` in a type array" (Samples from schemas). A first
  // `const` or `enum` of "a" beside a $ref to a schema whose own is null
  // comes first too: the branch is taken, and its sample is "a", as
  // `const` and "the first of `enum`" give it (Samples from schemas). The
  // first `type` of a branch with `const: "a"` beside a $ref to Null is
  // Null's, and so is that of a branch with `type: 5`, which is ignored:
  // each is only null, and skipped. In 3.0, the keywords beside a $ref are
  // ignored (Keywords beside a $ref), so each branch is the schema at the
  // end of its chain, which is only null.
  let merged =
    #|{
    #|  "Null": { "type": "null" },
    #|  "ConstNull": { "const": null },
    #|  "EnumNull": { "enum": [null] },
    #|  "X2": { "type": "string", "$ref": "#/components/schemas/Null" }
    #|}
  let firsts = [
    "{ \"oneOf\": [{ \"type\": \"string\", \"$ref\": \"#/components/schemas/Null\" }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"$ref\": \"#/components/schemas/X2\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"type\": [\"null\", \"string\"], \"$ref\": \"#/components/schemas/Null\" }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"const\": \"a\", \"$ref\": \"#/components/schemas/ConstNull\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"enum\": [\"a\"], \"$ref\": \"#/components/schemas/EnumNull\" }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"const\": \"a\", \"$ref\": \"#/components/schemas/Null\" }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"type\": 5, \"$ref\": \"#/components/schemas/Null\" }, { \"type\": \"boolean\" }] }",
  ]
  for openapi in ["3.1.0", "3.2.0"] {
    inspect(
      referenced_kinds(firsts, merged, openapi~),
      content=(
        #|{ "oneOf": [{ "type": "string", "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => written
        #|"string"
        #|{ "oneOf": [{ "$ref": "#/components/schemas/X2" }, { "type": "boolean" }] } => written
        #|"string"
        #|{ "anyOf": [{ "type": ["null", "string"], "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => written
        #|"string"
        #|{ "oneOf": [{ "const": "a", "$ref": "#/components/schemas/ConstNull" }, { "type": "boolean" }] } => written
        #|"a"
        #|{ "anyOf": [{ "enum": ["a"], "$ref": "#/components/schemas/EnumNull" }, { "type": "boolean" }] } => written
        #|"a"
        #|{ "oneOf": [{ "const": "a", "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => written
        #|true
        #|{ "oneOf": [{ "type": 5, "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => written
        #|true
        #|
      ),
    )
  }
  inspect(
    referenced_kinds(firsts, merged, openapi="3.0.3"),
    content=(
      #|{ "oneOf": [{ "type": "string", "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => written
      #|true
      #|{ "oneOf": [{ "$ref": "#/components/schemas/X2" }, { "type": "boolean" }] } => written
      #|true
      #|{ "anyOf": [{ "type": ["null", "string"], "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => written
      #|true
      #|{ "oneOf": [{ "const": "a", "$ref": "#/components/schemas/ConstNull" }, { "type": "boolean" }] } => written
      #|true
      #|{ "anyOf": [{ "enum": ["a"], "$ref": "#/components/schemas/EnumNull" }, { "type": "boolean" }] } => written
      #|true
      #|{ "oneOf": [{ "const": "a", "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => written
      #|true
      #|{ "oneOf": [{ "type": 5, "$ref": "#/components/schemas/Null" }, { "type": "boolean" }] } => written
      #|true
      #|
    ),
  )
  // A branch whose chain stops at a problem is merged, and merging reports
  // its problems then: "an error where the chain stops, at its last $ref
  // or at a $id above that $ref or beside it, comes after the errors of the
  // `$dynamicRef`s beside the chain's $refs, the branch's included, unless
  // it was reported already or is a document-level problem, as a file that
  // cannot be read is" (Sampler::branch_target's doc comment, as the
  // maintainer's fifty-fifth round of #275's answers had it say,
  // 2026-12-06, point 24, #480: the `$dynamicRef` error first, then the
  // error where the chain stops). Each is an error at its own place:
  // `$dynamicRef` (Identifiers; its place is pinned by the test of
  // $dynamicRef above), "a reference to a part the document does not
  // have", at the $ref, and a $id "when a $ref lies under it or beside it",
  // at the $id (References and bundling); so nothing is written (Problems
  // and exit codes). Here the chain stops at a $ref that names nothing,
  // the branch's own or D's, each beside a `$dynamicRef`; and at a $ref
  // under a $id, beside it in the branch or above it in U, after the
  // branch's `$dynamicRef`. None of these errors was reported before, and
  // none is document-level. No user document promises this order.
  let stops =
    #|{
    #|  "Tag": { "type": "string" },
    #|  "D": { "$dynamicRef": "#node", "$ref": "#/components/schemas/Missing" },
    #|  "U": { "$id": "u", "properties": { "p": { "$ref": "#/components/schemas/Tag" } } }
    #|}
  let ordered = [
    "{ \"oneOf\": [{ \"$dynamicRef\": \"#node\", \"$ref\": \"#/components/schemas/Missing\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"$ref\": \"#/components/schemas/D\" }, { \"type\": \"boolean\" }] }",
    "{ \"oneOf\": [{ \"$dynamicRef\": \"#node\", \"$id\": \"b\", \"$ref\": \"#/components/schemas/Tag\" }, { \"type\": \"boolean\" }] }",
    "{ \"anyOf\": [{ \"$dynamicRef\": \"#node\", \"$ref\": \"#/components/schemas/U/properties/p\" }, { \"type\": \"boolean\" }] }",
  ]
  for openapi in ["3.1.0", "3.2.0"] {
    inspect(
      referenced_kinds(ordered, stops, openapi~),
      content=(
        #|{ "oneOf": [{ "$dynamicRef": "#node", "$ref": "#/components/schemas/Missing" }, { "type": "boolean" }] } => petstore.json: /schema/oneOf/0/$dynamicRef: error
        #|petstore.json: /schema/oneOf/0/$ref: error
        #|nothing written
        #|{ "anyOf": [{ "$ref": "#/components/schemas/D" }, { "type": "boolean" }] } => petstore.json: /components/schemas/D/$dynamicRef: error
        #|petstore.json: /components/schemas/D/$ref: error
        #|nothing written
        #|{ "oneOf": [{ "$dynamicRef": "#node", "$id": "b", "$ref": "#/components/schemas/Tag" }, { "type": "boolean" }] } => petstore.json: /schema/oneOf/0/$dynamicRef: error
        #|petstore.json: /schema/oneOf/0/$id: error
        #|nothing written
        #|{ "anyOf": [{ "$dynamicRef": "#node", "$ref": "#/components/schemas/U/properties/p" }, { "type": "boolean" }] } => petstore.json: /schema/anyOf/0/$dynamicRef: error
        #|petstore.json: /components/schemas/U/$id: error
        #|nothing written
        #|
      ),
    )
  }
}
