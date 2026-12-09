set_option warningAsError true

namespace ParserProofs.WasmFunctionName

inductive Query where
  | namespaceSeparator
  | syntheticIDSuffix
  | numberSuffix
  | syntheticPrefix

def demangledEnd (find : Query → UInt64 → Option UInt64) (endOffset : UInt64) : UInt64 :=
  let nameEnd := (find .namespaceSeparator endOffset).getD endOffset
  match find .syntheticIDSuffix nameEnd with
  | some start => start
  | none =>
    if (find .syntheticPrefix nameEnd).isSome then nameEnd
    else (find .numberSuffix nameEnd).getD nameEnd

theorem syntheticIDPreservesNumericNameTail
    (find : Query → UInt64 → Option UInt64) (endOffset nameEnd start : UInt64)
    (namespaceEnd : (find .namespaceSeparator endOffset).getD endOffset = nameEnd)
    (syntheticID : find .syntheticIDSuffix nameEnd = some start) :
    demangledEnd find endOffset = start := by
  simp [demangledEnd, namespaceEnd, syntheticID]

theorem syntheticNameKeepsNumericSuffix
    (find : Query → UInt64 → Option UInt64) (endOffset nameEnd : UInt64)
    (namespaceEnd : (find .namespaceSeparator endOffset).getD endOffset = nameEnd)
    (noSyntheticID : find .syntheticIDSuffix nameEnd = none)
    (syntheticPrefix : (find .syntheticPrefix nameEnd).isSome = true) :
    demangledEnd find endOffset = nameEnd := by
  simp [demangledEnd, namespaceEnd, noSyntheticID, syntheticPrefix]

theorem regularNameUsesNumericSuffixWithinNamespaceBoundary
    (find : Query → UInt64 → Option UInt64) (endOffset nameEnd : UInt64)
    (namespaceEnd : find .namespaceSeparator endOffset = some nameEnd)
    (noSyntheticID : find .syntheticIDSuffix nameEnd = none)
    (noSyntheticPrefix : find .syntheticPrefix nameEnd = none) :
    demangledEnd find endOffset = (find .numberSuffix nameEnd).getD nameEnd := by
  simp [demangledEnd, namespaceEnd, noSyntheticID, noSyntheticPrefix]

end ParserProofs.WasmFunctionName
