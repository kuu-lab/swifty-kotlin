import ParserProofs.InlineCopyTargetTypeUpdate

namespace ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI

open ParserProofs.InlineCopyTargetTypeUpdate

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readBool (context : USize) (index : Nat) : Option Bool := do
  let word := (readInput context index.toUInt64).toNat
  guard (word ≤ 1)
  return word == 1

private def decisionWord : Decision → UInt64
  | .keep => 0
  | .setTargetType => 1
  | .rebindTarget => 2

@[export kswiftk_lean_inline_copy_target_type_update_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount.toNat != 6 then
    return failure
  let some isUnitPlaceholder := readBool context 0 | return failure
  let some sourceIsUnit := readBool context 1 | return failure
  let some sourceMatchesInlineReturn := readBool context 2 | return failure
  let some targetHasExpression := readBool context 3 | return failure
  let some targetHasType := readBool context 4 | return failure
  let some targetTypeMatchesSource := readBool context 5 | return failure
  let input : Input := {
    isUnitPlaceholder := isUnitPlaceholder
    sourceIsUnit := sourceIsUnit
    sourceMatchesInlineReturn := sourceMatchesInlineReturn
    targetHasExpression := targetHasExpression
    targetHasType := targetHasType
    targetTypeMatchesSource := targetTypeMatchesSource
  }
  writeOutput context 0 (decisionWord (decide input))
  return 1

end ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI
