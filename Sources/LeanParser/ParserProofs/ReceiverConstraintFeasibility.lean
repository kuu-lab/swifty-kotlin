import Std.Data.HashSet.Lemmas

namespace ParserProofs.ReceiverConstraintFeasibility

def mergeBounds (signatureBounds symbolBounds : List UInt64) : List UInt64 :=
  signatureBounds ++ symbolBounds.filter (fun bound => !signatureBounds.contains bound)

private def mergeBoundsFast (signatureBounds symbolBounds : List UInt64) : List UInt64 :=
  let seen := Std.HashSet.ofList signatureBounds
  signatureBounds ++ symbolBounds.filter (fun bound => !seen.contains bound)

@[csimp] private theorem mergeBounds_eq_fast : @mergeBounds = @mergeBoundsFast := by
  funext signatureBounds symbolBounds
  simp only [mergeBounds, mergeBoundsFast]
  have hfilter :
      symbolBounds.filter (fun bound => !(Std.HashSet.ofList signatureBounds).contains bound) =
        symbolBounds.filter (fun bound => !signatureBounds.contains bound) := by
    apply List.filter_congr
    intro bound _
    simp
  rw [hfilter]

theorem signatureBoundsArePrefix (signatureBounds symbolBounds : List UInt64) :
    (mergeBounds signatureBounds symbolBounds).take signatureBounds.length = signatureBounds := by
  simp [mergeBounds]

theorem onlyNewSymbolBoundsAreAppended (signatureBounds symbolBounds : List UInt64) :
    bound ∈ (mergeBounds signatureBounds symbolBounds).drop signatureBounds.length ↔
      bound ∈ symbolBounds ∧ bound ∉ signatureBounds := by
  simp [mergeBounds, List.mem_filter]

inductive Comparison where
  | accept
  | nominal
  | structural

def comparison (unresolvedBound : Bool) (actualHead targetHead : Option UInt32) : Comparison :=
  if unresolvedBound then .accept
  else match actualHead, targetHead with
    | some actual, some target => if actual == target then .accept else .nominal
    | _, _ => .structural

theorem unresolvedBoundIsFeasible (actualHead targetHead : Option UInt32) :
    comparison true actualHead targetHead = .accept := rfl

theorem distinctNominalHeadsUseNominalComparison (actual target : UInt32) (h : actual ≠ target) :
    comparison false (some actual) (some target) = .nominal := by
  simp [comparison, h]

theorem missingActualHeadUsesStructuralComparison (targetHead : Option UInt32) :
    comparison false none targetHead = .structural := rfl

theorem missingTargetHeadUsesStructuralComparison (actualHead : Option UInt32) :
    comparison false actualHead none = .structural := by
  cases actualHead <;> rfl

end ParserProofs.ReceiverConstraintFeasibility
