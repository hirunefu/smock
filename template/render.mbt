// Rendering: the values of expressions for one request, and the output of
// structured templates.

///|
/// A template could not be rendered for a request: a JSON Pointer to the
/// field, within the Stub, and what went wrong. A caller that checks a
/// rule across rendered values, such as the call ids of an LLM reply that
/// must differ, raises it too.
#derive(Debug)
pub(all) suberror RenderError {
  RenderError(at~ : String, message~ : String)
}

///|
/// The request a response is rendered for, as templates see it. Its
/// strings are well-formed UTF-16, as smock's decoders give them: none
/// holds a lone surrogate.
pub(all) struct Input {
  meth : String
  /// The Host the request was sent to, as the client sent it, such as
  /// `Api.Example.com:8080`, or `None` when it has none.
  host : String?
  /// The percent-decoded path without the query, as conditions compare it.
  path : String
  /// The decoded query parameters as (name, value) pairs, in order.
  query : Array[(String, String)]
  /// The header fields as (name, value) pairs, in order: one per field
  /// line.
  headers : Array[(String, String)]
  body : Bytes
}

///|
/// The body parsed as JSON: not parsed yet, parsed, or not JSON.
priv enum ParsedBody {
  NotParsed
  Parsed(Json)
  NotJson
}

///|
/// One rendering for a request, such as its response or the value of a
/// Variable: the request, the time, the random source of the helpers, the
/// Variables it reads, and what the rendering has used of its bounds so
/// far.
pub struct Context {
  priv input : Input
  /// The time of the request, in milliseconds since the Unix epoch.
  priv now : Int64
  /// The delays of the events rendered so far, in milliseconds.
  priv mut elapsed : Int64
  /// What the helpers draw from: the request's helper generator, which
  /// every rendering for the request shares.
  priv rand : @prng.Generator
  /// The loop iterations run so far.
  priv mut iterations : Int32
  /// The bytes of body or events rendered so far.
  priv mut output : Int32
  priv mut body : ParsedBody
  /// The request's cookies, by name, once a template has read one.
  priv mut cookies : Map[String, Array[String]]?
  /// The Variables of the request's Mock and Session that `vars.NAME`
  /// reads, by name, or `None` when there are none. The rendering never
  /// changes them.
  priv vars : Map[String, Json]?
  /// The initial values of the Data buckets of the Stub's Mock that
  /// `data.NAME` reads, by name, or `None` when there are none. The
  /// rendering never changes them.
  priv data : Map[String, Json]?
  /// The copies of those buckets that the request's Session holds, by name,
  /// which `data.NAME` reads in place of their initial values, or `None`
  /// when it holds none. A copy of a bucket that `data` does not name is
  /// never read. The rendering never changes them.
  priv copies : Map[String, Json]?
  /// Whether the rendering is of a Variable's value rather than of a
  /// response, as the messages about its bounds say.
  priv mut of_value : Bool
  /// Whether the output is bounded: that of values as written is not.
  priv bounded : Bool
}

///|
/// What the seed of the helpers' generator is XORed with: a fixed constant,
/// so that the helpers draw from another sequence than the Fault decisions
/// made from the same output.
let helper_mask : UInt64 = 0xA0761D6478BD642FUL

///|
/// The helper generator of a matched request: what the helpers of every
/// rendering for the request draw from. `draw` is the 64-bit output the
/// request took from its Stub's random source; the generator is seeded with
/// it XOR a fixed constant. It is made once per request, and only when
/// something is rendered. Each rendering then draws from it in turn, on
/// from where the one before stopped, so the helpers give what one
/// rendering of them all, in that order, would give.
pub fn helper_generator(draw : UInt64) -> @prng.Generator {
  @prng.Generator(draw ^ helper_mask)
}

