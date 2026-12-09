import ParserProofs.InlinePrimitiveInvokeResults

namespace ParserProofs.Runtime.InlinePrimitiveInvokeResultsFFI

open ParserProofs.InlinePrimitiveInvokeResults

@[extern "kswiftk_lean_word_plan_read_input"]
private opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
private opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def absent : UInt64 := 18446744073709551615

private def optional (word : UInt64) : Option UInt64 :=
  if word == absent then none else some word

/- Input rows are [opcode, result, operand, thrown, parameterReturn].
   Missing fields use UInt64.max. Output rows are [expression, type]. -/
private def decode (context : USize) (offset : UInt64) : Option Operation := do
  let result := readInput context (offset + 1)
  let operand := readInput context (offset + 2)
  let thrown := optional (readInput context (offset + 3))
  let parameterReturn := optional (readInput context (offset + 4))
  match (readInput context offset).toNat with
  | 0 => return .constant (← optional result) parameterReturn
  | 1 => return .copy (← optional result) (← optional operand)
  | 2 => return .redefine (← optional result)
  | 3 => return .call (optional result) (optional operand) thrown parameterReturn
  | 4 => return .virtualCall (optional result) thrown
  | _ => none

@[export kswiftk_lean_inline_primitive_invoke_results_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount % 5 != 0 then return absent
  let mut state : State := {}
  for row in [:inputCount.toNat / 5] do
    let some operation := decode context (UInt64.ofNat (row * 5)) | return absent
    state := step state operation
  let mut written : UInt64 := 0
  for (expression, fact) in state do
    if let .invokeResult type := fact then
      writeOutput context written expression
      writeOutput context (written + 1) type
      written := written + 2
  return written

end ParserProofs.Runtime.InlinePrimitiveInvokeResultsFFI
