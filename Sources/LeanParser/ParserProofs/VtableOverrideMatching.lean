namespace ParserProofs.VtableOverrideMatching

structure Candidate where
  slot : UInt64
  parameters : List UInt64

def parametersMatch : List UInt64 → List UInt64 → Bool
  | [], [] => true
  | candidate :: candidates, target :: targets =>
      (candidate == 0 || candidate == target) && parametersMatch candidates targets
  | _, _ => false

def uniqueSlot : List UInt64 → Option UInt64
  | [] => none
  | first :: rest => if rest.all (· == first) then some first else none

def selectSlot (preferSoleCandidate : Bool) (target : List UInt64)
    (candidates : List Candidate) : Option UInt64 :=
  match preferSoleCandidate, candidates with
  | true, [candidate] => some candidate.slot
  | _, _ =>
      uniqueSlot ((candidates.filter (fun candidate => parametersMatch candidate.parameters target)).map Candidate.slot)

theorem parametersMatch_same_arity {candidate target : List UInt64}
    (matched : parametersMatch candidate target = true) : candidate.length = target.length := by
  induction candidate generalizing target with
  | nil => cases target <;> simp_all [parametersMatch]
  | cons first rest ih =>
    cases target with
    | nil => simp [parametersMatch] at matched
    | cons targetFirst targetRest =>
      simp only [parametersMatch, Bool.and_eq_true] at matched
      simp [ih matched.2]

theorem selectSlot_prefers_sole_candidate (target : List UInt64) (candidate : Candidate) :
    selectSlot true target [candidate] = some candidate.slot := rfl

theorem selectSlot_strict_single_candidate (target : List UInt64) (candidate : Candidate) :
    selectSlot false target [candidate] =
      if parametersMatch candidate.parameters target then some candidate.slot else none := by
  cases matched : parametersMatch candidate.parameters target <;>
    simp [selectSlot, uniqueSlot, matched]

theorem uniqueSlot_eq_some_iff (slots : List UInt64) (slot : UInt64) :
    uniqueSlot slots = some slot ↔ slots ≠ [] ∧ ∀ other ∈ slots, other = slot := by
  cases slots with
  | nil => simp [uniqueSlot]
  | cons first rest =>
    simp only [uniqueSlot, List.mem_cons, forall_eq_or_imp, List.all_eq_true, beq_iff_eq]
    constructor
    · intro selected
      split at selected
      · rename_i all
        cases selected
        exact ⟨List.cons_ne_nil _ _, rfl, all⟩
      · contradiction
    · rintro ⟨_, rfl, all⟩
      simpa using all

end ParserProofs.VtableOverrideMatching
