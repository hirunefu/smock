// Tests of the arithmetic helpers through the template package's public
// interface. The arithmetic is exact in decimal and uses integers only, so
// they run on native and on wasm-gc and give the same output on both.

///|
test "add, subtract and multiply are exact in decimal" {
  inspect(
    [
      rendered(
        "${add(0.1, 0.2)} ${add(1.50, 1)} ${add(-2, -3)} ${add(-1.25, 1.25)}",
      ),
      rendered("${subtract(1, 0.9)} ${subtract(0.1, 0.3)} ${subtract(-1, -1)}"),
      rendered(
        "${multiply(19.99, 3)} ${multiply(-0.5, 0.5)} ${multiply(1.1, 1.1)} ${multiply(0, -3)}",
      ),
      rendered("${multiply(123456789, 987654321)}"),
      rendered_json(
        "{ \"total\": \"${add(multiply(2, 3), subtract(0, 0.5))}\" }",
      ),
      // Sums that carry into the digit before: template-helpers.md,
      // "Arithmetic": `add(a, b)` is "`a + b` ... exact", and "A result
      // is a number, written as a plain decimal with no exponent and no
      // trailing zeros".
      rendered(
        "${add(5, 5)} ${add(0.5, 0.5)} ${add(9.99, 0.01)} ${add(-0.75, -0.25)}",
      ),
      // Differences that borrow where a digit 0 takes away 1: `subtract(a,
      // b)` is "`a - b` ... exact" (template-helpers.md, "Arithmetic").
      rendered(
        "${subtract(10, 1)} ${subtract(1, 0.01)} ${subtract(100, 0.5)} ${add(-10, 1)}",
      ),
    ].join("\n"),
    content=(
      #|0.3 2.5 -5 0
      #|0.1 -0.2 0
      #|59.97 -0.25 1.21 0
      #|121932631112635269
      #|{"total":5.5}
      #|10 1 10 -1
      #|9 0.99 99.5 -9
    ),
  )
}

///|
test "divide rounds half to even at 10 decimal places, and a zero divisor is a render error" {
  inspect(
    [
      rendered(
        "${divide(10, 3)} ${divide(2, 3)} ${divide(1, 4)} ${divide(-10, 4)} ${divide(0, 5)}",
      ),
      rendered(
        "${divide(1, 2048)} ${divide(3, 2048)} ${divide(-3, 2048)} ${divide(5, 2048)}",
      ),
      rendered(
        "${divide(0.00000000005, 1)} ${divide(0.00000000015, 1)} ${divide(0.00000000025, -1)}",
      ),
      rendered(
        "${multiply(divide(1, 3), 3)} ${divide(0.1, 0.000000000000000001)}",
      ),
      rendered("${divide(5, 0)}"),
      rendered("${divide(5, '0.00')}"),
      rendered("${divide(100000000000000000, 0.1)}"),
      rendered("${divide('999999999999999999.99999999995', 1)}"),
      // A quotient of exactly 10^35, with no other digit: "Numbers have at
      // most 18 digits before the point" and "A result beyond them is an
      // error too" (template-helpers.md, "Arithmetic").
      // The words of `divide(): the result has more than 18 digits before
      // the point`, here as in the lines above, are the code's, which the
      // maintainer confirmed as the code has them on 2026-12-17 (the
      // fifty-ninth round of #275's answers, point 38, #332).
      rendered("${divide(100000000000000000, 0.000000000000000001)}"),
      // A divisor with a digit at 10^17, the first of the 18 before the
      // point: `divide(a, b)` is "`a ÷ b`, rounded half to even at 10
      // decimal places" (template-helpers.md, "Arithmetic"), and
      // 3 × 10^17 ÷ 1.5 × 10^17 is 2.
      rendered("${divide(300000000000000000, 150000000000000000)}"),
      // A quotient below 1 by such a divisor: all of 10^17, with its digit
      // at 10^17, is left over for the decimal places, and
      // 10^17 ÷ (1.5 × 10^17) is 2/3, so 0.6666666667 at 10 decimal
      // places, half to even (`divide`, template-helpers.md,
      // "Arithmetic").
      rendered("${divide(100000000000000000, 150000000000000000)}"),
      // A divisor whose one digit is at 10^17 is not 0: `divide(a, b)`
      // takes "numbers; `b` not 0", and 3 × 10^17 ÷ (2 × 10^17) is 1.5
      // (template-helpers.md, "Arithmetic").
      rendered("${divide(300000000000000000, 200000000000000000)}"),
    ].join("\n"),
    content=(
      #|3.3333333333 0.6666666667 0.25 -2.5 0
      #|0.0004882812 0.0014648438 -0.0014648438 0.0024414062
      #|0 0.0000000002 -0.0000000002
      #|0.9999999999 100000000000000000
      #|error at /response/body: divide(): argument 2, the divisor, is zero
      #|error at /response/body: divide(): argument 2, the divisor, is zero
      #|error at /response/body: divide(): the result has more than 18 digits before the point
      #|error at /response/body: divide(): the result has more than 18 digits before the point
      #|error at /response/body: divide(): the result has more than 18 digits before the point
      #|2
      #|0.6666666667
      #|1.5
    ),
  )
}

