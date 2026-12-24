import ParserProofs.Runtime.ArrayClassLiteralFFI
import ParserProofs.ArrayConstructorPlanning
import ParserProofs.FrontendLiterals

section

/- Original module: ArrayClassLiteral. -/

namespace ParserProofs.Tests.ArrayClassLiteral

open ParserProofs.ArrayClassLiteral

example : accepts [1, 0, 1, 3] = true := rfl
example : accepts [1, 0, 1, 0, 1, 1, 0] = true := rfl
example : accepts [1, 0, 1, 0, 1, 2, 1] = true := rfl
example : accepts [1, 0, 1, 0, 1, 2, 0] = false := rfl
example : accepts [1, 0, 1, 0, 1, 4] = false := rfl
example : accepts [1, 0, 1, 5] = false := rfl
example : accepts [1, 0, 2, 3] = false := rfl
example : accepts [1, 0, 1, 0, 0] = false := rfl
example : accepts [1, 0, 1, 1, 1] = false := rfl
example : accepts [1, 1, 1, 3] = false := rfl
example : accepts [1, 0, 1] = false := rfl

open ParserProofs.Runtime.ArrayClassLiteralFFI

example : (run ⟨#[]⟩).accepted = 0 := by decide +kernel
example : (run ⟨#[1, 0, 1, 0, 1, 2, 1]⟩).accepted = 1 := by decide +kernel
example : (run ⟨#[1, 0, 1, 0, 1, 2, 0]⟩).accepted = 0 := by decide +kernel
example : (run ⟨#[1, 0, 1, 18446744073709551615]⟩).accepted = 0 := by decide +kernel

end ParserProofs.Tests.ArrayClassLiteral

end

section

/- Original module: ArrayConstructorCallPlan. -/

namespace ParserProofs.Tests.ArrayConstructorCallPlan

open ParserProofs.ArrayConstructorCallPlan

private def sourceBacked : Input :=
  { arity := 2, isFunction := true, isSourceBacked := true, isTopLevelKotlin := true,
    parameterCount := 2, hasArrayName := true, returnsArray := true }

example : plan { arity := 1, isBuiltin := true } = some ⟨0, none, false⟩ := rfl
example : plan { arity := 3, isBuiltin := true } = none := rfl
example : plan { sourceBacked with arity := 1, parameterCount := 1 } = none := rfl
example : plan { sourceBacked with isTopLevelKotlin := false } = none := rfl
example : plan { sourceBacked with hasSpecialCallKind := true } = none := rfl
example : plan { sourceBacked with isFunction := false } = none := rfl
example : plan { sourceBacked with isSourceBacked := false } = none := rfl
example : plan { sourceBacked with hasReceiver := true } = none := rfl
example : plan { sourceBacked with hasArrayName := false } = none := rfl
example : plan { sourceBacked with returnsArray := false } = none := rfl
example : plan { sourceBacked with parameterCount := 1 } = none := rfl

example : plan sourceBacked = some ⟨0, some 1, false⟩ := rfl
example : plan { sourceBacked with second := { isLambdaLiteral := true } } =
    some ⟨0, some 1, true⟩ := rfl
example : plan { sourceBacked with first := { label := .init }, second := { label := .size } } =
    some ⟨1, some 0, false⟩ := rfl
example : plan { sourceBacked with first := ⟨.init, true⟩, second := { label := .size } } =
    some ⟨1, some 0, true⟩ := rfl
example : plan { sourceBacked with first := { label := .init } } = none := rfl

end ParserProofs.Tests.ArrayConstructorCallPlan

open ParserProofs.ArrayConstructorTarget

example : selectTarget "IntArray" #[⟨true, "sample"⟩] #[] = .noMatch := by native_decide

example : selectTarget "IntArray" #[⟨false, ""⟩] #[] = .builtin 6 := by native_decide

example : selectTarget "LocalArray" #[] #[.typeAlias, .other, .typeAlias] =
    .aliases #[0, 2] := by native_decide

example : selectTarget "LocalArray" #[] #[.typeAlias, .function, .constructor] =
    .noMatch := by native_decide

example : planAliasExpansion ⟨true, true, #["kotlin", "Array"], "Array",
    some (.value (some 7)), #[7]⟩ = some ⟨0, .none⟩ := by native_decide

example : planAliasExpansion ⟨true, true, #["kotlin", "Array"], "Array",
    some .star, #[]⟩ = some ⟨0, .any⟩ := by native_decide

example : planAliasExpansion ⟨true, true, #["kotlin", "IntArray"], "IntArray",
    none, #[]⟩ = some ⟨6, .none⟩ := by native_decide

example : planAliasExpansion ⟨true, false, #["kotlin", "Array"], "Array",
    none, #[]⟩ = none := by native_decide

example : planAliasExpansion ⟨true, true, #["sample", "Array"], "Array",
    none, #[]⟩ = none := by native_decide

end

section

/- Original module: ArrayListConstructorPlan. -/

namespace ParserProofs.ArrayListConstructorPlan

example : plan {
    argumentCount := 2
    signatureParameterCount := 1
    hasResolvedConstructor := true
    signatureParameterIsCollection := true
    firstArgumentIsCollection := false
    secondArgumentIsCollection := true
  } = { dropSyntheticReceiver := true, action := .collectionCopy } := by
  rfl

example : plan {
    argumentCount := 2
    signatureParameterCount := 1
    hasResolvedConstructor := true
    signatureParameterIsCollection := false
    firstArgumentIsCollection := false
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := true, action := .initialCapacity } := by
  rfl

example : plan {
    argumentCount := 1
    signatureParameterCount := 0
    hasResolvedConstructor := true
    signatureParameterIsCollection := false
    firstArgumentIsCollection := false
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := true, action := .empty } := by
  rfl

example : plan {
    argumentCount := 0
    signatureParameterCount := 0
    hasResolvedConstructor := false
    signatureParameterIsCollection := false
    firstArgumentIsCollection := false
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := false, action := .empty } := by
  rfl

example : plan {
    argumentCount := 1
    signatureParameterCount := 0
    hasResolvedConstructor := false
    signatureParameterIsCollection := false
    firstArgumentIsCollection := true
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := false, action := .collectionCopy } := by
  rfl

example : plan {
    argumentCount := 1
    signatureParameterCount := 1
    hasResolvedConstructor := true
    signatureParameterIsCollection := false
    firstArgumentIsCollection := false
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := false, action := .initialCapacity } := by
  rfl

end ParserProofs.ArrayListConstructorPlan

end
