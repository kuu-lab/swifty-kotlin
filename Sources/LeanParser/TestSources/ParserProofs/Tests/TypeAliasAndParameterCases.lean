import Std.Data.HashSet.Lemmas
import ParserProofs.Runtime.TypeAliasNullReifiedRuntime
import SemaProofs.OverloadResolutionPlans
import ParserProofs.TypeAliasToDisplay
import ParserProofs.TypeAliasNullReified
import ParserProofs.Runtime.DuplicateTypeParameterNames

section

/- Original module: TypeAliasConstructorBinding. -/

open ParserProofs.TypeAliasConstructorBinding

example :
    plan 3 #[true, false, true] #[10, 11, 12, 20, 21] #[2, 20, 4, 20]
      = #[⟨0, .owner 0⟩, ⟨2, .owner 2⟩, ⟨3, .specialized 3⟩] := by native_decide

example :
    plan 0 #[true, true] #[10] #[10]
      = #[⟨0, .owner 0⟩, ⟨0, .specialized 0⟩] := by native_decide

end

section

open ParserProofs.Runtime.TypeAliasConstructorPlanFFI

-- An untrusted parameter count must not allocate an expanded index range.
#guard (run ⟨#[0, 0xffffffffffffffff, 0, 0]⟩).valid
#guard (run ⟨#[0, 0xffffffffffffffff, 0, 0]⟩).constructorCount == 0xffffffffffffffff
#guard (run ⟨#[0, 0xffffffffffffffff, 0, 0]⟩).words.isEmpty
#guard !(run ⟨#[0, 1, 0xffffffffffffffff, 0]⟩).valid
#guard !(run ⟨#[2, 1, 0, 0]⟩).valid
#guard !(run ⟨#[1, 1, 1, 0, 0xffffffffffffffff]⟩).valid

end

section

/- Original module: TypeAliasCycles. -/


namespace ParserProofs.Tests.TypeAliasCycles

open ParserProofs.TypeAliasCycles

private def chain (size : Nat) : Graph :=
  (List.range size).toArray.map fun node => if node + 1 < size then [node + 1] else []

#guard detectWithWorklist (chain 8192) == some []
#guard detectWithWorklist #[[1, 2], [3], [3], []] == some []
#guard detectWithWorklist #[[1], [0], [1], [4], []] == some [0, 1, 2]

end ParserProofs.Tests.TypeAliasCycles

end

section

/- Original module: TypeAliasNullReifiedCases. -/

section

/-! ## ActualTypeAlias -/

namespace ParserProofs.Tests.ActualTypeAlias

open ParserProofs.ActualTypeAlias

private def lookup : Lookup Id where
  underlyingClass id :=
    match id with
    | 1 => some (2, true)
    | 2 => some (3, true)
    | 6 => some (2, false)
    | 7 => some (8, true)
    | 8 => some (7, true)
    | _ => none
  symbol id :=
    match id with
    | 1 | 2 | 6 | 7 | 8 => some ⟨aliasKind, false⟩
    | 3 | 5 => some ⟨classKind, true⟩
    | 4 => some ⟨classKind, false⟩
    | _ => none
  actual id :=
    match id with
    | 3 => some 4
    | 5 => some 1
    | _ => none
  parent id := if id == 10 then some 4 else none

example : Id.run (targetClass lookup 1) = some 4 := by native_decide
example : Id.run (targetClass lookup 6) = none := by native_decide
example : Id.run (targetClass lookup 7) = none := by native_decide
example : Id.run (targetClass { lookup with actual := fun _ => some 1 } 1) = some 3 := by native_decide
example : Id.run (memberOwner lookup 5) = some 4 := by native_decide
example : Id.run (memberOwner lookup 3) = none := by decide
example : Id.run (memberMatches lookup 4 7 10 7) = true := by decide
example : Id.run (memberMatches lookup 3 7 10 7) = false := by decide
example : Id.run (memberMatches lookup 4 7 10 9) = false := by decide

end ParserProofs.Tests.ActualTypeAlias

end

section

/-! ## ClassRefReceiverNullability -/

namespace ParserProofs.Tests.ClassRefReceiverNullability

open ParserProofs.ClassRefReceiverNullability

