import ParserProofs.ConstructorResolutionPlans

namespace ParserProofs.Runtime.ObjectSuperConstructor

open ParserProofs.ObjectSuperConstructor

structure ScanInput where
  words : Array UInt64
  argumentCount : Nat

structure ScanResult where
  valid : Bool
  candidatePlusOne : Nat

private def readSignatures (words : Array UInt64) (index : Nat) :
    Nat → List Signature → Option (List Signature)
  | 0, signatures => if index == words.size then some signatures.reverse else none
  | fuel + 1, signatures =>
    if index == words.size then some signatures.reverse
    else do
      let size ← words[index]?
      if size == 0 then
        readSignatures words (index + 1) fuel (none :: signatures)
      else
        let endIndex := index + size.toNat
        if endIndex > words.size then none
        else
          let parameters := (words.extract (index + 1) endIndex).toList
          readSignatures words endIndex fuel (some parameters :: signatures)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := input.argumentCount
  if count > words.size then ⟨false, 0⟩
  else
    match readSignatures words count (words.size - count) [] with
    | none => ⟨false, 0⟩
    | some signatures =>
      let arguments := (words.extract 0 count).toList
      let candidate := select arguments signatures
      ⟨true, candidate.elim 0 (· + 1)⟩

end ParserProofs.Runtime.ObjectSuperConstructor
