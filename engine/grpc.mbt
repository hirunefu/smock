// gRPC calls: a call, the method it is made to, and what it gets, a gRPC
// Stub's reply or an answer of smock's own. A call comes into the engine as
// the octets of its message, and its answer leaves ready to frame: messages
// and error details are decoded and encoded here, for the calls the server
// receives and for a rendering alike.

///|
/// A gRPC call as the engine sees it, once the server has checked its head
/// and its framing.
#derive(Debug)
pub(all) struct Call {
  /// The path that names the method called, such as
  /// `/helloworld.Greeter/SayHello`: the exact path of the gRPC Stubs on
  /// the method.
  path : String
  /// The metadata, in the order sent, the values of binary metadata without
  /// their padding.
  metadata : Array[(String, String)]
  /// The request message, in protobuf's binary encoding, without the prefix
  /// that frames it. Empty for a call that is looked up before it arrives.
  message : BytesView
  /// The count of octets the call's DATA frames brought: the size of the
  /// body as received, which the Journal entry records.
  octets : Int32
}

///|
/// The answer to a gRPC call, ready to frame: a gRPC Stub's reply, or an
/// answer of smock's own. Its initial metadata is its plan's `headers`.
#derive(Debug)
pub struct CallAnswer {
  /// The gRPC status it ends with.
  status : @grpc.Status
  /// The text of its `grpc-message`, if it has one, which the server
  /// percent-encodes.
  message : String?
  /// Its trailing metadata, after the status and the message, such as the
  /// `smock-near-miss` field of a call that no Stub matched.
  trailers : ReadOnlyArray[(String, String)]
  /// Whose answer it is, with what only such an answer has.
  kind : AnswerKind
}

///|
/// The answer to a gRPC call, by kind: a call gets a message or an error,
/// never both, from a Stub or from smock.
#derive(Debug)
pub enum AnswerKind {
  /// A Stub's reply that ends with `OK`: its message, in protobuf's binary
  /// encoding, and as JSON, as written or rendered, which a rendering shows,
  /// empty without a `json`.
  Reply(message~ : Bytes, json~ : Bytes)
  /// A Stub's error, with any other status: the value of its
  /// `grpc-status-details-bin`, when it has details, which is
  /// google.rpc.Status, in protobuf's binary encoding, in standard base64
  /// without padding, as the octets of its ASCII; and the details, each an
  /// Any in ProtoJSON, as written or rendered, which a rendering shows.
  Error(details~ : Bytes?, json~ : ReadOnlyArray[Json])
  /// smock's own answer, with a status other than `OK`: the UNIMPLEMENTED of
  /// a call that no Stub matched, or smock's own failure when the Stub that
  /// matched could not serve its content. It carries nothing the Stub wrote,
  /// so it is sent as it is, never replaced by the INTERNAL of a reply too
  /// large to send. `unfit` is the Stub's reply that it replaces, as
  /// INTERNAL, when the reply's message or a detail does not fit its type.
  Own(unfit~ : UnfitReply?)
}

///|
/// A gRPC Stub's reply whose message, or one of whose error details, does
/// not fit its type.
#derive(Debug)
pub struct UnfitReply {
  /// The status that the reply was to end with. The call's Journal entry has
  /// it until the answer in the reply's place is sent, since a call that
  /// ends before, as when its client cancels it, is recorded as its Stub's
  /// reply planned it.
  planned : @grpc.Status
  /// The value at fault, and what is wrong with it, which the entry records
  /// once the answer is sent.
  error : TemplateError
}

///|
/// The gRPC status that the Journal entry of a call has from its plan: its
/// answer's, or that of the reply that the answer replaces (`UnfitReply`).
/// `None` for an HTTP request.
fn ResponsePlan::planned_grpc_status(self : ResponsePlan) -> @grpc.Status? {
  match self.body {
    Grpc({ kind: Own(unfit=Some({ planned, .. })), .. }) => Some(planned)
    Grpc({ status, .. }) => Some(status)
    Bytes(_) | Events(_) => None
  }
}

