///|
test "a Path Item $ref and a Response $ref are followed within the document, as if the parts they name were written in place" {
  inspect(
    import_json(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/pets": { "$ref": "#/components/pathItems/Pets" }
        #|  },
        #|  "components": {
        #|    "pathItems": {
        #|      "Pets": {
        #|        "get": {
        #|          "operationId": "listPets",
        #|          "responses": { "200": { "$ref": "#/components/responses/Ok" } }
        #|        }
        #|      }
        #|    },
        #|    "responses": {
        #|      "Ok": { "description": "OK" }
        #|    }
        #|  }
        #|}
      ),
    ),
    content=(
      #|1 Stubs from 1 operations
      #|{
      #|  "version": 1,
      #|  "mocks": [
      #|    {
      #|      "name": "petstore"
      #|    }
      #|  ],
      #|  "stubs": [
      #|    {
      #|      "id": "petstore.listPets.200",
      #|      "mock": "petstore",
      #|      "request": {
      #|        "method": "GET",
      #|        "path": "/pets"
      #|      },
      #|      "response": {
      #|        "status": 200
      #|      }
      #|    }
      #|  ]
      #|}
      #|
    ),
  )
}

///|
test "a $ref in a response other than the main one is followed too, and one that cannot be followed is an error at the $ref" {
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/pets/mine": {
        #|      "get": {
        #|        "operationId": "getPet",
        #|        "responses": {
        #|          "200": { "description": "My pet" },
        #|          "404": { "$ref": "#/components/responses/NotFound" },
        #|          "default": { "$ref": "#/components/responses/Problem" }
        #|        }
        #|      }
        #|    }
        #|  },
        #|  "components": {
        #|    "responses": {
        #|      "NotFound": { "description": "No pet" },
        #|      "Problem": { "$ref": "#/components/responses/Error" },
        #|      "Error": { "description": "Error", "content": { "application/problem+json": {} } }
        #|    }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.getPet.404: GET /pets/mine -> 404
      #|petstore.getPet.default: GET /pets/mine -> 500
      #|petstore.getPet.200: GET /pets/mine -> 200
      #|
    ),
  )
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/pets/mine": {
        #|      "get": {
        #|        "responses": {
        #|          "200": { "description": "My pet" },
        #|          "404": { "$ref": "#/components/responses/Missing" }
        #|        }
        #|      }
        #|    }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.json: /paths/~1pets~1mine/get/responses/404/$ref: the document has nothing at /components/responses/Missing
      #|nothing written
      #|
    ),
  )
}

///|
test "a problem in a referenced part is reported where it is written, once however many references reach it, and operations reached through a Path Item $ref keep the order of the path keys; a $ref that names a Reference Object is followed on" {
  // Its problems `must be an object` take a form that many fields share
  // (docs/importing-openapi.md, "Problems and exit codes"; the use-case
  // ledger's row M154). The maintainer confirmed their words as the code
  // has them on 2026-12-11 (the fifty-seventh round of #275's answers,
  // point 14, #335).
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/b": { "$ref": "#/components/pathItems/B" },
        #|    "/a": {
        #|      "get": { "responses": { "200": { "$ref": "#/components/responses/Ok" } } }
        #|    },
        #|    "/c": { "$ref": "#/components/pathItems/C" }
        #|  },
        #|  "components": {
        #|    "pathItems": {
        #|      "C": { "get": { "responses": { "201": { "$ref": "#/components/responses/Created" } } } },
        #|      "B": {
        #|        "put": { "responses": { "200": {}, "404": {} } },
        #|        "get": { "responses": { "200": {} } }
        #|      }
        #|    },
        #|    "responses": {
        #|      "Ok": {
        #|        "description": "OK",
        #|        "headers": { "X-Rate-Limit": { "example": null } },
        #|        "content": { "application/json": {} }
        #|      },
        #|      "Created": { "$ref": "#/components/responses/Ok" }
        #|    }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.json: /components/responses/Ok/headers/X-Rate-Limit/example: warning: left out: a header cannot hold null
      #|petstore.PUT /b.404: PUT /b -> 404
      #|petstore.PUT /b.200: PUT /b -> 200
      #|petstore.GET /b.200: GET /b -> 200
      #|petstore.GET /a.200: GET /a -> 200
      #|petstore.GET /c.201: GET /c -> 201
      #|
    ),
  )
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/a": { "$ref": "#/components/pathItems/A" },
        #|    "/b": { "get": { "responses": { "200": { "$ref": "#/components/responses/B" } } } }
        #|  },
        #|  "components": {
        #|    "pathItems": { "A": [] },
        #|    "responses": { "B": "OK" }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.json: /components/pathItems/A: must be an object
      #|petstore.json: /components/responses/B: must be an object
      #|nothing written
      #|
    ),
  )
}