///|
test "modulo is the remainder of division truncated toward zero, with the sign of the dividend, as JavaScript's %" {
  inspect(
    [
      rendered(
        "${modulo(7, 3)} ${modulo(-7, 3)} ${modulo(7, -3)} ${modulo(-7, -3)}",
      ),
      rendered(
        "${modulo(5.5, 2)} ${modulo(-5.5, 2)} ${modulo(0.3, 0.1)} ${modulo(1, 0.3)}",
      ),
      rendered(
        "${modulo(6, 3)} ${modulo(-6, 3)} ${modulo(2, 5)} ${modulo(-2, 5)}",
      ),
      rendered("${modulo(5, 0)}"),
      // A divisor with a digit at 10^17, the first of the 18 before the
      // point: `modulo(a, b)` is "The remainder of `a ÷ b` truncated
      // toward zero" (template-helpers.md, "Arithmetic"), and
      // 3.5 × 10^17 = 2 × 1.5 × 10^17 + 5 × 10^16.
      rendered("${modulo(350000000000000000, 150000000000000000)}"),
      // A remainder with its digit at 10^17: 2.5 × 10^17 =
      // 1 × 1.5 × 10^17 + 10^17, so the remainder is 100000000000000000.
      rendered("${modulo(250000000000000000, 150000000000000000)}"),
    ].join("\n"),
    content=(
      #|1 -1 1 -1
      #|1.5 -1.5 0 0.1
      #|0 0 2 -2
      #|error at /response/body: modulo(): argument 2, the divisor, is zero
      #|50000000000000000
      #|100000000000000000
    ),
  )
}

///|
test "ceil and floor go toward +∞ and −∞, round goes half away from zero, and parseInt truncates toward zero" {
  inspect(
    [
      rendered(
        "${ceil(1.2)} ${ceil(-1.2)} ${ceil(2)} ${ceil(-0.5)} ${ceil(0.000000000000000001)}",
      ),
      rendered("${floor(1.8)} ${floor(-1.2)} ${floor(-2)} ${floor(0.5)}"),
      rendered(
        "${round(2.5)} ${round(-2.5)} ${round(2.4999)} ${round(-0.4)} ${round(0.5)} ${round('1.499999999999999999')}",
      ),
      rendered(
        "${parseInt(12.7)} ${parseInt(-12.7)} ${parseInt('42')} ${parseInt(-0.5)}",
      ),
      rendered("${ceil('999999999999999999.1')}"),
      rendered("${round('-999999999999999999.5')}"),
      rendered(
        "${floor('999999999999999999.5')} ${parseInt('-999999999999999999.9')}",
      ),
      // Away from zero at a last digit of 8, and through digits of 9:
      // `round(x)` is "The nearest integer, half away from zero", and
      // `ceil(x)`, `floor(x)` are "The nearest integer toward +∞, or toward
      // −∞" (template-helpers.md, "Arithmetic").
      rendered(
        "${round(8.5)} ${round(9.5)} ${round(-99.5)} ${ceil(9.1)} ${floor(-9.1)}",
      ),
      // Through 17 digits of 9 to 10^17, the 18th digit before the point,
      // within the bounds: "Numbers have at most 18 digits before the
      // point" (template-helpers.md, "Arithmetic").
      rendered(
        "${round('99999999999999999.5')} ${ceil('99999999999999999.1')} ${floor('-99999999999999999.1')}",
      ),
    ].join("\n"),
    content=(
      #|2 -1 2 0 1
      #|1 -2 -2 0
      #|3 -3 2 0 1 1
      #|12 -12 42 0
      #|error at /response/body: ceil(): the result has more than 18 digits before the point
      #|error at /response/body: round(): the result has more than 18 digits before the point
      #|999999999999999999 -999999999999999999
      #|9 10 -100 10 -10
      #|100000000000000000 100000000000000000 -100000000000000000
    ),
  )
}