///|
/// A unary method that gRPC calls are made to, with the Descriptor set that
/// has it: the set served, also for an Ephemeral Stub that was added under
/// another.
priv struct CalledMethod {
  set : @protobuf.DescriptorSet
  rpc : @protobuf.MethodDescriptor
}

///|
/// The method that a gRPC call to `path`, which `mock` answers, is made to:
/// `None` when no Mock answers it, or the Mock's set, if it has one, has no
/// unary method at `path`.
fn CalledMethod::find(
  mock : @definitions.Mock?,
  path : String,
) -> CalledMethod? {
  guard mock is Some({ descriptor_set: Some(set), .. }) &&
    set.unary_method(path) is Some(rpc) else {
    return None
  }
  Some({ set, rpc, })
}

///|
/// The JSON of `message`, a message in protobuf's binary encoding, read with
/// the method's input type: what the Stubs see as the body of a call.
///
/// Raises `DecodeError` when the message does not parse, when it holds a
/// value smock cannot print, or when it is or holds a message of a type that
/// smock does not decode, such as one of an editions file; `TooLarge` when
/// its JSON takes more than `limit` octets as it is printed; and
/// `TooManyValues` when the JSON holds more values than a message of its
/// size may print.
fn CalledMethod::decode_message(
  self : CalledMethod,
  message : BytesView,
  limit : Int32,
) -> Bytes raise @protobuf.DecodeError {
  @protobuf.decode_json(self.set, self.set.input_of(self.rpc), message, limit~)
}

///|
/// A gRPC call with what it is made to, as the definition set served says
/// when `Engine::find_call` looks it up: which Mock answers it, and whether a
/// gRPC Stub can match it.
pub struct FoundCall {
  /// The call as it was looked up.
  call : Call
  /// The Mock that answers the call: the Mock whose Hosts include its Host,
  /// else the Default Mock. `None` when neither answers. It is the engine's
  /// own, not a copy: do not change what it holds.
  mock : @definitions.Mock?
  /// The call's Host, normalised, if it has one.
  priv host : String?
  /// The Mock that lists the Host, if one does.
  priv listing : @definitions.Mock?
  /// The method the call is made to, as `CalledMethod::find` gives it.
  priv called : CalledMethod?
}

///|
/// Looks up what `call` is made to in the snapshot served. `authority`, when
/// given, is the call's Host, as `handle` takes it.
pub fn Engine::find_call(
  self : Engine,
  call : Call,
  authority? : String,
) -> FoundCall {
  let host = host_of(call.path, call.metadata, authority)
  let listing = self.mock_listing(host)
  let mock = self.mock_answering(listing)
  { call, mock, host, listing, called: CalledMethod::find(mock, call.path), }
}

///|
/// Whether a gRPC Stub can match the call, by its method: whether a Mock
/// answers it whose Descriptor set has a unary method at its path. Any other
/// call gets UNIMPLEMENTED, whatever its message.
pub fn FoundCall::is_served(self : FoundCall) -> Bool {
  self.called is Some(_)
}

///|
/// The value of smock's own `Smock-Mock` field on an answer to the call that
/// no Stub gives, such as a built-in service's: the Mock's name and
/// `via=default` when the Default Mock answers the call, as `handle_call`
/// adds it to every answer of the Default Mock, and `None` otherwise.
pub fn FoundCall::default_mock_field(self : FoundCall) -> String? {
  match resolution_of(self.listing, self.mock) {
    ViaDefault(name) => Some(via_default(name))
    ByHost(_) | NoMock => None
  }
}

