import ParserProofs.DeflateBackReference

namespace ParserProofs.Runtime.DeflateBackReferenceFFI

open ParserProofs.DeflateBackReference

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/--
Write 288 length entries followed by 32 distance entries, indexed by raw symbol.
Each entry is `[base, extraBitCount]`. A zero base indicates an unused symbol.
-/
@[export kswiftk_lean_deflate_back_reference_tables_compute]
def compute (context : USize) (_inputCount : UInt64) : IO UInt64 := do
  let entries := (List.range 288).map lengthCode ++ (List.range 32).map distanceCode
  for (entry, index) in entries.zipIdx do
    let code := entry.getD ⟨0, 0⟩
    writeOutput context (UInt64.ofNat (2 * index)) (UInt64.ofNat code.base)
    writeOutput context (UInt64.ofNat (2 * index + 1)) (UInt64.ofNat code.extraBitCount)
  return UInt64.ofNat (2 * entries.length)

end ParserProofs.Runtime.DeflateBackReferenceFFI
