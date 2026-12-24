import ParserProofs.LinkageAndOverridePlans

namespace ParserProofs.Runtime.VtableOverrideMatching

open ParserProofs.VtableOverrideMatching

structure ScanInput where
  words : Array UInt64
  preferSoleCandidate : UInt8

structure ScanResult where
  valid : UInt8
  found : UInt8
  slot : UInt64

/- The word stream contains the target arity and type IDs, then the candidate count
   and rows of (slot, arity, parameter patterns). Type ID zero marks a wildcard
   on the candidate side. All concrete type IDs are encoded as nonzero words. -/
private def decodeCandidates (words : Array UInt64) (cursor : Nat) (acc : List Candidate) :
    Nat → Option (List Candidate)
  | 0 => if cursor == words.size then some acc.reverse else none
  | count + 1 => do
      let slot ← words[cursor]?
      let arity ← words[cursor + 1]?
      let start := cursor + 2
      let next := start + arity.toNat
      if next > words.size then none else
        decodeCandidates words next (⟨slot, (words.extract start next).toList⟩ :: acc) count

private def decode (words : Array UInt64) : Option (List UInt64 × List Candidate) := do
  let arity ← words[0]?
  let endTarget := 1 + arity.toNat
  let count ← words[endTarget]?
  let candidates ← decodeCandidates words (endTarget + 1) [] count.toNat
  some ((words.extract 1 endTarget).toList, candidates)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, 0, 0⟩
  | some (target, candidates) =>
      match selectSlot (input.preferSoleCandidate != 0) target candidates with
      | none => ⟨1, 0, 0⟩
      | some slot => ⟨1, 1, slot⟩

end ParserProofs.Runtime.VtableOverrideMatching