///|
test "toFixed rounds half away from zero and writes exactly the places asked for, from 0 to 18" {
  inspect(
    [
      rendered(
        "${toFixed(1.005, 2)} ${toFixed(19.99, 3)} ${toFixed(2.5, 0)} ${toFixed(-2.5, 0)}",
      ),
      rendered(
        "${toFixed(1.45, 1)} ${toFixed(-1.45, 1)} ${toFixed(0, 2)} ${toFixed(-0.001, 2)}",
      ),
      rendered(
        "${toFixed(123, 18)} ${toFixed('0.123456789012345678', 18)} ${toFixed(add(0.1, 0.2), 4)}",
      ),
      rendered_json("{ \"price\": \"${toFixed(19.99, 3)}\" }"),
      rendered("${toFixed('999999999999999999.5', 0)}"),
      rendered("${toFixed(1, 19)}"),
      rendered("${toFixed(1, -1)}"),
      rendered("${toFixed(1, 2.5)}"),
      rendered("${toFixed(1, query.lang)}"),
      rendered("${toFixed(1)}"),
      // Away from zero through digits of 9, across the point: `toFixed(x,
      // places)` is "`x` rounded half away from zero to `places`
      // decimals, and written with exactly that many" (template-helpers.md,
      // "Arithmetic").
      rendered("${toFixed(9.995, 2)} ${toFixed(-0.95, 1)}"),
    ].join("\n"),
    content=(
      #|1.01 19.990 3 -3
      #|1.5 -1.5 0.00 0.00
      #|123.000000000000000000 0.123456789012345678 0.3000
      #|{"price":19.990}
      #|error at /response/body: toFixed(): the result has more than 18 digits before the point
      #|problem at /response/body: template: column 14: toFixed(): argument 2 must be an integer literal from 0 to 18
      #|problem at /response/body: template: column 14: toFixed(): argument 2 must be an integer literal from 0 to 18
      #|problem at /response/body: template: column 14: toFixed(): argument 2 must be an integer literal from 0 to 18
      #|problem at /response/body: template: column 14: toFixed(): argument 2 must be an integer literal from 0 to 18
      #|problem at /response/body: template: column 3: toFixed() takes 2 arguments, not 1
      #|10.00 -1.0
    ),
  )
}

///|
/// A request whose query and body hold numbers, numeric text and other
/// values, for the arithmetic helpers.
let amounts : @template.Input = {
  meth: "POST",
  path: "/",
  query: [
    ("page", "4"),
    ("half", "1.5"),
    ("cents", "0.10"),
    ("exp", "1e3"),
    ("six", "six"),
    ("space", " 1"),
    ("hex", "0x10"),
    ("empty", ""),
    ("long", "1000000000000000000"),
    ("precise", "1e-19"),
  ],
  headers: [],
  body: @utf8.encode(
    (
      #|{ "price": 19.99, "qty": 3, "tiny": 1e-7, "big": 123456789012345678,
      #|  "huge": 1e21, "flag": true, "none": null, "list": [1], "object": {} }
    ),
  ),
}

