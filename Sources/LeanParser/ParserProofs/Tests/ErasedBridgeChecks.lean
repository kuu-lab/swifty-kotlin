import ParserProofs.ErasedBridgeChecks

namespace ParserProofs.Tests.ErasedBridgeChecks

open ParserProofs.ErasedBridgeChecks

example : acceptsNull [⟨1, .typeParam, false, 10, some 2⟩, ⟨2, .other, false, 0, none⟩] 1 = false := by native_decide
example : barrierCheckType [⟨1, .typeParam, false, 10, some 2⟩, ⟨2, .other, false, 0, none⟩] 1 = some 2 := by native_decide
example : acceptsNull [⟨1, .typeParam, false, 10, some 2⟩, ⟨2, .typeParam, true, 11, some 3⟩, ⟨3, .other, false, 0, none⟩] 1 = true := by native_decide
example : barrierCheckType [⟨1, .typeParam, false, 10, some 2⟩, ⟨2, .typeParam, true, 11, some 3⟩, ⟨3, .other, false, 0, none⟩] 1 = some 3 := by native_decide
example : acceptsNull [⟨1, .typeParam, false, 10, some 1⟩] 1 = true ∧ barrierCheckType [⟨1, .typeParam, false, 10, some 1⟩] 1 = none := by native_decide

private def castNodes : List TypeNode :=
  [⟨1, .typeParam, false, 10, some 2⟩,
   ⟨2, .typeParam, true, 11, some 3⟩,
   ⟨3, .primitive, false, 0, none⟩,
   ⟨4, .typeParam, false, 12, some 5⟩,
   ⟨5, .typeParam, true, 12, some 5⟩,
   ⟨6, .other, false, 0, none⟩,
   ⟨7, .stringStruct, false, 0, none⟩]

example : argumentCastPlan castNodes 1 4 1 4 99 false = some ⟨3, 99, true⟩ := by decide
example : argumentCastPlan castNodes 6 4 1 4 99 false = some ⟨3, 99, false⟩ := by decide
example : argumentCastPlan castNodes 7 6 7 1 99 false = none := by decide
example : argumentCastPlan castNodes 7 6 7 1 99 true = some ⟨7, 3, true⟩ := by decide
example : argumentCastPlan castNodes 4 1 4 1 99 false = none := by decide

end ParserProofs.Tests.ErasedBridgeChecks
