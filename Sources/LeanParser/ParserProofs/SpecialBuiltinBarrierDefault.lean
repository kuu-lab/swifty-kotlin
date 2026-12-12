namespace ParserProofs.SpecialBuiltinBarrierDefault

inductive BarrierDefault where
  | booleanFalse
  | indexNegativeOne
  | nullValue
  deriving DecidableEq

def select (owner name : String) (arity : Nat) : Option BarrierDefault :=
  if arity != 1 then none else
    match owner, name with
    | "Collection", "contains" | "Collection", "containsAll" | "Set", "contains" =>
      some .booleanFalse
    | "MutableCollection", "remove" | "MutableCollection", "removeAll" | "MutableCollection", "retainAll"
    | "MutableSet", "remove" | "MutableSet", "removeAll" | "MutableSet", "retainAll"
    | "MutableList", "remove" | "MutableList", "removeAll" | "MutableList", "retainAll" =>
      some .booleanFalse
    | "Map", "containsKey" | "Map", "containsValue" => some .booleanFalse
    | "List", "indexOf" | "List", "lastIndexOf" => some .indexNegativeOne
    | "Map", "get" | "MutableMap", "remove" => some .nullValue
    | _, _ => none

theorem noDefaultForNonUnary (owner name : String) (arity : Nat) (h : arity ≠ 1) :
    select owner name arity = none := by
  simp [select, h]

end ParserProofs.SpecialBuiltinBarrierDefault
