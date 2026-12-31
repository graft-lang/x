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
fn make_attr(name : String, raw : String) -> @elab.AttrView {
  {
    pkg: "traverse",
    name,
    is_macro: true,
    args: @elab.Syntax::from_raw(raw, kind=AttrArgs),
    span: @elab.Span::empty(),
  }
}

///|
test "x/traverse/plugin: SCC reachability penetrates Arm/Stmt, prunes Span, respects skip & bind" {
  let span_adt : @elab.AdtView = Struct(
    {
      name: "SrcSpan",
      pkg: "test/pkg",
      vis: Pub,
      type_params: [],
      fields: [
        {
          name: "start",
          ty: Prim(Int),
          mutable: false,
          vis: Pub,
          attrs: [],
          doc: "",
          span: @elab.Span::empty(),
        },
        {
          name: "end",
          ty: Prim(Int),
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
  )
  let arm_adt : @elab.AdtView = Struct(
    {
      name: "Arm",
      pkg: "test/pkg",
      vis: Pub,
      type_params: [],
      fields: [
        {
          name: "pat",
          ty: Prim(String),
          mutable: false,
          vis: Pub,
          attrs: [],
          doc: "",
          span: @elab.Span::empty(),
        },
        {
          name: "body",
          ty: Named(@elab.TypeRef::new("", "Expr"), []),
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
  )
  let ctx = @elab.DeclCtx::mock(
    pkg_name="test/pkg",
    query=@elab.QueryView::mock(
      pkg_name="test/pkg",
      lookup_adt_def=fn(tr : @elab.TypeRef) -> @elab.AdtView {
        match tr.name {
          "SrcSpan" => span_adt
          "Arm" => arm_adt
          _ => NotFound(tr)
        }
      },
    ),
  )
  let expr_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Expr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: false,
        type_params: [],
        variants: [
          {
            name: "IntLit",
            fields: [
              {
                label: None,
                ty: Prim(Int),
                mutable: false,
                span: @elab.Span::empty(),
              },
              {
                label: Some("span"),
                ty: Named(@elab.TypeRef::new("", "SrcSpan"), []),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "Match",
            fields: [
              {
                label: None,
                ty: Named(@elab.TypeRef::new("", "Expr"), []),
                mutable: false,
                span: @elab.Span::empty(),
              },
              {
                label: None,
                ty: Named(
                  @elab.TypeRef::new("", "Array"),
                  [Named(@elab.TypeRef::new("", "Arm"), [])],
                ),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "RawOpaque",
            fields: [
              {
                label: None,
                ty: Named(@elab.TypeRef::new("", "Expr"), []),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [make_attr("skip", "")],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "Let",
            fields: [
              {
                label: Some("binder"),
                ty: Named(@elab.TypeRef::new("", "Expr"), []),
                mutable: false,
                span: @elab.Span::empty(),
              },
              {
                label: Some("rhs"),
                ty: Named(@elab.TypeRef::new("", "Expr"), []),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [make_attr("bind", "binder")],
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
  let code = render_decl_out(@plugin.elab_traverse(ctx, expr_site))
  assert_true(code.contains("pub fn visit_expr"))
  assert_true(code.contains("pub fn any_expr"))
  assert_true(code.contains("pub fn map_expr"))
  // Penetrates reachable Arm
  assert_true(code.contains("fn visit_expr_in_arm"))
  assert_true(code.contains("fn map_expr_in_arm"))
  // Statically prunes unreachable SrcSpan
  assert_eq(code.contains("src_span"), false)
  // Skips RawOpaque
  assert_true(code.contains("RawOpaque(_) => ()"))
  // Respects #@traverse.bind(binder) on Let
  assert_true(code.contains("Let(binder=_, rhs="))
}

///|
test "x/traverse/plugin: rejects generic ADT with clear ElabFail and qualifies cross-package ADTs" {
  let ctx = @elab.DeclCtx::mock(
    pkg_name="app/main",
    query=@elab.QueryView::mock(pkg_name="app/main"),
  )
  let generic_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Boxed",
        pkg: "app/main",
        vis: PubAll,
        is_error: false,
        type_params: ["T"],
        variants: [
          {
            name: "Wrap",
            fields: [
              {
                label: None,
                ty: Param("T"),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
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
  let mut generic_failed = false
  try {
    let _ = @plugin.elab_traverse(ctx, generic_site)
  } catch {
    @elab.ElabFail::Failed(d) => {
      assert_true(d.message.contains("generic"))
      generic_failed = true
    }
    _ => ()
  }
  assert_true(generic_failed)

  // Cross-package intermediate struct and enum must be package-qualified in generated code.
  let ext_struct : @elab.AdtView = Struct(
    {
      name: "ExtBox",
      pkg: "other/ast",
      vis: PubAll,
      type_params: [],
      fields: [
        {
          name: "inner",
          ty: Named(@elab.TypeRef::new("app/main", "Root"), []),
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
  )
  let xctx = @elab.DeclCtx::mock(
    pkg_name="app/main",
    query=@elab.QueryView::mock(
      pkg_name="app/main",
      lookup_adt_def=fn(tr : @elab.TypeRef) -> @elab.AdtView {
        if tr.pkg == "other/ast" && tr.name == "ExtBox" {
          ext_struct
        } else {
          NotFound(tr)
        }
      },
    ),
  )
  let root_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Root",
        pkg: "app/main",
        vis: PubAll,
        is_error: false,
        type_params: [],
        variants: [
          {
            name: "Leaf",
            fields: [],
            tag: None,
            attrs: [],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "ViaExt",
            fields: [
              {
                label: None,
                ty: Named(@elab.TypeRef::new("other/ast", "ExtBox"), []),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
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
  let xcode = render_decl_out(@plugin.elab_traverse(xctx, root_site))
  assert_true(xcode.contains("@ast.ExtBox::"))
  assert_true(xcode.contains("visit_root_in_other_ast__ext_box"))
}

///|
test "x/traverse/plugin: diagnoses generic wrapper Spanned[Expr], handles Set[Expr], avoids Map::map, qualifies colliding cross-pkg Nodes" {
  let spanned_adt : @elab.AdtView = Struct(
    {
      name: "Spanned",
      pkg: "test/pkg",
      vis: Pub,
      type_params: ["T"],
      fields: [
        {
          name: "val",
          ty: Param("T"),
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
  )
  let wrap_ctx = @elab.DeclCtx::mock(
    pkg_name="test/pkg",
    query=@elab.QueryView::mock(
      pkg_name="test/pkg",
      lookup_adt_def=fn(tr : @elab.TypeRef) -> @elab.AdtView {
        if tr.name == "Spanned" {
          spanned_adt
        } else {
          NotFound(tr)
        }
      },
    ),
  )
  let spanned_expr_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Expr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: false,
        type_params: [],
        variants: [
          {
            name: "Loc",
            fields: [
              {
                label: None,
                ty: Named(
                  @elab.TypeRef::new("", "Spanned"),
                  [Named(@elab.TypeRef::new("", "Expr"), [])],
                ),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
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
  let mut diagnosed_wrapper = false
  try {
    let _ = @plugin.elab_traverse(wrap_ctx, spanned_expr_site)
  } catch {
    @elab.ElabFail::Failed(d) =>
      diagnosed_wrapper = d.message.contains("generic wrapper") &&
        d.message.contains("Spanned")
    _ => ()
  }
  assert_true(diagnosed_wrapper)

  // Set[Expr] + Map[String, Expr] emit raise?-safe for loops (no Map::map closure)
  let container_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Expr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: false,
        type_params: [],
        variants: [
          {
            name: "Bag",
            fields: [
              {
                label: None,
                ty: Named(
                  @elab.TypeRef::new("", "Set"),
                  [Named(@elab.TypeRef::new("", "Expr"), [])],
                ),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "Dict",
            fields: [
              {
                label: None,
                ty: Named(
                  @elab.TypeRef::new("", "Map"),
                  [Prim(String), Named(@elab.TypeRef::new("", "Expr"), [])],
                ),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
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
  let ccode = render_decl_out(@plugin.elab_traverse(wrap_ctx, container_site))
  assert_true(ccode.contains("Set([], capacity="))
  assert_true(ccode.contains(".insert("))
  assert_eq(ccode.contains(".map(fn("), false)

  // Two different external packages both defining `Node` produce distinct helper names
  let node_a : @elab.AdtView = Struct(
    {
      name: "Node",
      pkg: "pkg_a/ast",
      vis: PubAll,
      type_params: [],
      fields: [
        {
          name: "e",
          ty: Named(@elab.TypeRef::new("app/main", "Root"), []),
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
  )
  let node_b : @elab.AdtView = Struct(
    {
      name: "Node",
      pkg: "pkg_b/ast",
      vis: PubAll,
      type_params: [],
      fields: [
        {
          name: "e",
          ty: Named(@elab.TypeRef::new("app/main", "Root"), []),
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
  )
  let dual_ctx = @elab.DeclCtx::mock(
    pkg_name="app/main",
    query=@elab.QueryView::mock(
      pkg_name="app/main",
      lookup_adt_def=fn(tr : @elab.TypeRef) -> @elab.AdtView {
        if tr.pkg == "pkg_a/ast" && tr.name == "Node" {
          node_a
        } else if tr.pkg == "pkg_b/ast" && tr.name == "Node" {
          node_b
        } else {
          NotFound(tr)
        }
      },
    ),
  )
  let dual_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Root",
        pkg: "app/main",
        vis: PubAll,
        is_error: false,
        type_params: [],
        variants: [
          {
            name: "FromA",
            fields: [
              {
                label: None,
                ty: Named(@elab.TypeRef::new("pkg_a/ast", "Node"), []),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "FromB",
            fields: [
              {
                label: None,
                ty: Named(@elab.TypeRef::new("pkg_b/ast", "Node"), []),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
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
  let dual_code = render_decl_out(@plugin.elab_traverse(dual_ctx, dual_site))
  assert_true(dual_code.contains("visit_root_in_pkg_a_ast__node"))
  assert_true(dual_code.contains("visit_root_in_pkg_b_ast__node"))
}

///|
test "x/traverse/plugin: validates root args and bind indices/labels with overflow protection" {
  let ctx = @elab.DeclCtx::mock(
    pkg_name="test/pkg",
    query=@elab.QueryView::mock(pkg_name="test/pkg"),
  )
  let make_root = fn(
    root_args : String,
    v_attrs : Array[@elab.AttrView],
  ) -> @elab.DeclSite {
    Attr(
      macro_alias="traverse",
      name="traverse",
      target=Enum(
        {
          name: "Expr",
          pkg: "test/pkg",
          vis: PubAll,
          is_error: false,
          type_params: [],
          variants: [
            {
              name: "Node",
              fields: [
                {
                  label: Some("lhs"),
                  ty: Named(@elab.TypeRef::new("", "Expr"), []),
                  mutable: false,
                  span: @elab.Span::empty(),
                },
              ],
              tag: None,
              attrs: v_attrs,
              doc: "",
              span: @elab.Span::empty(),
            },
          ],
          attrs: [],
          doc: "",
          span: @elab.Span::empty(),
        },
      ),
      args=@elab.Syntax::from_raw(root_args, kind=AttrArgs),
      span=@elab.Span::empty(),
    )
  }

  let check_fails = fn(site : @elab.DeclSite, needle : String) -> Bool {
    try {
      let _ = @plugin.elab_traverse(ctx, site)
      false
    } catch {
      @elab.ElabFail::Failed(d) => d.message.contains(needle)
      _ => false
    }
  }
  assert_true(check_fails(make_root("unexpected", []), "does not accept arguments"))
  assert_true(check_fails(make_root("", [make_attr("bind", "")]), "requires at least one"))
  assert_true(check_fails(make_root("", [make_attr("bind", "5")]), "out of range"))
  assert_true(check_fails(make_root("", [make_attr("bind", "2147483648")]), "out-of-range"))
  assert_true(check_fails(make_root("", [make_attr("bind", "missing_lbl")]), "unknown field label"))
}

///|
test "x/traverse/plugin: rejects non-core Map/Result, non-PubAll cross-package ADTs, and empty enums" {
  let ctx = @elab.DeclCtx::mock(
    pkg_name="app/main",
    query=@elab.QueryView::mock(pkg_name="app/main"),
  )
  let check_fails = fn(
    c : @elab.DeclCtx,
    site : @elab.DeclSite,
    needle : String,
  ) -> Bool {
    try {
      let _ = @plugin.elab_traverse(c, site)
      false
    } catch {
      @elab.ElabFail::Failed(d) => d.message.contains(needle)
      _ => false
    }
  }

  // 1. User-defined `@other/coll.Map` and `@other/coll.Result` are NOT builtin containers
  let user_map_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Expr",
        pkg: "app/main",
        vis: PubAll,
        is_error: false,
        type_params: [],
        variants: [
          {
            name: "CustomMap",
            fields: [
              {
                label: None,
                ty: Named(
                  @elab.TypeRef::new("other/coll", "Map"),
                  [Prim(String), Named(@elab.TypeRef::new("", "Expr"), [])],
                ),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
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
  assert_true(check_fails(ctx, user_map_site, "generic wrapper"))

  let user_res_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Expr",
        pkg: "app/main",
        vis: PubAll,
        is_error: false,
        type_params: [],
        variants: [
          {
            name: "CustomRes",
            fields: [
              {
                label: None,
                ty: Named(
                  @elab.TypeRef::new("other/coll", "Result"),
                  [Named(@elab.TypeRef::new("", "Expr"), []), Prim(String)],
                ),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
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
  assert_true(check_fails(ctx, user_res_site, "generic wrapper"))

  // moonbitlang/core/... containers ARE accepted
  let core_res_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Expr",
        pkg: "app/main",
        vis: PubAll,
        is_error: false,
        type_params: [],
        variants: [
          {
            name: "CoreRes",
            fields: [
              {
                label: None,
                ty: Named(
                  @elab.TypeRef::new("moonbitlang/core/builtin", "Result"),
                  [Named(@elab.TypeRef::new("", "Expr"), []), Prim(String)],
                ),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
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
  let core_code = render_decl_out(@plugin.elab_traverse(ctx, core_res_site))
  assert_true(core_code.contains("Ok("))
  assert_true(core_code.contains("Err("))

  // 2. Empty enum `enum Void {}` is rejected cleanly
  let empty_enum_site : @elab.DeclSite = Attr(
    macro_alias="traverse",
    name="traverse",
    target=Enum(
      {
        name: "Void",
        pkg: "app/main",
        vis: PubAll,
        is_error: false,
        type_params: [],
        variants: [],
        attrs: [],
        doc: "",
        span: @elab.Span::empty(),
      },
    ),
    args=@elab.Syntax::empty(),
    span=@elab.Span::empty(),
  )
  assert_true(check_fails(ctx, empty_enum_site, "empty enum"))

  // 3. Cross-package reachable ADT that is `pub` (read-only) rather than `pub(all)` is rejected
  let ro_ext : @elab.AdtView = Struct(
    {
      name: "ReadOnlyBox",
      pkg: "other/ast",
      vis: Pub,
      type_params: [],
      fields: [
        {
          name: "inner",
          ty: Named(@elab.TypeRef::new("app/main", "Root"), []),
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
  )
  let priv_field_ext : @elab.AdtView = Struct(
    {
      name: "PrivFieldBox",
      pkg: "other/ast",
      vis: PubAll,
      type_params: [],
      fields: [
        {
          name: "inner",
          ty: Named(@elab.TypeRef::new("app/main", "Root"), []),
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
  )
  let ro_enum_ext : @elab.AdtView = Enum(
    {
      name: "ReadOnlyEnum",
      pkg: "other/ast",
      vis: Pub,
      is_error: false,
      type_params: [],
      variants: [
        {
          name: "Wrap",
          fields: [
            {
              label: None,
              ty: Named(@elab.TypeRef::new("app/main", "Root"), []),
              mutable: false,
              span: @elab.Span::empty(),
            },
          ],
          tag: None,
          attrs: [],
          doc: "",
          span: @elab.Span::empty(),
        },
      ],
      attrs: [],
      doc: "",
      span: @elab.Span::empty(),
    },
  )
  let ext_ctx = @elab.DeclCtx::mock(
    pkg_name="app/main",
    query=@elab.QueryView::mock(
      pkg_name="app/main",
      lookup_adt_def=fn(tr : @elab.TypeRef) -> @elab.AdtView {
        if tr.pkg == "other/ast" && tr.name == "ReadOnlyBox" {
          ro_ext
        } else if tr.pkg == "other/ast" && tr.name == "PrivFieldBox" {
          priv_field_ext
        } else if tr.pkg == "other/ast" && tr.name == "ReadOnlyEnum" {
          ro_enum_ext
        } else {
          NotFound(tr)
        }
      },
    ),
  )
  let mk_ext_root = fn(ext_name : String) -> @elab.DeclSite {
    Attr(
      macro_alias="traverse",
      name="traverse",
      target=Enum(
        {
          name: "Root",
          pkg: "app/main",
          vis: PubAll,
          is_error: false,
          type_params: [],
          variants: [
            {
              name: "Via",
              fields: [
                {
                  label: None,
                  ty: Named(@elab.TypeRef::new("other/ast", ext_name), []),
                  mutable: false,
                  span: @elab.Span::empty(),
                },
              ],
              tag: None,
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
  }
  assert_true(check_fails(ext_ctx, mk_ext_root("ReadOnlyBox"), "pub(all)"))
  assert_true(check_fails(ext_ctx, mk_ext_root("PrivFieldBox"), "private"))
  assert_true(check_fails(ext_ctx, mk_ext_root("ReadOnlyEnum"), "pub(all)"))
}



