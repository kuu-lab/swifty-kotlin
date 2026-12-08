/- Typed record for candidate selection in the definitely-null receiver probe.
The array input is a flat row encoding: [count, hasSymbol, accessible,
isPrivate, ...three words per candidate...]. Malformed encodings are invalid;
valid selections return zero-based accessible indexes in lookup order and a
one-based inaccessible-private index so zero can represent absence. -/
import ParserProofs.DefinitelyNullReceiverMemberProbe

namespace ParserProofs.Runtime.DefinitelyNullReceiverCandidateSelection

open ParserProofs.DefinitelyNullReceiverMemberProbe

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  action : UInt64
  inaccessiblePrivateIndexPlusOne : UInt64
  accessibleIndexes : Array UInt64

private def inputAt (words : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < words.size then words[index] else 0

private def decodeFacts (words : Array UInt64) : Option (List CandidateFact) :=
  if words.size == 0 then
    none
  else
    let count := (inputAt words 0).toNat
    if words.size != 1 + count * 3 then
      none
    else
      some ((List.range count).map fun row =>
        { hasSymbol := inputAt words (1 + row * 3 + 0) != 0
          accessible := inputAt words (1 + row * 3 + 1) != 0
          isPrivate := inputAt words (1 + row * 3 + 2) != 0 })

private def encodeSelection (selection : CandidateSelection) : Result :=
  { valid := true
    action := candidateActionToUInt64 selection.action
    inaccessiblePrivateIndexPlusOne :=
      match selection.inaccessiblePrivateIndex with
      | some index => UInt64.ofNat (index + 1)
      | none => 0
    accessibleIndexes := (selection.accessibleIndexes.map UInt64.ofNat).toArray }

-- @describe word
def run (input : Input) : Result :=
  match decodeFacts input.words with
  | none => ⟨false, 0, 0, #[]⟩
  | some facts => encodeSelection (selectCandidateFacts facts)

end ParserProofs.Runtime.DefinitelyNullReceiverCandidateSelection
