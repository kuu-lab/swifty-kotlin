import ParserProofs.ReifiedEnumValuesLowering

namespace ParserProofs.Tests.ReifiedEnumValuesLowering

open ParserProofs.ReifiedEnumValuesLowering

private def call (argument result : UInt64) : InstructionFacts :=
  .call ⟨argument, result, .other, 1, true, true, true, true, false, 0⟩

example : scan [.constInt 10 77, call 10 20] [77] false =
    [⟨.passThrough, none⟩, ⟨.concreteEnum, some 77⟩] := by
  native_decide

example : scan [.constInt 10 77, call 10 20] [78] false =
    [⟨.passThrough, none⟩, ⟨.keepWithDiagnostic, some 77⟩] := by
  native_decide

example : scan [.constSymbol 10 true, .copy 10 11, call 11 20] [] false =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.runtimeToken, none⟩] := by
  native_decide

example : scan [.constSymbol 10 true, .copy 10 11, call 11 20] [] true =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.keepWithoutDiagnostic, none⟩] := by
  native_decide

example : scan [
    .constSymbol 10 true,
    .call ⟨10, 11, .captureLoad, 2, true, true, false, false, false, 0⟩,
    .copy 11 12,
    .call ⟨12, 13, .pairFirst, 1, true, true, false, false, false, 0⟩,
    call 13 20
  ] [] false =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.passThrough, none⟩,
     ⟨.passThrough, none⟩, ⟨.runtimeToken, none⟩] := by
  native_decide

example : scan [
    .constInt 10 77,
    .copy 10 11,
    .constInt 11 55,
    .copy 10 11,
    call 11 20
  ] [55, 77] false =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.passThrough, none⟩,
     ⟨.passThrough, none⟩, ⟨.concreteEnum, some 77⟩] := by
  native_decide

example : scan [
    .constInt 10 99,
    .call ⟨10, 20, .other, 1, true, true, true, true, true, 77⟩
  ] [77] false =
    [⟨.passThrough, none⟩, ⟨.keepWithDiagnostic, some 99⟩] := by
  native_decide

example : scan [
    .call ⟨10, 20, .other, 1, true, true, true, true, true, 77⟩
  ] [77] true =
    [⟨.concreteEnum, some 77⟩] := by
  native_decide

end ParserProofs.Tests.ReifiedEnumValuesLowering
