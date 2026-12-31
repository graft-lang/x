///|
fn render_decl_out(out : @elab.DeclOut) -> String {
  match out {
    Items(items~, ..) => items.render_debug()
    Replace(q) => q.render_debug()
  }
}

///|
fn msg_attr(tmpl : String) -> @elab.AttrView {
  {
    pkg: "error_enum",
    name: "msg",
    is_macro: true,
    args: @elab.Syntax::from_raw(tmpl, kind=AttrArgs),
    span: @elab.Span::empty(),
  }
}

///|
test "x/error_enum/plugin: emits MoonBit 1.0 with fn output and pub extend Show::{to_string}" {
  let ctx = @elab.DeclCtx::mock(pkg_name="test/pkg")
  let site : @elab.DeclSite = Attr(
    macro_alias="error_enum",
    name="error_enum",
    target=Enum(
      {
        name: "ConfigErr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: true,
        type_params: [],
        variants: [
          {
            name: "Timeout",
            fields: [],
            tag: None,
            attrs: [msg_attr("\"timed out\"")],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "BadPort",
            fields: [
              {
                label: Some("port"),
                ty: Prim(Int),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [msg_attr("\"invalid port {port}\"")],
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
  let code = render_decl_out(@plugin.elab_error_enum(ctx, site))
  assert_true(
    code.contains("pub impl Show for ConfigErr with fn output(self, logger)"),
  )
  assert_true(code.contains("pub extend ConfigErr with Show::{to_string}"))
  assert_true(code.contains("ConfigErr::from_timeout"))
  assert_true(code.contains("ConfigErr::from_bad_port"))
}

///|
test "x/error_enum/plugin: binds unused variant fields as _, rejects duplicate msg, and handles overflow placeholder" {
  let ctx = @elab.DeclCtx::mock(pkg_name="test/pkg")
  let partial_site : @elab.DeclSite = Attr(
    macro_alias="error_enum",
    name="error_enum",
    target=Enum(
      {
        name: "PartialErr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: true,
        type_params: [],
        variants: [
          {
            name: "Http",
            fields: [
              {
                label: None,
                ty: Prim(Int),
                mutable: false,
                span: @elab.Span::empty(),
              },
              {
                label: Some("url"),
                ty: Prim(String),
                mutable: false,
                span: @elab.Span::empty(),
              },
              {
                label: Some("detail"),
                ty: Prim(String),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [msg_attr("\"status {0}\"")],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "Opaque",
            fields: [
              {
                label: None,
                ty: Prim(Int),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [msg_attr("\"opaque failure\"")],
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
  let code = render_decl_out(@plugin.elab_error_enum(ctx, partial_site))
  assert_true(code.contains("url=_"))
  assert_true(code.contains("detail=_"))
  assert_true(code.contains("Opaque(_)"))

  // Duplicate #@error_enum.msg(...) rejected
  let dup_site : @elab.DeclSite = Attr(
    macro_alias="error_enum",
    name="error_enum",
    target=Enum(
      {
        name: "DupErr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: true,
        type_params: [],
        variants: [
          {
            name: "A",
            fields: [],
            tag: None,
            attrs: [msg_attr("\"first\""), msg_attr("\"second\"")],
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
  let mut dup_rejected = false
  try {
    let _ = @plugin.elab_error_enum(ctx, dup_site)
  } catch {
    @elab.ElabFail::Failed(d) => dup_rejected = d.message.contains("duplicate")
    _ => ()
  }
  assert_true(dup_rejected)

  // Int32-overflowing placeholder {2147483648} rejected cleanly without panic
  let ovf_site : @elab.DeclSite = Attr(
    macro_alias="error_enum",
    name="error_enum",
    target=Enum(
      {
        name: "OvfErr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: true,
        type_params: [],
        variants: [
          {
            name: "Big",
            fields: [
              {
                label: None,
                ty: Prim(Int),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [msg_attr("\"bad {2147483648}\"")],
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
  let mut ovf_rejected = false
  try {
    let _ = @plugin.elab_error_enum(ctx, ovf_site)
  } catch {
    @elab.ElabFail::Failed(d) =>
      ovf_rejected = d.message.contains("out of bounds")
    _ => ()
  }
  assert_true(ovf_rejected)
}

///|
test "x/error_enum/plugin: prunes unused Show bounds, rejects self~ label, preserves emoji via write_utf16_scalar, no stale Int32" {
  let ctx = @elab.DeclCtx::mock(pkg_name="test/pkg")

  // 1. Generic suberror: only type params used in displayed fields get `: Show`
  let generic_site : @elab.DeclSite = Attr(
    macro_alias="error_enum",
    name="error_enum",
    target=Enum(
      {
        name: "GenErr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: true,
        type_params: ["T", "U"],
        variants: [
          {
            name: "Opaque",
            fields: [
              {
                label: None,
                ty: Param("T"),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [msg_attr("\"opaque 🚀\"")],
            doc: "",
            span: @elab.Span::empty(),
          },
          {
            name: "Shown",
            fields: [
              {
                label: None,
                ty: Param("U"),
                mutable: false,
                span: @elab.Span::empty(),
              },
            ],
            tag: None,
            attrs: [msg_attr("\"u={0}\"")],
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
  let gen_code = render_decl_out(@plugin.elab_error_enum(ctx, generic_site))
  assert_true(gen_code.contains("pub impl[T, U : Show] Show for GenErr[T, U]"))
  assert_true(gen_code.contains("opaque 🚀"))

  // When no type param is displayed, no `: Show` bound is emitted at all
  let opaque_only_site : @elab.DeclSite = Attr(
    macro_alias="error_enum",
    name="error_enum",
    target=Enum(
      {
        name: "OnlyOpaque",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: true,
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
            attrs: [msg_attr("\"hidden\"")],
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
  let opaque_code = render_decl_out(
    @plugin.elab_error_enum(ctx, opaque_only_site),
  )
  assert_true(opaque_code.contains("pub impl[T] Show for OnlyOpaque[T]"))
  assert_eq(opaque_code.contains("T : Show"), false)

  // 2. Rejects labelled `self~` variant fields cleanly
  let self_lbl_site : @elab.DeclSite = Attr(
    macro_alias="error_enum",
    name="error_enum",
    target=Enum(
      {
        name: "SelfLblErr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: true,
        type_params: [],
        variants: [
          {
            name: "Bad",
            fields: [
              {
                label: Some("self"),
                ty: Prim(Int),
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
  let mut self_rejected = false
  try {
    let _ = @plugin.elab_error_enum(ctx, self_lbl_site)
  } catch {
    @elab.ElabFail::Failed(d) => self_rejected = d.message.contains("self~")
    _ => ()
  }
  assert_true(self_rejected)

  // 3. Stale Named Int32 is not treated as a primitive scalar (receives #owned)
  let stale_site : @elab.DeclSite = Attr(
    macro_alias="error_enum",
    name="error_enum",
    target=Enum(
      {
        name: "StaleScalarErr",
        pkg: "test/pkg",
        vis: PubAll,
        is_error: true,
        type_params: [],
        variants: [
          {
            name: "Custom",
            fields: [
              {
                label: None,
                ty: Named(@elab.TypeRef::new("", "Int32"), []),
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
  let stale_code = render_decl_out(@plugin.elab_error_enum(ctx, stale_site))
  assert_true(stale_code.contains("#owned"))
  assert_true(stale_code.contains("err : Int32"))
}


