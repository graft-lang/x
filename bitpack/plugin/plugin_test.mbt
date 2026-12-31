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
fn render_decl_out(out : @elab.DeclOut) -> String {
  match out {
    Items(items~, ..) => norm_code(items.render_debug())
    Replace(q) => norm_code(q.render_debug())
  }
}

///|
fn bits_attr(w : String) -> @elab.AttrView {
  {
    pkg: "bitpack",
    name: "bits",
    is_macro: true,
    args: @elab.Syntax::from_raw(w, kind=AttrArgs),
    span: @elab.Span::empty(),
  }
}

///|
test "x/bitpack/plugin: masks high bits in from_raw, avoids self collision, supports tuple structs" {
  let ctx = @elab.DeclCtx::mock()
  let site : @elab.DeclSite = Attr(
    macro_alias="bitpack",
    name="bitpack",
    target=Struct(
      {
        name: "PacketHdr",
        pkg: "test/pkg",
        vis: Pub,
        type_params: [],
        fields: [
          {
            name: "self",
            ty: Prim(UInt),
            mutable: false,
            vis: Pub,
            attrs: [bits_attr("4")],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "urgent",
            ty: Prim(Bool),
            mutable: false,
            vis: Pub,
            attrs: [],
            doc: "",
            span: @elab.Span::empty(),
          },
        ],
        attrs: [],
        doc: "",
        span: @elab.Span::empty(),
      },
    ),
    args=@elab.Syntax::empty(),
    span=@elab.Span::empty(),
  )
  let code = render_decl_out(@plugin.elab_bitpack(ctx, site))
  assert_true(code.contains("PacketHdrPacked(raw & 0x1FUL)"))
  assert_true(code.contains("__bp_self_val : UInt"))
  assert_true(code.contains("pub extend PacketHdrPacked with Hash::{hash, hash_combine}"))

  // Tuple struct support with positional width overrides
  let tup_site : @elab.DeclSite = Attr(
    macro_alias="bitpack",
    name="bitpack",
    target=TupleStruct(
      {
        name: "Rgb565",
        pkg: "test/pkg",
        vis: Pub,
        type_params: [],
        fields: [Prim(UInt), Prim(UInt), Prim(UInt)],
        attrs: [],
        doc: "",
        span: @elab.Span::empty(),
      },
    ),
    args=@elab.Syntax::from_raw("5, 6, 5", kind=AttrArgs),
    span=@elab.Span::empty(),
  )
  let tup_code = render_decl_out(@plugin.elab_bitpack(ctx, tup_site))
  assert_true(tup_code.contains("Rgb565Packed(raw & 0xFFFFUL)"))
  assert_true(tup_code.contains("Rgb565(Rgb565Packed::f0(self), Rgb565Packed::f1(self), Rgb565Packed::f2(self))"))
}

///|
test "x/bitpack/plugin: rejects duplicate bits attr, derived method collisions, and unifies as_int_lit parsing" {
  let ctx = @elab.DeclCtx::mock()
  let make_struct_site = fn(
    fname : String,
    fattrs : Array[@elab.AttrView],
    args_raw : String,
  ) -> @elab.DeclSite {
    Attr(
      macro_alias="bitpack",
      name="bitpack",
      target=Struct(
        {
          name: "Bad",
          pkg: "test/pkg",
          vis: Pub,
          type_params: [],
          fields: [
            {
              name: fname,
              ty: Prim(UInt),
              mutable: false,
              vis: Pub,
              attrs: fattrs,
              doc: "",
              span: @elab.Span::empty(),
            },
          ],
          attrs: [],
          doc: "",
          span: @elab.Span::empty(),
        },
      ),
      args=@elab.Syntax::from_raw(args_raw, kind=AttrArgs),
      span=@elab.Span::empty(),
    )
  }

  let check_fails = fn(site : @elab.DeclSite, needle : String) -> Bool {
    try {
      let _ = @plugin.elab_bitpack(ctx, site)
      false
    } catch {
      @elab.ElabFail::Failed(d) => d.message.contains(needle)
      _ => false
    }
  }

  // Duplicate #@bitpack.bits(...) rejected
  assert_true(
    check_fails(
      make_struct_site("x", [bits_attr("4"), bits_attr("8")], ""),
      "duplicate #@bitpack.bits",
    ),
  )

  // Derived method collisions rejected
  for bad_name in ["equal", "not_equal", "hash", "hash_combine", "to_repr"] {
    assert_true(
      check_fails(make_struct_site(bad_name, [], ""), "collides with generated method"),
    )
  }

  // Unified as_int_lit parsing accepts hex/parenthesized literals in bitpack(f=N)
  let hex_code = render_decl_out(
    @plugin.elab_bitpack(ctx, make_struct_site("flags", [], "flags=0x4")),
  )
  assert_true(hex_code.contains("BadPacked(raw & 0xFUL)"))
  let paren_code = render_decl_out(
    @plugin.elab_bitpack(ctx, make_struct_site("flags", [], "flags=(4)")),
  )
  assert_true(paren_code.contains("BadPacked(raw & 0xFUL)"))

  // Stale Named Int32/UInt32 types are no longer accepted as primitives
  for stale_ty_name in ["Int32", "UInt32"] {
    let stale_site : @elab.DeclSite = Attr(
      macro_alias="bitpack",
      name="bitpack",
      target=Struct(
        {
          name: "StaleTy",
          pkg: "test/pkg",
          vis: Pub,
          type_params: [],
          fields: [
            {
              name: "v",
              ty: Named(@elab.TypeRef::new("", stale_ty_name), []),
              mutable: false,
              vis: Pub,
              attrs: [],
              doc: "",
              span: @elab.Span::empty(),
            },
          ],
          attrs: [],
          doc: "",
          span: @elab.Span::empty(),
        },
      ),
      args=@elab.Syntax::empty(),
      span=@elab.Span::empty(),
    )
    assert_true(check_fails(stale_site, "unsupported type"))
  }
}


