///|
fn make_expr_site(
  name : String,
  raw_args : Array[String],
  macro_alias~ : String = "fmt",
) -> @elab.TermSite {
  let args = raw_args.map(fn(s) { @elab.Syntax::from_raw(s, kind=Expr) })
  Expr(
    macro_alias~,
    name~,
    delim="paren",
    args~,
    raw_body=raw_args.join(", "),
    span=@elab.Span::empty(),
  )
}

///|
fn make_typed_ctx(typed_exprs : Array[(String, @elab.Ty)]) -> @elab.TermCtx {
  let mut next_id = 0
  let lookup = fn(raw : String) -> @elab.Ty? {
    let t = raw.trim().to_owned()
    for p in typed_exprs {
      if p.0 == t {
        return Some(p.1)
      }
    }
    None
  }
  @elab.TermCtx::mock(
    elab_expr=fn(
      stx : @elab.Syntax,
      exp : @elab.Ty?,
    ) -> @elab.ElabExpr {
      let idx = next_id
      next_id += 1
      let ty = match lookup(stx.raw) {
        Some(t) => t
        None => exp.unwrap_or(Prim(Int))
      }
      {
        id: { index: idx, slot_gen: 0, body_gen: 0 },
        ty,
        span: stx.span,
        is_postponed: false,
      }
    },
  )
}

///|
fn norm_code(s : String) -> String {
  let out = StringBuilder()
  let mut pending_space = false
  let mut prev : Char = '\u{0}'
  let mut started = false
  for ch in s {
    if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
      if started {
        pending_space = true
      }
      continue
    }
    if pending_space {
      let drop_space = prev == '(' ||
        prev == '[' ||
        ch == ')' ||
        ch == ']' ||
        ch == ',' ||
        ch == '.' ||
        ch == ';'
      if !drop_space {
        out.write_char(' ')
      }
      pending_space = false
    }
    out.write_char(ch)
    prev = ch
    started = true
  }
  out.to_string()
}

///|
fn unwrap_q(out : @elab.TermOut) -> String raise {
  match out {
    Quoted(quote~, ..) => norm_code(quote.render_debug())
    _ => fail("expected TermOut::Quoted")
  }
}

///|
test "x/fmt/plugin: {:.2f} delegates to thin @fmt.write_float / @fmt.format_float helper" {
  let ctx = make_typed_ctx([("x", Prim(Double))])
  let unpadded = unwrap_q(
    @plugin.elab_format(ctx, make_expr_site("format", ["\"{:.2f}\"", "x"])),
  )
  assert_true(unpadded.contains(".write_float("))
  assert_eq(unpadded.contains("__fraw"), false)

  let padded = unwrap_q(
    @plugin.elab_format(ctx, make_expr_site("format", ["\"{:+08.2f}\"", "x"])),
  )
  assert_true(padded.contains(".format_float("))
  assert_eq(padded.contains("__fraw"), false)
}

///|
test "x/fmt/plugin: {:#?} uses pretty debug helper instead of ignoring alt_form" {
  let ctx = make_typed_ctx([("val", Option(Prim(Int)))])
  let compact = unwrap_q(
    @plugin.elab_format(ctx, make_expr_site("format", ["\"{:?}\"", "val"])),
  )
  assert_true(compact.contains("Debug::to_repr("))
  assert_eq(compact.contains("write_debug_pretty"), false)

  let pretty = unwrap_q(
    @plugin.elab_format(ctx, make_expr_site("format", ["\"{:#?}\"", "val"])),
  )
  assert_true(pretty.contains(".write_debug_pretty("))
}

///|
test "x/fmt/plugin: {expr:s} writes directly to StringBuilder with zero allocation" {
  let ctx = make_typed_ctx(
    [
      ("sb", Named(@elab.TypeRef::new("", "StringBuilder"), [])),
      ("user.name", Prim(String)),
    ],
  )
  let code = unwrap_q(
    @plugin.elab_write(
      ctx,
      make_expr_site("write", ["sb", "\"hello {user.name:s}!\""]),
    ),
  )
  assert_true(code.contains(".write_string(<expr#1>)"))
  assert_eq(code.contains("Show::output"), false)
  assert_eq(code.contains("Logger::write_string"), false)
}

