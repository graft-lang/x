///|
/// Unified Structure-of-Arrays (SoA) companion macro package (`#@soa.soa`).
///
/// Importing `"graft-lang/x/soa"` automatically exposes the `#@soa.soa`
/// declaration attribute macro via `export_macros = "./plugin"`.
/// Supports record structs, tuple structs, generic structs, `Option[T]`
/// zero-defaults, MoonBit `core`-consistent `at(i)` / `_[_]` and
/// `get(i) -> T?` indexing, and fields named `self`.
