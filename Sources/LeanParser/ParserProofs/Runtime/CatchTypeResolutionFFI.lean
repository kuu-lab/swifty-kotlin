import ParserProofs.CatchTypeResolution

namespace ParserProofs.Runtime.CatchTypeResolutionFFI

open CatchTypeResolution

@[extern "kswiftk_lean_catch_type_lookup"]
opaque query (context : USize) (operation : UInt8) (index : USize) : IO UInt8

@[export kswiftk_lean_catch_type_resolution_compute]
def compute (context pathLength : USize) (hasType typeResolved : UInt8) : IO UInt64 := do
  let lookup : Lookup → IO Bool := fun step => do
    let matched ← match step with
      | .exact => query context 0 0
      | .scopeRoot => query context 1 0
      | .member index => query context 2 index.toUSize
    return matched != 0
  match ← resolve lookup (hasType != 0) (typeResolved != 0) pathLength.toNat with
  | .missingType => return 0
  | .unresolved => return 1
  | .resolved => return 2

end ParserProofs.Runtime.CatchTypeResolutionFFI
