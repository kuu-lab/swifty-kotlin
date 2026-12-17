import ParserProofs.LSPCodeActionFilter

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

-- @describe word ParserProofs.Runtime.LSPCodeActionDiagnostics.run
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
end

section
open ParserProofs.LSPCodeActionFilter

namespace ParserProofs.Runtime.LSPCodeActionKinds

structure Input where
  words : Array UInt64
  candidateCount : UInt64

structure Result where
  valid : Bool
  indices : Array UInt64

/- Length-prefixed sequences of Swift character IDs. Each candidate has one
   sequence. Each requested selector has an exact and a descendant sequence. -/
private def readKinds (words : Array UInt64) : Option (List (List UInt64)) := do
  let mut cursor := 0
  let mut kinds := []
  for _ in [:words.size] do
    if cursor == words.size then
      break
    let count := words[cursor]!.toNat
    let start := cursor + 1
    let stop := start + count
    guard (stop <= words.size)
    kinds := (words.extract start stop).toList :: kinds
    cursor := stop
  return kinds.reverse

private def readSelectors : List (List UInt64) → List KindSelector → Option (List KindSelector)
  | [], selectors => some selectors.reverse
  | exact :: descendant :: rest, selectors => readSelectors rest (⟨exact, descendant⟩ :: selectors)
  | [_], _ => none

-- @describe word ParserProofs.Runtime.LSPCodeActionKinds.run
def run (input : Input) : Result := Id.run do
  let some kinds := readKinds input.words | return ⟨false, #[]⟩
  let count := input.candidateCount.toNat
  if count > kinds.length then
    return ⟨false, #[]⟩
  let some selectors := readSelectors (kinds.drop count) [] | return ⟨false, #[]⟩
  let indices := matchingIndices (kindMatches selectors) (kinds.take count)
  return ⟨true, indices.toArray.map UInt64.ofNat⟩

end ParserProofs.Runtime.LSPCodeActionKinds
end
