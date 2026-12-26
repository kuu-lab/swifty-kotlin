import ParserProofs.Callable
import Init.Data.String.Lemmas.Intercalate
import ParserProofs.Runtime.CallableReferenceToRuntime
import ParserProofs.Runtime.SemaLookupImportRuntime

section

/- Original module: CallableReferenceDescription. -/

namespace ParserProofs.Tests.CallableReferenceDescription

open ParserProofs.CallableReferenceDescription

example : functionForm
    { name := "top"
      callableType := some ⟨[], "kotlin.Unit", false⟩
      signature := none
      targetKind := .other
      targetIsMemberExtension := false
      ownerReceiverTypeName := none
      innerConstructorOuterTypeName := none } = .topLevel := by decide

example : functionForm
    { name := "member"
      callableType := some ⟨[], "kotlin.Unit", false⟩
      signature := none
      targetKind := .other
      targetIsMemberExtension := false
      ownerReceiverTypeName := some "sample.Owner"
      innerConstructorOuterTypeName := none } = .member := by decide

example : functionForm
    { name := "extend"
      callableType := some ⟨[], "kotlin.Unit", false⟩
      signature := some ⟨some "kotlin.String", [], "kotlin.Unit"⟩
      targetKind := .other
      targetIsMemberExtension := true
      ownerReceiverTypeName := some "sample.Owner"
      innerConstructorOuterTypeName := none } = .memberExtension := by decide

example : functionForm
    { name := "extend"
      callableType := some ⟨[], "kotlin.Unit", false⟩
      signature := some ⟨some "kotlin.String", [], "kotlin.Unit"⟩
      targetKind := .other
      targetIsMemberExtension := false
      ownerReceiverTypeName := none
      innerConstructorOuterTypeName := none } = .extension := by decide

example : propertyForm
    { memberName := "top"
      isMutable := true
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := true
      ownerKind := .none
      ownerQualifiedName := ""
      extensionReceiverTypeName := none } = .topLevel := by decide

example : propertyForm
    { memberName := "member"
      isMutable := false
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := true
      ownerKind := .interface
      ownerQualifiedName := "sample.Owner"
      extensionReceiverTypeName := none } = .member := by decide

example : propertyForm
    { memberName := "memberExtension"
      isMutable := true
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := true
      ownerKind := .enumClass
      ownerQualifiedName := "sample.Owner"
      extensionReceiverTypeName := some "kotlin.String" } = .memberExtension := by decide

example : propertyForm
    { memberName := "extension"
      isMutable := false
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := true
      ownerKind := .none
      ownerQualifiedName := ""
      extensionReceiverTypeName := some "kotlin.String" } = .extension := by decide

example : propertyForm
    { memberName := "missing"
      isMutable := false
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := false
      ownerKind := .class
      ownerQualifiedName := "sample.Owner"
      extensionReceiverTypeName := some "kotlin.String" } = .unresolved := by decide

end ParserProofs.Tests.CallableReferenceDescription

end

section
namespace ParserProofs.Tests.CallableCoreHelpers
open ParserProofs.CallableReferenceDescription

private theorem foldl_prefix (items : List String) (pre acc : String) :
    items.foldl (fun rendered item => rendered ++ ", " ++ item) (pre ++ acc) =
      pre ++ items.foldl (fun rendered item => rendered ++ ", " ++ item) acc := by
  induction items generalizing acc with
  | nil => rfl
  | cons first rest ih =>
    simp only [List.foldl_cons]
    simpa only [String.append_assoc] using ih (acc ++ ", " ++ first)

private theorem intercalate_eq_foldl (rest : List String) (first : String) :
    String.intercalate ", " (first :: rest) =
      rest.foldl (fun rendered item => rendered ++ ", " ++ item) first := by
  induction rest generalizing first with
  | nil => simp
  | cons head tail ih =>
    rw [String.intercalate_cons_cons, ih head, List.foldl_cons]
    exact (foldl_prefix tail (first ++ ", ") head).symm

