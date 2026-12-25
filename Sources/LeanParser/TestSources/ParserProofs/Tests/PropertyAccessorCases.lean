import ParserProofs.DelegatedPropertyPlanning
import ParserProofs.PropertyAccessorToStub
import ParserProofs.Runtime.SetterParameter

section

/- Original module: DelegateHandleStoragePlan. -/

namespace ParserProofs.Tests.DelegateHandleStoragePlan

open ParserProofs.DelegateHandleStoragePlan

theorem encodedPlansStayWithinTheSwiftBridgeRange :
    useGlobal < 4 ∧ useDispatchField < 4 ∧ useImplicitField < 4 ∧ useEnumPropertyHelper < 4 := by decide

end ParserProofs.Tests.DelegateHandleStoragePlan

end

section

/- Original module: PropertyAccessorSlots. -/

set_option warningAsError true

namespace ParserProofs.Tests.PropertyAccessorSlots

open ParserProofs.PropertyAccessorSlots

#eval plan [
  { inheritedGetterSlot := some 0, inheritedSetterSlot := some 1, mutable := true },
  { inheritedGetterSlot := none, inheritedSetterSlot := none, mutable := true },
  { inheritedGetterSlot := none, inheritedSetterSlot := none, mutable := false }
] 2

#eval freshCount { inheritedGetterSlot := none, inheritedSetterSlot := none, mutable := true }

end ParserProofs.Tests.PropertyAccessorSlots

end

section

/- Original module: SetterParameter. -/

namespace ParserProofs.Tests.SetterParameter

open ParserProofs.Runtime.SetterParameter

example : run ⟨#[0, 6]⟩ = ⟨0, 0, #[]⟩ := by native_decide
example : run ⟨#[1, 2, 6]⟩ = ⟨0, 0, #[]⟩ := by native_decide
example : run ⟨#[1, 0, 6, 1, 3, 5, 6, 4, 2, 6, 5, 6, 2]⟩ =
    ⟨10, 0, #[2, 3, 9]⟩ := by native_decide
example : run ⟨#[1, 6, 0, 5, 2, 6]⟩ = ⟨2, 5, #[]⟩ := by native_decide
example : run ⟨#[1, 0, 5]⟩ = ⟨0, 3, #[2]⟩ := by native_decide

end ParserProofs.Tests.SetterParameter

end