///|
test "a fragment is an RFC 6901 JSON Pointer, percent-decoded, with ~0 and ~1, that may step into arrays" {
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/a": { "$ref": "#/components/pathItems/a~1b~0c" },
        #|    "/b": { "$ref": "#/components/pathItems/with%20a%20space" },
        #|    "/c": { "$ref": "#/x-items/1" },
        #|    "/d": { "get": { "responses": { "200": { "$ref": "#/components/responses/R%C3%A9ponse" } } } },
        #|    "/e": { "get": { "responses": { "201": { "$ref": "#/x-items/0/responses/201" } } } }
        #|  },
        #|  "components": {
        #|    "pathItems": {
        #|      "a/b~c": { "get": { "responses": { "200": {} } } },
        #|      "with a space": { "get": { "responses": { "202": {} } } }
        #|    },
        #|    "responses": { "Réponse": { "description": "OK" } }
        #|  },
        #|  "x-items": [
        #|    { "responses": { "201": { "description": "Created" } } },
        #|    { "put": { "responses": { "204": {} } } }
        #|  ]
        #|}
      ),
    ),
    content=(
      #|petstore.GET /a.200: GET /a -> 200
      #|petstore.GET /b.202: GET /b -> 202
      #|petstore.PUT /c.204: PUT /c -> 204
      #|petstore.GET /d.200: GET /d -> 200
      #|petstore.GET /e.201: GET /e -> 201
      #|
    ),
  )
  // RFC 6901, section 4: a token of digits names "the array element with
  // the zero-based index identified by the token", an unsigned base-10
  // integer. So 10 names the eleventh item, whose response here is 210.
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": { "/a": { "$ref": "#/x-items/10" } },
        #|  "x-items": [
        #|    { "get": { "responses": { "200": {} } } },
        #|    { "get": { "responses": { "201": {} } } },
        #|    { "get": { "responses": { "202": {} } } },
        #|    { "get": { "responses": { "203": {} } } },
        #|    { "get": { "responses": { "204": {} } } },
        #|    { "get": { "responses": { "205": {} } } },
        #|    { "get": { "responses": { "206": {} } } },
        #|    { "get": { "responses": { "207": {} } } },
        #|    { "get": { "responses": { "208": {} } } },
        #|    { "get": { "responses": { "209": {} } } },
        #|    { "get": { "responses": { "210": {} } } },
        #|    { "get": { "responses": { "211": {} } } }
        #|  ]
        #|}
      ),
    ),
    content=(
      #|petstore.GET /a.210: GET /a -> 210
      #|
    ),
  )
}