///|
/// Starts one rendering for the request `input`, received at `now`
/// (milliseconds since the Unix epoch). The helpers draw from `rand`, the
/// request's `helper_generator`, in the order the template is rendered.
/// `vars` are the Variables `vars.NAME` reads, and `data` the initial
/// values of the Data buckets `data.NAME` reads, each by name: by default,
/// none. `copies` are the copies of those buckets that the request's
/// Session holds, by name, which `data.NAME` reads in place of their
/// initial values: by default, none. The strings in `vars`, `data` and
/// `copies` are well-formed UTF-16 too, as JSON in UTF-8 gives them. The
/// bounds on loop iterations and on output count for this rendering alone.
pub fn Context::new(
  input : Input,
  now~ : Int64,
  rand~ : @prng.Generator,
  vars? : Map[String, Json],
  data? : Map[String, Json],
  copies? : Map[String, Json],
) -> Context {
  {
    input,
    now,
    elapsed: 0L,
    rand,
    iterations: 0,
    output: 0,
    body: NotParsed,
    cookies: None,
    vars,
    data,
    copies,
    of_value: false,
    bounded: true,
  }
}

///|
/// The rendering of values as written, once, when they are loaded: there is
/// no request to read, and no bound on the output.
pub fn Context::as_written() -> Context {
  {
    ..Context::new(
      { meth: "", host: None, path: "", query: [], headers: [], body: b"", },
      now=0L,
      rand=helper_generator(0),
    ),
    bounded: false,
  }
}

///|
/// Starts the next rendering for the same request, once this one is done,
/// such as the response after the values of the Stub's Variables. It reads
/// the Variables `vars`, by default none, and has bounds of its own. It
/// reads the copies of Data buckets `copies` when they are given, such as
/// those the request's writes left, and else the copies this rendering
/// reads. It shares the rest: the request, the time, the helper generator,
/// which goes on from where this rendering stopped, the initial values of
/// the Data buckets, and what this one parsed of the request, so that the
/// body and the cookies are parsed at most once per request.
pub fn Context::next(
  self : Context,
  vars? : Map[String, Json],
  copies? : Map[String, Json],
) -> Context {
  {
    ..self,
    elapsed: 0L,
    iterations: 0,
    output: 0,
    vars,
    copies: if copies is Some(_) {
      copies
    } else {
      self.copies
    },
    of_value: false,
  }
}

///|
/// The request's helper generator, which this rendering draws from, as
/// every rendering for the request does. What the request draws outside
/// its templates, such as the new `uuid` keys of its data writes, draws
/// from it too, on from where the renderings before stopped.
pub fn Context::generator(self : Context) -> @prng.Generator {
  self.rand
}

///|
/// Moves the clock of `now()` and `nowMillis()` on by `ms` milliseconds:
/// the delay of the next event, whose templates then read the time of the
/// request plus the delays of the events up to and including it.
pub fn Context::advance(self : Context, ms : Int32) -> Unit {
  self.elapsed += ms.to_int64()
}

///|
/// The most bytes a rendered body, all the events of a response together,
/// or a rendered value of a Stub's `variables` take: 1 MiB. The engine
/// bounds a Variable set through the Admin API by it too, so that a value
/// has the same bound whichever way it is written.
pub let max_output : Int32 = 1024 * 1024

///|
/// Counts `bytes` more of output, from the field at `at`.
fn Context::count(
  self : Context,
  bytes : Int32,
  at : String,
) -> Unit raise RenderError {
  self.output += bytes
  self.check_output(self.output, at)
}

///|
/// Raises a render error at `at` when `total` bytes of output are more than
/// the bound.
fn Context::check_output(
  self : Context,
  total : Int32,
  at : String,
) -> Unit raise RenderError {
  if self.bounded && total > max_output {
    let what = if self.of_value {
      "the rendered value takes"
    } else {
      "the rendered body or events take"
    }
    raise RenderError(at~, message="\{what} more than 1 MiB")
  }
}

///|
/// How a value is written into a text template.
priv enum Form {
  /// Escaped as the text's kind says.
  Ordinary
  /// Never escaped: `raw(x)`.
  RawText
  /// JSON text, `json(x)`: not escaped again as the content of a JSON
  /// string.
  JsonOutput
}

///|
/// A value, and how a text template writes it.
priv struct Value {
  json : Json
  form : Form
}

///|
/// What an expression gives: a value, or nothing, with the source text of
/// the reference that named nothing.
priv enum Got {
  Present(Value)
  Missing(String)
}

///|
/// A loop in progress: its variable, the current element, and its position.
priv struct Frame {
  name : String
  element : Json
  index : Int32
}

