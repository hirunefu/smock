// The checks of a Descriptor set, through the public interface: sets
// written field by field, each breaking one rule of a self-contained set
// that protoc would never write, and the problems they give.

///|
/// A FileDescriptorProto named `name` in `package_name`, importing
/// `dependencies`, whose other fields `body` writes, with the syntax
/// `syntax`.
fn file_proto(
  name : String,
  package_name~ : String = "",
  dependencies~ : Array[String] = [],
  body~ : (@protobuf.Writer) -> Unit = _ => (),
  syntax~ : String = "proto3",
) -> Bytes {
  nested(w => {
    string_field(w, 1, name)
    if package_name != "" {
      string_field(w, 2, package_name)
    }
    for dependency in dependencies {
      string_field(w, 3, dependency)
    }
    body(w)
    string_field(w, 12, syntax)
  })
}

///|
/// A DescriptorProto named `name`, whose other fields `body` writes.
fn message_proto(
  name : String,
  body~ : (@protobuf.Writer) -> Unit = _ => (),
) -> Bytes {
  nested(w => {
    string_field(w, 1, name)
    body(w)
  })
}

///|
/// A FieldDescriptorProto: an optional field, or an extension of
/// `extendee`, of type number `type_` (0 for none), naming `type_name`.
fn field_proto(
  name : String,
  number : UInt64,
  type_ : UInt64,
  type_name~ : String = "",
  extendee~ : String = "",
  oneof_index? : UInt64,
) -> Bytes {
  nested(w => {
    string_field(w, 1, name)
    if extendee != "" {
      string_field(w, 2, extendee)
    }
    varint_field(w, 3, number)
    varint_field(w, 4, 1)
    if type_ != 0 {
      varint_field(w, 5, type_)
    }
    if type_name != "" {
      string_field(w, 6, type_name)
    }
    if oneof_index is Some(index) {
      varint_field(w, 9, index)
    }
  })
}

///|
/// An EnumDescriptorProto named `name` with `values`, each a name and a
/// number.
fn enum_proto(name : String, values : Array[(String, UInt64)]) -> Bytes {
  nested(w => {
    string_field(w, 1, name)
    for value in values {
      message_field(
        w,
        2,
        nested(w => {
          string_field(w, 1, value.0)
          varint_field(w, 2, value.1)
        }),
      )
    }
  })
}

///|
/// A ServiceDescriptorProto named `name` with one unary method `Get`, from
/// `input` to `output`.
fn service_proto(name : String, input : String, output : String) -> Bytes {
  nested(w => {
    string_field(w, 1, name)
    message_field(
      w,
      2,
      nested(w => {
        string_field(w, 1, "Get")
        string_field(w, 2, input)
        string_field(w, 3, output)
      }),
    )
  })
}

///|
/// A FileDescriptorSet of `files`.
fn set_of(files : Array[Bytes]) -> Bytes {
  nested(w => {
    for file in files {
      message_field(w, 1, file)
    }
  })
}

///|
test "a file that imports one the set lacks is a problem that names the file and its missing import" {
  let orders = file_proto("orders.proto", package_name="shop", dependencies=[
    "common.proto", "google/protobuf/timestamp.proto",
  ])
  let timestamp = file_proto(
    "google/protobuf/timestamp.proto",
    package_name="google.protobuf",
  )
  inspect(
    read(set_of([orders, timestamp])),
    content=(
      #|error: orders.proto imports common.proto, which is not in the set; build the set with protoc --include_imports, or with buf build
    ),
  )
}

///|
test "a file in the set more than once is one problem" {
  let orders = file_proto("orders.proto", package_name="shop")
  inspect(
    read(set_of([orders, orders, orders])),
    content="error: the file orders.proto is in the set more than once",
  )
}

