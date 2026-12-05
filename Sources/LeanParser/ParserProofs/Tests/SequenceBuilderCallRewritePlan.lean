import ParserProofs.SequenceBuilderCallRewritePlan

open ParserProofs

private def sequenceOwnerInput (callKind argumentCount : Nat) (canBoxYieldValue : Bool := false) : SequenceBuilderCallInput :=
  {
    callKind := callKind
    argumentCount := argumentCount
    fqNameCount := 4
    fqName0 := 10
    fqName1 := 20
    fqName2 := 30
    fqName3 := 40
    expectedFQName0 := 10
    expectedFQName1 := 20
    expectedFQName2 := 30
    expectedFQName3 := 40
    isSuspend := true
    canBoxYieldValue := canBoxYieldValue
  }

theorem sequenceBuildTracksSequenceResultKind :
    sequenceBuilderCallPlan {
      (sequenceOwnerInput sbCallSequenceBuild 0) with
        fqNameCount := 0
        isSuspend := false
    } = ⟨sbActionMarkSequenceBuild, false, false⟩ := by
  decide

theorem iteratorBuildTracksIteratorResultKind :
    sequenceBuilderCallPlan {
      (sequenceOwnerInput sbCallIteratorBuild 0) with
        fqNameCount := 0
        isSuspend := false
    } = ⟨sbActionMarkIteratorBuild, false, false⟩ := by
  decide

theorem yieldRequiresSequenceScopeOwnerAndExactArity :
    sequenceBuilderCallPlan (sequenceOwnerInput sbCallYield 2 true) =
      ⟨sbActionYield, true, false⟩
    ∧ sequenceBuilderCallPlan (sequenceOwnerInput sbCallYield 1 true) =
      ⟨sbActionNone, false, false⟩
    ∧ sequenceBuilderCallPlan {
        (sequenceOwnerInput sbCallYield 2 true) with
          fqName2 := 31
      } = ⟨sbActionNone, false, false⟩
    ∧ sequenceBuilderCallPlan {
        (sequenceOwnerInput sbCallYield 2 true) with
          isSuspend := false
      } = ⟨sbActionNone, false, false⟩ := by
  decide

theorem yieldAllUsesTheThrowChannelOnlyForTheSequenceScopeCall :
    sequenceBuilderCallPlan (sequenceOwnerInput sbCallYieldAll 2) =
      ⟨sbActionYieldAll, false, true⟩
    ∧ sequenceBuilderCallPlan (sequenceOwnerInput sbCallYieldAll 3) =
      ⟨sbActionNone, false, false⟩ := by
  decide
