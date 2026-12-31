# graft-lang/x

Extra libraries and macros for [Graft](https://github.com/graft-lang/graft).

Each macro package is a regular MoonBit library that bundles its own macros, so importing it in `moon.pkg` is all you need.

## Packages

### Macros

| Package | Description |
| --- | --- |
| `fmt` | Compile-time string formatting (`format!`, `write!`, `println!`, `eprintln!`) |
| `soa` | Generates Structure-of-Arrays containers for structs |
| `bitpack` | Packs struct fields into an unboxed `UInt64` bit layout |
| `error_enum` | Generates `Show` formatting and constructors for `suberror` enums |
| `phf` | Compile-time CHD perfect-hash static lookup tables for string and scalar keys |
| `traverse` | Generates AST traversal and rewrite functions for mutually recursive ADTs |

### Type-level & functional

| Package | Description |
| --- | --- |
| `fp` | Higher-kinded functional traits (`Functor`, `Bifunctor`, `Applicative`, `Monad`, `Foldable`) |
| `tuple_ext` | Extended tuple and row operations (flatten, transpose, paths, set ops, and structural `Eq`/`Compare`/`Hash`/`Show`/`Debug`/`Default` protocols) |

## Test

```bash
graft_cli test --target native
# or `graft test --target native` if aliased as `graft`
```

## License

Apache-2.0. See [`LICENSE`](LICENSE).
