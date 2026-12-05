import ParserProofs.InlineTypeSubstitution
import ParserProofs.Runtime.LeanBatch

namespace ParserProofs.Runtime.InlineTypeSubstitution

open ParserProofs.InlineTypeSubstitution

private abbrev Reader := StateT Nat IO

private def word (context : USize) : Reader UInt64 := do
  let index ← get
  let value ← LeanBatch.read context (USize.ofNat index)
  set (index + 1)
  return value

private def index (context : USize) (bound : Nat) : Reader Nat := do
  let value := (← word context).toNat
  if value < bound then return value
  throw (IO.userError "invalid inline substitution index")

private def optionalIndex (context : USize) (bound : Nat) : Reader (Option Nat) := do
  let value ← word context
  if value == UInt64.ofNat (2^64 - 1) then return none
  if value.toNat < bound then return some value.toNat
  throw (IO.userError "invalid inline substitution index")

private def readList (context : USize) (read : Reader α) : Reader (List α) := do
  let count := (← word context).toNat
  let mut values := []
  for _ in [:count] do
    values := (← read) :: values
  return values.reverse

private def readShape (context : USize) (nodeCount variableCount : Nat) : Reader Shape := do
  let readNode := index context nodeCount
  let readOptionalNode := optionalIndex context nodeCount
  match (← word context).toNat with
  | 0 => pure Shape.other
  | 1 => return Shape.variable (← index context variableCount)
  | 2 => return Shape.nominal (← word context) (← readList context readOptionalNode)
  | 3 => return Shape.function (← readOptionalNode) (← readList context readNode) (← readNode)
  | 4 => return Shape.kClass (← readNode)
  | 5 => return Shape.normalizedActual (← readNode)
  | _ => throw (IO.userError "invalid inline substitution shape")

/-
Header: node count, variable count, root count, then expected/actual index pairs.
Rows begin with a shape tag. A receiver or nominal argument without a type uses
UINT64_MAX. The output has one original actual node index (or UINT64_MAX) per variable.
-/
private def readGraph (context : USize) : Reader (Array (Option Nat)) := do
  let nodeCount := (← word context).toNat
  let variableCount := (← word context).toNat
  let readNode := index context nodeCount
  let roots ← readList context (do return (← readNode, ← readNode))
  let mut shapes := #[]
  for _ in [:nodeCount] do
    let shape ← readShape context nodeCount variableCount
    shapes := shapes.push shape
  return collect shapes roots variableCount

@[export kswiftk_lean_inline_type_substitution_compute]
def compute (context inputCount : USize) : IO Unit := do
  let (bindings, consumed) ← (readGraph context).run 0
  if consumed != inputCount.toNat then
    throw (IO.userError "trailing inline substitution input")
  for binding in bindings do
    LeanBatch.append context (UInt64.ofNat (binding.getD (2^64 - 1)))

end ParserProofs.Runtime.InlineTypeSubstitution
