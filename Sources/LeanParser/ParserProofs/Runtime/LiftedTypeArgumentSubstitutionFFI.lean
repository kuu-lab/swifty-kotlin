import ParserProofs.LiftedTypeArgumentSubstitution
import ParserProofs.Runtime.LeanBatch

namespace ParserProofs.Runtime.LiftedTypeArgumentSubstitutionFFI

open LiftedTypeArgumentSubstitution

private def readVariables (context : USize) (stop : Nat) : IO (List (Option UInt32)) := do
  let mut cells := []
  for index in [1:stop] do
    let cell ← LeanBatch.read context index.toUSize
    if cell == UInt64.ofNat (UInt64.size - 1) then
      cells := none :: cells
    else if cell.toNat < UInt32.size then
      cells := some cell.toUInt32 :: cells
    else
      throw (IO.userError "Invalid lifted type argument substitution variable")
  return cells.reverse

private def decodeArgument (cell : UInt64) : IO Argument :=
  match (cell >>> 32).toNat with
  | 0 => pure (.invariant cell.toUInt32)
  | 1 => pure (.out cell.toUInt32)
  | 2 => pure (.«in» cell.toUInt32)
  | 3 => pure .star
  | _ => throw (IO.userError "Invalid lifted type argument projection")

@[export kswiftk_lean_lifted_type_argument_substitution_compute]
def compute (context inputCount : USize) : IO Unit := do
  let variableCount := (← LeanBatch.read context 0).toNat
  let argumentStart := 1 + variableCount
  if argumentStart > inputCount.toNat then
    throw (IO.userError "Truncated lifted type argument substitution variables")
  let variables ← readVariables context argumentStart
  let mut arguments := []
  for index in [argumentStart:inputCount.toNat] do
    let argument ← decodeArgument (← LeanBatch.read context index.toUSize)
    arguments := argument :: arguments
  for (typeVar, type) in substitutions variables arguments.reverse do
    LeanBatch.append context typeVar.toUInt64
    LeanBatch.append context type.toUInt64

end ParserProofs.Runtime.LiftedTypeArgumentSubstitutionFFI