///|
test "a $ref that cannot be followed is an error at the $ref: one that is not a string, that names nothing, whose fragment is not a JSON Pointer, or that is a URL or an absolute path" {
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/a": { "$ref": 7 },
        #|    "/b": { "$ref": "#/components/pathItems/Missing" },
        #|    "/c": { "$ref": "#/x-items/01" },
        #|    "/d": { "$ref": "#/x-items/-" },
        #|    "/e": { "$ref": "#/x-items/1" },
        #|    "/f": { "$ref": "#/x-items/0/get/x" },
        #|    "/g": { "$ref": "#Pets" },
        #|    "/h": { "$ref": "#/components/pathItems/a~2b" },
        #|    "/i": { "$ref": "#/components/pathItems/a~" },
        #|    "/j": { "$ref": "https://example.com/api.json#/components/pathItems/Pets" },
        #|    "/k": { "$ref": "file:///api/pets.json" },
        #|    "/l": { "$ref": "urn:example:pets" },
        #|    "/m": { "$ref": "//example.com/api.json" },
        #|    "/n": { "$ref": "/api/pets.json#/Pets" },
        #|    "/o": { "get": { "responses": { "200": { "$ref": ["#/components/responses/Ok"] } } } },
        #|    "/p": { "get": { "responses": { "200": { "$ref": "#/components/responses/Missing" } } } }
        #|  },
        #|  "x-items": [{ "get": { "responses": { "200": {} } } }]
        #|}
      ),
    ),
    content=(
      #|petstore.json: /paths/~1a/$ref: must be a string
      #|petstore.json: /paths/~1b/$ref: the document has nothing at /components/pathItems/Missing
      #|petstore.json: /paths/~1c/$ref: the document has nothing at /x-items/01
      #|petstore.json: /paths/~1d/$ref: the document has nothing at /x-items/-
      #|petstore.json: /paths/~1e/$ref: the document has nothing at /x-items/1
      #|petstore.json: /paths/~1f/$ref: the document has nothing at /x-items/0/get/x
      #|petstore.json: /paths/~1g/$ref: the fragment must be a JSON Pointer, such as #/components/responses/Ok: smock does not look up $anchor names
      #|petstore.json: /paths/~1h/$ref: the fragment must be a JSON Pointer: ~ is written ~0 in it, and / in a key ~1
      #|petstore.json: /paths/~1i/$ref: the fragment must be a JSON Pointer: ~ is written ~0 in it, and / in a key ~1
      #|petstore.json: /paths/~1j/$ref: smock reads no URLs and no absolute paths: bundle the document into one file first, with another tool
      #|petstore.json: /paths/~1k/$ref: smock reads no URLs and no absolute paths: bundle the document into one file first, with another tool
      #|petstore.json: /paths/~1l/$ref: smock reads no URLs and no absolute paths: bundle the document into one file first, with another tool
      #|petstore.json: /paths/~1m/$ref: smock reads no URLs and no absolute paths: bundle the document into one file first, with another tool
      #|petstore.json: /paths/~1n/$ref: smock reads no URLs and no absolute paths: bundle the document into one file first, with another tool
      #|petstore.json: /paths/~1o/get/responses/200/$ref: must be a string
      #|petstore.json: /paths/~1p/get/responses/200/$ref: the document has nothing at /components/responses/Missing
      #|nothing written
      #|
    ),
  )
  // RFC 6901, section 4: an array index is "0", or digits without a
  // leading "0" (`array-index = %x30 / ( %x31-39 *(%x30-39) )`), and names
  // the item at that zero-based index; a reference to a part the document
  // does not have is an error at the $ref (the guide's References and
  // bundling). With twelve items, 01 and 00 have a leading zero, 12 is past
  // the last item, and 4294967296 (2^32) and 4294967306 (2^32 + 10) are far
  // past it. The guide does not state the words of the error.
  inspect(
    problem_kinds(
      @importopenapi.convert(
        [
          (
            "petstore.json",
            @utf8.encode(
              (
                #|{
                #|  "openapi": "3.1.0",
                #|  "paths": {
                #|    "/a": { "$ref": "#/x-items/01" },
                #|    "/b": { "$ref": "#/x-items/00" },
                #|    "/c": { "$ref": "#/x-items/12" },
                #|    "/d": { "$ref": "#/x-items/4294967296" },
                #|    "/e": { "$ref": "#/x-items/4294967306" },
                #|    "/f": { "$ref": "#/x-items/0" },
                #|    "/g": { "$ref": "#/x-items/11" }
                #|  },
                #|  "x-items": [
                #|    { "get": { "responses": { "200": {} } } },
                #|    { "put": { "responses": { "200": {} } } },
                #|    { "get": { "responses": { "200": {} } } },
                #|    { "get": { "responses": { "200": {} } } },
                #|    { "get": { "responses": { "200": {} } } },
                #|    { "get": { "responses": { "200": {} } } },
                #|    { "get": { "responses": { "200": {} } } },
                #|    { "get": { "responses": { "200": {} } } },
                #|    { "get": { "responses": { "200": {} } } },
                #|    { "get": { "responses": { "200": {} } } },
                #|    { "put": { "responses": { "200": {} } } },
                #|    { "post": { "responses": { "200": {} } } }
                #|  ]
                #|}
              ),
            ),
          ),
        ],
        @importopenapi.Options(
          root="petstore.json",
          mock="petstore",
          output="defs/petstore.json",
        ),
      ),
    ),
    content=(
      #|petstore.json: /paths/~1a/$ref: error
      #|petstore.json: /paths/~1b/$ref: error
      #|petstore.json: /paths/~1c/$ref: error
      #|petstore.json: /paths/~1d/$ref: error
      #|petstore.json: /paths/~1e/$ref: error
      #|nothing written
      #|
    ),
  )
  // RFC 6901, section 4: a token steps from a JSON object to its member of
  // that name, and from a JSON array to its item at that index. A string,
  // a number, true, false and null have neither, so a fragment that steps
  // into one is "A pointer that references a nonexistent value" (section 7),
  // even with the token `0`, which names an array's first item. So each is
  // "a reference to a part the document does not have", an error at the
  // $ref (docs/openapi/references-and-yaml.md, References and bundling).
  // The words are those of the rows above.
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/a": { "$ref": "#/openapi/0" },
        #|    "/b": { "$ref": "#/x-values/0/0" },
        #|    "/c": { "$ref": "#/x-values/1/0" },
        #|    "/d": { "$ref": "#/x-values/2/0" },
        #|    "/e": { "$ref": "#/x-values/3/0" }
        #|  },
        #|  "x-values": [7, true, false, null]
        #|}
      ),
    ),
    content=(
      #|petstore.json: /paths/~1a/$ref: the document has nothing at /openapi/0
      #|petstore.json: /paths/~1b/$ref: the document has nothing at /x-values/0/0
      #|petstore.json: /paths/~1c/$ref: the document has nothing at /x-values/1/0
      #|petstore.json: /paths/~1d/$ref: the document has nothing at /x-values/2/0
      #|petstore.json: /paths/~1e/$ref: the document has nothing at /x-values/3/0
      #|nothing written
      #|
    ),
  )
}

