namespace ParserProofs.StdlibComparisonCall

inductive Operation where
  | maxOf | minOf

inductive NumericType where
  | int | long | double | float | byte | short

inductive Kind where
  | maxOfInt | maxOfLong | maxOfDouble | maxOfFloat
  | maxOfInt3 | maxOfLong3 | maxOfDouble3 | maxOfFloat3
  | minOfInt | minOfLong | minOfDouble | minOfFloat | minOfByte | minOfShort
  | minOfInt3 | minOfLong3 | minOfDouble3 | minOfFloat3 | minOfByte3 | minOfShort3
  deriving DecidableEq

private def fixedArityKinds : Operation → NumericType → Option (Kind × Kind)
  | .maxOf, .int => some (.maxOfInt, .maxOfInt3)
  | .maxOf, .long => some (.maxOfLong, .maxOfLong3)
  | .maxOf, .double => some (.maxOfDouble, .maxOfDouble3)
  | .maxOf, .float => some (.maxOfFloat, .maxOfFloat3)
  | .maxOf, .byte | .maxOf, .short => none
  | .minOf, .int => some (.minOfInt, .minOfInt3)
  | .minOf, .long => some (.minOfLong, .minOfLong3)
  | .minOf, .double => some (.minOfDouble, .minOfDouble3)
  | .minOf, .float => some (.minOfFloat, .minOfFloat3)
  | .minOf, .byte => some (.minOfByte, .minOfByte3)
  | .minOf, .short => some (.minOfShort, .minOfShort3)

def classify (shadowed hasStdlibCandidate hasOtherTopLevelCandidate : Bool)
    (operation : Option Operation) (numericType : Option NumericType) (arity : Nat) :
    Option Kind := do
  if shadowed || !hasStdlibCandidate || hasOtherTopLevelCandidate then
    none
  else
    let (binary, ternary) ← fixedArityKinds (← operation) (← numericType)
    match arity with
    | 2 => some binary
    | 3 => some ternary
    | _ => none

theorem classify_requires_unshadowed_stdlib {shadowed hasStdlibCandidate hasOtherTopLevelCandidate
    operation numericType arity kind}
    (selected : classify shadowed hasStdlibCandidate hasOtherTopLevelCandidate
      operation numericType arity = some kind) :
    shadowed = false ∧ hasStdlibCandidate = true ∧ hasOtherTopLevelCandidate = false := by
  cases shadowed <;> cases hasStdlibCandidate <;> cases hasOtherTopLevelCandidate <;>
    simp_all [classify]

theorem classify_unsupported_arity (operation : Option Operation) (numericType : Option NumericType)
    (arity : Nat) (notBinary : arity ≠ 2) (notTernary : arity ≠ 3) :
    classify false true false operation numericType arity = none := by
  unfold classify
  simp only [Bool.not_true, Bool.or_self, Bool.false_eq_true, ↓reduceIte]
  cases operation with
  | none => rfl
  | some op =>
    cases numericType with
    | none => rfl
    | some ty =>
      cases op <;> cases ty <;>
        rcases arity with _ | (_ | (_ | (_ | _))) <;> simp_all [fixedArityKinds]

theorem maxOf_small_integer_uses_regular_lookup (arity : Nat) :
    classify false true false (some .maxOf) (some .byte) arity = none ∧
    classify false true false (some .maxOf) (some .short) arity = none := by
  exact ⟨rfl, rfl⟩

end ParserProofs.StdlibComparisonCall
