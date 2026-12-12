import ParserProofs.TypeAliasNullReified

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
example : Id.run (memberOwner lookup 3) = none := by native_decide
example : Id.run (memberMatches lookup 4 7 10 7) = true := by native_decide
example : Id.run (memberMatches lookup 3 7 10 7) = false := by native_decide
example : Id.run (memberMatches lookup 4 7 10 9) = false := by native_decide

end ParserProofs.Tests.ActualTypeAlias
