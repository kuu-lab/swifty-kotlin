import ParserProofs.ContinuationBoundary

/-!
FFI wrapper for the continuation boundary decision.

Input words: `[prevCount, prevClass(0), ..., prevClass(prevCount-1), nextFirst, nextSecond, oracle]`.
Output words: `[decision]` (1 = merge/continuation, 0 = boundary).
-/
namespace ParserProofs.Runtime.ContinuationBoundaryFFI

open ParserProofs

@[extern "kswiftk_lean_continuation_boundary_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_continuation_boundary_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_continuation_boundary_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 4 then
    return failure
  let prevCount := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (4 + prevCount) then
    return failure
  let mut prevClasses : List Nat := []
  for i in [0:prevCount] do
    prevClasses := (readWord context (UInt64.ofNat (1 + i))).toNat :: prevClasses
  let prevLast := match prevClasses with
    | last :: _ => last
    | [] => 0
  let prevPrev := match prevClasses with
    | _ :: secondLast :: _ => secondLast
    | _ => 0
  let prev := prevClasses.reverse
  let nextFirst := (readWord context (UInt64.ofNat (1 + prevCount))).toNat
  let nextSecond := (readWord context (UInt64.ofNat (2 + prevCount))).toNat
  let oracle := (readWord context (UInt64.ofNat (3 + prevCount))).toNat
  let decision := cbDecide prev prevLast prevPrev nextFirst nextSecond oracle
  writeWord context (if decision then 1 else 0)
  return 1

end ParserProofs.Runtime.ContinuationBoundaryFFI
