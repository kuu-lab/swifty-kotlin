import ParserProofs.SyntheticCompanionInitialization

namespace ParserProofs.Runtime.SyntheticCompanionInitialization

open ParserProofs.SyntheticCompanionInitialization

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  plan : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def boolWord (word : UInt64) : Option Bool :=
  if word == 0 then some false
  else if word == 1 then some true
  else none

private def ownerKindOf (word : UInt64) : Option OwnerKind :=
  match word with
  | 0 => some .ineligible
  | 1 => some .classNominal
  | 2 => some .interface
  | 3 => some .enumClass
  | _ => none

private def natListFrom (words : Array UInt64) (start count : Nat) : List Nat :=
  (List.range count).map fun index => (wordAt words (start + index)).toNat

private def decodeRows (words : Array UInt64) (cursor : Nat) :
    Nat → Option (List Candidate × Nat)
  | 0 => some ([], cursor)
  | remaining + 1 => do
    guard (cursor + 8 ≤ words.size)
    let symbolWord := wordAt words cursor
    guard (symbolWord ≤ 0x7fffffff)
    let isObject ← boolWord (wordAt words (cursor + 1))
    let isSynthetic ← boolWord (wordAt words (cursor + 2))
    let isExpect ← boolWord (wordAt words (cursor + 3))
    let isExternal ← boolWord (wordAt words (cursor + 4))
    let ownerKind ← ownerKindOf (wordAt words (cursor + 5))
    let ownerCompanionMatches ← boolWord (wordAt words (cursor + 6))
    let keyCount := (wordAt words (cursor + 7)).toNat
    let keyStart := cursor + 8
    let next := keyStart + keyCount
    guard (next ≤ words.size)
    let key := natListFrom words keyStart keyCount
    guard (key.all (· ≤ 0x10ffff))
    let (rest, finalCursor) ← decodeRows words next remaining
    return (⟨symbolWord.toNat, isObject, isSynthetic, isExpect, isExternal,
      ownerKind, ownerCompanionMatches, key⟩ :: rest, finalCursor)

private def decode (words : Array UInt64) : Option (List Candidate × List Nat × List Nat) := do
  guard (1 ≤ words.size)
  let referenceCount := (wordAt words 0).toNat
  let (references, setCursor) ← decodeRows words 1 referenceCount
  guard (setCursor < words.size)
  let globalCount := (wordAt words setCursor).toNat
  let globalsStart := setCursor + 1
  let nominalCountIndex := globalsStart + globalCount
  guard (nominalCountIndex < words.size)
  let nominalCount := (wordAt words nominalCountIndex).toNat
  let nominalsStart := nominalCountIndex + 1
  let finalCursor := nominalsStart + nominalCount
  guard (finalCursor == words.size)
  return (references, natListFrom words globalsStart globalCount,
    natListFrom words nominalsStart nominalCount)

/-- Input layout: reference row count, then rows of
    `symbol object synthetic expect external ownerKind ownerMatch keyCount keyScalars`,
    followed by existing-global count and IDs and existing-nominal count and IDs.
    Output plan entries are `(symbol, emitNominal)` pairs in generation order. -/
-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, #[]⟩
  | some (references, existingGlobals, existingNominals) =>
    ⟨1, (encodePlan (synthesisPlan references existingGlobals existingNominals)).toArray⟩

end ParserProofs.Runtime.SyntheticCompanionInitialization
