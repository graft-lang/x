///|
fn make_expr_site(name : String, raw_args : Array[String]) -> @elab.TermSite {
  let args = raw_args.map(fn(s) { @elab.Syntax::from_raw(s, kind=Expr) })
  Expr(
    macro_alias="phf",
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
fn expect_fail_contains(
  f : () -> @elab.TermOut raise @elab.ElabFail,
  needle : String,
) -> Bool {
  try {
    let _ = f()
    false
  } catch {
    @elab.ElabFail::Failed(d) => d.message.contains(needle)
    _ => false
  }
}

///|
test "x/phf/plugin: rejects lowercase ident, missing/duplicate wildcard, mixed keys, paren dupes" {
  let ctx = make_typed_ctx([("code", Prim(Int)), ("key", Prim(String))])

  // Lowercase identifier catch-all rejected
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site("static_map", ["code", "{ my_const => 1, 200 => 2, _ => 0 }"]),
        )
      },
      "lowercase identifier",
    ),
  )

  // Missing `_ => default` rejected
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site("static_map", ["key", "{ \"GET\" => 1, \"POST\" => 2 }"]),
        )
      },
      "missing fallback wildcard",
    ),
  )

  // Duplicate `_ => ...` rejected
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site(
            "static_map",
            ["key", "{ \"GET\" => 1, _ => 0, _ => 9 }"],
          ),
        )
      },
      "duplicate fallback wildcard",
    ),
  )

  // Mixed string + scalar keys rejected (both orders)
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site("static_map", ["key", "{ \"a\" => 1, 3 => 2, _ => 0 }"]),
        )
      },
      "cannot mix",
    ),
  )
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site("static_map", ["code", "{ 3 => 2, \"a\" => 1, _ => 0 }"]),
        )
      },
      "cannot mix",
    ),
  )

  // Parenthesized duplicate scalar keys rejected
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site("static_map", ["code", "{ (1) => 10, 1 => 20, _ => 0 }"]),
        )
      },
      "duplicate key",
    ),
  )
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site(
            "static_map",
            ["code", "{ (Ok) => 10, Ok => 20, _ => 0 }"],
          ),
        )
      },
      "duplicate key",
    ),
  )

  // Valid scalar map with newline-separated arms + negative literal succeeds
  let ok_out = @plugin.elab_static_map(
    ctx,
    make_expr_site("static_map", ["code", "{\n  200 => 1\n  -1 => 2\n  _ => 0\n}"]),
  )
  match ok_out {
    Quoted(quote~, ..) => {
      let s = quote.render_debug()
      assert_true(s.contains("200 =>"))
      assert_true(s.contains("-1 =>"))
    }
    _ => fail("expected Quoted")
  }
}

///|
test "x/phf/plugin: always elaborates default_stx even for trivial literals" {
  let mut next_id = 0
  let elaborated_raws : Array[String] = []
  let ctx = @elab.TermCtx::mock(
    elab_expr=fn(
      stx : @elab.Syntax,
      exp : @elab.Ty?,
    ) -> @elab.ElabExpr raise @elab.ElabFail {
      let trimmed = stx.raw.trim().to_owned()
      elaborated_raws.push(trimmed)
      if trimmed == "\"bad_default\"" {
        raise @elab.ElabFail::error("type mismatch: expected Int, got String")
      }
      let idx = next_id
      next_id += 1
      {
        id: { index: idx, slot_gen: 0, body_gen: 0 },
        ty: exp.unwrap_or(Prim(Int)),
        span: stx.span,
        is_postponed: false,
      }
    },
  )
  // Trivial default `"bad_default"` MUST be elaborated and rejected!
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site(
            "static_map",
            ["k", "{ \"GET\" => 1, \"POST\" => 2, _ => \"bad_default\" }"],
          ),
        )
      },
      "type mismatch",
    ),
  )
  assert_true(elaborated_raws.contains("\"bad_default\""))
}

///|
test "x/phf/plugin: 32+ string keys emits real compile-time CHD ReadOnlyArray lookup" {
  let ctx = make_typed_ctx([("k", Prim(String))])
  let buf = StringBuilder()
  buf.write_string("{\n")
  for i in 0..<36 {
    buf.write_string("  \"key_\{i}\" => \{i}\n")
  }
  buf.write_string("  _ => -1\n}")
  let out = @plugin.elab_phf(
    ctx,
    make_expr_site("phf", ["k", buf.to_string()]),
  )
  match out {
    Quoted(quote~, detail~, ..) => {
      assert_true(detail.contains("chd"))
      let rendered = quote.render_debug()
      assert_true(rendered.contains("ReadOnlyArray[Int]"))
      assert_true(rendered.contains("ReadOnlyArray[String]"))
      assert_true(rendered.contains("\"key_0\""))
      assert_true(rendered.contains("\"key_35\""))
    }
    _ => fail("expected Quoted")
  }
}

