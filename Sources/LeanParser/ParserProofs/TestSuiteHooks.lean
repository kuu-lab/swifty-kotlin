import Init.Data.List.Sort.Lemmas

namespace ParserProofs.TestSuiteHooks

structure Hook where
  index : Nat
  isDeclaredInSuite : Bool
  isPrivate : Bool
  beforeClass : Bool
  afterClass : Bool

def ordered (nameLT : Nat → Nat → Bool) (hooks : List Hook) : List Hook :=
  hooks.filter (·.isDeclaredInSuite) ++
    (hooks.filter fun hook => !hook.isDeclaredInSuite && !hook.isPrivate).mergeSort
      (fun lhs rhs => !nameLT rhs.index lhs.index)

def plan (hasSuite : Bool) (nameLT : Nat → Nat → Bool) (hooks : List Hook) :
    List Nat × List Nat :=
  let selected := if hasSuite then ordered nameLT hooks else hooks
  ((selected.filter (·.beforeClass)).map (·.index),
   (selected.filter (·.afterClass)).map (·.index))

theorem mem_ordered (nameLT : Nat → Nat → Bool) (hooks : List Hook) (hook : Hook) :
    hook ∈ ordered nameLT hooks ↔
      hook ∈ hooks ∧ (hook.isDeclaredInSuite = true ∨ hook.isPrivate = false) := by
  simp only [ordered, List.mem_append, List.mem_filter, List.mem_mergeSort, Bool.and_eq_true,
    Bool.not_eq_true']
  cases hook.isDeclaredInSuite <;> cases hook.isPrivate <;> simp

end ParserProofs.TestSuiteHooks
