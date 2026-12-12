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