///|
test "a reference starts with a URI scheme when it starts with a letter, then letters, digits, +, - or ., then a colon, as RFC 3986 section 3.1 has it" {
  // RFC 3986, section 3.1: "Scheme names consist of a sequence of
  // characters beginning with a letter and followed by any combination of
  // letters, digits, plus ("+"), period ("."), or hyphen ("-")", and
  // section 3: `URI = scheme ":" hier-part ...`. A letter is ASCII (ALPHA,
  // RFC 5234, appendix B.1). smock reads no URLs, of any scheme (the
  // guide's References and bundling), and the CLI says so for a document
  // it cannot read whose name starts with one.
  let references = [
    "https://example.com/api.json", "file:///api.json", "urn:example:pets", "a:",
    "a:pets.json", "A:pets.json", "a1:pets.json", "a+:x", "a-:x", "a.:x", "svn+ssh://example.com",
    "z39.50r:x", "", ":", ":pets.json", "1a:pets.json", "+a:x", "-a:x", ".a:x", "a_b:x",
    "a/b:x", "é:x", "pets.json", "pets", "./a:b.json", "#/a:b",
  ]
  inspect(
    references
    .map(reference => {
      "\{reference.escape()}: \{@importopenapi.has_scheme(reference)}"
    })
    .join("\n"),
    content=(
      #|"https://example.com/api.json": true
      #|"file:///api.json": true
      #|"urn:example:pets": true
      #|"a:": true
      #|"a:pets.json": true
      #|"A:pets.json": true
      #|"a1:pets.json": true
      #|"a+:x": true
      #|"a-:x": true
      #|"a.:x": true
      #|"svn+ssh://example.com": true
      #|"z39.50r:x": true
      #|"": false
      #|":": false
      #|":pets.json": false
      #|"1a:pets.json": false
      #|"+a:x": false
      #|"-a:x": false
      #|".a:x": false
      #|"a_b:x": false
      #|"a/b:x": false
      #|"é:x": false
      #|"pets.json": false
      #|"pets": false
      #|"./a:b.json": false
      #|"#/a:b": false
    ),
  )
}

