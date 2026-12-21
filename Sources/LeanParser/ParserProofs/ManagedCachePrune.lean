namespace ParserProofs.ManagedCachePrune

structure Candidate where
  name : String
  lastUse : UInt64
  allocatedBytes : UInt64

structure Plan where
  mandatory : List Nat
  lru : List Nat
  reclaimBytes : Nat

def mustRemove (cutoff byteLimit : UInt64) (candidate : Candidate) : Bool :=
  candidate.lastUse < cutoff || candidate.allocatedBytes > byteLimit

def oldestFirst (left right : Candidate) : Bool :=
  left.lastUse < right.lastUse ||
    (left.lastUse == right.lastUse && left.name ≤ right.name)

def plan (cutoff byteLimit : UInt64) (candidates : List Candidate) : Plan :=
  let indexed := candidates.zipIdx
  let mandatory := indexed.filter (fun entry => mustRemove cutoff byteLimit entry.1)
  let total := candidates.foldl (fun sum candidate => sum + candidate.allocatedBytes.toNat) 0
  let reclaimBytes := total - byteLimit.toNat
  let lru :=
    if reclaimBytes == 0 then []
    else indexed.mergeSort (fun left right => oldestFirst left.1 right.1)
  ⟨mandatory.map Prod.snd, lru.map Prod.snd, reclaimBytes⟩

theorem mandatory_iff {cutoff byteLimit : UInt64} {candidates : List Candidate} {index : Nat} :
    index ∈ (plan cutoff byteLimit candidates).mandatory ↔
      ∃ candidate, (candidate, index) ∈ candidates.zipIdx ∧ mustRemove cutoff byteLimit candidate := by
  simp [plan]

theorem lru_has_every_candidate_when_over_budget (cutoff byteLimit : UInt64)
    (candidates : List Candidate) (overBudget : (plan cutoff byteLimit candidates).reclaimBytes ≠ 0) :
    (plan cutoff byteLimit candidates).lru.Perm (candidates.zipIdx.map Prod.snd) := by
  have nonzero : (candidates.foldl (fun sum candidate => sum + candidate.allocatedBytes.toNat) 0) -
      byteLimit.toNat ≠ 0 := overBudget
  simpa [plan, nonzero] using
    (List.mergeSort_perm candidates.zipIdx (fun left right => oldestFirst left.1 right.1)).map Prod.snd

end ParserProofs.ManagedCachePrune
