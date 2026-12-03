import ParserProofs.StatementKind

/-!
FFI wrapper for statement kind classification.

Input words: `[leadClass, childCount, bits(0), ..., bits(childCount-1)]`.
Output: one word — the encoded SKKind (0 statement, 1 ifExpr, 2 whenExpr,
3 tryExpr, 4 callExpr).
-/
namespace ParserProofs.Runtime.StatementKindFFI

open ParserProofs

@[extern "kswiftk_lean_statement_kind_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_statement_kind_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_statement_kind_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let leadClass := (readWord context 0).toNat
  let childCount := (readWord context 1).toNat
  if inputCount < UInt64.ofNat (2 + childCount) then
    return failure
  let mut children : List Nat := []
  for i in [0:childCount] do
    children := (readWord context (UInt64.ofNat (2 + i))).toNat :: children
  let kind := skClassify leadClass children.reverse
  writeWord context (UInt64.ofNat (skEncode kind))
  return 1

end ParserProofs.Runtime.StatementKindFFI
