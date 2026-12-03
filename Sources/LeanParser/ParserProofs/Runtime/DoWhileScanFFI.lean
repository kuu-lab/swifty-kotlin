import ParserProofs.DoWhileScan

/-!
FFI wrapper for the do-while condition keyword scan.

Input words: `[count, startIndex, cls(0), ..., cls(count-1)]`.
Output: one word, `0` for not-found or `index + 1` for the hit.
-/
namespace ParserProofs.Runtime.DoWhileScanFFI

open ParserProofs

@[extern "kswiftk_lean_do_while_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_do_while_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_do_while_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let count := (readWord context 0).toNat
  let startIndex := (readWord context 1).toNat
  if inputCount < UInt64.ofNat (2 + count) then
    return failure
  let classes : Nat → Nat := fun i =>
    if i < count then (readWord context (UInt64.ofNat (2 + i))).toNat else 0
  let result := dwsFindWhile classes count startIndex
  let encoded : UInt64 := match result with
    | some i => UInt64.ofNat (i + 1)
    | none => 0
  writeWord context encoded
  return 1

end ParserProofs.Runtime.DoWhileScanFFI