///|
/// Decides the answer to `found`, a gRPC call, as `handle` decides the
/// response to a request, with the same `session`, `now` and `rand`. The
/// caller has looked it up since the last reload. The Stubs and the Journal
/// see the call as a POST to its path over HTTP/2, with its metadata as
/// headers and its message, decoded into JSON, as the body.
///
/// A call is matched only against the Mock's gRPC Stubs on its method: the
/// Session's Ephemeral gRPC Stubs, in their order, then those of the
/// Definition files, in matching order. Its Near miss is chosen among every
/// gRPC Stub of the Mock, the Session's Ephemeral gRPC Stubs first. An
/// Ephemeral gRPC Stub whose method a reload took away answers no call. A
/// call that none matches is planned UNIMPLEMENTED, with a fixed message
/// that says why and its Near miss in a trailer, never with the Mock's
/// `noMatch`, and so is a call whose Host reaches no Mock. The message of a
/// call that no Stub can match, since its Mock has no unary method at its
/// path, is not read.
///
/// Raises what `CalledMethod::decode_message` raises, with `--body-limit` as
/// the limit, for a message that does not decode. Nothing is decided for
/// such a call then: no Stub is tried, no number is drawn, and it has no
/// Journal entry. The server refuses it.
pub fn Engine::handle_call(
  self : Engine,
  found : FoundCall,
  session~ : String?,
  now~ : Int64,
  rand~ : @prng.Generator,
) -> Outcome raise @protobuf.DecodeError {
  let { call, called, host, listing, .. } = found
  let body = match called {
    Some(called) => called.decode_message(call.message, self.body_limit)
    None => b""
  }
  let request = {
    meth: "POST",
    target: call.path,
    version: "HTTP/2",
    headers: call.metadata,
    body,
  }
  self.answer(
    request,
    GrpcCall(called),
    host,
    listing,
    session,
    body_size=call.octets,
    now~,
    rand~,
  )
}

///|
/// The plan of a gRPC Stub's reply: its initial metadata as the headers, and
/// its message and error details encoded.
impl Reply for @definitions.GrpcResponse with fn plan(
  self,
  incoming,
  context,
  mock,
  store,
  index,
  now~,
  draw~,
) {
  guard incoming.kind is GrpcCall(Some(called)) else {
    abort("a gRPC Stub answers a call to a method of its Mock's set")
  }
  // Room for the Smock-Mock field the Default Mock adds.
  let room = 1
  match self.content {
    Written({ headers, json, encoded, grpc, }) =>
      called.reply(written_headers(headers, room~), json, encoded, grpc, index)
    Templated(templates) => {
      let context = response_context(
        context,
        incoming,
        mock,
        store,
        now~,
        draw~,
        reads_variables=self.reads_variables,
        reads_data=self.reads_data,
      )
      let headers = Array(capacity=templates.headers.length() + room)
      let (json, grpc) = templates.render(context, headers)
      called.reply(headers, json, None, grpc, index)
    }
  }
}

///|
/// The plan of a gRPC Stub's reply to a call to the method: the initial
/// metadata `headers`, the message `json`, as JSON, encoded as `encoded` if
/// it is, and the end that `ending` gives, without which it ends with `OK`.
/// `index` is the index of the response among the Stub's `responses`, or
/// `None` for its `response`.
///
/// A message or a detail that does not fit its type gets INTERNAL `template
/// failed` in the reply's place, with a template error at the JSON Pointer of
/// the value at fault, in the reply's `json` or its `grpc/details`.
fn CalledMethod::reply(
  self : CalledMethod,
  headers : Array[(String, String)],
  json : Bytes,
  encoded : @definitions.EncodedMessage?,
  ending : @definitions.GrpcEnding?,
  index : Int32?,
) -> ResponsePlan {
  let ending = ending.unwrap_or(@definitions.ends_ok)
  let status = ending.status
  // The files give no `json` with an error, and no details with `OK`.
  let kind : AnswerKind = if status is Ok {
    let message = self.encode_message(json, encoded) catch {
      EncodeError(pointer~, message~) =>
        return unfit_answer(status, index, "/json" + pointer, message)
    }
    Reply(message~, json~)
  } else {
    let details = self.encode_details(ending) catch {
      EncodeError(pointer~, message~) =>
        return unfit_answer(status, index, "/grpc/details" + pointer, message)
    }
    Error(details~, json=ending.details)
  }
  call_plan(headers, {
    status,
    message: ending.message,
    trailers: ending.trailers,
    kind,
  })
}

