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
fn make_field(name : String, ty : @elab.Ty) -> @elab.FieldView {
  {
    name,
    ty,
    mutable: false,
    vis: Pub,
    attrs: [],
    doc: "",
    span: @elab.Span::empty(),
  }
}

///|
test "x/soa/plugin: generic struct, tuple struct, core-consistent at/_[_]/get, and self field" {
  let ctx = @elab.DeclCtx::mock()
  let gen_site : @elab.DeclSite = Attr(
    macro_alias="soa",
    name="soa",
    target=Struct(
      {
        name: "Boxed",
        pkg: "test/pkg",
        vis: Pub,
        type_params: ["T"],
        fields: [
          make_field("self", Prim(Int)),
          make_field("val", Param("T")),
        ],
        attrs: [],
        doc: "",
        span: @elab.Span::empty(),
      },
    ),
    args=@elab.Syntax::empty(),
    span=@elab.Span::empty(),
  )
  let code = render_decl_out(@plugin.elab_soa(ctx, gen_site))
  assert_true(code.contains("pub struct BoxedSoA[T]"))
  assert_true(code.contains("#alias(\"_[_]\")"))
  assert_true(code.contains("BoxedSoA::at"))
  assert_true(code.contains("BoxedSoA::get"))
  assert_eq(code.contains("get_opt"), false)
  assert_true(code.contains("__soa_f_self : Int"))

  let tup_site : @elab.DeclSite = Attr(
    macro_alias="soa",
    name="soa",
    target=TupleStruct(
      {
        name: "Pair",
        pkg: "test/pkg",
        vis: Pub,
        type_params: ["A", "B"],
        fields: [Param("A"), Param("B")],
        attrs: [],
        doc: "",
        span: @elab.Span::empty(),
      },
    ),
    args=@elab.Syntax::empty(),
    span=@elab.Span::empty(),
  )
  let tup_code = render_decl_out(@plugin.elab_soa(ctx, tup_site))
  assert_true(tup_code.contains("pub struct PairSoA[A, B]"))
  assert_true(tup_code.contains("f0 : FixedArray[A]"))
  assert_true(tup_code.contains("Pair(self.f0[__soa_idx], self.f1[__soa_idx])"))
}

///|
test "x/soa/plugin: rejects unexpected args and supports Option[T] zero-default without fill arg" {
  let ctx = @elab.DeclCtx::mock()
  let bad_args_site : @elab.DeclSite = Attr(
    macro_alias="soa",
    name="soa",
    target=Struct(
      {
        name: "P",
        pkg: "test/pkg",
        vis: Pub,
        type_params: [],
        fields: [make_field("x", Prim(Int))],
        attrs: [],
        doc: "",
        span: @elab.Span::empty(),
      },
    ),
    args=@elab.Syntax::from_raw("capacity=16", kind=AttrArgs),
    span=@elab.Span::empty(),
  )
  let mut rejected = false
  try {
    let _ = @plugin.elab_soa(ctx, bad_args_site)
  } catch {
    @elab.ElabFail::Failed(d) =>
      rejected = d.message.contains("does not accept arguments")
    _ => ()
  }
  assert_true(rejected)

  // Option[T] has zero-default None -> no __soa_fill_arg needed!
  let opt_site : @elab.DeclSite = Attr(
    macro_alias="soa",
    name="soa",
    target=Struct(
      {
        name: "OptRec",
        pkg: "test/pkg",
        vis: Pub,
        type_params: ["T"],
        fields: [
          make_field("id", Prim(Int)),
          make_field("payload", Option(Param("T"))),
        ],
        attrs: [],
        doc: "",
        span: @elab.Span::empty(),
      },
    ),
    args=@elab.Syntax::empty(),
    span=@elab.Span::empty(),
  )
  let opt_code = render_decl_out(@plugin.elab_soa(ctx, opt_site))
  assert_true(opt_code.contains("OptRecSoA::new(cap : Int)"))
  assert_eq(opt_code.contains("__soa_fill"), false)
  assert_true(opt_code.contains("FixedArray::make(n, None)"))
}

