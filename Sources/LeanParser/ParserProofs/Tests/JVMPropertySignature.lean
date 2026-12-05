import ParserProofs.Runtime.JVMPropertySignature

namespace ParserProofs.Runtime.JVMPropertySignature

theorem field_precedence (input : Input) :
    let candidates := [
      (input.hasDelegateField != 0, FieldSource.delegateField),
      (input.hasBackingField != 0, FieldSource.backingField),
      (input.hasRelocatedField != 0, FieldSource.relocatedField),
      (input.isConst != 0, FieldSource.constant)]
    selectField input = ((candidates.find? Prod.fst).map Prod.snd).getD .none := by
  by_cases delegateField : input.hasDelegateField = 0 <;>
    by_cases backingField : input.hasBackingField = 0 <;>
    by_cases relocatedField : input.hasRelocatedField = 0 <;>
    by_cases isConst : input.isConst = 0 <;>
    simp [selectField, delegateField, backingField, relocatedField, isConst]

theorem getter_iff (input : Input) :
    (run input).emitGetter = 1 ↔ input.isConst = 0 ∧ input.hasGetter ≠ 0 := by
  simp [run]

end ParserProofs.Runtime.JVMPropertySignature
