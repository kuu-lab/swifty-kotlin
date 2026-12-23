import ParserProofs.ArrayConstructorPlanning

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
