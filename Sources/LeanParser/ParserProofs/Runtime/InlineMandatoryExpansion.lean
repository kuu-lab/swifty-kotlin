/-
Record-shaped mandatory inline-expansion decision for the generated scalar
binding. Flags must be boolean words; out-of-range flags report valid = 0.
-/
import ParserProofs.InlineMandatoryExpansion

namespace ParserProofs.Runtime.InlineMandatoryExpansion

open ParserProofs.InlineMandatoryExpansion

structure Input where
  hasKnown : UInt64
  knownBodyless : UInt64
  declaredExists : UInt64
  declaredMatches : UInt64
  externalMatches : UInt64
  candidateCount : UInt64
  uniqueCandidateBodyless : UInt64

structure Result where
  valid : UInt64
  result : UInt64

-- @describe word
def run (input : Input) : Result :=
  if input.hasKnown > 1 || input.knownBodyless > 1 || input.declaredExists > 1
      || input.declaredMatches > 1 || input.externalMatches > 1
      || input.uniqueCandidateBodyless > 1 then ⟨0, 0⟩
  else
    let core : IMEInput := {
      hasKnown := input.hasKnown == 1
      knownBodyless := input.knownBodyless == 1
      declaredExists := input.declaredExists == 1
      declaredMatches := input.declaredMatches == 1
      externalMatches := input.externalMatches == 1
      candidateCount := input.candidateCount.toNat
      uniqueCandidateBodyless := input.uniqueCandidateBodyless == 1
    }
    ⟨1, if imeDecide core then 1 else 0⟩

end ParserProofs.Runtime.InlineMandatoryExpansion
