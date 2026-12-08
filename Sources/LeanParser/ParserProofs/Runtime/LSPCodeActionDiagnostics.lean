import ParserProofs.LSPCodeActionFilter

open ParserProofs.LSPCodeActionFilter

namespace ParserProofs.Runtime.LSPCodeActionDiagnostics

structure Input where
  words : Array UInt64
  candidateCount : UInt64
  startLine : UInt64
  startCharacter : UInt64
  endLine : UInt64
  endCharacter : UInt64

structure Result where
  valid : Bool
  indices : Array UInt64

/- Each row is [startLine, startCharacter, endLine, endCharacter, code].
   Candidate rows precede the client diagnostic context. -/
private def readDiagnostic (words : Array UInt64) (index : Nat) : DiagnosticKey :=
  let base := index * 5
  ⟨⟨⟨words[base]!, words[base + 1]!⟩, ⟨words[base + 2]!, words[base + 3]!⟩⟩, words[base + 4]!⟩

-- @describe word
def run (input : Input) : Result := Id.run do
  let candidateCount := input.candidateCount.toNat
  let rowCount := input.words.size / 5
  if input.words.size % 5 != 0 || candidateCount > rowCount then
    return ⟨false, #[]⟩
  let request : Range := ⟨⟨input.startLine, input.startCharacter⟩, ⟨input.endLine, input.endCharacter⟩⟩
  let rows := (List.range rowCount).map (readDiagnostic input.words)
  let indices := matchingIndices (diagnosticMatches request (rows.drop candidateCount)) (rows.take candidateCount)
  return ⟨true, indices.toArray.map UInt64.ofNat⟩

end ParserProofs.Runtime.LSPCodeActionDiagnostics
