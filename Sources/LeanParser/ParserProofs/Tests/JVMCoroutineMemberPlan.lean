import ParserProofs.JVMCoroutineMemberPlan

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