example : canBeNull #[.leaf true] true true = false := by decide
example : canBeNull #[.leaf true] false true = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.leaf true] true false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.leaf false] false false = false := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false []] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter true [1], .leaf false] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false [1], .leaf true] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.intersection [1, 2], .parameter false [2], .leaf true] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.intersection [1, 2], .parameter false [], .leaf false] false false = false := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false [0]] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false [1], .parameter false [0]] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false [1], .intersection [0, 2], .leaf false] false false = false := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide

end ParserProofs.Tests.ClassRefReceiverNullability

end

section

/-! ## ImplicitReceiverNullability -/

namespace ParserProofs.Tests.ImplicitReceiverNullability

open ParserProofs.ImplicitReceiverNullability

private def compatFacts : CompatFacts := {
  callSiteNullability := .nullable
  subtypeMatch := false
  declaredIsTypeParam := false
  boundsExhausted := false
  boundNullability := .nonNull
}

private def unsafeFacts : UnsafeFacts := {
  supplyingNullability := .nullable
  hasSignature := true
  hasDeclaredReceiver := true
  compatible := false
  isMemberExtension := false
  hasName := true
  nameClass := .other
  argCount := 0
}

-- A non-null or platform call-site receiver is compatible before the
-- subtype oracle ever runs.
example : compatActionAtStage .initial { compatFacts with callSiteNullability := .nonNull } = .compatible := by decide
example : compatActionAtStage .initial { compatFacts with callSiteNullability := .platformType } = .compatible := by decide

-- The oracle chain preserves the production short-circuit order.
example : compatActionAtStage .initial compatFacts = .needSubtype := by decide
example : compatActionAtStage .subtype { compatFacts with subtypeMatch := true } = .compatible := by decide
example : compatActionAtStage .subtype compatFacts = .needTypeParamShape := by decide
example : compatActionAtStage .typeParamShape compatFacts = .incompatible := by decide
example : compatActionAtStage .typeParamShape { compatFacts with declaredIsTypeParam := true } = .needBoundNullability := by decide

-- Empty bounds: the stream is exhausted on the first request, and the
-- type parameter accepts the nullable receiver.
example : compatActionAtStage .bounds { compatFacts with declaredIsTypeParam := true, boundsExhausted := true } = .compatible := by decide

-- A nullable or platform bound accepts the nullable receiver and the
-- stream continues; a non-null bound short-circuits to incompatible.
example : compatActionAtStage .bounds { compatFacts with boundNullability := .nullable } = .needBoundNullability := by decide
example : compatActionAtStage .bounds { compatFacts with boundNullability := .platformType } = .needBoundNullability := by decide
example : compatActionAtStage .bounds compatFacts = .incompatible := by decide

-- The cheap guards keep non-nullable receivers and non-extension
-- candidates safe without the compatibility oracle.
example : unsafeActionAtStage .initial { unsafeFacts with supplyingNullability := .nonNull } = .safe := by decide
example : unsafeActionAtStage .initial { unsafeFacts with supplyingNullability := .platformType } = .safe := by decide
example : unsafeActionAtStage .initial { unsafeFacts with hasSignature := false } = .needSignature := by decide
example : unsafeActionAtStage .initial unsafeFacts = .needSignature := by decide
example : unsafeActionAtStage .afterSignature { unsafeFacts with hasSignature := false } = .safe := by decide
example : unsafeActionAtStage .afterSignature { unsafeFacts with hasDeclaredReceiver := false } = .safe := by decide
example : unsafeActionAtStage .afterSignature unsafeFacts = .needCompatibility := by decide

-- After compatibility: a compatible receiver is safe; member extensions
-- and nameless candidates are unsafe.
example : unsafeActionAtStage .afterCompat { unsafeFacts with compatible := true } = .safe := by decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with isMemberExtension := true } = .unsafeCall := by decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with hasName := false } = .unsafeCall := by decide

-- The `Any` member arity exceptions: exact-shape `toString`, `hashCode`
-- and `equals` calls stay safe on the nullable receiver.
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .toString, argCount := 0 } = .safe := by decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .hashCode, argCount := 0 } = .safe := by decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .equals, argCount := 1 } = .safe := by decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .toString, argCount := 1 } = .unsafeCall := by decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .hashCode, argCount := 2 } = .unsafeCall := by decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .equals, argCount := 0 } = .unsafeCall := by decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .equals, argCount := 2 } = .unsafeCall := by decide
example : unsafeActionAtStage .afterCompat unsafeFacts = .unsafeCall := by decide

