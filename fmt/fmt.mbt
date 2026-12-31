///|
/// Thin runtime formatting helpers for `graft-lang/x/fmt`.
///
/// `@fmt.format!`, `@fmt.write!`, `@fmt.println!`, and `@fmt.eprintln!` are
/// provided by the companion macro plugin (`./plugin`) and delegate complex
/// fixed-precision float formatting and `{:#?}` pretty-printing here so call
/// sites stay compact and fast.

///|
let pow10_double : ReadOnlyArray[Double] = [
  1.0, 10.0, 100.0, 1000.0, 10000.0, 100000.0, 1000000.0, 10000000.0, 100000000.0,
  1000000000.0, 10000000000.0, 100000000000.0, 1000000000000.0,
]

///|
let pow10_u64 : ReadOnlyArray[UInt64] = [
  1UL, 10UL, 100UL, 1000UL, 10000UL, 100000UL, 1000000UL, 10000000UL, 100000000UL,
  1000000000UL, 10000000000UL, 100000000000UL, 1000000000000UL,
]

///|
fn write_float_decimal_fallback(
  buf : &Logger,
  abs_v : Double,
  sign : String,
  prec : Int,
  alt_form : Bool,
) -> Unit {
  let raw = abs_v.to_string()
  let mut digs : Array[Int] = []
  let mut seen_dot = false
  let mut dec = 0
  let mut exp = 0
  let mut i = 0
  while i < raw.length() {
    let c = raw.code_unit_at(i).to_int()
    if c == 0x65 || c == 0x45 {
      i += 1
      let mut esign = 1
      if i < raw.length() {
        let sc = raw.code_unit_at(i).to_int()
        if sc == 0x2d {
          esign = -1
          i += 1
        } else if sc == 0x2b {
          i += 1
        }
      }
      while i < raw.length() {
        let dc = raw.code_unit_at(i).to_int()
        if dc >= 0x30 && dc <= 0x39 {
          exp = exp * 10 + (dc - 0x30)
        }
        i += 1
      }
      exp = exp * esign
      break
    } else if c == 0x2e {
      seen_dot = true
    } else if c >= 0x30 && c <= 0x39 {
      let d = c - 0x30
      if digs.is_empty() && d == 0 {
        if seen_dot {
          dec -= 1
        }
      } else {
        digs.push(d)
        if !seen_dot {
          dec += 1
        }
      }
    }
    i += 1
  }
  if digs.is_empty() {
    dec = 0
  } else {
    dec += exp
  }
  let keep = dec + prec
  let mut carry = keep >= 0 && keep < digs.length() && digs[keep] >= 5
  let mut r = keep - 1
  while carry && r >= 0 {
    if r < digs.length() {
      let next_d = digs[r] + 1
      if next_d < 10 {
        digs[r] = next_d
        carry = false
      } else {
        digs[r] = 0
      }
    }
    r -= 1
  }
  if carry {
    digs = [1]
    dec += 1
  }
  if !sign.is_empty() {
    Logger::write_string(buf, sign)
  }
  if dec <= 0 {
    if prec > 0 {
      Logger::write_char(buf, '0')
      Logger::write_char(buf, '.')
      let lz = if 0 - dec < prec { 0 - dec } else { prec }
      for _ in 0..<lz {
        Logger::write_char(buf, '0')
      }
      for k in 0..<(prec - lz) {
        if k < digs.length() {
          Logger::write_char(buf, (digs[k] + 0x30).unsafe_to_char())
        } else {
          Logger::write_char(buf, '0')
        }
      }
    } else if alt_form {
      Logger::write_string(buf, "0.")
    } else {
      Logger::write_char(buf, '0')
    }
  } else {
    for k in 0..<dec {
      if k < digs.length() {
        Logger::write_char(buf, (digs[k] + 0x30).unsafe_to_char())
      } else {
        Logger::write_char(buf, '0')
      }
    }
    if prec > 0 {
      Logger::write_char(buf, '.')
      for k in 0..<prec {
        let di = dec + k
        if di < digs.length() {
          Logger::write_char(buf, (digs[di] + 0x30).unsafe_to_char())
        } else {
          Logger::write_char(buf, '0')
        }
      }
    } else if alt_form {
      Logger::write_char(buf, '.')
    }
  }
}

///|
/// Writes `v` in fixed-point decimal notation with `prec` fractional digits
/// directly into `buf` (`&Logger`) without duplicating formatting loops at
/// every `{:.Nf}` macro call site.
pub fn write_float(
  buf : &Logger,
  v : Double,
  prec : Int,
  plus_sign : Bool,
  alt_form : Bool,
) -> Unit {
  if !v.is_finite() {
    let s = v.to_string()
    if plus_sign && !s.has_prefix("-") && !s.has_prefix("NaN") {
      Logger::write_char(buf, '+')
    }
    Logger::write_string(buf, s)
    return
  }
  let p = if prec < 0 { 0 } else { prec }
  let neg = v < 0.0 || (v == 0.0 && v.reinterpret_as_int64() < 0L)
  let abs_v = v.abs()
  let sign = if neg { "-" } else if plus_sign { "+" } else { "" }
  if p == 0 {
    if abs_v < 9007199254740992.0 {
      if !sign.is_empty() {
        Logger::write_string(buf, sign)
      }
      Show::output(abs_v.round().to_uint64(), buf)
      if alt_form {
        Logger::write_char(buf, '.')
      }
      return
    }
    write_float_decimal_fallback(buf, abs_v, sign, 0, alt_form)
    return
  }
  if p <= 12 && abs_v < 1.0e14 {
    let scaled = (abs_v * pow10_double[p]).round()
    if scaled < 9007199254740992.0 {
      let tot = scaled.to_uint64()
      let div = pow10_u64[p]
      let frac_str = (tot % div).to_string()
      if !sign.is_empty() {
        Logger::write_string(buf, sign)
      }
      Show::output(tot / div, buf)
      Logger::write_char(buf, '.')
      for _ in frac_str.length()..<p {
        Logger::write_char(buf, '0')
      }
      Logger::write_string(buf, frac_str)
      return
    }
  }
  write_float_decimal_fallback(buf, abs_v, sign, p, alt_form)
}