private def legacyCommaJoin : List String → String
  | [] => ""
  | first :: rest => rest.foldl (fun rendered item => rendered ++ ", " ++ item) first

-- The replacement preserves every possible list of strings, not only the fixtures.
private theorem intercalate_eq_legacy (items : List String) :
    String.intercalate ", " items = legacyCommaJoin items := by
  cases items with
  | nil => rfl
  | cons first rest => exact intercalate_eq_foldl rest first

#guard commaJoin [] == ""
#guard commaJoin [""] == ""
#guard commaJoin ["", ""] == ", "
#guard commaJoin ["Int", "", "資料", "é🙂", "A, B"] == "Int, , 資料, é🙂, A, B"
#guard commaJoin ["Map<String, Int>", "List<🙂>"] == "Map<String, Int>, List<🙂>"

end ParserProofs.Tests.CallableCoreHelpers
end

section

/- Original module: CallableReferenceInferenceContext. -/

namespace ParserProofs.Tests.CallableReferenceInferenceContext

open ParserProofs.Runtime.CallableReferenceInferenceContext

example : (run ⟨#[1, 41, 4, 1, 0, 41], 4, 1⟩).postponed = 41 := by native_decide

example :
    let capturedReturn := run ⟨#[2, 41, 4, 2, 0, 0, 41], 4, 2⟩
    capturedReturn.contains = false ∧ capturedReturn.postponed = 41 := by native_decide

example :
    let inputUsesOtherParameter := run ⟨#[1, 41, 1, 42, 3, 1, 4, 3, 1, 2, 0, 41, 42], 8, 3⟩
    inputUsesOtherParameter.contains = true ∧ inputUsesOtherParameter.postponed = (0 : UInt64) - 1 := by
  native_decide

example : (run ⟨#[3, 1, 0], 2, 1⟩).valid = false := by native_decide
example : (run ⟨#[4, 0], 2, 0⟩).valid = false := by native_decide

end ParserProofs.Tests.CallableReferenceInferenceContext

end

section

/- Original module: CallableReferenceToReflection. -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
open ParserProofs.CallableReferenceBranchAdaptation

example : plans true 1 1 [⟨false, true, true, [.block 11, .block 12, .functionReference 13]⟩] =
    [⟨0, 13, [12, 11]⟩] := by
  native_decide

example : plans true 2 2 [
    ⟨false, true, true, [.functionReference 21]⟩,
    ⟨false, true, true, [.block 30, .functionReference 31]⟩
  ] = [⟨0, 21, []⟩, ⟨1, 31, [30]⟩] := by
  native_decide
end

section
namespace ParserProofs.Tests.CallableReflectionParameterPlan

open ParserProofs.CallableReflectionParameterPlan

def memberContextInput : Input := {
  parameterCount := 4,
  receiverCount := 1,
  contextParameterCount := 1,
  contextParameterSymbolCount := 2,
  valueParameterSymbolCount := 2,
  optionalFlags := #[true, false],
  varargFlags := #[false, true],
  isSetter := false,
  hasReceiverTargetInfo := true,
  receiverMatchesContext := false,
  isExtensionPropertyReceiver := false,
  receiverOwnerIsClassLike := true
}

example : (parameterPlan memberContextInput 0).kind = 0 := by decide
example : (parameterPlan memberContextInput 1).nameSource = NameSource.context := by decide
example : (parameterPlan memberContextInput 1).nameIndex = 1 := by decide
example : (parameterPlan memberContextInput 1).kind = 3 := by decide
example : (parameterPlan memberContextInput 2).nameIndex = 0 := by decide
example : (parameterPlan memberContextInput 2).valueParameterIndex = some 0 := by decide
example : (parameterPlan memberContextInput 2).isOptional = true := by decide
example : (parameterPlan memberContextInput 3).nameIndex = 1 := by decide
example : (parameterPlan memberContextInput 3).isVararg = true := by decide

def setterInput : Input := {
  parameterCount := 2,
  receiverCount := 1,
  contextParameterCount := 0,
  contextParameterSymbolCount := 0,
  valueParameterSymbolCount := 1,
  optionalFlags := #[false],
  varargFlags := #[false],
  isSetter := true,
  hasReceiverTargetInfo := true,
  receiverMatchesContext := false,
  isExtensionPropertyReceiver := true,
  receiverOwnerIsClassLike := true
}

example : (parameterPlan setterInput 1).nameSource = NameSource.setter := by decide
example : (parameterPlan setterInput 0).kind = 1 := by decide
example : (parameterPlan setterInput 1).kind = 2 := by decide

end ParserProofs.Tests.CallableReflectionParameterPlan
end

end

section

/- Original module: AdaptedReferenceTarget. -/

namespace ParserProofs.Tests.AdaptedReferenceTarget

open ParserProofs.Runtime.AdaptedReferenceTarget

private def inputOf (sourcePresent collectionPresent collectionSupported foreignPresent textPresent
    hasReference extensionInProgram extensionInImports textExtensionReceiver unbound : Bool)
    (sourceConstructor sourceStatic sourceOwnerInner : Bool) : Input :=
  { sourcePresent := sourcePresent
    sourceConstructor := sourceConstructor
    sourceStatic := sourceStatic
    sourceOwnerInner := sourceOwnerInner
    collectionPresent := collectionPresent
    collectionConstructor := false
    collectionStatic := false
    collectionOwnerInner := false
    collectionSupported := collectionSupported
    foreignPresent := foreignPresent
    foreignConstructor := false
    foreignStatic := false
    foreignOwnerInner := false
    textPresent := textPresent
    textConstructor := false
    textStatic := false
    textOwnerInner := false
    hasReference := hasReference
    extensionInProgram := extensionInProgram
    extensionInImports := extensionInImports
    textExtensionReceiver := textExtensionReceiver
    unbound := unbound }

/-- The runtime adapter encodes the source target as tag 1 and captures the
    bound receiver for a plain member method. -/
example :
    let result := run (inputOf true true true false false false false false false false false false false)
    result.target = 1 ∧ result.needsBound = true ∧ result.needsDispatch = false
    ∧ result.member = true ∧ result.missingTarget = false := by
  decide

/-- An unbound reference never captures the bound receiver, even for a
    member target, and the foreign tag is encoded as 3. -/
example :
    let result := run (inputOf false false false true false false false false false true false true false)
    result.target = 3 ∧ result.needsBound = false ∧ result.missingTarget = false := by
  decide

/-- The restricted collection substitute only wins when supported; without
    the support flag the foreign candidate takes over. -/
example :
    (run (inputOf false true true true true false false false false false false false false)).target = 2
    ∧ (run (inputOf false true false true true false false false false false false false false)).target = 3 := by
  decide

/-- The missing-target diagnostic fires exactly when no method and no plain
    reference exists; a plain reference alone suppresses it. -/
example :
    (run (inputOf false false false false false false false false false false false false false)).missingTarget = true
    ∧ (run (inputOf false false false false false true false false false false false false false)).missingTarget = false := by
  decide

/-- An inner-class constructor captures the enclosing instance even though
    constructors are never members. -/
example :
    let result := run (inputOf true false false false false false false false false false true false true)
    result.constructor = true ∧ result.innerConstructor = true ∧ result.needsBound = true
    ∧ result.member = false := by
  decide

/-- A member extension captures both the bound and the dispatch receiver. -/
example :
    let result := run (inputOf true false false false false false true false false false false false false)
    result.needsBound = true ∧ result.needsDispatch = true ∧ result.extensionMember = true := by
  decide

end ParserProofs.Tests.AdaptedReferenceTarget

end

section

/- Original module: CallableConflictScalar. -/

namespace ParserProofs.Tests.CallableConflictScalar

open ParserProofs.Runtime.CallableConflictFFI

example (incoming existing context : UInt8) :
    (run ⟨incoming, existing, context⟩).comparison =
      compare incoming existing context := rfl

end ParserProofs.Tests.CallableConflictScalar

end
