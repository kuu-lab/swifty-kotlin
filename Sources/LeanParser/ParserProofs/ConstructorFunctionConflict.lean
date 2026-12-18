set_option warningAsError true

namespace ParserProofs.ConstructorFunctionConflict

structure Candidate where
  isConstructor : Bool
  isSynthetic : Bool
  hasSource : Bool
  isBundledStdlib : Bool
  isLowPriority : Bool
  isHidden : Bool
  isExpect : Bool
  isActual : Bool
  hasParent : Bool
  hasReceiver : Bool
  hasContextReceivers : Bool
  hasContextParameters : Bool
  isJVMTarget : Bool

inductive Comparison where
  | excluded
  | constructor
  | source
  | sourceThenJVMErased
  deriving DecidableEq

def comparison (candidate : Candidate) : Comparison :=
  if candidate.isSynthetic || !candidate.hasSource || candidate.isBundledStdlib ||
      candidate.isLowPriority || candidate.isHidden then
    .excluded
  else if candidate.isConstructor then
    .constructor
  else if candidate.isExpect || candidate.isActual || candidate.hasParent || candidate.hasReceiver ||
      candidate.hasContextReceivers || candidate.hasContextParameters then
    .excluded
  else if candidate.isJVMTarget then
    .sourceThenJVMErased
  else
    .source

theorem synthetic_candidates_are_excluded (candidate : Candidate)
    (synthetic : candidate.isSynthetic = true) :
    comparison candidate = .excluded := by
  simp [comparison, synthetic]

theorem valid_constructors_preserve_role (candidate : Candidate)
    (ctor : candidate.isConstructor = true) (synthetic : candidate.isSynthetic = false)
    (source : candidate.hasSource = true) (bundled : candidate.isBundledStdlib = false)
    (lowPriority : candidate.isLowPriority = false) (hidden : candidate.isHidden = false) :
    comparison candidate = .constructor := by
  simp [comparison, ctor, synthetic, source, bundled, lowPriority, hidden]

theorem erased_comparison_requires_jvm (candidate : Candidate)
    (selected : comparison candidate = .sourceThenJVMErased) :
    candidate.isJVMTarget = true := by
  unfold comparison at selected
  split at selected
  · contradiction
  split at selected
  · contradiction
  split at selected
  · contradiction
  split at selected
  · assumption
  · contradiction

end ParserProofs.ConstructorFunctionConflict
