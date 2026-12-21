import Std.Data.HashSet.Lemmas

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

private def scanOverrideCandidatesFastGo
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (inProgress : Std.HashSet Nat) (fuel : Nat) (candidates : List Nat) : Option Nat :=
  match fuel, candidates with
  | 0, _ => none
  | _, [] => none
  | fuel' + 1, candidate :: rest =>
    if hasDefault candidate then
      some candidate
    else if isOverride candidate && !inProgress.contains candidate then
      match scanOverrideCandidatesFastGo candOf hasDefault isOverride (inProgress.insert candidate) fuel' (candOf candidate) with
      | some hit => some hit
      | none => scanOverrideCandidatesFastGo candOf hasDefault isOverride inProgress (fuel' + 1) rest
    else
      scanOverrideCandidatesFastGo candOf hasDefault isOverride inProgress (fuel' + 1) rest
  termination_by (fuel, candidates)

private def scanOverrideCandidatesFast
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (inProgress : List Nat) (fuel : Nat) (candidates : List Nat) : Option Nat :=
  scanOverrideCandidatesFastGo candOf hasDefault isOverride (Std.HashSet.ofList inProgress) fuel candidates

private theorem scanOverrideCandidatesFastGo_eq
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (inProgress : List Nat) (fuel : Nat) (candidates : List Nat) :
    ∀ (set : Std.HashSet Nat),
      (∀ k, set.contains k = inProgress.contains k) →
      scanOverrideCandidatesFastGo candOf hasDefault isOverride set fuel candidates =
        scanOverrideCandidates candOf hasDefault isOverride inProgress fuel candidates := by
  fun_induction scanOverrideCandidates candOf hasDefault isOverride inProgress fuel candidates with
  | case1 => intro set _; simp [scanOverrideCandidatesFastGo]
  | case2 => intro set _; simp [scanOverrideCandidatesFastGo]
  | case3 _ candidate _ _ hd =>
    intro set _
    simp [scanOverrideCandidatesFastGo, hd]
  | case4 inProgress fuel' candidate rest hd hov hit hhit ih1 =>
    intro set hset
    simp only [scanOverrideCandidatesFastGo, hd, Bool.false_eq_true, ↓reduceIte,
      hset candidate, hov]
    have hset' : ∀ k, (set.insert candidate).contains k = (candidate :: inProgress).contains k := by
      intro k
      by_cases hk : k = candidate <;> simp [hk, Ne.symm, hset k]
    rw [ih1 _ hset', hhit]
  | case5 inProgress fuel' candidate rest hd hov hmiss ih1 ih2 =>
    intro set hset
    simp only [scanOverrideCandidatesFastGo, hd, Bool.false_eq_true, ↓reduceIte,
      hset candidate, hov]
    have hset' : ∀ k, (set.insert candidate).contains k = (candidate :: inProgress).contains k := by
      intro k
      by_cases hk : k = candidate <;> simp [hk, Ne.symm, hset k]
    rw [ih1 _ hset', hmiss]
    exact ih2 _ hset
  | case6 _ fuel' candidate rest hd hskip ih =>
    intro set hset
    simp only [scanOverrideCandidatesFastGo, hd, Bool.false_eq_true, ↓reduceIte,
      hset candidate, hskip]
    exact ih _ hset

@[csimp] private theorem scanOverrideCandidates_eq_fast :
    @scanOverrideCandidates = @scanOverrideCandidatesFast := by
  funext candOf hasDefault isOverride inProgress fuel candidates
  symm
  exact scanOverrideCandidatesFastGo_eq candOf hasDefault isOverride inProgress fuel candidates
    (Std.HashSet.ofList inProgress) (by simp)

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
  intro inProgress fuel candidates
  fun_induction scanOverrideCandidates candOf hasDefault isOverride inProgress fuel candidates <;>
    grind

theorem resolve_provider_has_default
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (nodeCount root hit : Nat)
    (h : resolveDefaultProvider candOf hasDefault isOverride nodeCount root = some hit) :
    hasDefault hit = true := by
  grind [resolveDefaultProvider, scan_override_hit_has_default]

end ParserProofs
