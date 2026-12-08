/-
Record-shaped finally-cleanup plan for the generated scan binding.
Input layout `[scopeCount, destPos, scopeFlags...]`; malformed input reports
valid = 0. The plan indices are emitted in the trailing array.
-/
import ParserProofs.FinallyCleanupPlan

namespace ParserProofs.Runtime.FinallyCleanupPlan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  plan : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let values := input.words.toList
  let inputAt := fun index => values.getD index 0
  if input.words.size < 2 then
    ⟨0, #[]⟩
  else
    let scopeCount := (inputAt 0).toNat
    let destPos := (inputAt 1).toNat
    if input.words.size != 2 + scopeCount then
      ⟨0, #[]⟩
    else
      let scopes := (List.range scopeCount).map fun index =>
        inputAt (2 + index) != 0
      let plan := ParserProofs.cleanupIndices scopes destPos
      ⟨1, (plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.FinallyCleanupPlan
