-- KUU-4921: upper bound for the JVM operand stack a call sequence needs.
-- Each call site requires `base` slots (receiver or fixed overhead) plus the
-- widths of its arguments; the method's max_stack is the running maximum over
-- all sites, starting from the emitter's initial floor.

namespace ParserProofs

/-- The operand-stack requirement of one call site. -/
def siteRequirement (base : Nat) (widths : List Nat) : Nat :=
  base + widths.sum

/-- The running maximum after one site. -/
def updateMax (current requirement : Nat) : Nat :=
  max current requirement

/-- The final max_stack for a sequence of sites, each a base and its argument
    widths, starting from the emitter's floor. -/
def finalMax (floor : Nat) (sites : List (Nat × List Nat)) : Nat :=
  sites.foldl (fun acc site => updateMax acc (siteRequirement site.1 site.2)) floor

theorem siteRequirement_covers_base (base : Nat) (widths : List Nat) :
    base ≤ siteRequirement base widths := by
  simp [siteRequirement]

theorem siteRequirement_covers_each_width (base : Nat) (widths : List Nat) :
    ∀ w ∈ widths, w ≤ siteRequirement base widths := by
  intro w hw
  simp only [siteRequirement]
  have h : w ≤ widths.sum := by
    induction widths with
    | nil => simp at hw
    | cons x xs ih =>
      simp only [List.sum_cons]
      rw [List.mem_cons] at hw
      cases hw with
      | inl heq => rw [heq]; omega
      | inr hmem => have h2 := ih hmem; omega
  omega

theorem updateMax_covers (current requirement : Nat) :
    current ≤ updateMax current requirement ∧ requirement ≤ updateMax current requirement :=
  ⟨Nat.le_max_left _ _, Nat.le_max_right _ _⟩

theorem foldl_max_ge_floor : ∀ (sites : List (Nat × List Nat)) (floor : Nat),
    floor ≤ finalMax floor sites := by
  intro sites
  induction sites with
  | nil => intro floor; simp [finalMax]
  | cons site rest ih =>
    intro floor
    simp only [finalMax, List.foldl_cons]
    have h1 : floor ≤ updateMax floor (siteRequirement site.1 site.2) := (updateMax_covers _ _).1
    have h2 := ih (updateMax floor (siteRequirement site.1 site.2))
    exact Nat.le_trans h1 h2

theorem foldl_max_ge_site_requirement : ∀ (sites : List (Nat × List Nat)) (floor : Nat),
    ∀ site ∈ sites, siteRequirement site.1 site.2 ≤ finalMax floor sites := by
  intro sites
  induction sites with
  | nil => intro floor site hmem; simp at hmem
  | cons head rest ih =>
    intro floor site hmem
    simp only [finalMax, List.foldl_cons]
    simp only [List.mem_cons] at hmem
    have hhead : siteRequirement head.1 head.2 ≤ updateMax floor (siteRequirement head.1 head.2) :=
      (updateMax_covers _ _).2
    have hrest : ∀ s ∈ rest, siteRequirement s.1 s.2 ≤ finalMax (updateMax floor (siteRequirement head.1 head.2)) rest :=
      ih (updateMax floor (siteRequirement head.1 head.2))
    simp only [finalMax] at hrest ⊢
    cases hmem with
    | inl heq =>
      rw [heq]
      have hfloor : updateMax floor (siteRequirement head.1 head.2) ≤
          finalMax (updateMax floor (siteRequirement head.1 head.2)) rest :=
        foldl_max_ge_floor rest _
      exact Nat.le_trans hhead hfloor
    | inr hmem =>
      exact hrest site hmem

end ParserProofs
