/-
Record-shaped interface method owner selection for the generated scan binding.
Input layout `[keyCount, ownerCount, cells...]` with row-major key rows.
Malformed input reports valid = 0. The selection is emitted one word per key
(owner index, or all-ones for none) in the trailing array.
-/
import ParserProofs.InterfaceMethodSelection

namespace ParserProofs.Runtime.InterfaceMethodSelection

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  selection : Array UInt64

private def buildRows (keyCount width : Nat) (cells : List UInt64) : List (List UInt64) :=
  match keyCount with
  | 0 => []
  | remaining + 1 =>
    match cells with
    | [] => []
    | _ => cells.take width :: buildRows remaining width (cells.drop width)

-- @describe word
def run (input : Input) : Result :=
  let values := input.words.toList
  let inputAt := fun index => values.getD index 0
  if input.words.size < 2 then
    ⟨0, #[]⟩
  else
    let keyCount := (inputAt 0).toNat
    let ownerCount := (inputAt 1).toNat
    if input.words.size != 2 + keyCount * ownerCount then
      ⟨0, #[]⟩
    else
      let cells := values.drop 2
      let rows := buildRows keyCount ownerCount cells
      let matrix := rows.map fun row => row.map fun cell => cell != 0
      let selection := ParserProofs.selectOwners matrix
      let encoded := selection.map fun owner =>
        match owner with
        | some index => UInt64.ofNat index
        | none => (18446744073709551615 : UInt64)
      ⟨1, encoded.toArray⟩

end ParserProofs.Runtime.InterfaceMethodSelection
