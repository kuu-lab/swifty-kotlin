import ParserProofs.CatchParameter

/-!
FFI wrapper for the catch parameter boundary scan.

Input words: `[count, annotationWidth, typeWidth, typeSuccess, tokenClass(0), ..., tokenClass(count-1)]`.
Output words: `[hasOpenParen, namePresent, colonPresent, diagDeclare, diagExpectColon,
  diagExpectType, diagExpectClose, consumed]`.
-/
namespace ParserProofs.Runtime.CatchParameterFFI

open ParserProofs

@[extern "kswiftk_lean_catch_parameter_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_catch_parameter_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_catch_parameter_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 4 then
    return failure
  let count := (readWord context 0).toNat
  let annotationWidth := (readWord context 1).toNat
  let typeWidth := (readWord context 2).toNat
  let typeSuccess := (readWord context 3).toNat != 0
  if inputCount < UInt64.ofNat (4 + count) then
    return failure
  let mut tokens : List Nat := []
  for i in [0:count] do
    tokens := (readWord context (UInt64.ofNat (4 + i))).toNat :: tokens
  let outcome := catchParamScan { tokens := tokens.reverse, annotationWidth, typeWidth, typeSuccess }
  writeWord context (if outcome.hasOpenParen then 1 else 0)
  writeWord context (if outcome.namePresent then 1 else 0)
  writeWord context (if outcome.colonPresent then 1 else 0)
  writeWord context (if outcome.diagDeclare then 1 else 0)
  writeWord context (if outcome.diagExpectColon then 1 else 0)
  writeWord context (if outcome.diagExpectType then 1 else 0)
  writeWord context (if outcome.diagExpectClose then 1 else 0)
  writeWord context (UInt64.ofNat outcome.consumed)
  return 8

end ParserProofs.Runtime.CatchParameterFFI