///|
/// The value of `expr`, which a template inserts at `at`: a missing value
/// is a render error here.
fn Context::value(
  self : Context,
  expr : Expr,
  frames : Array[Frame],
  at : String,
) -> Value raise RenderError {
  match self.eval(expr, frames, at) {
    Present(value) => value
    Missing(text) => raise RenderError(at~, message="\{text} is missing")
  }
}

///|
/// What `expr` gives.
fn Context::eval(
  self : Context,
  expr : Expr,
  frames : Array[Frame],
  at : String,
) -> Got raise RenderError {
  let present = (json : Json) => Present({ json, form: Ordinary, })
  match expr {
    Literal(json) => present(json)
    Fallback(alternatives) => {
      let mut last = ""
      for alternative in alternatives {
        match self.eval(alternative, frames, at) {
          Present(value) => return Present(value)
          Missing(text) => last = text
        }
      }
      Missing(last)
    }
    Ref(root, steps, text) =>
      match self.reference(root, steps, frames) {
        Some(json) => present(json)
        None => Missing(text)
      }
    Walk(call, steps, text) =>
      match self.eval(call, frames, at) {
        Present(value) =>
          match walk(value.json, steps) {
            Some(json) => present(json)
            None => Missing(text)
          }
        missing => missing
      }
    Call(helper, args, text) => {
      // The arguments, evaluated in order; a missing one makes the call's
      // value missing too.
      let values = []
      for arg in args {
        match self.eval(arg, frames, at) {
          Present(value) => values.push(value.json)
          Missing(text) => return Missing(text)
        }
      }
      match helper {
        Fake(fake) => present(draw(fake, self.rand))
        Time(time) =>
          match self.time(time, values, at) {
            Some(json) => present(json)
            None => Missing(text)
          }
        Conversion(conversion) => Present(convert(conversion, values, at))
        Strings(string) => present(string_value(string, values, at))
        Encoding(encoding) => present(encoding_value(encoding, values, at))
        Jwt(jwt) =>
          match jwt_value(jwt, values, at) {
            Some(json) => present(json)
            None => Missing(text)
          }
        Arithmetic(arithmetic) =>
          present(arithmetic_value(arithmetic, values, at))
        Find =>
          match find_value(values, at) {
            Some(json) => present(json)
            None => Missing(text)
          }
        Last =>
          match last_value(values, at) {
            Some(json) => present(json)
            None => Missing(text)
          }
      }
    }
  }
}

///|
/// What the reference `root` with `steps` names, or `None` when it names
/// nothing.
fn Context::reference(
  self : Context,
  root : Root,
  steps : Array[Step],
  frames : Array[Frame],
) -> Json? {
  let request = self.input
  match root {
    Method => Some(Json::string(request.meth))
    Host => request.host.map(Json::string)
    BodyText => Some(Json::string(@utf8.decode_lossy(request.body)))
    Env(value) => value
    Variable(name) =>
      match self.vars {
        Some(vars) =>
          match vars.get(name) {
            Some(value) => walk(value, steps)
            None => None
          }
        None => None
      }
    Data(name) =>
      match self.data {
        Some(data) =>
          match data.get(name) {
            Some(initial) => {
              let value = match self.copies {
                Some(copies) =>
                  match copies.get(name) {
                    Some(copy) => copy
                    None => initial
                  }
                None => initial
              }
              walk(value, steps)
            }
            None => None
          }
        None => None
      }
    Path =>
      match steps {
        [Index(n)] => {
          let segments = request.path[1:].split("/").collect()
          if n < segments.length() {
            Some(Json::string(segments[n].to_owned()))
          } else {
            None
          }
        }
        _ => Some(Json::string(request.path))
      }
    Query =>
      match steps {
        [Name(name)] =>
          request.query
          .iter()
          .find_first(parameter => parameter.0 == name)
          .map(parameter => Json::string(parameter.1))
        _ => None
      }
    Header =>
      match steps {
        [Name(name)] =>
          header_values(request.headers, name).iter().head().map(Json::string)
        _ => None
      }
    Cookie =>
      match steps {
        [Name(name)] =>
          match self.cookie_values(name) {
            Some(values) => Some(Json::string(values[0]))
            None => None
          }
        _ => None
      }
    Body =>
      match self.parsed_body() {
        Some(json) => walk(json, steps)
        None => None
      }
    LoopIndex =>
      frames.last().map(frame => Json::number(frame.index.to_double()))
    LoopVar(name) => {
      for i = frames.length() - 1; i >= 0; i = i - 1 {
        if frames[i].name == name {
          return walk(frames[i].element, steps)
        }
      }
      None
    }
  }
}