///|
test "a full name defined twice is a problem that names both definitions, packages and enum values included" {
  let a = file_proto("a.proto", package_name="shop", body=w => {
    message_field(w, 4, message_proto("Order"))
    message_field(w, 5, enum_proto("Status", [("UNKNOWN", 0)]))
  })
  let b = file_proto("b.proto", package_name="shop", body=w => {
    // Order again, a message named like a package, and an enum whose value
    // UNKNOWN is shop.UNKNOWN, as Status's is.
    message_field(w, 4, message_proto("Order"))
    message_field(w, 5, enum_proto("Kind", [("UNKNOWN", 0)]))
  })
  let c = file_proto("c.proto", body=w => {
    message_field(w, 4, message_proto("shop"))
  })
  let d = file_proto("d.proto", package_name="shop", body=w => {
    message_field(
      w,
      4,
      message_proto("Line", body=w => {
        message_field(w, 2, field_proto("sku", 1, 9))
        message_field(w, 2, field_proto("sku", 2, 9))
      }),
    )
  })
  inspect(
    read(set_of([a, b, c, d])),
    content=(
      #|error: the name shop.Order is defined twice, as a message in a.proto and as a message in b.proto
      #|the name shop.UNKNOWN is defined twice, as an enum value in a.proto and as an enum value in b.proto
      #|the name shop is defined twice, as a package in a.proto and as a message in c.proto
      #|the name shop.Line.sku is defined twice, as a field in d.proto and as a field in d.proto
    ),
  )
  // The other kinds of definition have full names too: read_descriptor_set
  // raises Invalid when "a full name is defined twice: a package, message,
  // enum, enum value (...), field, oneof, extension, service or method".
  // Each set below defines one full name twice, and has no other problem,
  // so each is refused.
  // protoc 36.1, given each set with --descriptor_set_in, refuses it for
  // the name alone, and reads it with the second definition taken away.
  // Each problem is the template above, with the kinds of the two
  // definitions and their files. The maintainer confirmed its words as the
  // code has them on 2026-12-17, the template and its nine kinds as one
  // text (the sixty-first round of #275's answers, point 1, #331).
  // A service in two files, each without a method.
  let orders = (name : String) => {
    file_proto(name, package_name="shop", body=w => {
      message_field(w, 6, nested(w => string_field(w, 1, "Orders")))
    })
  }
  inspect(
    set_outcome(set_of([orders("e.proto"), orders("f.proto")])[:]),
    content="invalid",
  )
  inspect(
    read(set_of([orders("e.proto"), orders("f.proto")])),
    content=(
      #|error: the name shop.Orders is defined twice, as a service in e.proto and as a service in f.proto
    ),
  )
  // Two methods of one name in a service.
  let methods = file_proto("e.proto", package_name="shop", body=w => {
    message_field(w, 4, message_proto("Order"))
    message_field(
      w,
      6,
      nested(w => {
        string_field(w, 1, "Orders")
        for _ in 0..<2 {
          message_field(
            w,
            2,
            nested(w => {
              string_field(w, 1, "Get")
              string_field(w, 2, ".shop.Order")
              string_field(w, 3, ".shop.Order")
            }),
          )
        }
      }),
    )
  })
  inspect(set_outcome(set_of([methods])[:]), content="invalid")
  inspect(
    read(set_of([methods])),
    content=(
      #|error: the name shop.Orders.Get is defined twice, as a method in e.proto and as a method in e.proto
    ),
  )
  // A oneof named as a field of its message.
  // The oneof has a member, label: protoc refuses a oneof without one
  // ("Oneof must have at least one field.").
  let oneof = file_proto("e.proto", package_name="shop", body=w => {
    message_field(
      w,
      4,
      message_proto("Order", body=w => {
        message_field(w, 2, field_proto("kind", 1, 9))
        message_field(w, 2, field_proto("label", 2, 9, oneof_index=0))
        message_field(w, 8, nested(w => string_field(w, 1, "kind")))
      }),
    )
  })
  inspect(set_outcome(set_of([oneof])[:]), content="invalid")
  inspect(
    read(set_of([oneof])),
    content=(
      #|error: the name shop.Order.kind is defined twice, as a field in e.proto and as a oneof in e.proto
    ),
  )
  // An enum named as a message.
  let enum_ = file_proto("e.proto", package_name="shop", body=w => {
    message_field(w, 4, message_proto("Status"))
    message_field(w, 5, enum_proto("Status", [("UNKNOWN", 0)]))
  })
  inspect(set_outcome(set_of([enum_])[:]), content="invalid")
  inspect(
    read(set_of([enum_])),
    content=(
      #|error: the name shop.Status is defined twice, as a message in e.proto and as an enum in e.proto
    ),
  )
  // An extension named as a message, which extends a message with a number
  // that it declares for extensions.
  // The file is proto2: protoc refuses an extension range in proto3
  // ("Extension ranges are not allowed in proto3."), and the proto3
  // Language Guide permits extensions there "only for custom options".
  let extension = file_proto("e.proto", package_name="shop", syntax="proto2", body=w => {
    message_field(
      w,
      4,
      message_proto("Money", body=w => {
        message_field(
          w,
          5,
          nested(w => {
            varint_field(w, 1, 100)
            varint_field(w, 2, 200)
          }),
        )
      }),
    )
    message_field(w, 4, message_proto("priority"))
    message_field(w, 7, field_proto("priority", 100, 5, extendee=".shop.Money"))
  })
  inspect(set_outcome(set_of([extension])[:]), content="invalid")
  inspect(
    read(set_of([extension])),
    content=(
      #|error: the name shop.priority is defined twice, as a message in e.proto and as an extension in e.proto
    ),
  )
}

