// The mapping from a parsed HTTP/1.1 request onto the engine's, with its
// header fields decoded.

///|
/// The engine's view of a parsed request, with its header fields `headers`
/// as `decoded_headers` decodes them.
fn to_engine_request(
  request : @http1.Request,
  headers : Array[(String, String)],
) -> @engine.Request {
  {
    meth: request.meth,
    target: request.target,
    version: match request.version {
      Http10 => "HTTP/1.0"
      Http11 => "HTTP/1.1"
    },
    headers,
    body: request.body,
  }
}

///|
/// The header fields of the requests of one connection, HTTP/1.1's
/// (`DecodedHeaders`) or HTTP/2's (`DecodedFields`), decoded. A field that
/// a request sends as the request before it did keeps what was decoded,
/// HTTP/1.1's value or HTTP/2's name and value: a field a client sends
/// with every request is decoded once per connection.
priv struct DecodeCache[F] {
  /// The fields of the request decoded last, by their place in it.
  fields : Array[F]
  /// Each of them, decoded.
  decoded : Array[(String, String)]
}

///|
/// The header fields of an HTTP/1.1 connection's requests, decoded as
/// `decoded_headers` decodes them. The parser gives a request the very
/// field of the request before it when the field is sent again the same.
type DecodedHeaders = DecodeCache[@http1.Header]

///|
fn[F] DecodeCache::new() -> DecodeCache[F] {
  { fields: [], decoded: [], }
}

///|
/// The header fields of `request`, decoded.
fn DecodedHeaders::of(
  self : DecodedHeaders,
  request : @http1.Request,
) -> Array[(String, String)] {
  let headers = request.headers
  let out = Array(capacity=headers.length())
  for i in 0..<headers.length() {
    let header = headers[i]
    if i < self.fields.length() && physical_equal(header, self.fields[i]) {
      out.push(self.decoded[i])
      continue
    }
    let field = (header.name, header_text(header.value))
    if i < self.fields.length() {
      self.fields[i] = header
      self.decoded[i] = field
    } else {
      self.fields.push(header)
      self.decoded.push(field)
    }
    out.push(field)
  }
  self.keep(headers.length(), placeholder=no_header)
  out
}

///|
/// Keeps the fields of the request decoded last, of `count` fields, and
/// lets go of those past them, which a longer request before left, with
/// `placeholder` in their places: the connection holds one request's
/// fields at most, which `--header-size-limit` bounds, rather than the last
/// field each place ever held.
fn[F] DecodeCache::keep(
  self : DecodeCache[F],
  count : Int32,
  placeholder~ : F,
) -> Unit {
  drop_past(self.fields, count, placeholder~)
  drop_past(self.decoded, count, placeholder=no_text)
}

///|
/// Drops the elements of `array` past its first `count`. A truncated array
/// still holds them in its buffer until they are overwritten, so they are
/// overwritten with `placeholder`.
fn[T] drop_past(array : Array[T], count : Int32, placeholder~ : T) -> Unit {
  if count < array.length() {
    array.truncate(count)
    array.release_unused(placeholder~)
  }
}

///|
/// What the places past the header fields kept hold: nothing.
let no_header : @http1.Header = { name: "", value: b"", }

///|
/// What the places past the decoded fields kept hold: nothing.
let no_text : (String, String) = ("", "")

///|
/// The header fields of `request`, with their values decoded as
/// `header_text` decodes them.
fn decoded_headers(request : @http1.Request) -> Array[(String, String)] {
  request.headers.map(header => (header.name, header_text(header.value)))
}
