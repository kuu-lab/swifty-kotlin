import ParserProofs.InnermostExpr

/-!
FFI wrapper for the innermost expression search.

Input words: `[count, start0, end0, id0, ..., offset]`.
Output words: `[status, exprID]` where status is 1 for a hit, 0 for no match.
-/
namespace ParserProofs.Runtime.InnermostExprFFI

open ParserProofs

@[extern "kswiftk_lean_innermost_expr_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_innermost_expr_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_innermost_expr_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (2 + 3 * count) then
    return failure
  let offset := (readWord context (UInt64.ofNat (1 + 3 * count))).toNat
  let mut entries : Array IEEntry := #[]
  for i in [0:count] do
    let base := 1 + 3 * i
    entries := entries.push ⟨
      (readWord context (UInt64.ofNat base)).toNat,
      (readWord context (UInt64.ofNat (base + 1))).toNat,
      (readWord context (UInt64.ofNat (base + 2))).toNat⟩
  match ieScan entries offset with
  | none =>
    writeWord context 0
    return 1
  | some id =>
    writeWord context 1
    writeWord context (UInt64.ofNat id)
    return 2

end ParserProofs.Runtime.InnermostExprFFI