///|
test "a numeric argument is a number, taken as smock writes it, or a string that is a JSON number, taken as its own text" {
  inspect(
    [
      rendered(
        "${add('0.10', 1)} ${add(query.cents, 1)} ${add(query.page ?? 1, 1)} ${add(query.missing ?? 1, 1)}",
        input=amounts,
      ),
      rendered(
        "${multiply(body.price, body.qty)} ${add(query.half, query.page)} ${add(query.exp, 0)} ${add(body.tiny, 0)}",
        input=amounts,
      ),
      rendered("${add(query.missing, 1) ?? 'none'}", input=amounts),
      rendered("${add(query.missing, 1)}", input=amounts),
      rendered("${add(query.six, 1)}", input=amounts),
      rendered("${add(query.space, 1)}", input=amounts),
      rendered("${add(1, query.hex)}", input=amounts),
      rendered("${add(query.empty, 1)}", input=amounts),
      rendered("${round(body.flag)}", input=amounts),
      rendered("${round(body.none)}", input=amounts),
      rendered("${round(body.list)}", input=amounts),
      rendered("${round(body.object)}", input=amounts),
    ].join("\n"),
    content=(
      #|1.1 1.1 5 2
      #|59.97 5.5 1000 0.0000001
      #|none
      #|error at /response/body: query.missing is missing
      #|error at /response/body: add(): argument 1 must be a number, or a string that is one, not "six"
      #|error at /response/body: add(): argument 1 must be a number, or a string that is one, not " 1"
      #|error at /response/body: add(): argument 2 must be a number, or a string that is one, not "0x10"
      #|error at /response/body: add(): argument 1 must be a number, or a string that is one, not ""
      #|error at /response/body: round(): argument 1 must be a number, or a string that is one, not true
      #|error at /response/body: round(): argument 1 must be a number, or a string that is one, not null
      #|error at /response/body: round(): argument 1 must be a number, or a string that is one, not an array
      #|error at /response/body: round(): argument 1 must be a number, or a string that is one, not an object
    ),
  )
}

///|
test "a number literal is taken as written, with every digit a float would lose, by each arithmetic helper; elsewhere it is still written as its float" {
  inspect(
    [
      rendered(
        "${add(0.123456789012345678, 0)} ${subtract(0.123456789012345678, 0)} ${multiply(0.123456789012345678, 1)}",
      ),
      rendered(
        "${divide(123456789012345678.9, 1)} ${modulo(12345678901234567.5, 10)} ${toFixed(0.123456789012345678, 18)}",
      ),
      rendered(
        "${ceil(12345678901234566.5)} ${floor(12345678901234567.5)} ${round(12345678901234567.4)} ${parseInt(12345678901234567.9)}",
      ),
      rendered(
        "${add(query.missing ?? 0.123456789012345678, 0)} ${add(999999999999999999.9, 0)} ${add(1.50, 1e3)}",
      ),
      rendered(
        "${0.123456789012345678} ${concat(0.123456789012345678, '')} ${add(len(concat(0.123456789012345678, '')), 0)}",
      ),
      rendered_json(
        "{ \"sum\": \"${add(0.123456789012345678, 0)}\", \"literal\": \"${0.123456789012345678}\" }",
      ),
      rendered("${add(0.12345678901234567891, 0)}"),
      rendered("${add(1, query.missing ?? 1234567890123456789.5)}"),
      rendered("${toFixed(1, 2.0000000000000000001)}"),
      // 10^-400 taken as written is no integer, though its float is 0:
      // template-helpers.md, "Arithmetic", gives `places` as "an integer
      // literal from 0 to 18", and "A number literal in an argument is
      // taken as written, with every digit, even those a 64-bit float
      // would lose".
      // The words of `toFixed(): argument 2 must be an integer literal
      // from 0 to 18`, here as in the line above, are the code's, which
      // the maintainer confirmed as the code has them on 2026-12-17 (the
      // fifty-ninth round of #275's answers, point 38, #332).
      rendered("${toFixed(1, 1e-400)}"),
    ].join("\n"),
    content=(
      #|0.123456789012345678 0.123456789012345678 0.123456789012345678
      #|123456789012345678.9 7.5 0.123456789012345678
      #|12345678901234567 12345678901234567 12345678901234567 12345678901234567
      #|0.123456789012345678 999999999999999999.9 1001.5
      #|0.12345678901234568 0.12345678901234568 19
      #|{"sum":0.123456789012345678,"literal":0.12345678901234568}
      #|problem at /response/body: template: column 7: add(): argument 1 must have at most 18 digits before the point and 18 after, not 0.12345678901234567891
      #|problem at /response/body: template: column 10: add(): argument 2 must have at most 18 digits before the point and 18 after, not 1234567890123456789.5
      #|problem at /response/body: template: column 14: toFixed(): argument 2 must be an integer literal from 0 to 18
      #|problem at /response/body: template: column 14: toFixed(): argument 2 must be an integer literal from 0 to 18
    ),
  )
}