///|
test "x/soa/plugin: qualified try_push, method-name collision rejection, priv columns/push_fields, and no stale Int32/UInt32" {
  let ctx = @elab.DeclCtx::mock()

  // 1. push calls qualified `<Name>SoA::try_push(self, __soa_item)` instead of `self.try_push(...)`
  let ok_site : @elab.DeclSite = Attr(
    macro_alias="soa",
    name="soa",
    target=Struct(
      {
        name: "Item",
        pkg: "test/pkg",
        vis: Pub,
        type_params: [],
        fields: [make_field("x", Prim(Int))],
        attrs: [],
        doc: "",
        span: @elab.Span::empty(),
      },
    ),
    args=@elab.Syntax::empty(),
    span=@elab.Span::empty(),
  )
  let ok_code = render_decl_out(@plugin.elab_soa(ctx, ok_site))
  assert_true(ok_code.contains("ItemSoA::try_push(self, __soa_item)"))
  assert_eq(ok_code.contains("self.try_push("), false)

  // 2. Rejects every generated SoA method name as a struct field
  for bad_field in [
    "length", "capacity", "is_empty", "push", "try_push", "push_fields", "pop",
    "swap_remove", "clear", "at", "get", "set",
  ] {
    let bad_site : @elab.DeclSite = Attr(
      macro_alias="soa",
      name="soa",
      target=Struct(
        {
          name: "Bad",
          pkg: "test/pkg",
          vis: Pub,
          type_params: [],
          fields: [make_field(bad_field, Prim(Int))],
          attrs: [],
          doc: "",
          span: @elab.Span::empty(),
        },
      ),
      args=@elab.Syntax::empty(),
      span=@elab.Span::empty(),
    )
    let mut rejected = false
    try {
      let _ = @plugin.elab_soa(ctx, bad_site)
    } catch {
      @elab.ElabFail::Failed(d) =>
        rejected = d.message.contains("collides with generated method")
      _ => ()
    }
    assert_true(rejected)
  }

  // 3. Preserves `priv` on private columns of `pub struct` and keeps `push_fields` private
  let priv_site : @elab.DeclSite = Attr(
    macro_alias="soa",
    name="soa",
    target=Struct(
      {
        name: "PubRec",
        pkg: "test/pkg",
        vis: Pub,
        type_params: [],
        fields: [
          make_field("id", Prim(Int)),
          {
            name: "secret",
            ty: Named(@elab.TypeRef::new("", "Secret"), []),
            mutable: false,
            vis: Private,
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
  let priv_code = render_decl_out(@plugin.elab_soa(ctx, priv_site))
  assert_true(priv_code.contains("id : FixedArray[Int]"))
  assert_true(priv_code.contains("priv secret : FixedArray[Secret]"))
  assert_eq(priv_code.contains("pub fn PubRecSoA::push_fields"), false)
  assert_true(priv_code.contains("fn PubRecSoA::push_fields"))
  assert_true(priv_code.contains("pub fn PubRecSoA::push("))

  // 4. Stale Named Int32/UInt32 are not treated as built-in zero-default primitives
  let stale_site : @elab.DeclSite = Attr(
    macro_alias="soa",
    name="soa",
    target=Struct(
      {
        name: "CustomInt32",
        pkg: "test/pkg",
        vis: Pub,
        type_params: [],
        fields: [make_field("x", Named(@elab.TypeRef::new("", "Int32"), []))],
        attrs: [],
        doc: "",
        span: @elab.Span::empty(),
      },
    ),
    args=@elab.Syntax::empty(),
    span=@elab.Span::empty(),
  )
  let stale_code = render_decl_out(@plugin.elab_soa(ctx, stale_site))
  assert_true(stale_code.contains("__soa_fill_arg : CustomInt32"))
}