///|
test "x/phf/plugin: unparenthesized arrow-lambda values (comma, semicolon, newline)" {
  let make_recording_ctx = fn(recorded : Array[String]) -> @elab.TermCtx {
    let mut next_id = 0
    @elab.TermCtx::mock(
      elab_expr=fn(
        stx : @elab.Syntax,
        exp : @elab.Ty?,
      ) -> @elab.ElabExpr {
        recorded.push(stx.raw.trim().to_owned())
        let idx = next_id
        next_id += 1
        {
          id: { index: idx, slot_gen: 0, body_gen: 0 },
          ty: exp.unwrap_or(Prim(Int)),
          span: stx.span,
          is_postponed: false,
        }
      },
    )
  }

  // Comma-separated unparenthesized arrow lambdas
  let comma_raws : Array[String] = []
  let comma_out = @plugin.elab_static_map(
    make_recording_ctx(comma_raws),
    make_expr_site(
      "static_map",
      ["op", "{ \"inc\" => x => x + 1, \"dec\" => x => x - 1, _ => x => x }"],
    ),
  )
  assert_true(comma_out is Quoted(..))
  assert_eq(comma_raws, ["op", "x => x + 1", "x => x - 1", "x => x"])

  // Semicolon-separated unparenthesized arrow lambdas
  let semi_raws : Array[String] = []
  let semi_out = @plugin.elab_static_map(
    make_recording_ctx(semi_raws),
    make_expr_site(
      "static_map",
      ["op", "{ \"inc\" => x => x + 1; \"dec\" => x => x - 1; _ => x => x }"],
    ),
  )
  assert_true(semi_out is Quoted(..))
  assert_eq(semi_raws, ["op", "x => x + 1", "x => x - 1", "x => x"])

  // Newline-separated unparenthesized arrow lambdas (including `_ => 0` & multi-line RHS)
  let nl_raws : Array[String] = []
  let nl_table =
    #|{
    #|  "inc" => x => x + 1
    #|  "dec" =>
    #|    x => x - 1
    #|  "zero" => _ => 0
    #|  _ => x => x
    #|}
  let nl_out = @plugin.elab_static_map(
    make_recording_ctx(nl_raws),
    make_expr_site("static_map", ["op", nl_table]),
  )
  assert_true(nl_out is Quoted(..))
  assert_eq(nl_raws, ["op", "x => x + 1", "x => x - 1", "_ => 0", "x => x"])

  // Missing RHS before a newline-separated literal key arm still fails cleanly
  let ctx = make_typed_ctx([("k", Prim(String))])
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site("static_map", ["k", "{\n  \"a\" =>\n  \"b\" => 1\n  _ => 0\n}"]),
        )
      },
      "missing value expression",
    ),
  )
}

///|
test "x/phf/plugin: rejects unary '+' scalar keys, normalizes UInt64 duplicates, and re-zonks inferred_ret" {
  let ctx = make_typed_ctx([("n", Prim(Int)), ("u", Prim(UInt64))])

  // 1. Unary '+' scalar keys rejected cleanly before as_int_lit()
  for bad_table in [
    "{ +1 => 10, _ => 0 }",
    "{ (+1) => 10, _ => 0 }",
    "{ +1.5 => 10, _ => 0 }",
  ] {
    assert_true(
      expect_fail_contains(
        () => {
          @plugin.elab_static_map(
            ctx,
            make_expr_site("static_map", ["n", bad_table]),
          )
        },
        "unary '+'",
      ),
    )
  }

  // 2. UInt64 duplicate normalization above Int64::max
  assert_true(
    expect_fail_contains(
      () => {
        @plugin.elab_static_map(
          ctx,
          make_expr_site(
            "static_map",
            ["u", "{ 18446744073709551615UL => 1, 0xffff_ffff_ffff_ffffUL => 2, _ => 0 }"],
          ),
        )
      },
      "duplicate key",
    ),
  )
  let distinct_u64 = @plugin.elab_static_map(
    ctx,
    make_expr_site(
      "static_map",
      ["u", "{ 18446744073709551615UL => 1, 0x8000_0000_0000_0000UL => 2, _ => 0 }"],
    ),
  )
  assert_true(distinct_u64 is Quoted(..))

  // 3. Re-zonks inferred_ret after elaborating later arms/default (scalar & string paths)
  let run_zonk_check = fn(key_raw : String, table_raw : String) -> Unit raise {
    let ctx_ref : Ref[@elab.TermCtx?] = { val: None }
    let mut next_id = 0
    let zctx = @elab.TermCtx::mock(
      elab_expr=fn(
        stx : @elab.Syntax,
        exp : @elab.Ty?,
      ) -> @elab.ElabExpr raise @elab.ElabFail {
        let idx = next_id
        next_id += 1
        let trimmed = stx.raw.trim().to_owned()
        let ty : @elab.Ty = if trimmed == "k" {
          Prim(String)
        } else if trimmed == "n" {
          Prim(Int)
        } else if trimmed == "None" {
          Option(Meta(id=99))
        } else {
          if exp is Some(e_ty) && ctx_ref.val is Some(c) {
            c.unify(e_ty, Option(Prim(Int)))
          }
          Option(Prim(Int))
        }
        {
          id: { index: idx, slot_gen: 0, body_gen: 0 },
          ty,
          span: stx.span,
          is_postponed: false,
        }
      },
    )
    ctx_ref.val = Some(zctx)
    let out = @plugin.elab_static_map(
      zctx,
      make_expr_site("static_map", [key_raw, table_raw]),
    )
    match out {
      Quoted(ty=Some(Option(Prim(Int))), ..) => ()
      _ => fail("expected re-zonked return type Option(Prim(Int))")
    }
  }
  run_zonk_check("k", "{ \"a\" => None, \"b\" => Some(42), _ => None }")
  run_zonk_check("n", "{ 1 => None, 2 => Some(42), _ => None }")
}