///|
test "a wrong argument count, or a literal that is not numeric, is a load error" {
  inspect(
    [
      rendered("${add(1)}"),
      rendered("${multiply(1, 2, 3)}"),
      rendered("${ceil(1, 2)}"),
      rendered("${parseInt()}"),
      rendered("${add('abc', 1)}"),
      rendered("${subtract(1, true)}"),
      rendered("${floor(null)}"),
      rendered("${divide(query.page ?? 'x', 1)}"),
      rendered("${modulo(1, ' 2')}"),
      // The number of toFixed, its first argument, as any other helper's:
      // template-helpers.md, "How helpers read their arguments": "A literal
      // of the wrong kind ... is an error when the files are loaded".
      // The words of `<helper>(): argument N must be a number, or a string
      // that is one, not <value>`, here as in the lines above, are the
      // code's, which the maintainer confirmed as the code has them on
      // 2026-12-17 (the fifty-ninth round of #275's answers, point 38,
      // #332).
      rendered("${toFixed('abc', 2)}"),
    ].join("\n"),
    content=(
      #|problem at /response/body: template: column 3: add() takes 2 arguments, not 1
      #|problem at /response/body: template: column 3: multiply() takes 2 arguments, not 3
      #|problem at /response/body: template: column 3: ceil() takes 1 argument, not 2
      #|problem at /response/body: template: column 3: parseInt() takes 1 argument, not 0
      #|problem at /response/body: template: column 7: add(): argument 1 must be a number, or a string that is one, not "abc"
      #|problem at /response/body: template: column 15: subtract(): argument 2 must be a number, or a string that is one, not true
      #|problem at /response/body: template: column 9: floor(): argument 1 must be a number, or a string that is one, not null
      #|problem at /response/body: template: column 10: divide(): argument 1 must be a number, or a string that is one, not "x"
      #|problem at /response/body: template: column 13: modulo(): argument 2 must be a number, or a string that is one, not " 2"
      #|problem at /response/body: template: column 11: toFixed(): argument 1 must be a number, or a string that is one, not "abc"
    ),
  )
}

