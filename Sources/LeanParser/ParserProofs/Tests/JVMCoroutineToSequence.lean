import ParserProofs.JVMToJvm

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.JVMCoroutineMemberPlan

open ParserProofs.JVMCoroutineMemberPlan

example : decodeMemberName "resumeWith".toUTF8.toList = .resumeWith := by decide +kernel
example : decodeMemberName "unknown".toUTF8.toList = .other := by decide +kernel

example :
    decide {
      member := .isSuccess
      argumentCount := 0
      hasSuspendFunctionType := false
      suspendFunctionHasReceiver := false
      createCoroutineCalleeValid := false
      isContinuationReceiver := false
      isResultReceiver := true
    } = ⟨.resultIsSuccess, true, .none⟩ := by decide

example :
    decide {
      member := .isSuccess
      argumentCount := 1
      hasSuspendFunctionType := false
      suspendFunctionHasReceiver := false
      createCoroutineCalleeValid := false
      isContinuationReceiver := false
      isResultReceiver := true
    } = passThrough := by decide

example :
    decide {
      member := .resumeWith
      argumentCount := 1
      hasSuspendFunctionType := false
      suspendFunctionHasReceiver := false
      createCoroutineCalleeValid := false
      isContinuationReceiver := true
      isResultReceiver := true
    } = ⟨.continuationResume, true, .single⟩ := by decide

example :
    decide {
      member := .createCoroutine
      argumentCount := 1
      hasSuspendFunctionType := true
      suspendFunctionHasReceiver := true
      createCoroutineCalleeValid := true
      isContinuationReceiver := false
      isResultReceiver := false
    } = ⟨.unsupportedSuspendFunctionArity, true, .allSupplied⟩ := by decide

end ParserProofs.Tests.JVMCoroutineMemberPlan
end

section
namespace ParserProofs.Tests.JVMSequenceSuspension

open ParserProofs.JVMSequenceSuspension

private def scopeContext := functionContext (some 1) true true

private def scopeCall (receiver : Receiver) : Call :=
  { position := 42, receiver, scopeMember := true }

example : diagnosticPosition scopeContext (scopeCall (.explicitThis (some 1))) = none := rfl

example : diagnosticPosition scopeContext (scopeCall (.explicitThis (some 2))) = some 42 := rfl

example : diagnosticPosition scopeContext (scopeCall .other) = some 42 := rfl

example : diagnosticPosition scopeContext
    (scopeCall (.implicit (some 1) (some 2) (some 3) false)) = none := rfl

example : diagnosticPosition scopeContext
    (scopeCall (.implicit none (some 2) (some 1) false)) = some 42 := rfl

example : diagnosticPosition scopeContext
    (scopeCall (.implicit none (some 2) (some 3) true)) = none := rfl

example : diagnosticPosition (enterLambda scopeContext ⟨some 2, false, false, false, true⟩)
    (scopeCall (.explicitThis none)) = some 42 := rfl

example : diagnosticPosition (enterLambda scopeContext ⟨some 2, false, false, false, true⟩)
    (scopeCall (.explicitThis (some 1))) = none := rfl

example : diagnosticPosition (enterLambda scopeContext ⟨some 2, true, false, true, true⟩)
    (scopeCall (.explicitThis (some 1))) = some 42 := rfl

example : diagnosticPosition (enterLambda scopeContext ⟨none, false, false, true, true⟩)
    { position := 42, receiver := .other } = none := rfl

example : diagnosticPosition scopeContext
    { position := 42, receiver := .other, scopeCallable := true, hasReceiverArgument := true } = none := rfl

example : diagnosticPosition scopeContext
    { position := 42, receiver := .other, scopeCallable := true } = some 42 := rfl

example : diagnosticPosition scopeContext
    { position := 42, receiver := .other, stdlibBuilder := true } = none := rfl

end ParserProofs.Tests.JVMSequenceSuspension
end
