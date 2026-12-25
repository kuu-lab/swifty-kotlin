import ParserProofs.LSPProtocolPlans

set_option warningAsError true

section

/- Original module: DocumentSymbolPlan. -/

namespace ParserProofs.Runtime.DocumentSymbolPlan

open ParserProofs.DocumentSymbolPlan

structure ScanInput where
  words : Array UInt64
  children : UInt64

structure ScanResult where
  words : Array UInt64

private def decodeShape : UInt64 → Option Shape
  | 0 => some .classDecl
  | 1 => some .enumClass
  | 2 => some .interfaceDecl
  | 3 => some .objectDecl
  | 4 => some .functionDecl
  | 5 => some .immutableProperty
  | 6 => some .mutableProperty
  | 7 => some .typeAlias
  | 8 => some .enumEntry
  | _ => none

private def decodeRole : UInt64 → Option Role
  | 0 => some .topLevel
  | 1 => some .enumEntry
  | 2 => some .memberProperty
  | 3 => some .memberFunction
  | 4 => some .nestedClass
  | 5 => some .nestedObject
  | 6 => some .companion
  | _ => none

-- @describe word ParserProofs.Runtime.DocumentSymbolPlan.run
def run (input : ScanInput) : ScanResult := Id.run do
  if input.words.size % 4 != 0 || input.children > 1 then return ⟨#[]⟩
  let count := input.words.size / 4
  let mut candidates := []
  for index in [0:count] do
    let base := index * 4
    let some shape := decodeShape input.words[base]!
      | return ⟨#[]⟩
    let some role := decodeRole input.words[base + 1]!
      | return ⟨#[]⟩
    candidates := ⟨index.toUInt64, input.words[base + 2]!, input.words[base + 3]!, shape, role⟩ ::
      candidates
  let mut words := Array.mkEmpty (2 * count)
  for candidate in order (input.children == 1) candidates.reverse do
    words := (words.push candidate.index).push (symbolKind candidate.shape candidate.role)
  return ⟨words⟩

end ParserProofs.Runtime.DocumentSymbolPlan

end

section

/- Original module: LSPCodeActionDiagnosticsToKinds. -/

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

end

section

/- Original module: LSPCodeActionRequestRange. -/

namespace ParserProofs.Runtime.LSPCodeActionRequestRange

open ParserProofs.LSPCodeActionFilter

structure Input where
  startLine : UInt64
  startCharacter : UInt64
  endLine : UInt64
  endCharacter : UInt64
  documentEndLine : UInt64
  documentEndCharacter : UInt64

structure Result where
  accepted : Bool

-- @describe scalar ParserProofs.Runtime.LSPCodeActionRequestRange.run
def run (input : Input) : Result :=
  ⟨requestRangeIsValid
    ⟨⟨input.startLine, input.startCharacter⟩, ⟨input.endLine, input.endCharacter⟩⟩
    ⟨input.documentEndLine, input.documentEndCharacter⟩⟩

end ParserProofs.Runtime.LSPCodeActionRequestRange

end
