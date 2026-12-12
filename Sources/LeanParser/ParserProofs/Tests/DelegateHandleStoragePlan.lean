import ParserProofs.DelegateHandleStoragePlan

namespace ParserProofs.Tests.DelegateHandleStoragePlan

open ParserProofs.DelegateHandleStoragePlan

theorem encodedPlansStayWithinTheSwiftBridgeRange :
    useGlobal < 4 ∧ useDispatchField < 4 ∧ useImplicitField < 4 ∧ useEnumPropertyHelper < 4 := by native_decide

end ParserProofs.Tests.DelegateHandleStoragePlan
