import ParserProofs.MethodTypeParameterBounds

namespace ParserProofs.Runtime.MethodTypeParameterBounds

open ParserProofs.MethodTypeParameterBounds

structure ScanInput where
  words : Array UInt64
  binderCount : UInt64
  classBinderCount : UInt64
  defaultBound : UInt64

structure ScanResult where
  valid : Bool
  bounds : Array UInt64

-- Input rows are [declared count, stored count, declared IDs..., stored IDs...].
-- Output rows are [bound count, bound IDs...], one per method binder.
def run (input : ScanInput) : ScanResult := Id.run do
  let words := input.words
  let binderCount := input.binderCount.toNat
  if binderCount > words.size / 2 then return ⟨false, #[]⟩
  let mut cursor := 0
  let mut output := #[]
  for binder in [0:binderCount] do
    if cursor + 2 > words.size then return ⟨false, #[]⟩
    let declaredStart := cursor + 2
    let storedStart := declaredStart + (words.getD cursor 0).toNat
    let rowEnd := storedStart + (words.getD (cursor + 1) 0).toNat
    if rowEnd > words.size then return ⟨false, #[]⟩
    if binder >= input.classBinderCount.toNat then
      let declared := (words.extract declaredStart storedStart).toList
      let stored := (words.extract storedStart rowEnd).toList
      let bounds := merge input.defaultBound declared stored
      output := (output.push bounds.length.toUInt64).appendList bounds
    cursor := rowEnd
  if cursor != words.size then return ⟨false, #[]⟩
  return ⟨true, output⟩

end ParserProofs.Runtime.MethodTypeParameterBounds
