namespace ParserProofs

def scanOverrideCandidates
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (inProgress : List Nat) (fuel : Nat) (candidates : List Nat) : Option Nat :=
  match fuel, candidates with
  | 0, _ => none
  | _, [] => none
  | fuel' + 1, candidate :: rest =>
    if hasDefault candidate then
      some candidate
    else if isOverride candidate && !inProgress.contains candidate then
      match scanOverrideCandidates candOf hasDefault isOverride (candidate :: inProgress) fuel' (candOf candidate) with
      | some hit => some hit
      | none => scanOverrideCandidates candOf hasDefault isOverride inProgress (fuel' + 1) rest
    else
      scanOverrideCandidates candOf hasDefault isOverride inProgress (fuel' + 1) rest
  termination_by (fuel, candidates)

def resolveDefaultProvider
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (nodeCount root : Nat) : Option Nat :=
  if hasDefault root then
    none
  else
    scanOverrideCandidates candOf hasDefault isOverride [root] (nodeCount + 1) (candOf root)

theorem scan_override_hit_has_default
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool) :
    ∀ (inProgress : List Nat) (fuel : Nat) (candidates : List Nat) (hit : Nat),
    scanOverrideCandidates candOf hasDefault isOverride inProgress fuel candidates = some hit →
    hasDefault hit = true := by
  suffices ∀ (inProgress : List Nat) (fuel : Nat) (candidates : List Nat),
      (∀ hit, scanOverrideCandidates candOf hasDefault isOverride inProgress fuel candidates = some hit → hasDefault hit = true) by
    intro inProgress fuel candidates hit h
    exact this inProgress fuel candidates hit h
  intro inProgress fuel candidates
  induction inProgress, fuel, candidates using scanOverrideCandidates.induct (candOf := candOf) (hasDefault := hasDefault) (isOverride := isOverride) with
  | case1 inProgress candidates =>
    intro hit h
    simp [scanOverrideCandidates] at h
  | case2 inProgress fuel hfuel =>
    intro hit h
    cases fuel with
    | zero => exact absurd rfl hfuel
    | succ fuel' => simp [scanOverrideCandidates] at h
  | case3 inProgress fuel' candidate rest hd =>
    intro hit h
    rw [scanOverrideCandidates] at h
    split at h <;> simp_all
  | case4 inProgress fuel' candidate rest hd ho hit2 hdesc ihdesc =>
    intro hit h
    rw [scanOverrideCandidates] at h
    split at h <;> simp_all
  | case5 inProgress fuel' candidate rest hd ho hdesc ihdesc ihrest =>
    intro hit h
    rw [scanOverrideCandidates] at h
    split at h <;> simp_all
  | case6 inProgress fuel' candidate rest hd ho ihrest =>
    intro hit h
    rw [scanOverrideCandidates] at h
    split at h <;> simp_all

theorem resolve_provider_has_default
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (nodeCount root hit : Nat)
    (h : resolveDefaultProvider candOf hasDefault isOverride nodeCount root = some hit) :
    hasDefault hit = true := by
  rw [resolveDefaultProvider] at h
  by_cases hd : hasDefault root
  · rw [ite_eq_left hd] at h
    simp at h
  · rw [ite_eq_right hd] at h
    exact scan_override_hit_has_default candOf hasDefault isOverride [root] (nodeCount + 1) (candOf root) hit h

end ParserProofs
