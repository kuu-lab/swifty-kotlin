import ParserProofs.ArrayConstructorToSource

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