///|
test "a field number used twice in a message, or a oneof the message lacks, is a problem" {
  let file = file_proto("a.proto", package_name="shop", body=w => {
    message_field(
      w,
      4,
      message_proto("Order", body=w => {
        message_field(w, 2, field_proto("id", 1, 4))
        message_field(w, 2, field_proto("order_id", 1, 4))
        message_field(w, 2, field_proto("name", 2, 9, oneof_index=1))
        message_field(w, 8, nested(w => string_field(w, 1, "payer")))
      }),
    )
  })
  inspect(
    read(set_of([file])),
    content=(
      #|error: the message shop.Order uses field number 1 twice, for id and order_id
      #|the field shop.Order.name is in oneof 1, which shop.Order does not have
    ),
  )
  // A negative index names no oneof either. descriptor.proto's
  // `oneof_index` is an int32 that, "If set, gives the index of a oneof in
  // the containing type's oneof_decl list"; -1 is written in ten octets,
  // as the encoding guide writes a negative int32 ("all ten bytes must be
  // used"). read_descriptor_set raises Invalid when "a field names a oneof
  // its message does not have".
  let negative = file_proto("b.proto", package_name="shop", body=w => {
    message_field(
      w,
      4,
      message_proto("Order", body=w => {
        message_field(
          w,
          2,
          field_proto("name", 1, 9, oneof_index=0xFFFFFFFFFFFFFFFFUL),
        )
        message_field(w, 8, nested(w => string_field(w, 1, "payer")))
      }),
    )
  })
  inspect(set_outcome(set_of([negative])[:]), content="invalid")
  // An extension is in no oneof, whatever its message has: protoc's
  // descriptor.cc refuses a set with "FieldDescriptorProto.oneof_index
  // should not be set for extensions." That smock refuses it too is the
  // maintainer's answer of 2026-12-24 (the sixty-eighth round of #275's
  // answers, point 13, #541). The issue's example, o.proto, in package o: a
  // message M with the extension range 100 to 199 and no oneof, and an
  // extension e of M whose oneof_index is 3.
  inspect(
    read(
      b"\x0a\x2b\x0a\x07\x6f\x2e\x70\x72\x6f\x74\x6f\x12\x01\x6f\x22\x0a\x0a\x01\x4d\x2a\x05\x08\x64\x10\xc8\x01\x3a\x11\x0a\x01\x65\x12\x04\x2e\x6f\x2e\x4d\x18\x64\x20\x01\x28\x05\x48\x03",
    ),
    content=(
      #|error: the extension o.e is in oneof 3, but an extension cannot be in a oneof
    ),
  )
  // Nor one that its message has, for an extension declared in a message.
  let known = file_proto("c.proto", package_name="shop", syntax="proto2", body=w => {
    message_field(
      w,
      4,
      message_proto("Order", body=w => {
        message_field(w, 2, field_proto("name", 1, 9, oneof_index=0))
        message_field(
          w,
          5,
          nested(w => {
            varint_field(w, 1, 100)
            varint_field(w, 2, 200)
          }),
        )
        message_field(
          w,
          6,
          field_proto("rank", 100, 5, extendee=".shop.Order", oneof_index=0),
        )
        message_field(w, 8, nested(w => string_field(w, 1, "payer")))
      }),
    )
  })
  inspect(
    read(set_of([known])),
    content=(
      #|error: the extension shop.Order.rank is in oneof 0, but an extension cannot be in a oneof
    ),
  )
}