end ParserProofs.Tests.ImplicitReceiverNullability

end

section

/-! ## ReifiedCallToPatch -/


-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.ReifiedCallTokenPlan

open ParserProofs.ReifiedCallTokenPlan

private def argument (shape : SourceShape) (reified nullable : Bool) : ArgumentFacts :=
  ⟨shape, reified, nullable⟩

example :
    plan false #[argument .typeParameter true false, argument .anyIntersection false false] =
      #[⟨.forwardParameter, .typeParameter⟩, ⟨.encodeAny, .any⟩] := by
  decide +kernel

example :
    plan true #[argument .typeParameter true true, argument .concrete false false] =
      #[⟨.forwardNullableParameter, .omit⟩, ⟨.encodeArgument, .omit⟩] := by
  decide +kernel

example :
    plan false #[argument .anyIntersection true false, argument .concrete false false] =
      #[⟨.forwardParameter, .typeParameter⟩, ⟨.encodeArgument, .argument⟩] := by
  decide +kernel

end ParserProofs.Tests.ReifiedCallTokenPlan
end

section
namespace ParserProofs.Tests.ReifiedEnumValuesLowering

open ParserProofs.ReifiedEnumValuesLowering

private def call (argument result : UInt64) : InstructionFacts :=
  .call ⟨argument, result, .other, 1, true, true, true, true, false, 0⟩

attribute [local simp] scan scanFacts initialState propagate actionFor tokenFor unresolvedAction call

example : scan [.constInt 10 77, call 10 20] [77] false =
    [⟨.passThrough, none⟩, ⟨.concreteEnum, some 77⟩] := by
  simp +decide

example : scan [.constInt 10 77, call 10 20] [78] false =
    [⟨.passThrough, none⟩, ⟨.keepWithDiagnostic, some 77⟩] := by
  simp +decide

example : scan [.constSymbol 10 true, .copy 10 11, call 11 20] [] false =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.runtimeToken, none⟩] := by
  simp +decide

example : scan [.constSymbol 10 true, .copy 10 11, call 11 20] [] true =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.keepWithoutDiagnostic, none⟩] := by
  simp +decide

example : scan [
    .constSymbol 10 true,
    .call ⟨10, 11, .captureLoad, 2, true, true, false, false, false, 0⟩,
    .copy 11 12,
    .call ⟨12, 13, .pairFirst, 1, true, true, false, false, false, 0⟩,
    call 13 20
  ] [] false =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.passThrough, none⟩,
     ⟨.passThrough, none⟩, ⟨.runtimeToken, none⟩] := by
  simp +decide

example : scan [
    .constInt 10 77,
    .copy 10 11,
    .constInt 11 55,
    .copy 10 11,
    call 11 20
  ] [55, 77] false =
    [⟨.passThrough, none⟩, ⟨.passThrough, none⟩, ⟨.passThrough, none⟩,
     ⟨.passThrough, none⟩, ⟨.concreteEnum, some 77⟩] := by
  simp +decide [Std.HashMap.getElem_insert]

example : scan [
    .constInt 10 99,
    .call ⟨10, 20, .other, 1, true, true, true, true, true, 77⟩
  ] [77] false =
    [⟨.passThrough, none⟩, ⟨.keepWithDiagnostic, some 99⟩] := by
  simp +decide

example : scan [
    .call ⟨10, 20, .other, 1, true, true, true, true, true, 77⟩
  ] [77] true =
    [⟨.concreteEnum, some 77⟩] := by
  simp +decide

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

end

end

section

/- Original module: DuplicateTypeParameterNames. -/

namespace ParserProofs.Tests.DuplicateTypeParameterNames

open ParserProofs.Runtime.DuplicateTypeParameterNames

example : duplicates #[] = #[] := by simp [duplicates]
example : duplicates #[1, 2, 3] = #[] := by simp [duplicates]
example : duplicates #[1, 2, 2, 1, 2] = #[2, 1] := by simp [duplicates]

end ParserProofs.Tests.DuplicateTypeParameterNames

end