///|
/// The reply message `json`, as JSON, encoded with the method's output type:
/// an empty `json` is an empty message. A reply as written was encoded as
/// `encoded` when the files were loaded, with the type that the method had
/// then, which is this one unless the Stub outlived a reload; any other is
/// encoded here.
///
/// Raises `EncodeError`, at the JSON Pointer of the value at fault, when the
/// message does not fit the type, and at the whole message when it nests
/// deeper than 1024 levels, the most the JSON parser reads: smock wrote the
/// JSON, so nothing else keeps it from being read.
fn CalledMethod::encode_message(
  self : CalledMethod,
  json : Bytes,
  encoded : @definitions.EncodedMessage?,
) -> Bytes raise @protobuf.EncodeError {
  let output = self.set.output_of(self.rpc)
  if encoded is Some(encoded) && physical_equal(encoded.output, output) {
    return encoded.message
  }
  if json.length() == 0 {
    return b""
  }
  let value = @json.parse(@utf8.decode(json)) catch {
    _ =>
      raise EncodeError(
        pointer="",
        message="the rendered reply nests deeper than 1024 levels, the most smock reads",
      )
  }
  self.set.encode_json(output, value)
}

///|
/// The value of `grpc-status-details-bin` for an error that ends as `ending`
/// says: google.rpc.Status, with its status, its message and its details.
/// `None` without details. Details as written were encoded when the files
/// were loaded, with the set served then, which is this one unless the Stub
/// outlived a reload; any others are encoded here.
///
/// Raises `EncodeError`, at the JSON Pointer of the value at fault from the
/// details, when a detail is not an Any of a type of the set.
fn CalledMethod::encode_details(
  self : CalledMethod,
  ending : @definitions.GrpcEnding,
) -> Bytes? raise @protobuf.EncodeError {
  if ending.details.is_empty() {
    return None
  }
  if ending.encoded_status is Some(encoded) &&
    physical_equal(encoded.set, self.set) {
    return Some(encoded.value)
  }
  let status = self.set.encode_status(
    ending.status.code(),
    ending.message.unwrap_or(""),
    ending.details.exact_view(),
  )
  Some(@utf8.encode(@base64.encode(status, padding=false)))
}

///|
/// The plan of a call's answer, with the initial metadata `headers`: gRPC
/// sends every answer with the HTTP status 200. It has no delay and no
/// Fault, as `Reply::plan` says.
fn call_plan(
  headers : Array[(String, String)],
  answer : CallAnswer,
) -> ResponsePlan {
  { status: 200, headers, body: Grpc(answer), delay_ms: 0, fault: None, }
}

///|
/// The plan of smock's own answer to a gRPC call, in place of a Stub's
/// reply: the gRPC status `status`, other than `OK`, with the fixed ASCII
/// `message`, such as `template failed`, and the trailers `trailers`. It has
/// no initial metadata, so the server sends it as Trailers-Only.
fn own_answer(
  status : @grpc.Status,
  message : String,
  trailers~ : ReadOnlyArray[(String, String)] = [],
  unfit? : UnfitReply,
) -> ResponsePlan {
  // Room for the Smock-Mock field the Default Mock adds.
  call_plan(Array(capacity=1), {
    status,
    message: Some(message),
    trailers,
    kind: Own(unfit~),
  })
}

