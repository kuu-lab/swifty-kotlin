import ParserProofs.ExplicitTypeArgsScan

/-!
FFI wrapper for the explicit type-arguments scan.

Input words: `[count, class(0), width(0), class(1), width(1), ...]`.
Output words: `[status, consumed, typeCount, typePos(0), ...]` where status
is 1 for success and 0 for failure.
-/
namespace ParserProofs.Runtime.ExplicitTypeArgsScanFFI

open ParserProofs

@[extern "kswiftk_lean_explicit_type_args_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_explicit_type_args_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_explicit_type_args_scan_compute]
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
  match etScan tokens.reverse with
  | .failure =>
    writeWord context 0
    return 1
  | .success consumed positions =>
    writeWord context 1
    writeWord context (UInt64.ofNat consumed)
    writeWord context (UInt64.ofNat positions.length)
    for pos in positions do
      writeWord context (UInt64.ofNat pos)
    return UInt64.ofNat (3 + positions.length)

end ParserProofs.Runtime.ExplicitTypeArgsScanFFI
