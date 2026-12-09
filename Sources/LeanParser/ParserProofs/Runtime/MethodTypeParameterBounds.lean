import Std.Data.HashSet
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
-- @describe word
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
      let declared := words.extract declaredStart storedStart
      let stored := words.extract storedStart rowEnd
      let mut declaredSet : Std.HashSet UInt64 := {}
      for bound in declared do
        declaredSet := declaredSet.insert bound
      let mut merged := #[]
      for bound in declared do
        merged := merged.push bound
      for bound in stored do
        if !declaredSet.contains bound then
          merged := merged.push bound
      if merged.isEmpty then
        merged := merged.push input.defaultBound
      output := output.push merged.size.toUInt64
      for bound in merged do
        output := output.push bound
    cursor := rowEnd
  if cursor != words.size then return ⟨false, #[]⟩
  return ⟨true, output⟩

end ParserProofs.Runtime.MethodTypeParameterBounds