///|
/// The plan of smock's own INTERNAL `template failed` in place of a reply
/// that was to end with `planned`, and that does not fit its types: `message`
/// says why, at `pointer` within the response at `index` of the Stub's
/// `responses`, or within its `response`.
fn unfit_answer(
  planned : @grpc.Status,
  index : Int32?,
  pointer : String,
  message : String,
) -> ResponsePlan {
  own_answer(Internal, template_failed_message, unfit={
    planned,
    error: { at: response_pointer(index) + pointer, message, },
  })
}

///|
/// The JSON Pointer, within its Stub, of the response that the Stub's pick
/// chose: that element of its `responses`, or its `response` when `index` is
/// `None`.
pub fn response_pointer(index : Int32?) -> String {
  match index {
    Some(index) => "/responses/\{index}"
    None => "/response"
  }
}

///|
/// INTERNAL, with what went wrong. The Journal entry's `templateError` or
/// `dataError` says why.
impl Reply for @definitions.GrpcResponse with fn content_failed(_stub, failure) {
  own_answer(Internal, failure.error())
}

///|
/// RESOURCE_EXHAUSTED, as gRPC names a lack of resources.
impl Reply for @definitions.GrpcResponse with fn state_limit_reached(
  _stub,
  _message,
) {
  own_answer(ResourceExhausted, "state limit reached")
}

///|
/// The call the sample stands for when it renders a gRPC Stub on `called`,
/// `stub` by its ID: the sample's method, path, query and header fields,
/// each value of binary metadata, whose name ends with `-bin`, without its
/// padding, as a call's (`@grpc.unpadded_elements`), and as the body the
/// request message that the sample's body gives as JSON. The message is
/// checked against the method's input type and normalised as a gRPC Stub's
/// `json` condition is when the files load (`@definitions.sample_message`),
/// then encoded and decoded as a call's message is, so the body is the JSON
/// text that a call carrying it hands the Stubs: every field without
/// presence that it leaves out is there at its default. An empty body is the
/// empty message.
///
/// Raises `InvalidSampleMessage` when the body is not JSON, is not a
/// message of the input type, or is one whose JSON passes `body_limit`
/// octets once decoded, or holds more values than a message of its
/// encoded size may print, as a call's would be refused.
fn SampleRequest::call_request(
  self : SampleRequest,
  stub : String,
  called : CalledMethod,
  body_limit : Int32,
) -> Request raise RenderFailure {
  let { set, rpc, } = called
  let input = set.input_of(rpc)
  let refused = (pointer : String, message : String) => {
    InvalidSampleMessage(stub~, input=input.full_name, problems=[
      { file: "", pointer, message, },
    ])
  }
  let json = if self.body == "" {
    Json::object(Map([]))
  } else {
    @json.parse(self.body) catch {
      _ => raise refused("", "is not JSON")
    }
  }
  let normalised = match @definitions.sample_message(set, input, json) {
    Ok(normalised) => normalised
    Err(problems) =>
      raise InvalidSampleMessage(stub~, input=input.full_name, problems~)
  }
  let encoded = set.encode_json(input, normalised) catch {
    EncodeError(pointer~, message~) => raise refused(pointer, message)
  }
  let body = called.decode_message(encoded, body_limit) catch {
    TooLarge(limit~) =>
      raise refused(
        "",
        "takes more than \{limit} octets as JSON once decoded, the body limit of a call's message (--body-limit)",
      )
    TooManyValues(limit~) =>
      raise refused(
        "",
        "encodes to \{encoded.length()} octets and holds more than \{limit} values as JSON once decoded, the most for a call's message of that size",
      )
    DecodeError(message~, ..) => raise refused("", message)
  }
  let request = self.to_request()
  let headers = request.headers
  for i in 0..<headers.length() {
    let (name, value) = headers[i]
    if @grpc.is_binary_name(name.to_lower()) {
      headers[i] = (name, @grpc.unpadded_elements(value))
    }
  }
  { ..request, headers, body, }
}