///|
/// Formats `v` in fixed-point decimal notation with `prec` fractional digits.
pub fn format_float(
  v : Double,
  prec : Int,
  plus_sign : Bool,
  alt_form : Bool,
) -> String {
  let buf = StringBuilder(capacity=24)
  write_float(buf, v, prec, plus_sign, alt_form)
  buf.to_string()
}

///|
fn write_indent(buf : &Logger, depth : Int) -> Unit {
  for _ in 0..<(depth * 2) {
    Logger::write_char(buf, ' ')
  }
}

///|
fn is_matching_close(open_cu : Int, close_cu : Int) -> Bool {
  (open_cu == 0x7b && close_cu == 0x7d) ||
  (open_cu == 0x5b && close_cu == 0x5d) ||
  (open_cu == 0x28 && close_cu == 0x29)
}

///|
/// Pretty-prints any `Debug` value in multiline indented `{:#?}` format
/// directly into `buf` (`&Logger`), preserving quoted string/char literals.
pub fn[T : Debug] write_debug_pretty(buf : &Logger, v : T) -> Unit {
  let raw = Debug::to_repr(v).to_string()
  let len = raw.length()
  let mut i = 0
  let mut depth = 0
  let mut in_str = false
  let mut in_chr = false
  let mut esc = false
  while i < len {
    let cu = raw.code_unit_at(i).to_int()
    if in_str || in_chr {
      let ch = match raw.get_char(i) {
        Some(c) => c
        None => cu.unsafe_to_char()
      }
      Logger::write_char(buf, ch)
      if esc {
        esc = false
      } else if cu == 0x5c {
        esc = true
      } else if in_str && cu == 0x22 {
        in_str = false
      } else if in_chr && cu == 0x27 {
        in_chr = false
      }
      i += if ch.to_int() > 0xffff { 2 } else { 1 }
      continue
    }
    if cu == 0x22 {
      in_str = true
      Logger::write_char(buf, '"')
      i += 1
    } else if cu == 0x27 {
      in_chr = true
      Logger::write_char(buf, '\'')
      i += 1
    } else if cu == 0x7b || cu == 0x5b || cu == 0x28 {
      let mut next_i = i + 1
      while next_i < len && is_ascii_ws(raw.code_unit_at(next_i).to_int()) {
        next_i += 1
      }
      if next_i < len && is_matching_close(cu, raw.code_unit_at(next_i).to_int()) {
        Logger::write_char(buf, cu.unsafe_to_char())
        Logger::write_char(buf, raw.code_unit_at(next_i).to_int().unsafe_to_char())
        i = next_i + 1
      } else {
        Logger::write_char(buf, cu.unsafe_to_char())
        depth += 1
        Logger::write_char(buf, '\n')
        write_indent(buf, depth)
        i = next_i
      }
    } else if cu == 0x7d || cu == 0x5d || cu == 0x29 {
      if depth > 0 {
        depth -= 1
      }
      Logger::write_char(buf, '\n')
      write_indent(buf, depth)
      Logger::write_char(buf, cu.unsafe_to_char())
      i += 1
    } else if cu == 0x2c {
      Logger::write_char(buf, ',')
      let mut next_i = i + 1
      while next_i < len && is_ascii_ws(raw.code_unit_at(next_i).to_int()) {
        next_i += 1
      }
      let next_is_close = next_i < len &&
        (
          raw.code_unit_at(next_i).to_int() == 0x7d ||
          raw.code_unit_at(next_i).to_int() == 0x5d ||
          raw.code_unit_at(next_i).to_int() == 0x29
        )
      if depth > 0 && !next_is_close {
        Logger::write_char(buf, '\n')
        write_indent(buf, depth)
      } else if depth == 0 && next_i > i + 1 {
        Logger::write_char(buf, ' ')
      }
      i = next_i
    } else if is_ascii_ws(cu) {
      let mut ws_end = i + 1
      while ws_end < len && is_ascii_ws(raw.code_unit_at(ws_end).to_int()) {
        ws_end += 1
      }
      let before_close = ws_end < len &&
        (
          raw.code_unit_at(ws_end).to_int() == 0x7d ||
          raw.code_unit_at(ws_end).to_int() == 0x5d ||
          raw.code_unit_at(ws_end).to_int() == 0x29
        )
      if before_close {
        i = ws_end
      } else {
        Logger::write_char(buf, cu.unsafe_to_char())
        i += 1
      }
    } else {
      let ch = match raw.get_char(i) {
        Some(c) => c
        None => cu.unsafe_to_char()
      }
      Logger::write_char(buf, ch)
      i += if ch.to_int() > 0xffff { 2 } else { 1 }
    }
  }
}

///|
fn is_ascii_ws(cu : Int) -> Bool {
  cu == 0x20 || cu == 0x09 || cu == 0x0a || cu == 0x0d
}

///|
/// Pretty-prints any `Debug` value in multiline indented `{:#?}` format.
pub fn[T : Debug] format_debug_pretty(v : T) -> String {
  let buf = StringBuilder()
  write_debug_pretty(buf, v)
  buf.to_string()
}
