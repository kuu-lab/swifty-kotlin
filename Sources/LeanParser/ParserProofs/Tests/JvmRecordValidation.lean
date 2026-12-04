import ParserProofs.JvmRecordValidation

namespace ParserProofs.Tests.JvmRecordValidation

open ParserProofs.JvmRecordValidation

example : diagnostics [1,1,0,0,1] 0 0 0 = [diagTargetTooOld, 0] := by native_decide

example : diagnostics [1,0,0,0,1, 1,1, 0,1, 1,0] 3 0 0 =
  [diagMutableConstructorProperty, 0, diagNonFinalVararg, 0,
   diagNonFinalVararg, 0, diagMutableConstructorProperty, 0] := by native_decide

example : diagnostics [1,0,0,0,1, 0,0, 1,0,0, 0,1,0, 0,0,1, 1, 0] 1 3 2 =
  [diagDelegatedInterface, 0, diagClassSupertype, 1, diagClassSupertype, 2, diagAdditionalField, 0] := by
  native_decide

example : diagnostics [1,0,0,0,1] 1 0 0 = [] := by native_decide

end ParserProofs.Tests.JvmRecordValidation
