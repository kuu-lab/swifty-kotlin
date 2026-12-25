import ParserProofs.OverloadResolutionPlans

namespace ParserProofs.Runtime.OnlyInputTypes

open ParserProofs.OnlyInputTypes

structure ScanInput where
  words : Array UInt64
  requiredCount : UInt64

structure ScanResult where
  valid : Bool
  accepted : Bool

/-- Required variable/type ID pairs precede the constraint operand pairs.
    Operand bit 32 tags a variable, while the low 32 bits carry its ID. -/
-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let count := input.requiredCount.toNat
  let size := input.words.size
  if size % 2 != 0 || count > size / 2 then return ⟨false, false⟩
  let word index := input.words.getD index 0
  let operand index :=
    let raw := word index
    if raw >>> 32 == 1 then Operand.variable raw.toUInt32 else Operand.type raw.toUInt32
  let required := (List.range count).map fun i => ((word (2 * i)).toUInt32, (word (2 * i + 1)).toUInt32)
  let constraints := (List.range (size / 2 - count)).map fun i =>
    let offset := 2 * (count + i)
    (operand offset, operand (offset + 1))
  return ⟨true, satisfies required constraints⟩

end ParserProofs.Runtime.OnlyInputTypes