///|
test "a cycle of Reference Objects is an error at the $ref that closes it, reported once however many references lead into it" {
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/a": { "$ref": "#/paths/~1a" },
        #|    "/b": { "$ref": "#/components/pathItems/B1" },
        #|    "/c": { "get": { "responses": { "200": { "$ref": "#/components/responses/R1" } } } },
        #|    "/d": { "$ref": "#/components/pathItems/B1" }
        #|  },
        #|  "components": {
        #|    "pathItems": {
        #|      "B1": { "$ref": "#/components/pathItems/B2" },
        #|      "B2": { "$ref": "#/components/pathItems/B1" }
        #|    },
        #|    "responses": {
        #|      "R1": { "$ref": "#/components/responses/R2" },
        #|      "R2": { "$ref": "#/components/responses/R1" }
        #|    }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.json: /paths/~1a/$ref: a cycle of references: this one leads back to petstore.json: /paths/~1a
      #|petstore.json: /components/pathItems/B2/$ref: a cycle of references: this one leads back to petstore.json: /components/pathItems/B1
      #|petstore.json: /components/responses/R2/$ref: a cycle of references: this one leads back to petstore.json: /components/responses/R1
      #|nothing written
      #|
    ),
  )
}

///|
test "the fields beside a Path Item's $ref are ignored with a warning, x- extensions without one; those beside a Response's $ref are ignored, as OpenAPI asks" {
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/a": {
        #|      "summary": "A",
        #|      "$ref": "#/components/pathItems/A",
        #|      "get": { "responses": { "201": {} } },
        #|      "x-internal": true,
        #|      "servers": []
        #|    },
        #|    "/b": {
        #|      "get": {
        #|        "responses": {
        #|          "200": {
        #|            "$ref": "#/components/responses/Ok",
        #|            "description": "Overridden",
        #|            "content": { "application/json": {} },
        #|            "headers": "not read"
        #|          }
        #|        }
        #|      }
        #|    }
        #|  },
        #|  "components": {
        #|    "pathItems": {
        #|      "A": { "put": { "responses": { "200": {} } } }
        #|    },
        #|    "responses": { "Ok": { "description": "OK" } }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.json: /paths/~1a/summary: warning: ignored: a field beside a Path Item's $ref has no defined meaning
      #|petstore.json: /paths/~1a/get: warning: ignored: a field beside a Path Item's $ref has no defined meaning
      #|petstore.json: /paths/~1a/servers: warning: ignored: a field beside a Path Item's $ref has no defined meaning
      #|petstore.PUT /a.200: PUT /a -> 200
      #|petstore.GET /b.200: GET /b -> 200
      #|
    ),
  )
}

///|
test "$id at the root of the document and 3.2's $self are ignored: a reference names a part of the document by its fragment, and a URL is not read even when it names the document itself" {
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.2.0",
        #|  "$self": "https://example.com/api/openapi.json",
        #|  "$id": "https://example.com/other/openapi.json",
        #|  "paths": {
        #|    "/a": { "$ref": "#/components/pathItems/A" },
        #|    "/b": { "$ref": "https://example.com/api/openapi.json#/components/pathItems/A" }
        #|  },
        #|  "components": {
        #|    "pathItems": { "A": { "get": { "responses": { "200": {} } } } }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.json: /paths/~1b/$ref: smock reads no URLs and no absolute paths: bundle the document into one file first, with another tool
      #|nothing written
      #|
    ),
  )
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.2.0",
        #|  "$self": "https://example.com/api/openapi.json",
        #|  "$id": "https://example.com/other/openapi.json",
        #|  "paths": { "/a": { "$ref": "#/components/pathItems/A" } },
        #|  "components": {
        #|    "pathItems": { "A": { "get": { "responses": { "200": {} } } } }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.GET /a.200: GET /a -> 200
      #|
    ),
  )
}

