///|
/// The pieces of the text that a stream sends, in order: the elements of
/// `chunks`, or the text cut into pieces of `size` code points; none when
/// the reply carries no content.
fn Strings::text_pieces(self : Strings, size : Int32) -> ArrayView[String] {
  match self.chunks {
    _ if !self.has_content() => [][:]
    Some(chunks) => chunks[:]
    None => pieces(self.text, size)[:]
  }
}

///|
/// The pieces of the text that a stream of `declaration` sends, in order:
/// those of `text_pieces` at the declaration's chunk size, up to the cut
/// of its mid-stream error when it declares one. None when the error cuts
/// the text at 0, or when the reply carries no content.
fn Strings::sent_pieces(
  self : Strings,
  declaration : Declaration,
) -> ArrayView[String] {
  if !declaration.sends_text() {
    return no_pieces
  }
  let pieces = self.text_pieces(declaration.chunk_size)
  match declaration.error {
    Some(error) => pieces_before(pieces, error.after)
    None => pieces
  }
}

///|
/// The pieces of a stream that sends no text.
let no_pieces : ArrayView[String] = [][:]

///|
/// The most pieces a stream cuts from one text or one tool call's
/// arguments: one more than fit within `max_reply_bytes`, since every event
/// that carries a piece takes more than 64 bytes as it is sent. A stream
/// that sends that many is over the bound, and so is one cut after them,
/// so the rest of a longer text is never cut.
let max_pieces : Int32 = max_reply_bytes / 64 + 1

///|
/// `text` cut into pieces of `size` code points, the last one shorter. They
/// join to exactly `text` and never split a code point, so each one encodes
/// to valid UTF-8 on its own. Empty text has no piece. Only the first
/// `max_pieces` pieces of a longer text are cut.
fn pieces(text : String, size : Int32) -> Array[String] {
  let out = []
  // A piece holds no more than the text, whatever the size.
  let piece = StringBuilder(
    size_hint=if size < text.length() { size } else { text.length() },
  )
  let mut count = 0
  for c in text {
    piece.write_char(c)
    count += 1
    if count == size {
      out.push(piece.to_string())
      if out.length() == max_pieces {
        return out
      }
      piece.reset()
      count = 0
    }
  }
  if count > 0 {
    out.push(piece.to_string())
  }
  out
}

///|
/// The pieces of `pieces` that a stream cut after `after` code points of
/// its text sends, for an `after` of 1 or more (`Strings::sent_pieces`
/// sends none for 0): those before the cut, an empty one included, and the
/// piece that reaches the cut, ending there. The pieces after it are not
/// sent, empty ones included. When the pieces hold fewer code points, all
/// of them are sent.
fn pieces_before(
  pieces : ArrayView[String],
  after : Int32,
) -> ArrayView[String] {
  let mut left = after
  for i in 0..<pieces.length() {
    let piece = pieces[i]
    let mut held = 0
    for _ in piece {
      held += 1
    }
    if held == left {
      return pieces[:i + 1]
    }
    if held > left {
      // The piece that holds the cut ends there.
      let sent = pieces[:i].to_owned()
      sent.push(first_code_points(piece, left))
      return sent[:]
    }
    left -= held
  }
  pieces
}

///|
/// The first `count` code points of `text`, which holds more.
fn first_code_points(text : String, count : Int32) -> String {
  let out = StringBuilder()
  let mut written = 0
  for c in text {
    if written == count {
      break
    }
    out.write_char(c)
    written += 1
  }
  out.to_string()
}
