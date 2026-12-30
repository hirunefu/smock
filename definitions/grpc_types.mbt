// The types that gRPC Stubs serve: the checks of a method's input and output
// type, and of an error detail's type, with every type each reaches.

///|
/// The types of a gRPC Stub's method that gRPC Stubs serve, as
/// `File::check_grpc_stub` finds them.
priv struct ServedTypes {
  /// The input type, when it is served: the Stub's `json` condition is
  /// checked against it.
  input : @protobuf.MessageDescriptor?
  /// The output type, when it is served: the Stub's static replies are
  /// encoded with it.
  output : @protobuf.MessageDescriptor?
}

///|
/// Reports at `pointer`, a gRPC Stub's path, what gRPC Stubs do not serve
/// of `output`, the output type of its method, a message of `set`, and of
/// each type it reaches, as `File::check_reaching` says.
/// Returns whether every type it reaches is served.
fn File::check_output(
  self : File,
  pointer : String,
  set : @protobuf.DescriptorSet,
  output : @protobuf.MessageDescriptor,
) -> Bool {
  self.check_reaching(pointer, "output", set, output)
}

///|
/// Reports at `pointer` what gRPC Stubs do not serve of `top`, a message of
/// `set` that a gRPC Stub sends as its `side` type, such as `output` or
/// `detail`, and of each type it reaches through its fields and the
/// extensions that extend it, each once, a map's values included: what
/// `File::check_reached` and `File::check_field` refuse. Every other field
/// is served, groups and the well-known types included, as
/// `File::check_input` words its problems. Returns whether every type it
/// reaches is served.
fn File::check_reaching(
  self : File,
  pointer : String,
  side : String,
  set : @protobuf.DescriptorSet,
  top : @protobuf.MessageDescriptor,
) -> Bool {
  let mut served = true
  let seen : Set[String] = Set([top.full_name])
  let pending = [top]
  while pending.pop() is Some(message) {
    if !self.check_reached(pointer, side, top, message) {
      served = false
      continue
    }
    let reached_types = []
    for field in fields_and_extensions(message) {
      if !self.check_field(pointer, side, top, field, set, seen) {
        served = false
        continue
      }
      // A map field reaches the type of its values.
      let value = match set.message_of(field) {
        Some(entry) if entry.map_entry =>
          entry.find_field_by_number(2).unwrap_or(field)
        _ => field
      }
      if set.message_of(value) is Some(type_) && !seen.contains(type_.full_name) {
        seen.add(type_.full_name)
        reached_types.push(type_)
      }
    }
    // The types this one reaches are checked next, in the order of its
    // fields.
    for i = reached_types.length() - 1; i >= 0; i = i - 1 {
      pending.push(reached_types[i])
    }
  }
  served
}

///|
/// Reports at `pointer`, a gRPC Stub's path or a detail's `@type`, why
/// `message`, `top`, the `side` type of the Stub, such as the input type of
/// its method or the type of a detail, or a message type it reaches, is
/// not served, and returns whether it is, as far as the type itself goes:
/// a type of an editions file, or one that an extension declared in an
/// editions file extends, comes in a later spec; and a MessageSet is not
/// served, since its extensions use another wire form. Its fields and the
/// extensions that extend it are checked by the caller.
fn File::check_reached(
  self : File,
  pointer : String,
  side : String,
  top : @protobuf.MessageDescriptor,
  message : @protobuf.MessageDescriptor,
) -> Bool {
  let reached = message.full_name != top.full_name
  let it = if reached {
    "\{message.full_name}, a type it reaches,"
  } else {
    "it"
  }
  if message.syntax is Editions {
    let defines = if reached {
      "\{message.full_name}, a type it reaches"
    } else {
      "it"
    }
    self.error(
      pointer,
      "the \{side} type \{top.full_name} is not served yet: \{message.file_name}, which defines \{defines}, is an editions file, and editions come in a later spec",
    )
    return false
  }
  if message.message_set_wire_format {
    self.error(
      pointer,
      "the \{side} type \{top.full_name} is not served: \{it} is a MessageSet, whose extensions use another wire form, and smock serves no MessageSet types",
    )
    return false
  }
  for extension in message.extended_by() {
    if extension.syntax is Editions {
      let of = if reached {
        "\{message.full_name}, a type it reaches,"
      } else {
        "it,"
      }
      self.error(
        pointer,
        "the \{side} type \{top.full_name} is not served yet: \{extension.file_name}, which declares \{extension.full_name}, an extension of \{of} is an editions file, and editions come in a later spec",
      )
      return false
    }
  }
  true
}