///|
/// The values of the header fields named `name`, compared
/// case-insensitively, in order.
fn header_values(
  headers : Array[(String, String)],
  name : String,
) -> Array[String] {
  let lower = name.to_lower()
  headers.filter(h => h.0.to_lower() == lower).map(h => h.1)
}

///|
/// The values of the cookie named `name`, in order, or `None` when the
/// request has none. The cookies are read from the request at most once,
/// when a template first reads one.
fn Context::cookie_values(self : Context, name : String) -> Array[String]? {
  match self.cookies {
    Some(cookies) => cookies.get(name)
    None => {
      let cookies = @cookies.parse(self.input.headers)
      self.cookies = Some(cookies)
      cookies.get(name)
    }
  }
}

///|
/// What `steps` lead to from `json`, or `None` when they lead nowhere.
fn walk(json : Json, steps : Array[Step]) -> Json? {
  let mut at = json
  for step in steps {
    match (step, at) {
      (Name(name), Object(members)) =>
        match members.get(name) {
          Some(value) => at = value
          None => return None
        }
      (Index(i), Array(items)) if i < items.length() => at = items[i]
      _ => return None
    }
  }
  Some(at)
}

///|
/// The body parsed as JSON, or `None` when it is not JSON in UTF-8. It is
/// parsed at most once.
fn Context::parsed_body(self : Context) -> Json? {
  match self.body {
    Parsed(json) => return Some(json)
    NotJson => return None
    NotParsed => ()
  }
  self.body = try @json.parse(@utf8.decode(self.input.body)) catch {
    _ => NotJson
  } noraise {
    json => Parsed(json)
  }
  self.parsed_body()
}

///|
/// The JSON number `text`, if it is one: exactly JSON's number syntax, with
/// nothing around it.
fn number_of(text : String) -> Json? {
  let chars = text.iter().collect()
  let parser = {
    chars,
    i: 0,
    scope: {
      vars: [],
      in_loop: false,
      text: false,
      env: no_env,
      buckets: no_buckets,
      reads_vars: Ref(false),
      reads_data: Ref(false),
    },
  }
  let number = parser.number() catch { _ => return None }
  if parser.i == chars.length() {
    Some(number)
  } else {
    None
  }
}

///|
/// `json` for a message: a string, a number, `true`, `false` or `null` as
/// JSON, and an object or an array by its kind.
fn described(json : Json) -> String {
  match json {
    Object(_) | Array(_) => kind_of(json)
    _ => compact_json(json)
  }
}

///|
/// What kind of JSON value `json` is, for a message.
fn kind_of(json : Json) -> String {
  match json {
    Object(_) => "an object"
    Array(_) => "an array"
    String(_) => "a string"
    Number(_) => "a number"
    True | False => "a boolean"
    Null => "null"
  }
}

///|
/// The elements a `$each` over `expr` walks: an array, or every value of a
/// query parameter, a header or a cookie, none when it is absent. `Err`
/// gives the source text of the reference that names nothing.
fn Context::elements(
  self : Context,
  expr : Expr,
  frames : Array[Frame],
  at : String,
) -> Result[Array[Json], String] raise RenderError {
  match expr {
    Ref(Query, [Name(name)], _) =>
      Ok(
        self.input.query
        .filter(parameter => parameter.0 == name)
        .map(parameter => Json::string(parameter.1)),
      )
    Ref(Header, [Name(name)], _) =>
      Ok(header_values(self.input.headers, name).map(Json::string))
    Ref(Cookie, [Name(name)], _) =>
      match self.cookie_values(name) {
        Some(values) => Ok(values.map(Json::string))
        None => Ok([])
      }
    Fallback(alternatives) => {
      let mut last = ""
      for alternative in alternatives {
        match self.elements(alternative, frames, at) {
          Ok(elements) => return Ok(elements)
          Err(text) => last = text
        }
      }
      Err(last)
    }
    _ =>
      match self.eval(expr, frames, at) {
        Present({ json: Array(items), .. }) => Ok(items)
        Present({ json, .. }) =>
          raise RenderError(
            at~,
            message="$each walks an array, not \{kind_of(json)}",
          )
        Missing(text) => Err(text)
      }
  }
}

