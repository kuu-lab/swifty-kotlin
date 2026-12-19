import Std.Data.HashSet.Lemmas

namespace ParserProofs.SamWithReceiverSelection

structure Candidate where
  isInterface : Bool
  isFunInterface : Bool
  isSynthetic : Bool
  isPrecomputedStdlibSynthetic : Bool
  annotations : List String

def eligibleShape (candidate : Candidate) : Bool :=
  candidate.isInterface && candidate.isFunInterface &&
  !candidate.isSynthetic && !candidate.isPrecomputedStdlibSynthetic

def eligible (triggers : List String) (candidate : Candidate) : Bool :=
  eligibleShape candidate &&
  candidate.annotations.any fun annotation => triggers.contains annotation

private def selectWhere (predicate : Candidate → Bool) (candidates : List Candidate) : List Nat :=
  candidates.zipIdx.filterMap fun (candidate, index) =>
    if predicate candidate then some index else none

def selectShapes (candidates : List Candidate) : List Nat :=
  selectWhere eligibleShape candidates

def select (triggers : List String) (candidates : List Candidate) : List Nat :=
  selectWhere (eligible triggers) candidates

private def selectFast (triggers : List String) (candidates : List Candidate) : List Nat :=
  let triggerSet := Std.HashSet.ofList triggers
  selectWhere (fun candidate =>
    eligibleShape candidate && candidate.annotations.any triggerSet.contains) candidates

@[csimp] private theorem select_eq_fast : @select = @selectFast := by
  funext triggers candidates
  simp only [select, selectFast, selectWhere]
  congr 1
  funext pair
  have hany :
      pair.1.annotations.any (Std.HashSet.ofList triggers).contains =
        pair.1.annotations.any (fun annotation => triggers.contains annotation) := by
    apply List.any_congr rfl
    intro annotation
    simp
  simp [eligible, hany]

theorem mem_select_iff {triggers : List String} {candidates : List Candidate} {index : Nat} :
    index ∈ select triggers candidates ↔
      ∃ candidate, (candidate, index) ∈ candidates.zipIdx ∧
        candidate.isInterface = true ∧ candidate.isFunInterface = true ∧
        candidate.isSynthetic = false ∧ candidate.isPrecomputedStdlibSynthetic = false ∧
        ∃ annotation, annotation ∈ candidate.annotations ∧ annotation ∈ triggers := by
  simp [select, selectWhere, List.mem_filterMap, eligible, eligibleShape, Bool.and_eq_true, List.any_eq_true, and_assoc]
  constructor
  · intro selected
    obtain ⟨candidate, position, facts⟩ := selected
    obtain ⟨member, isInterface, isFunInterface, isSynthetic, isPrecomputed, annotation, sameIndex⟩ := facts
    cases sameIndex
    exact ⟨candidate, member, isInterface, isFunInterface, isSynthetic, isPrecomputed, annotation⟩
  · intro selected
    obtain ⟨candidate, member, isInterface, isFunInterface, isSynthetic, isPrecomputed, annotation⟩ := selected
    exact ⟨candidate, index, member, isInterface, isFunInterface, isSynthetic, isPrecomputed,
      annotation, rfl⟩

end ParserProofs.SamWithReceiverSelection
