import ParserProofs.InlineGenericTypePlans
import ParserProofs.Runtime.LeanBatch
import ParserProofs.Runtime.WordReader
import Std.Data.HashMap

namespace ParserProofs.Runtime.InlineTypeSubstitution

open ParserProofs.InlineTypeSubstitution

open ParserProofs.Runtime.WordReader (Reader word index counted decodeAll)

private def optionalIndex (bound : Nat) : Reader (Option Nat) := do
  let value ← word
  if value == UInt64.ofNat (2^64 - 1) then return none
  if value.toNat < bound then return some value.toNat
  failure

private def readShape (nodeCount variableCount : Nat) : Reader Shape := do
  let readNode := index nodeCount
  let readOptionalNode := optionalIndex nodeCount
  match (← word).toNat with
  | 0 => pure Shape.other
  | 1 => return Shape.variable (← index variableCount)
  | 2 => return Shape.nominal (← word) (← counted readOptionalNode)
  | 3 => return Shape.function (← readOptionalNode) (← counted readNode) (← readNode)
  | 4 => return Shape.kClass (← readNode)
  | 5 => return Shape.normalizedActual (← readNode)
  | _ => failure

/-
Header: node count, variable count, root count, then expected/actual index pairs.
Rows begin with a shape tag. A receiver or nominal argument without a type uses
UINT64_MAX. Output is sorted (variable slot, actual node) pairs. Compact only
the variable slots present in the shapes, so a raw caller cannot allocate an
array based solely on the declared variable count.
-/
private def readGraph : Reader (Array UInt64) := do
  let nodeCount := (← word).toNat
  let variableCount := (← word).toNat
  let readNode := index nodeCount
  let roots ← counted (do return (← readNode, ← readNode))
  guard (nodeCount ≤ (← read).size - (← get))
  let mut shapes := #[]
  let mut slots : Array Nat := #[]
  let mut compact : Std.HashMap Nat Nat := {}
  for _ in [:nodeCount] do
    let shape ← readShape nodeCount variableCount
    if let .variable slot := shape then
      let index := compact[slot]?.getD slots.size
      if index == slots.size then
        compact := compact.insert slot index
        slots := slots.push slot
      shapes := shapes.push (.variable index)
    else
      shapes := shapes.push shape
  let bindings := collect shapes roots slots.size
  let mut pairs : Array (Nat × Nat) := #[]
  for i in [:bindings.size] do
    if let some actual := bindings[i]! then
      pairs := pairs.push (slots[i]!, actual)
  let mut output := #[]
  for (slot, node) in pairs.qsort (fun a b => a.1 < b.1) do
    output := output.push slot.toUInt64 |>.push node.toUInt64
  return output

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  pairs : Array UInt64

private def plan (words : Array UInt64) : Option (Array UInt64) :=
  decodeAll readGraph words

-- @describe word ParserProofs.Runtime.InlineTypeSubstitution.run
def run (input : Input) : Result :=
  match plan input.words with
  | none => ⟨false, #[]⟩
  | some pairs => ⟨true, pairs⟩

end ParserProofs.Runtime.InlineTypeSubstitution
