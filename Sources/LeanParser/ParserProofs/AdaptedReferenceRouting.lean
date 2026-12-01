namespace ParserProofs

inductive RouteKind where
  | missingDefault
  | varargSpread
  | varargArray
  | direct
  | unfilled
  deriving DecidableEq, Repr

def inputsFor (targetOf : Nat → Option Nat) (inputCount param : Nat) : List Nat :=
  (List.range inputCount).filter fun input => targetOf input == some param

def routeParam (targetOf : Nat → Option Nat) (inputCount : Nat)
    (hasDefaultAt isVarargAt : Nat → Bool) (param : Nat) : RouteKind :=
  match inputsFor targetOf inputCount param with
  | [] => if hasDefaultAt param then .missingDefault else if isVarargAt param then .varargSpread else .unfilled
  | [_] => if isVarargAt param then .varargArray else .direct
  | _ => if isVarargAt param then .varargSpread else .unfilled

theorem inputs_for_covers_input_once
    (targetOf : Nat → Option Nat) (inputCount input : Nat) (target : Nat)
    (h : targetOf input = some target) (hrange : input < inputCount) :
    input ∈ inputsFor targetOf inputCount target := by
  unfold inputsFor
  simp only [List.mem_filter, List.mem_range, decide_eq_true_eq, beq_iff_eq]
  exact ⟨hrange, h⟩

theorem inputs_for_only_mapped
    (targetOf : Nat → Option Nat) (inputCount input target : Nat)
    (h : input ∈ inputsFor targetOf inputCount target) :
    targetOf input = some target := by
  unfold inputsFor at h
  simp only [List.mem_filter, List.mem_range, decide_eq_true_eq, beq_iff_eq] at h
  exact h.2

end ParserProofs
