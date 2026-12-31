import ParserProofs.LinkageAndOverridePlans

set_option warningAsError true

section

/- Original module: MethodUpperBoundSets. -/

/-
Record-shaped method upper bound set matching for the generated word binding.
The input is the flat variable-length encoding the caller already builds:
nPairs, pairs (2 words each), nBinders, then per binder countL, ids, countR, ids.
-/

namespace ParserProofs.Runtime.MethodUpperBoundSets

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  matched : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def idsFrom (words : Array UInt64) (start count : Nat) : List Nat :=
  (List.range count).map fun i => (wordAt words (start + i)).toNat

-- @describe word ParserProofs.Runtime.MethodUpperBoundSets.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let nPairs := (wordAt words 0).toNat
  let pairsStart := 1
  let binderCountIdx := pairsStart + nPairs * 2
  let eqPair (a b : Nat) : Bool :=
    (List.range nPairs).any fun i =>
      (wordAt words (pairsStart + i * 2)).toNat == a &&
        (wordAt words (pairsStart + i * 2 + 1)).toNat == b
  let nBinders := (wordAt words binderCountIdx).toNat
  let rec loop (cursor : Nat) (remaining : Nat) (acc : Bool) : Bool × Nat :=
    match remaining with
    | 0 => (acc, cursor)
    | remaining + 1 =>
      let countL := (wordAt words cursor).toNat
      let ls := idsFrom words (cursor + 1) countL
      let cursor2 := cursor + 1 + countL
      let countR := (wordAt words cursor2).toNat
      let rs := idsFrom words (cursor2 + 1) countR
      loop (cursor2 + 1 + countR) remaining (acc && boundsMatch eqPair ls rs)
  let (result, cursor) := loop (binderCountIdx + 1) nBinders true
  let valid := cursor == words.size && words.size >= binderCountIdx + 1
  ⟨if result then 1 else 0, if valid then 1 else 0⟩

end ParserProofs.Runtime.MethodUpperBoundSets

end

section

/- Original module: NearestOverrideCandidatesFFI. -/

namespace ParserProofs.Runtime.NearestOverrideCandidatesFFI

@[extern "kswiftk_lean_nearest_override_read_members"]
opaque readMembers (context : USize) (owner : UInt32) (wantMatches : Bool) : IO (Array UInt32)

-- @describe borrowedQueryScan ParserProofs.Runtime.NearestOverrideCandidatesFFI.compute ParserProofs.Runtime.NearestOverrideCandidatesFFI.readMembers
@[export kswiftk_lean_nearest_override_compute]
def compute (context : USize) (owner : UInt32) : IO (Array UInt32) :=
  NearestOverrideCandidates.collectWith
    (fun node => readMembers context node false)
    (fun node => readMembers context node true)
    owner

end ParserProofs.Runtime.NearestOverrideCandidatesFFI

end

section

/- Original module: VtableOverrideMatching. -/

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

-- @describe word ParserProofs.Runtime.VtableOverrideMatching.run
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, 0, 0⟩
  | some (target, candidates) =>
      match selectSlot (input.preferSoleCandidate != 0) target candidates with
      | none => ⟨1, 0, 0⟩
      | some slot => ⟨1, 1, slot⟩

end ParserProofs.Runtime.VtableOverrideMatching

end
