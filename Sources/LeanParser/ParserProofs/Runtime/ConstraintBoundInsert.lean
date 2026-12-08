/-
Record-shaped constraint bound insertion for the generated scan binding.
Input is `[m, bound ids..., value id, relation bits...]`; the trailing array
reproduces the original `[count, result bound ids...]` encoding. Malformed
input reports valid = 0.
-/
import ParserProofs.ConstraintBoundInsert

namespace ParserProofs.Runtime.ConstraintBoundInsert

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let inputCount := input.words.size
  let inputAt := fun index => input.words.getD index 0
  if inputCount < 2 then ⟨0, #[]⟩
  else
    let m := (inputAt 0).toNat
    if inputCount != 2 + m + m * 2 then ⟨0, #[]⟩
    else
      let positions := List.range m
      let value := m
      let relBase := 2 + m
      let sub (a b : Nat) : Bool :=
        if a == value then
          if b < m then inputAt (relBase + b * 2) != 0 else false
        else if b == value then
          if a < m then inputAt (relBase + a * 2 + 1) != 0 else false
        else
          false
      let result := insertNonRedundant sub positions value
      ⟨1, (([UInt64.ofNat result.length] ++ result.map fun pos =>
        inputAt (1 + pos)) : List UInt64).toArray⟩

end ParserProofs.Runtime.ConstraintBoundInsert