///|
test "x/fmt/plugin: fails eagerly on missing positional arg and unifies inline capture with labeled args" {
  let ctx = make_typed_ctx([("x", Prim(Int)), ("tag", Prim(String))])

  // Missing positional arg fails eagerly before inspecting later specifiers
  let mut missing_pos_failed = false
  try {
    let _ = @plugin.elab_format(
      ctx,
      make_expr_site("format", ["\"{} {:invalid}\""]),
    )
  } catch {
    @elab.ElabFail::Failed(d) =>
      missing_pos_failed = d.message.contains("missing positional argument")
    _ => ()
  }
  assert_true(missing_pos_failed)

  // Inline capture `{tag}` works uniformly alongside labeled args `x=1` (not only `:s`)
  let mixed = unwrap_q(
    @plugin.elab_format(
      ctx,
      make_expr_site("format", ["\"{tag} {x}\"", "x=1"]),
    ),
  )
  assert_true(mixed.contains("write_string"))
}

///|
fn check_all_token_scopes(
  toks : Array[@elab.TokenTree],
  expected : @elab.ScopeId,
) -> Bool {
  for tok in toks {
    match tok {
      Token(scope~, ..) =>
        if scope != expected {
          return false
        }
      Group(inner~, ..) =>
        if !check_all_token_scopes(inner, expected) {
          return false
        }
    }
  }
  true
}

///|
test "x/fmt/plugin: fill chars ', \", {, }, :, +NaN, non-finite zero-pad, and inline scope preservation" {
  let ctx = make_typed_ctx(
    [
      ("s", Prim(String)),
      ("d", Prim(Double)),
      ("Foo::bar(s)", Prim(String)),
    ],
  )
  // Fill characters `'`, `"`, `{`, `}`, `:` must not break placeholder scanning or splitting
  for tpl in [
    "\"{:'<5}\"",
    "\"{:'>5}\"",
    "\"{:^5}\"",
    "\"{:\\\">5}\"",
    "\"{:{^5}\"",
    "\"{:}>5}\"",
    "\"{::>5}\"",
  ] {
    let q = unwrap_q(@plugin.elab_format(ctx, make_expr_site("format", [tpl, "s"])))
    assert_true(q.contains("write_char("))
  }
  let qual_colon = unwrap_q(
    @plugin.elab_format(
      ctx,
      make_expr_site("format", ["\"{Foo::bar(s)::>6}\""]),
    ),
  )
  assert_true(qual_colon.contains("write_char(':')"))

  // `+NaN` guard in FmtDisplay and space-padding for non-finite zero-padded floats
  let plus_disp = unwrap_q(
    @plugin.elab_format(ctx, make_expr_site("format", ["\"{:+}\"", "d"])),
  )
  assert_true(plus_disp.contains("== \"NaN\""))

  let zpad_float = unwrap_q(
    @plugin.elab_format(ctx, make_expr_site("format", ["\"{:012.2f}\"", "d"])),
  )
  assert_true(zpad_float.contains("\"-Infinity\""))
  assert_true(zpad_float.contains("write_char(' ')"))

  // Inline expression tokens preserve tpl_arg.scope recursively
  let custom_scope : @elab.ScopeId = { raw: 77 }
  let raw_tpl = @elab.Syntax::from_raw("\"{foo(bar + 1):>4}\"", kind=Expr)
  let scoped_tpl : @elab.Syntax = { ..raw_tpl, scope: custom_scope }
  let mut saw_inline = false
  let mut scopes_ok = false
  let scope_ctx = @elab.TermCtx::mock(
    elab_expr=fn(stx : @elab.Syntax, _exp : @elab.Ty?) -> @elab.ElabExpr {
      saw_inline = true
      scopes_ok = stx.scope == custom_scope &&
        !stx.tokens.is_empty() &&
        check_all_token_scopes(stx.tokens, custom_scope)
      {
        id: { index: 0, slot_gen: 0, body_gen: 0 },
        ty: Prim(Int),
        span: stx.span,
        is_postponed: false,
      }
    },
  )
  let site : @elab.TermSite = Expr(
    macro_alias="fmt",
    name="format",
    delim="paren",
    args=[scoped_tpl],
    raw_body="\"{foo(bar + 1):>4}\"",
    span=@elab.Span::empty(),
  )
  let _ = @plugin.elab_format(scope_ctx, site)
  assert_true(saw_inline)
  assert_true(scopes_ok)
}


