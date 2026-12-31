///|
/// Zero-allocation compile-time static lookup table macro (`@phf.static_map!`,
/// `@phf.phf!`).
///
/// Supports `@phf.static_map!(key, { k => v, ..., _ => default })` and
/// `key |> @phf.phf!({ k => v, ..., _ => default })`:
/// - Small string key sets (`< 16` keys): length-bucketed optimal
///   `code_unit_at` decision tree.
/// - Larger string key sets (`>= 16` keys): compile-time CHD (Compress, Hash,
///   Displace) minimal perfect hash table backed by static `ReadOnlyArray`
///   displacement and key tables with zero per-lookup heap allocation.
/// - Scalar constant keys: validated direct `match`.
///
/// Importing `"graft-lang/x/phf"` automatically exposes the companion macro
/// plugin via `export_macros = "./plugin"`.