///|
test "inputs and results have at most 18 digits before the point and 18 after, and integers keep every digit" {
  inspect(
    [
      rendered(
        "${add(body.big, 1)} ${multiply(999999999, 999999999)} ${add(9007199254740992, 1)} ${add(9007199254740993, 0)}",
        input=amounts,
      ),
      rendered(
        "${add('999999999999999999', 0)} ${add('-0.000000000000000001', 0)} ${add('1.000000000000000000000', 1)} ${add('0e999999999999', 1)}",
      ),
      rendered(
        "${add('100e-2', 0)} ${add('0.0001e4', 0)} ${add('1E+2', 0)} ${add('-0', 0)} ${add('10000000000000000000000e-22', 0)}",
      ),
      rendered("${multiply('0.000000001', '0.000000001')}"),
      rendered("${add('999999999999999999', 1)}"),
      rendered("${subtract('-999999999999999999', 1)}"),
      rendered("${multiply('1000000000', '1000000000')}"),
      rendered("${multiply('0.000000001', '0.0000000001')}"),
      rendered("${add(query.long, 0)}", input=amounts),
      rendered("${add(1, query.precise)}", input=amounts),
      rendered("${add(body.huge, 0)}", input=amounts),
      rendered("${add('1000000000000000000', 0)}"),
      rendered("${add('0.0000000000000000001', 0)}"),
      rendered("${add('1e18', 0)}"),
      rendered("${add(1000000000000000000, 0)}"),
      rendered("${add(0, 0.0000000000000000001)}"),
      rendered("${round(query.page ?? '1e-19')}"),
      rendered("${add('1e-99999999999999999999', 0)}"),
      // The 18th digit before the point, 10^17, in a difference:
      // template-helpers.md, "Arithmetic": `subtract(a, b)` is "`a - b`
      // ... exact", and "Numbers have at most 18 digits before the point
      // and 18 after. ... Within the bounds, integers keep every digit".
      // So 0 - 10^17 is -100000000000000000 and 1 - 10^17 is
      // -99999999999999999.
      rendered(
        "${subtract(0, 100000000000000000)} ${subtract(1, 100000000000000000)}",
      ),
      // The same digit in the first factor of a product: `multiply(a, b)`
      // is "`a × b`, exact" (template-helpers.md, "Arithmetic"), so
      // 10^17 × 9 is 900000000000000000 and -10^17 × 0.5 is
      // -50000000000000000.
      rendered(
        "${multiply(100000000000000000, 9)} ${multiply(-100000000000000000, 0.5)}",
      ),
      // And in the second factor: 9 × 10^17 is 900000000000000000 and
      // 0.5 × -10^17 is -50000000000000000 (template-helpers.md,
      // "Arithmetic": `multiply(a, b)` is "`a × b`, exact").
      rendered(
        "${multiply(9, 100000000000000000)} ${multiply(0.5, -100000000000000000)}",
      ),
      // A product of exactly 10^35, with no other digit: "A result beyond
      // them is an error too" (template-helpers.md, "Arithmetic").
      // The words of `<helper>(): the result has more than 18 digits
      // before the point` (or `after`), here as in the lines above, are
      // the code's, which the maintainer confirmed as the code has them on
      // 2026-12-17 (the fifty-ninth round of #275's answers, point 38,
      // #332).
      rendered("${multiply('500000000000000000', '200000000000000000')}"),
      // Two factors with 18 digits after the point each, 2^18 × 10^-18
      // and 5^18 × 10^-18, whose exact product, 10^18 × 10^-36, is
      // 10^-18: within the bounds, so not an error (`multiply(a, b)` is
      // "`a × b`, exact", template-helpers.md, "Arithmetic").
      rendered("${multiply(0.000000000000262144, 0.000003814697265625)}"),
    ].join("\n"),
    content=(
      #|123456789012345679 999999998000000001 9007199254740993 9007199254740993
      #|999999999999999999 -0.000000000000000001 2 1
      #|1 1 100 0 1
      #|0.000000000000000001
      #|error at /response/body: add(): the result has more than 18 digits before the point
      #|error at /response/body: subtract(): the result has more than 18 digits before the point
      #|error at /response/body: multiply(): the result has more than 18 digits before the point
      #|error at /response/body: multiply(): the result has more than 18 digits after the point
      #|error at /response/body: add(): argument 1 must have at most 18 digits before the point and 18 after, not "1000000000000000000"
      #|error at /response/body: add(): argument 2 must have at most 18 digits before the point and 18 after, not "1e-19"
      #|error at /response/body: add(): argument 1 must have at most 18 digits before the point and 18 after, not 1e+21
      #|problem at /response/body: template: column 7: add(): argument 1 must have at most 18 digits before the point and 18 after, not "1000000000000000000"
      #|problem at /response/body: template: column 7: add(): argument 1 must have at most 18 digits before the point and 18 after, not "0.0000000000000000001"
      #|problem at /response/body: template: column 7: add(): argument 1 must have at most 18 digits before the point and 18 after, not "1e18"
      #|problem at /response/body: template: column 7: add(): argument 1 must have at most 18 digits before the point and 18 after, not 1000000000000000000
      #|problem at /response/body: template: column 10: add(): argument 2 must have at most 18 digits before the point and 18 after, not 0.0000000000000000001
      #|problem at /response/body: template: column 9: round(): argument 1 must have at most 18 digits before the point and 18 after, not "1e-19"
      #|problem at /response/body: template: column 7: add(): argument 1 must have at most 18 digits before the point and 18 after, not "1e-99999999999999999999"
      #|-100000000000000000 -99999999999999999
      #|900000000000000000 -50000000000000000
      #|900000000000000000 -50000000000000000
      #|error at /response/body: multiply(): the result has more than 18 digits before the point
      #|0.000000000000000001
    ),
  )
}

