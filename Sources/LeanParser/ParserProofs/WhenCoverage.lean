set_option warningAsError true

namespace WhenCoverage

def isExhaustive (hasElse : Bool) (candidates covered : List Nat) : Bool :=
  hasElse || decide (∀ candidate ∈ candidates, candidate ∈ covered)

theorem allReachableCandidatesCovered (candidates covered : List Nat) :
    isExhaustive false candidates covered = true ↔
      ∀ candidate ∈ candidates, candidate ∈ covered := by
  simp [isExhaustive]

theorem elseIsExhaustive (candidates covered : List Nat) :
    isExhaustive true candidates covered = true := by
  simp [isExhaustive]

theorem duplicateCandidatesDoNotChangeCoverage
    (candidates covered : List Nat) :
    isExhaustive false (candidates ++ candidates) covered =
      isExhaustive false candidates covered := by
  simp [isExhaustive]

theorem duplicateBranchesDoNotChangeCoverage
    (hasElse : Bool) (candidates branches : List Nat) :
    isExhaustive hasElse candidates (branches ++ branches) =
      isExhaustive hasElse candidates branches := by
  cases hasElse <;> simp [isExhaustive, List.mem_append]

theorem exhaustiveIffElseOrCovered
    (hasElse : Bool) (candidates covered : List Nat) :
    isExhaustive hasElse candidates covered = true ↔
      hasElse = true ∨ ∀ candidate ∈ candidates, candidate ∈ covered := by
  cases hasElse <;> simp [isExhaustive]

end WhenCoverage
