import ParserProofs.NamedTypeScan

/-!
FFI wrapper for the named type boundary scan.

Input words: `[count, class(0), width(0), class(1), width(1), ...]`.
Output words: `[success, consumed, nullable, segments]`.
-/
namespace ParserProofs.Runtime.NamedTypeScanFFI

open ParserProofs

@[extern "kswiftk_lean_named_type_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_named_type_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_named_type_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + 2 * count) then
    return failure
  let mut tokens : List (Nat × Nat) := []
  for i in [0:count] do
    let c := (readWord context (UInt64.ofNat (1 + 2 * i))).toNat
    let w := (readWord context (UInt64.ofNat (2 + 2 * i))).toNat
    tokens := (c, w) :: tokens
  let outcome := ntScan tokens.reverse
  writeWord context (if outcome.success then 1 else 0)
  writeWord context (UInt64.ofNat outcome.consumed)
  writeWord context (if outcome.nullable then 1 else 0)
  writeWord context (UInt64.ofNat outcome.segments)
  return 4

end ParserProofs.Runtime.NamedTypeScanFFI
