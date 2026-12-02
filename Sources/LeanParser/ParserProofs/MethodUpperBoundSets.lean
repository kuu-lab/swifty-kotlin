-- KUU-4905: order-independent matching of method type-parameter upper-bound
-- sets. Two bound sets match when each bound on either side has an
-- equivalent counterpart on the other side; the comparison is symmetric and
-- insensitive to duplicates and declaration order.

namespace ParserProofs

/-- One-directional containment: every element of `l` has an `eq`-matching
    element in `r`. -/
def containment (eq : Nat → Nat → Bool) (l r : List Nat) : Bool :=
  l.all (fun b => r.any (fun b' => eq b b'))

/-- Two bound sets match under mutual containment. The reversed-direction
    containment applies `eq` with the right-side bound first, mirroring the
    Swift implementation's argument order exactly. -/
def boundsMatch (eq : Nat → Nat → Bool) (l r : List Nat) : Bool :=
  containment eq l r && containment eq r l

/-- Per-binder matching across binder lists of equal length. -/
def setsMatch (eq : Nat → Nat → Bool) (source target : List (List Nat)) : Bool :=
  source.length == target.length &&
    (source.zip target).all (fun pair => boundsMatch eq pair.1 pair.2)

/-- The matching is symmetric in the two sides, regardless of the oracle. -/
theorem boundsMatch_symmetric (eq : Nat → Nat → Bool) (l r : List Nat) :
    boundsMatch eq l r = boundsMatch eq r l := by
  simp only [boundsMatch]
  cases containment eq l r <;> cases containment eq r l <;> rfl

/-- With a reflexive oracle every set matches itself. -/
theorem boundsMatch_refl (eq : Nat → Nat → Bool) (hrefl : ∀ a, eq a a = true) (l : List Nat) :
    boundsMatch eq l l = true := by
  have key : ∀ lst : List Nat, containment eq lst lst = true := by
    intro lst
    induction lst with
    | nil => rfl
    | cons x rest ih =>
        simp only [containment, List.all_cons]
        rw [Bool.and_eq_true]
        constructor
        · simp only [List.any_cons, hrefl x, Bool.true_or]
        · simp only [containment, List.all_eq_true] at ih ⊢
          intro b hb
          have h1 := ih b hb
          simp only [List.any_cons]
          rw [h1]
          exact Bool.or_true _
  simp [boundsMatch, key]

/-- A bound set of matching binders matches itself under a reflexive oracle. -/
theorem setsMatch_refl (eq : Nat → Nat → Bool) (hrefl : ∀ a, eq a a = true) (sets : List (List Nat)) :
    setsMatch eq sets sets = true := by
  induction sets with
  | nil => rfl
  | cons hd tl ih =>
      show ((List.length (hd :: tl) == List.length (hd :: tl)) &&
        (List.zip (hd :: tl) (hd :: tl)).all (fun pair => boundsMatch eq pair.1 pair.2)) = true
      rw [beq_self_eq_true, List.zip_cons_cons, List.all_cons, Bool.true_and]
      rw [boundsMatch_refl eq hrefl hd, Bool.true_and]
      have : (List.zip tl tl).all (fun pair => boundsMatch eq pair.1 pair.2) = true := by
        have h2 := ih
        simp only [setsMatch, beq_self_eq_true, Bool.true_and] at h2
        exact h2
      exact this

/-- Duplicating the head of a bound list does not change containment:
    duplicates are irrelevant to the comparison. -/
theorem containment_dup_head (eq : Nat → Nat → Bool) (x : Nat) (l r : List Nat) :
    containment eq (x :: x :: l) r = containment eq (x :: l) r := by
  simp [containment, List.all_cons]

end ParserProofs
