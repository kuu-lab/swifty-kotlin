import Std.Data.HashSet.Lemmas

namespace ParserProofs.AnnotationRepeatability

abbrev UseSite := UInt64 × UInt64

private def markDuplicate (state : Std.HashSet UseSite × Array Bool) (use : UseSite) :
    Std.HashSet UseSite × Array Bool :=
  let (duplicate, seen) := state.1.containsThenInsert use
  (seen, state.2.push duplicate)

def duplicateMask (uses : Array UseSite) : Array Bool :=
  (uses.foldl markDuplicate (∅, #[])).2

def duplicateMaskSpec (seen : List UseSite) : List UseSite → List Bool
  | [] => []
  | use :: rest => seen.contains use :: duplicateMaskSpec (use :: seen) rest

private theorem fold_matches (uses seen : List UseSite) (set : Std.HashSet UseSite)
    (h : ∀ key, set.contains key = seen.contains key) (out : Array Bool) :
    (uses.foldl markDuplicate (set, out)).2.toList = out.toList ++ duplicateMaskSpec seen uses := by
  induction uses generalizing seen set out with
  | nil => simp [duplicateMaskSpec]
  | cons use rest ih =>
    simp only [List.foldl_cons, markDuplicate, Std.HashSet.containsThenInsert_fst,
      Std.HashSet.containsThenInsert_snd]
    rw [ih (use :: seen) (set.insert use) ?_ (out.push (set.contains use))]
    · simp [duplicateMaskSpec, h]
    · intro key
      rw [Std.HashSet.contains_insert, h]
      by_cases same : use = key
      · subst key
        simp
      · simp [same, Ne.symm same]

theorem duplicateMask_eq_spec (uses : Array UseSite) :
    (duplicateMask uses).toList = duplicateMaskSpec [] uses.toList := by
  rw [duplicateMask, ← Array.foldl_toList, fold_matches uses.toList [] ∅ (by simp)]
  rfl

def rejectDuplicate (hasRepeatable hasJvmRepeatable : Bool) : Bool :=
  !hasRepeatable && !hasJvmRepeatable

theorem rejectDuplicate_iff (hasRepeatable hasJvmRepeatable : Bool) :
    rejectDuplicate hasRepeatable hasJvmRepeatable = true ↔
      hasRepeatable = false ∧ hasJvmRepeatable = false := by
  cases hasRepeatable <;> cases hasJvmRepeatable <;> decide

end ParserProofs.AnnotationRepeatability
