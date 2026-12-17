import ParserProofs.BuilderReceiverConstraints

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.BuilderReceiverConstraintSelection

open BuilderReceiverConstraints

structure ScanInput where
  words : Array UInt64
  sessionSymbolCount : UInt64
  sessionVariableCount : UInt64
  constraintCount : UInt64

structure ScanResult where
  valid : Bool
  indices : Array UInt64

private def decodeRows (words : Array UInt64) (start count : Nat) :
    Option (List ConstraintFacts) := do
  let mut offset := start
  let mut rows := #[]
  for _ in [0:count] do
    let variableCount ← words[offset]?
    let parameterCount ← words[offset + 1]?
    let variableStart := offset + 2
    let parameterStart := variableStart + variableCount.toNat
    offset := parameterStart + parameterCount.toNat
    if offset > words.size then return ← none
    rows := rows.push ⟨words.extract variableStart parameterStart, words.extract parameterStart offset⟩
  if offset != words.size then return ← none
  return rows.toList

-- @describe word ParserProofs.Runtime.BuilderReceiverConstraintSelection.run
def run (input : ScanInput) : ScanResult :=
  let symbolEnd := input.sessionSymbolCount.toNat
  let variableEnd := symbolEnd + input.sessionVariableCount.toNat
  match decodeRows input.words variableEnd input.constraintCount.toNat with
  | none => ⟨false, #[]⟩
  | some rows =>
    let indices := select (input.words.extract 0 symbolEnd)
      (input.words.extract symbolEnd variableEnd) rows
    ⟨true, (indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.BuilderReceiverConstraintSelection
end

section
namespace ParserProofs.Runtime.BuilderReceiverSession

structure Input where
  finalized : Bool
  memberExtension : Bool
  classParameters : UInt64

structure Result where
  isOpen : Bool

-- @describe scalar ParserProofs.Runtime.BuilderReceiverSession.run
def run (input : Input) : Result :=
  ⟨BuilderReceiverConstraints.sessionIsOpen input.finalized
    input.memberExtension input.classParameters⟩

end ParserProofs.Runtime.BuilderReceiverSession
end

section
namespace ParserProofs.Runtime.BuilderReceiverVariableReferences

structure ScanInput where
  symbols : Array UInt64
  sessionSymbolCount : UInt64

structure ScanResult where
  referenced : Bool

-- @describe word ParserProofs.Runtime.BuilderReceiverVariableReferences.run
def run (input : ScanInput) : ScanResult :=
  let split := input.sessionSymbolCount.toNat
  ⟨BuilderReceiverConstraints.referencesSession
    (input.symbols.extract 0 split) (input.symbols.extract split input.symbols.size)⟩

end ParserProofs.Runtime.BuilderReceiverVariableReferences
end
