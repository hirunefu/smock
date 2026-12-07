///|
/// Where target_parts finds the authority, the path and the query of each
/// target, as `authority "…", path "…", query "…"`, or `no authority`.
fn parts_of(targets : Array[String]) -> String {
  let out = []
  for target in targets {
    let parts = @log.target_parts(target)
    if parts.authority < 0 {
      out.push("\{target} => no authority")
    } else {
      let authority = target[parts.authority:parts.path].to_owned()
      let path = target[parts.path:parts.query].to_owned()
      let query = target[parts.query:].to_owned()
      out.push(
        "\{target} => authority \"\{authority}\", path \"\{path}\", query \"\{query}\"",
      )
    }
  }
  out.join("\n")
}

///|
/// RFC 3986 is the source of every row; target_parts' doc comment says the
/// same: a target whose first `://` follows a scheme has its authority right
/// after it, and any other target has none.
///
/// - The examples of RFC 3986, section 1.1.2, and the example of section 3
///   without its fragment, which a request target never carries (RFC 9112,
///   section 3.2). Only a hier-part that starts with `//` holds an
///   authority (section 3), so `mailto:`, `news:`, `tel:` and `urn:` have
///   none.
/// - The authority ends at the first `/`, `?` or `#` after `//`, or at the
///   end (section 3.2), so an empty authority and an empty path are read,
///   and a `/` in the query (section 3.4) does not end the authority.
/// - A scheme is a letter, then letters, digits, `+`, `-` and `.` (section
///   3.1, with RFC 5234's ALPHA, %x41-5A and %x61-7A, and DIGIT, %x30-39):
///   one letter at either end of each range, and a digit at either end of
///   its range, `+`, `-` and `.` after the first letter.
/// - Texts that almost have an authority: `//` after no scheme; a first
///   character that is a digit, `+`, `-` or `.`; after the first letter, a
///   character just outside each of those ranges (`` ` `` and `{` beside the
///   small letters, `@` and `[` beside the capitals, `/` and `:` beside the
///   digits, `*` and `,` beside `+`, `-` and `.`); a scheme and `:` with one
///   `/` (a path-absolute, section 3) or with another character before its
///   `/` (a path-rootless); and an origin-form target whose path holds a URI
///   (RFC 9112, section 3.2.1).
///
/// Each row is what the regular expression of RFC 3986's appendix B reads,
/// with the scheme it finds held to section 3.1's grammar.
test "target_parts finds an authority after a scheme and //, as RFC 3986 writes them, and none in a text that almost has one" {
  let rest = "://example.com/over/there?name=ferret"
  inspect(
    parts_of([
      "ftp://ftp.is.co.za/rfc/rfc1808.txt",
      "http://www.ietf.org/rfc/rfc2396.txt",
      "ldap://[2001:db8::7]/c=GB?objectClass?one",
      "mailto:John.Doe@example.com",
      "news:comp.infosystems.www.servers.unix",
      "tel:+1-816-555-1212",
      "telnet://192.0.2.16:80/",
      "urn:oasis:names:specification:docbook:dtd:xml:4.1.2",
      "foo://example.com:8042/over/there?name=ferret",
      "foo://",
      "foo://example.com?name=/ferret",
      "a\{rest}",
      "z\{rest}",
      "A\{rest}",
      "Z\{rest}",
      "a0\{rest}",
      "a9\{rest}",
      "a+\{rest}",
      "a-\{rest}",
      "a.\{rest}",
      rest,
      "0a\{rest}",
      "+a\{rest}",
      "-a\{rest}",
      ".a\{rest}",
      "a`\{rest}",
      "a{\{rest}",
      "a@\{rest}",
      "a[\{rest}",
      "a/\{rest}",
      "a:\{rest}",
      "a*\{rest}",
      "a,\{rest}",
      "foo:/over/there?name=ferret",
      "foo:0/over/there?name=ferret",
      "/http://example.com/over/there?name=ferret",
    ]),
    content=(
      #|ftp://ftp.is.co.za/rfc/rfc1808.txt => authority "ftp.is.co.za", path "/rfc/rfc1808.txt", query ""
      #|http://www.ietf.org/rfc/rfc2396.txt => authority "www.ietf.org", path "/rfc/rfc2396.txt", query ""
      #|ldap://[2001:db8::7]/c=GB?objectClass?one => authority "[2001:db8::7]", path "/c=GB", query "?objectClass?one"
      #|mailto:John.Doe@example.com => no authority
      #|news:comp.infosystems.www.servers.unix => no authority
      #|tel:+1-816-555-1212 => no authority
      #|telnet://192.0.2.16:80/ => authority "192.0.2.16:80", path "/", query ""
      #|urn:oasis:names:specification:docbook:dtd:xml:4.1.2 => no authority
      #|foo://example.com:8042/over/there?name=ferret => authority "example.com:8042", path "/over/there", query "?name=ferret"
      #|foo:// => authority "", path "", query ""
      #|foo://example.com?name=/ferret => authority "example.com", path "", query "?name=/ferret"
      #|a://example.com/over/there?name=ferret => authority "example.com", path "/over/there", query "?name=ferret"
      #|z://example.com/over/there?name=ferret => authority "example.com", path "/over/there", query "?name=ferret"
      #|A://example.com/over/there?name=ferret => authority "example.com", path "/over/there", query "?name=ferret"
      #|Z://example.com/over/there?name=ferret => authority "example.com", path "/over/there", query "?name=ferret"
      #|a0://example.com/over/there?name=ferret => authority "example.com", path "/over/there", query "?name=ferret"
      #|a9://example.com/over/there?name=ferret => authority "example.com", path "/over/there", query "?name=ferret"
      #|a+://example.com/over/there?name=ferret => authority "example.com", path "/over/there", query "?name=ferret"
      #|a-://example.com/over/there?name=ferret => authority "example.com", path "/over/there", query "?name=ferret"
      #|a.://example.com/over/there?name=ferret => authority "example.com", path "/over/there", query "?name=ferret"
      #|://example.com/over/there?name=ferret => no authority
      #|0a://example.com/over/there?name=ferret => no authority
      #|+a://example.com/over/there?name=ferret => no authority
      #|-a://example.com/over/there?name=ferret => no authority
      #|.a://example.com/over/there?name=ferret => no authority
      #|a`://example.com/over/there?name=ferret => no authority
      #|a{://example.com/over/there?name=ferret => no authority
      #|a@://example.com/over/there?name=ferret => no authority
      #|a[://example.com/over/there?name=ferret => no authority
      #|a/://example.com/over/there?name=ferret => no authority
      #|a:://example.com/over/there?name=ferret => no authority
      #|a*://example.com/over/there?name=ferret => no authority
      #|a,://example.com/over/there?name=ferret => no authority
      #|foo:/over/there?name=ferret => no authority
      #|foo:0/over/there?name=ferret => no authority
      #|/http://example.com/over/there?name=ferret => no authority
    ),
  )
}
