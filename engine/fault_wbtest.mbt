// Which pairs of draws Marsaglia's polar method keeps, at the bounds of its
// condition, with numbers alone: no known seed draws a pair whose `s` is
// exactly 0 or exactly 1, so no test reaches them through a delay.

///|
test "the polar method keeps a pair only when its s is above 0 and below 1" {
  // Source: the polar method's condition, as the English Wikipedia's
  // article "Marsaglia polar method" states it in its lead, which cites
  // G. Marsaglia and T. A. Bray, "A Convenient Method for Generating
  // Normal Variables", SIAM Review 6(3), 260-264 (1964): it chooses
  // "random points (x, y) in the square -1 < x < 1, -1 < y < 1 until
  // 0 < s = x^2 + y^2 < 1" (the article's minus signs and squares are
  // written here in ASCII). So a pair whose s is 0 or 1 is drawn
  // again, and a pair whose s is the smallest Double above 0 or the
  // largest Double below 1 is kept. A white-box test of a private
  // function's own result is the exception that the maintainer granted for
  // this condition on 2026-12-17 (the fifty-eighth round of #275's
  // answers, point 14, #333).
  //
  // In IEEE 754's binary64, the smallest Double above 0 is 2^-1074, whose
  // bits are 1, and the largest below 1 is 1 - 2^-53, whose bits are
  // 0x3FEFFFFFFFFFFFFF.
  let above_0 = 0x0000000000000001L.reinterpret_as_double()
  let below_1 = 0x3FEFFFFFFFFFFFFFL.reinterpret_as_double()
  inspect(polar_keeps(0.0), content="false")
  inspect(polar_keeps(above_0), content="true")
  inspect(polar_keeps(below_1), content="true")
  inspect(polar_keeps(1.0), content="false")
}
