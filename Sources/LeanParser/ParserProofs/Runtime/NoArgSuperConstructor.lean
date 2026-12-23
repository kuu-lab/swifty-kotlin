import ParserProofs.ConstructorResolutionPlans

namespace ParserProofs.Runtime.NoArgSuperConstructor

open ParserProofs.NoArgSuperConstructor

structure Input where
  candidates : Array UInt64
  candidateCount : UInt64
  isEnum : Bool

structure Result where
  kind : UInt8
  index : UInt64

/- Constructor rows contain arity, supplied flag count, and one word per supplied flag. -/
private def decodeCandidates (words : Array UInt64) (count : Nat) : Option (List Candidate) := do
  let mut offset := 0
  let mut candidates := #[]
  for _ in [:count] do
    let arity ← words[offset]?
    let flagCount ← words[offset + 1]?
    let endOffset := offset + 2 + flagCount.toNat
    if endOffset > words.size then
      return ← none
    let flags := (words.extract (offset + 2) endOffset).toList.map (· == 1)
    candidates := candidates.push ⟨arity.toNat, flags⟩
    offset := endOffset
  if offset == words.size then some candidates.toList else none

-- @describe word
def run (input : Input) : Result :=
  match decodeCandidates input.candidates input.candidateCount.toNat with
  | none => ⟨0, 0⟩
  | some candidates =>
    match plan candidates input.isEnum with
    | .delegate index => ⟨1, index.toUInt64⟩
    | .implicitEnumSuper => ⟨2, 0⟩
    | .missingSuper => ⟨3, 0⟩

end ParserProofs.Runtime.NoArgSuperConstructor
