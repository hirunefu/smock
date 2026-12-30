// The metadata of a gRPC Stub's reply, initial and trailing: header fields
// under gRPC's rules instead of HTTP's, as written when the files load, and
// as rendered when a call is answered.

///|
/// The rules of the metadata of a gRPC reply, its initial or its trailing
/// metadata. A name is sent in lower case, as HTTP/2 sends it, and a value
/// as written as `metadata_value` gives it. When `templated`, the values
/// are templates, whose rendered values `sent_metadata` checks.
fn metadata_fields(templated~ : Bool) -> FieldRules {
  {
    name_problem: name => metadata_name_problem(name.to_lower()),
    sent: (name, value) => {
      let name = name.to_lower()
      if !templated {
        metadata_value(name, value).map(sent => (name, sent))
      } else if @http1.is_field_value(value) {
        Ok((name, value))
      } else {
        Err(control_characters)
      }
    },
  }
}

///|
/// Why `name`, in lower case, cannot be the name of a field of a gRPC
/// reply's metadata, or `None` when it can: it is outside gRPC's grammar,
/// smock sets it, gRPC reserves it, or HTTP/2 forbids it, since it is
/// specific to an HTTP/1.1 connection.
fn metadata_name_problem(name : String) -> String? {
  if !@grpc.is_metadata_name(name) {
    Some(
      "is not a gRPC metadata name: in lower case, it may hold only 0-9, a-z, _, - and .",
    )
  } else if response_names_set_by_smock.contains(name) {
    Some("is set by smock and cannot be given")
  } else if @grpc.is_reserved_name(name) {
    Some(
      "is reserved by gRPC, which keeps content-type, te and every name starting with grpc- for itself",
    )
  } else if name is ("keep-alive" | "proxy-connection" | "upgrade") {
    Some("is specific to an HTTP/1.1 connection, which HTTP/2 forbids")
  } else {
    None
  }
}

///|
/// The value `text` of the field `name`, in lower case, of a gRPC reply's
/// metadata, as written, as it is sent: as it is, when it holds only
/// characters from 0x20 to 0x7E, or, for a `-bin` field, without its
/// padding, when it is standard base64, padded or not. Otherwise, why it
/// cannot be one.
fn metadata_value(name : String, text : String) -> Result[String, String] {
  if @grpc.is_binary_name(name) {
    match @grpc.unpadded_base64(text) {
      Some(value) => Ok(value.to_owned())
      None =>
        Err(
          "must be standard base64, padded or not: a field whose name ends with -bin is binary",
        )
    }
  } else if @grpc.is_ascii_value(text) {
    Ok(text)
  } else {
    Err(
      "must hold only characters from 0x20 to 0x7E: other values go in a field whose name ends with -bin, in base64",
    )
  }
}

///|
/// `value`, the rendered value of the field `name`, in lower case, of a
/// gRPC reply's metadata, as it is sent: as it is, when it holds only
/// characters from 0x20 to 0x7E, or, for a `-bin` field, without its
/// padding, when it is standard base64, padded or not.
///
/// Raises `RenderError` at `at`, the template's pointer, otherwise: gRPC
/// metadata cannot carry it.
fn sent_metadata(
  name : String,
  value : String,
  at : String,
) -> String raise @template.RenderError {
  if @grpc.is_binary_name(name) {
    guard @grpc.unpadded_base64(value) is Some(unpadded) else {
      raise @template.RenderError(
        at~,
        message="the rendered value is not standard base64, which a field whose name ends with -bin holds",
      )
    }
    return if unpadded.length() == value.length() {
      value
    } else {
      unpadded.to_owned()
    }
  }
  for c in value {
    if c < ' ' || c > '~' {
      let code = c.to_int().to_string(radix=16).to_upper().pad_start(4, '0')
      raise @template.RenderError(
        at~,
        message="the rendered value holds U+\{code}, and gRPC metadata values hold only characters from 0x20 to 0x7E",
      )
    }
  }
  value
}

///|
/// Renders `fields`, the initial or the trailing metadata of a gRPC reply,
/// in `context`, and adds them to `out`, as they are sent.
fn render_metadata(
  fields : ReadOnlyArray[(String, @template.Text)],
  context : @template.Context,
  out : Array[(String, String)],
) -> Unit raise @template.RenderError {
  for i in 0..<fields.length() {
    let (name, text) = fields[i]
    out.push((name, sent_metadata(name, text.render(context), text.pointer)))
  }
}
