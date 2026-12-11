import Init.Omega

set_option warningAsError true

namespace ParserProofs.KlibFunctionTypeShape

structure Shape where
  arity : Nat
  isSuspend : Bool
  deriving DecidableEq, Repr

/-- ASCII/UTF-8 spellings of the two classifier prefixes. Every suffix digit is
    ASCII, so UTF-8 units and UTF-16 units have the same representation here. -/
def functionPrefix : List Nat := "kotlin.Function".toUTF8.data.toList.map UInt8.toNat
def suspendPrefix : List Nat := "kotlin.coroutines.SuspendFunction".toUTF8.data.toList.map UInt8.toNat

def arityUnits (arity : Nat) : List Nat :=
  (toString arity).toUTF8.data.toList.map UInt8.toNat

/-- Search the finite supported arity domain. Comparing against the generated
    spelling makes canonical decimal notation (including rejection of leading
    zeroes) part of the parser rather than a separate unchecked invariant. -/
def findArity : List Nat → List Nat → Option Nat
  | [], _ => none
  | candidate :: rest, suffix =>
    if arityUnits candidate == suffix then
      some candidate
    else
      findArity rest suffix

def parseArity (suffix : List Nat) : Option Nat :=
  findArity (List.range 256) suffix

def hasPrefix (expectedPrefix units : List Nat) : Bool :=
  units.take expectedPrefix.length == expectedPrefix

/-- Parse a fully qualified `kotlin.FunctionN` or
    `kotlin.coroutines.SuspendFunctionN` classifier name. -/
def parseShape (units : List Nat) : Option Shape :=
  if hasPrefix functionPrefix units then
    match parseArity (units.drop functionPrefix.length) with
    | some arity => some ⟨arity, false⟩
    | none => none
  else if hasPrefix suspendPrefix units then
    match parseArity (units.drop suspendPrefix.length) with
    | some arity => some ⟨arity, true⟩
    | none => none
  else
    none

theorem findArity_some_generated {candidates suffix : List Nat} {arity : Nat}
    (bounded : ∀ candidate ∈ candidates, candidate < 256)
    (found : findArity candidates suffix = some arity) :
    arity < 256 ∧ suffix = arityUnits arity := by
  induction candidates with
  | nil => contradiction
  | cons candidate rest ih =>
    by_cases matching : arityUnits candidate == suffix
    · have foundSome : some candidate = some arity := by
        simpa [findArity, matching] using found
      injection foundSome with chosen
      subst chosen
      constructor
      · exact bounded candidate (List.mem_cons_self ..)
      · exact (beq_iff_eq.mp matching).symm
    · have tail : findArity rest suffix = some arity := by
        simpa [findArity, matching] using found
      exact ih (fun value member => bounded value (List.mem_cons_of_mem candidate member)) tail

theorem parseArity_some_generated {suffix : List Nat} {arity : Nat}
    (parsed : parseArity suffix = some arity) :
    arity < 256 ∧ suffix = arityUnits arity := by
  apply findArity_some_generated (candidates := List.range 256) _ parsed
  intro candidate member
  exact List.mem_range.mp member

/-- Accepted ordinary-classifier shapes are exactly a valid generated prefix and
    canonical decimal arity spelling. -/
theorem function_shape_accepted_generated {units : List Nat} {arity : Nat}
    (parsed : parseShape units = some ⟨arity, false⟩) :
    arity < 256 ∧ units = functionPrefix ++ arityUnits arity := by
  by_cases function : hasPrefix functionPrefix units = true
  · rw [parseShape, ite_eq_left function] at parsed
    cases parsedArity : parseArity (units.drop functionPrefix.length) with
    | none =>
      rw [parsedArity] at parsed
      contradiction
    | some value =>
      rw [parsedArity] at parsed
      injection parsed with shapeEq
      injection shapeEq with arityEq _
      subst arity
      obtain ⟨bound, generated⟩ := parseArity_some_generated parsedArity
      constructor
      · exact bound
      · have prefixUnits : units.take functionPrefix.length = functionPrefix := by
          simpa [hasPrefix] using function
        calc
          units = units.take functionPrefix.length ++ units.drop functionPrefix.length := by
            exact (List.take_append_drop functionPrefix.length units).symm
          _ = functionPrefix ++ arityUnits value := by rw [prefixUnits, generated]
  · rw [parseShape, ite_eq_right function] at parsed
    by_cases suspend : hasPrefix suspendPrefix units = true
    · rw [ite_eq_left suspend] at parsed
      cases parsedAritySuspend : parseArity (units.drop suspendPrefix.length) with
      | none =>
        rw [parsedAritySuspend] at parsed
        contradiction
      | some value =>
        rw [parsedAritySuspend] at parsed
        injection parsed with shapeEq
        injection shapeEq with _ suspendEq
        contradiction
    · rw [ite_eq_right suspend] at parsed
      contradiction

/-- Accepted suspend-classifier shapes are exactly a valid generated prefix and
    canonical decimal arity spelling. -/
theorem suspend_shape_accepted_generated {units : List Nat} {arity : Nat}
    (parsed : parseShape units = some ⟨arity, true⟩) :
    arity < 256 ∧ units = suspendPrefix ++ arityUnits arity := by
  by_cases function : hasPrefix functionPrefix units = true
  · rw [parseShape, ite_eq_left function] at parsed
    cases parsedArityFunction : parseArity (units.drop functionPrefix.length) with
    | none =>
      rw [parsedArityFunction] at parsed
      contradiction
    | some value =>
      rw [parsedArityFunction] at parsed
      injection parsed with shapeEq
      injection shapeEq with _ suspendEq
      contradiction
  · rw [parseShape, ite_eq_right function] at parsed
    by_cases suspend : hasPrefix suspendPrefix units = true
    · rw [ite_eq_left suspend] at parsed
      cases parsedArity : parseArity (units.drop suspendPrefix.length) with
      | none =>
        rw [parsedArity] at parsed
        contradiction
      | some value =>
        rw [parsedArity] at parsed
        injection parsed with shapeEq
        injection shapeEq with arityEq _
        subst arity
        obtain ⟨bound, generated⟩ := parseArity_some_generated parsedArity
        constructor
        · exact bound
        · have prefixUnits : units.take suspendPrefix.length = suspendPrefix := by
            simpa [hasPrefix] using suspend
          calc
            units = units.take suspendPrefix.length ++ units.drop suspendPrefix.length := by
              exact (List.take_append_drop suspendPrefix.length units).symm
            _ = suspendPrefix ++ arityUnits value := by rw [prefixUnits, generated]
    · rw [ite_eq_right suspend] at parsed
      contradiction

/-- All 512 valid `(arity, isSuspend)` pairs round-trip through name generation
    and parsing. -/
theorem all_valid_shapes_roundtrip :
    (List.range 256).all (fun arity =>
      (parseShape (functionPrefix ++ arityUnits arity) == some ⟨arity, false⟩) &&
      (parseShape (suspendPrefix ++ arityUnits arity) == some ⟨arity, true⟩)) = true := by
  native_decide

theorem boundary_examples :
    parseShape (functionPrefix ++ arityUnits 0) = some ⟨0, false⟩ ∧
    parseShape (functionPrefix ++ arityUnits 255) = some ⟨255, false⟩ ∧
    parseShape (suspendPrefix ++ arityUnits 255) = some ⟨255, true⟩ ∧
    parseShape (functionPrefix ++ arityUnits 256) = none ∧
    parseShape (functionPrefix ++ [48, 49]) = none ∧
    parseShape functionPrefix = none := by
  native_decide

end ParserProofs.KlibFunctionTypeShape
