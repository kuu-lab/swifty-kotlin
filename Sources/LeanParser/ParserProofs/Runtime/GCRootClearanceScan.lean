/-
Record-shaped GC root clearance scan for the generated word binding.
Input is the flat encoding: [rootCount, candidateCount, valueCount,
candidates..., live flags..., slots...]. Invalid encodings yield valid = 0.
Output is the plan words (the original ABI prepended the count, which the
array length already carries).
-/
import ParserProofs.GCRootClearance

namespace ParserProofs.Runtime.GCRootClearanceScan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  plan : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def natSlice (values : Array UInt64) (start count : Nat) : List Nat :=
  (List.range count).map fun index => (inputAt values (start + index)).toNat

-- @describe word
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 3 then ⟨0, #[]⟩ else
  let rootCount := (inputAt values 0).toNat
  let candidateCount := (inputAt values 1).toNat
  let valueCount := (inputAt values 2).toNat
  if values.size != 3 + candidateCount + valueCount * 2 then ⟨0, #[]⟩ else
  let candidates := natSlice values 3 candidateCount
  let live := ((List.range valueCount).map fun index => inputAt values (3 + candidateCount + index) != 0).toArray
  let slots := (natSlice values (3 + candidateCount + valueCount) valueCount).toArray
  let plan := ParserProofs.GCRootClearance.clearancePlan candidates live slots rootCount
  ⟨1, (plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.GCRootClearanceScan
