import ParserProofs.UnnamedInternalFunctionResolution

namespace ParserProofs.Runtime.UnnamedInternalFunctionResolution

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  selectedIndexPlusOne : UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def malformed : ScanResult := ⟨0, 0⟩

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  if words.size < 2 then malformed else
  let argumentCount := (wordAt words 0).toNat
  let candidateCount := (wordAt words 1).toNat
  let expectedSize := 2 + argumentCount * 2 + candidateCount * argumentCount
  if words.size != expectedSize then malformed else
  let flagsValid := (Array.range argumentCount).all fun index =>
    wordAt words (2 + index * 2) <= 1
  if !flagsValid then malformed else
  let arguments := (Array.range argumentCount).map fun index =>
    let known := wordAt words (2 + index * 2) == 1
    let typeID := wordAt words (3 + index * 2)
    if known then some typeID else none
  let candidateBase := 2 + argumentCount * 2
  let candidates := (Array.range candidateCount).map fun candidateIndex =>
    (Array.range argumentCount).map fun argumentIndex =>
      wordAt words (candidateBase + candidateIndex * argumentCount + argumentIndex)
  let selectedIndexPlusOne := match ParserProofs.UnnamedInternalFunctionResolution.select arguments candidates with
    | some index => UInt64.ofNat (index + 1)
    | none => 0
  ⟨1, selectedIndexPlusOne⟩

end ParserProofs.Runtime.UnnamedInternalFunctionResolution
