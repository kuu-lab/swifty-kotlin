import ParserProofs.SemaObjectsVisibility

namespace ParserProofs.Tests.TestSuiteHooks

open ParserProofs.TestSuiteHooks

private def hooks : List Hook :=
  [⟨0, false, false, true, true⟩, ⟨1, false, true, true, true⟩,
   ⟨2, true, true, true, false⟩, ⟨3, true, false, true, true⟩,
   ⟨4, false, false, true, false⟩, ⟨5, false, false, false, true⟩,
   ⟨6, true, false, false, false⟩]

private def nameLT (lhs rhs : Nat) : Bool :=
  let rank (index : Nat) := if index == 4 then 0 else if index == 2 then 2 else 1
  rank lhs < rank rhs

example : plan true nameLT hooks = ([2, 3, 4, 0], [3, 0, 5]) := by native_decide

example : plan false nameLT hooks = ([0, 1, 2, 3, 4], [0, 1, 3, 5]) := by native_decide

example : plan true nameLT [] = ([], []) := by native_decide

end ParserProofs.Tests.TestSuiteHooks
