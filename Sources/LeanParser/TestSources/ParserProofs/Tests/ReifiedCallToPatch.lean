import ParserProofs.TypeAliasNullReified

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.ReifiedCallTokenPlan

open ParserProofs.ReifiedCallTokenPlan

private def argument (shape : SourceShape) (reified nullable : Bool) : ArgumentFacts :=
  ⟨shape, reified, nullable⟩

example :
    plan false false #[argument .typeParameter true false, argument .anyIntersection false false] =
      #[⟨.forwardParameter, .typeParameter⟩, ⟨.encodeAny, .any⟩] := by
  decide +kernel

example :
    plan true false #[argument .typeParameter true true, argument .concrete false false] =
      #[⟨.forwardNullableParameter, .omit⟩, ⟨.encodeArgument, .omit⟩] := by
  decide +kernel

example :
    plan false true #[argument .anyIntersection true false, argument .concrete false false] =
      #[⟨.forwardParameter, .omit⟩, ⟨.encodeArgument, .omit⟩] := by
  decide +kernel

end ParserProofs.Tests.ReifiedCallTokenPlan
end

section
namespace ParserProofs.Tests.ReifiedEnumValuesLowering

open ParserProofs.ReifiedEnumValuesLowering

private def call (argument result : UInt64) : InstructionFacts :=
  .call ⟨argument, result, .other, 1, true, true, true, true, false, 0⟩

example : scan [.constInt 10 77, call 10 20] [77] false =
    [⟨.passThrough, none⟩, ⟨.concreteEnum, some 77⟩] := by
  decide

example : scan [.constInt 10 77, call 10 20] [78] false =
    [⟨.passThrough, none⟩, ⟨.keepWithDiagnostic, some 77⟩] := by
  decide

example : scan [.constSymbol 10 true, .copy 10 11, call 11 20] [] false =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.runtimeToken, none⟩] := by
  decide

example : scan [.constSymbol 10 true, .copy 10 11, call 11 20] [] true =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.keepWithoutDiagnostic, none⟩] := by
  decide

example : scan [
    .constSymbol 10 true,
    .call ⟨10, 11, .captureLoad, 2, true, true, false, false, false, 0⟩,
    .copy 11 12,
    .call ⟨12, 13, .pairFirst, 1, true, true, false, false, false, 0⟩,
    call 13 20
  ] [] false =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.passThrough, none⟩,
     ⟨.passThrough, none⟩, ⟨.runtimeToken, none⟩] := by
  decide

example : scan [
    .constInt 10 77,
    .copy 10 11,
    .constInt 11 55,
    .copy 10 11,
    call 11 20
  ] [55, 77] false =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.passThrough, none⟩,
     ⟨.passThrough, none⟩, ⟨.concreteEnum, some 77⟩] := by
  decide

example : scan [
    .constInt 10 99,
    .call ⟨10, 20, .other, 1, true, true, true, true, true, 77⟩
  ] [77] false =
    [⟨.passThrough, none⟩, ⟨.keepWithDiagnostic, some 99⟩] := by
  decide

example : scan [
    .call ⟨10, 20, .other, 1, true, true, true, true, true, 77⟩
  ] [77] true =
    [⟨.concreteEnum, some 77⟩] := by
  decide

end ParserProofs.Tests.ReifiedEnumValuesLowering
end

section
namespace ParserProofs.Tests.ReifiedPatchPlan

open ParserProofs.ReifiedPatchPlan

example : decide ⟨0, 0xBD, 0, true, false, false, true, false⟩ = .anewarray := by decide
example : decide ⟨1, 0xC0, 0, true, false, false, true, false⟩ = .checkcastNotNull := by decide
example : decide ⟨1, 0xC0, 0, true, true, false, true, false⟩ = .checkcast := by decide
example : decide ⟨2, 0xC0, 0, true, false, false, true, false⟩ = .safeCastHelper := by decide
example : decide ⟨3, 0xC1, 0, true, false, false, true, false⟩ = .instanceOf := by decide
example : decide ⟨3, 0xC1, 0, true, false, true, true, false⟩ = .isOrNullHelper := by decide
example : decide ⟨4, 0x12, 0, true, false, false, true, false⟩ = .ldcClass := by decide
example : decide ⟨4, 0x13, 0, true, false, false, true, false⟩ = .ldcClass := by decide
example : decide ⟨6, 0x01, 0, true, false, false, false, false⟩ = .typeOfHelper := by decide
example : decide ⟨6, 0x01, 0, false, false, false, true, false⟩ = .rejectMissingTypeArgument := by decide
example : decide ⟨0, 0xBD, 0, true, false, false, false, false⟩ = .rejectUnsupportedClassType := by decide
example : decide ⟨1, 0xBD, 0, true, false, false, true, false⟩ = .rejectUnsupportedForm := by decide

end ParserProofs.Tests.ReifiedPatchPlan
end
