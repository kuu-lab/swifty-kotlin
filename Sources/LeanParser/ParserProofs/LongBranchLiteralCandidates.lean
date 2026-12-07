namespace ParserProofs.LongBranchLiteralCandidates

inductive BranchKind where
  | long
  | nothing
  | int
  | other
  deriving DecidableEq

def candidates (kinds : List BranchKind) (pairedCount : Nat) : List Nat :=
  let paired := kinds.take pairedCount
  if .long ∈ kinds ∧ .other ∉ paired then
    paired.zipIdx.filterMap fun (kind, index) => if kind = .int then some index else none
  else []

theorem noCandidatesWithoutLong (kinds : List BranchKind) (pairedCount : Nat)
    (noLong : .long ∉ kinds) : candidates kinds pairedCount = [] := by
  simp [candidates, noLong]

theorem noCandidatesWithIncompatibleBranch (kinds : List BranchKind) (pairedCount : Nat)
    (incompatible : .other ∈ kinds.take pairedCount) : candidates kinds pairedCount = [] := by
  simp [candidates, incompatible]

theorem candidateIndex (kinds : List BranchKind) (pairedCount index : Nat) :
    index ∈ candidates kinds pairedCount ↔
      .long ∈ kinds ∧ .other ∉ kinds.take pairedCount ∧
        (kinds.take pairedCount)[index]? = some .int := by
  simp only [candidates]
  split <;> rename_i condition
  · simp [List.mem_zipIdx_iff_getElem?, condition.1, condition.2]
  · simp [condition]
    exact fun hasLong allCompatible _ => condition ⟨hasLong, allCompatible⟩

end ParserProofs.LongBranchLiteralCandidates
