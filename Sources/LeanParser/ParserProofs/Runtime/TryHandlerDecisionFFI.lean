import ParserProofs.TryHandlerDecision

/-!
FFI wrapper for the try handler acceptance decision.

Input words: `[currentClass, nextClass]`.
Output words: `[isHandlerKeyword, accepts]`.
-/
namespace ParserProofs.Runtime.TryHandlerDecisionFFI

open ParserProofs

@[extern "kswiftk_lean_try_handler_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_try_handler_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_try_handler_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let cur := (readWord context 0).toNat
  let next := (readWord context 1).toNat
  let outcome := thDecide cur next
  writeWord context (if outcome.isHandlerKeyword then 1 else 0)
  writeWord context (if outcome.accepts then 1 else 0)
  return 2

end ParserProofs.Runtime.TryHandlerDecisionFFI