///|
test "a number with kept text, such as fake.decimal's, is taken as that text; a result is written without its trailing zeros" {
  // Each rendering starts from the same seed, so each draws 1.30.
  inspect(
    [
      rendered("${fake.decimal(1, 2, 2)}"),
      rendered("${add(fake.decimal(1, 2, 2), 0)}"),
      rendered("${toFixed(fake.decimal(1, 2, 2), 3)}"),
      rendered("${multiply(fake.decimal(1, 2, 2), 100)}"),
    ].join("\n"),
    content=(
      #|1.30
      #|1.3
      #|1.300
      #|130
    ),
  )
}

///|
test "a result is a number, which other helpers, steps and conditions take as one" {
  inspect(
    [
      rendered(
        "${padStart('7', add(2, 1), '0')} ${len(concat(multiply(0.5, 3), 'x'))} ${add(1, 2).x ?? 'not an object'}",
      ),
      rendered_json(
        "{ \"$each\": \"range(1, add(1, 2))\", \"as\": \"n\", \"do\": \"${multiply(n, 1.5)}\" }",
      ),
      rendered_json(
        "{ \"$if\": \"add(1, 2) == 3\", \"then\": \"${subtract(3, 1)}\", \"else\": \"no\" }",
      ),
      rendered_json("{ \"n\": \"${parseInt('9007199254740993.5')}\" }"),
      rendered(
        "${json(divide(1, 8))} ${raw(toFixed(1, 2))} ${divide(1, 10000000)} ${add(add(1, 2), 3)}",
      ),
    ].join("\n"),
    content=(
      #|007 4 not an object
      #|[1.5,3,4.5]
      #|2
      #|{"n":9007199254740993}
      #|0.125 1.00 0.0000001 6
    ),
  )
}

///|
test "a result whose kept text has a fraction is not an integer, though its float has none; one whose fraction is only zeros is" {
  inspect(
    [
      rendered("${substr('abcdef', add(1, '0.000000000000000001'))}"),
      rendered("${json(range(1, add(3, '0.000000000000000001')))}"),
      rendered_json(
        "{ \"$each\": \"range(1, add(3, '0.000000000000000001'))\", \"as\": \"n\", \"do\": \"${n}\" }",
      ),
      rendered("${substr('abcdef', toFixed(1, 2))}"),
      rendered("${json(range(1, toFixed(3, 1)))}"),
      rendered("${substr('abcdef', '1.0000000000000000001')}"),
      // A fraction in the first place after the point: 4503599627370496.5,
      // whose float is an integer, since a 64-bit float holds no fraction
      // from 2^52 = 4503599627370496 on. template-helpers.md, "Arithmetic":
      // "Where an integer is taken, a result is the decimal it writes, so
      // one with a fraction is not an integer, however small".
      // The words of `substr(): argument 2 must be an integer, or a string
      // that is one, not <value>`, here as in the first line, are the
      // code's, which the maintainer confirmed as the code has them on
      // 2026-12-17 (the fifty-ninth round of #275's answers, point 38,
      // #332).
      rendered("${substr('abcdef', add(4503599627370496, '0.5'))}"),
    ].join("\n"),
    content=(
      #|error at /response/body: substr(): argument 2 must be an integer, or a string that is one, not 1.000000000000000001
      #|error at /response/body: range() takes integers from -9007199254740991 to 9007199254740991, not 3.000000000000000001
      #|error at /response/json/$each: range() takes integers from -9007199254740991 to 9007199254740991, not 3.000000000000000001
      #|bcdef
      #|[1,2,3]
      #|bcdef
      #|error at /response/body: substr(): argument 2 must be an integer, or a string that is one, not 4503599627370496.5
    ),
  )
}
