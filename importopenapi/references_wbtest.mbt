// The array index of a JSON Pointer token. An index of nine digits names an
// item only in an array of more than 100,000,000 items, which no document
// the converter reads holds (it reads at most 64 MiB), and no test could
// build: so these tests read the token's index alone, with numbers.

///|
test "a token of digits without a leading zero gives its index, nine digits included; 0 is the one index that starts with 0" {
  // RFC 6901, section 4: `array-index = %x30 / ( %x31-39 *(%x30-39) )`,
  // "digits ... that represent an unsigned base-10 integer value"; "-" and
  // any other token name no item.
  let tokens = [
    "0", "7", "10", "99", "12345678", "99999999", "100000000", "999999999", "01",
    "00", "000000001", "-", "", "1a", "+1", " 1", "1.0", "１",
  ]
  inspect(
    tokens
    .map(token => {
      let index = match array_index(token) {
        Some(index) => index.to_string()
        None => "none"
      }
      "\{token.escape()}: \{index}"
    })
    .join("\n"),
    content=(
      #|"0": 0
      #|"7": 7
      #|"10": 10
      #|"99": 99
      #|"12345678": 12345678
      #|"99999999": 99999999
      #|"100000000": 100000000
      #|"999999999": 999999999
      #|"01": none
      #|"00": none
      #|"000000001": none
      #|"-": none
      #|"": none
      #|"1a": none
      #|"+1": none
      #|" 1": none
      #|"1.0": none
      #|"１": none
    ),
  )
}
