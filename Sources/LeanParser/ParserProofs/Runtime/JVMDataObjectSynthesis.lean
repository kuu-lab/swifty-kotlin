import ParserProofs.JVMDataObjectSynthesis

namespace ParserProofs.Runtime.JVMDataObjectSynthesis

open ParserProofs.JVMDataObjectSynthesis

structure Input where
  values : Array UInt64

structure Result where
  valid : Bool
  mask : UInt64

private def readList (values : Array UInt64) (offset : Nat) : Option (List Nat × Nat) := do
  let size ← values[offset]?
  let start := offset + 1
  let stop := start + size.toNat
  if stop > values.size then none
  else some ((values.extract start stop).toList.map UInt64.toNat, stop)

-- Node count followed by one row per nominal, starting with the data object.
-- Each row is a length-prefixed list of (signature index * 2 + final bit)
-- followed by a length-prefixed list of parent indices. The data object's
-- existing declarations carry the final bit because they always block synthesis.
private def decode (values : Array UInt64) : Option (Array Nominal) := do
  let count := (← values[0]?).toNat
  if count == 0 || count > (values.size - 1) / 2 then failure
  let mut offset := 1
  let mut nominals := #[]
  for _ in [0:count] do
    let (methods, next) ← readList values offset
    let (parents, endPos) ← readList values next
    if methods.any (· ≥ 6) || parents.any (· ≥ count) then failure
    nominals := nominals.push ⟨methods.map (fun word => (word / 2, word % 2 == 1)), parents⟩
    offset := endPos
  if offset != values.size then none else some nominals

-- @describe word
def run (input : Input) : Result :=
  match decode input.values with
  | none => ⟨false, 0⟩
  | some nominals =>
    let mask := [0, 1, 2].foldl (fun mask method =>
      if shouldSynthesize method nominals then mask + 2 ^ method else mask) 0
    ⟨true, mask.toUInt64⟩

end ParserProofs.Runtime.JVMDataObjectSynthesis
