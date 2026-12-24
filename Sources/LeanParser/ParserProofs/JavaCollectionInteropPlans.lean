section

namespace ParserProofs.JavaCollectionsPlatform

def isViewMethod (method : List UInt8) : Bool :=
  ["unmodifiableList", "unmodifiableSet", "unmodifiableMap", "newSetFromMap"].any
    (fun name => name.toUTF8.data.toList == method)

def hasPlatformParameter : List UInt8 → Bool
  | projection :: parameterNullability :: rest =>
    (projection == 0 && parameterNullability == 2) || hasPlatformParameter rest
  | _ => false

def isPlatformSignature (methodAndArguments : List UInt8) (methodLength : Nat) : Bool :=
  isViewMethod (methodAndArguments.take methodLength) &&
    hasPlatformParameter (methodAndArguments.drop methodLength)

def narrowsNullableArgument : List UInt8 → Bool
  | explicitNullability :: projection :: expectedNullability :: rest =>
    (explicitNullability == 1 && (projection == 0 || projection == 1) &&
      expectedNullability == 0) || narrowsNullableArgument rest
  | _ => false

def shouldWarn (arguments : List UInt8) (explicitCount expectedCount : Nat) : Bool :=
  explicitCount == expectedCount && narrowsNullableArgument arguments

def shouldFlex (nullability : UInt8) (captured : Bool) : Bool :=
  nullability == 1 && !captured

theorem recognized_methods_require_an_invariant_platform_parameter :
    ["unmodifiableList", "unmodifiableSet", "unmodifiableMap", "newSetFromMap"].all
      (fun name =>
        let bytes := name.toUTF8.data.toList
        isPlatformSignature (bytes ++ [0, 2]) bytes.length &&
        !isPlatformSignature (bytes ++ [1, 2, 2, 2, 3, 2, 0, 3, 0, 1, 0, 0]) bytes.length) =
      true := by decide

theorem unrecognized_method_rejected :
    isPlatformSignature ("synchronizedList".toUTF8.data.toList ++ [0, 2]) 16 = false := by decide

theorem warning_depends_on_equal_arity_and_a_narrowing_projection :
    shouldWarn [1, 0, 0] 1 1 = true ∧
    shouldWarn [1, 2, 0, 1, 1, 0] 2 2 = true ∧
    shouldWarn [1, 2, 0, 1, 3, 0] 2 2 = false ∧
    shouldWarn [0, 0, 0, 2, 0, 0, 1, 0, 1, 1, 1, 2] 4 4 = false ∧
    shouldWarn [1, 0, 0] 2 1 = false ∧
    shouldWarn [1, 0, 0] 1 2 = false := by decide

theorem captured_argument_keeps_nullability (nullability : UInt8) :
    shouldFlex nullability true = false := by simp [shouldFlex]

theorem uncaptured_argument_flexes_iff_nullable (nullability : UInt8) :
    shouldFlex nullability false = true ↔ nullability = 1 := by simp [shouldFlex]

end ParserProofs.JavaCollectionsPlatform

end

section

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

end