///|
test "a type that a field, a method or an extension names must be defined in the set, as a message or an enum as its type says" {
  let file = file_proto("a.proto", package_name="shop", body=w => {
    message_field(
      w,
      4,
      message_proto("Order", body=w => {
        message_field(
          w,
          2,
          field_proto("customer", 1, 11, type_name=".shop.Customer"),
        )
        message_field(
          w,
          2,
          field_proto("status", 2, 11, type_name=".shop.Status"),
        )
        message_field(w, 2, field_proto("kind", 3, 14, type_name=".shop.Order"))
        message_field(w, 2, field_proto("line", 4, 0, type_name=".shop.Line"))
        message_field(w, 2, field_proto("note", 5, 0))
        message_field(w, 2, field_proto("total", 6, 11))
        message_field(
          w,
          5,
          nested(w => {
            varint_field(w, 1, 100)
            varint_field(w, 2, 200)
          }),
        )
      }),
    )
    message_field(w, 5, enum_proto("Status", [("UNKNOWN", 0)]))
    message_field(
      w,
      6,
      service_proto("Orders", ".shop.GetRequest", ".shop.Status"),
    )
    message_field(w, 7, field_proto("priority", 100, 5, extendee=".shop.Money"))
    message_field(
      w,
      7,
      field_proto("tag", 101, 11, type_name=".shop.Tag", extendee=".shop.Order"),
    )
  })
  inspect(
    read(set_of([file])),
    content=(
      #|error: the field shop.Order.customer has the type .shop.Customer, which the set does not define as a message
      #|the field shop.Order.status has the type .shop.Status, which the set does not define as a message
      #|the field shop.Order.kind has the type .shop.Order, which the set does not define as an enum
      #|the field shop.Order.line has the type .shop.Line, which the set does not define as a message or an enum
      #|the field shop.Order.note has no type
      #|the field shop.Order.total has the type message, but names no type
      #|the extension shop.priority extends .shop.Money, which the set does not define as a message
      #|the extension shop.tag has the type .shop.Tag, which the set does not define as a message
      #|the method shop.Orders.Get takes .shop.GetRequest, which the set does not define as a message
      #|the method shop.Orders.Get returns .shop.Status, which the set does not define as a message
    ),
  )
}

///|
test "an extension needs a number that its message declares for extensions, and only one extension of a message may use it" {
  let file = file_proto("a.proto", package_name="shop", body=w => {
    message_field(
      w,
      4,
      message_proto("Money", body=w => {
        message_field(
          w,
          5,
          nested(w => {
            varint_field(w, 1, 100)
            varint_field(w, 2, 200)
          }),
        )
      }),
    )
    message_field(w, 7, field_proto("priority", 100, 5, extendee=".shop.Money"))
    message_field(w, 7, field_proto("rank", 100, 5, extendee=".shop.Money"))
    message_field(w, 7, field_proto("note", 200, 9, extendee=".shop.Money"))
  })
  inspect(
    read(set_of([file])),
    content=(
      #|error: the extensions shop.priority and shop.rank extend shop.Money with the same field number 100
      #|the extension shop.note has field number 200, which shop.Money does not declare for extensions
    ),
  )
}

///|
test "names are checked only once every import is in the set, so a missing import gives no other problem" {
  let orders = file_proto(
    "orders.proto",
    package_name="shop",
    dependencies=["common.proto"],
    body=w => {
      message_field(
        w,
        4,
        message_proto("Order", body=w => {
          message_field(
            w,
            2,
            field_proto("total", 1, 11, type_name=".shop.Money"),
          )
        }),
      )
    },
  )
  inspect(
    read(set_of([orders])),
    content=(
      #|error: orders.proto imports common.proto, which is not in the set; build the set with protoc --include_imports, or with buf build
    ),
  )
}
