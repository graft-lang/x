///|
#derive(Debug)
priv struct SampleNode {
  tag : String
  values : Array[Int]
}

///|
test "x/fmt runtime: format_float and write_float edge cases" {
  assert_eq(format_float(3.14159, 2, false, false), "3.14")
  assert_eq(format_float(2.5, 2, true, false), "+2.50")
  assert_eq(format_float(-0.0, 2, false, false), "-0.00")
  assert_eq(format_float(0.0, 0, false, true), "0.")
  assert_eq(format_float(0.0, 0, false, false), "0")
  assert_eq(format_float(1.5, 15, false, false), "1.500000000000000")
  assert_eq(format_float(1.0e20, 2, false, false), "100000000000000000000.00")
  assert_eq(format_float(1.0 / 0.0, 2, true, false), "+Infinity")
  assert_eq(format_float(-1.0 / 0.0, 2, false, false), "-Infinity")
  assert_eq(format_float(-1.0 / 0.0, 2, true, false), "-Infinity")
  assert_eq(format_float(0.0 / 0.0, 2, true, false), "NaN")

  // prec=0 on >= 2^53 (fallback path)
  assert_eq(format_float(9007199254740992.0, 0, false, false), "9007199254740992")
  assert_eq(format_float(9007199254740992.0, 0, false, true), "9007199254740992.")
  assert_eq(format_float(9007199254740994.0, 0, false, false), "9007199254740994")
  assert_eq(format_float(1.0e20, 0, false, false), "100000000000000000000")
  assert_eq(format_float(1.0e20, 0, false, true), "100000000000000000000.")

  // 0.9999... carry-out across both fast path and decimal fallback path
  assert_eq(format_float(0.9999, 2, false, false), "1.00")
  assert_eq(format_float(0.9999999999999999, 15, false, false), "1.000000000000000")
  assert_eq(format_float(0.0999999999999999, 14, false, false), "0.10000000000000")
  assert_eq(format_float(9.999e-14, 13, false, false), "0.0000000000001")
  assert_eq(format_float(0.0, 15, false, false), "0.000000000000000")

  let sb = StringBuilder()
  write_float(sb, -12.345, 2, false, false)
  assert_eq(sb.to_string(), "-12.35")
}

///|
test "x/fmt runtime: format_debug_pretty and write_debug_pretty" {
  let node : SampleNode = { tag: "a, b (c)", values: [1, 2, 3] }
  let pretty = format_debug_pretty(node)
  assert_true(pretty.contains("\n"))
  assert_true(pretty.contains("\"a, b (c)\""))
  assert_true(pretty.contains("[\n"))

  let empty_arr : Array[Int] = []
  assert_eq(format_debug_pretty(empty_arr), "[]")

  // Trailing comma before closing delimiter (e.g. `(1,)`, `[1,]`, `{ a: 1, }`) must not emit blank indented lines
  assert_eq(format_debug_pretty(RawRepr("(1,)")), "(\n  1,\n)")
  assert_eq(
    format_debug_pretty(RawRepr("((1,),)")),
    "(\n  (\n    1,\n  ),\n)",
  )
  assert_eq(format_debug_pretty(RawRepr("[1, 2,]")), "[\n  1,\n  2,\n]")
  assert_eq(format_debug_pretty(RawRepr("{ a: 1, }")), "{\n  a: 1,\n}")
  assert_eq(format_debug_pretty(RawRepr("{ a: 1 }")), "{\n  a: 1\n}")
  assert_eq(
    format_debug_pretty(RawRepr("[\n  100,\n  200,\n]")),
    "[\n  100,\n  200,\n]",
  )
  let big = Array::make(25, 100)
  let big_pretty = format_debug_pretty(big)
  assert_eq(big_pretty.contains("\n  \n"), false)
  assert_eq(big_pretty.contains("\n\n"), false)
  assert_true(big_pretty.has_prefix("[\n  100,\n"))
  assert_true(big_pretty.has_suffix("\n  100,\n]"))
}

///|
priv struct RawRepr(String)

///|
impl Debug for RawRepr with to_repr(self) {
  Repr::literal(self.0)
}