///|
/// Whether the condition holds. A missing value is never an error here: it
/// is false, and equals no literal.
fn Context::holds(
  self : Context,
  cond : Cond,
  frames : Array[Frame],
  at : String,
) -> Bool raise RenderError {
  let value = match self.eval(cond.expr, frames, at) {
    Present(value) => Some(value.json)
    Missing(_) => None
  }
  let base = match (cond.compare, value) {
    (None, Some(Null | False)) | (None, None) => false
    (None, Some(_)) => true
    (Some((equal, _)), None) => !equal
    (Some((equal, literal)), Some(json)) => same_scalar(json, literal) == equal
  }
  base != cond.negated
}

///|
/// Whether `json` equals the literal `literal`: strings exactly, numbers by
/// value, as `same_number` finds them, and a string never equals a number.
fn same_scalar(json : Json, literal : Json) -> Bool {
  match (json, literal) {
    (String(a), String(b)) => a == b
    (Number(a, repr=a_text), Number(b, repr=b_text)) =>
      same_number(a, a_text, b, b_text)
    (True, True) | (False, False) | (Null, Null) => true
    _ => false
  }
}

///|
/// Follows `$if`s from `node`: the node that gives the value, or `None`
/// when a false condition without `else` leaves it out.
fn Context::resolve(
  self : Context,
  node : Node,
  frames : Array[Frame],
) -> Node? raise RenderError {
  let mut node = node
  while node is If(cond, then, otherwise, at) {
    if self.holds(cond, frames, at) {
      node = then
    } else {
      match otherwise {
        Some(otherwise) => node = otherwise
        None => return None
      }
    }
  }
  Some(node)
}

///|
/// Writes `node`, which is not a `$if`, as compact JSON: every caller
/// gives it a node that Context::resolve gave. `start` is the output
/// counted before `out`.
fn Context::write_node(
  self : Context,
  out : @buffer.Buffer,
  node : Node,
  frames : Array[Frame],
  start : Int32,
) -> Unit raise RenderError {
  match node {
    Static(json) => write_json(out, json)
    Single(expr, at) => {
      write_json(out, self.value(expr, frames, at).json)
      self.check_output(start + out.length(), at)
    }
    Interpolated(parts, at) => {
      let text = StringBuilder()
      for part in parts {
        match part {
          Verbatim(literal) => text.write_string(literal)
          Insert(expr) =>
            text.write_string(
              as_text(self.value(expr, frames, at).json, at, text=false),
            )
        }
      }
      write_json(out, Json::string(text.to_string()))
      self.check_output(start + out.length(), at)
    }
    Members(members) => {
      out.write_byte(b'{')
      let mut first = true
      for entry in members {
        guard self.resolve(entry.1, frames) is Some(value) else { continue }
        if !first {
          out.write_byte(b',')
        }
        first = false
        write_json(out, Json::string(entry.0))
        out.write_byte(b':')
        self.write_node(out, value, frames, start)
      }
      out.write_byte(b'}')
    }
    Elements(elements) => {
      out.write_byte(b'[')
      let mut first = true
      for element in elements {
        guard self.resolve(element, frames) is Some(value) else { continue }
        if !first {
          out.write_byte(b',')
        }
        first = false
        self.write_node(out, value, frames, start)
      }
      out.write_byte(b']')
    }
    Each(expr, name, body, at) => {
      let items = match self.elements(expr, frames, at) {
        Ok(items) => items
        Err(text) => raise RenderError(at~, message="\{text} is missing")
      }
      out.write_byte(b'[')
      let mut first = true
      for index, element in items {
        self.iterations += 1
        if self.iterations > max_iterations {
          let what = if self.of_value { "value" } else { "response" }
          raise RenderError(
            at~,
            message="the loops of one \{what} run at most \{max_iterations} iterations",
          )
        }
        let inner = [..frames, { name, element, index, }]
        guard self.resolve(body, inner) is Some(value) else { continue }
        if !first {
          out.write_byte(b',')
        }
        first = false
        self.write_node(out, value, inner, start)
      }
      out.write_byte(b']')
    }
    If(_, _, _, _) => abort("a $if is resolved before it is written")
  }
}
