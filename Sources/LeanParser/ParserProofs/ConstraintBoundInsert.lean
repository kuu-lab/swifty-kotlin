-- KUU-4907: non-redundant lower-bound insertion in the constraint solver.
-- A new bound is skipped when an existing bound already covers it (the
-- existing one is a supertype); otherwise every existing bound that the new
-- value subsumes is removed and the new value is appended unless present.

namespace ParserProofs

/-- The bounds surviving insertion of `value`: everything not subsumed by it. -/
def insertFilter (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat) : List Nat :=
  bounds.filter (fun existing => !(sub existing value))

/-- The insertion of `value` into `bounds` under subtype oracle `sub`
    (`sub a b` means `a` is a subtype of `b`): mirrors
    `appendNonRedundantLowerBound` including its `appendUnique` dedup. -/
def insertNonRedundant (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat) : List Nat :=
  if bounds.any (fun existing => sub value existing) then
    bounds
  else if (insertFilter sub bounds value).any (· == value) then
    insertFilter sub bounds value
  else
    insertFilter sub bounds value ++ [value]

/-- When the new bound is already covered, the list is unchanged. -/
theorem insertNonRedundant_covered (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat)
    (h : bounds.any (fun existing => sub value existing) = true) :
    insertNonRedundant sub bounds value = bounds := by
  simp [insertNonRedundant, h]

/-- Every element of the result is either the new value or was already present. -/
theorem insertNonRedundant_mem (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat)
    (x : Nat) (hmem : x ∈ insertNonRedundant sub bounds value) :
    x = value ∨ x ∈ bounds := by
  simp only [insertNonRedundant] at hmem
  split at hmem
  · exact Or.inr hmem
  · split at hmem
    · exact Or.inr (List.mem_filter.mp hmem).1
    · simp only [List.mem_append, List.mem_singleton] at hmem
      cases hmem with
      | inl hh => exact Or.inr (List.mem_filter.mp hh).1
      | inr hh => exact Or.inl hh

/-- No surviving element other than the new value is a subtype of it:
    all subsumed bounds are removed. -/
theorem insertNonRedundant_removes_subsumed (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat)
    (h : bounds.any (fun existing => sub value existing) = false) :
    ∀ existing ∈ insertNonRedundant sub bounds value,
      existing ≠ value → sub existing value = false := by
  intro existing hmem hne
  have key : ∀ y ∈ insertFilter sub bounds value, sub y value = false := by
    intro y hy
    have h2 := (List.mem_filter.mp hy).2
    cases hb : sub y value with
    | false => rfl
    | true =>
        rw [hb] at h2
        contradiction
  by_cases hfresh : (insertFilter sub bounds value).any (· == value) = true
  · have heq : insertNonRedundant sub bounds value = insertFilter sub bounds value := by
      simp [insertNonRedundant, h, hfresh]
    rw [heq] at hmem
    exact key existing hmem
  · have hf : (insertFilter sub bounds value).any (· == value) = false := by
      cases ha : (insertFilter sub bounds value).any (· == value) with
      | false => rfl
      | true => rw [ha] at hfresh; contradiction
    have heq : insertNonRedundant sub bounds value = insertFilter sub bounds value ++ [value] := by
      simp [insertNonRedundant, h, hf]
    rw [heq] at hmem
    simp only [List.mem_append, List.mem_singleton] at hmem
    cases hmem with
    | inl hh => exact key existing hh
    | inr hh => exact absurd hh hne

/-- When the new bound is inserted fresh (not already present), it is the
    last element. -/
theorem insertNonRedundant_appended_last (sub : Nat → Nat → Bool) (bounds : List Nat) (value : Nat)
    (h : bounds.any (fun existing => sub value existing) = false)
    (hfresh : (insertFilter sub bounds value).any (· == value) = false) :
    (insertNonRedundant sub bounds value).getLast? = some value := by
  simp [insertNonRedundant, h, hfresh]

end ParserProofs
