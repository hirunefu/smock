// The answers to a request that no Stub matched, with its Near miss, and to
// one that no Mock answers: the 404 of an HTTP request, or what the Mock's
// `noMatch` gives, and the UNIMPLEMENTED of a gRPC call.

///|
/// The answer to the request `incoming`, which `mock` answers and no Stub
/// matched, and whose Near miss is `near_miss`.
fn no_stub(
  mock : @definitions.Mock,
  near_miss : NearMiss?,
  incoming : Incoming,
) -> ResponsePlan {
  match incoming.kind {
    HttpRequest => no_match(mock, near_miss)
    GrpcCall =>
      grpc_unimplemented(
        unmatched_call(mock, incoming.request.target),
        near_miss,
      )
  }
}

///|
/// The response of `mock` when no Stub matches: its `noMatch.headers` after
/// smock's Content-Type, and the Near miss, if any, in the
/// `Smock-Near-Miss` header.
fn no_match(mock : @definitions.Mock, near_miss : NearMiss?) -> ResponsePlan {
  let given = mock.no_match_headers
  // Room for the Near miss and the Smock-Mock field the Default Mock adds.
  let headers = Array(capacity=given.length() + 3)
  headers.push(("Content-Type", "application/json"))
  for i in 0..<given.length() {
    headers.push(given[i])
  }
  if near_miss is Some(near_miss) {
    headers.push(("Smock-Near-Miss", near_miss.header_value()))
  }
  {
    status: mock.no_match_status,
    headers,
    body: Bytes(b"{\"error\":\"no Stub matched\"}"),
    delay_ms: 0,
    fault: None,
    grpc: None,
  }
}

///|
/// The fixed message of the UNIMPLEMENTED answer to a gRPC call to `path`
/// that `mock` answers and that no gRPC Stub matched: why the call can
/// reach no gRPC Stub, when the Mock has no Descriptor set, or the set no
/// method at `path`, or the method streams, and `no Stub matched`
/// otherwise. The server answers the first three as soon as the call's
/// HEADERS arrive.
fn unmatched_call(mock : @definitions.Mock, path : String) -> String {
  guard mock.descriptor_set is Some(set) else {
    return "the Mock has no Descriptor set"
  }
  guard set.find_method(path) is Some(rpc) else { return "unknown method" }
  if rpc.is_unary() {
    "no Stub matched"
  } else {
    "streaming methods are not served yet"
  }
}

///|
/// The response to a gRPC call that no gRPC Stub matches: Trailers-Only
/// UNIMPLEMENTED with the fixed message `message`, such as `no Stub
/// matched`, and the Near miss, if any, in the `smock-near-miss` trailer,
/// in the form of the `Smock-Near-Miss` header. Its HTTP status is 200, as
/// gRPC sends every answer. The Mock's `noMatch` applies to HTTP requests
/// only, so neither its status nor its headers reach the call.
fn grpc_unimplemented(message : String, near_miss : NearMiss?) -> ResponsePlan {
  {
    status: 200,
    // Room for the Smock-Mock field the Default Mock adds.
    headers: Array(capacity=1),
    body: Bytes(b""),
    delay_ms: 0,
    fault: None,
    grpc: Some({
      status: Unimplemented,
      message: Some(message),
      trailers: match near_miss {
        Some(near_miss) => [("smock-near-miss", near_miss.header_value())]
        None => []
      },
      encoded: None,
      details: [],
      encoded_status: None,
      own: true,
    }),
  }
}

///|
/// The response to the request `incoming`, whose Host, normalised as `host`,
/// no Mock of `snapshot` lists, when there is no Default Mock: 404 with the
/// Hosts the Mocks declare, normalised. A gRPC call gets UNIMPLEMENTED in
/// gRPC's form.
fn no_mock(
  host : String?,
  snapshot : @definitions.Snapshot,
  incoming : Incoming,
) -> ResponsePlan {
  if incoming.kind is GrpcCall {
    return grpc_unimplemented("no Mock for this Host", None)
  }
  let body : Json = {
    "error": "no Mock for this Host",
    "host": host.map_or(Json::null(), host => Json::string(host)),
    "acceptedHosts": Json::array(
      snapshot.hosts().map(host => Json::string(host)),
    ),
  }
  {
    status: 404,
    headers: [("Content-Type", "application/json")],
    body: Bytes(@utf8.encode(body.stringify())),
    delay_ms: 0,
    fault: None,
    grpc: None,
  }
}