///|
test "references in parts the converter does not read are not followed, and a broken one there is no error: request bodies, parameters, security, callbacks, webhooks, links, 1xx responses, unreached components, and $ref where OpenAPI allows no Reference Object" {
  // Its warnings `webhooks are not imported: <reason>` and `callbacks are
  // not imported` read as docs/openapi/what-is-generated.md says below its
  // table (the use-case ledger's rows M156 and M157). The maintainer
  // confirmed their words as the code has them on 2026-12-11 (the
  // fifty-seventh round of #275's answers, point 14, #335).
  //
  // `/c`: in 3.1 and 3.2, a oneOf or anyOf branch that is only null by its
  // own keywords is among these parts (References and bundling): the
  // maintainer's fifty-fourth round of #275's answers, point 18, and the
  // fifty-fifth, point 9, which has the converter skip such a branch before
  // its $ref is followed (#480). So a broken $ref there is no error, and
  // other.json, a file under --ref-dir that is not given, is not asked for:
  // the conversion needs no document. "Of a branch that a schema along its
  // chain of `$ref`s makes only null, only the `$ref`s that lead to that
  // schema are followed" (References and bundling; Composed schemas: "The
  // chain ends at the first schema at which the keywords read so far are
  // only null"): e's branch names NullBroken, whose own $ref names nothing,
  // f's branch names Null beside a property whose $ref names nothing, and
  // g's names NullFile, whose own $ref names other.json; none is an error,
  // and other.json is not asked for.
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/a": {
        #|      "parameters": [{ "$ref": "#/nowhere" }],
        #|      "get": {
        #|        "$ref": "#/nowhere",
        #|        "parameters": [{ "$ref": "https://example.com/p.json" }],
        #|        "requestBody": { "$ref": "other.json#/Body" },
        #|        "security": [{ "$ref": "#/nowhere" }],
        #|        "callbacks": { "onEvent": { "$ref": "#/nowhere" } },
        #|        "responses": {
        #|          "200": { "description": "OK", "links": { "next": { "$ref": "#/nowhere" } } },
        #|          "101": { "$ref": "#/nowhere" }
        #|        }
        #|      }
        #|    },
        #|    "/b": { "get": { "responses": { "$ref": "#/nowhere" } } },
        #|    "/c": { "get": { "responses": { "200": { "description": "OK", "content": { "application/json": { "schema": {
        #|      "type": "object",
        #|      "properties": {
        #|        "a": { "oneOf": [{ "type": "null", "$ref": "#/nowhere" }, { "type": "boolean" }] },
        #|        "b": { "anyOf": [{ "const": null, "$ref": "https://example.com/s.json" }, { "type": "boolean" }] },
        #|        "c": { "oneOf": [{ "enum": [null], "$ref": "#Anchor" }, { "type": "boolean" }] },
        #|        "d": { "anyOf": [{ "type": ["null"], "$ref": "other.json#/S" }, { "type": "boolean" }] },
        #|        "e": { "oneOf": [{ "$ref": "#/components/schemas/NullBroken" }, { "type": "boolean" }] },
        #|        "f": { "anyOf": [{ "$ref": "#/components/schemas/Null", "properties": { "p": { "$ref": "#/nowhere" } } }, { "type": "boolean" }] },
        #|        "g": { "oneOf": [{ "$ref": "#/components/schemas/NullFile" }, { "type": "boolean" }] }
        #|      }
        #|    } } } } } } }
        #|  },
        #|  "webhooks": { "w": { "$ref": "#/nowhere" } },
        #|  "components": {
        #|    "pathItems": { "Unreached": { "$ref": "#/nowhere" } },
        #|    "responses": { "Unreached": { "$ref": 7 } },
        #|    "schemas": {
        #|      "Broken": { "$ref": "#Anchor" },
        #|      "Null": { "type": "null" },
        #|      "NullBroken": { "type": "null", "$ref": "#/nowhere" },
        #|      "NullFile": { "type": "null", "$ref": "other.json#/S" }
        #|    }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.json: /webhooks: warning: webhooks are not imported: they are requests the API sends, not ones it answers
      #|petstore.json: /paths/~1a/get/callbacks: warning: callbacks are not imported
      #|petstore.json: /paths/~1a/get/responses/101: warning: left out: smock answers with a status from 200 to 599
      #|petstore.json: /paths/~1b/get/responses/$ref: warning: left out: a response key is a status code from 100 to 599, a range from 1XX to 5XX, default or an x- extension
      #|petstore.json: /paths/~1b/get/responses: warning: has no responses: the operation answers 200 with an empty body
      #|petstore.GET /a.200: GET /a -> 200
      #|petstore.GET /b.200: GET /b -> 200
      #|petstore.GET /c.200: GET /c -> 200
      #|
    ),
  )
  // In 3.0 too, "a `oneOf` or `anyOf` branch that is only null by its own
  // keywords" is among these parts, though "in 3.0, those beside its `$ref`
  // do not count" (References and bundling): a broken $ref in a property
  // or the items of such a branch is no error, and other.json is not asked
  // for.
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.0.3",
        #|  "paths": {
        #|    "/c": { "get": { "responses": { "200": { "description": "OK", "content": { "application/json": { "schema": {
        #|      "type": "object",
        #|      "properties": {
        #|        "a": { "oneOf": [{ "type": "null", "items": { "$ref": "#/nowhere" } }, { "type": "boolean" }] },
        #|        "b": { "anyOf": [{ "enum": [null], "properties": { "p": { "$ref": "other.json#/S" } } }, { "type": "boolean" }] }
        #|      }
        #|    } } } } } } }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.GET /c.200: GET /c -> 200
      #|
    ),
  )
  // In rounds, as the CLI converts: "Of a branch that a schema along its
  // chain of `$ref`s makes only null, only the `$ref`s that lead to that
  // schema are followed, once the files along the chain are read [...].
  // Until then, the branch is read as if it were taken: in 3.1 and 3.2, the
  // files that its other `$ref`s name are asked for and read, and count
  // toward the limits of 1,000 documents and 64 MiB, but none of their
  // problems is reported once the branch is skipped" (References and
  // bundling; the maintainer's fifty-fifth round of #275's answers, points
  // 30 and 47, #480). So a branch whose $ref names Y in a.json, which is
  // only null, beside an allOf whose $ref names b.json, is read as taken in
  // round 1, which asks for a.json, then b.json: "the schema it names is
  // merged whole at the `$ref`'s place [...], so its branches come before
  // those of an `allOf` beside the `$ref`" (Keywords beside a $ref). In
  // round 2 the branch is only null, so the sample is the next branch's,
  // true (Composed schemas), and b.json, given or missing, gives no
  // problem. With a.json given before round 1, b.json is not asked for. In
  // 3.0, the keywords beside a $ref are ignored (Keywords beside a $ref),
  // so b.json is not asked for either.
  let null_in_a = fn(openapi : String) {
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
      $|                  - $ref: "a.json#/Y"
      $|                    allOf:
      $|                      - $ref: "b.json#/P"
      $|                  - type: boolean
    )
  }
  let a = ("a.json", "{ \"Y\": { \"type\": \"null\" } }")
  let b = ("b.json", "{ \"P\": { \"type\": \"string\" } }")
  // What a round that writes the file gives: the problems, as
  // `problem_kinds` writes them, then the body of the one Stub.
  let sampled = fn(conversion : @importopenapi.Outcome) -> String {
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
  for openapi in ["3.1.0", "3.2.0"] {
    let root = ("openapi.yaml", null_in_a(openapi))
    inspect(
      [
        in_rounds([root, a, b], render=sampled),
        in_rounds([root, a], render=sampled),
        in_rounds([root, a, b], first=["a.json"], render=sampled),
      ].join("--\n"),
      content=(
        #|round 1 asks for a.json, b.json
        #|written
        #|true
        #|--
        #|round 1 asks for a.json, b.json
        #|written
        #|true
        #|--
        #|written
        #|true
        #|
      ),
    )
    // "Once the branch is skipped" (point 47): when a file along the chain
    // cannot be read, the branch is not skipped, but taken, and every
    // problem is reported. A file that cannot be read "is an error at each
    // `$ref` that names it" (References to other files), so with a.json and
    // b.json both missing, round 1 asks for both, then each is an error at
    // the $ref that names it, and nothing is written (Problems and exit
    // codes).
    inspect(
      in_rounds([root], render=sampled),
      content=(
        #|round 1 asks for a.json, b.json
        #|api/openapi.yaml: /paths/~1r/get/responses/200/content/application~1json/schema/oneOf/0/$ref: error
        #|api/openapi.yaml: /paths/~1r/get/responses/200/content/application~1json/schema/oneOf/0/allOf/0/$ref: error
        #|nothing written
        #|
      ),
    )
  }
  inspect(
    in_rounds([("openapi.yaml", null_in_a("3.0.3")), a, b], render=sampled),
    content=(
      #|round 1 asks for a.json
      #|written
      #|true
      #|
    ),
  )
  // In 3.0, with a.json missing, the branch is the schema its $ref names,
  // which cannot be read: an error at that $ref, and nothing is written.
  inspect(
    in_rounds([("openapi.yaml", null_in_a("3.0.3"))], render=sampled),
    content=(
      #|round 1 asks for a.json
      #|api/openapi.yaml: /paths/~1r/get/responses/200/content/application~1json/schema/oneOf/0/$ref: error
      #|nothing written
      #|
    ),
  )
  // The files that such a branch's other $refs name "count toward the
  // limits of 1,000 documents and 64 MiB" (as above; the maintainer's
  // fifty-fifth round of #275's answers, point 50, #480), and "At most
  // 1,000 documents are read, the document given included [...]. Passing
  // either is an error" (Limits). So in 3.1, a branch whose $ref names
  // a.json's Y, beside an allOf whose $refs name f0.json, f1.json and so
  // on, is read as taken in round 1: with 998 of them, round 1 asks for
  // 999 documents, 1,000 with the root, and the file is then written as
  // true; with 999, they would pass 1,000, which is the error that the
  // test of that bound pins (files_test.mbt), and nothing is written. With
  // a.json given before round 1, the branch is only null at once, so no f
  // file is asked for, and both are written as true.
  let wide = fn(count : Int32) {
    let refs = Array::makei(count, i => "{ $ref: \"f\{i}.json#/P\" }")
    let root =
      $|openapi: 3.1.0
      $|paths:
      $|  /r:
      $|    get:
      $|      responses:
      $|        200:
      $|          content:
      $|            application/json:
      $|              schema:
      $|                oneOf:
      $|                  - $ref: "a.json#/Y"
      $|                    allOf: [\{refs.join(", ")}]
      $|                  - type: boolean
    let files = [("openapi.yaml", root), a]
    for i in 0..<count {
      files.push(("f\{i}.json", "{ \"P\": { \"type\": \"string\" } }"))
    }
    files
  }
  inspect(
    [
      counted_rounds(in_rounds(wide(998), render=sampled)),
      in_rounds(wide(999), render=rendered),
      in_rounds(wide(998), first=["a.json"], render=sampled),
      in_rounds(wide(999), first=["a.json"], render=sampled),
    ].join("--\n"),
    content=(
      #|round 1 asks for 999 documents: a.json, f0.json ... f997.json
      #|written
      #|true
      #|--
      #|api/openapi.yaml: the documents it refers to pass 1,000, the most smock import-openapi reads, the root included: bundle the document into one file first, with another tool
      #|nothing written
      #|--
      #|written
      #|true
      #|--
      #|written
      #|true
      #|
    ),
  )
}

