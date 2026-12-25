import Init.Data.Array.Bootstrap
import Init.Data.UInt.Bitwise

section

/- Original module: CachePruningPlans. -/

/-! Retention and pruning decisions for artifact generations and the managed compilation cache. -/

namespace ParserProofs.ArtifactGenerationPruning

def deletionIndices (modificationTimes : List Float) (currentIndex maxGenerations : Nat)
    (now minimumAge : Float) : List Nat :=
  let eligible := modificationTimes.zipIdx.filter fun (mtime, index) =>
    index != currentIndex && minimumAge < now - mtime
  let oldestFirst := eligible.mergeSort fun a b => a.1 <= b.1
  (oldestFirst.take (modificationTimes.length - maxGenerations)).map Prod.snd

theorem deletionIndices_length_le (modificationTimes : List Float) (currentIndex maxGenerations : Nat)
    (now minimumAge : Float) :
    (deletionIndices modificationTimes currentIndex maxGenerations now minimumAge).length ≤
      modificationTimes.length - maxGenerations := by
  simp [deletionIndices, Nat.min_le_left]

theorem eligible_of_mem_deletionIndices {modificationTimes : List Float}
    {index currentIndex maxGenerations : Nat} {now minimumAge : Float}
    (h : index ∈ deletionIndices modificationTimes currentIndex maxGenerations now minimumAge) :
    ∃ mtime, (mtime, index) ∈ modificationTimes.zipIdx ∧
      index ≠ currentIndex ∧ minimumAge < now - mtime := by
  obtain ⟨⟨mtime, generationIndex⟩, selected, rfl⟩ := List.mem_map.mp h
  have eligible := List.mem_filter.mp (List.mem_mergeSort.mp (List.mem_of_mem_take selected))
  exact ⟨mtime, eligible.1, by simpa using eligible.2⟩

end ParserProofs.ArtifactGenerationPruning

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

end

section

/- Original module: StdlibSnapshotFingerprint. -/

namespace ParserProofs.StdlibSnapshotFingerprint

def seed : UInt64 := 0x9e3779b97f4a7c15

def step (state : UInt64) (byte : UInt8) : UInt64 :=
  state ^^^ (byte.toUInt64 + seed + (state <<< 6) + (state >>> 2))

def secondLane (bytes : ByteArray) : UInt64 :=
  bytes.data.foldl step seed

def legacyStep (state : Nat) (byte : UInt8) : Nat :=
  state ^^^ ((byte.toNat + 0x9e3779b97f4a7c15 + (state <<< 6) + (state >>> 2)) % 2^64)

theorem step_matchesLegacy (state : UInt64) (byte : UInt8) :
    (step state byte).toNat = legacyStep state.toNat byte := by
  unfold step legacyStep
  rw [UInt64.toNat_xor]
  congr 1
  rw [UInt64.toNat_add, UInt64.toNat_add, UInt64.toNat_add, UInt8.toNat_toUInt64,
    UInt64.toNat_shiftLeft, UInt64.toNat_shiftRight,
    show seed.toNat = 0x9e3779b97f4a7c15 from rfl,
    show (6 : UInt64).toNat % 64 = 6 from rfl,
    show (2 : UInt64).toNat % 64 = 2 from rfl]
  simp only [Nat.mod_add_mod, Nat.add_mod_mod, Nat.add_assoc]

private theorem fold_matchesLegacy {First : Type} (firstStep : First → UInt8 → First)
    (bytes : List UInt8) (first : First) (second : UInt64) :
    (bytes.foldl step second).toNat =
      (bytes.foldl (fun lanes byte => (firstStep lanes.1 byte, legacyStep lanes.2 byte))
        (first, second.toNat)).2 := by
  induction bytes generalizing first second with
  | nil => rfl
  | cons byte rest ih =>
    simp only [List.foldl_cons, ← step_matchesLegacy]
    exact ih (firstStep first byte) (step second byte)

theorem secondLane_matchesLegacy {First : Type} (firstStep : First → UInt8 → First)
    (bytes : ByteArray) (first : First) :
    (secondLane bytes).toNat =
      (bytes.data.toList.foldl (fun lanes byte => (firstStep lanes.1 byte, legacyStep lanes.2 byte))
        (first, 0x9e3779b97f4a7c15)).2 := by
  rw [secondLane, ← Array.foldl_toList]
  exact fold_matchesLegacy firstStep bytes.data.toList first seed

end ParserProofs.StdlibSnapshotFingerprint

end