///|
/// Reports at `pointer`, a gRPC Stub's path or a detail's `@type`, why
/// `field`, a field of `top`, the `side` type of the Stub, or of a message
/// type of `set` it reaches, or an extension that extends one, is not
/// served, and returns whether it is, as far as its kind goes: an enum of
/// an editions file, a map's values included, comes in a later spec. An
/// enum is reported once, as `seen`, the full names of the types reached
/// so far, says.
fn File::check_field(
  self : File,
  pointer : String,
  side : String,
  top : @protobuf.MessageDescriptor,
  field : @protobuf.FieldDescriptor,
  set : @protobuf.DescriptorSet,
  seen : Set[String],
) -> Bool {
  // A map field reaches the type of its values.
  let value = match set.message_of(field) {
    Some(entry) if entry.map_entry =>
      entry.find_field_by_number(2).unwrap_or(field)
    _ => field
  }
  guard set.enum_of(value) is Some(type_) && type_.syntax is Editions else {
    return true
  }
  if !seen.contains(type_.full_name) {
    seen.add(type_.full_name)
    self.error(
      pointer,
      "the \{side} type \{top.full_name} is not served yet: \{type_.file_name}, which defines \{type_.full_name}, a type it reaches, is an editions file, and editions come in a later spec",
    )
  }
  false
}

///|
/// Reports at `pointer`, a gRPC Stub's path, what gRPC Stubs do not serve
/// of `input`, the input type of its method, a message of `set`, and of
/// each type it reaches through its fields and the extensions that extend
/// it, a map's values included, each once: what `File::check_reached` and
/// `File::check_field` refuse. Every other field or extension is served,
/// singular or repeated, a map or in a oneof: one of any scalar type, of an
/// enum, or of a message or a group, which is checked in turn, the
/// well-known types included. Returns whether every type it reaches is
/// served.
fn File::check_input(
  self : File,
  pointer : String,
  set : @protobuf.DescriptorSet,
  input : @protobuf.MessageDescriptor,
) -> Bool {
  let mut served = true
  let seen : Set[String] = Set([input.full_name])
  let pending = [input]
  while pending.pop() is Some(message) {
    if !self.check_reached(pointer, "input", input, message) {
      served = false
      continue
    }
    let reached_types = []
    for field in fields_and_extensions(message) {
      if !self.check_field(pointer, "input", input, field, set, seen) {
        served = false
        continue
      }
      // A map's values are checked as the field's own values are.
      let value = match set.message_of(field) {
        Some(entry) if field.label is Repeated && entry.map_entry =>
          entry.find_field_by_number(2).unwrap_or(field)
        _ => field
      }
      if set.message_of(value) is Some(type_) && !seen.contains(type_.full_name) {
        seen.add(type_.full_name)
        reached_types.push(type_)
      }
    }
    // The types this one reaches are checked next, in the order of its
    // fields.
    for i = reached_types.length() - 1; i >= 0; i = i - 1 {
      pending.push(reached_types[i])
    }
  }
  served
}

///|
/// The fields of `message`, then the extensions of its set that extend it,
/// which a message of the type may hold as it holds its fields.
fn fields_and_extensions(
  message : @protobuf.MessageDescriptor,
) -> Array[@protobuf.FieldDescriptor] {
  let all = []
  for field in message.fields {
    all.push(field)
  }
  for extension in message.extended_by() {
    all.push(extension)
  }
  all
}