///|
test "a Path Item that two path keys name gives each its operations; an operationId in it is then used twice, which is an error that names the earlier path key" {
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/pets": { "$ref": "#/components/pathItems/Pets" },
        #|    "/v2/pets": { "$ref": "#/components/pathItems/Pets" }
        #|  },
        #|  "components": {
        #|    "pathItems": {
        #|      "Pets": {
        #|        "get": { "responses": { "200": {} } },
        #|        "post": { "operationId": "addPet", "responses": { "201": {} } }
        #|      }
        #|    }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.json: /components/pathItems/Pets/post/operationId: the operationId "addPet" is already used under the path key "/pets", which names the same Path Item
      #|nothing written
      #|
    ),
  )
  inspect(
    stubs_of(
      (
        #|{
        #|  "openapi": "3.1.0",
        #|  "paths": {
        #|    "/pets": { "$ref": "#/components/pathItems/Pets" },
        #|    "/v2/pets": { "$ref": "#/components/pathItems/Pets" }
        #|  },
        #|  "components": {
        #|    "pathItems": {
        #|      "Pets": { "get": { "responses": { "200": {} } } }
        #|    }
        #|  }
        #|}
      ),
    ),
    content=(
      #|petstore.GET /pets.200: GET /pets -> 200
      #|petstore.GET /v2/pets.200: GET /v2/pets -> 200
      #|
    ),
  )
}
